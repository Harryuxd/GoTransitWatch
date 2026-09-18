//
//  TrainTrackingManager.swift
//  Go Transit-Tracker
//
//  Owns two related concepts:
//  1) Saved trains (My Trains) — removed automatically after destination arrival
//     (+ short grace), or when the user untracks / swipes to delete.
//  2) Active Live Activity session — polls NextService + ServiceataGlance and
//     updates the Island until arrival (or the user stops).
//
//  Adding a train saves it and starts Live Activity when allowed. Ending the LA
//  after arrival also drops the saved row once the trip is complete.
//
//  Persistence + BGAppRefresh provide best-effort updates while the app is
//  briefly backgrounded. For closed-app freshness, ActivityKit push tokens are
//  registered with live-activity-server (see LiveActivityPushSessionClient).
//

import Foundation
import ActivityKit
import BackgroundTasks
import Combine
import UIKit

@MainActor
final class TrainTrackingManager: ObservableObject {
    static let shared = TrainTrackingManager()

    /// BGAppRefresh identifier — must match Info.plist BGTaskSchedulerPermittedIdentifiers.
    static let backgroundRefreshTaskID = "com.harryuxd.gotransittracker.train-tracking-refresh"

    private static let persistedPayloadKey = "trainTracking.persistedPayload.v1"
    private static let persistedSessionKey = "trainTracking.persistedSession.v1"
    /// Rider-added list for My Trains / Tracked tab (pruned after arrival).
    private static let savedTripsKey = "trainTracking.savedTrips.v1"
    /// Parallel map of tripID → when the user last starred / saved that trip.
    private static let savedTrackedAtKey = "trainTracking.savedTrackedAt.v1"

    @Published private(set) var activeSessionID: String?
    @Published private(set) var lastError: String?
    @Published private(set) var isInMotion: Bool?
    @Published private(set) var motionLabel: String?
    /// Starred trains — order is most-recently-starred first.
    @Published private(set) var savedTrips: [TripReminderPayload] = []
    /// Star timestamps for My Trains “Tracked …” copy (not part of the payload).
    private var savedTrackedAt: [String: Date] = [:]

    private var pollTask: Task<Void, Never>?
    private var pushTokenTask: Task<Void, Never>?
    /// Live Activity session payload — published so hub UI can show the active trip.
    @Published private(set) var activeTrackingPayload: TripReminderPayload?
    /// Keep a strong handle — looking up `Activity.activities` alone can miss updates.
    private var trackedActivity: Activity<TripReminderActivityAttributes>?
    /// Highest spine index seen this session — prevents glance misses from resetting progress.
    private var lastKnownLastPassedIndex: Int = -1
    /// `restoreIfNeeded`, the polling loop, and BGAppRefresh can overlap. Only one
    /// snapshot refresh may run at a time so they cannot multiply API requests.
    private var isRefreshingActiveTracking = false
    /// Prevents overlapping `Activity.request` calls (duplicate lock-screen cards).
    private var isStartingLiveActivity = false
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    #if DEBUG
    /// When true, polling / push / persistence are skipped so forced phases stay put.
    private var isDebugPhasePreview = false
    #endif

    private init() {
        savedTrips = Self.loadSavedTrips()
        savedTrackedAt = Self.loadSavedTrackedAt()
        // Drop orphan timestamps if a trip was untracked while this map lagged.
        let ids = Set(savedTrips.map(\.id))
        savedTrackedAt = savedTrackedAt.filter { ids.contains($0.key) }
        Task { await pruneArrivedSavedTrips() }
    }

    var isTracking: Bool { activeSessionID != nil }

    #if DEBUG
    /// True while a Settings → Developer forced-phase Live Activity is on screen.
    var isPresentingDebugPhasePreview: Bool { isDebugPhasePreview }
    #endif

    func isTracking(tripID: String) -> Bool {
        activeSessionID == trackingSessionID(for: tripID)
    }

    /// Star / Tracked-tab membership (independent of whether a Live Activity is live).
    func isSaved(tripID: String) -> Bool {
        savedTrips.contains { $0.id == tripID }
    }

    /// Routes / Union rows — match by trip number + corridor + service day, not minute-bucket `GoTrip.id`.
    func isSaved(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> Bool {
        let key = TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to)
        return savedTrips.contains { Self.savedTripIdentity(for: $0) == key }
    }

