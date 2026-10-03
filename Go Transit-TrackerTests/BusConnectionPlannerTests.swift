import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class BusConnectionPlannerTests: XCTestCase {
    private func date(_ text: String) throws -> Date {
        try XCTUnwrap(TransitDateParser.parseAPIDateTime(text))
    }

    func testUnionToBramptonFindsPublishedThreeBusConnection() throws {
        let schedule = try TestFixtures.decodeJSON(ScheduleLineResponse.self, named: "bus_connections_brampton_union")
        let start = try date("2026-10-03 13:30:00")
        let trips = BusConnectionPlanner.plan(trips: schedule.busTrips, from: "02300", to: "00221", earliest: start, latest: start.addingTimeInterval(36 * 3600))
        let connection = try XCTUnwrap(trips.first {
            $0.journeyLegs?.map(\.lineCode) == ["35B", "94", "33"] && $0.departDate == (try? date("2026-10-03 14:00:00"))
        })
        XCTAssertEqual(connection.arrivalDate, try date("2026-10-03 16:23:00"))
        XCTAssertEqual(connection.journeyLegs?.first?.boardStopCode, "02300")
        XCTAssertEqual(connection.journeyLegs?.last?.alightStopCode, "00221")
        assertValidTransfers(connection)
        XCTAssertTrue(trips.contains { $0.lineCode == "31K" && $0.departDate == (try? date("2026-10-04 00:51:00")) })
    }

    func testBramptonToUnionReconstructsWebsiteBusConnectionUsingPublishedFeedTimes() throws {
        let schedule = try TestFixtures.decodeJSON(ScheduleLineResponse.self, named: "bus_connections_brampton_union")
        let start = try date("2026-10-03 13:30:00")
        let trips = BusConnectionPlanner.plan(trips: schedule.busTrips, from: "00221", to: "02300", earliest: start, latest: start.addingTimeInterval(36 * 3600))
        let connection = try XCTUnwrap(trips.first { $0.departDate == (try? date("2026-10-03 13:55:00")) })
        XCTAssertEqual(connection.journeyLegs?.map(\.lineCode), ["33", "94", "35B"])
        XCTAssertEqual(connection.arrivalDate, try date("2026-10-03 16:45:00"))
        assertValidTransfers(connection)
    }

    private func assertValidTransfers(_ trip: GoViewModel.GoTrip, file: StaticString = #filePath, line: UInt = #line) {
        let legs = trip.journeyLegs ?? []
        XCTAssertEqual(legs.count, 3, file: file, line: line)
        XCTAssertTrue(legs.allSatisfy { $0.mode == .bus }, file: file, line: line)
        for index in 1..<legs.count {
            XCTAssertEqual(legs[index - 1].alightStopCode, legs[index].boardStopCode, file: file, line: line)
            let wait = legs[index].departDate!.timeIntervalSince(legs[index - 1].arriveDate!)
            XCTAssertGreaterThanOrEqual(wait, 180, file: file, line: line)
            XCTAssertLessThanOrEqual(wait, 75 * 60, file: file, line: line)
        }
    }

    private final class FixtureService: GOTransitService {
        var scheduleRequests = 0
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }
        override func getNextService(stopCode: String) async throws -> NextServiceResponse {
            try JSONDecoder().decode(NextServiceResponse.self, from: Data(#"{"NextService":{"Lines":[]}}"#.utf8))
        }
        override func getFares(from: String, to: String) async throws -> FaresResponse {
            try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_minimal")
        }
        override func getJourney(date: String, fromStop: String, toStop: String, startTime: String, maxJourney: Int = 3) async throws -> Data {
            Data(#"{"SchJourneys":[]}"#.utf8)
        }
        override func getStopDestinations(stopCode: String, from: String, to: String) async throws -> StopDestinationsResponse {
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: TestFixtures.data(named: "bus_connection_destinations")) as? [String: Any])
            let stop = payload[stopCode] ?? ["Stop": ["Line": []]]
            return try JSONDecoder().decode(StopDestinationsResponse.self, from: JSONSerialization.data(withJSONObject: stop))
        }
        override func getScheduleByLine(date: String, lineCode: String, direction: String) async throws -> ScheduleLineResponse {
            scheduleRequests += 1
            var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: TestFixtures.data(named: "bus_connections_brampton_union")) as? [String: Any])
            let wrapper = try XCTUnwrap(payload["Lines"] as? [String: Any])
            let lines = try XCTUnwrap(wrapper["Line"] as? [[String: Any]])
            payload["Lines"] = ["Line": lines.filter {
                ($0["Direction"] as? String) == direction && String(($0["Code"] as? String ?? "").prefix(while: { $0.isNumber })) == lineCode
            }]
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd"
            let requested = try XCTUnwrap(formatter.date(from: date))
            formatter.dateFormat = "yyyy-MM-dd"
            let next = Calendar.current.date(byAdding: .day, value: 1, to: requested)!
            let text = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
                .replacingOccurrences(of: "2026-10-04", with: formatter.string(from: next))
                .replacingOccurrences(of: "2026-10-03", with: formatter.string(from: requested))
            return try JSONDecoder().decode(ScheduleLineResponse.self, from: Data(text.utf8))
        }
    }

    func testSearchShowsBusConnectionsAndOvernightDeparturesWhenJourneyReturnsEmpty() async throws {
        let service = FixtureService()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "BusConnectionSearch-\(UUID())")!)
        let vm = GoViewModel(service: service, settings: settings, persistsRouteSelection: false, showsUpcomingDepartures: true)
        vm.fromStation = .transient(code: "02300", name: "Union Station Bus Terminal", locationType: "Bus Terminal")
        vm.toStation = .transient(code: "00221", name: "Brampton Bus Terminal", locationType: "Bus Terminal")
        vm.configureInitialServiceMode(.both)
        await vm.loadTrips(forceScheduleRefresh: true)
        XCTAssertFalse(vm.isLoading)
        XCTAssertNil(vm.error)
        XCTAssertNil(vm.nextAvailableTrip, "Search must list the departures instead of hiding them in the train board's next-day state")
        XCTAssertTrue(vm.trips.contains { $0.lineCode == "31K" && $0.departDate > Date() })
        XCTAssertTrue(vm.trips.allSatisfy { $0.mode == .bus })
        XCTAssertLessThanOrEqual(service.scheduleRequests, 20, "Fallback must not scan all routes and every hub sequentially")
    }
    func testFutureDateSearchLoadsTransfersWithoutScanningTheCatalog() async throws {
        let service = FixtureService()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "FutureBusConnectionSearch-\(UUID())")!)
        let vm = GoViewModel(service: service, settings: settings, persistsRouteSelection: false, showsUpcomingDepartures: true)
        vm.fromStation = .transient(code: "02300", name: "Union Station Bus Terminal", locationType: "Bus Terminal")
        vm.toStation = .transient(code: "00221", name: "Brampton Bus Terminal", locationType: "Bus Terminal")
        vm.configureInitialServiceMode(.both)
        vm.selectedServiceDate = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        await vm.loadTrips(forceScheduleRefresh: true)
        XCTAssertFalse(vm.isLoading)
        XCTAssertTrue(vm.trips.contains { $0.journeyLegs?.map(\.lineCode) == ["35B", "94", "33"] })
        XCTAssertLessThanOrEqual(service.scheduleRequests, 20)
        let boardKey = TransitDataCache.tripsKey(from: "BR", to: "UN", serviceDate: Date(), mode: .trains)
        let searchKey = TransitDataCache.tripsKey(from: "BR", to: "UN", serviceDate: Date(), mode: .trains, upcoming: true)
        XCTAssertNotEqual(boardKey, searchKey, "Search connections and overnight results must not replace the Routes board cache")
    }

}
