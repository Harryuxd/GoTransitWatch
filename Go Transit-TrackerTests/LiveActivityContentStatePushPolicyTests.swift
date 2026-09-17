import XCTest
@testable import Go_Transit_Tracker

final class LiveActivityContentStatePushPolicyTests: XCTestCase {
    private func sampleState(
        statusLabel: String = "On Time",
        lastPassedIndex: Int = 0,
        arrival: Date = Date(timeIntervalSinceReferenceDate: 800_000),
        distanceKm: Double? = nil
    ) -> TripReminderActivityAttributes.ContentState {
        TripReminderActivityAttributes.ContentState(
            kind: .tracking,
            routeLabel: "A -> B",
            departureDate: Date(timeIntervalSinceReferenceDate: 799_000),
            arrivalDate: arrival,
            lineName: "Kitchener",
            lineCode: "KI",
            statusLabel: statusLabel,
            statusDetail: nil,
            fromPlatformText: "4",
            toPlatformText: nil,
            stopPlatforms: [:],
            isInMotion: true,
            atStationCode: nil,
            atStationName: nil,
            stopCodes: ["UN", "BR"],
            lastPassedIndex: lastPassedIndex,
            trainDistanceToOriginKm: distanceKm
        )
    }

    func testNoChange_returnsFalse() {
        let state = sampleState()
        XCTAssertFalse(
            LiveActivityContentStatePushPolicy.hasMeaningfulChange(previous: state, next: state)
        )
    }

    func testStatusChange_returnsTrue() {
        let previous = sampleState()
        let next = sampleState(statusLabel: "Delayed")
        XCTAssertTrue(
            LiveActivityContentStatePushPolicy.hasMeaningfulChange(previous: previous, next: next)
        )
    }

    func testDistanceJitterUnderOneKm_returnsFalse() {
        let previous = sampleState(distanceKm: 10.2)
        let next = sampleState(distanceKm: 10.7)
        XCTAssertFalse(
            LiveActivityContentStatePushPolicy.hasMeaningfulChange(previous: previous, next: next)
        )
    }

    func testDistanceChangeOverOneKm_returnsTrue() {
        let previous = sampleState(distanceKm: 10)
        let next = sampleState(distanceKm: 11.5)
        XCTAssertTrue(
            LiveActivityContentStatePushPolicy.hasMeaningfulChange(previous: previous, next: next)
        )
    }

    func testNilPrevious_returnsTrue() {
        let next = sampleState()
        XCTAssertTrue(
            LiveActivityContentStatePushPolicy.hasMeaningfulChange(previous: nil, next: next)
        )
    }
}
