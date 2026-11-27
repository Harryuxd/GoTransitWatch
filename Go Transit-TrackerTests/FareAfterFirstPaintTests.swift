import XCTest
@testable import Go_Transit_Tracker

#if DEBUG
/// A slow Fares call must not hold the board: rows show first, the fare fills in later.
@MainActor
final class FareAfterFirstPaintTests: XCTestCase {
    private final class SlowFareService: GOTransitService {
        let day: String
        let fareDelay: Duration
        init(day: String, fareDelay: Duration) { self.day = day; self.fareDelay = fareDelay; super.init() }

        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            Data(#"{"SchJourneys":[]}"#.utf8)
        }
        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            let recorded = try String(decoding: TestFixtures.data(named: "journey_ajax_rush_hour_capped"), as: UTF8.self)
            return try JSONDecoder().decode(ScheduleJourneyResponse.self,
                                            from: Data(recorded.replacingOccurrences(of: "2026-10-13", with: day).utf8))
        }
        override func getFares(from: String, to: String) async throws -> FaresResponse {
            try await Task.sleep(for: fareDelay)
            return try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_minimal")
        }
        override func getFares(from: String, to: String, operationalDay: String) async throws -> FaresResponse {
            try await getFares(from: from, to: to)
        }
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }
        override func getTripSchedule(date: String, tripNumber: String) async throws -> Data { throw APIError.noData }
    }

    func testRowsShowBeforeASlowFare() async throws {
        try XCTSkipUnless(NetworkMonitor.shared.isConnected, "Offline loads read the saved schedule instead")
        let entitlements = EntitlementManager.shared
        let grantedPro = entitlements.debugGrantPro
        entitlements.debugGrantPro = true
        await entitlements.refreshEntitlements()
        defer { entitlements.debugGrantPro = grantedPro }
        try XCTSkipUnless(entitlements.freeTripLimit == nil)

        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let settings = AppSettings(defaults: UserDefaults(suiteName: "Fare-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: SlowFareService(day: formatter.string(from: tomorrow), fareDelay: .seconds(2)),
                                settings: settings, persistsRouteSelection: false)
        model.plansWithLocalNetwork = false
        model.fromStation = .union
        model.toStation = try XCTUnwrap(GOStation.station(forStopCode: "AJ"))
        model.selectedServiceDate = tomorrow

        let started = Date()
        let load = Task { await model.loadTrips(forceScheduleRefresh: true) }
        while model.isLoading || model.trips.isEmpty, Date().timeIntervalSince(started) < 5 {
            try await Task.sleep(for: .milliseconds(20))
        }
        let rowsAt = Date().timeIntervalSince(started)
        XCTAssertLessThan(rowsAt, 1.5, "Rows don't wait for the 2 s fare")
        XCTAssertEqual(model.trips.map(\.tripNumber), ["9024", "9624", "9124"])
        XCTAssertNil(model.routeFare, "The fare is still loading")
        XCTAssertFalse(model.isLoadingMore, "No loading rows under a finished board")
        let rowsBeforeFare = model.trips.map(\.id)

        await load.value
        XCTAssertNotNil(model.routeFare, "The fare fills in afterwards")
        XCTAssertEqual(model.trips.map(\.id), rowsBeforeFare, "Rows don't change when the fare lands")
    }
}
#endif
