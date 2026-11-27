//
//  RideLinks.swift
//  Go Transit-Tracker
//
//  Opens maps apps with both ends of a walk or drive filled in. Web links, so they
//  open the app when it's installed and the website when it isn't.
//

import MapKit
import UIKit

nonisolated struct RideEnd: Equatable, Sendable {
    let name: String
    let latitude: Double
    let longitude: Double
    /// The rider's own position: the app they open uses its own, live one.
    var isCurrentLocation = false

    var pair: String { "\(latitude),\(longitude)" }
}

nonisolated enum RideLinks {
    enum Travel: Sendable { case drive, walk }

    private static func link(_ base: String, _ items: [(String, String)]) -> URL? {
        var parts = URLComponents(string: base)
        parts?.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        return parts?.url
    }

    static func googleMaps(from: RideEnd, to: RideEnd, travel: Travel) -> URL? {
        var items = [("api", "1"), ("destination", to.pair), ("travelmode", travel == .walk ? "walking" : "driving")]
        // Left out, Google Maps starts from the rider.
        if !from.isCurrentLocation { items.append(("origin", from.pair)) }
        return link("https://www.google.com/maps/dir/", items)
    }

    /// Waze only starts from where the rider is.
    static func waze(to: RideEnd) -> URL? {
        link("https://waze.com/ul", [("ll", to.pair), ("navigate", "yes")])
    }

    @MainActor
    static func openAppleMaps(from: RideEnd, to: RideEnd, travel: Travel) {
        func item(_ end: RideEnd) -> MKMapItem {
            if end.isCurrentLocation { return .forCurrentLocation() }
            let item = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: end.latitude, longitude: end.longitude)))
            item.name = end.name
            return item
        }
        MKMapItem.openMaps(with: [item(from), item(to)], launchOptions: [
            MKLaunchOptionsDirectionsModeKey: travel == .walk ? MKLaunchOptionsDirectionsModeWalking : MKLaunchOptionsDirectionsModeDriving
        ])
    }
}
