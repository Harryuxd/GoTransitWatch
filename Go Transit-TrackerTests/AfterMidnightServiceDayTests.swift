import XCTest
@testable import Go_Transit_Tracker

/// Lakeshore West 1041: Union 12:17 AM → Oakville 1:06 AM on Mon Oct 19. Metrolinx files it
/// under Sunday's service day as "24:17" / "25:06". Read against the trip's own departure,
/// those clocks used to land on Oct 20, so My Trips counted down 23h to a train that doesn't run.
final class AfterMidnightServiceDayTests: XCTestCase {
    private func date(_ raw: String) throws -> Date {
        try XCTUnwrap(TransitDateParser.parseAPIDateTime(raw))
    }

    private func stop(_ code: String) throws -> [String: Any] {
        let data = try TestFixtures.data(named: "trip_1041_after_midnight")
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let trip = try XCTUnwrap((object["Trips"] as? [[String: Any]])?.first)
        let stops = try XCTUnwrap(trip["Stops"] as? [[String: Any]])
        return try XCTUnwrap(stops.first { $0["Code"] as? String == code })
    }

    func test1041TimesStayOnTheTripsOwnNight() throws {
        let departure = try date("2026-10-19 00:17:00")
        let origin = LiveActivityTripUpdater.tripOriginDepartureTimes(from: try stop("UN"), reference: departure)
        let destination = LiveActivityTripUpdater.tripDestinationArrivalTimes(from: try stop("OA"), reference: departure)
        XCTAssertEqual(origin.scheduled, departure)
        XCTAssertEqual(destination.scheduled, try date("2026-10-19 01:06:00"))
    }

    func testSnapMovesServiceDayStampForward() throws {
        let departure = try date("2026-10-19 00:17:00")
        XCTAssertEqual(TransitDateParser.snapToTripDay(try date("2026-10-18 00:17:00"), anchor: departure), departure)
        XCTAssertEqual(TransitDateParser.snapToTripDay(try date("2026-10-20 00:17:00"), anchor: departure), departure)
        XCTAssertEqual(TransitDateParser.snapToTripDay(departure, anchor: departure), departure)
    }

    func testSnapKeepsOvernightArrivalAfterLateDeparture() throws {
        let departure = try date("2026-10-16 23:34:00")
        let arrival = try date("2026-10-17 00:19:00")
        XCTAssertEqual(TransitDateParser.snapToTripDay(arrival, anchor: departure, isArrival: true), arrival)
        XCTAssertEqual(
            TransitDateParser.snapToTripDay(try date("2026-10-16 00:19:00"), anchor: departure, isArrival: true),
            arrival
        )
    }
}
