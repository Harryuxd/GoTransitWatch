import CoreLocation
import XCTest
@testable import Go_Transit_Tracker

final class NearbyBusTests: XCTestCase {
    private let now = NearbyBusTests.date("2026-11-24 08:00:00")

    private static func date(_ raw: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: raw)!
    }

    private func stop(_ code: String, _ metres: Double) -> NearbyBusStop {
        NearbyBusStop(code: code, name: "Stop \(code)", latitude: 43, longitude: -79, distance: metres)
    }

    private func trip(_ number: String, _ route: String, _ display: String, _ stops: [(String, String)]) -> BusRouteTrip {
        BusRouteTrip(lineCode: route, direction: "0", type: "B", number: number, display: display,
            stops: stops.enumerated().map {
                BusRouteStop(code: $0.element.0, order: $0.offset, time: $0.element.1, sortingTime: $0.element.1, isMajor: false)
            })
    }

    private func buses(_ stops: [NearbyBusStop], _ trips: [BusRouteTrip], _ live: [String: [NearbyLiveBus]] = [:],
                       at date: Date? = nil) -> [NearbyBus] {
        NearbyBusPlanner.buses(stops: stops, trips: trips, live: live, now: date ?? now) { $0 }
    }

    func testStopsAreNearestFirstAndInRange() {
        let entries = ["1", "2", "3", "4"].map { GOStopEntry(code: $0, name: $0, type: $0 == "4" ? "Train Station" : "Bus Stop") }
        let points: [String: (latitude: Double, longitude: Double)] = [
            "1": (43.70, -79.40), "2": (43.651, -79.40), "3": (45.0, -79.40), "4": (43.65, -79.40),
        ]
        let found = NearbyBusPlanner.stops(near: CLLocation(latitude: 43.65, longitude: -79.40), entries: entries) { points[$0] }
        XCTAssertEqual(found.map(\.code), ["00002", "00001"], "Far stops and train-only stations are left out")
    }

    func testSameBusIsListedOnceAtTheCloserStop() {
        let trips = [trip("1", "21", "21 - Union", [("00001", "2026-11-24 08:10:00"), ("00002", "2026-11-24 08:20:00"), ("00009", "2026-11-24 09:00:00")])]
        let rows = buses([stop("00002", 100), stop("00001", 900)], trips)
        XCTAssertEqual(rows.map(\.stop.code), ["00002"])
        XCTAssertEqual(rows.first?.destination, "Union")
    }

    func testBusEndingHereIsNotListed() {
        let trips = [trip("1", "21", "21 - Union", [("00001", "2026-11-24 08:10:00"), ("00002", "2026-11-24 08:20:00")])]
        XCTAssertTrue(buses([stop("00002", 100)], trips).isEmpty)
    }

    func testLiveTimeReplacesTimetableOnce() {
        let trips = [trip("01234", "21", "21 - Union", [("00001", "2026-11-24 08:10:00"), ("00009", "2026-11-24 09:00:00")])]
        let live = ["00001": [NearbyLiveBus(route: "21", destination: "Union", date: Self.date("2026-11-24 08:14:00"), gate: "4", tripNumber: "1234")]]
        let rows = buses([stop("00001", 100)], trips, live)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].departures.count, 1)
        XCTAssertTrue(rows[0].departures[0].isLive)
        XCTAssertEqual(rows[0].departures[0].date, Self.date("2026-11-24 08:14:00"))
        XCTAssertNotNil(rows[0].departures[0].trip)
    }

    func testLiveOnlyBusShowsBeforeTimetable() {
        let live = ["00001": [NearbyLiveBus(route: "21", destination: "Union", date: Self.date("2026-11-24 08:14:00"), gate: nil, tripNumber: "1")]]
        let rows = buses([stop("00001", 100)], [], live)
        XCTAssertEqual(rows.count, 1)
        XCTAssertNil(rows[0].departures[0].trip)
    }

    func testAfterMidnightBusFromYesterday() {
        let trips = [trip("1", "21", "21 - Union", [("00001", "2026-11-24 00:45:00"), ("00009", "2026-11-24 01:30:00")])]
        XCTAssertEqual(buses([stop("00001", 100)], trips, at: Self.date("2026-11-24 00:20:00")).count, 1)
    }

    func testStopBoardKeepsAllDeparturesBeforeMidnight() {
        let hours = ["09", "12", "16", "23"]
        let dayTrips = hours.enumerated().map { index, hour in
            trip(String(index), "21", "21 - Union", [
                ("00001", "2026-11-24 \(hour):00:00"), ("00009", "2026-11-24 \(hour):30:00")
            ])
        }
        let midnight = Self.date("2026-11-25 00:00:00")
        let nextTrip = trip("5", "21", "21 - Union", [
            ("00001", "2026-11-25 00:00:00"), ("00009", "2026-11-25 00:30:00")
        ])
        let rows = NearbyBusPlanner.buses(
            stops: [stop("00001", 0)], trips: dayTrips + [nextTrip], live: [:],
            now: now, horizon: midnight.timeIntervalSince(now), departureLimit: .max
        ) { $0 }
        XCTAssertEqual(rows.first?.departures.map(\.tripNumber), ["0", "1", "2", "3"])
    }

    func testAtMostSixStopsAndFourDepartures() {
        let stops = (1...9).map { stop(String(format: "%05d", $0), Double($0) * 100) }
        var trips: [BusRouteTrip] = []
        for index in 1...9 {
            for run in 0..<5 {
                trips.append(trip("\(index)\(run)", "\(index)", "Somewhere", [
                    (String(format: "%05d", index), "2026-11-24 09:0\(run):00"), ("00099", "2026-11-24 10:00:00")]))
            }
        }
        let rows = buses(stops, trips)
        XCTAssertEqual(Set(rows.map(\.stop.code)).count, 6)
        XCTAssertTrue(rows.allSatisfy { $0.departures.count == 4 })
    }

    func testLaterDeparturesExtendBeyondTheFirstDepartureWindow() {
        let dates = ["2026-11-24 08:15:00", "2026-11-24 12:00:00", "2026-11-24 19:00:00", "2026-11-25 07:00:00"]
        let trips = dates.enumerated().map { index, date in
            trip(String(index), "21", "21 - Union", [("00001", date), ("00009", date)])
        }
        let rows = NearbyBusPlanner.buses(
            stops: [stop("00001", 100)], trips: trips, live: [:], now: now,
            horizon: 48 * 3600, firstDepartureHorizon: 3 * 3600
        ) { $0 }
        XCTAssertEqual(rows.first?.departures.map(\.date), dates.map(Self.date))
    }

    func testLiveTripOnlyReplacesItsOwnServiceDay() {
        let dates = ["2026-11-24 08:10:00", "2026-11-25 08:10:00"]
        let trips = dates.map { date in
            trip("01234", "21", "21 - Union", [("00001", date), ("00009", date)])
        }
        let liveDate = Self.date("2026-11-24 08:14:00")
        let live = ["00001": [NearbyLiveBus(route: "21", destination: "Union", date: liveDate, gate: nil, tripNumber: "1234")]]
        let rows = NearbyBusPlanner.buses(stops: [stop("00001", 100)], trips: trips, live: live,
                                         now: now, horizon: 48 * 3600) { $0 }
        XCTAssertEqual(rows.first?.departures.map(\.date), [liveDate, Self.date(dates[1])])
        XCTAssertEqual(rows.first?.departures.map(\.isLive), [true, false])
    }

    func testLiveVariantLetterJoinsTheRoute() {
        XCTAssertEqual(NearbyBusPlanner.variant(route: "21", destination: "C - Square One").route, "21C")
        XCTAssertEqual(NearbyBusPlanner.variant(route: "21", destination: "C - Square One").destination, "Square One")
        XCTAssertEqual(NearbyBusPlanner.variant(route: "21", destination: "Union").route, "21")
        XCTAssertEqual(NearbyBusPlanner.variant(route: "21C", destination: "A - B").route, "21C")
    }

    func testNothingNearby() {
        XCTAssertTrue(buses([], []).isEmpty)
    }

    func testWalkingTimeStopsAtTwoKilometres() {
        XCTAssertEqual(NearbyBusStop.walkMinutes(forDistance: 160), 3)
        XCTAssertEqual(NearbyBusStop.walkMinutes(forDistance: 5), 1)
        XCTAssertNil(NearbyBusStop.walkMinutes(forDistance: 2001))
    }

    @MainActor func testNearbyEventCarriesNothing() {
        XCTAssertTrue(Mirror(reflecting: AppAnalytics.Event.busNearbyShown).children.isEmpty)
    }
}
