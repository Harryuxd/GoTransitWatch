import XCTest
@testable import Go_Transit_Tracker

#if DEBUG
/// A place search hands the planner's trips to the search that follows, so its
/// first rows don't wait for a second RAPTOR run.
@MainActor
final class PlannedTripSeedTests: XCTestCase {
    private let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!

    private func trip(_ number: String, hour: Int, mode: GoViewModel.ServiceMode = .train) -> GoViewModel.GoTrip {
        let depart = tomorrow.addingTimeInterval(TimeInterval(hour * 3600))
        let leg = GoViewModel.JourneyLeg(mode: mode, lineCode: "LE", lineName: "Lakeshore East", tripNumber: number,
                                         boardStopCode: "UN", boardStopName: "Union", alightStopCode: "AJ",
                                         alightStopName: "Ajax", departDate: depart, arriveDate: depart.addingTimeInterval(2940))
        return GoViewModel.GoTrip(
            tripNumber: number, lineCode: "LE", lineName: "Lakeshore East", departDate: depart,
            arrivalDate: depart.addingTimeInterval(2940), duration: "49 min", platform: nil, likelyPlatform: nil,
            likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil, status: .scheduled, statusDetail: nil,
            mode: mode, timelineStops: nil, journeyLegs: [leg]
        )
    }

    private func plan(_ trips: [GoViewModel.GoTrip]) -> PlaceTripPlanner.Plan {
        .init(pair: .init(from: "UN", to: "AJ"), trips: trips, serviceDay: tomorrow)
    }

    func testSeedIsUsedOnceForItsPairAndDay() {
        PlannedTripSeeds.store(plan([trip("9024", hour: 16)]))
        XCTAssertNil(PlannedTripSeeds.take(from: "UN", to: "AJ", serviceDay: Date()), "Another day doesn't match")
        XCTAssertNil(PlannedTripSeeds.take(from: "AJ", to: "UN", serviceDay: tomorrow), "Nor the reverse pair")
        XCTAssertEqual(PlannedTripSeeds.take(from: "UN", to: "AJ", serviceDay: tomorrow.addingTimeInterval(3600))?.map(\.tripNumber),
                       ["9024"])
        XCTAssertNil(PlannedTripSeeds.take(from: "UN", to: "AJ", serviceDay: tomorrow), "A seed is used once")
    }

    /// Journey and timetable wait until released, so only the seed can fill the board.
    private final class HeldScheduleService: GOTransitService {
        let started = AsyncStream<Void>.makeStream()
        private func hold() async throws -> Never {
            started.continuation.yield(())
            try await Task.sleep(for: .seconds(60))
            throw URLError(.timedOut)
        }
        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data { try await hold() }
        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            try await hold()
        }
        override func getFares(from: String, to: String) async throws -> FaresResponse { throw APIError.noData }
        override func getFares(from: String, to: String, operationalDay: String) async throws -> FaresResponse { throw APIError.noData }
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }
    }

    func testSearchShowsTheSeedBeforeTheSchedule() async throws {
        try XCTSkipUnless(NetworkMonitor.shared.isConnected, "Offline loads read the saved schedule instead")
        try XCTSkipUnless(AppSettings.plansWithRaptor, "Legacy planners are on")
        let entitlements = EntitlementManager.shared
        let grantedPro = entitlements.debugGrantPro
        entitlements.debugGrantPro = true
        await entitlements.refreshEntitlements()
        defer { entitlements.debugGrantPro = grantedPro }
        try XCTSkipUnless(entitlements.freeTripLimit == nil)

        let service = HeldScheduleService()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "Seed-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: service, settings: settings, persistsRouteSelection: false)
        // Union → Ajax on trains is one line, so no early RAPTOR run competes with the seed.
        model.fromStation = .union
        model.toStation = try XCTUnwrap(GOStation.station(forStopCode: "AJ"))
        model.selectedServiceDate = tomorrow
        PlannedTripSeeds.store(plan([trip("9124", hour: 17), trip("9024", hour: 16), trip("6001", hour: 15, mode: .bus)]))

        let load = Task { await model.loadTrips(forceScheduleRefresh: true) }
        var started = service.started.stream.makeAsyncIterator()
        _ = await started.next()
        let deadline = Date().addingTimeInterval(2)
        while model.trips.isEmpty, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }

        XCTAssertEqual(model.trips.map(\.tripNumber), ["9024", "9124"],
                       "The planner's train trips show while the schedule loads; the bus option is filtered for trains")
        load.cancel()
        await load.value
    }
}
#endif
