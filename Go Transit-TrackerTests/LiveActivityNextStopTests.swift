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

    func testNextPassengerStop_timetableFloorUsesRealStopTimes_trip3625() {
        // Union 4:34 → Brampton 5:19; Bloor is 4:44. At 4:43 even spacing (6.4 min per stop)
        // had already passed Bloor and said "Next stop Mount Dennis" while GO said Next=BL.
        let codes = ["UN", "BL", "MD", "WE", "ET", "MA", "BE", "BR"]
        let dep = Date(timeIntervalSince1970: 1_700_000_000)
        let arr = dep.addingTimeInterval(45 * 60)
        var state: TripReminderActivityAttributes.ContentState = .tracking(
            routeLabel: "Union → Brampton",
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
            nextStopCode: "BL",
            stopCodes: codes,
            lastPassedIndex: 0
        )
        let at443 = dep.addingTimeInterval(9 * 60)
        XCTAssertEqual(state.nextPassengerStopCode(fromCode: "UN", toCode: "BR", now: at443), "MD")

        state.stopTimes = [0, 10, 15, 19, 24, 31, 37, 45].map { dep.addingTimeInterval(TimeInterval($0 * 60)) }
        XCTAssertEqual(state.nextPassengerStopCode(fromCode: "UN", toCode: "BR", now: at443), "BL")
        XCTAssertEqual(state.nextPassengerStopCode(fromCode: "UN", toCode: "BR", now: dep.addingTimeInterval(11 * 60)), "MD")

        // A 3 min delay on the destination clock holds Bloor until 4:47.
        let late = TripReminderActivityAttributes.ContentState.scheduledStopFloorIndex(
            stopTimes: state.stopTimes!, arrivalDate: arr.addingTimeInterval(180), now: dep.addingTimeInterval(12 * 60))
        XCTAssertEqual(late, 0)
    }

    func testStopTimes_misalignedWithStopCodesAreDroppedOnDecode() throws {
        var state = trackingState(lastPassed: 0, nextGlance: nil)
        state.stopTimes = [Date(), Date()]
        let decoded = try JSONDecoder().decode(
            TripReminderActivityAttributes.ContentState.self,
            from: JSONEncoder().encode(state)
        )
        XCTAssertNil(decoded.stopTimes)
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

    func testJourneyArcProgress_nonstopCorridor_progressesSmoothly() {
        // Trip UN -> EX (nonstop corridor, 8 min trip: 11:47 PM to 11:55 PM)
        let dep = Date(timeIntervalSince1970: 1_700_000_000)
        let arr = dep.addingTimeInterval(8 * 60) // 11:55 PM
        let stops = ["UN", "EX"]

        // 1. Before departure (hasDepartedOrigin = false)
        let preDepProgress = LiveActivityStopProgress.journeyArcProgress(
            start: dep,
            end: arr,
            now: dep.addingTimeInterval(-60),
            stopCodes: stops,
            lastPassedIndex: -1,
            hasDepartedOrigin: false
        )
        XCTAssertEqual(preDepProgress, 0.0)

        // 2. At 11:49 PM (2 min in, 6 min left): progress must be ~25%, NOT 100%!
        let at1149 = dep.addingTimeInterval(2 * 60)
        let midProgress = LiveActivityStopProgress.journeyArcProgress(
            start: dep,
            end: arr,
            now: at1149,
            stopCodes: stops,
            lastPassedIndex: 0,
            hasDepartedOrigin: true
        )
        XCTAssertEqual(midProgress, 0.25, accuracy: 0.01)

        // 3. At 11:55 PM (at arrival): progress must be 1.0 (100% full white)
        let atArrival = arr
        let arrProgress = LiveActivityStopProgress.journeyArcProgress(
            start: dep,
            end: arr,
            now: atArrival,
            stopCodes: stops,
            lastPassedIndex: 0,
            hasDepartedOrigin: true
        )
        XCTAssertEqual(arrProgress, 1.0, accuracy: 0.001)

        // 4. At 11:56 PM (past arrival): progress must stay 1.0 (100% full white)
        let at1156 = arr.addingTimeInterval(60)
        let postArrProgress = LiveActivityStopProgress.journeyArcProgress(
            start: dep,
            end: arr,
            now: at1156,
            stopCodes: stops,
            lastPassedIndex: 1,
            hasDepartedOrigin: true
        )
        XCTAssertEqual(postArrProgress, 1.0, accuracy: 0.001)
    }

    func testJourneyArcProgress_multiStopCorridor_boundsProgressToActiveLeg() {
        // Multi-stop corridor: 4 stops (3 segments: UN -> DA -> SC -> EG)
        // 30 min trip (10 min per segment)
        let dep = Date(timeIntervalSince1970: 1_700_000_000)
        let arr = dep.addingTimeInterval(30 * 60)
        let stops = ["UN", "DA", "SC", "EG"]

        // 5 min in (mid first segment, lastPassedIndex = 0):
        // timeProgress = 5/30 = 0.166, segment 0 bounds: 0.0 ... 0.333
        let at5Min = dep.addingTimeInterval(5 * 60)
        let seg0Progress = LiveActivityStopProgress.journeyArcProgress(
            start: dep,
            end: arr,
            now: at5Min,
            stopCodes: stops,
            lastPassedIndex: 0,
            hasDepartedOrigin: true
        )
        XCTAssertEqual(seg0Progress, 0.1666, accuracy: 0.01)

        // 15 min in, but glance says still on leg 0 (lastPassedIndex = 0):
        // capped to upper bound of leg 0 (0.333) so arc doesn't jump past unpassed stops
        let at15Min = dep.addingTimeInterval(15 * 60)
        let cappedProgress = LiveActivityStopProgress.journeyArcProgress(
            start: dep,
            end: arr,
            now: at15Min,
            stopCodes: stops,
            lastPassedIndex: 0,
            hasDepartedOrigin: true
        )
        XCTAssertEqual(cappedProgress, 0.3333, accuracy: 0.01)

        // Once DA passed (lastPassedIndex = 1) at 15 min:
        // lower = 0.333, upper = 0.666, timeProgress = 0.50 -> returns 0.50
        let seg1Progress = LiveActivityStopProgress.journeyArcProgress(
            start: dep,
            end: arr,
            now: at15Min,
            stopCodes: stops,
            lastPassedIndex: 1,
            hasDepartedOrigin: true
        )
        XCTAssertEqual(seg1Progress, 0.50, accuracy: 0.01)
    }

    func testStCatharines_stationLookupAndCanonicalCode() {
        let station = GOStation.station(forStopCode: "SCTH")
        XCTAssertNotNil(station)
        XCTAssertEqual(station?.name, "St. Catharines GO")
        XCTAssertEqual(station?.lines, ["LW"])
        XCTAssertEqual(GOStationStopCodes.canonical(for: "SCTH"), "SCTH")
    }

    func testTwoStopCorridor_longLeg_nextStopIsDestination_notArrived() {
        // UN -> NI trip (11:09 AM -> 2:02 PM, ~3 hours)
        let dep = Date(timeIntervalSince1970: 1_700_000_000)
        let arr = dep.addingTimeInterval(173 * 60) // 2h 53m
        let state: TripReminderActivityAttributes.ContentState = .tracking(
            routeLabel: "Union → Niagara Falls",
            departureDate: dep,
            arrivalDate: arr,
            lineName: "Lakeshore West",
            lineCode: "LW",
            statusLabel: "Departed",
            statusDetail: "23m late",
            fromPlatformText: nil,
            isInMotion: true,
            atStationCode: nil,
            atStationName: nil,
            prevStopCode: "UN",
            nextStopCode: "NI",
            stopCodes: ["UN", "NI"],
            lastPassedIndex: 0
        )

        // 1 hour 47 min in (12:56 PM, still 1h6m from 2:02 PM arrival)
        let at1h47m = dep.addingTimeInterval(107 * 60)
        let passed = state.effectiveLastPassedIndex(fromCode: "UN", toCode: "NI", now: at1h47m)
        XCTAssertEqual(passed, 0) // Still origin passed on 2-stop corridor

        let nextStop = state.nextPassengerStopCode(fromCode: "UN", toCode: "NI", now: at1h47m)
        XCTAssertEqual(nextStop, "NI")
        // Trip is far from arrived
        XCTAssertLessThan(at1h47m, arr)
    }

    func testMultiStopCorridor_stoppedAtPenultimateStation_nextIsDestination() {
        let corridor = ["UN", "OA", "BU", "AL", "CF", "SCTH", "NI"]
        let dep = Date(timeIntervalSince1970: 1_700_000_000)
        let arr = dep.addingTimeInterval(120 * 60)
        let scthIndex = 5 // SCTH
        let state: TripReminderActivityAttributes.ContentState = .tracking(
            routeLabel: "Union → Niagara Falls",
            departureDate: dep,
            arrivalDate: arr,
            lineName: "Lakeshore West",
            lineCode: "LW",
            statusLabel: "Departed",
            statusDetail: nil,
            fromPlatformText: nil,
            isInMotion: false,
            atStationCode: "SCTH",
            atStationName: "St. Catharines GO",
            prevStopCode: "CF",
            nextStopCode: "NI",
            stopCodes: corridor,
            lastPassedIndex: 4 // CF passed, now at SCTH
        )

        let nextStop = state.nextPassengerStopCode(fromCode: "UN", toCode: "NI", now: dep.addingTimeInterval(90 * 60))
        XCTAssertEqual(nextStop, "NI")
        XCTAssertEqual(state.atStationCode, "SCTH")
        XCTAssertEqual(state.isInMotion, false)
    }

    // MARK: - Express-skip safety (trip 3818: never announce a skipped stop)

    func testNextPassengerStop_servedSpineNeverNamesSkippedExpressStop() {
        // Trip 3818 class: Brampton → Union express that SKIPS Etobicoke North.
        // Train just passed Malton (MA); glance reports an internal segment code
        // ("WICE") that is NOT a passenger stop. Correct next stop is Weston (WE),
        // NOT Etobicoke North.
        let servedSpine = ["BR", "BE", "MA", "WE", "MD", "BL", "UN"]
        let dep = Date(timeIntervalSince1970: 1_700_000_000)
        let arr = dep.addingTimeInterval(50 * 60)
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
            prevStopCode: "MA",
            nextStopCode: "WICE", // internal segment code, not a passenger stop
            stopCodes: servedSpine,
            lastPassedIndex: 2 // MA passed
        )

        // ~24 min in: comfortably before arrival, train physically just past Malton.
        let now = dep.addingTimeInterval(24 * 60)
        let nextStop = state.nextPassengerStopCode(fromCode: "BR", toCode: "UN", now: now)
        XCTAssertEqual(nextStop, "WE")
        XCTAssertNotEqual(nextStop, "ET") // Must NEVER surface the skipped stop.
    }
}


