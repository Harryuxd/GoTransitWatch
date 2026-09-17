//
//  MapView.swift
//  Go Transit-Tracker
//
//  Full-screen dark map canvas with official GO line colors. Lime location
//  control floats above the tab bar (safe area). Station taps open
//  StationDetailSheet. User location renders as a dark-green disc with a lime
//  ring. No top nav bar — the map is edge-to-edge under the status bar.
//

import SwiftUI
import MapKit

struct MapLineOverlay: Identifiable {
    let id: String
    let lineCode: String
    let color: Color
    let coordinates: [CLLocationCoordinate2D]
}

struct MapStationPoint: Identifiable, Hashable {
    let id: String
    let stopCode: String
    let title: String
    let coordinate: CLLocationCoordinate2D
    let servedLines: [String]

    var markerColor: Color {
        if stopCode == "UN" {
            return Color.lime
        }

        if let firstLine = servedLines.first,
           let line = GOLine.find(code: firstLine) {
            return line.displayColor
        }

        return Color.lime
    }

    static func == (lhs: MapStationPoint, rhs: MapStationPoint) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
