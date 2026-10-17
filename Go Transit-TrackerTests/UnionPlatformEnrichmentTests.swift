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
}
