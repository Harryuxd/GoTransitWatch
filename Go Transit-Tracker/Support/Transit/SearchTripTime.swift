//
//  SearchTripTime.swift
//  Go Transit-Tracker
//
//  When a searched trip should leave or arrive.
//

import Foundation

nonisolated enum SearchTripTime: Equatable, Sendable {
    case now
    case departAt(Date)
    case arriveBy(Date)

    var date: Date? {
        switch self {
        case .now: nil
        case .departAt(let date), .arriveBy(let date): date
        }
    }

    /// The day whose timetable answers this.
    func serviceDay(now: Date, calendar: Calendar = .current) -> Date {
        guard let date else { return calendar.startOfDay(for: now) }
        let day = calendar.startOfDay(for: date)
        // Arriving just after midnight means leaving the evening before.
        if case .arriveBy = self, calendar.component(.hour, from: date) < 4,
           let eve = calendar.date(byAdding: .day, value: -1, to: day), eve >= calendar.startOfDay(for: now) {
            return eve
        }
        return day
    }

    func allows(depart: Date, arrive: Date) -> Bool {
        switch self {
        case .now: true
        case .departAt(let date): depart >= date
        case .arriveBy(let date): arrive <= date
        }
    }

    /// Soonest first, or closest to the deadline first.
    func precedes(_ lhs: GoViewModel.GoTrip, _ rhs: GoViewModel.GoTrip) -> Bool {
        if case .arriveBy = self {
            return lhs.arrivalDate == rhs.arrivalDate ? lhs.departDate > rhs.departDate : lhs.arrivalDate > rhs.arrivalDate
        }
        return lhs.departDate < rhs.departDate
    }

    /// A time that has passed means "now".
    func current(at now: Date) -> SearchTripTime {
        date.map { $0 <= now } == true ? .now : self
    }
}
