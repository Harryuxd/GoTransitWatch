import XCTest
@testable import Go_Transit_Tracker

#if DEBUG
/// No single slow source may hold the board: each runs within a time budget,
/// and a timeout is recorded so the board can say it found fewer trips.
@MainActor
final class SearchTimeBudgetTests: XCTestCase {
    /// Journey never answers (and ignores cancellation); the rail timetable answers at once.
    private final class StuckJourneyService: GOTransitService {
        /// The recorded rush hour, moved to tomorrow so no trip has departed yet.
        let day: String
        init(day: String) { self.day = day; super.init() }

        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + 30) { continuation.resume() }
            }
            return Data(#"{"SchJourneys":[]}"#.utf8)
        }

        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            let recorded = try String(decoding: TestFixtures.data(named: "journey_ajax_rush_hour_capped"), as: UTF8.self)
            let moved = recorded.replacingOccurrences(of: "2026-10-13", with: day)
            return try JSONDecoder().decode(ScheduleJourneyResponse.self, from: Data(moved.utf8))
        }

        override func getTripSchedule(date: String, tripNumber: String) async throws -> Data {
            throw URLError(.notConnectedToInternet)
        }

        override func getFares(from: String, to: String) async throws -> FaresResponse {
            throw URLError(.notConnectedToInternet)
        }

        override func getFares(from: String, to: String, operationalDay: String) async throws -> FaresResponse {
            throw URLError(.notConnectedToInternet)
        }

        override func getAllStops() async throws -> StopListResponse {
            throw URLError(.notConnectedToInternet)
        }
    }

    /// Other tests save Union → Ajax schedules; a saved day is used when a sweep
    /// is incomplete, so start and finish clean.
    private func clearSavedUnionAjaxBoards() {
        let store = SharedDefaults.userDefaults()
        for key in store.dictionaryRepresentation().keys where key.hasPrefix("transit.cache.v1.trips.v2.UN|AJ|") {
            store.removeObject(forKey: key)
        }
    }

    override func setUp() async throws { clearSavedUnionAjaxBoards() }
    override func tearDown() async throws { clearSavedUnionAjaxBoards() }

    func testHangingJourneyStillShowsTheOtherSourcesTrips() async throws {
        try XCTSkipUnless(NetworkMonitor.shared.isConnected, "Offline loads read the saved schedule instead")
        let entitlements = EntitlementManager.shared
        let grantedPro = entitlements.debugGrantPro
        entitlements.debugGrantPro = true
        await entitlements.refreshEntitlements()
        defer { entitlements.debugGrantPro = grantedPro }
        try XCTSkipUnless(entitlements.freeTripLimit == nil)

        let settings = AppSettings(defaults: UserDefaults(suiteName: "Budget-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_CA_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let day = dayFormatter.string(from: tomorrow)
        let model = GoViewModel(service: StuckJourneyService(day: day), settings: settings, persistsRouteSelection: false)
        model.sourceTimeout = .seconds(1)
        model.plansWithLocalNetwork = false
        model.fromStation = .union
        model.toStation = try XCTUnwrap(GOStation.station(forStopCode: "AJ"))
        model.selectedServiceDate = tomorrow

        let started = Date()
        await model.loadTrips(forceScheduleRefresh: true)
        let elapsed = Date().timeIntervalSince(started)

        XCTAssertLessThan(elapsed, 5, "The stuck Journey sweep stops holding the search at its budget")
        XCTAssertEqual(model.trips.map(\.tripNumber), ["9024", "9624", "9124"], "The timetable's trips are shown")
        XCTAssertTrue(model.failedSources.contains(.journeyDay), "The timeout is recorded")
        XCTAssertFalse(model.isLoading)
        XCTAssertFalse(model.isLoadingMore)
    }

    func testTimeoutReturnsTheValueWhenInTime() async {
        let value = await SourceTimeout.run(.seconds(2)) { 42 }
        XCTAssertEqual(value, 42)
    }

    func testTimeoutReleasesTheCallerEvenIfTheWorkIgnoresCancellation() async {
        let started = Date()
        let value: Int? = await SourceTimeout.run(.milliseconds(200)) {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + 5) { continuation.resume() }
            }
            return 1
        }
        XCTAssertNil(value)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    func testCancellingTheCallerReturnsAtOnce() async {
        let task = Task { () -> Int? in
            await SourceTimeout.run(.seconds(30)) {
                try? await Task.sleep(for: .seconds(30))
                return 1
            }
        }
        try? await Task.sleep(for: .milliseconds(100))
        let started = Date()
        task.cancel()
        let value = await task.value
        XCTAssertNil(value)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1)
    }
}
#endif
