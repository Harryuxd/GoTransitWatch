import Foundation
import Combine
import UserNotifications
import EventKit
import ActivityKit
import UIKit

//
//  ReminderManagers.swift
//  Schedules one time-sensitive leave-soon notification (stays until the user clears it),
//  an optional reminder Live Activity, and calendar events.
//

enum ReminderError: LocalizedError, Equatable {
    case departedTrip
    case pastReminder
    case notificationDenied
    case calendarDenied
    case activitiesUnavailable
    case premiumRequired

    var errorDescription: String? {
        switch self {
        case .departedTrip:
            return "This service has already departed."
        case .pastReminder:
            return "That reminder time has already passed."
        case .notificationDenied:
            return "Notifications are turned off for \(AppBranding.displayName)."
        case .calendarDenied:
            return "Calendar access is turned off for \(AppBranding.displayName)."
        case .activitiesUnavailable:
            return "Live Activities are unavailable on this device right now."
        case .premiumRequired:
            return "GO transit watch Pro is required for trip reminders and train tracking."
        }
    }
}

@MainActor
final class ReminderManager: ObservableObject {
    static let shared = ReminderManager()

    @Published private(set) var pendingReminders: [PendingTripReminder] = []

    private let defaults: UserDefaults
    private let center = UNUserNotificationCenter.current()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var liveActivityActivationTasks: [String: Task<Void, Never>] = [:]
    private var liveActivityUpdateTasks: [String: Task<Void, Never>] = [:]
    private var pushTokenTasks: [String: Task<Void, Never>] = [:]
    private var activeReminderActivities: [String: Activity<TripReminderActivityAttributes>] = [:]
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid

    private enum Keys {
        static let pendingReminders = "reminders.pending"
        static let activeReminderID = "reminders.activeID"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.registerNotificationCategories()
        loadStoredReminders()
        cleanupExpiredReminders()
        reconcileLiveActivityActivationTasks()
    }

