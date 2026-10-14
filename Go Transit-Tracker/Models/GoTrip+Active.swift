//
//  GoTrip+Active.swift
//  Go Transit-Tracker
//
//  Trip active state helpers and departure visibility grace period.
//

import Foundation

extension GoViewModel.GoTrip {
    static let boardingVisibilityGrace: TimeInterval = 20 * 60

    func isActive(now: Date = Date()) -> Bool {
        if status == .cancelled { return false }
        if status == .boarding { return true }
        if arrivalDate <= now { return false }
        if departDate > now { return true }
        return now.timeIntervalSince(departDate) <= Self.boardingVisibilityGrace
    }
}

/// Backward compatibility namespace for `GoTripList.isActiveTrip`.
enum GoTripList {
    static let boardingVisibilityGrace: TimeInterval = GoViewModel.GoTrip.boardingVisibilityGrace

    static func isActiveTrip(_ trip: GoViewModel.GoTrip, now: Date) -> Bool {
        trip.isActive(now: now)
    }
}
