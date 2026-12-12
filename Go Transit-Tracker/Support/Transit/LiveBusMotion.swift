//
//  LiveBusMotion.swift
//  Go Transit-Tracker
//
//  Keeps a live bus marker moving between GO's position fixes, which arrive about
//  once a minute. The bus is snapped to its route shape, carried forward at the
//  speed measured between its last two fixes, and eased onto each new fix rather
//  than jumping to it. Pure value types: the tracker owns the clock and the feed.
//

import CoreLocation
import MapKit

/// A route shape measured once, so a bus can be placed by distance along it.
struct LiveBusPath {
    let id: String
    let coordinates: [CLLocationCoordinate2D]
    private let points: [MKMapPoint]
    /// Metres from the start to each vertex.
    private let cumulative: [Double]

    var length: Double { cumulative.last ?? 0 }

    init?(id: String, coordinates: [CLLocationCoordinate2D]) {
        let valid = coordinates.filter { CLLocationCoordinate2DIsValid($0) && $0.latitude.isFinite && $0.longitude.isFinite }
        guard valid.count >= 2 else { return nil }
        self.id = id
        self.coordinates = valid
        points = valid.map(MKMapPoint.init)
        var running = 0.0
        var distances = [0.0]
        for (a, b) in zip(points, points.dropFirst()) {
            running += a.distance(to: b)
            distances.append(running)
        }
        cumulative = distances
    }

    /// Nearest point on the shape: metres along it, metres off it, and the bearing there.
    func project(_ coordinate: CLLocationCoordinate2D) -> (along: Double, offset: Double, bearing: Double) {
        let p = MKMapPoint(coordinate)
        var best = (along: 0.0, offset: Double.infinity, bearing: 0.0)
        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let lengthSquared = dx * dx + dy * dy
            guard lengthSquared > 0 else { continue }
            let t = min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
            let foot = MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)
            let offset = foot.distance(to: p)
            if offset < best.offset {
                let along = cumulative[i] + (cumulative[i + 1] - cumulative[i]) * t
                best = (along, offset, TrainMapHeading.bearing(from: coordinates[i], to: coordinates[i + 1]))
            }
        }
        return best
    }

    /// First vertex beyond the fix, so drawing only projects nearby track.
    func nextVertex(after distance: Double) -> Int {
        var low = 0, high = cumulative.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if cumulative[mid] <= distance { low = mid } else { high = mid }
        }
        return high
    }

    /// The point `along` metres from the start, and the bearing of the shape there.
    func point(at along: Double) -> (coordinate: CLLocationCoordinate2D, bearing: Double) {
        let distance = min(max(0, along), length)
        let high = nextVertex(after: distance), low = high - 1
        let span = cumulative[high] - cumulative[low]
        let t = span > 0 ? (distance - cumulative[low]) / span : 0
        let a = points[low], b = points[high]
        let point = MKMapPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        return (point.coordinate, TrainMapHeading.bearing(from: coordinates[low], to: coordinates[high]))
    }
}

/// One bus's motion between fixes.
struct LiveBusMotion {
    struct Fix {
        let coordinate: CLLocationCoordinate2D
        /// When the bus reported it (the feed's `ModifiedDate`).
        let time: Date
        let course: Double?
        let isInMotion: Bool
    }

    /// Farther than this from every shape, the bus moves in a straight line instead.
    static let snapMeters: Double = 150
    /// Never carry a bus forward further than this past its last fix.
    static let maxExtrapolation: TimeInterval = 75
    /// How quickly the marker closes on where the bus should be (seconds to ~63%).
    static let easing: TimeInterval = 2.5
    /// A gap this big is a new trip or a GPS reset: jump, don't glide.
    static let teleportMeters: Double = 3_000
    /// GO trains top out around 150 km/h; highway buses around 105.
    static let maxSpeed: Double = 45

    private(set) var latest: Fix
    private var previous: Fix?
    private var path: LiveBusPath?
    /// Metres along `path` at the latest fix.
    private var fixAlong: Double = 0
    /// Signed metres per second along `path` (or straight-line velocity when there is none).
    private var speed: Double = 0
    private var velocity: (east: Double, north: Double) = (0, 0)

    /// Where the marker is drawn now.
    private(set) var displayed: CLLocationCoordinate2D
    private(set) var heading: Double?
    private var displayedAlong: Double?

    var trackPosition: (path: LiveBusPath, along: Double)? {
        guard let path, let displayedAlong else { return nil }
        return (path, displayedAlong)
    }

    init(fix: Fix, paths: [LiveBusPath]) {
        latest = fix
        displayed = fix.coordinate
        heading = fix.course
        snap(paths: paths)
        if let path { displayedAlong = fixAlong; heading = path.point(at: fixAlong).bearing.adjusted(by: speed, course: fix.course) }
    }

    /// Takes a newer fix. Older or repeated fixes are ignored.
    mutating func receive(_ fix: Fix, paths: [LiveBusPath]) {
        guard fix.time > latest.time else { return }
        let oldPath = path?.id
        previous = latest
        latest = fix
        snap(paths: paths)
        if oldPath != path?.id { displayedAlong = path.map { $0.project(displayed).along } }
        let gap = MKMapPoint(displayed).distance(to: MKMapPoint(fix.coordinate))
        if gap > Self.teleportMeters {
            displayed = fix.coordinate
            displayedAlong = path == nil ? nil : fixAlong
        }
    }