    static func registerNotificationCategories() {
        // Categories mark reminder kinds; no custom actions — the delivered
        // banner stays in Notification Center until the user clears it.
        let leaveCategory = UNNotificationCategory(
            identifier: ReminderNotificationCategory.leaveSoon,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
        let trackedTripCategory = UNNotificationCategory(
            identifier: ReminderNotificationCategory.trackedTrip,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([
            leaveCategory,
            trackedTripCategory,
        ])
    }

    func scheduleReminder(for payload: TripReminderPayload, leadTime: ReminderLeadTime) async throws -> String {
        guard EntitlementManager.shared.hasAccess(to: .reminders) else {
            throw ReminderError.premiumRequired
        }

        guard payload.departureDate > Date() else {
            throw ReminderError.departedTrip
        }

        let fireDate = payload.departureDate.addingTimeInterval(TimeInterval(-leadTime.minutes * 60))
        guard fireDate > Date() else {
            throw ReminderError.pastReminder
        }

        let granted = try await requestNotificationAuthorizationIfNeeded()
        guard granted else {
            throw ReminderError.notificationDenied
        }

        let reminderID = payload.id + "-\(leadTime.minutes)"
        // Single time-sensitive notification; once delivered it stays until cleared.
        let reminderNotificationRequest = notificationRequest(
            for: payload,
            fireDate: fireDate,
            identifier: reminderID
        )
        try await center.add(reminderNotificationRequest)

        let newReminder = PendingTripReminder(
            id: reminderID,
            payload: payload,
            fireDate: fireDate,
            leadMinutes: leadTime.minutes,
            createdAt: Date(),
            ownsLiveActivity: true
        )

        pendingReminders = pendingReminders.map { existing in
            var reminder = existing
            reminder.ownsLiveActivity = false
            return reminder
        }
        pendingReminders.removeAll { $0.id == reminderID }
        pendingReminders.insert(newReminder, at: 0)
        savePendingReminders()
        reconcileLiveActivityActivationTasks()

        return "Reminder set for \(leadTime.minutes) minutes before departure"
    }

    func cleanupExpiredReminders() {
        let cutoff = Date().addingTimeInterval(-2 * 60 * 60)
        pendingReminders.removeAll { $0.payload.departureDate < cutoff }
        savePendingReminders()
        reconcileLiveActivityActivationTasks()

        Task {
            await endExpiredActivities()
        }
    }

    /// Resume Live Activity API polling when the app becomes active again.
    func handleSceneBecameActive() {
        cleanupExpiredReminders()
        for reminder in pendingReminders where reminder.ownsLiveActivity {
            let alreadyActive = Activity<TripReminderActivityAttributes>.activities.contains {
                $0.attributes.sessionID == reminder.id && $0.attributes.kind == .reminder
            }
            if alreadyActive {
                if let activity = Activity<TripReminderActivityAttributes>.activities.first(where: {
                    $0.attributes.sessionID == reminder.id && $0.attributes.kind == .reminder
                }) {
                    activeReminderActivities[reminder.id] = activity
                    observePushTokenUpdates(
                        activity: activity,
                        reminder: reminder,
                        attributes: activity.attributes,
                        contentState: activity.content.state
                    )
                }
                startLiveActivityPolling(for: reminder)
            }
        }
    }

    /// Scheduled reminder for this trip (any lead time), if still in the future.
    func activeReminder(forTripID tripID: String, now: Date = Date()) -> PendingTripReminder? {
        pendingReminders.first { $0.payload.id == tripID && $0.fireDate > now }
    }

    func cancelReminder(id: String) async {
        // Explicit cancel from Saved Reminders clears both pending and delivered.
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
        let removedReminder = pendingReminders.first(where: { $0.id == id })
        pendingReminders.removeAll { $0.id == id }
        liveActivityActivationTasks[id]?.cancel()
        liveActivityActivationTasks[id] = nil
        liveActivityUpdateTasks[id]?.cancel()
        liveActivityUpdateTasks[id] = nil
        await endLiveActivity(for: id)

        if removedReminder?.ownsLiveActivity == true {
            if let newest = pendingReminders.first {
                pendingReminders = pendingReminders.map { reminder in
                    var copy = reminder
                    copy.ownsLiveActivity = copy.id == newest.id
                    return copy
                }
            }
        }

        savePendingReminders()
        reconcileLiveActivityActivationTasks()
    }

    private func loadStoredReminders() {
        guard let data = defaults.data(forKey: Keys.pendingReminders),
              let reminders = try? decoder.decode([PendingTripReminder].self, from: data) else {
            pendingReminders = []
            return
        }
        pendingReminders = reminders
    }

    private func savePendingReminders() {
        if let data = try? encoder.encode(pendingReminders) {
            defaults.set(data, forKey: Keys.pendingReminders)
        }

        if let active = pendingReminders.first(where: \.ownsLiveActivity) {
            defaults.set(active.id, forKey: Keys.activeReminderID)
        } else {
            defaults.removeObject(forKey: Keys.activeReminderID)
        }
    }

    private func reconcileLiveActivityActivationTasks() {
        let candidateIDs = Set(pendingReminders.filter(\.ownsLiveActivity).map(\.id))
        for id in Array(liveActivityActivationTasks.keys) where !candidateIDs.contains(id) {
            liveActivityActivationTasks[id]?.cancel()
            liveActivityActivationTasks[id] = nil
        }

        for reminder in pendingReminders where reminder.ownsLiveActivity {
            scheduleLiveActivityActivation(for: reminder)
        }
    }

    private func scheduleLiveActivityActivation(for reminder: PendingTripReminder) {
        liveActivityActivationTasks[reminder.id]?.cancel()
        liveActivityActivationTasks[reminder.id] = Task { [weak self] in
            let delay = reminder.fireDate.timeIntervalSinceNow
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }

            guard !Task.isCancelled else { return }
            await self?.startLiveActivityIfDue(for: reminder.id)
        }
    }

    private func startLiveActivityIfDue(for reminderID: String) async {
        liveActivityActivationTasks[reminderID] = nil
        guard let reminder = pendingReminders.first(where: { $0.id == reminderID && $0.ownsLiveActivity }) else {
            return
        }

        let now = Date()
        guard reminder.fireDate <= now, reminder.payload.departureDate > now else {
            return
        }

        do {
            try await activateLiveActivity(for: reminder)
        } catch {
            #if DEBUG
            print("[ReminderManager] Live Activity could not start for \(reminderID): \(error.localizedDescription)")
            #endif
        }
    }

    private func requestNotificationAuthorizationIfNeeded() async throws -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            // Time-sensitive delivery is gated by the app entitlement + content.interruptionLevel,
            // not by the deprecated UNAuthorizationOptions.timeSensitive flag.
            let options: UNAuthorizationOptions = [.alert, .sound, .badge]
            return try await center.requestAuthorization(options: options)
        @unknown default:
            return false
        }
    }

    private func notificationRequest(
        for payload: TripReminderPayload,
        fireDate: Date,
        identifier: String
    ) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = payload.routeLabel
        var bodyParts = ["Departs at \(payload.departureSummary)", payload.lineName]
        if let raw = payload.platformText, !raw.isEmpty,
           let platformText = ShellPlatformChip.displayLabel(raw) {
            bodyParts.append(platformText)
        }
        let statusText: String
        if let detail = payload.statusDetail, !detail.isEmpty {
            statusText = "\(payload.statusLabel) \(detail)"
        } else {
            statusText = payload.statusLabel
        }
        bodyParts.append(statusText)
        content.body = bodyParts.joined(separator: " • ")
        content.sound = UNNotificationSound(named: UNNotificationSoundName("announcement-chime.caf"))
        content.categoryIdentifier = ReminderNotificationCategory.leaveSoon
        // Time-sensitive + high relevance: one alert that surfaces promptly and remains
        // in Notification Center until the user clears it (or cancels the reminder).
        content.interruptionLevel = .timeSensitive
        content.relevanceScore = 1
        content.userInfo = [
            "fromCode": payload.fromCode,
            "toCode": payload.toCode,
            "reminderID": identifier
        ]

        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }

    private func activateLiveActivity(for reminder: PendingTripReminder) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw ReminderError.activitiesUnavailable
        }

        // Don't kill an active train-tracking session for a leave reminder.
        for activity in Activity<TripReminderActivityAttributes>.activities
        where activity.attributes.kind == .reminder {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        activeReminderActivities.removeAll()

        let payload = reminder.payload
        let attributes = TripReminderActivityAttributes(
            sessionID: reminder.id,
            kind: .reminder,
            routeLabel: payload.routeLabel,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            fromName: payload.fromName,
            toName: payload.toName,
            lineName: payload.lineName,
            lineCode: payload.lineCode,
            tripNumber: payload.tripNumber,
            fireDate: reminder.fireDate, mode: payload.mode,
            journeyLegs: LiveActivityContentStateBuilder.journeyLegs(payload: payload)
        )

        // Seed with a live API snapshot so status/platform aren't frozen at schedule time.
        let snapshot = await LiveActivityTripUpdater.refresh(payload: payload)
        let state = LiveActivityContentStateBuilder.reminderState(
            snapshot: snapshot,
            payload: payload
        )

        let content = ActivityContent(state: state, staleDate: snapshot.departureDate.addingTimeInterval(30 * 60))
        let activity = try Activity.request(
            attributes: attributes,
            content: content,
            pushType: .token
        )
        activeReminderActivities[reminder.id] = activity
        observePushTokenUpdates(
            activity: activity,
            reminder: reminder,
            attributes: attributes,
            contentState: state
        )
        startLiveActivityPolling(for: reminder)
    }

    private func observePushTokenUpdates(
        activity: Activity<TripReminderActivityAttributes>,
        reminder: PendingTripReminder,
        attributes: TripReminderActivityAttributes,
        contentState: TripReminderActivityAttributes.ContentState
    ) {
        pushTokenTasks[reminder.id]?.cancel()
        pushTokenTasks[reminder.id] = Task {
            for await tokenData in activity.pushTokenUpdates {
                guard !Task.isCancelled else { return }
                let hex = LiveActivityPushJSON.hexString(from: tokenData)
                await LiveActivityPushSessionClient.register(
                    sessionID: reminder.id,
                    pushToken: hex,
                    kind: .reminder,
                    payload: reminder.payload,
                    attributes: attributes,
                    contentState: contentState
                )
            }
        }
    }

    /// Polls Metrolinx APIs and pushes ContentState updates until departure.
    private func startLiveActivityPolling(for reminder: PendingTripReminder) {
        liveActivityUpdateTasks[reminder.id]?.cancel()
        liveActivityUpdateTasks[reminder.id] = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let shouldContinue = await self.refreshReminderLiveActivity(id: reminder.id)
                guard shouldContinue else { return }
                let interval = TransitDataCache.liveActivityRefreshInterval
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
        beginBackgroundTaskIfNeeded()
    }

    @discardableResult
    private func refreshReminderLiveActivity(id: String) async -> Bool {
        guard let reminder = pendingReminders.first(where: { $0.id == id && $0.ownsLiveActivity }) else {
            liveActivityUpdateTasks[id]?.cancel()
            liveActivityUpdateTasks[id] = nil
            return false
        }

        // Stop updating shortly after departure — the leave-soon card is done.
        if Date() > reminder.payload.departureDate.addingTimeInterval(5 * 60) {
            await endLiveActivity(for: id)
            liveActivityUpdateTasks[id]?.cancel()
            liveActivityUpdateTasks[id] = nil
            endBackgroundTaskIfNeeded()
            return false
        }

        let snapshot = await LiveActivityTripUpdater.refresh(payload: reminder.payload)
        let state = LiveActivityContentStateBuilder.reminderState(
            snapshot: snapshot,
            payload: reminder.payload
        )
        let content = ActivityContent(
            state: state,
            staleDate: snapshot.departureDate.addingTimeInterval(30 * 60)
        )

        if let activity = activeReminderActivities[id] {
            await activity.update(content)
        } else if let activity = Activity<TripReminderActivityAttributes>.activities.first(where: {
            $0.attributes.sessionID == id && $0.attributes.kind == .reminder
        }) {
            activeReminderActivities[id] = activity
            await activity.update(content)
        }

        return true
    }

    private func endLiveActivity(for reminderID: String) async {
        liveActivityUpdateTasks[reminderID]?.cancel()
        liveActivityUpdateTasks[reminderID] = nil
        pushTokenTasks[reminderID]?.cancel()
        pushTokenTasks[reminderID] = nil

        await LiveActivityPushSessionClient.unregister(sessionID: reminderID)

        if let activity = activeReminderActivities.removeValue(forKey: reminderID) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        for activity in Activity<TripReminderActivityAttributes>.activities {
            if activity.attributes.sessionID == reminderID, activity.attributes.kind == .reminder {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func endExpiredActivities() async {
        let cutoff = Date()
        for activity in Activity<TripReminderActivityAttributes>.activities
        where activity.attributes.kind == .reminder {
            if activity.content.state.departureDate < cutoff {
                await activity.end(nil, dismissalPolicy: .immediate)
                activeReminderActivities.removeValue(forKey: activity.attributes.sessionID)
                liveActivityUpdateTasks[activity.attributes.sessionID]?.cancel()
                liveActivityUpdateTasks[activity.attributes.sessionID] = nil
            }
        }
    }

    private func beginBackgroundTaskIfNeeded() {
        guard backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "ReminderLiveActivityPoll") { [weak self] in
            Task { @MainActor in
                self?.endBackgroundTaskIfNeeded()
            }
        }
    }

    private func endBackgroundTaskIfNeeded() {
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }
}

@MainActor
final class CalendarManager {
    static let shared = CalendarManager()

    private let store = EKEventStore()

    func addDepartureEvent(for payload: TripReminderPayload) async throws -> String {
        guard payload.departureDate > Date() else {
            throw ReminderError.departedTrip
        }

        let granted = try await requestAccessIfNeeded()
        guard granted else {
            throw ReminderError.calendarDenied
        }

        let event = EKEvent(eventStore: store)
        event.title = payload.routeLabel
        event.startDate = payload.departureDate
        event.endDate = payload.arrivalDate > payload.departureDate
            ? payload.arrivalDate
            : payload.departureDate.addingTimeInterval(45 * 60)
        event.calendar = store.defaultCalendarForNewEvents
        event.notes = payload.notesText
        try store.save(event, span: .thisEvent)
        return "Added to Calendar"
    }

    private func requestAccessIfNeeded() async throws -> Bool {
        if #available(iOS 17.0, *) {
            return try await store.requestWriteOnlyAccessToEvents()
        } else {
            return try await withCheckedThrowingContinuation { continuation in
                store.requestAccess(to: .event) { granted, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: granted)
                    }
                }
            }
        }
    }
}
