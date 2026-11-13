import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class LiveActivityContentStateBuilderTests: XCTestCase {
    func testNewActivityCanBuildItsFirstFrameFromSavedDataWithoutLiveConfirmation() {
        let payload = samplePayload()
        LiveActivityTripUpdater.clearSessionCache(tripID: payload.id)
        let snapshot = LiveActivityTripUpdater.initialSnapshot(payload: payload)
        let state = LiveActivityContentStateBuilder.trackingState(snapshot: snapshot, payload: payload)
        XCTAssertEqual(state.departureDate, payload.departureDate)
        XCTAssertEqual(state.arrivalDate, payload.arrivalDate)
        XCTAssertEqual(state.fromPlatformText, payload.platformText)
        XCTAssertNil(snapshot.lastLiveUpdateAt, "A saved first frame must not claim a fresh live lookup")
    }
    private func samplePayload(
        from: String = "UN",
        to: String = "BR",
        stopCodes: [String]? = ["UN", "ET", "BR"]
    ) -> TripReminderPayload {
        TripReminderPayload(
            id: "test",
            routeLabel: "Union → Brampton",
            fromCode: from,
            toCode: to,
            fromName: "Union",
            toName: "Brampton",
            departureDate: Date(timeIntervalSince1970: 1_900_000_000),
            arrivalDate: Date(timeIntervalSince1970: 1_900_002_200),
            lineName: "Kitchener",
            lineCode: "KI",
            tripNumber: "7432",
            platformText: "Platform 13",
            statusLabel: "On Time",
            statusDetail: nil,
            mode: "train",
            stopCodes: stopCodes
        )
    }

    private func snapshot(
        at: String? = "UN",
        prev: String? = nil,
        next: String? = nil,
        inMotion: Bool? = false,
        departure: Date = Date(timeIntervalSince1970: 1_900_000_000),
        arrival: Date = Date(timeIntervalSince1970: 1_900_002_200),
        corridor: [String] = ["UN", "ET", "BR", "KI"]
    ) -> LiveActivityTripUpdater.Snapshot {
        LiveActivityTripUpdater.Snapshot(
            departureDate: departure,
            arrivalDate: arrival,
            statusLabel: "On Time",
            statusDetail: nil,
            fromPlatformText: "Platform 13",
            toPlatformText: "Platform 2",
            stopPlatforms: ["UN": "Platform 13", "ET": "Platform 4", "BR": "Platform 2"],
            isInMotion: inMotion,
            atStationCode: at,
            atStationName: at == "UN" ? "Union" : nil,
            prevStopCode: prev,
            nextStopCode: next,
            corridorStopCodes: corridor,
            trainLatitude: nil,
            trainLongitude: nil,
            trainDistanceToOriginKm: nil
        )
    }

    func testTracking_atOrigin_lastPassedMinusOne() {
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snapshot(at: "UN", inMotion: false),
            payload: samplePayload()
        )
        XCTAssertEqual(state.lastPassedIndex, -1)
        XCTAssertEqual(state.atStationCode, "UN")
    }

    func testTracking_applebyFlap_clampsBeforeLeavingUnion() {
        let depart = Date().addingTimeInterval(600)
        let snap = snapshot(
            at: "UN",
            prev: nil,
            next: "ET",
            inMotion: false,
            departure: depart,
            corridor: ["UN", "ET", "BR"]
        )
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snap,
            payload: samplePayload(),
            previousLastPassedIndex: 1
        )
        XCTAssertLessThanOrEqual(state.lastPassedIndex, 0)
    }

    func testTracking_departedStatus_allowsProgress() {
        var snap = snapshot(at: "ET", prev: "UN", inMotion: true, departure: Date().addingTimeInterval(-120))
        snap.statusLabel = "Departed"
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snap,
            payload: samplePayload()
        )
        XCTAssertGreaterThanOrEqual(state.lastPassedIndex, 0)
    }

    func testTracking_arrivedAtDestination_marksFullCorridor() {
        let snap = snapshot(
            at: "BR",
            inMotion: false,
            arrival: Date().addingTimeInterval(-30),
            corridor: ["UN", "ET", "BR"]
        )
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snap,
            payload: samplePayload()
        )
        XCTAssertEqual(state.lastPassedIndex, state.stopCodes.count - 1)
    }

    func testReminder_usesSpineFromGlance() {
        let state = LiveActivityContentStateBuilder.reminderState(
            snapshot: snapshot(at: "UN"),
            payload: samplePayload()
        )
        XCTAssertEqual(state.kind, .reminder)
        XCTAssertEqual(state.stopCodes, ["UN", "ET", "BR", "KI"])
    }

    func testTracking_stopCodesPreferScheduleCorridor() {
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snapshot(corridor: ["UN", "ET", "BR", "KI", "ML"]),
            payload: samplePayload(stopCodes: ["UN", "BR"])
        )
        XCTAssertEqual(state.stopCodes.count, 5)
    }

    func testHeadingStopCode_atOriginBeforeDeparture() throws {
        let state = try TestFixtures.decodeJSON(
            TripReminderActivityAttributes.ContentState.self,
            named: "content_state_tracking_golden"
        )
        let heading = state.headingStopCode(fromCode: "UN", toCode: "BR", now: Date(timeIntervalSince1970: 1_000_000_000))
        XCTAssertEqual(heading, "UN")
    }

    /// Nov 13 QA (1007, 1110): GO reports a late train at the origin "in motion" while it
    /// dwells, so motion at the origin only counts once the departure is 2+ min overdue.
    func testTracking_atOriginInMotionJustPastDeparture_staysBoarding() {
        let snap = snapshot(
            at: "UN",
            prev: nil,
            next: "ET",
            inMotion: true,
            departure: Date().addingTimeInterval(-60),
            corridor: ["UN", "ET", "BR"]
        )
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snap,
            payload: samplePayload()
        )
        XCTAssertFalse(state.hasPassedBoardingOrigin(fromCode: "UN", toCode: "BR"))
    }

    func testTracking_atOriginInMotionPastDeparture_departsOrigin() {
        let depart = Date().addingTimeInterval(-180)
        let snap = snapshot(
            at: "UN",
            prev: nil,
            next: "ET",
            inMotion: true,
            departure: depart,
            corridor: ["UN", "ET", "BR"]
        )
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snap,
            payload: samplePayload()
        )
        XCTAssertGreaterThanOrEqual(state.lastPassedIndex, 0)
        XCTAssertTrue(state.hasPassedBoardingOrigin(fromCode: "UN", toCode: "BR"))
        XCTAssertEqual(state.nextPassengerStopCode(fromCode: "UN", toCode: "BR"), "ET")
    }

    /// Trip 3982: escalating delay kept the live departure estimate a few minutes
    /// ahead of "now" every poll, but glance kept confirming the train stopped at
    /// the origin platform (`isInMotion == false`) well past that moving estimate.
    /// The clock alone must not override a live "still at origin, not moving" read.
    func testTracking_confirmedStoppedAtOriginPastDeparture_staysBoarding() {
        let depart = Date().addingTimeInterval(-600)
        let snap = snapshot(
            at: "UN",
            prev: nil,
            next: nil,
            inMotion: false,
            departure: depart,
            corridor: ["UN", "ET", "BR"]
        )
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snap,
            payload: samplePayload()
        )
        XCTAssertFalse(state.hasPassedBoardingOrigin(fromCode: "UN", toCode: "BR"))
        XCTAssertEqual(state.lastPassedIndex, -1)
    }

    /// Same confirmed-at-origin position, but `isInMotion` is unknown (nil) rather
    /// than explicitly false — still not evidence of departure.
    func testTracking_confirmedAtOriginUnknownMotionPastDeparture_staysBoarding() {
        let depart = Date().addingTimeInterval(-600)
        let snap = snapshot(
            at: "UN",
            prev: nil,
            next: nil,
            inMotion: nil,
            departure: depart,
            corridor: ["UN", "ET", "BR"]
        )
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snap,
            payload: samplePayload()
        )
        XCTAssertFalse(state.hasPassedBoardingOrigin(fromCode: "UN", toCode: "BR"))
    }

    func testExpectedDeparture_followsLiveDelayButNeverLeavesEarly() {
        let scheduled = Date(timeIntervalSince1970: 1_900_000_000)
        XCTAssertEqual(
            LiveActivityTripUpdater.expectedDeparture(scheduled: scheduled, glanceDelaySeconds: 240, nextServiceDeparture: nil),
            scheduled.addingTimeInterval(240)
        )
        XCTAssertEqual(
            LiveActivityTripUpdater.expectedDeparture(scheduled: scheduled, glanceDelaySeconds: 30, nextServiceDeparture: nil),
            scheduled
        )
        XCTAssertEqual(
            LiveActivityTripUpdater.expectedDeparture(
                scheduled: scheduled, glanceDelaySeconds: 240, nextServiceDeparture: scheduled.addingTimeInterval(360)),
            scheduled.addingTimeInterval(360)
        )
        XCTAssertEqual(
            LiveActivityTripUpdater.expectedDeparture(
                scheduled: scheduled, glanceDelaySeconds: -300, nextServiceDeparture: scheduled.addingTimeInterval(-120)),
            scheduled
        )
        XCTAssertEqual(
            LiveActivityTripUpdater.expectedDeparture(
                scheduled: scheduled, glanceDelaySeconds: nil, nextServiceDeparture: scheduled.addingTimeInterval(3 * 3600)),
            scheduled,
            "A wrong-trip NextService match must not hold the train before departure for hours"
        )
    }

    func testTracking_lateTrainShortOfOriginAfterTimetableTime_isNotDeparted_trip3760() {
        // 8:43:39 — 100 s past the 8:42 timetable time, +4 min late, still >0.8 km out.
        var snap = snapshot(at: nil, inMotion: true, departure: Date().addingTimeInterval(140),
                            corridor: ["BR", "BE", "UN"])
        snap.trainDistanceToOriginKm = 1.6
        let state = LiveActivityContentStateBuilder.trackingState(
            snapshot: snap,
            payload: samplePayload(from: "BR", to: "UN", stopCodes: ["BR", "BE", "UN"])
        )
        XCTAssertEqual(state.lastPassedIndex, -1)
        XCTAssertFalse(state.hasPassedBoardingOrigin(fromCode: "BR", toCode: "UN"))
    }

    func testTracking_carriesTimetableStopTimesAlignedToTheSpine() {
        let dep = Date(timeIntervalSince1970: 1_900_000_000)
        var snap = snapshot(corridor: ["UN", "ET", "BR"])
        snap.corridorStopTimes = [dep, dep.addingTimeInterval(1200), dep.addingTimeInterval(2200)]
        let state = LiveActivityContentStateBuilder.trackingState(snapshot: snap, payload: samplePayload())
        XCTAssertEqual(state.stopTimes, snap.corridorStopTimes)

        var partial = snapshot(corridor: ["UN", "BR"])
        partial.corridorStopTimes = [dep, dep.addingTimeInterval(2200)]
        let fallback = LiveActivityContentStateBuilder.trackingState(snapshot: partial, payload: samplePayload())
        XCTAssertNil(fallback.stopTimes, "A spine stop without a timetable time falls back to even spacing")
    }
}
