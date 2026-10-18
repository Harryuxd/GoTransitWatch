import XCTest
@testable import Go_Transit_Tracker

final class LiveActivityClockPolicyTests: XCTestCase {
    func testBoardingSnapshotExpiresAtDepartureWithoutAnotherPoll() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let departure = now.addingTimeInterval(60)
        XCTAssertEqual(LiveActivityClockPolicy.staleDate(departure: departure,
            arrival: now.addingTimeInterval(3600), observedAt: now, now: now), departure)
    }

    func testCachedLiveDataCannotRenewFreshness() {
        let now = Date()
        let observed = now.addingTimeInterval(-300)
        XCTAssertLessThan(LiveActivityClockPolicy.staleDate(departure: now.addingTimeInterval(-60),
            arrival: now.addingTimeInterval(3600), observedAt: observed, now: now), now)
    }

    func testTripTrackedEarlyStaysFreshUntilTheServerTakesOver() {
        let now = Date()
        let departure = now.addingTimeInterval(84 * 60)
        let handoff = departure.addingTimeInterval(-25 * 60)
        XCTAssertEqual(LiveActivityClockPolicy.staleDate(departure: departure,
            arrival: departure.addingTimeInterval(2400), observedAt: nil, now: now), handoff)
        XCTAssertEqual(LiveActivityClockPolicy.staleDate(departure: departure,
            arrival: departure.addingTimeInterval(2400), observedAt: now, now: now), handoff)
    }

    func testMissingLiveDataIsImmediatelyMarkedStale() {
        let now = Date()
        XCTAssertLessThan(LiveActivityClockPolicy.staleDate(departure: now.addingTimeInterval(600),
            arrival: now.addingTimeInterval(3600), observedAt: nil, now: now), now)
    }

    func testEnRouteSnapshotExpiresBeforeArrival() {
        let now = Date()
        XCTAssertEqual(LiveActivityClockPolicy.staleDate(departure: now.addingTimeInterval(-60),
            arrival: now.addingTimeInterval(3600), observedAt: now, now: now), now.addingTimeInterval(120))
    }

    func testSystemTimerRetainsItsDeadlineAfterAppSuspension() {
        let start = Date()
        let target = start.addingTimeInterval(120)
        let range = LiveActivityClockPolicy.timerInterval(until: target, now: start)
        XCTAssertEqual(range.upperBound, target)
        XCTAssertLessThan(range.lowerBound, range.upperBound)
        let after = LiveActivityClockPolicy.timerInterval(until: target, now: target.addingTimeInterval(300))
        XCTAssertEqual(after.upperBound, target, "An expired timer must not silently start a new countdown")
        XCTAssertLessThan(after.lowerBound, after.upperBound)
    }

    func testDateParserCanBeUsedConcurrentlyAndPreservesPostMidnightDates() async {
        let raw = "2026-10-16 25:22:15"
        let expected = TransitDateParser.parseAPIDateTime("2026-10-17 01:22:15")
        XCTAssertNotNil(expected)
        await withTaskGroup(of: Date?.self) { group in
            for _ in 0..<100 { group.addTask { TransitDateParser.parseAPIDateTime(raw) } }
            for await parsed in group { XCTAssertEqual(parsed, expected) }
        }
    }
}
