import XCTest
@testable import Go_Transit_Tracker

#if DEBUG
@MainActor
final class RoutesLoadMoreTests: XCTestCase {
    private final class HeldJourneyService: GOTransitService {
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            started.continuation.yield(())
            var gate = release.stream.makeAsyncIterator()
            _ = await gate.next()
            return Data(#"{"SchJourneys":[]}"#.utf8)
        }
    }

    /// A live refresh landing while the next page is loading must not strand
    /// the placeholder rows under the board.
    func testRefreshDuringLoadMoreClearsPlaceholderRows() async throws {
        let entitlements = EntitlementManager.shared
        let grantedPro = entitlements.debugGrantPro
        entitlements.debugGrantPro = true
        await entitlements.refreshEntitlements()
        defer { entitlements.debugGrantPro = grantedPro }
        try XCTSkipUnless(entitlements.freeTripLimit == nil)

        let service = HeldJourneyService()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "LoadMore-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: service, settings: settings, persistsRouteSelection: false)
        model.fromStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        model.toStation = .union
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        model.selectedServiceDate = tomorrow
        let depart = tomorrow.addingTimeInterval(8 * 3600)
        model.trips = [GoViewModel.GoTrip(
            tripNumber: "3818", lineCode: "KI", lineName: "Kitchener",
            departDate: depart, arrivalDate: depart.addingTimeInterval(43 * 60), duration: "43m",
            platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .scheduled, statusDetail: nil, mode: .train, timelineStops: nil,
            isExpress: false
        )]
        model.hasMoreScheduledTrips = true

        model.loadMoreTripsIfNeeded()
        var started = service.started.stream.makeAsyncIterator()
        _ = await started.next()
        XCTAssertTrue(model.isLoadingMore)

        model.stopAutoRefresh()
        XCTAssertFalse(model.isLoadingMore, "A superseding refresh clears the placeholder rows")

        service.release.continuation.yield(())
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(model.isLoadingMore)
        XCTAssertTrue(model.hasMoreScheduledTrips, "A cancelled page must not end pagination for the new board")
    }
}
#endif
