import XCTest
import MapKit
@testable import Go_Transit_Tracker

@MainActor
final class VehicleAlignmentTests: XCTestCase {
    let a = CLLocationCoordinate2D(latitude: 43, longitude: -79)
    let b = CLLocationCoordinate2D(latitude: 43, longitude: -78.999)
    let c = CLLocationCoordinate2D(latitude: 43.001, longitude: -78.999)

    func testUnionBusBoardRestoresRailSelection() {
        let controller = ShellMapController()
        let lines = controller.visibleLineCodes
        XCTAssertFalse(lines.isEmpty)
        controller.showsAllBuses = true
        XCTAssertTrue(controller.visibleLineCodes.isEmpty)
        controller.showsAllBuses = false
        XCTAssertEqual(controller.visibleLineCodes, lines)
    }

    func testTurningAtSmallFrameSteps() throws {
        let path = try XCTUnwrap(LiveBusPath(id: "turn", coordinates: [a,b,c]))
        let start = Date()
        var motion = LiveBusMotion(fix: .init(coordinate: a, time: start, course: 90, isInMotion: true), paths: [path])
        let time = start.addingTimeInterval(60)
        motion.receive(.init(coordinate: c, time: time, course: 0, isInMotion: true), paths: [path])
        for i in 1...2400 {
            motion.advance(to: time.addingTimeInterval(Double(i)/120), dt: 1.0/120)
        }
        XCTAssertGreaterThan(motion.displayed.latitude, b.latitude)
        XCTAssertEqual(try XCTUnwrap(motion.heading), 0, accuracy: 1)
    }

    func testProjectedBendAndTerminal() throws {
        let path = try XCTUnwrap(LiveBusPath(id: "rail", coordinates: [a,b,c]))
        let rail = ProjectedRail(path: path, along: path.project(b).along, origin: .zero) { coordinate in
            CGPoint(x: (coordinate.longitude - self.b.longitude)*10000, y: (self.b.latitude - coordinate.latitude)*20000)
        }
        XCTAssertEqual(try XCTUnwrap(rail.point(-33)).x, -33, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(rail.point(33)).y, -33, accuracy: 0.01)
        XCTAssertEqual(rail.point(0), .zero)
    }
}
