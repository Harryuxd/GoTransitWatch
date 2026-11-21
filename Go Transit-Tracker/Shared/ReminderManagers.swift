import Foundation
import Combine
import UserNotifications
import EventKit
import ActivityKit

//
//  ReminderManagers.swift
//  Schedules one time-sensitive leave-soon notification (stays until the user clears it),
//  and calendar events.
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
            return String(localized: "This service has already departed.", comment: "Error when trying to set a reminder for a trip that already left")
        case .pastReminder:
            return String(localized: "That reminder time has already passed.", comment: "Error when the chosen reminder time is in the past")
        case .notificationDenied:
            return String(localized: "Notifications are turned off for \(AppBranding.displayName).", comment: "Error when notifications are disabled. Do not translate the app name.")
        case .calendarDenied:
            return String(localized: "Calendar access is turned off for \(AppBranding.displayName).", comment: "Error when calendar access is disabled. Do not translate the app name.")
        case .activitiesUnavailable:
            return String(localized: "Live Activities are unavailable on this device right now.", comment: "Error when Live Activities cannot be used on the device")
        case .premiumRequired:
            return String(localized: "GO transit watch Pro is required for trip reminders and train tracking.", comment: "Error when a Pro subscription is required. Keep 'GO transit watch Pro' untranslated.")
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
    private enum Keys {
        static let pendingReminders = "reminders.pending"
        static let activeReminderID = "reminders.activeID"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.registerNotificationCategories()
        loadStoredReminders()
        cleanupExpiredReminders()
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
        try await NotificationBadgeCoordinator.shared.add(reminderNotificationRequest)

        let newReminder = PendingTripReminder(
            id: reminderID,
            payload: payload,
            fireDate: fireDate,
            leadMinutes: leadTime.minutes,
            createdAt: Date(),
            ownsLiveActivity: false
        )

        pendingReminders.removeAll { $0.id == reminderID }
        pendingReminders.insert(newReminder, at: 0)
        savePendingReminders()

        return String(localized: "Reminder set for \(leadTime.label) before departure", comment: "Confirmation that a reminder was set, e.g. 'Reminder set for 15 minutes before departure'")
    }

    func cleanupExpiredReminders() {
        let cutoff = Date().addingTimeInterval(-2 * 60 * 60)
        pendingReminders.removeAll { $0.payload.departureDate < cutoff }
        savePendingReminders()

        Task {
            await endLegacyReminderActivities()
        }
    }

    /// Clear reminder activities created by older versions when returning to the app.
    func handleSceneBecameActive() {
        cleanupExpiredReminders()
    }

    /// Scheduled reminder for this trip (any lead time), if still in the future.
    func activeReminder(forTripID tripID: String, now: Date = Date()) -> PendingTripReminder? {
        pendingReminders.first { $0.payload.id == tripID && $0.fireDate > now }
    }

    func cancelReminder(id: String) async {
        // Explicit cancel from Saved Reminders clears both pending and delivered.
        NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
        pendingReminders.removeAll { $0.id == id }
        await endLegacyReminderActivities()

        savePendingReminders()
    }

    private func loadStoredReminders() {
        guard let data = defaults.data(forKey: Keys.pendingReminders),
              let reminders = try? decoder.decode([PendingTripReminder].self, from: data) else {
            pendingReminders = []
            return
        }
        // Keep old saved reminders and their scheduled notifications, but retire
        // Live Activity ownership persisted by earlier app versions.
        pendingReminders = reminders.map { reminder in
            var copy = reminder
            copy.ownsLiveActivity = false
            return copy
        }
    }

    private func savePendingReminders() {
        if let data = try? encoder.encode(pendingReminders) {
            defaults.set(data, forKey: Keys.pendingReminders)
        }

        defaults.removeObject(forKey: Keys.activeReminderID)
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

    func notificationRequest(
        for payload: TripReminderPayload,
        fireDate: Date,
        identifier: String
    ) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.badge = 1
        content.title = payload.routeLabel
        var bodyParts = [String(localized: "Departs at \(payload.departureSummary)", comment: "Reminder body fragment with departure time"), payload.lineName]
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

    private func endLegacyReminderActivities() async {
        // Tracking uses the same attributes type: only retire reminder sessions.
        for activity in Activity<TripReminderActivityAttributes>.activities
        where activity.attributes.kind == .reminder {
            await activity.end(nil, dismissalPolicy: .immediate)
            await LiveActivityPushSessionClient.unregister(sessionID: activity.attributes.sessionID)
        }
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
        return String(localized: "Added to Calendar", comment: "Confirmation that a trip was added to the system calendar")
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