    /// Re-snaps when the drawn shapes change (a different route was picked).
    mutating func updatePaths(_ paths: [LiveBusPath]) {
        let oldID = path?.id
        snap(paths: paths)
        if path?.id != oldID {
            displayedAlong = path.map { $0.project(displayed).along }
        }
    }

    /// Where the bus most likely is at `now`.
    func target(at now: Date) -> (along: Double?, coordinate: CLLocationCoordinate2D) {
        let elapsed = min(max(0, now.timeIntervalSince(latest.time)), Self.maxExtrapolation)
        if let path {
            let along = min(max(0, fixAlong + speed * elapsed), path.length)
            return (along, path.point(at: along).coordinate)
        }
        let p = MKMapPoint(latest.coordinate)
        let metersPerPoint = MKMetersPerMapPointAtLatitude(latest.coordinate.latitude)
        let moved = MKMapPoint(x: p.x + velocity.east * elapsed / metersPerPoint,
                               y: p.y - velocity.north * elapsed / metersPerPoint)
        return (nil, moved.coordinate)
    }

    /// Moves the drawn marker `dt` seconds towards where the bus should be at `now`.
    /// The marker never runs backwards along the shape for a small correction: it waits
    /// for the bus to catch up instead, which reads as the bus pausing at a stop.
    mutating func advance(to now: Date, dt: TimeInterval) {
        let goal = target(at: now)
        let blend = 1 - exp(-max(0, dt) / Self.easing)
        if let path, let goal = goal.along {
            let current = displayedAlong ?? goal
            var delta = goal - current
            let direction: Double = speed == 0 ? 0 : (speed > 0 ? 1 : -1)
            if direction != 0, delta * direction < 0, abs(delta) < 400 { delta = 0 }
            // Ease towards the goal, but at least keep pace with the bus so it never crawls.
            var step = delta * blend
            let pace = abs(speed) * dt
            if abs(step) < pace, abs(delta) > pace { step = delta > 0 ? pace : -pace }
            let along = current + step
            displayedAlong = along
            let point = path.point(at: along)
            displayed = point.coordinate
            // At 60 fps even a fast vehicle often moves less than half a metre.
            // Corrections to a GPS fix must not reverse a stopped vehicle.
            heading = point.bearing.adjusted(by: speed, course: latest.isInMotion ? latest.course ?? heading : heading)
        } else {
            let from = MKMapPoint(displayed), to = MKMapPoint(goal.coordinate)
            let next = MKMapPoint(x: from.x + (to.x - from.x) * blend, y: from.y + (to.y - from.y) * blend)
            if from.distance(to: next) > 0.5 { heading = TrainMapHeading.bearing(from: displayed, to: next.coordinate) }
            displayed = next.coordinate
            if heading == nil { heading = latest.course }
        }
    }

    /// Picks the shape the bus is riding and measures its speed along it.
    private mutating func snap(paths: [LiveBusPath]) {
        path = Self.bestPath(for: latest, paths: paths)
        speed = 0
        velocity = (0, 0)
        if let path {
            fixAlong = path.project(latest.coordinate).along
            if latest.isInMotion, let previous, let dt = interval(previous) {
                let previousAlong = path.project(previous.coordinate)
                if previousAlong.offset <= Self.snapMeters {
                    speed = max(-Self.maxSpeed, min(Self.maxSpeed, (fixAlong - previousAlong.along) / dt))
                }
            }
        } else if latest.isInMotion, let previous, let dt = interval(previous) {
            let metersPerPoint = MKMetersPerMapPointAtLatitude(latest.coordinate.latitude)
            let a = MKMapPoint(previous.coordinate), b = MKMapPoint(latest.coordinate)
            var east = (b.x - a.x) * metersPerPoint / dt, north = -(b.y - a.y) * metersPerPoint / dt
            let magnitude = hypot(east, north)
            if magnitude > Self.maxSpeed { east *= Self.maxSpeed / magnitude; north *= Self.maxSpeed / magnitude }
            velocity = (east, north)
        }
    }

    private func interval(_ previous: Fix) -> TimeInterval? {
        let dt = latest.time.timeIntervalSince(previous.time)
        return (15...300).contains(dt) ? dt : nil
    }

    /// The nearest shape, preferring one that runs the way the bus is heading
    /// (a picked route draws both directions over the same streets).
    static func bestPath(for fix: Fix, paths: [LiveBusPath]) -> LiveBusPath? {
        var best: (path: LiveBusPath, score: Double)?
        for path in paths {
            let projection = path.project(fix.coordinate)
            guard projection.offset <= snapMeters else { continue }
            var score = projection.offset
            if fix.isInMotion, let course = fix.course, course.isFinite {
                let diff = abs((projection.bearing - course + 540).truncatingRemainder(dividingBy: 360) - 180)
                if diff > 100 { score += snapMeters }
            }
            if best == nil || score < best!.score { best = (path, score) }
        }
        return best?.path
    }
}

private extension Double {
    /// A shape bearing, flipped when the bus runs against the shape's direction.
    func adjusted(by signedSpeed: Double, course: Double?) -> Double {
        if signedSpeed < 0 { return (self + 180).truncatingRemainder(dividingBy: 360) }
        if signedSpeed == 0, let course, course.isFinite {
            let diff = abs((self - course + 540).truncatingRemainder(dividingBy: 360) - 180)
            if diff > 100 { return (self + 180).truncatingRemainder(dividingBy: 360) }
        }
        return self
    }
}
