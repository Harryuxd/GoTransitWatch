import XCTest
@testable import Go_Transit_Tracker

#if DEBUG
/// Today's board only shows trips still to leave, so Journey windows that start
/// well before now aren't requested; another day sweeps the whole day.
@MainActor
final class JourneyWindowTests: XCTestCase {
    private final class RecordingService: GOTransitService {
        private let lock = NSLock()
        private var starts: [String] = []
        var requestedStarts: [String] { lock.withLock { starts.sorted() } }
        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            lock.withLock { starts.append(startTime) }
            return Data(#"{"SchJourneys":[]}"#.utf8)
        }
        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            try JSONDecoder().decode(ScheduleJourneyResponse.self, from: Data(#"{"SchJourneys":[]}"#.utf8))
        }
        override func getNextService(stopCode: String) async throws -> NextServiceResponse {
            try JSONDecoder().decode(NextServiceResponse.self, from: Data(#"{"NextService":{"Lines":[]}}"#.utf8))
        }
        override func getUnionDepartures() async throws -> UnionDeparturesResponse { throw APIError.noData }
        override func getFares(from: String, to: String) async throws -> FaresResponse { throw APIError.noData }
        override func getFares(from: String, to: String, operationalDay: String) async throws -> FaresResponse { throw APIError.noData }
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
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

    private func requestedWindows(for date: Date) async throws -> [String] {
        let entitlements = EntitlementManager.shared
        let grantedPro = entitlements.debugGrantPro
        entitlements.debugGrantPro = true
        await entitlements.refreshEntitlements()
        defer { entitlements.debugGrantPro = grantedPro }
        try XCTSkipUnless(entitlements.freeTripLimit == nil)
        let service = RecordingService()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "Windows-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: service, settings: settings, persistsRouteSelection: false)
        model.plansWithLocalNetwork = false
        model.fromStation = .union
        model.toStation = try XCTUnwrap(GOStation.station(forStopCode: "AJ"))
        _ = await model.loadScheduledTrips(for: date, forceRefresh: true)
        return service.requestedStarts
    }

    func testTodaySkipsWindowsThatOnlyReturnDepartedTrips() async throws {
        try XCTSkipUnless(NetworkMonitor.shared.isConnected, "Offline loads read the saved schedule instead")
        let now = Date()
        let hour = Calendar.current.component(.hour, from: now)
        let nowWindow = hour - hour % 2
        let expected = stride(from: max(0, nowWindow - 2), through: 22, by: 2).map { String(format: "%02d00", $0) }
        let requested = try await requestedWindows(for: now)
        XCTAssertEqual(requested, expected, "From one window before now to the end of the day")
    }

    func testAnotherDaySweepsTheWholeDay() async throws {
        try XCTSkipUnless(NetworkMonitor.shared.isConnected, "Offline loads read the saved schedule instead")
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        let requested = try await requestedWindows(for: tomorrow)
        XCTAssertEqual(requested, stride(from: 0, through: 22, by: 2).map { String(format: "%02d00", $0) })
    }
}
#endif