extension LiveActivityNextStopTests {
    private func trip1977State(motion: Bool?, at: String?, previous: String?, next: String? = nil, passed: Int = 5) -> TripReminderActivityAttributes.ContentState {
        .tracking(
            routeLabel: "Union → Niagara Falls", departureDate: Date(timeIntervalSince1970: 1_900_000_000),
            arrivalDate: Date(timeIntervalSince1970: 1_900_007_200), lineName: "Lakeshore West", lineCode: "LW",
            statusLabel: "Departed", statusDetail: nil, fromPlatformText: nil,
            isInMotion: motion, atStationCode: at, atStationName: nil, prevStopCode: previous, nextStopCode: next,
            stopCodes: ["UN", "CL", "OA", "BO", "AP", "BU", "AL", "WR", "CF", "SCTH", "NI"], lastPassedIndex: passed
        )
    }

    func testStopNotification_missingNextAdvancesPastMovingAldershot() {
        let state = trip1977State(motion: true, at: "AL", previous: "AL")
        let result = state.intermediateStopNotificationCodes(fromCode: "UN", toCode: "NI", now: state.departureDate.addingTimeInterval(3600))
        XCTAssertEqual(result.approaching, "WR")
        XCTAssertNil(result.reached)
    }

    func testStopNotification_trip1977StaleAldershotDoesNotMaskConfederationProgress() {
        let state = trip1977State(motion: true, at: "AL", previous: "CF")
        let result = state.intermediateStopNotificationCodes(fromCode: "UN", toCode: "NI", now: state.departureDate.addingTimeInterval(3600))
        XCTAssertEqual(result.approaching, "SCTH")
        XCTAssertNil(result.reached)
    }

