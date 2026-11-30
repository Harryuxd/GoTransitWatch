import SwiftUI

struct TransitDestinationPin: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.width / 2
        let c = CGPoint(x: rect.midX, y: rect.minY + r)
        var path = Path()
        path.addArc(center: c, radius: r, startAngle: .degrees(155), endAngle: .degrees(25), clockwise: false)
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: c.x + r * 0.75, y: rect.minY + rect.height * 0.8))
        path.addQuadCurve(to: CGPoint(x: c.x + r * cos(.pi * 155 / 180), y: c.y + r * sin(.pi * 155 / 180)),
                          control: CGPoint(x: c.x - r * 0.75, y: rect.minY + rect.height * 0.8))
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: c.x - r * 0.33, y: c.y - r * 0.33, width: r * 0.66, height: r * 0.66))
        return path
    }
}
