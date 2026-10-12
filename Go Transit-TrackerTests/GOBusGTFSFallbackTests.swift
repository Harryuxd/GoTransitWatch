import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class GOBusGTFSFallbackTests: XCTestCase {
    private func date(_ raw: String) throws -> Date { try XCTUnwrap(TransitDateParser.parseAPIDateTime(raw)) }
    private func feed() throws -> Data {
        let bundle = Bundle(for: Self.self)
        let url = bundle.url(forResource: "go_holiday_bus_gtfs", withExtension: "zip", subdirectory: "TestFixtures")
            ?? bundle.url(forResource: "go_holiday_bus_gtfs", withExtension: "zip")
        return try Data(contentsOf: XCTUnwrap(url))
    }

    func testHolidayFeedFindsTodays15And47InsteadOfTomorrowsFirstDeparture() throws {
        let trips = try GOBusGTFSSchedule.parse(data: feed(), date: date("2026-10-12 00:00:00"))
        let earliest = try date("2026-10-12 16:40:00")
        let directConnectionRoutes = trips.filter { ["15", "47"].contains(String($0.lineCode.prefix(while: { $0.isNumber }))) }
        let options = BusConnectionPlanner.plan(trips: directConnectionRoutes, from: "02617", to: "00132",
            earliest: earliest, latest: earliest.addingTimeInterval(8 * 3600))
        let first = try XCTUnwrap(options.first)
        XCTAssertEqual(first.departDate, try date("2026-10-12 17:26:00"))
        XCTAssertEqual(first.journeyLegs?.map(\.lineCode), ["15", "47"])
        XCTAssertEqual(first.arrivalDate, try date("2026-10-12 19:15:00"))
        XCTAssertTrue(options.allSatisfy { $0.departDate >= earliest })
    }

    func testGTFSUsesServiceDateAndPreservesAfterMidnightStops() throws {
        let trips = try GOBusGTFSSchedule.parse(data: feed(), date: date("2026-10-12 00:00:00"))
        XCTAssertTrue(trips.contains { $0.stops.contains { $0.time?.hasPrefix("2026-10-13") == true } })
        XCTAssertTrue(try GOBusGTFSSchedule.parse(data: feed(), date: date("2026-10-13 00:00:00")).isEmpty)
        XCTAssertEqual(GOBusGTFSSchedule.transitSeconds("24:15:00"), 87300)
        XCTAssertNil(GOBusGTFSSchedule.transitSeconds("17:75:00"))
    }

    private final class EmptyAPIService: GOTransitService {
        let fallback: [BusRouteTrip]
        init(fallback: [BusRouteTrip]) { self.fallback = fallback; super.init() }
        override func getStopDestinations(stopCode: String, from: String, to: String) async throws -> StopDestinationsResponse {
            try JSONDecoder().decode(StopDestinationsResponse.self, from: Data(#"{"Stop":{"Line":[{"Code":"15","Direction":"E","DestinationStop":"00132"}]}}"#.utf8))
        }
        override func getScheduleByLine(date: String, lineCode: String, direction: String) async throws -> ScheduleLineResponse {
            try JSONDecoder().decode(ScheduleLineResponse.self, from: Data(#"{"Lines":null}"#.utf8))
        }
        override func getBusGTFSFallback(for date: Date) async throws -> [BusRouteTrip] { fallback }
    }

    func testEmptyOpenDataScheduleInvokesOfficialGTFSFallback() async throws {
        let day = try date("2026-10-12 00:00:00")
        let trips = try GOBusGTFSSchedule.parse(data: feed(), date: day)
        let results = await BusConnectionPlanner.load(service: EmptyAPIService(fallback: trips), date: day, from: "02617", to: "00132", now: try date("2026-10-12 16:40:00"))
        XCTAssertTrue(results.contains { $0.journeyLegs?.map(\.lineCode) == ["15", "16", "40C"] })
    }
    func testGOWebsite1726JourneyUsesTwoWalkingTransfersAndArrivesAt1910() throws {
        let trips = try GOBusGTFSSchedule.parse(data: feed(), date: date("2026-10-12 00:00:00"))
        let start = try date("2026-10-12 17:00:00")
        let options = BusConnectionPlanner.plan(trips: trips, from: "02617", to: "00132",
            earliest: start, latest: start.addingTimeInterval(8 * 3600))
        let first = try XCTUnwrap(options.first)
        XCTAssertEqual(first.departDate, try date("2026-10-12 17:26:00"))
        XCTAssertEqual(first.arrivalDate, try date("2026-10-12 19:10:00"))
        let legs = try XCTUnwrap(first.journeyLegs)
        XCTAssertEqual(legs.map(\.lineCode), ["15", "16", "40C"])
        XCTAssertEqual(legs.map(\.boardStopCode), ["02617", "00732", "01004"])
        XCTAssertEqual(legs.map(\.alightStopCode), ["02620", "01011", "00132"])
        XCTAssertEqual(legs[0].arriveDate, try date("2026-10-12 17:55:00"))
        XCTAssertEqual(legs[1].departDate, try date("2026-10-12 18:08:00"))
        XCTAssertEqual(legs[1].arriveDate, try date("2026-10-12 18:13:00"))
        XCTAssertEqual(legs[2].departDate, try date("2026-10-12 18:21:00"))
    }

    func testWalkingTransfersDoNotAllowUncatchableConnections() throws {
        let all = try GOBusGTFSSchedule.parse(data: feed(), date: date("2026-10-12 00:00:00"))
        let trips = all.filter { $0.lineCode == "15" || $0.lineCode == "40C" || $0.lineCode == "16" }.map { trip in
            guard trip.lineCode == "16" else { return trip }
            return BusRouteTrip(lineCode: trip.lineCode, direction: trip.direction, type: trip.type,
                number: trip.number, display: trip.display, stops: trip.stops.map { stop in
                    BusRouteStop(code: stop.code, order: stop.order,
                        time: stop.code == "00732" ? "2026-10-12 17:56:00" : stop.time,
                        sortingTime: stop.code == "00732" ? "2026-10-12 17:56:00" : stop.sortingTime,
                        isMajor: stop.isMajor)
                })
        }
        let start = try date("2026-10-12 17:00:00")
        let results = BusConnectionPlanner.plan(trips: trips, from: "02617", to: "00132", earliest: start,
            latest: start.addingTimeInterval(8 * 3600))
        XCTAssertFalse(results.contains { $0.journeyLegs?.map(\.lineCode) == ["15", "16", "40C"] })
    }

}
