//
//  SearchPlace.swift
//  Go Transit-Tracker
//
//  A place or GO stop chosen in Search, and the GO stops closest to it.
//

import CoreLocation
import Foundation

nonisolated extension SearchPlace {
    var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
}

/// A place and the GO stop used to reach it.
nonisolated struct SearchPlaceEndpoint: Equatable, Sendable {
    let place: SearchPlace
    let stop: PlaceStop
    var access: PlaceAccess
    /// Other stops the rider can switch to, closest first.
    let options: [PlaceStop]
    /// The rider switched stops, so the app leaves it alone.
    var isManual = false

    init(place: SearchPlace, stop: PlaceStop, options: [PlaceStop], isManual: Bool = false) {
        self.place = place
        self.stop = stop
        self.access = PlaceAccess(distance: stop.distance)
        self.options = options
        self.isManual = isManual
    }

    var stopName: String { stop.entry.name }
    var distance: Double { stop.distance }
    var stopLocation: (latitude: Double, longitude: Double)? { GOStopCoordinateDirectory.coordinate(forCode: stop.entry.code) }
}

nonisolated struct PlaceStop: Identifiable, Hashable, Sendable {
    let entry: GOStopEntry
    let distance: Double
    var id: String { entry.code }
}

nonisolated enum GOStopProximity {
    static let maxDistance: Double = 40_000
    /// A station or terminal this much further away is still the better stop.
    static let hubAllowance: Double = 400

    /// Closest first, one row per stop name.
    static func stops(near location: CLLocation, entries: [GOStopEntry], mode: RouteServiceMode = .both, limit: Int = 8,
                      coordinate: (String) -> (latitude: Double, longitude: Double)?) -> [PlaceStop] {
        var seen = Set<String>()
        return entries.compactMap { entry -> PlaceStop? in
            switch mode {
            case .trains: guard entry.kind.isRail else { return nil }
            case .buses: guard entry.kind.servesBus else { return nil }
            case .both: break
            }
            guard let point = coordinate(entry.code) else { return nil }
            let distance = location.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
            return distance <= maxDistance ? PlaceStop(entry: entry, distance: distance) : nil
        }
        .sorted { $0.distance < $1.distance }
        .filter { seen.insert($0.entry.name.lowercased()).inserted }
        .prefix(limit).map { $0 }
    }

    /// The stop to plan from: the closest, unless a hub is almost as close.
    static func best(of stops: [PlaceStop], excluding code: String? = nil) -> PlaceStop? {
        stops.filter { $0.entry.code != code }
            .min { $0.distance - ($0.entry.isHub ? hubAllowance : 0) < $1.distance - ($1.entry.isHub ? hubAllowance : 0) }
    }

    static func stops(near location: CLLocation, mode: RouteServiceMode = .both, limit: Int = 8) async -> [PlaceStop] {
        let catalog = GOStopSearchCatalog.shared
        return await Task.detached(priority: .userInitiated) {
            stops(near: location, entries: catalog.entries, mode: mode, limit: limit) { GOStopCoordinateDirectory.coordinate(forCode: $0) }
        }.value
    }

    static func text(forDistance metres: Double) -> String {
        if let minutes = NearbyBusStop.walkMinutes(forDistance: metres) {
            return String(localized: "About \(minutes) min walk", comment: "Estimated walking time to a bus stop, in minutes.")
        }
        return Measurement(value: metres, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
    }
}
