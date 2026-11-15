import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class UnionPlatformEnrichmentTests: XCTestCase {

    func testTripDetailsDoesNotDowngradeConfirmedPlatformWhenScheduleFinishesLoading() {
        XCTAssertEqual(ShellPlatformChip.preferredPlatform(live: nil, schedule: "13 · Scheduled", fallback: "13"), "13")
        XCTAssertEqual(ShellPlatformChip.preferredPlatform(live: "9", schedule: "13 · Scheduled", fallback: "13"), "9")
        XCTAssertEqual(ShellPlatformChip.preferredPlatform(live: nil, schedule: "13 · Scheduled", fallback: nil), "13 · Scheduled")
        XCTAssertEqual(ShellPlatformChip.preferredPlatform(live: nil, schedule: "--", fallback: "9 · Scheduled"), "9 · Scheduled")
    }

    func testFailedLiveRefreshKeepsConfirmedPlatformVisible() async {
        final class OfflineService: GOTransitService {
            override func getActiveTrains() async throws -> ActiveTrainsResponse {
                throw URLError(.notConnectedToInternet)
            }
        }
        let model = TripDetailViewModel(tripNumber: "3775", fromStopCode: "UN", toStopCode: "MO", service: OfflineService())
        model.liveUnionPlatform = "13"
        await model.loadLiveTrainSnapshot()
        XCTAssertEqual(model.liveUnionPlatform, "13")
    }

    func testNextServiceDistinguishesPublishedActualFromScheduledPlatform() throws {
        let scheduled = try JSONDecoder().decode(TripService.self,
            from: Data(#"{"ScheduledPlatform":"2","ActualPlatform":null}"#.utf8))
        let confirmed = try JSONDecoder().decode(TripService.self,
            from: Data(#"{"ScheduledPlatform":"2","ActualPlatform":"2"}"#.utf8))
        XCTAssertTrue(ShellPlatformChip.isScheduledPlatform(scheduled.resolvedPlatform))
        XCTAssertFalse(ShellPlatformChip.isScheduledPlatform(confirmed.resolvedPlatform))
        XCTAssertEqual(ShellPlatformChip.displayLabel(scheduled.resolvedPlatform), "Platform 2")
        XCTAssertEqual(ShellPlatformChip.displayLabel(confirmed.resolvedPlatform), "Platform 2")
    }

    func testExtractNextServicePlatforms() {
        let json = """
        {
            "NextService": {
                "StopCode": "UN",
                "Lines": [
                    {
                        "LineCode": "KI",
                        "LineName": "Kitchener",
                        "DirectionName": "Mount Pleasant GO",
                        "ScheduledPlatform": "5",
                        "ActualPlatform": null,
                        "TripNumber": "3539",
                        "ScheduledDepartureTime": "2026-09-24 23:34:00",
                        "Status": "Scheduled",
                        "Trips": [
                            {
                                "TripNumber": "3539",
                                "ScheduledPlatform": "5",
                                "ActualPlatform": null,
                                "ScheduledDepartureTime": "2026-09-24 23:34:00"
                            }
                        ]
                    }
                ]
            }
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        guard let response = try? decoder.decode(NextServiceResponse.self, from: json) else {
            XCTFail("Failed to decode NextServiceResponse")
            return
        }

        let platforms = UnionViewModel.extractNextServicePlatforms(from: response)
        XCTAssertEqual(platforms["3539"], "5 · Scheduled")
        XCTAssertEqual(platforms["KI|23:34"], "5 · Scheduled")
    }

    func testApplyNextServicePlatformsFillsMissingPlatformForTrip3539() {
        let departureJson = """
        {
            "TripNumber": "3539",
            "Platform": "-",
            "Service": "Kitchener",
            "ServiceType": "T",
            "Time": "2026-09-24 23:34:00",
            "Info": "Scheduled",
            "Stops": [
                { "Code": "MO", "Name": "Mount Pleasant GO" }
            ]
        }
        """.data(using: .utf8)!

        guard let trip = try? JSONDecoder().decode(UnionDepartureTrip.self, from: departureJson),
              let mapped = UnionViewModel.mapUnionTrip(trip) else {
            XCTFail("Failed to map UnionDepartureTrip")
            return
        }

        XCTAssertNil(mapped.trip.platform, "Initial platform should be nil when UnionDepartures sends '-'")

        let platforms = ["3539": "5"]
        let enriched = UnionViewModel.applyNextServicePlatforms(platforms, to: [mapped])

        XCTAssertEqual(enriched.count, 1)
        XCTAssertEqual(enriched[0].trip.platform, "5")
    }

    func testApplyNextServicePlatformsPreservesConfirmedBoardingGate() {
        let departureJson = """
        {
            "TripNumber": "3539",
            "Platform": "7/8",
            "Service": "Kitchener",
            "ServiceType": "T",
            "Time": "2026-09-24 23:34:00",
            "Info": "Boarding",
            "Stops": [
                { "Code": "MO", "Name": "Mount Pleasant GO" }
            ]
        }
        """.data(using: .utf8)!

        guard let trip = try? JSONDecoder().decode(UnionDepartureTrip.self, from: departureJson),
              let mapped = UnionViewModel.mapUnionTrip(trip) else {
            XCTFail("Failed to map UnionDepartureTrip")
            return
        }

        XCTAssertEqual(mapped.trip.platform, "7/8")

        // NextService scheduled platform is 5, but live gate is 7/8
        let platforms = ["3539": "5"]
        let enriched = UnionViewModel.applyNextServicePlatforms(platforms, to: [mapped])

        XCTAssertEqual(enriched[0].trip.platform, "7/8", "Should preserve live boarding gate platform")
    }

    func testApplyNextServicePlatformsFallbackToLineAndTime() {
        let departureJson = """
        {
            "TripNumber": null,
            "Platform": "-",
            "Service": "Kitchener",
            "ServiceType": "T",
            "Time": "2026-09-24 23:34:00",
            "Info": "Scheduled",
            "Stops": [
                { "Code": "MO", "Name": "Mount Pleasant GO" }
            ]
        }
        """.data(using: .utf8)!

        guard let trip = try? JSONDecoder().decode(UnionDepartureTrip.self, from: departureJson),
              let mapped = UnionViewModel.mapUnionTrip(trip) else {
            XCTFail("Failed to map UnionDepartureTrip")
            return
        }

        let platforms = ["KI|23:34": "5"]
        let enriched = UnionViewModel.applyNextServicePlatforms(platforms, to: [mapped])

        XCTAssertEqual(enriched[0].trip.platform, "5")
    }

    func testEnrichWithScheduledPlatformsFromPatterns() {
        let departureJson = """
        {
            "TripNumber": "1977",
            "Platform": "-",
            "Service": "Lakeshore West",
            "ServiceType": "T",
            "Time": "2026-09-24 17:30:00",
            "Info": "Scheduled",
            "Stops": [
                { "Code": "NI", "Name": "Niagara Falls GO" }
            ]
        }
        """.data(using: .utf8)!

        guard let trip = try? JSONDecoder().decode(UnionDepartureTrip.self, from: departureJson),
              let mapped = UnionViewModel.mapUnionTrip(trip) else {
            XCTFail("Failed to map UnionDepartureTrip")
            return
        }

        let key = PlatformPatternsStore.platformPatternKey(
            fromStop: "UN",
            toStop: "NI",
            tripNumber: "1977",
            lineCode: "LW",
            departDate: mapped.trip.departDate
        )
        let patterns = [
            key: PlatformPattern(total: 5, counts: ["9": 5], updatedAt: Date())
        ]

        let enriched = UnionViewModel.enrichWithScheduledPlatforms(
            [mapped],
            patterns: patterns
        )

        XCTAssertEqual(enriched[0].trip.likelyPlatform, "9")
        XCTAssertNil(enriched[0].trip.platform)
    }

    func testEnrichWithScheduledPlatformsFromSavedTrips() {
        let departureJson = """
        {
            "TripNumber": "1977",
            "Platform": "-",
            "Service": "Lakeshore West",
            "ServiceType": "T",
            "Time": "2026-09-24 17:30:00",
            "Info": "Scheduled",
            "Stops": [
                { "Code": "NI", "Name": "Niagara Falls GO" }
            ]
        }
        """.data(using: .utf8)!

        guard let trip = try? JSONDecoder().decode(UnionDepartureTrip.self, from: departureJson),
              let mapped = UnionViewModel.mapUnionTrip(trip) else {
            XCTFail("Failed to map UnionDepartureTrip")
            return
        }

        let savedTrip = TripReminderPayload(
            id: "track-save|1977|LW|UN-NI|1789963200",
            routeLabel: "Lakeshore West",
            fromCode: "UN",
            toCode: "NI",
            fromName: "Union Station",
            toName: "Niagara Falls",
            departureDate: mapped.trip.departDate,
            arrivalDate: mapped.trip.arrivalDate,
            lineName: "Lakeshore West",
            lineCode: "LW",
            tripNumber: "1977",
            platformText: "Scheduled Platform 9",
            statusLabel: "Scheduled",
            statusDetail: nil,
            mode: "train",
            stopCodes: ["UN", "NI"],
            isExpress: false
        )

        let enriched = UnionViewModel.enrichWithScheduledPlatforms(
            [mapped],
            patterns: [:],
            savedTrips: [savedTrip]
        )

        XCTAssertEqual(enriched[0].trip.likelyPlatform, "9")
    }

    // MARK: - Union time rollover

    private func unionTrip(time: String) throws -> UnionDepartureTrip {
        try JSONDecoder().decode(UnionDepartureTrip.self, from: Data("""
        {"TripNumber":"9340","Platform":"7 & 8","Service":"Lakeshore East","ServiceType":"T","Time":"\(time)","Info":"Proceed / Avancez"}
        """.utf8))
    }

    private func localDate(_ text: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_CA_POSIX")
        f.timeZone = TimeZone(identifier: "America/Toronto")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.date(from: text)!
    }

    /// Stale feed: last night's 00:50 train still listed at 11:26 the next morning.
    /// It must stay in the past (not become a departure ~13h away) so the board
    /// hides it and falls back to the schedule.
    func testStaleOvernightUnionTripIsNotRolledIntoTomorrow() throws {
        let now = localDate("2026-11-14 11:26:00")
        let mapped = try XCTUnwrap(UnionViewModel.mapUnionTrip(try unionTrip(time: "2026-11-14 00:50:00"), now: now))
        XCTAssertLessThan(mapped.trip.departDate, now)
        XCTAssertEqual(mapped.trip.departDate, localDate("2026-11-14 00:50:00"))
    }

    /// Genuine quirk: a just-after-midnight trip stamped with the service day's date.
    func testPostMidnightUnionTripStillRollsForward() throws {
        let now = localDate("2026-10-02 23:55:00")
        let mapped = try XCTUnwrap(UnionViewModel.mapUnionTrip(try unionTrip(time: "2026-10-02 00:08:00"), now: now))
        XCTAssertEqual(mapped.trip.departDate, localDate("2026-10-03 00:08:00"))
    }

    // MARK: - Schedule/Line board rows

    private func lwShortTurn() -> BusRouteTrip {
        func stop(_ code: String, _ order: Int, _ time: String) -> BusRouteStop {
            BusRouteStop(code: code, order: order, time: time, sortingTime: nil, isMajor: false)
        }
        return BusRouteTrip(lineCode: "LW", direction: "W", type: "T", number: "1017",
                            display: "LW - Aldershot GO",
                            stops: [stop("UN", 1, "2026-11-14 12:17:00"),
                                    stop("EX", 2, "2026-11-14 12:25:00"),
                                    stop("OA", 3, "2026-11-14 12:52:00"),
                                    stop("AL", 4, "2026-11-14 13:26:00")])
    }

    /// Weekend Lakeshore West short-turns must appear on the Union board with their real
    /// terminus (they never showed when the board only queried the line's farthest station).
    func testScheduleLineShortTurnBecomesUnionDeparture() throws {
        let (trip, endpoint) = try XCTUnwrap(UnionViewModel.unionBoardTrip(from: lwShortTurn(), lineCode: "LW", direction: .departures))
        XCTAssertEqual(trip.tripNumber, "1017")
        XCTAssertEqual(endpoint.stopCode, "AL")
        XCTAssertEqual(trip.departDate, localDate("2026-11-14 12:17:00"))
        XCTAssertEqual(trip.arrivalDate, localDate("2026-11-14 13:26:00"))
        XCTAssertEqual(trip.timelineStops?.count, 4)
    }

    func testScheduleLineTripLeavingUnionIsNotAnArrival() {
        XCTAssertNil(UnionViewModel.unionBoardTrip(from: lwShortTurn(), lineCode: "LW", direction: .arrivals))
    }
}
