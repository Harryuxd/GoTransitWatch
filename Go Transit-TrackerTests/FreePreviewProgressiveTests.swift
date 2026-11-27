import Combine
import XCTest
@testable import Go_Transit_Tracker

#if DEBUG
/// With the two-departure preview on, progressive results must never show more
/// than the preview: early RAPTOR, now-window and place-search rows are skipped.
@MainActor
final class FreePreviewProgressiveTests: XCTestCase {
    private final class TimetableService: GOTransitService {
        let day: String
        init(day: String) { self.day = day; super.init() }
        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            Data(#"{"SchJourneys":[]}"#.utf8)
        }
        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            let recorded = try String(decoding: TestFixtures.data(named: "journey_ajax_rush_hour_capped"), as: UTF8.self)
            return try JSONDecoder().decode(ScheduleJourneyResponse.self,
                                            from: Data(recorded.replacingOccurrences(of: "2026-10-13", with: day).utf8))
        }
        override func getFares(from: String, to: String) async throws -> FaresResponse { throw APIError.noData }
        override func getFares(from: String, to: String, operationalDay: String) async throws -> FaresResponse { throw APIError.noData }
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }
        override func getTripSchedule(date: String, tripNumber: String) async throws -> Data { throw APIError.noData }
    }

    /// Earlier tests save full Union → Ajax boards; a saved board is painted before
    /// the load, so clear them to see only what this load publishes.
    private func clearSavedUnionAjaxBoards() {
        let store = SharedDefaults.userDefaults()
        for key in store.dictionaryRepresentation().keys where key.hasPrefix("transit.cache.v1.trips.v2.UN|AJ|") {
            store.removeObject(forKey: key)
        }
    }

    override func setUp() async throws { clearSavedUnionAjaxBoards() }
    override func tearDown() async throws { clearSavedUnionAjaxBoards() }

    func testPreviewRowCountHoldsThroughoutTheLoad() async throws {
        try XCTSkipUnless(NetworkMonitor.shared.isConnected, "Offline loads read the saved schedule instead")
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let settings = AppSettings(defaults: UserDefaults(suiteName: "FreeProgressive-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: TimetableService(day: formatter.string(from: tomorrow)),
                                settings: settings, persistsRouteSelection: false)
        let limit = EntitlementManager.freeTripPreviewLimit
        model.testFreeTripLimit = limit
        model.plansWithLocalNetwork = false
        model.fromStation = .union
        model.toStation = try XCTUnwrap(GOStation.station(forStopCode: "AJ"))
        model.selectedServiceDate = tomorrow

        // A place-search seed with more trips than the preview must not leak in.
        let depart = tomorrow.addingTimeInterval(15 * 3600)
        let seeded = (0..<5).map { index in
            GoViewModel.GoTrip(
                tripNumber: "S\(index)", lineCode: "LE", lineName: "Lakeshore East",
                departDate: depart.addingTimeInterval(TimeInterval(index * 600)), arrivalDate: depart.addingTimeInterval(3600),
                duration: "49 min", platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil,
                likelyPlatformSampleSize: nil, status: .scheduled, statusDetail: nil, mode: .train, timelineStops: nil
            )
        }
        PlannedTripSeeds.store(.init(pair: .init(from: "UN", to: "AJ"), trips: seeded, serviceDay: tomorrow))
        defer { _ = PlannedTripSeeds.take(from: "UN", to: "AJ", serviceDay: tomorrow) }

        var largestBoard = 0
        let watch = model.$trips.sink { largestBoard = max(largestBoard, $0.count) }
        defer { watch.cancel() }

        await model.loadTrips(forceScheduleRefresh: true)

        XCTAssertEqual(model.trips.count, limit, "The preview shows \(limit) departures")
        XCTAssertEqual(model.trips.map(\.tripNumber), ["9024", "9624"])
        XCTAssertLessThanOrEqual(largestBoard, limit, "No moment of the load showed more than the preview")
        XCTAssertFalse(model.trips.contains { $0.tripNumber?.hasPrefix("S") == true }, "Place-search rows are skipped")
    }
}
#endif
