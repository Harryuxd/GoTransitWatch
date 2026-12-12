import XCTest
import UIKit
import CoreLocation
@testable import Go_Transit_Tracker

@MainActor
final class TrainMapHeadingTests: XCTestCase {
    private let origin = CLLocationCoordinate2D(latitude: 43, longitude: -79)

    func testFormationUsesExactLiveCountAndDrawsEveryCar() throws {
        for raw in [nil, "", "0", "8 cars", "14"] {
            XCTAssertNil(MapTrainFormation(count: TrainConsistArt.parseCars(raw)))
        }
        for count in [6, 10, 12] {
            let formation = try XCTUnwrap(MapTrainFormation(count: TrainConsistArt.parseCars("\(count) cars")))
            let width = 160
            let cg = try XCTUnwrap(CGContext(data: nil, width: width, height: 20, bitsPerComponent: 8,
                                           bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            cg.translateBy(x: 80, y: 10)
            formation.draw(in: cg, heading: .pi / 2, spacing: 12)
            let bytes = try XCTUnwrap(cg.data).assumingMemoryBound(to: UInt8.self)
            for slot in -6..<6 {
                let x = 80 + slot * 12 + 6
                let alpha = bytes[(10 * width + x) * 4 + 3]
                XCTAssertEqual(alpha > 128, (-count / 2..<count / 2).contains(slot), "Count \(count), slot \(slot)")
            }
        }
    }

    func testCourseAndStoppedHeading() {
        var heading = TrainMapHeading()
        XCTAssertEqual(heading.update(coordinate: origin, course: 95, isInMotion: true), 95)
        XCTAssertEqual(heading.update(coordinate: origin, course: 0, isInMotion: false), 95)
        XCTAssertEqual(heading.update(coordinate: origin, course: 270, isInMotion: true), 270)
    }

    func testStoppedFirstReportCanUseCourse() {
        var heading = TrainMapHeading()
        XCTAssertEqual(heading.update(coordinate: origin, course: 360, isInMotion: false), 0)
    }

    func testMissingCourseUsesMovementButIgnoresJitter() {
        var heading = TrainMapHeading()
        XCTAssertNil(heading.update(coordinate: origin, course: -1, isInMotion: true))
        let north = CLLocationCoordinate2D(latitude: 43.001, longitude: -79)
        XCTAssertEqual(heading.update(coordinate: north, course: nil, isInMotion: true)!, 0, accuracy: 0.01)
        XCTAssertEqual(heading.update(coordinate: CLLocationCoordinate2D(latitude: 43.001, longitude: -79.00001),
                                      course: .nan, isInMotion: true)!, 0, accuracy: 0.01)
    }

    func testRouteFallbackRespectsTravelOrderAndDistance() {
        let east = CLLocationCoordinate2D(latitude: 43, longitude: -78.99)
        XCTAssertEqual(TrainMapHeading.routeBearing(at: origin, route: [origin, east])!, 90, accuracy: 0.1)
        XCTAssertEqual(TrainMapHeading.routeBearing(at: origin, route: [east, origin])!, 270, accuracy: 0.1)
        XCTAssertNil(TrainMapHeading.routeBearing(at: CLLocationCoordinate2D(latitude: 44, longitude: -79), route: [origin, east]))
        XCTAssertNil(TrainMapHeading.routeBearing(at: origin, route: [origin, origin]))
    }
}
