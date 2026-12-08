import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class BusConnectionPlannerTests: XCTestCase {
    private let previewKeys = ["monetization.firstLaunchDate", "monetization.freePreviewEndedAt",
                               "monetization.freePreviewEligible"]
    private var savedPreviewValues: [String: Any] = [:]
    private var savedForceFree = false
    private var savedGrantPro = false
    private var usedLegacyPlanners = false

    override func setUp() async throws {
        // These fixtures exercise the bus planner; RAPTOR would plan from the
        // live GTFS feed instead, so switch to the legacy planners while they run.
        usedLegacyPlanners = AppSettings.shared.debugUseLegacyPlanners
        AppSettings.shared.debugUseLegacyPlanners = true
        // Search fixtures exercise full timetables, independently of the host
        // app's saved preview state or its asynchronous entitlement startup.
        let store = SharedDefaults.userDefaults()
        for key in previewKeys { savedPreviewValues[key] = store.object(forKey: key) }
        store.set(Date(), forKey: "monetization.firstLaunchDate")
        store.set(true, forKey: "monetization.freePreviewEligible")
        store.removeObject(forKey: "monetization.freePreviewEndedAt")
        let manager = EntitlementManager.shared
        #if DEBUG
        savedForceFree = manager.debugForceFreeTier
        savedGrantPro = manager.debugGrantPro
        manager.debugForceFreeTier = false
        manager.debugGrantPro = false
        #endif
        await manager.refreshEntitlements()
    }

    override func tearDown() async throws {
        AppSettings.shared.debugUseLegacyPlanners = usedLegacyPlanners
        let store = SharedDefaults.userDefaults()
        for key in previewKeys {
            if let value = savedPreviewValues[key] { store.set(value, forKey: key) }
            else { store.removeObject(forKey: key) }
        }
        savedPreviewValues = [:]
        let manager = EntitlementManager.shared
        #if DEBUG
        manager.debugForceFreeTier = savedForceFree
        manager.debugGrantPro = savedGrantPro
        #endif
        await manager.refreshEntitlements()
    }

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

    func testGuelphBusEndpointFindsPublishedDirectTripsInsteadOfKiplingLoop() throws {
        let schedule = try TestFixtures.decodeJSON(ScheduleLineResponse.self, named: "guelph_direct_bus_schedule")
        let start = try date("2026-10-08 07:00:00")
        let trips = BusConnectionPlanner.plan(trips: schedule.busTrips, from: "00201",
            to: BusConnectionPlanner.busEndpoint(for: "GL"), earliest: start,
            latest: start.addingTimeInterval(24 * 3600))
        let morning = try XCTUnwrap(trips.first { $0.tripNumber == "17071" })
        XCTAssertEqual(morning.departDate, try date("2026-10-08 07:19:00"))
        XCTAssertEqual(morning.arrivalDate, try date("2026-10-08 07:29:00"))
        XCTAssertEqual(morning.transferCount, 0)
        XCTAssertEqual(morning.journeyLegs?.last?.alightStopCode, "02519")
        XCTAssertTrue(trips.contains { $0.lineCode == "29" && $0.transferCount == 0 })
    }

    func testLaterDirectBusRemovesSlowerOutAndBackConnection() throws {
        let schedule = try TestFixtures.decodeJSON(ScheduleLineResponse.self, named: "guelph_direct_bus_schedule")
        let depart = try date("2026-10-08 07:20:00")
        let arrive = try date("2026-10-08 11:10:00")
        let first = GoViewModel.JourneyLeg(mode: .bus, lineCode: "29", lineName: "29", tripNumber: "detour",
            boardStopCode: "00201", boardStopName: "University of Guelph", alightStopCode: "02778",
            alightStopName: "Kipling Bus Terminal", departDate: depart, arriveDate: arrive.addingTimeInterval(-7200))
        let second = GoViewModel.JourneyLeg(mode: .bus, lineCode: "29", lineName: "29", tripNumber: "return",
            boardStopCode: "02778", boardStopName: "Kipling Bus Terminal", alightStopCode: "02519",
            alightStopName: "Guelph Central GO", departDate: arrive.addingTimeInterval(-5400), arriveDate: arrive)
        let detour = GoViewModel.GoTrip(tripNumber: "detour", lineCode: "29", lineName: "29",
            departDate: depart, arrivalDate: arrive, duration: "3h 50m", platform: nil,
            likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .scheduled, statusDetail: nil, mode: .bus, timelineStops: nil, journeyLegs: [first, second])
        let direct = BusConnectionPlanner.plan(trips: schedule.busTrips, from: "00201", to: "02519",
            earliest: depart, latest: arrive)
        let results = BusConnectionPlanner.removingDominatedConnections([detour] + direct)
        XCTAssertFalse(results.contains { $0.tripNumber == "detour" })
        XCTAssertEqual(results.count, direct.count)
    }

    func testPublishedGuelphBusFareMatchesPlanner() throws {
        let fares = try TestFixtures.decodeJSON(FaresResponse.self, named: "guelph_bus_fares")
        XCTAssertEqual(fares.adultDualFare?.eTicketAdult, 4.40)
        XCTAssertEqual(fares.adultDualFare?.prestoAdult, 3.70)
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

    func testBrantfordToSquareOneUsesPublishedMcMasterTransfer() throws {
        let schedule = try TestFixtures.decodeJSON(ScheduleLineResponse.self, named: "brantford_square_one_bus_schedule")
        let start = try date("2026-10-13 00:00:00")
        let trips = BusConnectionPlanner.plan(trips: schedule.busTrips, from: "02617", to: "00132",
            earliest: start, latest: start.addingTimeInterval(24 * 3600))
        let connection = try XCTUnwrap(trips.first)
        XCTAssertEqual(connection.journeyLegs?.map(\.lineCode), ["15", "47D"])
        XCTAssertEqual(connection.departDate, try date("2026-10-13 12:51:00"))
        XCTAssertEqual(connection.arrivalDate, try date("2026-10-13 14:15:00"))
        XCTAssertEqual(connection.journeyLegs?.first?.alightStopCode, "00310")
        XCTAssertEqual(connection.journeyLegs?.last?.boardStopCode, "00310")
        let otherPlatform = BusConnectionPlanner.plan(trips: schedule.busTrips, from: "02617", to: "00133",
            earliest: start, latest: start.addingTimeInterval(24 * 3600))
        XCTAssertEqual(otherPlatform.first?.arrivalDate, connection.arrivalDate)
        XCTAssertEqual(otherPlatform.first?.journeyLegs?.last?.alightStopCode, "00132")
    }

    func testDepartureCountdownUsesDaysAfter24Hours() {
        let now = Date(timeIntervalSince1970: 0)
        let hours = ShellListDepartureCountdown.lines(until: now.addingTimeInterval(24 * 3600), now: now)
        XCTAssertEqual(hours.primary, "24h")
        for days in 1...3 {
            let lines = ShellListDepartureCountdown.lines(until: now.addingTimeInterval(Double(days * 24 + 4) * 3600), now: now)
            XCTAssertEqual(lines.primary, String(days))
            XCTAssertEqual(lines.secondary, days == 1 ? "DAY" : "DAYS")
        }
        XCTAssertEqual(AppTheme.durationLabel(minutes: 28 * 60), "1 day")
        XCTAssertEqual(AppTheme.durationLabel(minutes: 72 * 60), "3 days")
    }

    func testDepartureCountdownSaysNowInsideTwoMinutes() {
        let now = Date(timeIntervalSince1970: 0)
        for offset: TimeInterval in [45, 120, -90] {
            let lines = ShellListDepartureCountdown.lines(until: now.addingTimeInterval(offset), now: now)
            XCTAssertEqual(lines.primary, "Now")
            XCTAssertEqual(lines.secondary, "DEPARTS")
        }
        XCTAssertEqual(ShellListDepartureCountdown.lines(until: now.addingTimeInterval(150), now: now).primary, "3")
        XCTAssertEqual(ShellListDepartureCountdown.lines(until: now.addingTimeInterval(5 * 60), now: now).secondary, "MINUTES")
        let hourAndOne = ShellListDepartureCountdown.lines(until: now.addingTimeInterval(61 * 60), now: now)
        XCTAssertEqual(hourAndOne.primary, "1h")
        XCTAssertEqual(hourAndOne.secondary, "1 MINUTE")
        XCTAssertEqual(ShellListDepartureCountdown.lines(until: now.addingTimeInterval(65 * 60), now: now).secondary, "5 MINUTES")
    }

    private final class BrantfordFixtureService: GOTransitService {
        var requestedDirections: Set<String> = []
        override func getStopDestinations(stopCode: String, from: String, to: String) async throws -> StopDestinationsResponse {
            let line = stopCode == "02617" ? "15" : "47"
            let payload = ["Stop": ["Line": [["Code": line, "Direction": "E", "DestinationStop": "00132"]]]]
            return try JSONDecoder().decode(StopDestinationsResponse.self, from: JSONSerialization.data(withJSONObject: payload))
        }
        override func getScheduleByLine(date: String, lineCode: String, direction: String) async throws -> ScheduleLineResponse {
            requestedDirections.insert("\(lineCode)-\(direction)")
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: TestFixtures.data(named: "brantford_square_one_bus_schedule")) as? [String: Any])
            let wrapper = try XCTUnwrap(payload["Lines"] as? [String: Any])
            let lines = try XCTUnwrap(wrapper["Line"] as? [[String: Any]])
            let selected = lines.filter { String(($0["Code"] as? String ?? "").prefix(while: { $0.isNumber })) == lineCode && ($0["Direction"] as? String) == direction }
            return try JSONDecoder().decode(ScheduleLineResponse.self, from: JSONSerialization.data(withJSONObject: ["Lines": ["Line": selected]]))
        }
    }

    func testBrantfordLoaderChecksArrivalDirectionAtSquareOne() async throws {
        let service = BrantfordFixtureService()
        let trips = await BusConnectionPlanner.load(service: service, date: try date("2026-10-13 00:00:00"), from: "02617", to: "00132")
        XCTAssertTrue(service.requestedDirections.contains("47-E"))
        XCTAssertTrue(service.requestedDirections.contains("47-W"))
        XCTAssertTrue(trips.contains { $0.journeyLegs?.map(\.lineCode) == ["15", "47D"] })
    }

}
