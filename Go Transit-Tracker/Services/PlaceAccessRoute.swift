//
//  PlaceAccessRoute.swift
//  Go Transit-Tracker
//
//  Apple Maps' way between a place and a GO stop, for the map and a real travel time.
//

import MapKit

struct PlaceAccessRoute {
    let coordinates: [CLLocationCoordinate2D]
    let minutes: Int

    static func load(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D, mode: PlaceAccess.Mode) async -> PlaceAccessRoute? {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = mode == .walk ? .walking : .automobile
        guard let route = try? await MKDirections(request: request).calculate().routes.first else { return nil }
        let line = route.polyline
        var points = Array(repeating: kCLLocationCoordinate2DInvalid, count: line.pointCount)
        line.getCoordinates(&points, range: NSRange(location: 0, length: line.pointCount))
        return PlaceAccessRoute(coordinates: points, minutes: max(1, Int((route.expectedTravelTime / 60).rounded(.up))))
    }
}
