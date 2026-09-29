import XCTest
@testable import Go_Transit_Tracker

final class WidgetRouteSelectionTests: XCTestCase {
    func testResolved_rejectsSameStation() {
        let union = GOStation.station(forStopCode: "UN")!
        let resolved = WidgetRouteSelection.resolved(
            from: union,
            to: union,
            serviceScope: .trainsOnly
        )
        XCTAssertNotEqual(resolved.fromStation.stopCode, resolved.toStation.stopCode)
    }

    func testIsValidCorridor() {
        let un = GOStation.station(forStopCode: "UN")!
        let br = GOStation.station(forStopCode: "BR")!
        XCTAssertFalse(WidgetRouteSelection.isValidCorridor(from: un, to: un))
        XCTAssertTrue(WidgetRouteSelection.isValidCorridor(from: un, to: br))
    }
}