    func testStopNotification_stationaryAldershotAnnouncesArrivalOnly() {
        let state = trip1977State(motion: false, at: "AL", previous: "BU")
        let result = state.intermediateStopNotificationCodes(fromCode: "UN", toCode: "NI", now: state.departureDate.addingTimeInterval(3600))
        XCTAssertEqual(result.reached, "AL")
        XCTAssertNil(result.approaching)
    }

    func testStopNotification_staleStationBehindPreviousIsNotArrival() {
        let state = trip1977State(motion: false, at: "AL", previous: "CF")
        let result = state.intermediateStopNotificationCodes(fromCode: "UN", toCode: "NI", now: state.departureDate.addingTimeInterval(3600))
        XCTAssertNil(result.reached)
        XCTAssertNil(result.approaching)
    }

    func testStopNotification_unknownMotionDoesNotConfirmArrival() {
        let state = trip1977State(motion: nil, at: "AL", previous: nil)
        let result = state.intermediateStopNotificationCodes(fromCode: "UN", toCode: "NI", now: state.departureDate.addingTimeInterval(3600))
        XCTAssertNil(result.reached)
        XCTAssertNil(result.approaching)
    }

    func testStopNotification_destinationUsesDedicatedMilestone() {
        let state = trip1977State(motion: true, at: nil, previous: "SCTH", passed: 9)
        let result = state.intermediateStopNotificationCodes(fromCode: "UN", toCode: "NI", now: state.departureDate.addingTimeInterval(3600))
        XCTAssertNil(result.reached)
        XCTAssertNil(result.approaching)
    }
}
