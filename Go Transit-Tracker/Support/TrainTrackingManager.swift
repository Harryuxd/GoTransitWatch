//
//  TrainTrackingManager.swift
//  Go Transit-Tracker
//
//  Starts a tracking Live Activity for a chosen trip, polls NextService +
//  ServiceataGlance for live status/motion, and updates the activity until
//  arrival or the user stops tracking.
//

import Foundation
import ActivityKit
import Combine
import UIKit

@MainActor
final class TrainTrackingManager: ObservableObject {
    static let shared = TrainTrackingManager()

    @Published private(set) var activeSessionID: String?
    @Published private(set) var lastError: String?
    @Published private(set) var isInMotion: Bool?
    @Published private(set) var motionLabel: String?

    private var pollTask: Task<Void, Never>?
    private var trackedPayload: TripReminderPayload?
    /// Keep a strong handle — looking up `Activity.activities` alone can miss updates.
    private var trackedActivity: Activity<TripReminderActivityAttributes>?
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid

    private init() {}

    var isTracking: Bool { activeSessionID != nil }

    func isTracking(tripID: String) -> Bool {
        activeSessionID == trackingSessionID(for: tripID)
    }

    func toggleTracking(for payload: TripReminderPayload) async {
        if isTracking(tripID: payload.id) {
            await stopTracking()
        } else {
            do {
                try await startTracking(for: payload)
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    func startTracking(for payload: TripReminderPayload) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw ReminderError.activitiesUnavailable
        }

        await stopTracking(clearError: false)

        let sessionID = trackingSessionID(for: payload.id)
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
        let state = contentState(from: snapshot, payload: payload)
        isInMotion = snapshot.isInMotion
        motionLabel = motionLabel(for: snapshot)

        let content = ActivityContent(
            state: state,
            staleDate: snapshot.arrivalDate.addingTimeInterval(15 * 60)
        )
        let activity = try Activity.request(attributes: attributes, content: content)

        trackedActivity = activity
        trackedPayload = payload
        activeSessionID = sessionID
        lastError = nil
        startPolling()
    }

    func stopTracking(clearError: Bool = true) async {
        pollTask?.cancel()
        pollTask = nil
        endBackgroundTaskIfNeeded()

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
        trackedPayload = nil
        isInMotion = nil
        motionLabel = nil
        if clearError { lastError = nil }
    }

    /// Call when the app returns to the foreground so polling resumes immediately.
    func handleSceneBecameActive() {
        guard isTracking else { return }
        if pollTask == nil {
            startPolling()
        } else {
            Task { await refreshActiveTracking() }
        }
    }

    private func trackingSessionID(for tripID: String) -> String {
        "track-\(tripID)"
    }

    private func startPolling() {
        pollTask?.cancel()
        // Unstructured task keeps running across view dismissals while the process is awake.
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshActiveTracking()
                let interval = TransitDataCache.liveRefreshInterval
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
        beginBackgroundTaskIfNeeded()
    }

    private func refreshActiveTracking() async {
        guard let payload = trackedPayload, let sessionID = activeSessionID else { return }

        if Date() > payload.arrivalDate.addingTimeInterval(10 * 60) {
            await stopTracking()
            return
        }

        let snapshot = await LiveActivityTripUpdater.refresh(payload: payload)
        isInMotion = snapshot.isInMotion
        motionLabel = motionLabel(for: snapshot)

        // Keep payload times in sync so the end-of-trip cutoff uses live arrival.
        let refreshedPayload = TripReminderPayload(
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
            stopCodes: payload.stopCodes ?? payload.resolvedStopCodes
        )
        trackedPayload = refreshedPayload

        let state = contentState(from: snapshot, payload: refreshedPayload)
        let content = ActivityContent(
            state: state,
            staleDate: snapshot.arrivalDate.addingTimeInterval(15 * 60)
        )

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

    private func contentState(
        from snapshot: LiveActivityTripUpdater.Snapshot,
        payload: TripReminderPayload
    ) -> TripReminderActivityAttributes.ContentState {
        let stopCodes = payload.resolvedStopCodes
        let lastPassed = LiveActivityStopProgress.lastPassedIndex(
            stopCodes: stopCodes,
            atStationCode: snapshot.atStationCode,
            prevStopCode: snapshot.prevStopCode,
            nextStopCode: snapshot.nextStopCode
        )
        return .tracking(
            routeLabel: payload.routeLabel,
            departureDate: snapshot.departureDate,
            arrivalDate: snapshot.arrivalDate,
            lineName: payload.lineName,
            lineCode: payload.lineCode,
            statusLabel: snapshot.statusLabel,
            statusDetail: snapshot.statusDetail,
            fromPlatformText: snapshot.fromPlatformText,
            toPlatformText: snapshot.toPlatformText,
            isInMotion: snapshot.isInMotion,
            atStationCode: snapshot.atStationCode,
            atStationName: snapshot.atStationName,
            stopCodes: stopCodes,
            lastPassedIndex: lastPassed
        )
    }

    private func motionLabel(for snapshot: LiveActivityTripUpdater.Snapshot) -> String? {
        if let isInMotion = snapshot.isInMotion {
            if isInMotion { return "Moving" }
            if let name = snapshot.atStationName, !name.isEmpty {
                return "At \(name)"
            }
            if let code = snapshot.atStationCode, !code.isEmpty {
                return "At \(code)"
            }
            return "Stopped"
        }
        return nil
    }

    // MARK: - Background keep-alive

    /// Extends process lifetime briefly when the user locks the phone so a few
    /// more API polls can land before iOS suspends the app.
    private func beginBackgroundTaskIfNeeded() {
        guard backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "TrainTrackingPoll") { [weak self] in
            self?.endBackgroundTaskIfNeeded()
        }
    }

    private func endBackgroundTaskIfNeeded() {
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }
}
