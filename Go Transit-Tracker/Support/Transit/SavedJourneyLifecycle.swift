import Foundation

/// A missing GPS feed must not disable the full journey's scheduled lifecycle.
enum SavedJourneyLifecycle {
    static func hasArrived(payload: TripReminderPayload, legCount: Int, now: Date) -> Bool {
        let status = DepartureStatus(fromString: payload.statusLabel)
        guard status != .cancelled else { return false }
        if now >= payload.arrivalDate { return true }
        // Only a direct train can report live arrival. A connection's first train
        // reaching its terminus does not mean the passenger finished the itinerary.
        return legCount <= 1 && payload.mode != "bus" && payload.statusLabel.localizedCaseInsensitiveContains("arrived")
    }
}
