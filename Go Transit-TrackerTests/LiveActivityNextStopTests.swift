import XCTest
@testable import Go_Transit_Tracker

final class LiveActivityNextStopTests: XCTestCase {
    private let corridor = ["UN", "BL", "MD", "WS", "ET", "MA", "BE", "KI"]

    private func trackingState(
        lastPassed: Int,
        nextGlance: String?,
        inMotion: Bool? = true,
        departure: Date = Date(timeIntervalSince1970: 1_900_000_000),
        arrival: Date = Date(timeIntervalSince1970: 1_900_003_600)
    ) -> TripReminderActivityAttributes.ContentState {
        .tracking(
            routeLabel: "Union → Kitchener",
            departureDate: departure,
            arrivalDate: arrival,
            lineName: "Kitchener",
            lineCode: "KI",
            statusLabel: "Departed",
            statusDetail: nil,
            fromPlatformText: nil,
            isInMotion: inMotion,
            atStationCode: nil,
            atStationName: nil,
            prevStopCode: lastPassed >= 0 ? corridor[lastPassed] : nil,
            nextStopCode: nextGlance,
            stopCodes: corridor,
            lastPassedIndex: lastPassed
        )
    }

    func testNextPassengerStop_prefersGlanceNextWhenSpineLags() {
        // Spine still thinks ET is next, but glance says Malton — show Malton (trip 3823 class).
        let state = trackingState(lastPassed: 3, nextGlance: "MA")
        let next = state.nextPassengerStopCode(fromCode: "UN", toCode: "KI")
        XCTAssertEqual(next, "MA")
    }

    func testNextPassengerStop_usesSpineWhenGlanceMissing() {
        let state = trackingState(lastPassed: 4, nextGlance: nil)
        let next = state.nextPassengerStopCode(fromCode: "UN", toCode: "KI")
        XCTAssertEqual(next, "MA")
    }

    func testNextPassengerStop_ignoresGlanceNextBehindSpine() {
        let state = trackingState(lastPassed: 5, nextGlance: "ET")
        let next = state.nextPassengerStopCode(fromCode: "UN", toCode: "KI")
        XCTAssertEqual(next, "BE")
    }
}
