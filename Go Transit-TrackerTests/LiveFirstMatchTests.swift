import XCTest
@testable import Go_Transit_Tracker

#if DEBUG
/// A single live match shows at once on a first paint, instead of waiting for
/// four matches or for the schedule.
@MainActor
final class LiveFirstMatchTests: XCTestCase {
    /// One live Union → Bramalea train; the schedule waits until released.
    private final class SlowScheduleService: GOTransitService {
        let departure: Date
        let scheduleStarted = AsyncStream<Void>.makeStream()
        let releaseSchedule = AsyncStream<Void>.makeStream()
        init(departure: Date) { self.departure = departure; super.init() }

        private func holdSchedule() async {
            scheduleStarted.continuation.yield(())
            var gate = releaseSchedule.stream.makeAsyncIterator()
            _ = await gate.next()
        }

        override func getNextService(stopCode: String) async throws -> NextServiceResponse {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_CA_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            let time = formatter.string(from: departure)
            let text = """
            {"NextService":{"StopCode":"UN","Lines":[{"StopCode":"UN","LineCode":"KI","LineName":"Kitchener",\
            "DirectionName":"KI - Kitchener GO","ScheduledDepartureTime":"\(time)","ComputedDepartureTime":"\(time)",\
            "TripNumber":"3539","Status":"M"}]}}
            """
            return try JSONDecoder().decode(NextServiceResponse.self, from: Data(text.utf8))
        }
        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            await holdSchedule()
            return Data(#"{"SchJourneys":[]}"#.utf8)
        }
        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            await holdSchedule()
            return try JSONDecoder().decode(ScheduleJourneyResponse.self, from: Data(#"{"SchJourneys":[]}"#.utf8))
        }
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }
        override func getUnionDepartures() async throws -> UnionDeparturesResponse { throw APIError.noData }
        override func getFares(from: String, to: String) async throws -> FaresResponse { throw APIError.noData }
        override func getFares(from: String, to: String, operationalDay: String) async throws -> FaresResponse { throw APIError.noData }
        override func getTripSchedule(date: String, tripNumber: String) async throws -> Data { throw APIError.noData }
    }

    private func clearSavedUnionBramaleaBoards() {
        let store = SharedDefaults.userDefaults()
        for key in store.dictionaryRepresentation().keys where key.hasPrefix("transit.cache.v1.trips.v2.UN|BR|") {
            store.removeObject(forKey: key)
        }
    }

    override func setUp() async throws { clearSavedUnionBramaleaBoards() }
    override func tearDown() async throws { clearSavedUnionBramaleaBoards() }

    func testOneLiveTripShowsBeforeTheScheduleFinishes() async throws {
        try XCTSkipUnless(NetworkMonitor.shared.isConnected, "Offline loads read the saved schedule instead")
        let departure = Date().addingTimeInterval(20 * 60)
        try XCTSkipUnless(Calendar.current.isDateInToday(departure), "Too close to midnight for a same-day live train")

        let service = SlowScheduleService(departure: departure)
        let settings = AppSettings(defaults: UserDefaults(suiteName: "LiveFirst-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: service, settings: settings, persistsRouteSelection: false)
        model.plansWithLocalNetwork = false
        model.fromStation = .union
        model.toStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        XCTAssertTrue(model.trips.isEmpty)
        let parsed = model.parseNextService(try await service.getNextService(stopCode: "UN"))
        XCTAssertEqual(parsed.map(\.tripNumber), ["3539"], "The stub's live train matches the route")

        let load = Task { await model.loadTrips(forceScheduleRefresh: true) }
        var started = service.scheduleStarted.stream.makeAsyncIterator()
        _ = await started.next()

        let deadline = Date().addingTimeInterval(3)
        while model.trips.isEmpty, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(model.trips.map(\.tripNumber), ["3539"], "The lone live match is on the board")
        XCTAssertTrue(model.isLoading || model.isLoadingMore, "…while the schedule is still loading")

        for _ in 0..<40 { service.releaseSchedule.continuation.yield(()) }
        await load.value
        XCTAssertEqual(model.trips.first?.tripNumber, "3539", "The live trip survives the final merge")
    }
}
#endif
