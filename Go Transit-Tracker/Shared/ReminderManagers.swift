import Foundation
import Combine
import UserNotifications
import EventKit
import ActivityKit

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
            return "Notifications are turned off for Go Transit-Tracker."
        case .calendarDenied:
            return "Calendar access is turned off for Go Transit-Tracker."
        case .activitiesUnavailable:
            return "Live Activities are unavailable on this device right now."
        case .premiumRequired:
            return "GO Rider Pro is required to create new trip reminders."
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
        loadStoredReminders()
        cleanupExpiredReminders()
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
        let reminderNotificationRequest = notificationRequest(
            for: payload,
            fireDate: fireDate,
            identifier: reminderID,
            kind: .leadTime
        )
        try await center.add(reminderNotificationRequest)

        let departureNotificationID = departureNotificationIdentifier(for: reminderID)
        let departureNotificationRequest = notificationRequest(
            for: payload,
            fireDate: payload.departureDate,
            identifier: departureNotificationID,
            kind: .departureNow
        )
        try await center.add(departureNotificationRequest)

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

        try await activateLiveActivity(for: newReminder)
        return "Reminder set for \(leadTime.minutes) minutes before departure"
    }

    func cleanupExpiredReminders() {
        let cutoff = Date().addingTimeInterval(-2 * 60 * 60)
        pendingReminders.removeAll { $0.payload.departureDate < cutoff }
        savePendingReminders()

        Task {
            await endExpiredActivities()
        }
    }

    func cancelReminder(id: String) async {
        center.removePendingNotificationRequests(withIdentifiers: [id, departureNotificationIdentifier(for: id)])
        let removedReminder = pendingReminders.first(where: { $0.id == id })
        pendingReminders.removeAll { $0.id == id }

        if removedReminder?.ownsLiveActivity == true {
            for activity in Activity<TripReminderActivityAttributes>.activities {
                if activity.attributes.reminderID == id {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }

            if var newest = pendingReminders.first {
                pendingReminders = pendingReminders.map { reminder in
                    var copy = reminder
                    copy.ownsLiveActivity = copy.id == newest.id
                    return copy
                }
                newest.ownsLiveActivity = true
                try? await activateLiveActivity(for: newest)
            }
        }

        savePendingReminders()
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

    private func requestNotificationAuthorizationIfNeeded() async throws -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            let options: UNAuthorizationOptions = [.alert, .sound, .badge]
            return try await center.requestAuthorization(options: options)
        @unknown default:
            return false
        }
    }

    private enum NotificationKind {
        case leadTime
        case departureNow
    }

    private func departureNotificationIdentifier(for reminderID: String) -> String {
        reminderID + "-departure"
    }

    private func notificationRequest(
        for payload: TripReminderPayload,
        fireDate: Date,
        identifier: String,
        kind: NotificationKind
    ) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        switch kind {
        case .leadTime:
            content.title = payload.routeLabel
        case .departureNow:
            content.title = "Departing now"
        }

        var bodyParts: [String]
        switch kind {
        case .leadTime:
            bodyParts = ["Departs at \(payload.departureSummary)", payload.lineName]
        case .departureNow:
            bodyParts = ["\(payload.routeLabel)", payload.lineName, "Leaves now"]
        }
        if let platformText = payload.platformText, !platformText.isEmpty {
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
        content.sound = .default
        if #available(iOS 15.0, *) {
            content.interruptionLevel = .timeSensitive
            content.relevanceScore = 1
        }
        content.userInfo = [
            "fromCode": payload.fromCode,
            "toCode": payload.toCode,
            "reminderID": identifier
        ]

        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }

    private func activateLiveActivity(for reminder: PendingTripReminder) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw ReminderError.activitiesUnavailable
        }

        for activity in Activity<TripReminderActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        let payload = reminder.payload
        let attributes = TripReminderActivityAttributes(
            reminderID: reminder.id,
            routeLabel: payload.routeLabel,
            fromName: payload.fromName,
            toName: payload.toName,
            lineName: payload.lineName,
            lineCode: payload.lineCode
        )

        let state = TripReminderActivityAttributes.ContentState(
            routeLabel: payload.routeLabel,
            departureDate: payload.departureDate,
            lineName: payload.lineName,
            lineCode: payload.lineCode,
            statusLabel: payload.statusLabel,
            statusDetail: payload.statusDetail,
            platformText: payload.platformText
        )

        let staleDate = payload.departureDate
        let content = ActivityContent(state: state, staleDate: staleDate)
        _ = try Activity.request(attributes: attributes, content: content)
    }

    private func endExpiredActivities() async {
        let cutoff = Date()
        for activity in Activity<TripReminderActivityAttributes>.activities {
            if activity.content.state.departureDate < cutoff {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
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
        event.endDate = payload.departureDate.addingTimeInterval(45 * 60)
        event.calendar = store.defaultCalendarForNewEvents
        event.notes = payload.notesText
        try store.save(event, span: .thisEvent)
        return "Added to Calendar"
    }

    private func requestAccessIfNeeded() async throws -> Bool {
        if #available(iOS 17.0, *) {
            return try await store.requestFullAccessToEvents()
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
