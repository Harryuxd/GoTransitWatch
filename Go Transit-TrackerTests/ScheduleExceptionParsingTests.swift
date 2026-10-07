import XCTest
@testable import Go_Transit_Tracker

final class ScheduleExceptionParsingTests: XCTestCase {
    @MainActor
    func testParse_skippedStopsFromExceptionsFeed() throws {
        let response = try TestFixtures.decodeJSON(ServiceExceptionsResponse.self, named: "exceptions_train_skipped_stops")
        let trips = ScheduleExceptionParsing.tripExceptions(from: response)
        XCTAssertEqual(trips.count, 2)

        let express = try XCTUnwrap(trips.first { $0.tripNumber == "X1529" })
        XCTAssertFalse(express.isTripCancelled)
        XCTAssertEqual(express.skippedStopCodes, Set(["EX", "MI"]))
        XCTAssertTrue(express.cancelledStopCodes.isEmpty)

        let cancelledTrip = try XCTUnwrap(trips.first { $0.tripNumber == "E1965" })
        XCTAssertTrue(cancelledTrip.isTripCancelled)
    }

    func testMatcher_nonServingStopsOnCorridor() {
        let exception = TripScheduleException(
            tripNumber: "X1529",
            isTripCancelled: false,
            skippedStopCodes: ["EX", "MI"],
            cancelledStopCodes: []
        )
        let spine = ["UN", "EX", "MI", "OA", "BU"]
        let hits = ScheduleExceptionMatcher.nonServingStopsOnCorridor(
            stopCodes: spine,
            fromCode: "UN",
            toCode: "OA",
            exception: exception
        )
        XCTAssertEqual(hits, ["EX", "MI"])
    }
    @MainActor
    func testEmptySuccessIsCachedAndForceRefreshStillReloads() async {
        let cache = ScheduleExceptionsCache()
        var calls = 0
        let loader: @MainActor @Sendable () async throws -> [TripScheduleException] = {
            calls += 1
            return []
        }
        await cache.ensureLoaded(loader: loader)
        await cache.ensureLoaded(loader: loader)
        XCTAssertEqual(calls, 1)
        await cache.ensureLoaded(forceRefresh: true, loader: loader)
        XCTAssertEqual(calls, 2)
    }

    @MainActor
    func testFailedRefreshDoesNotCacheAnEmptySuccess() async {
        let cache = ScheduleExceptionsCache()
        await cache.ensureLoaded(loader: { throw URLError(.notConnectedToInternet) })
        var retried = false
        await cache.ensureLoaded(loader: {
            retried = true
            return []
        })
        XCTAssertTrue(retried)
    }

    @MainActor
    func testConcurrentEmptyLoadsAreCoalesced() async {
        let cache = ScheduleExceptionsCache()
        var calls = 0
        let loader: @MainActor @Sendable () async throws -> [TripScheduleException] = {
            calls += 1
            await Task.yield()
            return []
        }
        async let first: Void = cache.ensureLoaded(loader: loader)
        async let second: Void = cache.ensureLoaded(loader: loader)
        _ = await (first, second)
        XCTAssertEqual(calls, 1)
    }

}
