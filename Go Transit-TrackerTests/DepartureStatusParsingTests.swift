import XCTest
@testable import Go_Transit_Tracker

final class DepartureStatusParsingTests: XCTestCase {
    func testDepartureStatus_000() {
        XCTAssertEqual(DepartureStatus(fromString: "on time"), .onTime)
    }

    func testDepartureStatus_001() {
        XCTAssertEqual(DepartureStatus(fromString: "D"), .delayed)
    }

    func testDepartureStatus_002() {
        XCTAssertEqual(DepartureStatus(fromString: "M"), .onTime)
    }

    func testDepartureStatus_003() {
        XCTAssertEqual(DepartureStatus(fromString: "X"), .departed)
    }

    func testDepartureStatus_004() {
        XCTAssertEqual(DepartureStatus(fromString: "cancelled"), .cancelled)
    }

    func testDepartureStatus_005() {
        XCTAssertEqual(DepartureStatus(fromString: "boarding"), .boarding)
    }

    func testDepartureStatus_006() {
        XCTAssertEqual(DepartureStatus(fromString: "early"), .early)
    }

    func testDepartureStatus_007() {
        XCTAssertEqual(DepartureStatus(fromString: "late train"), .delayed)
    }

    func testDepartureStatus_008() {
        XCTAssertEqual(DepartureStatus(fromString: ""), .scheduled)
    }

    func testDepartureStatus_009() {
        XCTAssertEqual(DepartureStatus(fromString: "S"), .onTime)
    }

    func testDepartureStatus_010() {
        XCTAssertEqual(DepartureStatus(fromString: "C"), .cancelled)
    }

    func testDepartureStatus_011() {
        XCTAssertEqual(DepartureStatus(fromString: "B"), .boarding)
    }

    func testDepartureStatus_012() {
        XCTAssertEqual(DepartureStatus(fromString: "E"), .early)
    }

    func testDepartureStatus_013() {
        XCTAssertEqual(DepartureStatus(fromString: "modified"), .onTime)
    }

    func testDepartureStatus_014() {
        XCTAssertEqual(DepartureStatus(fromString: "on-time"), .onTime)
    }

    func testDepartureStatus_015() {
        XCTAssertEqual(DepartureStatus(fromString: "DELAYED"), .delayed)
    }

    func testDepartureStatus_016() {
        XCTAssertEqual(DepartureStatus(fromString: "  departed  "), .departed)
    }

    func testDepartureStatus_017() {
        XCTAssertEqual(DepartureStatus(fromString: "random"), .scheduled)
    }

    func testDepartureStatus_018() {
        XCTAssertEqual(DepartureStatus(fromString: "slightly early"), .early)
    }

    func testDepartureStatus_019() {
        XCTAssertEqual(DepartureStatus(fromString: "running late"), .delayed)
    }

    func testDepartureStatus_trackingUnavailable() {
        XCTAssertEqual(DepartureStatus(fromString: "live tracking unavailable"), .trackingUnavailable)
        XCTAssertEqual(DepartureStatus(fromString: "tracking unavailable"), .trackingUnavailable)
        XCTAssertEqual(DepartureStatus(fromString: "unavailable"), .trackingUnavailable)
        XCTAssertEqual(DepartureStatus.trackingUnavailable.label, "Live tracking unavailable")
        XCTAssertEqual(DepartureStatus.trackingUnavailable.statusUnderTimeLabel(detail: nil), "Scheduled")
    }

    func testStationDefaultPlatforms_BramptonToUnion() {
        // Brampton GO to Union Station -> Platform 2 · Scheduled
        let platform = StationDefaultPlatforms.defaultPlatform(
            fromStop: "BR",
            toStop: "UN",
            lineCode: "KI"
        )
        XCTAssertEqual(platform, "2 · Scheduled")

        // Brampton GO away from Union (e.g. to Mount Pleasant) -> Platform 1 · Scheduled
        let westboundPlatform = StationDefaultPlatforms.defaultPlatform(
            fromStop: "BR",
            toStop: "MO",
            lineCode: "KI"
        )
        XCTAssertEqual(westboundPlatform, "1 · Scheduled")
    }

