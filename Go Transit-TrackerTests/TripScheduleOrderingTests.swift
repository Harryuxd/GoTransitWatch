import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class TripScheduleOrderingTests: XCTestCase {
    private func date(_ raw: String) throws -> Date {
        try XCTUnwrap(TransitDateParser.parseAPIDateTime(raw))
    }

    func test3539ClockSortedFeedBecomesFullOvernightRoute() throws {
        let data = try TestFixtures.data(named: "trip_3539_unordered_midnight")
        for reference in ["2026-10-16 00:00:00", "2026-10-16 23:34:00"] {
            let stops = try TripDetailScheduleStopParser.parse(from: data, referenceDate: date(reference))
            XCTAssertEqual(stops.map(\.code), ["UN", "BL", "MD", "WE", "ET", "MA", "BE", "BR", "MO"])
            XCTAssertEqual(stops.first?.time, try date("2026-10-16 23:34:00"))
            XCTAssertEqual(stops.last?.time, try date("2026-10-17 00:25:00"))
            XCTAssertTrue(zip(stops, stops.dropFirst()).allSatisfy { $0.time < $1.time })
        }
    }

    private final class FixtureService: GOTransitService {
        override func getTripSchedule(date: String, tripNumber: String) async throws -> Data {
            try TestFixtures.data(named: "trip_3539_unordered_midnight")
        }
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }
    }

    func test3539TripDetailAndRowAgreeOnSevenStopsInTravelOrder() async throws {
        let model = TripDetailViewModel(tripNumber: "3539", fromStopCode: "UN", toStopCode: "BR",
                                       serviceDate: try date("2026-10-16 23:34:00"), service: FixtureService())
        await model.loadTripStops()
        XCTAssertNil(model.error)
        XCTAssertEqual(model.stops.map(\.code), ["UN", "BL", "MD", "WE", "ET", "MA", "BE", "BR"])
        XCTAssertEqual(model.stops.first?.time, try date("2026-10-16 23:34:00"))
        XCTAssertEqual(model.stops.last?.time, try date("2026-10-17 00:19:00"))
        let items = model.stops.enumerated().map {
            ShellTripListStopData.item(from: $0.element, index: $0.offset,
                                      lastIndex: model.stops.count - 1, timeFormat: .twelveHour)
        }
        XCTAssertEqual(ShellTripListStopData.resolvedStopsSummary(loadedStops: items, fallback: "7 stops"), "7 stops")
    }

    func testComputedEarlyTimeCannotMoveDestinationAheadOfOrigin() throws {
        let data = Data(#"{"Stops":[{"Code":"UN","DepartureTime":{"Scheduled":"23:59","Computed":"23:59"}},{"Code":"BR","ArrivalTime":{"Scheduled":"24:01","Computed":"23:58"}}]}"#.utf8)
        let stops = try TripDetailScheduleStopParser.parse(from: data, referenceDate: date("2026-10-16 23:59:00"))
        XCTAssertEqual(stops.map(\.code), ["UN", "BR"])
    }
}
