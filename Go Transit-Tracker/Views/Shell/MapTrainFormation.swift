import UIKit
import MapKit

/// Screen-space distances from the centre coupling, including camera pitch and rotation.
struct ProjectedRail {
    private let before: [CGPoint]
    private let after: [CGPoint]

    init(path: LiveBusPath, along: Double, origin: CGPoint,
         project: (CLLocationCoordinate2D) -> CGPoint?) {
        let next = path.nextVertex(after: along)
        func side(start: Int, step: Int) -> [CGPoint] {
            var points = [CGPoint.zero], index = start
            var length: CGFloat = 0
            while path.coordinates.indices.contains(index), length < 85 {
                guard let p = project(path.coordinates[index]) else { break }
                index += step
                let delta = CGPoint(x: p.x - origin.x, y: p.y - origin.y)
                let last = points[points.count - 1]
                let distance = hypot(delta.x - last.x, delta.y - last.y)
                guard distance > 0.01 else { continue }
                length += distance
                points.append(delta)
            }
            return points
        }
        before = side(start: next - 1, step: -1)
        after = side(start: next, step: 1)
    }

    static func trip(_ route: [CLLocationCoordinate2D], at fix: CLLocationCoordinate2D,
                     project: (CLLocationCoordinate2D) -> CGPoint?) -> ProjectedRail? {
        guard let path = LiveBusPath(id: "trip", coordinates: route), let origin = project(fix) else { return nil }
        let match = path.project(fix)
        guard match.offset < 5 else { return nil }
        return ProjectedRail(path: path, along: match.along, origin: origin, project: project)
    }

    func point(_ offset: CGFloat) -> CGPoint? {
        let side = offset < 0 ? before : after
        let other = offset < 0 ? after : before
        guard side.count > 1 else {
            guard other.count > 1 else { return nil }
            let p = other[1], scale = -abs(offset) / hypot(p.x, p.y)
            return CGPoint(x: p.x * scale, y: p.y * scale)
        }
        var remaining = abs(offset)
        for i in 1..<side.count {
            let a = side[i-1], b = side[i]
            let dx = b.x - a.x, dy = b.y - a.y, length = hypot(dx, dy)
            // Continue the last tangent for any cars beyond a terminal.
            if remaining <= length || i == side.count - 1 {
                return CGPoint(x: a.x + dx * remaining / length, y: a.y + dy * remaining / length)
            }
            remaining -= length
        }
        return nil
    }
}


/// Only exact feed counts get a formation. A missing or unusual count uses the locomotive.
enum MapTrainFormation: Int {
    case six = 6, ten = 10, twelve = 12

    init?(count: Int?) {
        guard let count else { return nil }
        self.init(rawValue: count)
    }

    private static let cab = UIImage(named: "GOMapCab")
    private static let coach = UIImage(named: "GOMapCoach")

    /// Draw around the GPS fix. Shared coupler points keep adjacent cars together on bends.
    /// Use heading only when no projected track is available.
    /// `width` is the car's roof width on screen; `wall` lifts the roof by that many
    /// points on a tilted map and fills the near side of each car in GO livery.
    func draw(in cg: CGContext, heading: Double, spacing: CGFloat,
              width: CGFloat = 8, wall: CGFloat = 0,
              project: ((CGFloat) -> CGPoint?)? = nil) {
        guard let cab = Self.cab, let coach = Self.coach else { return }
        let count = rawValue
        var joints: [CGPoint] = []
        if let project {
            for index in 0...count {
                guard let point = project(CGFloat(index - count / 2) * spacing) else { break }
                joints.append(point)
            }
        }
        cg.saveGState()
        defer { cg.restoreGState() }
        var baseAngle: CGFloat = 0
        if joints.count != count + 1 {
            baseAngle = heading - .pi / 2
            cg.rotate(by: baseAngle)
            joints = (0...count).map { CGPoint(x: CGFloat($0 - count / 2) * spacing, y: 0) }
        }
        UIGraphicsPushContext(cg)
        defer { UIGraphicsPopContext() }
        cg.interpolationQuality = .high
        cg.setShadow(offset: CGSize(width: 0, height: 1), blur: 1.5,
                     color: UIColor.black.withAlphaComponent(0.48).cgColor)
        for i in 0..<count {
            let a = joints[i], b = joints[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let length = hypot(dx, dy)
            let image = i == 0 || i == count - 1 ? cab : coach
            let carAngle = atan2(dy, dx) + (i == count - 1 ? .pi : 0)
            cg.saveGState()
            cg.translateBy(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            cg.rotate(by: carAngle)
            var roof = CGPoint.zero
            if wall > 0.75 {
                // Screen "up" in the car's own frame: the roof rises that way.
                let total = baseAngle + carAngle
                roof = CGPoint(x: -sin(total) * wall, y: -cos(total) * wall)
                // The long side nearer the viewer (lower on screen) is the one we see.
                let edge = cos(total) >= 0 ? width / 2 : -width / 2
                Self.drawSide(in: cg, from: CGPoint(x: -length / 2, y: edge),
                              to: CGPoint(x: length / 2, y: edge), rise: roof)
            }
            // Widen the model at marker scale so the roof and green shoulders stay visible.
            image.draw(in: CGRect(x: -length / 2 + roof.x, y: -width / 2 + roof.y, width: length, height: width))
            cg.restoreGState()
        }
    }

    private static let goGreen = UIColor(red: 0.29, green: 0.55, blue: 0.16, alpha: 1)
    private static let body = UIColor(white: 0.96, alpha: 1)
    private static let glass = UIColor(red: 0.12, green: 0.17, blue: 0.22, alpha: 1)

    /// The side wall of one bilevel car between its two bottom corners, raised by `rise`:
    /// white body, green skirt, and the lower and upper deck windows.
    private static func drawSide(in cg: CGContext, from start: CGPoint, to end: CGPoint, rise: CGPoint) {
        func band(_ low: CGFloat, _ high: CGFloat, inset: CGFloat = 0) -> CGPath {
            let along = CGPoint(x: (end.x - start.x) * inset, y: (end.y - start.y) * inset)
            let a = CGPoint(x: start.x + along.x, y: start.y + along.y)
            let b = CGPoint(x: end.x - along.x, y: end.y - along.y)
            let path = CGMutablePath()
            path.addLines(between: [
                CGPoint(x: a.x + rise.x * low, y: a.y + rise.y * low),
                CGPoint(x: b.x + rise.x * low, y: b.y + rise.y * low),
                CGPoint(x: b.x + rise.x * high, y: b.y + rise.y * high),
                CGPoint(x: a.x + rise.x * high, y: a.y + rise.y * high),
            ])
            path.closeSubpath()
            return path
        }
        cg.saveGState()
        cg.addPath(band(0, 1)); cg.setFillColor(body.cgColor); cg.fillPath()
        cg.setShadow(offset: .zero, blur: 0, color: nil)
        cg.addPath(band(0, 0.2)); cg.setFillColor(goGreen.cgColor); cg.fillPath()
        cg.addPath(band(0.28, 0.46, inset: 0.07)); cg.setFillColor(glass.cgColor); cg.fillPath()
        cg.addPath(band(0.58, 0.78, inset: 0.07)); cg.fillPath()
        cg.addPath(band(0, 1)); cg.setStrokeColor(UIColor.black.withAlphaComponent(0.25).cgColor)
        cg.setLineWidth(0.5); cg.strokePath()
        cg.restoreGState()
    }
}