    func testStationDefaultPlatforms_DisplayLabelFormatting() {
        // Raw "2 · Scheduled" → "Platform 2" (gradient marks scheduled)
        XCTAssertEqual(ShellPlatformChip.displayLabel("2 · Scheduled"), "Platform 2")

        // Legacy "Scheduled Platform 2" normalizes without duplicating prefix
        XCTAssertEqual(ShellPlatformChip.displayLabel("Scheduled Platform 2"), "Platform 2")

        // ProFeatureGate platform detail value
        let detail = ProFeatureGate.platformDetailValue(
            platform: "2 · Scheduled",
            likelyPlatform: nil,
            hasPlatformAccess: true
        )
        XCTAssertEqual(detail, "Platform 2")

        let corridorFallback = ProFeatureGate.platformDetailValue(
            platform: nil,
            likelyPlatform: nil,
            hasPlatformAccess: true,
            fromStop: "BR",
            toStop: "UN",
            lineCode: "KI"
        )
        XCTAssertEqual(corridorFallback, "Platform 2")
    }

    func testStationDefaultPlatforms_OtherStations() {
        // Port Credit to Union
        XCTAssertEqual(StationDefaultPlatforms.defaultPlatform(fromStop: "PO", toStop: "UN", lineCode: "LW"), "2 · Scheduled")
        // Exhibition to Union (Track 1 is eastbound)
        XCTAssertEqual(StationDefaultPlatforms.defaultPlatform(fromStop: "EX", toStop: "UN", lineCode: "LW"), "1 · Scheduled")
        // Exhibition away from Union (Track 2 is westbound)
        XCTAssertEqual(StationDefaultPlatforms.defaultPlatform(fromStop: "EX", toStop: "LO", lineCode: "LW"), "2 · Scheduled")
    }

    /// UP Express never publishes a platform/track field (GTFS + GTFS-RT have no such
    /// field) — the GO-pattern directional guess must never apply, even at stations
    /// (Weston, Bloor, Union, Pearson) shared with a GO line that *does* guess.
    func testStationDefaultPlatforms_UPExpressNeverGuesses() {
        XCTAssertNil(StationDefaultPlatforms.defaultPlatform(fromStop: "WE", toStop: "UN", lineCode: "UP"))
        XCTAssertNil(StationDefaultPlatforms.defaultPlatform(fromStop: "BL", toStop: "PA", lineCode: "UP"))
        XCTAssertNil(StationDefaultPlatforms.defaultPlatform(fromStop: "PA", toStop: "UN", lineCode: "UP"))
        // Sanity: the same station still guesses for an actual GO line.
        XCTAssertNotNil(StationDefaultPlatforms.defaultPlatform(fromStop: "WE", toStop: "UN", lineCode: "KI"))
    }

    /// UP Express platform chips should read "No platform info" (data genuinely
    /// doesn't exist) rather than "Platform —" (implies it's merely pending).
    func testProFeatureGate_UPExpressShowsNoPlatformInfo() {
        let raw = ProFeatureGate.platformChipRawText(
            platform: nil,
            likelyPlatform: nil,
            hasPlatformAccess: true,
            route: ProFeatureGate.RouteContext(fromStop: "UN", toStop: "PA", lineCode: "UP", destination: "PA")
        )
        XCTAssertEqual(raw, ProFeatureGate.noPlatformInfoBadge)
        XCTAssertEqual(ShellPlatformChip.displayLabel(raw), ProFeatureGate.noPlatformInfoBadge)

        // A real GO line at the same stations still gets its directional guess.
        let goRaw = ProFeatureGate.platformChipRawText(
            platform: nil,
            likelyPlatform: nil,
            hasPlatformAccess: true,
            route: ProFeatureGate.RouteContext(fromStop: "WE", toStop: "UN", lineCode: "KI", destination: "UN")
        )
        XCTAssertNotEqual(goRaw, ProFeatureGate.noPlatformInfoBadge)

        let freeRaw = ProFeatureGate.platformChipRawText(
            platform: nil,
            likelyPlatform: nil,
            hasPlatformAccess: false,
            route: ProFeatureGate.RouteContext(fromStop: "UN", toStop: "PA", lineCode: "UP", destination: "PA")
        )
        XCTAssertEqual(freeRaw, ProFeatureGate.noPlatformInfoBadge)
    }

