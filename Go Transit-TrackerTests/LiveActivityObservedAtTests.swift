import XCTest
@testable import Go_Transit_Tracker

final class LiveActivityObservedAtTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func state(observedAt: Date?) -> TripReminderActivityAttributes.ContentState {
        TripReminderActivityAttributes.ContentState(
            kind: .tracking, routeLabel: "Union → Oakville",
            departureDate: now.addingTimeInterval(600), arrivalDate: now.addingTimeInterval(2400),
            lineName: "Lakeshore West", lineCode: "LW",
            statusLabel: "On time", statusDetail: nil,
            fromPlatformText: "7", toPlatformText: nil,
            isInMotion: nil, atStationCode: nil, atStationName: nil,
            observedAt: observedAt
        )
    }

    func testServerPushThatLandedDuringLocalFetchWins() {
        let fetchStartedAt = now.addingTimeInterval(-5)
        XCTAssertTrue(LiveActivityContentStatePushPolicy.isSupersededByDisplayed(
            fetchStartedAt: fetchStartedAt, displayed: state(observedAt: now.addingTimeInterval(-2)), now: now))
    }

    func testOlderDisplayedDataIsReplacedByLocalFetch() {
        XCTAssertFalse(LiveActivityContentStatePushPolicy.isSupersededByDisplayed(
            fetchStartedAt: now, displayed: state(observedAt: now.addingTimeInterval(-30)), now: now))
    }

    func testUnstampedDisplayFromOlderServerIsReplaced() {
        XCTAssertFalse(LiveActivityContentStatePushPolicy.isSupersededByDisplayed(
            fetchStartedAt: now, displayed: state(observedAt: nil), now: now))
        XCTAssertFalse(LiveActivityContentStatePushPolicy.isSupersededByDisplayed(
            fetchStartedAt: now, displayed: nil, now: now))
    }

    func testServerClockFarAheadCannotBlockLocalRefreshes() {
        XCTAssertFalse(LiveActivityContentStatePushPolicy.isSupersededByDisplayed(
            fetchStartedAt: now.addingTimeInterval(-5), displayed: state(observedAt: now.addingTimeInterval(600)), now: now))
    }

    func testObservedAtRoundTripsAndIsOptionalInPushPayloads() throws {
        let stamped = state(observedAt: now)
        let decoded = try JSONDecoder().decode(
            TripReminderActivityAttributes.ContentState.self, from: JSONEncoder().encode(stamped))
        XCTAssertEqual(decoded.observedAt, now)

        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(stamped)) as! [String: Any]
        legacy.removeValue(forKey: "observedAt")
        let decodedLegacy = try JSONDecoder().decode(
            TripReminderActivityAttributes.ContentState.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(decodedLegacy.observedAt)
    }

    func testObservedAtAloneIsNotAVisibleChange() {
        XCTAssertFalse(LiveActivityContentStatePushPolicy.hasMeaningfulChange(
            previous: state(observedAt: now.addingTimeInterval(-60)), next: state(observedAt: now)))
    }
}
