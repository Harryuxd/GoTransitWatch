//
//  TripDetailSelection.swift
//  Go Transit-Tracker
//
//  Active selection driving trip detail presentation across the app and shell overlays.
//

import Foundation

struct TripDetailSelection: Identifiable, Hashable {
    let id: String
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    var focusServiceAlerts: Bool = false

    static func == (lhs: TripDetailSelection, rhs: TripDetailSelection) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
