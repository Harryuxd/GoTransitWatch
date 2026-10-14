import Foundation

enum ScheduleResumePolicy {
    /// A board that was showing Today follows Today across midnight. Explicit
    /// historical/future dates remain selected when the rider returns.
    static func serviceDate(selected: Date, previouslyActiveAt: Date, now: Date, calendar: Calendar = .current) -> Date {
        if calendar.isDate(selected, inSameDayAs: previouslyActiveAt),
           !calendar.isDate(previouslyActiveAt, inSameDayAs: now) {
            return calendar.startOfDay(for: now)
        }
        return selected
    }

    static func canSave(departure: Date, arrival: Date, now: Date = Date()) -> Bool {
        arrival > now && arrival > departure
    }
}
