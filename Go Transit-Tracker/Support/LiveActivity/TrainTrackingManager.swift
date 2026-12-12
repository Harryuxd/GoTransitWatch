//
//  TrainTrackingManager.swift
//  Go Transit-Tracker
//
//  Owns two related concepts:
//  1) Saved trains (My Trips) — removed automatically after destination arrival
//     (+ short grace), or when the user untracks / swipes to delete.
//  2) Active Live Activity session(s) — one per in-window My Trips save (Pro);
//     each polls NextService + ServiceataGlance until arrival or untrack.
//
//  Adding a train saves it and starts a Live Activity when allowed (without
//  tearing down other saved trips’ activities). Ending an LA after arrival also
//  drops that saved row once the trip is complete.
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
import UserNotifications

@MainActor
final class TrainTrackingManager: ObservableObject {
    static let shared = TrainTrackingManager()

    /// BGAppRefresh identifier — must match Info.plist BGTaskSchedulerPermittedIdentifiers.
    static let backgroundRefreshTaskID = "com.harryuxd.gotransittracker.train-tracking-refresh"

    private static let persistedPayloadKey = "trainTracking.persistedPayload.v1"
    private static let persistedSessionKey = "trainTracking.persistedSession.v1"
    /// Rider-added list for My Trips / Tracked tab (pruned after arrival).
    /// Shared key so the My Trips widget reads the same saved list.
    private static let savedTripsKey = SharedDefaults.savedTrainsKey
    /// Parallel map of tripID → when the user last starred / saved that trip.
    private static let savedTrackedAtKey = "trainTracking.savedTrackedAt.v1"

    @Published private(set) var activeSessionID: String?
    @Published private(set) var lastError: String?
    @Published private(set) var isInMotion: Bool?
    @Published private(set) var motionLabel: String?
    /// Starred trains — order is most-recently-starred first.
    @Published private(set) var savedTrips: [TripReminderPayload] = []
    @Published private var pausedLiveActivityIDs = Set(SharedDefaults.userDefaults().stringArray(forKey: "tracking.pausedLiveActivities.v1") ?? [])
    /// Star timestamps for My Trips “Tracked …” copy (not part of the payload).
    private var savedTrackedAt: [String: Date] = [:]

