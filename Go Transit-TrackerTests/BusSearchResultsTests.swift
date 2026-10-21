import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class BusSearchResultsTests: XCTestCase {
    private var usedLegacyPlanners = false

    // These fixtures exercise the Journey/bus planners; RAPTOR would plan from the
    // live GTFS feed instead, so switch to the legacy planners while they run.
    override func setUp() async throws {
        usedLegacyPlanners = AppSettings.shared.debugUseLegacyPlanners
        AppSettings.shared.debugUseLegacyPlanners = true
    }

    override func tearDown() async throws {
        AppSettings.shared.debugUseLegacyPlanners = usedLegacyPlanners
    }

    func testOfflineTrainScheduleSurvivesNewViewModelWithoutChangingDownloadTime() async {
        let from = GOStation.union
        let to = GOStation.station(forStopCode: "BR")!
        let date = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        let downloaded = Date().addingTimeInterval(-3600)
        let depart = Calendar.current.startOfDay(for: date).addingTimeInterval(12 * 3600)
        let trip = GoViewModel.GoTrip(
            tripNumber: "offline-test", lineCode: "KI", lineName: "Kitchener",
            departDate: depart, arrivalDate: depart.addingTimeInterval(3600), duration: "1h",
            platform: "9", likelyPlatform: nil, likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil, status: .delayed, statusDetail: "Old live delay",
            mode: .train, timelineStops: nil
        )
        let keyOwner = GoViewModel(persistsRouteSelection: false)
        keyOwner.fromStation = from
        keyOwner.toStation = to
        let key = keyOwner.savedScheduleKey(for: date)
        TransitDataCache.saveTrips(.init(trips: [TransitDataCache.encode(trip)], routeFare: nil,
            serviceDateNotice: nil, selectedServiceDate: date, savedAt: downloaded), key: key)
        NetworkMonitor.shared.debugSimulateOffline = true
        defer {
            NetworkMonitor.shared.debugSimulateOffline = false
            SharedDefaults.userDefaults().removeObject(forKey: key)
        }
        for upcoming in [false, true] {
            let vm = GoViewModel(persistsRouteSelection: false, showsUpcomingDepartures: upcoming)
            vm.fromStation = from
            vm.toStation = to
            vm.selectedServiceDate = date
            await vm.loadTrips(forceScheduleRefresh: true)
            XCTAssertEqual(vm.trips.map(\.tripNumber), ["offline-test"])
            XCTAssertEqual(vm.trips.first?.departDate, depart)
            XCTAssertEqual(vm.trips.first?.status, .scheduled)
            XCTAssertNil(vm.trips.first?.platform)
            XCTAssertNil(vm.trips.first?.statusDetail)
            XCTAssertEqual(vm.offlineScheduleUpdatedAt, downloaded)
            XCTAssertEqual(vm.lastUpdated, downloaded)
            XCTAssertTrue(vm.isShowingCachedData)
            XCTAssertNil(vm.error)
        }
    }

    func testOfflineTrainScheduleMissExplainsDownloadRequirement() async {
        NetworkMonitor.shared.debugSimulateOffline = true
        defer { NetworkMonitor.shared.debugSimulateOffline = false }
        let vm = GoViewModel(persistsRouteSelection: false)
        vm.fromStation = .union
        vm.toStation = GOStation.station(forStopCode: "BR")!
        vm.selectedServiceDate = Calendar.current.date(byAdding: .day, value: 50, to: Date())!
        await vm.loadTrips()
        XCTAssertTrue(vm.trips.isEmpty)
        XCTAssertNil(vm.offlineScheduleUpdatedAt)
        XCTAssertTrue(vm.error?.contains("No saved schedule") == true)
    }

    private final class OfflineJourneyService: GOTransitService {
        override func getAllStops() async throws -> StopListResponse { throw URLError(.notConnectedToInternet) }
        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            throw URLError(.notConnectedToInternet)
        }
        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            throw URLError(.notConnectedToInternet)
        }
    }

    func testFailedRefreshKeepsSavedDownloadTimestamp() async {
        let vm = GoViewModel(service: OfflineJourneyService(), persistsRouteSelection: false)
        vm.fromStation = .union
        vm.toStation = GOStation.station(forStopCode: "BR")!
        let date = Calendar.current.date(byAdding: .day, value: 2, to: Date())!
        let downloaded = Date().addingTimeInterval(-7200)
        let key = vm.savedScheduleKey(for: date)
        TransitDataCache.saveTrips(.init(trips: [], routeFare: nil, serviceDateNotice: nil,
            selectedServiceDate: date, savedAt: downloaded), key: key)
        defer { SharedDefaults.userDefaults().removeObject(forKey: key) }
        _ = await vm.loadScheduledTrips(for: date, forceRefresh: true)
        XCTAssertEqual(vm.offlineScheduleUpdatedAt, downloaded)
        XCTAssertEqual(TransitDataCache.loadTrips(key: key)?.savedAt, downloaded)
    }

    private final class BusScheduleService: GOTransitService {
        // This fixture tests Journey parsing; live line schedules must not add
        // unrelated departures to its fixed historical timetable.
        override func getScheduleByLine(date: String, lineCode: String, direction: String) async throws -> ScheduleLineResponse {
            throw APIError.noData
        }

        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }

        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            try TestFixtures.data(named: "journey_brampton_union_buses")
        }

        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            try JSONDecoder().decode(ScheduleJourneyResponse.self, from: Data(#"{"SchJourneys":[]}"#.utf8))
        }
    }


    private final class DirectBusScheduleService: GOTransitService {
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }

        override func getScheduleByLine(date: String, lineCode: String, direction: String) async throws -> ScheduleLineResponse {
            try TestFixtures.decodeJSON(ScheduleLineResponse.self, named: "schedule_line_brampton_buses")
        }

        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            Data(#"{"SchJourneys":[]}"#.utf8)
        }
    }

    func testDirectBusFallbackPreservesLineLevelBranchWithEmptyDisplay() async throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "DirectBusSearchTests-\(UUID())")!)
        let vm = GoViewModel(service: DirectBusScheduleService(), settings: settings)
        vm.fromStation = GOStation(stopCode: "00221", name: "Brampton Bus Terminal", latitude: 43.68, longitude: -79.76, lines: ["31"], locationType: "Bus Terminal")
        vm.toStation = .transient(code: "02300", name: "Union Station Bus Terminal", locationType: "Bus Terminal")
        vm.configureInitialServiceMode(.buses)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        let date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 3, hour: 12))!
        let trips = await vm.loadScheduledTrips(for: date, forceRefresh: true)
        XCTAssertEqual(trips.map(\.lineCode), ["31E", "31K", "31X", "31F"])
        XCTAssertTrue(trips.allSatisfy { $0.mode == .bus })
    }

    private final class RailStationJourneyService: GOTransitService {
        var lineRequests = 0

        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }

        override func getFares(from: String, to: String) async throws -> FaresResponse {
            try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_minimal")
        }

        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            let fixture = try TestFixtures.data(named: "journey_brampton_union_buses")
            let isoDate = "\(date.prefix(4))-\(date.dropFirst(4).prefix(2))-\(date.suffix(2))"
            let text = String(decoding: fixture, as: UTF8.self)
                .replacingOccurrences(of: "2026-10-03", with: isoDate)
            return Data(text.utf8)
        }

        override func getScheduleByLine(date: String, lineCode: String, direction: String) async throws -> ScheduleLineResponse {
            lineRequests += 1
            throw APIError.noData
        }

        // The fixture's journeys are buses only; without this the official rail
        // timetable is fetched live and adds real KI trains.
        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            try JSONDecoder().decode(ScheduleJourneyResponse.self, from: Data(#"{"SchJourneys":[]}"#.utf8))
        }
    }

    func testRailStationSearchAcceptsPlannerBusTerminalsAndFinishesLoading() async throws {
        let service = RailStationJourneyService()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "RailStationBusSearchTests-\(UUID())")!)
        let vm = GoViewModel(service: service, settings: settings)
        vm.fromStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        vm.toStation = .union
        vm.configureInitialServiceMode(.both)
        vm.selectedServiceDate = Calendar.current.date(byAdding: .day, value: 1, to: Date())!

        await vm.loadTrips(forceScheduleRefresh: true)

        XCTAssertFalse(vm.isLoading)
        XCTAssertNil(vm.error)
        XCTAssertEqual(vm.trips.map(\.lineCode), ["31E", "31K", "31X", "31F"])
        XCTAssertEqual(service.lineRequests, 0, "A rail-station journey must not scan the bus catalog")
        for trip in vm.trips {
            XCTAssertEqual(trip.journeyLegs?.first?.boardStopCode, "00221")
            XCTAssertEqual(trip.journeyLegs?.first?.alightStopCode, "02300")
            XCTAssertEqual(trip.timelineStops?.first?.code, "00221")
            XCTAssertEqual(trip.timelineStops?.last?.code, "02300")
        }
    }

    func testRailStationTrainOnlySearchFinishesWithoutScanningBusRoutes() async throws {
        let service = RailStationJourneyService()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "RailStationTrainSearchTests-\(UUID())")!)
        let vm = GoViewModel(service: service, settings: settings)
        vm.fromStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        vm.toStation = .union
        vm.configureInitialServiceMode(.trains)
        vm.selectedServiceDate = Calendar.current.date(byAdding: .day, value: 1, to: Date())!

        await vm.loadTrips(forceScheduleRefresh: true)

        XCTAssertFalse(vm.isLoading)
        XCTAssertTrue(vm.trips.isEmpty)
        XCTAssertEqual(service.lineRequests, 0)
    }

    func testSearchDoesNotPersistItsBusSelectionIntoRoutes() async throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "SearchRouteIsolationTests-\(UUID())")!)
        settings.lastFromStopCode = "BR"
        settings.lastToStopCode = "UN"
        settings.routeServiceMode = .trains
        let vm = GoViewModel(service: RailStationJourneyService(), settings: settings, persistsRouteSelection: false)
        vm.configureInitialServiceMode(.both)
        vm.selectedServiceDate = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        vm.selectRoute(
            from: .transient(code: "00221", name: "Brampton Bus Terminal", locationType: "Bus Terminal"),
            to: .transient(code: "02300", name: "Union Station Bus Terminal", locationType: "Bus Terminal")
        )
        await Task.yield()
        vm.stopAutoRefresh()

        XCTAssertEqual(settings.lastFromStopCode, "BR")
        XCTAssertEqual(settings.lastToStopCode, "UN")
        XCTAssertEqual(settings.routeServiceMode, .trains)
        XCTAssertEqual(vm.serviceMode, .both)
    }

    func testBusAndTrainResultCachesAreSeparate() {
        let date = Date()
        let trains = TransitDataCache.tripsKey(from: "BR", to: "UN", serviceDate: date, mode: .trains)
        let both = TransitDataCache.tripsKey(from: "BR", to: "UN", serviceDate: date, mode: .both)
        let buses = TransitDataCache.tripsKey(from: "BR", to: "UN", serviceDate: date, mode: .buses)
        XCTAssertEqual(Set([trains, both, buses]).count, 3)
    }

    func testOpeningRoutesDoesNotOverwriteSavedCorridorBeforeRecovery() async throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "RoutesRecoveryTests-\(UUID())")!)
        settings.lastFromStopCode = "00221"
        settings.lastToStopCode = "02300"
        let vm = GoViewModel(service: RailStationJourneyService(), settings: settings)
        await Task.yield()
        XCTAssertEqual(settings.lastFromStopCode, "00221")
        XCTAssertEqual(settings.lastToStopCode, "02300")
        let pair = try XCTUnwrap(ShellRouteSearch.savedTrainRoute(
            fromCode: settings.lastFromStopCode,
            toCode: settings.lastToStopCode,
            recentKeys: ["00221|02300", "BR|UN"]
        ))
        XCTAssertEqual(pair.0.stopCode, "BR")
        XCTAssertEqual(pair.1.stopCode, "UN")
        XCTAssertEqual(vm.serviceMode, .trains)
    }

    func testRoutesRestoresLastRailCorridorAfterBusSearch() throws {
        let pair = try XCTUnwrap(ShellRouteSearch.savedTrainRoute(
            fromCode: "00221", toCode: "02300", recentKeys: ["00221|02300", "BR|UN"]
        ))
        XCTAssertEqual(pair.0.stopCode, "BR")
        XCTAssertEqual(pair.1.stopCode, "UN")
    }

    func testRoutesExplainsMountDennisShortTurnInsteadOfNoMoreBramptonTrains() throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "RoutesShortTurnTests-\(UUID())")!)
        let vm = GoViewModel(service: RailStationJourneyService(), settings: settings)
        vm.fromStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        vm.toStation = .union
        let response = try TestFixtures.decodeJSON(NextServiceResponse.self, named: "nextservice_brampton_mount_dennis")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let reference = try XCTUnwrap(formatter.date(from: "2026-10-03 13:05:00"))
        let notice = try XCTUnwrap(vm.shortTurnServiceNotice(from: response, referenceDate: reference))
        XCTAssertTrue(notice.contains("terminates at Mount Dennis"))
        XCTAssertFalse(notice.contains("Mount Pleasant"), "Reverse-direction trains must not explain this corridor")
        vm.toStation = try XCTUnwrap(GOStation.station(forStopCode: "MD"))
        XCTAssertNil(vm.shortTurnServiceNotice(from: response, referenceDate: reference))
    }

    func testRoutesKeepsMountDennisTrainForServedDestinationAndExcludesItForUnion() throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "RoutesServedDestinationTests-\(UUID())")!)
        let vm = GoViewModel(service: RailStationJourneyService(), settings: settings)
        vm.fromStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: TestFixtures.data(named: "nextservice_brampton_mount_dennis")) as? [String: Any])
        var nextService = try XCTUnwrap(payload["NextService"] as? [String: Any])
        var lines = try XCTUnwrap(nextService["Lines"] as? [[String: Any]])
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        for index in lines.indices {
            let departure = formatter.string(from: Date().addingTimeInterval(3600 + Double(index * 60)))
            lines[index]["ScheduledDepartureTime"] = departure
            lines[index]["ComputedDepartureTime"] = departure
        }
        nextService["Lines"] = lines
        payload["NextService"] = nextService
        let response = try JSONDecoder().decode(NextServiceResponse.self, from: JSONSerialization.data(withJSONObject: payload))
        vm.toStation = try XCTUnwrap(GOStation.station(forStopCode: "MD"))
        XCTAssertEqual(vm.parseNextService(response).map(\.tripNumber), ["3420"])
        vm.toStation = .union
        XCTAssertTrue(vm.parseNextService(response).isEmpty, "A Mount Dennis terminator cannot be advertised as reaching Union")
        lines[0]["DirectionName"] = "GT - Union Station GO"
        nextService["Lines"] = lines
        payload["NextService"] = nextService
        let unionResponse = try JSONDecoder().decode(NextServiceResponse.self, from: JSONSerialization.data(withJSONObject: payload))
        XCTAssertEqual(vm.parseNextService(unionResponse).map(\.tripNumber), ["3420"], "Through trains must still appear on the Union corridor")
    }

    func testNumericBusRoutesAreNotRailAliases() {
        for code in ["1", "01", "9", "09", "21", "31", "65", "51", "71"] {
            XCTAssertEqual(GOLine.normalizedCode(code), code)
            XCTAssertNil(GOLine.find(code: code), "Bus \(code) must retain its route number")
        }
        XCTAssertEqual(GOLine.find(code: "GT")?.code, "KI")
        XCTAssertEqual(GOLine.find(code: "KI")?.code, "KI")
    }

    func testBramptonUnionPublishedBusVariantsTimesAndStops() async throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "BusSearchResultsTests-\(UUID())")!)
        let vm = GoViewModel(service: BusScheduleService(), settings: settings)
        vm.fromStation = .transient(code: "00221", name: "Brampton Bus Terminal", locationType: "Bus Terminal")
        vm.toStation = .transient(code: "02300", name: "Union Station Bus Terminal", locationType: "Bus Terminal")
        vm.configureInitialServiceMode(.both)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        let date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 3, hour: 12))!
        let trips = await vm.loadScheduledTrips(for: date, forceRefresh: true)

        XCTAssertEqual(trips.map(\.lineCode), ["31E", "31K", "31X", "31F"])
        XCTAssertEqual(trips.map { calendar.component(.hour, from: $0.departDate) * 60 + calendar.component(.minute, from: $0.departDate) }, [330, 350, 365, 390])
        XCTAssertEqual(trips.map { Int($0.arrivalDate.timeIntervalSince($0.departDate) / 60) }, [60, 45, 65, 45])
        for trip in trips {
            XCTAssertEqual(trip.mode, .bus)
            XCTAssertEqual(trip.transferCount, 0)
            XCTAssertEqual(trip.journeyLegs?.first?.mode, .bus)
            XCTAssertEqual(trip.journeyLegs?.first?.lineCode, trip.lineCode)
            XCTAssertEqual(trip.timelineStops?.first?.code, "00221")
            XCTAssertEqual(trip.timelineStops?.last?.code, "02300")
        }
        vm.configureInitialServiceMode(.trains)
        let trainTrips = await vm.loadScheduledTrips(for: date, forceRefresh: true)
        XCTAssertTrue(trainTrips.isEmpty, "Bus journeys must not appear as KI trains")
    }
}
