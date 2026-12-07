import XCTest
import CoreLocation
@testable import Go_Transit_Tracker

@MainActor
final class TrainMapHeadingTests: XCTestCase {
    private let origin = CLLocationCoordinate2D(latitude: 43, longitude: -79)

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
