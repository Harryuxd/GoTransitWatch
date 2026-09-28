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

    func testNextPassengerStop_usesTimetableFloorWhenSpineStuckAtOrigin() {
        // Trip 3532: Brampton (BR) to Union (UN), 44 min trip.
        // At 38 min in (8:30 PM for 7:52-8:36 PM trip), glance was stuck at index 0 (BR).
        // Timetable floor must advance next stop toward Union instead of Bramalea.
        let kiCorridor = ["BR", "BE", "MA", "ET", "MD", "BL", "UN"]
        let dep = Date(timeIntervalSince1970: 1_700_000_000)
        let arr = dep.addingTimeInterval(44 * 60)
        let state: TripReminderActivityAttributes.ContentState = .tracking(
            routeLabel: "Brampton → Union",
            departureDate: dep,
            arrivalDate: arr,
            lineName: "Kitchener",
            lineCode: "KI",
            statusLabel: "Departed",
            statusDetail: nil,
            fromPlatformText: nil,
            isInMotion: true,
            atStationCode: nil,
            atStationName: nil,
            prevStopCode: nil,
            nextStopCode: nil,
            stopCodes: kiCorridor,
            lastPassedIndex: 0 // stuck at BR
        )

        let at830PM = dep.addingTimeInterval(38 * 60)
        let effectivePassed = state.effectiveLastPassedIndex(fromCode: "BR", toCode: "UN", now: at830PM)
        // 38/44 = 86.4% of 6 segments = index 5 (BL)
        XCTAssertEqual(effectivePassed, 5)

        let nextStop = state.nextPassengerStopCode(fromCode: "BR", toCode: "UN", now: at830PM)
        XCTAssertEqual(nextStop, "UN")
        XCTAssertNotEqual(nextStop, "BE") // Must NOT stay stuck on Bramalea!
    }

    func testEffectiveLastPassedIndex_pastArrival_reachesDestination() {
        let kiCorridor = ["BR", "BE", "MA", "ET", "MD", "BL", "UN"]
        let dep = Date(timeIntervalSince1970: 1_700_000_000)
        let arr = dep.addingTimeInterval(44 * 60)
        let state: TripReminderActivityAttributes.ContentState = .tracking(
            routeLabel: "Brampton → Union",
            departureDate: dep,
            arrivalDate: arr,
            lineName: "Kitchener",
            lineCode: "KI",
            statusLabel: "Departed",
            statusDetail: nil,
            fromPlatformText: nil,
            isInMotion: true,
            atStationCode: nil,
            atStationName: nil,
            prevStopCode: nil,
            nextStopCode: nil,
            stopCodes: kiCorridor,
            lastPassedIndex: 0
        )

        let pastArrival = arr.addingTimeInterval(60)
        let effectivePassed = state.effectiveLastPassedIndex(fromCode: "BR", toCode: "UN", now: pastArrival)
        XCTAssertEqual(effectivePassed, 6) // UN
    }
}
