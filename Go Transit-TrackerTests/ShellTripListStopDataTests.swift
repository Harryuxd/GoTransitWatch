import XCTest
@testable import Go_Transit_Tracker

final class ShellTripListStopDataTests: XCTestCase {
    func testKitchenerUnionToBramaleaIsNotNonstopWhenPayloadOnlyHasEndpoints() {
        guard let from = GOStation.station(forStopCode: "UN"),
              let to = GOStation.station(forStopCode: "BE") else {
            XCTFail("Missing UN or BE in station catalog")
            return
        }

        let summary = ShellTripListStopData.stopsSummary(
            stopCodes: ["UN", "BE"],
            lineCode: "GT",
            from: from,
            to: to,
            isExpress: false
        )

        XCTAssertNotEqual(summary, "Nonstop")
        XCTAssertEqual(summary, "5 stops")
    }

    func testScheduleSpineWinsOverEndpointPair() {
        guard let from = GOStation.station(forStopCode: "UN"),
              let to = GOStation.station(forStopCode: "BE") else {
            XCTFail("Missing UN or BE in station catalog")
            return
        }

        let scheduleSpine = ["UN", "BL", "MD", "WE", "ET", "MA", "BE"]
        let summary = ShellTripListStopData.stopsSummary(
            stopCodes: scheduleSpine,
            lineCode: "GT",
            from: from,
            to: to,
            isExpress: false
        )

        XCTAssertEqual(summary, "5 stops")
    }
}
