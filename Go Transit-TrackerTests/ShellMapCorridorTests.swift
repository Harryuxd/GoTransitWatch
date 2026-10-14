import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class ShellMapCorridorTests: XCTestCase {
    func testCorridorIncludesEndpointsAndReversesWithDepartureDirection() throws {
        let stations = GOStation.stationsAlongLine("KI")
        XCTAssertGreaterThan(stations.count, 3)
        let from = stations[1], to = stations[3]
        let forward = ShellMapController.corridorStations(from: from, to: to, stations: stations)
        let reverse = ShellMapController.corridorStations(from: to, to: from, stations: stations)
        XCTAssertEqual(forward.map(\.stopCode), Array(stations[1...3]).map(\.stopCode))
        XCTAssertEqual(reverse.map(\.stopCode), forward.reversed().map(\.stopCode))
    }

    func testSwitchingFromUnionToUPReplacesNetworkAndEndpointLabels() {
        let controller = ShellMapController()
        controller.lineMode = .all
        let stations = UPStation.bundledDefaults.map { $0.asGOStation() }
        let from = stations.first!, to = stations.last!
        controller.showCorridor(from: from, to: to, lineCode: "UP", stations: stations)
        XCTAssertEqual(controller.visibleLineCodes, ["UP"])
        XCTAssertEqual(controller.focusPathLineCode, "UP")
        XCTAssertEqual(controller.focusStartLabel, from.routeHeadlineName)
        XCTAssertEqual(controller.focusEndLabel, to.routeHeadlineName)
        XCTAssertGreaterThanOrEqual(controller.focusPath.count, 2)
        let fits = controller.focusFitTrigger
        controller.showCorridor(from: from, to: to, lineCode: "UP", stations: stations)
        XCTAssertEqual(controller.focusFitTrigger, fits, "Unchanged board refreshes must not reset a rider’s zoom")
    }

    func testBusEndpointsDoNotDrawUnrelatedRailLines() {
        let controller = ShellMapController()
        let from = GOStation.transient(code: "test-from", name: "Bus origin", locationType: "Bus Stop")
        let to = GOStation.transient(code: "test-to", name: "Bus destination", locationType: "Bus Stop")
        XCTAssertEqual(ShellMapController.corridorStations(from: from, to: to, stations: []).map(\.stopCode), [from.stopCode, to.stopCode])
        controller.showCorridor(from: from, to: to, lineCode: nil, stations: [])
        XCTAssertTrue(controller.visibleLineCodes.isEmpty)
    }
}
