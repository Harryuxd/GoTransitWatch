import XCTest
@testable import Go_Transit_Tracker

final class ShellTripListStopDataTests: XCTestCase {
    func testSharedTimeLabelsMatchAFreshFormatter() {
        let dates = [Date(timeIntervalSince1970: 1_784_118_600), Date(timeIntervalSince1970: 1_768_525_500)]
        for format in AppSettings.TimeFormat.allCases {
            let fresh = DateFormatter()
            fresh.locale = Locale(identifier: "en_CA_POSIX")
            fresh.dateFormat = format.dateFormat
            for date in dates {
                XCTAssertEqual(ShellTripListStopData.timeString(date, format: format), fresh.string(from: date))
            }
        }
    }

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
        XCTAssertFalse(ShellTripListStopData.canExpandStops(stopCodes: ["UN", "BE"], lineCode: "GT", from: from, to: to, isExpress: true))
        XCTAssertFalse(ShellTripListStopData.canExpandStops(stopCodes: nil, lineCode: "GT", from: from, to: to, isExpress: true))
    }

    func testExpressThreeStopPatternCanExpand() {
        let from = GOStation.station(forStopCode: "UN")!
        let to = GOStation.station(forStopCode: "BE")!
        let pattern = ["UN", "BL", "MD", "BE"]

        XCTAssertEqual(ShellTripListStopData.stopsSummary(stopCodes: pattern, lineCode: "GT", from: from, to: to, isExpress: true), "3 stops")
        XCTAssertTrue(ShellTripListStopData.canExpandStops(stopCodes: pattern, lineCode: "GT", from: from, to: to, isExpress: true))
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

    @MainActor
    func testUnionTransferSpineChangesColorAtUnion() {
        func leg(_ line: String, _ codes: [String]) -> GoViewModel.JourneyLeg {
            GoViewModel.JourneyLeg(mode: .train, lineCode: line, lineName: line, tripNumber: line,
                boardStopCode: codes.first, boardStopName: nil, alightStopCode: codes.last, alightStopName: nil,
                departDate: nil, arriveDate: nil,
                intermediateStops: codes.dropFirst().dropLast().map { .init(code: $0, name: $0, time: nil, isMajor: false) })
        }
        let legs = [leg("BR", ["AU", "KC", "UN"]), leg("GT", ["UN", "BL", "BR"])]
        let items = ["AU", "KC", "UN", "BL", "BR"].enumerated().map { index, code in
            ShellStopItem(id: "\(code)-\(index)", name: code, time: nil, isEndpoint: index == 0 || index == 4)
        }

        let tinted = ShellTripListStopData.tinted(items, legs: legs)

        let barrie = ShellTripLineColor.fill(for: "BR"), kitchener = ShellTripLineColor.fill(for: "GT")
        XCTAssertEqual(tinted.map(\.tint), [barrie, barrie, barrie, kitchener, kitchener])
        XCTAssertEqual(tinted.map(\.isTransfer), [false, false, true, false, false])
        // Endpoint-only rows still run from the first leg's color to the last's.
        let endpoints = ShellTripListStopData.tinted([items[0], items[4]], legs: legs)
        XCTAssertEqual(endpoints.map(\.tint), [barrie, kitchener])
        // Direct trips keep the single line color.
        XCTAssertNil(ShellTripListStopData.tinted(items, legs: [legs[0]]).first?.tint)
    }
}
