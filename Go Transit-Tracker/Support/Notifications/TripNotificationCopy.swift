import Foundation

enum TripNotificationCopy {
    static func departureTitle(for payload: TripReminderPayload, scheduled: Bool = false) -> String {
        if payload.mode == "bus" {
            return scheduled ? "Scheduled Bus Departure" : "Bus Departed"
        }
        return "Train Departed"
    }
}
