import XCTest
@testable import Go_Transit_Tracker

final class ShellTripListStopDataTests: XCTestCase {
    func testEndpointOnlyPayloadDoesNotClaimTheCorridorStationCount() {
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
        XCTAssertEqual(summary, "Stops")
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

        XCTAssertEqual(summary, "6 stops")
    }
    func testThreeIntermediateStopsIncludesDestination() {
        let from = GOStation.station(forStopCode: "UN")!
        let to = GOStation.station(forStopCode: "BE")!
        XCTAssertEqual(ShellTripListStopData.stopsSummary(stopCodes: ["UN", "BL", "MD", "MA", "BE"], lineCode: "GT", from: from, to: to, isExpress: false), "4 stops")
        XCTAssertEqual(PassengerStopCount.includingDestination(intermediateStops: 3), 4)
    }

    func testDirectTripIsOneStopAndEmptyTimelineHasNoStops() {
        XCTAssertEqual(PassengerStopCount.total(in: ["origin", "destination"]), 1)
        XCTAssertEqual(PassengerStopCount.label(1), "1 stop")
        XCTAssertEqual(PassengerStopCount.total(in: [String]()), 0)
        XCTAssertEqual(PassengerStopCount.total(in: ["origin"]), 0)
    }

    func testSkippedStopsDoNotCountAsPassengerStops() {
        XCTAssertEqual(PassengerStopCount.total(in: ["origin", "skipped", "calling", "destination"], excluding: { $0 == "skipped" }), 2)
    }

    func testStopsRemainingIncludesDestinationUntilArrival() {
        XCTAssertEqual(PassengerStopCount.remaining(orderedStopCount: 5, lastPassedIndex: -1), 4)
        XCTAssertEqual(PassengerStopCount.remaining(orderedStopCount: 5, lastPassedIndex: 0), 4)
        XCTAssertEqual(PassengerStopCount.remaining(orderedStopCount: 5, lastPassedIndex: 3), 1)
        XCTAssertEqual(PassengerStopCount.remaining(orderedStopCount: 5, lastPassedIndex: 4), 0)
    }

    func testExpressEndpointPairDoesNotInventSkippedCorridorStops() {
        let from = GOStation.station(forStopCode: "UN")!
        let to = GOStation.station(forStopCode: "BE")!
        XCTAssertEqual(ShellTripListStopData.stopsSummary(stopCodes: ["UN", "BE"], lineCode: "GT", from: from, to: to, isExpress: true), "1 stop")
    }
    func testLoadedUnionBramaleaBramptonPatternOverridesSevenStopEstimate() {
        let stops = ["Union", "Bramalea", "Brampton"].enumerated().map { index, name in
            ShellStopItem(id: name, name: name, time: nil, isEndpoint: index != 1)
        }
        XCTAssertEqual(ShellTripListStopData.resolvedStopsSummary(loadedStops: stops, fallback: "7 stops"), "2 stops")
        XCTAssertEqual(ShellTripListStopData.resolvedStopsSummary(loadedStops: nil, fallback: "Stops"), "Stops")
    }

    func testLoadedSpineExcludesSkippedStationsFromCount() {
        let stops = ["Union", "Skipped", "Bramalea", "Brampton"].enumerated().map { index, name in
            ShellStopItem(id: name, name: name, time: nil, isEndpoint: index == 0 || index == 3, isNotStopping: index == 1)
        }
        XCTAssertEqual(ShellTripListStopData.resolvedStopsSummary(loadedStops: stops, fallback: "7 stops"), "2 stops")
    }

}
