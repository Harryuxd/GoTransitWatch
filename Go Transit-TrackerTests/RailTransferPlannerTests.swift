import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class RailTransferPlannerTests: XCTestCase {
    private func date(_ text: String) throws -> Date {
        try XCTUnwrap(TransitDateParser.parseAPIDateTime(text))
    }

    /// A `/Schedule/Line` train, as `GOTransitService.getRailGTFSJourneys` receives it.
    private func train(_ number: String, line: String, _ stops: [(String, String)]) -> BusRouteTrip {
        BusRouteTrip(lineCode: line, direction: "S", type: "T", number: number, display: nil,
                     stops: stops.enumerated().map { index, stop in
                         BusRouteStop(code: stop.0, order: index + 1, time: stop.1, sortingTime: nil, isMajor: false)
                     })
    }

    private func legs(_ trips: [BusRouteTrip], from: String, to: String) -> [RailTransferPlanner.LegTrain] {
        RailTransferPlanner.legTrains(in: GOBusGTFSSchedule.railJourneys(trips, from: from, to: to), from: from, to: to)
    }

    private func barrie(_ number: String, kingCity: String, union: String) -> BusRouteTrip {
        train(number, line: "BR", [("AU", "2026-10-21 06:00:00"), ("KC", kingCity),
                                   ("MP", "2026-10-21 06:26:00"), ("UN", union)])
    }

    private func kitchener(_ number: String, union: String, brampton: String) -> BusRouteTrip {
        train(number, line: "KI", [("UN", union), ("BL", "2026-10-21 07:20:00"), ("BR", brampton), ("KI", "2026-10-21 09:00:00")])
    }

    func testCrossLineStationsNeedUnionTransfer() {
        XCTAssertTrue(RailTransferPlanner.needsUnionTransfer(fromCode: "KC", toCode: "BR"))
        XCTAssertTrue(RailTransferPlanner.needsUnionTransfer(fromCode: "OA", toCode: "BR"))
        XCTAssertFalse(RailTransferPlanner.needsUnionTransfer(fromCode: "KC", toCode: "AU"), "same Barrie line")
        XCTAssertFalse(RailTransferPlanner.needsUnionTransfer(fromCode: "UN", toCode: "BR"), "Union is an endpoint")
        XCTAssertFalse(RailTransferPlanner.needsUnionTransfer(fromCode: "BR", toCode: "BR"))
    }

    func testLegTrainsAreTrimmedToTheRequestedStations() throws {
        let leg = try XCTUnwrap(legs([barrie("6606", kingCity: "2026-10-21 06:17:00", union: "2026-10-21 06:59:00")],
                                     from: "KC", to: "UN").first)
        XCTAssertEqual(leg.stops.map(\.code), ["KC", "MP", "UN"])
        XCTAssertEqual(leg.departure, try date("2026-10-21 06:17:00"))
        XCTAssertEqual(leg.arrival, try date("2026-10-21 06:59:00"))
    }

    func testConnectionHonoursMinimumTransferBuffer() throws {
        let first = legs([barrie("6606", kingCity: "2026-10-21 06:17:00", union: "2026-10-21 06:59:00")], from: "KC", to: "UN")
        let second = legs([
            kitchener("3105", union: "2026-10-21 07:05:00", brampton: "2026-10-21 07:45:00"), // 6 min: too tight
            kitchener("3107", union: "2026-10-21 07:09:00", brampton: "2026-10-21 07:49:00"), // exactly 10 min
            kitchener("3109", union: "2026-10-21 07:30:00", brampton: "2026-10-21 08:10:00")
        ], from: "UN", to: "BR")
        XCTAssertEqual(RailTransferPlanner.minimumTransferBuffer, 10 * 60)

        let pairs = RailTransferPlanner.pair(first: first, second: second)
        XCTAssertEqual(pairs.map(\.second.tripNumber), ["3107"])
    }

    func testOnlyLatestFirstTrainIsKeptForTheSameConnection() {
        let first = legs([
            barrie("6604", kingCity: "2026-10-21 05:47:00", union: "2026-10-21 06:29:00"),
            barrie("6606", kingCity: "2026-10-21 06:17:00", union: "2026-10-21 06:59:00"),
            barrie("6608", kingCity: "2026-10-21 06:47:00", union: "2026-10-21 07:29:00")
        ], from: "KC", to: "UN")
        let second = legs([
            kitchener("3107", union: "2026-10-21 07:10:00", brampton: "2026-10-21 07:50:00"),
            kitchener("3109", union: "2026-10-21 07:40:00", brampton: "2026-10-21 08:20:00")
        ], from: "UN", to: "BR")

        let pairs = RailTransferPlanner.pair(first: first, second: second)
        // 6604 and 6606 both make the 7:10; only 6606 is worth offering.
        XCTAssertEqual(pairs.map { "\($0.first.tripNumber)>\($0.second.tripNumber)" }, ["6606>3107", "6608>3109"])
    }

    func testNoConnectionWhenNoSecondTrainIsLeftToday() {
        let first = legs([barrie("6698", kingCity: "2026-10-21 22:50:00", union: "2026-10-21 23:32:00")], from: "KC", to: "UN")
        let second = legs([kitchener("3199", union: "2026-10-21 23:15:00", brampton: "2026-10-21 23:55:00")], from: "UN", to: "BR")
        XCTAssertTrue(RailTransferPlanner.pair(first: first, second: second).isEmpty)
    }

    func testNoConnectionBeyondMaximumWait() {
        let first = legs([barrie("6606", kingCity: "2026-10-21 06:17:00", union: "2026-10-21 06:59:00")], from: "KC", to: "UN")
        let second = legs([kitchener("3111", union: "2026-10-21 08:45:00", brampton: "2026-10-21 09:25:00")], from: "UN", to: "BR")
        XCTAssertTrue(RailTransferPlanner.pair(first: first, second: second).isEmpty)
    }

    func testOvernightConnectionAfterMidnight() throws {
        let first = legs([train("6698", line: "BR", [("KC", "2026-10-21 23:20:00"), ("UN", "2026-10-21 23:58:00")])],
                         from: "KC", to: "UN")
        // Service-day timetables write after-midnight trains as 24:xx.
        let second = legs([train("3199", line: "KI", [("UN", "2026-10-21 24:20:00"), ("BR", "2026-10-21 25:01:00")])],
                          from: "UN", to: "BR")

        let trip = try XCTUnwrap(RailTransferPlanner.trips(
            pairs: RailTransferPlanner.pair(first: first, second: second),
            now: try date("2026-10-21 12:00:00")
        ).first)
        XCTAssertEqual(trip.departDate, try date("2026-10-21 23:20:00"))
        XCTAssertEqual(trip.arrivalDate, try date("2026-10-22 01:01:00"))
        XCTAssertEqual(trip.duration, AppTheme.durationLabel(minutes: 101))
    }

    func testTripCarriesBothTrainLegsThroughUnion() throws {
        let first = legs([barrie("6606", kingCity: "2026-10-21 06:17:00", union: "2026-10-21 06:59:00")], from: "KC", to: "UN")
        let second = legs([kitchener("3107", union: "2026-10-21 07:10:00", brampton: "2026-10-21 07:50:00")], from: "UN", to: "BR")

        let trip = try XCTUnwrap(RailTransferPlanner.trips(
            pairs: RailTransferPlanner.pair(first: first, second: second),
            now: try date("2026-10-21 05:00:00")
        ).first)
        XCTAssertEqual(trip.mode, .train)
        XCTAssertFalse(trip.isMixedMode, "Routes shows train-only itineraries")
        XCTAssertEqual(trip.transferCount, 1)
        XCTAssertEqual(trip.legCompositionLabel, "2 trains")
        XCTAssertEqual(trip.tripNumber, "6606")
        XCTAssertEqual(trip.lineCode, "BR")
        XCTAssertEqual(trip.status, .scheduled)
        XCTAssertEqual(trip.departDate, try date("2026-10-21 06:17:00"))
        XCTAssertEqual(trip.arrivalDate, try date("2026-10-21 07:50:00"))

        let legs = try XCTUnwrap(trip.journeyLegs)
        XCTAssertEqual(legs.map(\.lineCode), ["BR", "KI"])
        XCTAssertEqual(legs.map(\.tripNumber), ["6606", "3107"])
        XCTAssertEqual(legs[0].boardStopCode, "KC")
        XCTAssertEqual(legs[0].alightStopCode, "UN")
        XCTAssertEqual(legs[1].boardStopCode, "UN")
        XCTAssertEqual(legs[1].alightStopCode, "BR")
        XCTAssertEqual(legs[0].intermediateStops.map(\.code), ["MP"])
        XCTAssertEqual(legs[1].intermediateStops.map(\.code), ["BL"])
        XCTAssertEqual(trip.timelineStops?.map(\.code), ["KC", "MP", "UN", "BL", "BR"])
    }

    func testRoutesOffersOtherLineDestinationsAfterSameLineOnes() throws {
        let kingCity = try XCTUnwrap(GOStation.station(forStopCode: "KC"))
        let destinations = ShellRouteSearch.validDestinations(from: kingCity).map(\.stopCode)
        let brampton = try XCTUnwrap(destinations.firstIndex(of: "BR"))
        let aurora = try XCTUnwrap(destinations.firstIndex(of: "AU"))
        XCTAssertLessThan(aurora, brampton)
        XCTAssertFalse(ShellRouteSearch.validDestinations(from: kingCity, lineScopeCode: "BR").map(\.stopCode).contains("BR"),
                       "a selected line keeps the list on that line")

        let bramptonStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        XCTAssertTrue(GORouteLineAlignment.isPlannable(from: kingCity, to: bramptonStation))
        XCTAssertNil(GORouteLineAlignment.effectiveLine(from: kingCity, to: bramptonStation, selectedLineCode: nil))
        XCTAssertEqual(ShellRouteSearch.alignedDestination(from: kingCity, currentTo: bramptonStation).stopCode, "BR")
    }
}
