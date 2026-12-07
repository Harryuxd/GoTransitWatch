import CoreLocation
import MapKit

/// Retains direction across stopped updates and ignores small GPS movements.
struct TrainMapHeading {
    private(set) var degrees: Double?
    private var previousCoordinate: CLLocationCoordinate2D?

    mutating func update(coordinate: CLLocationCoordinate2D, course: Double?, isInMotion: Bool?) -> Double? {
        defer { previousCoordinate = coordinate }
        if isInMotion == false, degrees != nil { return degrees }
        if let course, course.isFinite, (0...360).contains(course) {
            degrees = course.truncatingRemainder(dividingBy: 360)
        } else if isInMotion != false, let previousCoordinate,
                  CLLocation(latitude: previousCoordinate.latitude, longitude: previousCoordinate.longitude)
                    .distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) >= 25 {
            degrees = Self.bearing(from: previousCoordinate, to: coordinate)
        }
        return degrees
    }

    static func bearing(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> Double {
        let lat1 = from.latitude * .pi / 180, lat2 = to.latitude * .pi / 180
        let delta = (to.longitude - from.longitude) * .pi / 180
        let angle = atan2(sin(delta) * cos(lat2), cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(delta))
        return (angle * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Initial fallback follows the trip-ordered track, including when first seen stopped.
    static func routeBearing(at coordinate: CLLocationCoordinate2D, route: [CLLocationCoordinate2D]) -> Double? {
        let point = MKMapPoint(coordinate)
        var closest = Double.infinity
        var result: Double?
        for (start, end) in zip(route, route.dropFirst()) {
            let a = MKMapPoint(start), b = MKMapPoint(end)
            let dx = b.x - a.x, dy = b.y - a.y
            let lengthSquared = dx * dx + dy * dy
            guard lengthSquared > 0 else { continue }
            let t = min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
            let distance = hypot(point.x - a.x - t * dx, point.y - a.y - t * dy)
            if distance < closest {
                closest = distance
                result = bearing(from: start, to: end)
            }
        }
        // Do not infer direction from a passenger corridor far away from the train.
        guard closest.isFinite, closest * MKMetersPerMapPointAtLatitude(coordinate.latitude) <= 1_200 else { return nil }
        return result
    }
}
