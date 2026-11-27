import XCTest
@testable import Go_Transit_Tracker

#if DEBUG
/// A new search must cancel the one still loading, including its network work,
/// instead of letting it finish in the background (docs/perf/trip-detail-hang-2026-11.md
/// recorded four overlapping loads for one search).
@MainActor
final class SupersededSearchCancellationTests: XCTestCase {
    /// Journey and timetable requests wait until cancelled; counts both.
    private final class HangingService: GOTransitService {
        private let lock = NSLock()
        private var _started = 0
        private var _cancelled = 0
        var started: Int { lock.withLock { _started } }
        var cancelled: Int { lock.withLock { _cancelled } }

        private func hang() async throws -> Never {
            lock.withLock { _started += 1 }
            do {
                try await Task.sleep(for: .seconds(60))
            } catch {
                lock.withLock { _cancelled += 1 }
                throw error
            }
            throw URLError(.timedOut)
        }

        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            try await hang()
        }

        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            try await hang()
        }

        override func getFares(from: String, to: String) async throws -> FaresResponse {
            throw URLError(.notConnectedToInternet)
        }

        override func getFares(from: String, to: String, operationalDay: String) async throws -> FaresResponse {
            throw URLError(.notConnectedToInternet)
        }
    }

    private func makeModel(_ service: GOTransitService) throws -> GoViewModel {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "Superseded-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: service, settings: settings, persistsRouteSelection: false)
        model.fromStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        model.toStation = .union
        // Tomorrow: the board loads from the schedule only (no live NextService call).
        model.selectedServiceDate = Calendar.current.date(byAdding: .day, value: 1,
                                                          to: Calendar.current.startOfDay(for: Date()))!
        return model
    }

    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    func testNewSearchCancelsTheOneStillLoading() async throws {
        try XCTSkipUnless(NetworkMonitor.shared.isConnected, "Offline loads read the saved schedule instead")
        let service = HangingService()
        let model = try makeModel(service)

        let first = Task { await model.loadTrips(forceScheduleRefresh: true) }
        await waitUntil { service.started > 0 }
        let startedByFirst = service.started
        XCTAssertGreaterThan(startedByFirst, 0, "The first search reached the network")

        let second = Task { await model.loadTrips(forceScheduleRefresh: true) }
        let firstFinished = Date()
        await first.value
        XCTAssertLessThan(Date().timeIntervalSince(firstFinished), 2, "The superseded search stops promptly")
        await waitUntil { service.cancelled >= startedByFirst }
        XCTAssertGreaterThanOrEqual(service.cancelled, startedByFirst, "Its in-flight requests were cancelled")

        second.cancel()
        await second.value
        XCTAssertFalse(model.isLoading, "A cancelled load clears the spinner")
    }

    func testCancellingTheCallerCancelsTheLoad() async throws {
        try XCTSkipUnless(NetworkMonitor.shared.isConnected, "Offline loads read the saved schedule instead")
        let service = HangingService()
        let model = try makeModel(service)

        let load = Task { await model.loadTrips(forceScheduleRefresh: true) }
        await waitUntil { service.started > 0 }
        load.cancel()
        await load.value
        // The search returns at once; its requests finish cancelling just after.
        await waitUntil { service.cancelled == service.started }
        XCTAssertEqual(service.cancelled, service.started, "Leaving Search stops its requests")
        XCTAssertNil(model.error, "A cancelled search doesn't show an error")
    }
}
#endif