    private var pollTask: Task<Void, Never>?
    /// Live Activity session payload — published so hub UI can show the active trip.
    @Published private(set) var activeTrackingPayload: TripReminderPayload?
    /// Strong handle for the most recently focused session (UI + legacy paths).
    private var trackedActivity: Activity<TripReminderActivityAttributes>?
    /// Highest spine index per session — prevents glance misses from resetting progress.
    private var lastKnownLastPassedIndexBySession: [String: Int] = [:]
    private var pushTokenTasksBySession: [String: Task<Void, Never>] = [:]
    /// Device push-to-start token (hex); nil until iOS issues one.
    private var pushToStartToken: String? = SharedDefaults.userDefaults().string(forKey: TrainTrackingManager.pushToStartTokenKey)
    /// sessionID → fingerprint (token + start time) of each push-to-start the server holds.
    private var scheduledStartFingerprints: [String: String] =
        (SharedDefaults.userDefaults().dictionary(forKey: TrainTrackingManager.scheduledStartsKey) as? [String: String]) ?? [:]
    private var pushToStartObservers: [Task<Void, Never>] = []
    nonisolated private static let pushToStartTokenKey = "tracking.pushToStartToken.v1"
    nonisolated private static let scheduledStartsKey = "tracking.scheduledStarts.v1"
    /// Cap concurrent lock-screen cards (battery + Metrolinx load).
    private static let maxConcurrentTrackingLiveActivities = 5
    /// `restoreIfNeeded`, the polling loop, and BGAppRefresh can overlap. Only one
    /// snapshot refresh may run at a time so they cannot multiply API requests.
    private var isRefreshingActiveTracking = false
    /// Deduplicate the same trip without dropping a different trip added concurrently.
    private var startingLiveActivityTripIDs: Set<String> = []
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
        pausedLiveActivityIDs.formIntersection(Set(savedTrips.map(Self.savedTripIdentity(for:))))
        persistPausedLiveActivities()
        Task { await pruneArrivedSavedTrips() }
        startPushToStartObservers()
    }

    var isTracking: Bool { !trackingKindActivities().isEmpty }

    /// Whether this saved trip has a tracking Live Activity on the lock screen / Island.
    func hasLiveActivity(forTripID tripID: String) -> Bool {
        activity(forTripID: tripID) != nil
    }

    #if DEBUG
    /// True while a Settings → Developer forced-phase Live Activity is on screen.
    var isPresentingDebugPhasePreview: Bool { isDebugPhasePreview }
    #endif

    func isTracking(tripID: String) -> Bool {
        hasLiveActivity(forTripID: tripID)
    }

    /// Star / Tracked-tab membership (independent of whether a Live Activity is live).
    func isSaved(tripID: String) -> Bool {
        savedTrips.contains { $0.id == tripID }
    }

    /// Routes / Union rows — match by trip number + corridor + service day, not minute-bucket `GoTrip.id`.
    func isSaved(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> Bool {
        matchingSavedPayload(trip: trip, from: from, to: to) != nil
    }

    /// Saved row for this corridor trip, if any (stable `save|…` id or legacy `GoTrip.id`).
    func matchingSavedPayload(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) -> TripReminderPayload? {
        let key = TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to)
        if let saved = savedTrips.first(where: { Self.savedTripIdentity(for: $0) == key }) {
            return saved
        }
        if let saved = savedTrips.first(where: { $0.id == trip.id }) {
            return saved
        }
        return nil
    }

    /// Whether a tracking Live Activity is running for this trip (session id or corridor match).
    func hasLiveActivity(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) -> Bool {
        findTrackingActivity(trip: trip, from: from, to: to) != nil
    }

    /// End tracking + remove from My Trips for this corridor trip (resolves stable vs legacy ids).
    func untrack(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) async {
        let payload = TripPayloadFactory.makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: EntitlementManager.shared.hasAccess(to: .platformNumbers)
        )
        await untrack(matching: payload)
    }

    /// Remove saved row and end any tracking Live Activity for this payload (any session id).
    func untrack(matching payload: TripReminderPayload) async {
        let identity = Self.savedTripIdentity(for: payload)
        if let saved = savedTrips.first(where: { Self.savedTripIdentity(for: $0) == identity }) {
            await untrack(tripID: saved.id)
        }
        if let activity = findTrackingActivity(for: payload) {
            if let embeddedID = tripID(fromSessionID: activity.attributes.sessionID) {
                removeSaved(tripID: embeddedID)
                await endLiveActivity(forTripID: embeddedID, clearError: true)
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            reconcilePollingAfterSessionChange()
        }
    }

    /// When opening trip detail from a Live Activity deep link, adopt the session into My Trips.
    func reconcileVisibleTrip(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation,
        hasPlatformAccess: Bool
    ) async {
        guard EntitlementManager.shared.hasAccess(to: .tracking) else { return }
        guard let activity = findTrackingActivity(trip: trip, from: from, to: to) else { return }

        let payload = TripPayloadFactory.makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: hasPlatformAccess
        )
        upsertSaved(payload)
        let sessionID = activity.attributes.sessionID
        setLastKnownLastPassedIndex(activity.content.state.lastPassedIndex, sessionID: sessionID)
        focusSession(sessionID: sessionID, payload: payload, activity: activity)
        observePushTokenUpdates(
            activity: activity,
            sessionID: sessionID,
            payload: payload,
            attributes: activity.attributes,
            contentState: activity.content.state
        )
        reconcilePollingAfterSessionChange()
    }

    /// When the user last starred this trip, if known (used by My Trips subtitle).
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

    /// Re-attach push tokens and refresh every in-window My Trips Live Activity after cold launch.
    func restoreIfNeeded() async {
        await TrackedTripNotificationManager.shared.removeOrphanedNotifications(savedTripIDs: Set(savedTrips.map(\.id)))
        if let persisted = Self.loadPersistedPayload(), !savedTrips.contains(where: { $0.id == persisted.id }) {
            await endLiveActivity(forTripID: persisted.id, clearError: false)
        }
        guard EntitlementManager.shared.hasAccess(to: .tracking) else {
            await endOrphanActivitiesIfNeeded()
            // Lapsed Pro: cancel any auto-starts scheduled while it was active.
            await syncScheduledStarts()
            return
        }
        #if DEBUG
        if isDebugPhasePreview { return }
        #endif

        await endOrphanActivitiesIfNeeded()
        await syncLiveActivitiesForSavedTrips()

        for activity in trackingKindActivities() {
            let sessionID = activity.attributes.sessionID
            guard var payload = payload(forSessionID: sessionID) else { continue }

            let liveSnapshot = await LiveActivityTripUpdater.refresh(payload: payload)
            guard savedTrips.contains(where: { $0.id == payload.id }) else { continue }
            if Date() > Self.effectiveDestinationArrival(for: payload).addingTimeInterval(10 * 60) {
                // Arrived: record the ride and end the card, but keep it in Current
                // (greyed "Arrived") until the weekly prune.
                await completeSavedTripKeepingInCurrent(
                    payload,
                    completedAt: max(Date(), liveSnapshot.arrivalDate)
                )
                continue
            }

            payload = mergedPayload(base: payload, snapshot: liveSnapshot)
            upsertSaved(payload)
            setLastKnownLastPassedIndex(
                activity.content.state.lastPassedIndex,
                sessionID: sessionID
            )
            focusSession(sessionID: sessionID, payload: payload, activity: activity)
            observePushTokenUpdates(
                activity: activity,
                sessionID: sessionID,
                payload: payload,
                attributes: activity.attributes,
                contentState: activity.content.state
            )
        }

        reconcilePollingAfterSessionChange()
        if isTracking {
            await refreshAllTrackingLiveActivities()
        }
        await syncScheduledStarts()
    }

    /// Star toggle: save + start LA, or untrack (remove star + end LA if active).
    func toggleTracking(for payload: TripReminderPayload) async throws {
        let identity = Self.savedTripIdentity(for: payload)
        if savedTrips.contains(where: { Self.savedTripIdentity(for: $0) == identity }) {
            await untrack(matching: payload)
            return
        }
        guard NetworkMonitor.shared.isConnected else {
            throw TrackingError.offline
        }
        guard EntitlementManager.shared.hasAccess(to: .tracking) else {
            throw TrackingError.premiumRequired
        }
        await track(payload)
    }

    /// Add to Tracked list and start / replace the Live Activity when possible.
    func track(_ payload: TripReminderPayload, entitlementManager: EntitlementManager? = nil) async {
        guard ScheduleResumePolicy.canSave(departure: payload.departureDate, arrival: payload.arrivalDate) else {
            lastError = String(localized: "This trip has ended. Choose an upcoming trip.")
            return
        }
        guard NetworkMonitor.shared.isConnected else {
            lastError = TrackingError.offline.localizedDescription
            return
        }
        let manager = entitlementManager ?? .shared
        guard manager.hasAccess(to: .tracking) else {
            lastError = TrackingError.premiumRequired.localizedDescription
            return
        }
        pausedLiveActivityIDs.remove(Self.savedTripIdentity(for: payload))
        persistPausedLiveActivities()
        upsertSaved(payload)
        await ensureTrackingLiveActivity(for: payload, entitlementManager: manager)
        await syncScheduledStarts()
    }

    /// Turning off the Lock Screen card keeps the trip in My Trips and prevents
    /// automatic recovery/polling from immediately creating another activity.
    func pauseLiveActivity(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) async {
        guard let payload = matchingSavedPayload(trip: trip, from: from, to: to) else { return }
        pausedLiveActivityIDs.insert(Self.savedTripIdentity(for: payload))
        persistPausedLiveActivities()
        if let activity = findTrackingActivity(for: payload),
           let tripID = tripID(fromSessionID: activity.attributes.sessionID) {
            await endLiveActivity(forTripID: tripID, clearError: true)
        }
        objectWillChange.send()
        reconcilePollingAfterSessionChange()
        await syncScheduledStarts()
    }

    private func persistPausedLiveActivities() {
        SharedDefaults.userDefaults().set(Array(pausedLiveActivityIDs), forKey: "tracking.pausedLiveActivities.v1")
    }

    /// Remove from Tracked permanently and end Live Activity if this trip is active.
    func untrack(tripID: String) async {
        if let payload = savedTrips.first(where: { $0.id == tripID }) {
            await recordEligibleHistory(payload, at: Date())
        }
        removeSaved(tripID: tripID)
        // Notifications and server state may outlive the ActivityKit card.
        await endLiveActivity(forTripID: tripID, clearError: true)
        for reminder in ReminderManager.shared.pendingReminders where reminder.payload.id == tripID {
            await ReminderManager.shared.cancelReminder(id: reminder.id)
        }
        reconcilePollingAfterSessionChange()
        await syncScheduledStarts()
    }

    func startTracking(for payload: TripReminderPayload) async throws {
        guard NetworkMonitor.shared.isConnected else {
            throw TrackingError.offline
        }
        upsertSaved(payload)
        try await startLiveActivity(for: payload)
    }

    /// Ends the Live Activity only — keeps the trip starred on the Tracked tab.
    func stopTracking(clearError: Bool = true) async {
        await endAllLiveActivities(clearError: clearError)
        reconcilePollingAfterSessionChange()
    }

    #if DEBUG
    /// Push a synthetic tracking Live Activity for the given strip/center phase.
    /// Lock the phone (or glance Dynamic Island) to inspect — no Metrolinx polling.
    func presentDebugPhasePreview(_ phase: LiveActivityDebugPhase) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw ReminderError.activitiesUnavailable
        }

        await endAllLiveActivities(clearError: false)

        let fixture = LiveActivityDebugFixture.make(phase)
        let content = ActivityContent(
            state: fixture.state,
            staleDate: Date().addingTimeInterval(60 * 60),
            relevanceScore: LiveActivityContentStateBuilder.relevanceScore(
                departureDate: fixture.state.departureDate,
                arrivalDate: fixture.state.arrivalDate
            )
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
        await endAllLiveActivities(clearError: true)
    }
    #endif

    /// Call when the app returns to the foreground so polling resumes immediately.
    func handleSceneBecameActive() {
        // Foreground doesn't need (and shouldn't hold) a UIKit background task.
        endBackgroundTaskIfNeeded()
        Task {
            await restoreIfNeeded()
            await pruneArrivedSavedTrips()
            AppStoreReviewPromptCoordinator.shared.handleAppBecameActive()
            await evaluateStopSkipNotificationsForSavedTrips()
            await evaluateServiceAlertNotificationsForSavedTrips()
        }
        // Saved (but not actively tracked) trips still need a BG wake so Metrolinx
        // alerts reach the rider while the app is closed — not just Pro live tracking.
        scheduleBackgroundRefresh()
        guard isTracking else { return }
        #if DEBUG
        // Forced phase previews must not be overwritten by Metrolinx polling.
        if isDebugPhasePreview { return }
        #endif
        if pollTask == nil {
            startPolling()
        } else {
            Task { await refreshAllTrackingLiveActivities() }
        }
        Task { await syncLiveActivitiesForSavedTrips() }
    }

    /// Schedule the next BG wake when entering background so updates continue off-screen.
    func handleSceneEnteredBackground() {
        // Same reasoning as `handleSceneBecameActive` — any saved trip (tracked or
        // not) should keep getting checked for service alerts / stop skips while
        // the app is backgrounded, not just an actively tracked Live Activity.
        scheduleBackgroundRefresh()
        #if DEBUG
        if isDebugPhasePreview { return }
        #endif
        guard isTracking else { return }
        Task { await runBackgroundTrackingRefreshBurst() }
    }

    // MARK: - Saved trips (star / Tracked tab)

    /// Adds a trip to My Trips. With Pro tracking, also starts / replaces the Live Activity
    /// (same as the trip-detail track control). Without Pro, only saves the list.
    /// Saves to My Trips; Pro riders also get a tracking Live Activity when possible.
    func saveToMyTrains(
        _ payload: TripReminderPayload,
        entitlementManager: EntitlementManager? = nil
    ) async {
        guard ScheduleResumePolicy.canSave(departure: payload.departureDate, arrival: payload.arrivalDate) else {
            lastError = String(localized: "This trip has ended. Choose an upcoming trip.")
            return
        }
        lastError = nil
        let manager = entitlementManager ?? .shared
        let isFirstSavedTrip = savedTrips.isEmpty
        upsertSaved(payload)
        // Request the card while this explicit Add action is still foreground.
        // Permissions, alert lookups and live feeds must not delay Activity.request.
        if NetworkMonitor.shared.isConnected, manager.hasAccess(to: .tracking) {
            await ensureTrackingLiveActivity(for: payload, entitlementManager: manager)
        }
        await syncScheduledStarts()
        await requestNotificationAuthorizationForFirstMyTrainsSaveIfNeeded(
            isFirstSavedTrip: isFirstSavedTrip
        )
        AppStoreReviewPromptCoordinator.shared.registerMyTrainsSave(payload: payload)
        guard NetworkMonitor.shared.isConnected else { return }
        // Any trip saved to My Trips — free or Pro, bus or train — gets a single
        // heads-up right away if there are already-active alerts on its corridor,
        // rather than staying silent until something about one of them changes.
        await TrackedTripNotificationManager.shared.notifyNewSavedTripServiceAlerts(for: payload)
        await TrackedTripNotificationManager.shared.notifyNewSavedTripStopSkips(for: payload)
        // Make sure this save keeps getting checked for new alerts even if the
        // rider backgrounds the app right away without starting live tracking.
        scheduleBackgroundRefresh()
        if manager.hasAccess(to: .tracking), Self.isWithinLiveTrackingWindow(payload) {
            await TrackedTripNotificationManager.shared.refreshScheduledMilestones(for: payload)
        }
        guard manager.hasAccess(to: .tracking) else { return }
        await syncLiveActivitiesForSavedTrips()
    }

    /// Pair the notification prompt with the first moment a saved trip can produce
    /// useful alerts. iOS will only show this once; users who already denied it use
    /// Settings → Push notifications to turn alerts back on.
    private func requestNotificationAuthorizationForFirstMyTrainsSaveIfNeeded(
        isFirstSavedTrip: Bool
    ) async {
        guard isFirstSavedTrip else { return }

        let center = UNUserNotificationCenter.current()
        let authorizationStatus = await center.notificationSettings().authorizationStatus
        guard authorizationStatus == .notDetermined else { return }

        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// Live Activities and trip-progress notifications (Departed / Approaching) only
    /// begin this close to departure. Trips saved further out stay quiet apart from
    /// service alerts, and get their Live Activity the next time the app is opened
    /// inside the window (`syncLiveActivitiesForSavedTrips`) — there is no push-to-start.
    nonisolated static let liveTrackingLeadTime: TimeInterval = 3 * 60 * 60

    nonisolated static func isWithinLiveTrackingWindow(_ payload: TripReminderPayload, now: Date = Date()) -> Bool {
        payload.departureDate.timeIntervalSince(now) <= liveTrackingLeadTime
    }

    /// Whether a saved trip should leave My Trips (matches `pruneArrivedSavedTrips`).
    func savedTripShouldPrune(_ payload: TripReminderPayload, now: Date = Date()) -> Bool {
        Self.savedTripShouldPrune(payload, now: now, trackedAt: savedTrackedAt[payload.id])
    }

    nonisolated static func savedTripShouldPrune(
        _ payload: TripReminderPayload,
        now: Date,
        trackedAt: Date? = nil
    ) -> Bool {
        // Live-adjusted arrival is already persisted in the payload. A trip leaves
        // Current as soon as the train reaches the rider's stop; `pruneArrivedSavedTrips`
        // records it to Past/history first, where it stays forever.
        return now >= effectiveDestinationArrival(for: payload)
    }

    /// Whether a saved trip has reached its destination (+ short grace) — used to flip
    /// the row to the greyed "Arrived" state and record the completed ride, while the
    /// trip itself stays in Current until the weekly prune.
    nonisolated static func savedTripHasArrived(_ payload: TripReminderPayload, now: Date = Date()) -> Bool {
        now >= effectiveDestinationArrival(for: payload).addingTimeInterval(2 * 60)
    }

    /// Destination clock used for prune / auto-untrack — never regress below the saved live ETA.
    nonisolated static func effectiveDestinationArrival(for payload: TripReminderPayload) -> Date {
        payload.arrivalDate
    }

    nonisolated static func savedTripIdentity(for payload: TripReminderPayload) -> String {
        if payload.id.hasPrefix("save|") { return payload.id }
        let day = Calendar.current.startOfDay(for: payload.departureDate)
        let num = LiveActivityTripUpdater.normalizeTripNumber(payload.tripNumber ?? "").uppercased()
        let line = (payload.lineCode ?? "-").uppercased()
        return "save|\(num)|\(line)|\(payload.fromCode)-\(payload.toCode)|\(Int(day.timeIntervalSince1970))"
    }

    /// Pull-to-refresh on My Trips / Tracked — refresh live tracking and drop finished saves.
    func refreshFromUserPull(now: Date = Date()) async {
        await refreshMyTrainsWhileVisible(now: now)
    }

    /// Foreground My Trips — poll live tracking, refresh in-service saves, prune arrivals.
    func refreshMyTrainsWhileVisible(now: Date = Date()) async {
        #if DEBUG
        if isDebugPhasePreview { return }
        #endif

        if isTracking {
            if pollTask == nil { startPolling() }
            await refreshAllTrackingLiveActivities()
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

        await syncLiveActivitiesForSavedTrips(now: now)
        await pruneArrivedSavedTrips(now: now)
        await recoverLiveActivityForRecentlyAddedSavedTrip(now: now)
        await evaluateStopSkipNotificationsForSavedTrips(now: now)
        await evaluateServiceAlertNotificationsForSavedTrips(now: now)
    }

    /// Re-check Metrolinx schedule exceptions for every in-window My Trips save.
    private func evaluateStopSkipNotificationsForSavedTrips(now: Date = Date()) async {
        await ScheduleExceptionsStore.ensureLoaded(forceRefresh: false)
        let candidates = savedTrips.filter { trip in
            guard trip.mode != "bus" else { return false }
            guard !savedTripShouldPrune(trip, now: now) else { return false }
            guard let tripNumber = trip.tripNumber, !tripNumber.isEmpty else { return false }
            return now <= trip.arrivalDate.addingTimeInterval(30 * 60)
        }
        for payload in candidates {
            await TrackedTripNotificationManager.shared.notifyNewSavedTripStopSkips(for: payload)
        }
    }

    /// Re-check Metrolinx service alerts for every in-window My Trips save — not
    /// just actively Live-Activity-tracked ones. Covers the gap where a free rider
    /// (or a Pro rider who saved without starting tracking) saved a trip with no
    /// alerts active at the time, then an alert posted later and nothing was
    /// re-checking that corridor.
    private func evaluateServiceAlertNotificationsForSavedTrips(now: Date = Date()) async {
        await AlertsFeed.ensureLoaded(forceRefresh: false)
        let candidates = savedTrips.filter { trip in
            guard !savedTripShouldPrune(trip, now: now) else { return false }
            return now <= trip.arrivalDate.addingTimeInterval(30 * 60)
        }
        for payload in candidates {
            await TrackedTripNotificationManager.shared.notifyOngoingSavedTripServiceAlerts(for: payload)
        }
    }

    /// If add-to-My-Trains succeeded but `Activity.request` failed, retry while the tab is visible.
    private func recoverLiveActivityForRecentlyAddedSavedTrip(now: Date) async {
        guard EntitlementManager.shared.hasAccess(to: .tracking) else { return }
        guard startingLiveActivityTripIDs.isEmpty else { return }

        let recoveryWindow: TimeInterval = 3 * 60
        let candidates = savedTrips.filter { payload in
            guard !savedTripShouldPrune(payload, now: now) else { return false }
            guard !hasLiveActivity(forTripID: payload.id) else { return false }
            guard let trackedAt = savedTrackedAt[payload.id] else { return false }
            return now.timeIntervalSince(trackedAt) <= recoveryWindow
        }
        let room = max(0, Self.maxConcurrentTrackingLiveActivities - trackingKindActivities().count)
        for trip in candidates.prefix(room) {
            await ensureTrackingLiveActivity(for: trip)
        }
    }

    /// Start (or replace) the tracking Live Activity for this saved trip.
    private func ensureTrackingLiveActivity(
        for payload: TripReminderPayload,
        entitlementManager: EntitlementManager? = nil
    ) async {
        // Buses use scheduled journey progress; rail retains the live feed.
        guard !pausedLiveActivityIDs.contains(Self.savedTripIdentity(for: payload)) else { return }
        guard Self.isWithinLiveTrackingWindow(payload) else { return }
        let manager = entitlementManager ?? .shared
        guard manager.hasAccess(to: .tracking) else { return }
        if hasLiveActivity(forTripID: payload.id) { return }
        if trackingKindActivities().count + startingLiveActivityTripIDs.count >= Self.maxConcurrentTrackingLiveActivities {
            lastError = String(localized: "Live Activity limit reached. End another trip’s Live Activity to start this one. Your trip is saved.")
            return
        }
        // NOTE: deliberately no extra "past arrival" cutoff here — callers already gate
        // eligibility (`syncLiveActivitiesForSavedTrips` allows up to arrival + 20 min for
        // delayed trains still genuinely en route; `recoverLiveActivityForRecentlyAddedSavedTrip`
        // gates on how recently the trip was tracked). A stricter check here previously
        // blocked legitimate restarts for delayed trips still within those windows.

        do {
            try await startLiveActivity(for: payload)
            lastError = nil
            // Started on device: drop any pending server start for this trip.
            await syncScheduledStarts()
        } catch {
            lastError = error.localizedDescription
            // `Activity.request` can only succeed while the app is foreground. Background
            // refresh / recovery sweeps will legitimately hit this when they fire during a
            // scene transition — it's expected, not a real failure, so skip the noisy log
            // and let the next foreground sweep retry instead of spamming the trace.
            guard !Self.isActivityNotForegroundError(error) else { return }
            LiveActivityDebugTrace.logLifecycle(
                "Tracking Live Activity failed to start",
                detail: "\(payload.id)\n\(error.localizedDescription)"
            )
        }
    }

    /// Whether `error` is ActivityKit's foreground-only restriction on `Activity.request`,
    /// as opposed to a real failure (e.g. activities disabled, budget exceeded).
    nonisolated private static func isActivityNotForegroundError(_ error: Error) -> Bool {
        (error as NSError).localizedDescription.localizedCaseInsensitiveContains("not foreground")
    }

    /// Records history only when a full passenger segment elapsed while saved.
    private func recordEligibleHistory(_ payload: TripReminderPayload, at date: Date) async {
        let heldSince = savedTrackedAt[payload.id]
        guard date > payload.departureDate else { return }
        var stops: [GoViewModel.TimelineStop] = []
        let legs = BusJourneyLegStore.shared.legs(forID: payload.id) ?? []
        // A full journey held from departure needs no network lookup.
        if legs.isEmpty, payload.mode != "bus",
           !(heldSince.map { $0 <= payload.departureDate } == true && date >= payload.arrivalDate) {
            let model = TripDetailViewModel(tripNumber: payload.tripNumber,
                fromStopCode: payload.fromCode, toStopCode: payload.toCode,
                serviceDate: payload.departureDate)
            await model.loadTripStops()
            stops = model.stops.map { stop in
                GoViewModel.TimelineStop(code: stop.code, name: stop.name,
                    time: TransitDateParser.snapToTripDay(stop.time, anchor: payload.departureDate, isArrival: true),
                    scheduledTime: stop.scheduledTime.map { TransitDateParser.snapToTripDay($0, anchor: payload.departureDate, isArrival: true) },
                    actualTime: stop.actualTime.map { TransitDateParser.snapToTripDay($0, anchor: payload.departureDate, isArrival: true) },
                    isMajor: stop.isMajor, isPassed: stop.isPassed, isNotStopping: stop.isNotStopping)
            }
        }
        guard savedTrips.contains(where: { $0.id == payload.id }), savedTrackedAt[payload.id] == heldSince else { return }
        TransitHistoryStore.shared.recordSavedTrip(payload, recordedAt: date, heldSince: heldSince, stops: stops)
        Task { await TransitHistoryStore.shared.enrichDistance(forID: payload.id) }
    }

    /// Records an eligible finished ride and ends its Live Activity.
    private func completeSavedTripKeepingInCurrent(_ payload: TripReminderPayload, completedAt: Date) async {
        let alreadyCompleted = TransitHistoryStore.shared.hasCompletedRide(id: payload.id)
        let hasCard = hasLiveActivity(forTripID: payload.id)
        // Already recorded and no card to tear down — nothing to do (runs every ~30s).
        guard !alreadyCompleted || hasCard else { return }

        await recordEligibleHistory(payload, at: completedAt)
        if !alreadyCompleted && TransitHistoryStore.shared.hasCompletedRide(id: payload.id) {
            AppStoreReviewPromptCoordinator.shared.registerTripFinished(payload: payload)
        }
        if hasCard {
            await endLiveActivity(forTripID: payload.id, clearError: true)
            reconcilePollingAfterSessionChange()
        }
    }

    /// Sweeps saved trips: records the ride + ends the Live Activity for any trip that
    /// has arrived, and clears arrived trips out of Current (they remain in Past/history
    /// forever).
    func pruneArrivedSavedTrips(now: Date = Date()) async {
        for payload in savedTrips where Self.savedTripHasArrived(payload, now: now) {
            await completeSavedTripKeepingInCurrent(payload, completedAt: max(now, payload.arrivalDate))
        }

        let expired = savedTrips.filter { savedTripShouldPrune($0, now: now) }
        for payload in expired {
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
        let removed = savedTrips.filter { $0.id == tripID }
        for payload in removed { pausedLiveActivityIDs.remove(Self.savedTripIdentity(for: payload)) }
        persistPausedLiveActivities()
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

    private func trackingKindActivities() -> [Activity<TripReminderActivityAttributes>] {
        Activity<TripReminderActivityAttributes>.activities.filter {
            $0.attributes.kind == .tracking && ($0.activityState == .active || $0.activityState == .stale)
        }
    }

    private func activity(forTripID tripID: String) -> Activity<TripReminderActivityAttributes>? {
        let sessionID = trackingSessionID(for: tripID)
        return trackingKindActivities().first { $0.attributes.sessionID == sessionID }
    }

    func findTrackingActivity(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) -> Activity<TripReminderActivityAttributes>? {
        if let saved = matchingSavedPayload(trip: trip, from: from, to: to),
           let activity = activity(forTripID: saved.id) {
            return activity
        }
        if let activity = activity(forTripID: trip.id) {
            return activity
        }
        let stableID = TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to)
        if let activity = activity(forTripID: stableID) {
            return activity
        }
        return trackingKindActivities().first {
            activityMatchesTrip($0, trip: trip, from: from, to: to)
        }
    }

    private func findTrackingActivity(
        for payload: TripReminderPayload
    ) -> Activity<TripReminderActivityAttributes>? {
        if let activity = activity(forTripID: payload.id) {
            return activity
        }
        return trackingKindActivities().first {
            activityMatchesPayload($0, payload: payload)
        }
    }

    private func activityMatchesTrip(
        _ activity: Activity<TripReminderActivityAttributes>,
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) -> Bool {
        let attrs = activity.attributes
        guard attrs.fromCode == from.stopCode, attrs.toCode == to.stopCode else { return false }
        guard let activityTrip = attrs.tripNumber,
              let boardTrip = trip.tripNumber else { return false }
        return LiveActivityTripUpdater.tripNumbersMatch(activityTrip, boardTrip)
    }

    private func activityMatchesPayload(
        _ activity: Activity<TripReminderActivityAttributes>,
        payload: TripReminderPayload
    ) -> Bool {
        let attrs = activity.attributes
        guard attrs.fromCode == payload.fromCode, attrs.toCode == payload.toCode else { return false }
        guard let activityTrip = attrs.tripNumber,
              let payloadTrip = payload.tripNumber else { return false }
        return LiveActivityTripUpdater.tripNumbersMatch(activityTrip, payloadTrip)
    }

    private func tripID(fromSessionID sessionID: String) -> String? {
        let prefix = "track-"
        guard sessionID.hasPrefix(prefix) else { return nil }
        return String(sessionID.dropFirst(prefix.count))
    }

    private func payload(forSessionID sessionID: String) -> TripReminderPayload? {
        guard let tripID = tripID(fromSessionID: sessionID) else { return nil }
        return savedTrips.first { $0.id == tripID }
    }

    private func lastKnownLastPassedIndex(for sessionID: String) -> Int {
        lastKnownLastPassedIndexBySession[sessionID] ?? -1
    }

    private func setLastKnownLastPassedIndex(_ value: Int, sessionID: String) {
        lastKnownLastPassedIndexBySession[sessionID] = value
    }

    private func trackingSessionID(for tripID: String) -> String {
        "track-\(tripID)"
    }

    /// Start Live Activities for in-window My Trips saves that do not have one yet.
    private func syncLiveActivitiesForSavedTrips(now: Date = Date()) async {
        guard EntitlementManager.shared.hasAccess(to: .tracking) else { return }
        #if DEBUG
        if isDebugPhasePreview { return }
        #endif

        let eligible = savedTrips.filter { trip in
            guard !savedTripShouldPrune(trip, now: now) else { return false }
            guard let tripNumber = trip.tripNumber, !tripNumber.isEmpty else { return false }
            return Self.isWithinLiveTrackingWindow(trip, now: now)
                && now <= trip.arrivalDate.addingTimeInterval(20 * 60)
        }

        let withoutActivity = eligible.filter { !hasLiveActivity(forTripID: $0.id) }
        let room = max(0, Self.maxConcurrentTrackingLiveActivities - trackingKindActivities().count)
        for trip in withoutActivity.prefix(room) {
            await ensureTrackingLiveActivity(for: trip)
        }
    }

    private func reconcilePollingAfterSessionChange() {
        if trackingKindActivities().isEmpty {
            pollTask?.cancel()
            pollTask = nil
            activeSessionID = nil
            activeTrackingPayload = nil
            trackedActivity = nil
        } else if pollTask == nil {
            startPolling()
            scheduleBackgroundRefresh()
        }
    }

    private func focusSession(
        sessionID: String,
        payload: TripReminderPayload,
        activity: Activity<TripReminderActivityAttributes>?
    ) {
        activeSessionID = sessionID
        activeTrackingPayload = payload
        trackedActivity = activity
    }

    private func startLiveActivity(for payload: TripReminderPayload) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw ReminderError.activitiesUnavailable
        }
        guard startingLiveActivityTripIDs.insert(payload.id).inserted else { return }
        defer { startingLiveActivityTripIDs.remove(payload.id) }

        let sessionID = trackingSessionID(for: payload.id)
        TrackedTripNotificationManager.shared.allowNotifications(for: payload.id)

        // Reattach instead of tear-down + second Activity.request (avoids duplicate LAs).
        if let existing = findTrackingActivity(for: payload) {
            let existingSessionID = existing.attributes.sessionID
            upsertSaved(payload)
            setLastKnownLastPassedIndex(existing.content.state.lastPassedIndex, sessionID: existingSessionID)
            focusSession(sessionID: existingSessionID, payload: payload, activity: existing)
            observePushTokenUpdates(
                activity: existing,
                sessionID: existingSessionID,
                payload: payload,
                attributes: existing.attributes,
                contentState: existing.content.state
            )
            reconcilePollingAfterSessionChange()
            await refreshTrackingLiveActivity(
                sessionID: existingSessionID,
                payload: payload,
                activity: existing
            )
            LiveActivityDebugTrace.logSessionStart(
                sessionID: existingSessionID,
                route: payload.routeLabel
            )
            return
        }

        await dismissDuplicateTrackingActivities(for: sessionID)
        await LiveActivityTripUpdater.hydrateBusLegsIfNeeded(payload: payload)

        let attributes = Self.trackingAttributes(for: payload, sessionID: sessionID, fireDate: Date())

        // Create immediately from saved/cached data. The normal refresh loop and
        // registered server session fill live data without blocking card creation.
        let snapshot = LiveActivityTripUpdater.initialSnapshot(payload: payload)
        guard savedTrips.contains(where: { $0.id == payload.id }) else { return }
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snapshot,
            payload: payload,
            previousLastPassedIndex: lastKnownLastPassedIndex(for: sessionID)
        )
        setLastKnownLastPassedIndex(state.lastPassedIndex, sessionID: sessionID)
        isInMotion = snapshot.isInMotion
        motionLabel = motionLabel(for: snapshot)

        let content = ActivityContent(
            state: state,
            staleDate: LiveActivityClockPolicy.staleDate(
                departure: state.departureDate, arrival: state.arrivalDate, observedAt: snapshot.lastLiveUpdateAt),
            relevanceScore: LiveActivityContentStateBuilder.relevanceScore(
                departureDate: state.departureDate,
                arrivalDate: state.arrivalDate
            )
        )
        let activity = try Activity.request(
            attributes: attributes,
            content: content,
            pushType: .token
        )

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
            isExpress: payload.isExpress,
            terminusStopCode: payload.terminusStopCode
        )
        focusSession(sessionID: sessionID, payload: seededPayload, activity: activity)
        lastError = nil
        Self.persistSession(payload: seededPayload, sessionID: sessionID)
        observePushTokenUpdates(
            activity: activity,
            sessionID: sessionID,
            payload: seededPayload,
            attributes: attributes,
            contentState: state
        )
        reconcilePollingAfterSessionChange()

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

    private static func trackingAttributes(
        for payload: TripReminderPayload,
        sessionID: String,
        fireDate: Date
    ) -> TripReminderActivityAttributes {
        TripReminderActivityAttributes(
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
            fireDate: fireDate, mode: payload.mode,
            journeyLegs: LiveActivityContentStateBuilder.journeyLegs(payload: payload)
        )
    }

    // MARK: - Push-to-start (trips saved more than `liveTrackingLeadTime` ahead)

    /// Listens for the device push-to-start token and for Live Activities the server
    /// starts while the app is closed.
    private func startPushToStartObservers() {
        pushToStartObservers.append(Task { [weak self] in
            for await data in Activity<TripReminderActivityAttributes>.pushToStartTokenUpdates {
                guard let self else { return }
                let hex = LiveActivityPushJSON.hexString(from: data)
                guard hex != self.pushToStartToken else { continue }
                self.pushToStartToken = hex
                SharedDefaults.userDefaults().set(hex, forKey: Self.pushToStartTokenKey)
                await self.syncScheduledStarts()
            }
        })
        pushToStartObservers.append(Task { [weak self] in
            for await activity in Activity<TripReminderActivityAttributes>.activityUpdates {
                await self?.adoptRemotelyStartedActivity(activity)
            }
        })
        pushToStartObservers.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: NSLocale.currentLocaleDidChangeNotification) {
                guard let self else { return }
                self.scheduledStartFingerprints.removeAll()
                await self.syncScheduledStarts()
                guard let payload = self.activeTrackingPayload else { continue }
                for activity in Activity<TripReminderActivityAttributes>.activities where activity.attributes.kind == .tracking {
                    guard let token = activity.pushToken else { continue }
                    _ = await LiveActivityPushSessionClient.register(
                        sessionID: activity.attributes.sessionID,
                        pushToken: LiveActivityPushJSON.hexString(from: token),
                        kind: .tracking,
                        payload: payload,
                        attributes: activity.attributes,
                        contentState: activity.content.state
                    )
                }
            }
        })
    }

    /// A push-started card needs its own update token registered so the server can
    /// keep it live — the same path a locally started card takes.
    private func adoptRemotelyStartedActivity(_ activity: Activity<TripReminderActivityAttributes>) async {
        #if DEBUG
        if isDebugPhasePreview { return }
        #endif
        guard activity.attributes.kind == .tracking else { return }
        let sessionID = activity.attributes.sessionID
        guard tripID(fromSessionID: sessionID) != nil else { return }
        guard let payload = payload(forSessionID: sessionID) else {
            // The trip was removed after its start was scheduled.
            await activity.end(nil, dismissalPolicy: .immediate)
            return
        }
        scheduledStartFingerprints[sessionID] = nil
        persistScheduledStarts()
        await dismissDuplicateTrackingActivities(for: sessionID)
        TrackedTripNotificationManager.shared.allowNotifications(for: payload.id)
        setLastKnownLastPassedIndex(activity.content.state.lastPassedIndex, sessionID: sessionID)
        focusSession(sessionID: sessionID, payload: payload, activity: activity)
        observePushTokenUpdates(
            activity: activity,
            sessionID: sessionID,
            payload: payload,
            attributes: activity.attributes,
            contentState: activity.content.state
        )
        reconcilePollingAfterSessionChange()
    }

    /// Keeps the server's push-to-start list in line with My Trips: schedule saved trips
    /// departing more than `liveTrackingLeadTime` out, cancel ones removed, paused, or
    /// already showing a card. Idempotent; safe to call after any My Trips change.
    func syncScheduledStarts(now: Date = Date()) async {
        let canSchedule = pushToStartToken != nil
            && EntitlementManager.shared.hasAccess(to: .tracking)
            && ActivityAuthorizationInfo().areActivitiesEnabled
        var wanted: [String: (payload: TripReminderPayload, fingerprint: String, startAt: Date)] = [:]
        if canSchedule, let token = pushToStartToken {
            for trip in savedTrips {
                guard let number = trip.tripNumber, !number.isEmpty,
                      trip.departureDate > now,
                      LiveActivityContentStateBuilder.registersPushUpdates(payload: trip),
                      !pausedLiveActivityIDs.contains(Self.savedTripIdentity(for: trip)),
                      !hasLiveActivity(forTripID: trip.id) else { continue }
                let sessionID = trackingSessionID(for: trip.id)
                // New schedules only for trips still outside the window; one already
                // scheduled stays put so the server can start it while the app is closed.
                guard !Self.isWithinLiveTrackingWindow(trip, now: now)
                        || scheduledStartFingerprints[sessionID] != nil else { continue }
                let startAt = trip.departureDate.addingTimeInterval(-Self.liveTrackingLeadTime)
                let fingerprint = "\(token.prefix(16))|\(Int(startAt.timeIntervalSince1970))"
                wanted[sessionID] = (trip, fingerprint, startAt)
            }
        }

        for sessionID in Array(scheduledStartFingerprints.keys) where wanted[sessionID] == nil {
            scheduledStartFingerprints[sessionID] = nil
            await LiveActivityPushSessionClient.cancelScheduledStart(sessionID: sessionID)
        }
        if let token = pushToStartToken {
            for (sessionID, entry) in wanted where scheduledStartFingerprints[sessionID] != entry.fingerprint {
                let snapshot = LiveActivityTripUpdater.initialSnapshot(payload: entry.payload)
                let state = LiveActivityContentStateBuilder.trackingState(
                    snapshot: snapshot,
                    payload: entry.payload,
                    previousLastPassedIndex: -1
                )
                let scheduled = await LiveActivityPushSessionClient.scheduleStart(
                    sessionID: sessionID,
                    pushToStartToken: token,
                    startAt: entry.startAt,
                    payload: entry.payload,
                    attributes: Self.trackingAttributes(for: entry.payload, sessionID: sessionID, fireDate: entry.startAt),
                    contentState: state
                )
                // Unsent schedules are retried on the next sync (launch, save, token change).
                if scheduled { scheduledStartFingerprints[sessionID] = entry.fingerprint }
            }
        }
        persistScheduledStarts()
    }

    private func persistScheduledStarts() {
        SharedDefaults.userDefaults().set(scheduledStartFingerprints, forKey: Self.scheduledStartsKey)
    }

    /// Upload ActivityKit push tokens as they arrive / rotate (required for server updates).
    private func observePushTokenUpdates(
        activity: Activity<TripReminderActivityAttributes>,
        sessionID: String,
        payload: TripReminderPayload,
        attributes: TripReminderActivityAttributes,
        contentState: TripReminderActivityAttributes.ContentState
    ) {
        // Keep an already-running observer alive. Cancelling + recreating it on
        // every reattach aborts `activity.pushTokenUpdates` mid-flight (logged as
        // "Push register skipped / cancelled") and can drop the token before it
        // registers with the server — which stalls closed-app push updates.
        if let existing = pushTokenTasksBySession[sessionID], !existing.isCancelled {
            return
        }
        // A rail-only transfer stays on the phone. The server would refresh the first
        // train and could end the card at the transfer. Buses and mixed trips whose
        // stops are numeric stay on the timetable there, same as a single bus.
        guard LiveActivityContentStateBuilder.registersPushUpdates(payload: payload) else { return }
        pushTokenTasksBySession[sessionID]?.cancel()
        pushTokenTasksBySession[sessionID] = Task { [weak self] in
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
                if registered, FavouriteAlertPushManager.storedDeviceToken != nil {
                    TrackedTripNotificationManager.shared.markServerSendsBanners(for: payload.id)
                }
                #if DEBUG
                if registered {
                    print("[LiveActivityPush] token registered for \(sessionID.prefix(12))…")
                }
                #endif
                _ = self
            }
        }
    }

    /// Ends one My Trips tracking Live Activity (untrack / arrival).
    private func endLiveActivity(forTripID tripID: String, clearError: Bool) async {
        let sessionID = trackingSessionID(for: tripID)
        pushTokenTasksBySession[sessionID]?.cancel()
        pushTokenTasksBySession[sessionID] = nil
        lastKnownLastPassedIndexBySession[sessionID] = nil

        // Clear local state before awaiting the network, including an orphan payload.
        await TrackedTripNotificationManager.shared.clearState(for: tripID)
        if let persisted = Self.loadPersistedPayload(), persisted.id == tripID {
            Self.clearPersistedSession()
        }
        await LiveActivityPushSessionClient.unregister(sessionID: sessionID)
        LiveActivityDebugTrace.logSessionEnd(sessionID: sessionID, reason: "Ended Live Activity")
        LiveActivityTripUpdater.clearSessionCache(tripID: tripID)

        if let activity = activity(forTripID: tripID) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        if activeSessionID == sessionID {
            trackedActivity = nil
            activeSessionID = nil
            activeTrackingPayload = nil
            isInMotion = nil
            motionLabel = nil
            if let persisted = Self.loadPersistedPayload(), persisted.id == tripID {
                Self.clearPersistedSession()
            }
        }
        if clearError, trackingKindActivities().isEmpty { lastError = nil }
    }

    /// Ends every tracking Live Activity (DEBUG preview / stop all).
    private func endAllLiveActivities(clearError: Bool) async {
        let sessions = trackingKindActivities().map(\.attributes.sessionID)
        for sessionID in sessions {
            if let tripID = tripID(fromSessionID: sessionID) {
                await endLiveActivity(forTripID: tripID, clearError: false)
            }
        }
        pollTask?.cancel()
        pollTask = nil
        pushTokenTasksBySession.values.forEach { $0.cancel() }
        pushTokenTasksBySession = [:]
        lastKnownLastPassedIndexBySession = [:]
        endBackgroundTaskIfNeeded()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundRefreshTaskID)
        trackedActivity = nil
        activeSessionID = nil
        activeTrackingPayload = nil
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
                await self.refreshAllTrackingLiveActivities()
                let interval = self.currentRefreshInterval()
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }

    /// Poll less often for future trips, retaining fast boarding and arrival updates.
    private func currentRefreshInterval() -> TimeInterval {
        let now = Date()
        var departures: [Date] = []
        for activity in trackingKindActivities() {
            let sessionID = activity.attributes.sessionID
            guard let payload = payload(forSessionID: sessionID) else { continue }
            departures.append(payload.departureDate)
            if isInCrucialWindow(
                payload: payload,
                now: now,
                lastPassedIndex: lastKnownLastPassedIndex(for: sessionID)
            ) {
                return 10
            }
        }
        return TrackingRefreshCadence.interval(departures: departures, now: now)
    }

    /// Mirrors the server `sessionInCrucialWindow`: boarding window around departure,
    /// or approaching the destination by remaining time / last-passed stop.
    private func isInCrucialWindow(
        payload: TripReminderPayload,
        now: Date,
        lastPassedIndex: Int
    ) -> Bool {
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
            if lastPassedIndex == destIndex - 1, remaining <= 720 { return true }
        }
        return false
    }

    private func refreshAllTrackingLiveActivities() async {
        guard !isRefreshingActiveTracking else { return }
        isRefreshingActiveTracking = true
        defer { isRefreshingActiveTracking = false }

        let activities = trackingKindActivities()
        guard !activities.isEmpty else { return }

        for activity in activities {
            let sessionID = activity.attributes.sessionID
            guard let payload = payload(forSessionID: sessionID) else { continue }
            await refreshTrackingLiveActivity(
                sessionID: sessionID,
                payload: payload,
                activity: activity
            )
        }
    }

    private func refreshTrackingLiveActivity(
        sessionID: String,
        payload: TripReminderPayload,
        activity: Activity<TripReminderActivityAttributes>?
    ) async {
        if Date() > Self.effectiveDestinationArrival(for: payload).addingTimeInterval(10 * 60) {
            await completeSavedTripKeepingInCurrent(payload, completedAt: Date())
            return
        }

        let fetchStartedAt = Date()
        var snapshot = await LiveActivityTripUpdater.refresh(payload: payload)
        guard savedTrips.contains(where: { $0.id == payload.id }) else { return }
        // A platform our server pushed to the Live Activity (with its "Platform changed"
        // alert) beats a scheduled or likely one from this fetch. Without this My Trips,
        // trip detail and shared links kept the old "Likely" platform after the alert.
        let displayed = (activity ?? trackingKindActivities().first { $0.attributes.sessionID == sessionID })?
            .content.state
        if !snapshot.fromPlatformConfirmed, displayed?.fromPlatformConfirmed == true,
           let pushed = displayed?.fromPlatformText?.trimmingCharacters(in: .whitespacesAndNewlines), !pushed.isEmpty {
            snapshot.fromPlatformText = pushed
            snapshot.fromPlatformConfirmed = true
        }
        if activeSessionID == sessionID {
            isInMotion = snapshot.isInMotion
            motionLabel = motionLabel(for: snapshot)
        }

        let refreshedPayload = mergedPayload(base: payload, snapshot: snapshot)
        if activeSessionID == sessionID {
            activeTrackingPayload = refreshedPayload
        }
        upsertSaved(refreshedPayload)
        Self.persistSession(payload: refreshedPayload, sessionID: sessionID)

        let resolvedActivity = activity
            ?? trackingKindActivities().first { $0.attributes.sessionID == sessionID }

        let previousLastPassed = max(
            lastKnownLastPassedIndex(for: sessionID),
            resolvedActivity?.content.state.lastPassedIndex ?? -1
        )
        var state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snapshot,
            payload: refreshedPayload,
            previousLastPassedIndex: previousLastPassed
        )
        state.observedAt = snapshot.lastLiveUpdateAt.map { min($0, fetchStartedAt) } ?? fetchStartedAt
        // Keep a confirmed (yellow) platform confirmed, including one a server push set.
        if resolvedActivity?.content.state.fromPlatformConfirmed == true { state.fromPlatformConfirmed = true }
        setLastKnownLastPassedIndex(state.lastPassedIndex, sessionID: sessionID)
        let content = ActivityContent(
            state: state,
            staleDate: LiveActivityClockPolicy.staleDate(
                departure: state.departureDate, arrival: state.arrivalDate, observedAt: snapshot.lastLiveUpdateAt),
            relevanceScore: LiveActivityContentStateBuilder.relevanceScore(
                departureDate: state.departureDate,
                arrivalDate: state.arrivalDate
            )
        )

        let previousDisplayState = resolvedActivity?.content.state
        let supersededByServer = LiveActivityContentStatePushPolicy.isSupersededByDisplayed(
            fetchStartedAt: fetchStartedAt,
            displayed: previousDisplayState
        )

        // A successful refresh with nothing new must still push the stale date out,
        // otherwise a healthy, unchanged trip flips to stale after two minutes.
        let extendsFreshness: Bool = {
            guard let current = resolvedActivity?.content.staleDate else { return true }
            guard let next = content.staleDate else { return false }
            return next.timeIntervalSince(current) >= 30
        }()

        if !supersededByServer,
           extendsFreshness
            || LiveActivityContentStatePushPolicy.hasMeaningfulChange(previous: previousDisplayState, next: state) {
            if let resolvedActivity {
                await resolvedActivity.update(content)
                if activeSessionID == sessionID {
                    trackedActivity = resolvedActivity
                }
            }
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

        await TrackedTripNotificationManager.shared.evaluate(
            snapshot: snapshot,
            payload: refreshedPayload,
            state: state
        )

        await dismissDuplicateTrackingActivities(for: sessionID)

        // Dismiss the Live Activity ~2 minutes after live destination arrival, but keep
        // the trip in My Trips → Current (greyed "Arrived") until the weekly prune.
        let destinationArrival = Self.effectiveDestinationArrival(for: refreshedPayload)
        if Date() >= destinationArrival.addingTimeInterval(2 * 60) {
            LiveActivityDebugTrace.logLifecycle(
                "End Live Activity after arrival grace (kept in Current)",
                detail: refreshedPayload.routeLabel
            )
            await completeSavedTripKeepingInCurrent(
                refreshedPayload,
                completedAt: max(Date(), snapshot.arrivalDate)
            )
        }
    }

    /// NextService + glance refresh for a saved row (no Live Activity side effects).
    private func refreshSavedTripFromAPI(_ payload: TripReminderPayload) async {
        let snapshot = await LiveActivityTripUpdater.refresh(payload: payload)
        guard savedTrips.contains(where: { $0.id == payload.id }) else { return }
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
            isExpress: base.isExpress,
            terminusStopCode: base.terminusStopCode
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
        // A few spaced refreshes while iOS still grants background time — improves
        // odds delay / progress notifications fire before suspend (BGAppRefresh alone
        // is too opportunistic to rely on).
        for pass in 0..<3 {
            await refreshAllTrackingLiveActivities()
            if pass < 2 {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
        if let payload = activeTrackingPayload {
            await TrackedTripNotificationManager.shared.refreshScheduledMilestones(for: payload)
        }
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

    /// Ask iOS to wake us soon for another refresh.
    /// BGAppRefresh is opportunistic only — closed-app freshness relies on ActivityKit push
    /// for the Live Activity itself; for saved (non-tracked) trips this is the only
    /// closed-app path for service alert / stop-skip notifications, so schedule it
    /// whenever there's anything worth re-checking — not just active live tracking.
    func scheduleBackgroundRefresh() {
        guard isTracking || Self.loadPersistedPayload() != nil || !savedTrips.isEmpty else { return }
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
            await self.endOrphanActivitiesIfNeeded()
            if self.isTracking {
                await self.refreshAllTrackingLiveActivities()
            }
            // Saved-but-not-tracked trips (free riders, or Pro riders who saved
            // without starting a Live Activity) only get checked here while the
            // app is closed — make sure they still get platform/alert pushes.
            await self.pruneArrivedSavedTrips()
            await self.evaluateStopSkipNotificationsForSavedTrips()
            await self.evaluateServiceAlertNotificationsForSavedTrips()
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
            if let tripID = tripID(fromSessionID: activity.attributes.sessionID),
               !savedTrips.contains(where: { $0.id == tripID }) {
                await endLiveActivity(forTripID: tripID, clearError: false)
            } else if now > activity.content.state.arrivalDate.addingTimeInterval(2 * 60) {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// Ends duplicate lock-screen cards for the same trip session only.
    private func dismissDuplicateTrackingActivities(for sessionID: String) async {
        let duplicates = trackingKindActivities().filter { $0.attributes.sessionID == sessionID }
        guard duplicates.count > 1 else { return }
        for activity in duplicates.dropFirst() {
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
    case offline

    var errorDescription: String? {
        switch self {
        case .premiumRequired:
            return String(localized: "GO transit watch Pro is required to track trains.")
        case .offline:
            return "You’re currently offline. Connect to the internet to track trains."
        }
    }
}

/// Slow future-trip polling without sleeping through entry into the boarding window.
enum TrackingRefreshCadence {
    static func interval(departures: [Date], now: Date) -> TimeInterval {
        guard let nearest = departures.map({ $0.timeIntervalSince(now) }).min(), nearest > 600 else {
            return TransitDataCache.liveActivityRefreshInterval
        }
        return min(60, nearest - 600)
    }
}