    /// When the user last starred this trip, if known (used by My Trains subtitle).
    func trackedDate(for tripID: String) -> Date? {
        savedTrackedAt[tripID]
    }

    /// Call once from app launch — registers the BG refresh handler.
    static func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: backgroundRefreshTaskID,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                await TrainTrackingManager.shared.handleBackgroundRefresh(task: refreshTask)
            }
        }
    }

    /// Re-attach to a persisted session / orphan Activity after cold launch.
    func restoreIfNeeded() async {
        guard EntitlementManager.shared.hasAccess(to: .tracking) else {
            await endOrphanActivitiesIfNeeded()
            return
        }
        guard !isTracking else { return }
        guard let payload = Self.loadPersistedPayload() else {
            // No persisted session — still end any orphan tracking activities past arrival.
            await endOrphanActivitiesIfNeeded()
            return
        }

        let sessionID = trackingSessionID(for: payload.id)
        let existing = Activity<TripReminderActivityAttributes>.activities.first {
            $0.attributes.sessionID == sessionID && $0.attributes.kind == .tracking
        }

        // Scheduled arrival alone is too early for delayed trains — use a live snapshot first.
        let liveSnapshot = await LiveActivityTripUpdater.refresh(payload: payload)
        if Date() > Self.effectiveDestinationArrival(for: payload).addingTimeInterval(10 * 60) {
            TransitHistoryStore.shared.recordCompleted(
                payload: payload,
                completedAt: max(Date(), liveSnapshot.arrivalDate)
            )
            await untrack(tripID: payload.id)
            return
        }

        activeTrackingPayload = payload
        trackedActivity = existing
        activeSessionID = sessionID
        lastKnownLastPassedIndex = existing?.content.state.lastPassedIndex ?? -1
        upsertSaved(payload)

        // Re-register push tokens after cold launch so the server can keep updating.
        if let existing {
            observePushTokenUpdates(
                activity: existing,
                sessionID: sessionID,
                payload: payload,
                attributes: existing.attributes,
                contentState: existing.content.state
            )
        }

        startPolling()
        scheduleBackgroundRefresh()
        await refreshActiveTracking()
    }

    /// Star toggle: save + start LA, or untrack (remove star + end LA if active).
    func toggleTracking(for payload: TripReminderPayload) async throws {
        if isSaved(tripID: payload.id) {
            await untrack(tripID: payload.id)
            return
        }
        guard EntitlementManager.shared.hasAccess(to: .tracking) else {
            throw TrackingError.premiumRequired
        }
        await track(payload)
    }

    /// Add to Tracked list and start / replace the Live Activity when possible.
    func track(_ payload: TripReminderPayload, entitlementManager: EntitlementManager = .shared) async {
        guard entitlementManager.hasAccess(to: .tracking) else {
            lastError = TrackingError.premiumRequired.localizedDescription
            return
        }
        upsertSaved(payload)
        await ensureTrackingLiveActivity(for: payload, entitlementManager: entitlementManager)
    }

    /// Remove from Tracked permanently and end Live Activity if this trip is active.
    func untrack(tripID: String) async {
        removeSaved(tripID: tripID)
        if isTracking(tripID: tripID) {
            await endLiveActivity(clearError: true)
        }
    }

    func startTracking(for payload: TripReminderPayload) async throws {
        upsertSaved(payload)
        try await startLiveActivity(for: payload)
    }

    /// Ends the Live Activity only — keeps the trip starred on the Tracked tab.
    func stopTracking(clearError: Bool = true) async {
        await endLiveActivity(clearError: clearError)
    }

    #if DEBUG
    /// Push a synthetic tracking Live Activity for the given strip/center phase.
    /// Lock the phone (or glance Dynamic Island) to inspect — no Metrolinx polling.
    func presentDebugPhasePreview(_ phase: LiveActivityDebugPhase) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw ReminderError.activitiesUnavailable
        }

        await endLiveActivity(clearError: false)

        let fixture = LiveActivityDebugFixture.make(phase)
        let content = ActivityContent(
            state: fixture.state,
            staleDate: Date().addingTimeInterval(60 * 60)
        )
        // No pushType — this is a local-only mock; server updates would fight the fixture.
        let activity = try Activity.request(
            attributes: fixture.attributes,
            content: content,
            pushType: nil
        )

        trackedActivity = activity
        activeTrackingPayload = nil
        activeSessionID = fixture.attributes.sessionID
        isDebugPhasePreview = true
        isInMotion = fixture.state.isInMotion
        motionLabel = nil
        lastError = nil
        objectWillChange.send()
    }

    /// Tear down a DEBUG phase preview without touching saved Tracked trips.
    func endDebugPhasePreview() async {
        guard isDebugPhasePreview else { return }
        await endLiveActivity(clearError: true)
    }
    #endif

    /// Call when the app returns to the foreground so polling resumes immediately.
    func handleSceneBecameActive() {
        // Foreground doesn't need (and shouldn't hold) a UIKit background task.
        endBackgroundTaskIfNeeded()
        Task {
            await restoreIfNeeded()
            await pruneArrivedSavedTrips()
        }
        guard isTracking else { return }
        #if DEBUG
        // Forced phase previews must not be overwritten by Metrolinx polling.
        if isDebugPhasePreview { return }
        #endif
        if pollTask == nil {
            startPolling()
        } else {
            Task { await refreshActiveTracking() }
        }
        scheduleBackgroundRefresh()
    }

    /// Schedule the next BG wake when entering background so updates continue off-screen.
    func handleSceneEnteredBackground() {
        guard isTracking else { return }
        #if DEBUG
        if isDebugPhasePreview { return }
        #endif
        scheduleBackgroundRefresh()
        Task { await runBackgroundTrackingRefreshBurst() }
    }

    // MARK: - Saved trips (star / Tracked tab)

    /// Adds a trip to My Trains. With Pro tracking, also starts / replaces the Live Activity
    /// (same as the trip-detail track control). Without Pro, only saves the list.
    /// Saves to My Trains; Pro riders also get a tracking Live Activity when possible.
    func saveToMyTrains(
        _ payload: TripReminderPayload,
        entitlementManager: EntitlementManager = .shared
    ) async {
        upsertSaved(payload)
        guard entitlementManager.hasAccess(to: .tracking) else { return }
        await ensureTrackingLiveActivity(for: payload, entitlementManager: entitlementManager)
    }

    /// Whether a saved trip should leave My Trains (matches `pruneArrivedSavedTrips`).
    func savedTripShouldPrune(_ payload: TripReminderPayload, now: Date = Date()) -> Bool {
        Self.savedTripShouldPrune(payload, now: now, trackedAt: savedTrackedAt[payload.id])
    }

    nonisolated static func savedTripShouldPrune(
        _ payload: TripReminderPayload,
        now: Date,
        trackedAt: Date? = nil
    ) -> Bool {
        // Just added — don’t drop before the first live refresh settles (delayed trips).
        if let trackedAt, now.timeIntervalSince(trackedAt) < 10 * 60 { return false }

        let grace: TimeInterval = 2 * 60
        let effectiveArrival = effectiveDestinationArrival(for: payload)
        if now >= effectiveArrival.addingTimeInterval(grace) { return true }
        if payload.statusLabel.localizedCaseInsensitiveContains("arrived"),
           now >= effectiveArrival {
            return true
        }
        return false
    }

    /// Destination clock used for prune / auto-untrack — never regress below the saved live ETA.
    nonisolated static func effectiveDestinationArrival(for payload: TripReminderPayload) -> Date {
        max(payload.arrivalDate, payload.departureDate.addingTimeInterval(15 * 60))
    }

    nonisolated static func savedTripIdentity(for payload: TripReminderPayload) -> String {
        if payload.id.hasPrefix("save|") { return payload.id }
        let day = Calendar.current.startOfDay(for: payload.departureDate)
        let num = LiveActivityTripUpdater.normalizeTripNumber(payload.tripNumber ?? "").uppercased()
        let line = (payload.lineCode ?? "-").uppercased()
        return "save|\(num)|\(line)|\(payload.fromCode)-\(payload.toCode)|\(Int(day.timeIntervalSince1970))"
    }

    /// Pull-to-refresh on My Trains / Tracked — refresh live tracking and drop finished saves.
    func refreshFromUserPull(now: Date = Date()) async {
        await refreshMyTrainsWhileVisible(now: now)
    }

    /// Foreground My Trains — poll live tracking, refresh in-service saves, prune arrivals.
    func refreshMyTrainsWhileVisible(now: Date = Date()) async {
        #if DEBUG
        if isDebugPhasePreview { return }
        #endif

        if isTracking {
            if pollTask == nil { startPolling() }
            await refreshActiveTracking()
        }

        let activeID = activeTrackingPayload?.id
        let candidates = savedTrips.filter { trip in
            guard trip.id != activeID else { return false }
            guard !savedTripShouldPrune(trip, now: now) else { return false }
            guard let tripNumber = trip.tripNumber, !tripNumber.isEmpty else { return false }
            return now >= trip.departureDate.addingTimeInterval(-30 * 60)
                && now <= trip.arrivalDate.addingTimeInterval(20 * 60)
        }
        for trip in candidates.prefix(4) {
            await refreshSavedTripFromAPI(trip)
        }

        await pruneArrivedSavedTrips(now: now)
        await recoverLiveActivityForRecentlyAddedSavedTrip(now: now)
    }

    /// If add-to-My-Trains succeeded but `Activity.request` failed (or raced), retry once while the tab is visible.
    private func recoverLiveActivityForRecentlyAddedSavedTrip(now: Date) async {
        guard EntitlementManager.shared.hasAccess(to: .tracking) else { return }
        guard !isTracking, !isStartingLiveActivity else { return }

        let recoveryWindow: TimeInterval = 3 * 60
        guard let trip = savedTrips.first(where: { payload in
            guard !savedTripShouldPrune(payload, now: now) else { return false }
            guard !isTracking(tripID: payload.id) else { return false }
            guard let trackedAt = savedTrackedAt[payload.id] else { return false }
            return now.timeIntervalSince(trackedAt) <= recoveryWindow
        }) else { return }

        await ensureTrackingLiveActivity(for: trip)
    }

    /// Start (or replace) the tracking Live Activity for this saved trip.
    private func ensureTrackingLiveActivity(
        for payload: TripReminderPayload,
        entitlementManager: EntitlementManager = .shared
    ) async {
        guard entitlementManager.hasAccess(to: .tracking) else { return }
        if isTracking(tripID: payload.id) { return }

        do {
            try await startLiveActivity(for: payload)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            LiveActivityDebugTrace.logLifecycle(
                "Tracking Live Activity failed to start",
                detail: "\(payload.id)\n\(error.localizedDescription)"
            )
        }
    }

    /// Drops saved trips that have reached their destination (scheduled arrival + grace).
    func pruneArrivedSavedTrips(now: Date = Date()) async {
        let expired = savedTrips.filter { savedTripShouldPrune($0, now: now) }
        for payload in expired {
            TransitHistoryStore.shared.recordCompleted(
                payload: payload,
                completedAt: max(now, payload.arrivalDate)
            )
            await untrack(tripID: payload.id)
        }
    }

    private func upsertSaved(_ payload: TripReminderPayload) {
        let identity = Self.savedTripIdentity(for: payload)
        let replaced = savedTrips.filter { Self.savedTripIdentity(for: $0) == identity }
        for old in replaced where old.id != payload.id {
            if let prior = savedTrackedAt.removeValue(forKey: old.id) {
                savedTrackedAt[payload.id] = savedTrackedAt[payload.id] ?? prior
            }
        }

        var next = savedTrips.filter { Self.savedTripIdentity(for: $0) != identity }
        next.insert(payload, at: 0)
        savedTrips = next
        // Refresh star time on every upsert so “most recently starred” matches copy.
        savedTrackedAt[payload.id] = savedTrackedAt[payload.id] ?? Date()
        Self.persistSavedTrips(next)
        Self.persistSavedTrackedAt(savedTrackedAt)
    }

    private func removeSaved(tripID: String) {
        let next = savedTrips.filter { $0.id != tripID }
        guard next.count != savedTrips.count else { return }
        savedTrips = next
        savedTrackedAt.removeValue(forKey: tripID)
        Self.persistSavedTrips(next)
        Self.persistSavedTrackedAt(savedTrackedAt)
    }

    private static func persistSavedTrips(_ trips: [TripReminderPayload]) {
        let defaults = SharedDefaults.userDefaults()
        if let data = try? JSONEncoder().encode(trips) {
            defaults.set(data, forKey: savedTripsKey)
        }
    }

    private static func loadSavedTrips() -> [TripReminderPayload] {
        let defaults = SharedDefaults.userDefaults()
        guard let data = defaults.data(forKey: savedTripsKey) else { return [] }
        return (try? JSONDecoder().decode([TripReminderPayload].self, from: data)) ?? []
    }

    private static func persistSavedTrackedAt(_ map: [String: Date]) {
        let defaults = SharedDefaults.userDefaults()
        if let data = try? JSONEncoder().encode(map) {
            defaults.set(data, forKey: savedTrackedAtKey)
        }
    }

    private static func loadSavedTrackedAt() -> [String: Date] {
        let defaults = SharedDefaults.userDefaults()
        guard let data = defaults.data(forKey: savedTrackedAtKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Date].self, from: data)) ?? [:]
    }

    // MARK: - Live Activity session

    private func trackingSessionID(for tripID: String) -> String {
        "track-\(tripID)"
    }

    private func startLiveActivity(for payload: TripReminderPayload) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw ReminderError.activitiesUnavailable
        }
        guard !isStartingLiveActivity else { return }
        isStartingLiveActivity = true
        defer { isStartingLiveActivity = false }

        let sessionID = trackingSessionID(for: payload.id)

        // Reattach instead of tear-down + second Activity.request (avoids duplicate LAs).
        if let existing = Activity<TripReminderActivityAttributes>.activities.first(where: {
            $0.attributes.sessionID == sessionID && $0.attributes.kind == .tracking
        }) {
            trackedActivity = existing
            activeSessionID = sessionID
            activeTrackingPayload = payload
            upsertSaved(payload)
            lastKnownLastPassedIndex = existing.content.state.lastPassedIndex
            observePushTokenUpdates(
                activity: existing,
                sessionID: sessionID,
                payload: payload,
                attributes: existing.attributes,
                contentState: existing.content.state
            )
            startPolling()
            scheduleBackgroundRefresh()
            await refreshActiveTracking()
            LiveActivityDebugTrace.logSessionStart(
                sessionID: sessionID,
                route: payload.routeLabel
            )
            return
        }

        // Replace any other active LA without clearing the starred list.
        await endLiveActivity(clearError: false)
        await dismissTrackingActivities(exceptSessionID: nil)

        let attributes = TripReminderActivityAttributes(
            sessionID: sessionID,
            kind: .tracking,
            routeLabel: payload.routeLabel,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            fromName: payload.fromName,
            toName: payload.toName,
            lineName: payload.lineName,
            lineCode: payload.lineCode,
            tripNumber: payload.tripNumber,
            fireDate: Date()
        )

        // Seed with a live snapshot so the first frame isn't stuck on schedule-only data.
        let snapshot = await LiveActivityTripUpdater.refresh(payload: payload)
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snapshot,
            payload: payload,
            previousLastPassedIndex: lastKnownLastPassedIndex
        )
        lastKnownLastPassedIndex = state.lastPassedIndex
        isInMotion = snapshot.isInMotion
        motionLabel = motionLabel(for: snapshot)

        let content = ActivityContent(
            state: state,
            staleDate: snapshot.arrivalDate.addingTimeInterval(15 * 60)
        )
        let activity = try Activity.request(
            attributes: attributes,
            content: content,
            pushType: .token
        )

        trackedActivity = activity
        let seededStops = LiveActivityContentStateBuilder.preferredStopCodes(
            payloadCodes: payload.resolvedStopCodes,
            scheduleCodes: snapshot.corridorStopCodes
        )
        let seededPayload = TripReminderPayload(
            id: payload.id,
            routeLabel: payload.routeLabel,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            fromName: payload.fromName,
            toName: payload.toName,
            departureDate: snapshot.departureDate,
            arrivalDate: snapshot.arrivalDate,
            lineName: payload.lineName,
            lineCode: payload.lineCode,
            tripNumber: payload.tripNumber,
            platformText: snapshot.fromPlatformText ?? payload.platformText,
            statusLabel: snapshot.statusLabel,
            statusDetail: snapshot.statusDetail,
            mode: payload.mode,
            stopCodes: seededStops,
            isExpress: payload.isExpress
        )
        activeTrackingPayload = seededPayload
        activeSessionID = sessionID
        lastKnownLastPassedIndex = state.lastPassedIndex
        lastError = nil
        Self.persistSession(payload: seededPayload, sessionID: sessionID)
        observePushTokenUpdates(
            activity: activity,
            sessionID: sessionID,
            payload: seededPayload,
            attributes: attributes,
            contentState: state
        )
        startPolling()
        scheduleBackgroundRefresh()

        await TrackedTripNotificationManager.shared.evaluate(
            snapshot: snapshot,
            payload: seededPayload,
            state: state
        )

        LiveActivityDebugTrace.logSessionStart(
            sessionID: sessionID,
            route: payload.routeLabel
        )
        LiveActivityDebugTrace.logLocalRefresh(
            sessionID: sessionID,
            statusLabel: snapshot.statusLabel,
            statusDetail: snapshot.statusDetail,
            departureDate: snapshot.departureDate,
            arrivalDate: snapshot.arrivalDate,
            atStationCode: snapshot.atStationCode,
            lastPassedIndex: state.lastPassedIndex,
            isInMotion: snapshot.isInMotion
        )
    }

    /// Upload ActivityKit push tokens as they arrive / rotate (required for server updates).
    private func observePushTokenUpdates(
        activity: Activity<TripReminderActivityAttributes>,
        sessionID: String,
        payload: TripReminderPayload,
        attributes: TripReminderActivityAttributes,
        contentState: TripReminderActivityAttributes.ContentState
    ) {
        pushTokenTask?.cancel()
        pushTokenTask = Task { [weak self] in
            for await tokenData in activity.pushTokenUpdates {
                if Task.isCancelled {
                    LiveActivityDebugTrace.logPushRegister(
                        sessionID: sessionID,
                        success: false,
                        httpStatus: nil,
                        skippedReason: "cancelled"
                    )
                    return
                }
                let hex = LiveActivityPushJSON.hexString(from: tokenData)
                let registered = await LiveActivityPushSessionClient.register(
                    sessionID: sessionID,
                    pushToken: hex,
                    kind: .tracking,
                    payload: payload,
                    attributes: attributes,
                    contentState: contentState
                )
                #if DEBUG
                if registered {
                    print("[LiveActivityPush] token registered for \(sessionID.prefix(12))…")
                }
                #endif
                _ = self
            }
        }
    }

    private func endLiveActivity(clearError: Bool) async {
        let endingSessionID = activeSessionID
        pollTask?.cancel()
        pollTask = nil
        pushTokenTask?.cancel()
        pushTokenTask = nil
        endBackgroundTaskIfNeeded()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundRefreshTaskID)

        if let sessionID = endingSessionID {
            await LiveActivityPushSessionClient.unregister(sessionID: sessionID)
        }
        LiveActivityDebugTrace.logSessionEnd(sessionID: endingSessionID, reason: "Ended Live Activity")
        if let tripID = activeTrackingPayload?.id {
            TrackedTripNotificationManager.shared.clearState(for: tripID)
        }
        LiveActivityTripUpdater.clearSessionCache(tripID: activeTrackingPayload?.id)

        if let activity = trackedActivity {
            await activity.end(nil, dismissalPolicy: .immediate)
        } else if let sessionID = activeSessionID {
            for activity in Activity<TripReminderActivityAttributes>.activities
            where activity.attributes.sessionID == sessionID {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }

        trackedActivity = nil
        activeSessionID = nil
        activeTrackingPayload = nil
        lastKnownLastPassedIndex = -1
        isInMotion = nil
        motionLabel = nil
        #if DEBUG
        isDebugPhasePreview = false
        #endif
        Self.clearPersistedSession()
        if clearError { lastError = nil }
    }

    private func startPolling() {
        pollTask?.cancel()
        // Unstructured task keeps running across view dismissals while the process is awake.
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshActiveTracking()
                let interval = self.currentRefreshInterval()
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }

    /// Foreground poll cadence — tighter (~10s) during crucial windows (boarding /
    /// approaching destination), else the standard 15s to conserve battery + API.
    private func currentRefreshInterval() -> TimeInterval {
        guard let payload = activeTrackingPayload else {
            return TransitDataCache.liveActivityRefreshInterval
        }
        return isInCrucialWindow(payload: payload, now: Date())
            ? 10
            : TransitDataCache.liveActivityRefreshInterval
    }

    /// Mirrors the server `sessionInCrucialWindow`: boarding window around departure,
    /// or approaching the destination by remaining time / last-passed stop.
    private func isInCrucialWindow(payload: TripReminderPayload, now: Date) -> Bool {
        let departure = payload.departureDate.timeIntervalSince(now)
        // Boarding: [departure - 10m, departure + 2m]
        if departure <= 600, departure >= -120 { return true }

        // Approaching destination by remaining time.
        let remaining = payload.arrivalDate.timeIntervalSince(now)
        if remaining > -120, remaining <= 360 { return true }

        // Approaching destination by stop index (last passed is the stop before dest).
        let codes = payload.resolvedStopCodes
        if codes.count >= 2 {
            let destIndex = codes.count - 1
            if lastKnownLastPassedIndex == destIndex - 1 { return true }
        }
        return false
    }

    private func refreshActiveTracking() async {
        guard let payload = activeTrackingPayload, let sessionID = activeSessionID else { return }
        guard !isRefreshingActiveTracking else { return }
        isRefreshingActiveTracking = true
        defer { isRefreshingActiveTracking = false }

        if Date() > Self.effectiveDestinationArrival(for: payload).addingTimeInterval(10 * 60) {
            TransitHistoryStore.shared.recordCompleted(payload: payload, completedAt: Date())
            await untrack(tripID: payload.id)
            return
        }

        let snapshot = await LiveActivityTripUpdater.refresh(payload: payload)
        isInMotion = snapshot.isInMotion
        motionLabel = motionLabel(for: snapshot)

        let refreshedPayload = mergedPayload(base: payload, snapshot: snapshot)
        activeTrackingPayload = refreshedPayload
        upsertSaved(refreshedPayload)
        Self.persistSession(payload: refreshedPayload, sessionID: sessionID)

        let previousLastPassed = max(
            lastKnownLastPassedIndex,
            trackedActivity?.content.state.lastPassedIndex ?? -1
        )
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snapshot,
            payload: refreshedPayload,
            previousLastPassedIndex: previousLastPassed
        )
        lastKnownLastPassedIndex = state.lastPassedIndex
        let content = ActivityContent(
            state: state,
            staleDate: snapshot.arrivalDate.addingTimeInterval(15 * 60)
        )

        let previousDisplayState = trackedActivity?.content.state
            ?? Activity<TripReminderActivityAttributes>.activities
                .first(where: { $0.attributes.sessionID == sessionID })?
                .content.state

        if LiveActivityContentStatePushPolicy.hasMeaningfulChange(previous: previousDisplayState, next: state) {
            if let activity = trackedActivity {
                await activity.update(content)
            } else {
                for activity in Activity<TripReminderActivityAttributes>.activities
                where activity.attributes.sessionID == sessionID {
                    trackedActivity = activity
                    await activity.update(content)
                }
            }
        }

        await TrackedTripNotificationManager.shared.evaluate(
            snapshot: snapshot,
            payload: refreshedPayload,
            state: state
        )

        LiveActivityDebugTrace.logLocalRefresh(
            sessionID: sessionID,
            statusLabel: snapshot.statusLabel,
            statusDetail: snapshot.statusDetail,
            departureDate: snapshot.departureDate,
            arrivalDate: snapshot.arrivalDate,
            atStationCode: snapshot.atStationCode,
            lastPassedIndex: state.lastPassedIndex,
            isInMotion: snapshot.isInMotion
        )

        await dismissTrackingActivities(exceptSessionID: sessionID)

        // Dismiss ~2 minutes after live destination arrival (clock — glance not required).
        let destinationArrival = Self.effectiveDestinationArrival(for: refreshedPayload)
        if Date() >= destinationArrival.addingTimeInterval(2 * 60) {
            TransitHistoryStore.shared.recordCompleted(
                payload: refreshedPayload,
                completedAt: max(Date(), snapshot.arrivalDate)
            )
            LiveActivityDebugTrace.logLifecycle(
                "Auto-untrack after arrival grace",
                detail: refreshedPayload.routeLabel
            )
            await untrack(tripID: refreshedPayload.id)
        }
    }

    /// NextService + glance refresh for a saved row (no Live Activity side effects).
    private func refreshSavedTripFromAPI(_ payload: TripReminderPayload) async {
        let snapshot = await LiveActivityTripUpdater.refresh(payload: payload)
        upsertSaved(mergedPayload(base: payload, snapshot: snapshot))
    }

    private func mergedPayload(
        base: TripReminderPayload,
        snapshot: LiveActivityTripUpdater.Snapshot
    ) -> TripReminderPayload {
        return TripReminderPayload(
            id: base.id,
            routeLabel: base.routeLabel,
            fromCode: base.fromCode,
            toCode: base.toCode,
            fromName: base.fromName,
            toName: base.toName,
            departureDate: snapshot.departureDate,
            arrivalDate: snapshot.arrivalDate,
            lineName: base.lineName,
            lineCode: base.lineCode,
            tripNumber: base.tripNumber,
            platformText: snapshot.fromPlatformText ?? base.platformText,
            statusLabel: snapshot.statusLabel,
            statusDetail: snapshot.statusDetail,
            mode: base.mode,
            stopCodes: LiveActivityContentStateBuilder.preferredStopCodes(
                payloadCodes: base.resolvedStopCodes,
                scheduleCodes: snapshot.corridorStopCodes
            ),
            isExpress: base.isExpress
        )
    }

    private func motionLabel(for snapshot: LiveActivityTripUpdater.Snapshot) -> String? {
        if snapshot.statusLabel.localizedCaseInsensitiveContains("arrived") {
            return "Arrived"
        }
        if let isInMotion = snapshot.isInMotion {
            if isInMotion { return "Moving" }
            if let name = snapshot.atStationName, !name.isEmpty {
                return "Arrived at \(name)"
            }
            if let code = snapshot.atStationCode, !code.isEmpty {
                return "Arrived at \(code)"
            }
            return "Stopped"
        }
        return nil
    }

    // MARK: - Background keep-alive

    /// One Live Activity refresh while backgrounded; always ends the UIKit task when done.
    private func runBackgroundTrackingRefreshBurst() async {
        beginBackgroundTaskIfNeeded()
        defer { endBackgroundTaskIfNeeded() }
        await refreshActiveTracking()
    }

    /// Extends process lifetime briefly when the user locks the phone so one
    /// refresh can finish before iOS suspends the app (~30s max).
    private func beginBackgroundTaskIfNeeded() {
        guard backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "TrainTrackingPoll") { [weak self] in
            Task { @MainActor in
                self?.scheduleBackgroundRefresh()
                self?.endBackgroundTaskIfNeeded()
            }
        }
    }

    private func endBackgroundTaskIfNeeded() {
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }

    /// Ask iOS to wake us soon for another Live Activity refresh.
    /// BGAppRefresh is opportunistic only — closed-app freshness relies on ActivityKit push.
    func scheduleBackgroundRefresh() {
        guard isTracking || Self.loadPersistedPayload() != nil else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundRefreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            #if DEBUG
            print("[TrainTracking] BG refresh schedule failed: \(error.localizedDescription)")
            #endif
        }
    }

    private func handleBackgroundRefresh(task: BGAppRefreshTask) async {
        scheduleBackgroundRefresh()

        let refreshWork = Task { @MainActor in
            await self.restoreIfNeeded()
            if self.isTracking {
                await self.refreshActiveTracking()
            }
        }

        task.expirationHandler = {
            refreshWork.cancel()
        }

        await refreshWork.value
        task.setTaskCompleted(success: true)
    }

    private func endOrphanActivitiesIfNeeded() async {
        let now = Date()
        for activity in Activity<TripReminderActivityAttributes>.activities
        where activity.attributes.kind == .tracking {
            if now > activity.content.state.arrivalDate.addingTimeInterval(2 * 60) {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// Ends every tracking Live Activity except an optional session we are reusing.
    private func dismissTrackingActivities(exceptSessionID: String?) async {
        for activity in Activity<TripReminderActivityAttributes>.activities
        where activity.attributes.kind == .tracking {
            if activity.attributes.sessionID == exceptSessionID { continue }
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    // MARK: - Persistence (active Live Activity only)

    private static func persistSession(payload: TripReminderPayload, sessionID: String) {
        let defaults = SharedDefaults.userDefaults()
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: persistedPayloadKey)
        }
        defaults.set(sessionID, forKey: persistedSessionKey)
    }

    private static func loadPersistedPayload() -> TripReminderPayload? {
        let defaults = SharedDefaults.userDefaults()
        guard let data = defaults.data(forKey: persistedPayloadKey) else { return nil }
        return try? JSONDecoder().decode(TripReminderPayload.self, from: data)
    }

    private static func clearPersistedSession() {
        let defaults = SharedDefaults.userDefaults()
        defaults.removeObject(forKey: persistedPayloadKey)
        defaults.removeObject(forKey: persistedSessionKey)
    }
}

enum TrackingError: LocalizedError, Equatable {
    case premiumRequired

    var errorDescription: String? {
        switch self {
        case .premiumRequired:
            return "GO Rider Pro is required to track trains."
        }
    }
}
