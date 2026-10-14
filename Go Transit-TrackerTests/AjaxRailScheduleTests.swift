import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class AjaxRailScheduleTests: XCTestCase {
    private func date(_ raw: String) throws -> Date {
        try XCTUnwrap(TransitDateParser.parseAPIDateTime(raw))
    }

    private func timetable(_ day: String, from: String, to: String) throws -> ScheduleJourneyResponse {
        let bundle = Bundle(for: Self.self)
        let url = bundle.url(forResource: "go_ajax_rail_gtfs", withExtension: "zip", subdirectory: "TestFixtures")
            ?? bundle.url(forResource: "go_ajax_rail_gtfs", withExtension: "zip")
        let data = try Data(contentsOf: XCTUnwrap(url))
        let trains = try GOBusGTFSSchedule.parse(data: data, date: date("\(day) 00:00:00"), rail: true)
        return GOBusGTFSSchedule.railJourneys(trains, from: from, to: to)
    }

    func testUnionAjaxIncludesEveryTenMinuteRushHourTrain() throws {
        let services = try XCTUnwrap(timetable("2026-10-13", from: "UN", to: "AJ").schJourneys?.first?.services)
        let rush = services.compactMap(\.startTime).filter { $0.hasPrefix("2026-10-13 16:") }.sorted()
        XCTAssertEqual(rush, ["03", "13", "23", "33", "43", "53"].map { "2026-10-13 16:\($0):00" })
        let missing = try XCTUnwrap(services.first { $0.startTime == "2026-10-13 16:33:00" })
        XCTAssertEqual(missing.endTime, "2026-10-13 17:22:00")
    }

    func testAjaxUnionHasMoreThanTheThreeLiveDeparturesAndTomorrowIsPopulated() throws {
        for day in ["2026-10-13", "2026-10-14"] {
            let services = try XCTUnwrap(timetable(day, from: "AJ", to: "UN").schJourneys?.first?.services)
            let midday = services.compactMap(\.startTime).filter { $0 >= "\(day) 12:00:00" && $0 < "\(day) 18:00:00" }
            XCTAssertGreaterThan(midday.count, 3)
            XCTAssertTrue(midday.contains("\(day) 13:52:00"))
            XCTAssertTrue(midday.contains("\(day) 14:22:00"))
        }
    }

    func testFallbackRunsThroughTheActualScheduleLoaderAndRetainsStops() async throws {
        let entitlement = EntitlementManager.shared
        let originalGrant = entitlement.debugGrantPro
        let originalFree = entitlement.debugForceFreeTier
        entitlement.debugGrantPro = true
        await entitlement.refreshEntitlements()
        defer {
            entitlement.debugGrantPro = originalGrant
            entitlement.debugForceFreeTier = originalFree
        }
        let response = try timetable("2026-10-14", from: "AJ", to: "UN")
        let vm = GoViewModel(service: EmptyJourneyService(timetable: response), persistsRouteSelection: false)
        vm.fromStation = GOStation.station(forStopCode: "AJ")!
        vm.toStation = .union
        let trips = await vm.loadScheduledTrips(for: try date("2026-10-14 00:00:00"), forceRefresh: true)
        XCTAssertGreaterThan(trips.count, 3)
        let midday = try XCTUnwrap(trips.first { $0.departDate == (try? date("2026-10-14 13:52:00")) })
        XCTAssertEqual(midday.arrivalDate, try date("2026-10-14 14:42:00"))
        XCTAssertEqual(midday.timelineStops?.first?.code, "AJ")
        XCTAssertEqual(midday.timelineStops?.last?.code, "UN")
        XCTAssertEqual(midday.timelineStops?.count, 8)
        XCTAssertEqual(midday.journeyLegs?.first?.boardStopCode, "AJ")
        XCTAssertEqual(midday.mode, .train)
    }

    func testCappedAPIAndTimetableMergeWithoutDroppingRushHourTrainsOrDuplicatingTrips() async throws {
        let entitlement = EntitlementManager.shared
        let originalGrant = entitlement.debugGrantPro
        let originalFree = entitlement.debugForceFreeTier
        entitlement.debugGrantPro = true
        await entitlement.refreshEntitlements()
        defer {
            entitlement.debugGrantPro = originalGrant
            entitlement.debugForceFreeTier = originalFree
        }
        let capped = try TestFixtures.decodeJSON(ScheduleJourneyResponse.self, named: "journey_ajax_rush_hour_capped")
        let service = EmptyJourneyService(timetable: try timetable("2026-10-13", from: "UN", to: "AJ"),
            journeyData: try JSONEncoder().encode(capped))
        let vm = GoViewModel(service: service, persistsRouteSelection: false)
        vm.fromStation = .union
        vm.toStation = GOStation.station(forStopCode: "AJ")!
        let trips = await vm.loadScheduledTrips(for: try date("2026-10-13 00:00:00"), forceRefresh: true)
        let start = try date("2026-10-13 16:00:00")
        let end = try date("2026-10-13 17:00:00")
        let rush = trips.filter { $0.departDate >= start && $0.departDate < end }
        XCTAssertEqual(rush.map(\.departDate), try ["03", "13", "23", "33", "43", "53"].map { try date("2026-10-13 16:\($0):00") })
        XCTAssertEqual(Set(rush.compactMap(\.tripNumber)).count, 6)
        XCTAssertTrue(rush.allSatisfy { $0.journeyLegs?.count == 1 })
    }

    private final class EmptyJourneyService: GOTransitService {
        let timetable: ScheduleJourneyResponse
        let journeyData: Data
        init(timetable: ScheduleJourneyResponse, journeyData: Data = Data(#"{"SchJourneys":[{"Services":null}]}"#.utf8)) {
            self.timetable = timetable
            self.journeyData = journeyData
            super.init()
        }
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }
        override func getJourney(date: String, fromStop: String, toStop: String, startTime: String, maxJourney: Int = 3) async throws -> Data {
            journeyData
        }
        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse { timetable }
    }
}