    func testGoTrip_displayTripNumber_stripsUPServiceDayPrefix() {
        let depart = Date()
        let trip = GoViewModel.GoTrip(
            tripNumber: "20261002-4337",
            lineCode: "UP",
            lineName: "UP Express",
            departDate: depart,
            arrivalDate: depart.addingTimeInterval(1800),
            duration: "25 min",
            platform: nil,
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: .onTime,
            statusDetail: nil,
            mode: .train,
            timelineStops: nil
        )
        XCTAssertEqual(trip.displayTripNumber, "4337")
    }

    func testDualPlatformNormalization() {
        XCTAssertEqual(TripService.normalizedPlatform("7 & 8"), "7/8")
        XCTAssertEqual(TripService.normalizedPlatform("9 & 10"), "9/10")
        XCTAssertEqual(TripService.normalizedPlatform("5&6"), "5/6")
        XCTAssertEqual(TripService.normalizedPlatform("Platform 7 & 8"), "7/8")
        XCTAssertEqual(TripService.normalizedPlatform("7/8"), "7/8")
        XCTAssertEqual(TripService.normalizedPlatform("3"), "3")
    }

    func testExtractAndApplyUnionPlatforms() throws {
        let json = """
        {
            "Metadata": { "TimeStamp": "2026-09-24 18:20:00", "ErrorCode": "200", "ErrorMessage": "OK" },
            "AllDepartures": {
                "Trip": [
                    {
                        "Info": "Proceed / Avancez",
                        "TripNumber": "3779",
                        "Platform": "7 & 8",
                        "Service": "Kitchener",
                        "ServiceType": "T",
                        "Time": "2026-09-24 18:21:00"
                    }
                ]
            }
        }
        """.data(using: .utf8)!

        let response = try JSONDecoder().decode(UnionDeparturesResponse.self, from: json)
        let platforms = GoViewModel.extractUnionPlatforms(from: response)
        XCTAssertEqual(platforms["3779"], "7/8")

        let baseTrip = GoViewModel.GoTrip(
            tripNumber: "3779",
            lineCode: "KI",
            lineName: "Kitchener",
            departDate: Date(),
            arrivalDate: Date().addingTimeInterval(35 * 60),
            duration: "35m",
            platform: nil,
            likelyPlatform: "3",
            likelyPlatformConfidence: 0.85,
            likelyPlatformSampleSize: 10,
            status: .onTime,
            statusDetail: nil,
            mode: .train,
            timelineStops: nil,
            isExpress: false
        )

        let applied = GoViewModel.applyUnionPlatforms(platforms, to: [baseTrip])
        XCTAssertEqual(applied.first?.platform, "7/8")
        XCTAssertNil(applied.first?.likelyPlatform, "Confirmed live platform must clear likelyPlatform prediction")
    }

