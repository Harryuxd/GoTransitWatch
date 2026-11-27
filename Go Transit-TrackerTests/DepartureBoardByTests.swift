import XCTest
@testable import Go_Transit_Tracker

/// Trip 3860 (Nov 24): GO predicted +3m, the train left +1.5m, and the rider missed it.
final class DepartureBoardByTests: XCTestCase {
    private let scheduled = Date(timeIntervalSince1970: 1_795_000_000)

    private func state(
        departure: Date,
        statusDetail: String? = nil,
        isInMotion: Bool? = nil,
        prev: String? = nil,
        next: String? = nil,
        observedAt: Date? = nil
    ) -> TripReminderActivityAttributes.ContentState {
        TripReminderActivityAttributes.ContentState(
            kind: .tracking, routeLabel: "Brampton Innovation District → Union",
            departureDate: departure, arrivalDate: scheduled.addingTimeInterval(35 * 60),
            lineName: "Kitchener", lineCode: "KI",
            statusLabel: statusDetail == nil ? "On Time" : "Delayed", statusDetail: statusDetail,
            fromPlatformText: "2", toPlatformText: nil,
            isInMotion: isInMotion, atStationCode: nil, atStationName: nil,
            prevStopCode: prev, nextStopCode: next,
            stopCodes: ["MO", "BR", "BE", "UN"], lastPassedIndex: -1,
            observedAt: observedAt
        )
    }

    func testSmallDelaysCountDownToTheTimetable() {
        for minutes in [0, 1, 3, 4] {
            let predicted = scheduled.addingTimeInterval(TimeInterval(minutes * 60))
            XCTAssertEqual(DepartureBoardBy.date(scheduled: scheduled, predicted: predicted), scheduled, "+\(minutes)m")
        }
    }

    func testLargeDelaysKeepATwoMinuteBuffer() {
        let predicted = scheduled.addingTimeInterval(8 * 60)
        XCTAssertEqual(DepartureBoardBy.date(scheduled: scheduled, predicted: predicted),
                       scheduled.addingTimeInterval(6 * 60))
        XCTAssertEqual(DepartureBoardBy.date(scheduled: scheduled, predicted: scheduled.addingTimeInterval(5 * 60)),
                       scheduled.addingTimeInterval(3 * 60))
    }

    func testCountdownUsesBoardByButKeepsThePrediction() {
        let predicted = scheduled.addingTimeInterval(3 * 60)
        let shown = state(departure: predicted, statusDetail: "+3m")
            .withBoardByCountdown(scheduledDeparture: scheduled, hasLeftOrigin: false)
        XCTAssertEqual(shown.departureDate, scheduled)
        XCTAssertEqual(shown.liveDepartureDate, predicted)
        XCTAssertEqual(shown.expectedDepartureDate, predicted)
        XCTAssertEqual(shown.statusDetail, "+3m", "the delay is still shown as text")
    }

    func testDepartedTripsKeepTheirRealDepartureTime() {
        let actual = scheduled.addingTimeInterval(90)
        let shown = state(departure: actual).withBoardByCountdown(scheduledDeparture: scheduled, hasLeftOrigin: true)
        XCTAssertEqual(shown.departureDate, actual)
        XCTAssertNil(shown.liveDepartureDate)
        XCTAssertEqual(shown.scheduledDepartureDate, scheduled)
    }

    /// A +4m train still rolling toward the stop must not read "Departed" at the board-by time.
    func testDepartureDetectionUsesThePredictionNotTheCountdown() {
        let predicted = scheduled.addingTimeInterval(4 * 60)
        let approaching = state(departure: predicted, statusDetail: "+4m", isInMotion: true, prev: "MO", next: "BR")
            .withBoardByCountdown(scheduledDeparture: scheduled, hasLeftOrigin: false)
        XCTAssertFalse(approaching.hasPassedBoardingOrigin(
            fromCode: "BR", toCode: "UN", now: scheduled.addingTimeInterval(150)))
    }

    func testStaleFeedCountsToTheTimetableInTheFinalTenMinutes() {
        let predicted = scheduled.addingTimeInterval(8 * 60)
        let shown = state(departure: predicted, statusDetail: "+8m")
            .withBoardByCountdown(scheduledDeparture: scheduled, hasLeftOrigin: false)
        XCTAssertEqual(shown.staleDepartureTarget(now: scheduled.addingTimeInterval(-15 * 60)), shown.departureDate)
        XCTAssertEqual(shown.staleDepartureTarget(now: scheduled.addingTimeInterval(-5 * 60)), scheduled)
    }

    func testNewFieldsRoundTripAndAreOptional() throws {
        let shown = state(departure: scheduled.addingTimeInterval(6 * 60), statusDetail: "+6m")
            .withBoardByCountdown(scheduledDeparture: scheduled, hasLeftOrigin: false)
        let decoded = try JSONDecoder().decode(
            TripReminderActivityAttributes.ContentState.self, from: JSONEncoder().encode(shown))
        XCTAssertEqual(decoded.liveDepartureDate, shown.liveDepartureDate)
        XCTAssertEqual(decoded.scheduledDepartureDate, scheduled)

        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(shown)) as! [String: Any]
        legacy.removeValue(forKey: "liveDepartureDate")
        legacy.removeValue(forKey: "scheduledDepartureDate")
        let old = try JSONDecoder().decode(
            TripReminderActivityAttributes.ContentState.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(old.liveDepartureDate)
        XCTAssertEqual(old.expectedDepartureDate, old.departureDate)
    }
}
