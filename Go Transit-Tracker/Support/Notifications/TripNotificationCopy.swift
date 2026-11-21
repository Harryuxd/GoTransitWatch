import Foundation

enum TripNotificationCopy {
    static func departureTitle(for payload: TripReminderPayload, scheduled: Bool = false) -> String {
        if payload.mode == "bus" {
            return scheduled
                ? String(localized: "Scheduled Bus Departure", comment: "Notification title for an upcoming scheduled bus departure")
                : String(localized: "Bus Departed", comment: "Notification title when a bus has departed")
        }
        return String(localized: "Train Departed", comment: "Notification title when a train has departed")
    }
}