    @MainActor
    func testTripDetailCorridorDates_OriginScheduleNeverMovedEarlierByNegativeDelay() {
        let now = Date()
        let scheduledDepart = now.addingTimeInterval(7 * 60) // 6:21 PM (in 7 mins)
        let scheduledArrive = now.addingTimeInterval(42 * 60) // 6:56 PM

        let fallbackDepart = now // 6:14 PM (7 mins earlier)
        let fallbackArrive = now.addingTimeInterval(35 * 60)

        let originStop = GoViewModel.TimelineStop(
            code: "UN",
            name: "Union Station GO",
            time: scheduledDepart,
            scheduledTime: scheduledDepart,
            actualTime: nil,
            isMajor: true,
            isPassed: false
        )
        let destStop = GoViewModel.TimelineStop(
            code: "BR",
            name: "Brampton Innovation District GO",
            time: scheduledArrive,
            scheduledTime: scheduledArrive,
            actualTime: nil,
            isMajor: true,
            isPassed: false
        )

        let viewModel = TripDetailViewModel(
            tripNumber: "3779",
            fromStopCode: "UN",
            toStopCode: "BR",
            serviceDate: now
        )
        viewModel.stops = [originStop, destStop]

        // 1. scheduledCorridorDates must preserve the timetable spine (18:21) even if fallback is 18:14
        let scheduled = viewModel.scheduledCorridorDates(
            fallbackDepart: fallbackDepart,
            fallbackArrive: fallbackArrive
        )
        XCTAssertEqual(scheduled.depart, scheduledDepart)
        XCTAssertEqual(scheduled.arrive, scheduledArrive)

        // 2. Incoming equipment arrives 7m early: DelaySeconds = -420
        viewModel.liveDelaySeconds = -420
        let displayed = viewModel.displayedCorridorDates(
            fallbackDepart: fallbackDepart,
            fallbackArrive: fallbackArrive
        )

        // Origin train cannot depart ahead of schedule! Must remain 18:21 (scheduledDepart)
        XCTAssertEqual(displayed.depart, scheduledDepart)

        // Arrival at destination must NOT be advanced earlier than timetable by boarding/staging equipment
        XCTAssertEqual(displayed.arrive, scheduledArrive)

        // 3. Positive delay pushes departure back
        viewModel.liveDelaySeconds = 300 // +5 mins
        let delayed = viewModel.displayedCorridorDates(
            fallbackDepart: fallbackDepart,
            fallbackArrive: fallbackArrive
        )
        XCTAssertEqual(delayed.depart, scheduledDepart.addingTimeInterval(300))
    }

    func testNormalizeDelayText_replacesMWithMinAndRemovesSched() {
        XCTAssertEqual(ShellTripScheduleRow.normalizeDelayText("+2m"), "+2 min")
        XCTAssertEqual(ShellTripScheduleRow.normalizeDelayText("+2min"), "+2 min")
        XCTAssertEqual(ShellTripScheduleRow.normalizeDelayText("+2 min"), "+2 min")
        XCTAssertEqual(ShellTripScheduleRow.normalizeDelayText("Delayed +2m"), "+2 min")
        XCTAssertEqual(ShellTripScheduleRow.normalizeDelayText("Delayed +5 min"), "+5 min")
        XCTAssertEqual(ShellTripScheduleRow.normalizeDelayText("12 min delay"), "12 min")
        XCTAssertEqual(ShellTripScheduleRow.normalizeDelayText("+15"), "+15 min")
    }

    func testTrainConsistArt_assetName() {
        XCTAssertEqual(TrainConsistArt.parseCars("6"), 6)
        XCTAssertEqual(TrainConsistArt.parseCars("10"), 10)
        XCTAssertEqual(TrainConsistArt.parseCars("12"), 12)
        XCTAssertEqual(TrainConsistArt.parseCars("8 cars"), 8)

        XCTAssertEqual(TrainConsistArt.assetName(for: 6), "Train — 6 cars")
        XCTAssertEqual(TrainConsistArt.assetName(for: 10), "Train — 10 cars")
        XCTAssertEqual(TrainConsistArt.assetName(for: 12), "Train — 12 cars")
        XCTAssertEqual(TrainConsistArt.assetName(for: 9), "Train — 10 cars")
        XCTAssertEqual(TrainConsistArt.assetName(for: 8), "Train — 6 cars")
        XCTAssertEqual(TrainConsistArt.assetName(for: 4), "Train — 6 cars")
    }
}
