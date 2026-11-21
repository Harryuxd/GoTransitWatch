import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class ShellMapCorridorTests: XCTestCase {
    func testKingCityToBramptonFollowsBothRailLegsViaUnion() throws {
        let depart = Date()
        func leg(_ line: String, _ from: String, _ to: String) -> GoViewModel.JourneyLeg {
            .init(mode: .train, lineCode: line, lineName: nil, tripNumber: line,
                  boardStopCode: from, boardStopName: from, alightStopCode: to, alightStopName: to,
                  departDate: depart, arriveDate: depart.addingTimeInterval(3600))
        }
        let legs = [leg("BR", "KC", "UN"), leg("KI", "UN", "BR")]
        let controller = ShellMapController()
        controller.showSearchJourney(legs: legs, from: GOStation.station(forStopCode: "KC")!, to: GOStation.station(forStopCode: "BR")!)
        let paths = try XCTUnwrap(controller.focusSegments).filter { !$0.walking }
        XCTAssertEqual(paths.map(\.lineCode), ["BR", "KI"])
        XCTAssertTrue(paths.allSatisfy { $0.coordinates.count > 10 })
        let union = GOStation.union
        let coordinate = CLLocationCoordinate2D(latitude: union.latitude, longitude: union.longitude)
        XCTAssertLessThan(GORailTrackShapes.distanceMeters(paths[0].coordinates.last!, coordinate), 500)
        XCTAssertLessThan(GORailTrackShapes.distanceMeters(paths[1].coordinates.first!, coordinate), 500)
        XCTAssertTrue(controller.visibleLineCodes.isEmpty, "Only the trip segments should be drawn")
        let fits = controller.focusFitTrigger
        controller.showSearchJourney(legs: legs, from: GOStation.station(forStopCode: "KC")!, to: GOStation.station(forStopCode: "BR")!)
        XCTAssertEqual(controller.focusFitTrigger, fits, "Repeated refreshes preserve the rider's zoom")
        controller.setFocusPath([], lineCode: nil)
        XCTAssertNil(controller.focusSegments, "Leaving search must clear all journey overlays")
    }

    func testBusMapUsesCorrectServiceDayShapeAndClipsToBoardingStops() throws {
        let bundle = Bundle(for: Self.self)
        let file = try XCTUnwrap(bundle.url(forResource: "search_journey_map_gtfs", withExtension: "zip", subdirectory: "TestFixtures")
            ?? bundle.url(forResource: "search_journey_map_gtfs", withExtension: "zip"))
        let date = try XCTUnwrap(TransitDateParser.parseAPIDateTime("2026-10-21 18:00:00"))
        let paths = try GOBusMapGeometry.paths(data: Data(contentsOf: file), requests: [
            .init(id: "bus", number: "6501", line: "65E", date: date, from: "A", to: "B")])
        let coordinates = try XCTUnwrap(paths["bus"])
        XCTAssertEqual(coordinates.count, 3)
        XCTAssertEqual(coordinates.first!.latitude, 43.8, accuracy: 0.00001)
        XCTAssertEqual(coordinates.last!.latitude, 43.7, accuracy: 0.00001)
        XCTAssertEqual(coordinates[1].longitude, -79.48, accuracy: 0.00001, "Use the road bend, not an endpoint chord")
    }

    func testCurrentFeedMixedSearchUsesRoadShapesForEveryBusLeg() throws {
        let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("go-bus-gtfs.zip")
        guard FileManager.default.fileExists(atPath: file.path) else { throw XCTSkip("No cached GO feed") }
        let data = try Data(contentsOf: file)
        let day = try XCTUnwrap(TransitDateParser.parseAPIDateTime("2026-10-21 00:00:00"))
        let network = try RaptorPlanner.network(gtfsZip: data, serviceDate: day)
        guard !network.trips.isEmpty else { throw XCTSkip("Feed does not cover October 21") }
        let options = RaptorPlanner.plan(in: network, from: "KC", to: "BR",
            earliest: day.addingTimeInterval(17 * 3600), latest: day.addingTimeInterval(28 * 3600), now: day)
        let mixed = try XCTUnwrap(options.first { $0.isMixedMode })
        let legs = try XCTUnwrap(mixed.journeyLegs)
        let requests = legs.filter { $0.mode == .bus }.map {
            GOBusMapGeometry.Request(id: $0.id, number: $0.tripNumber!, line: $0.lineCode!,
                                    date: $0.departDate!, from: $0.boardStopCode!, to: $0.alightStopCode!)
        }
        let paths = try GOBusMapGeometry.paths(data: data, requests: requests)
        for request in requests { XCTAssertGreaterThan(paths[request.id]?.count ?? 0, 10, request.line) }
        let segments = SearchJourneyMap.segments(legs: legs, busPaths: paths)
        XCTAssertEqual(segments.filter { !$0.walking }.count, legs.count)
        let report = segments.map { "\($0.lineCode ?? "walk"): \($0.coordinates.count) points" }.joined(separator: "\n")
        let attachment = XCTAttachment(string: report)
        attachment.name = "Mixed search map geometry"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testMissingJourneyDoesNotDrawAnEndpointChord() {
        let controller = ShellMapController()
        controller.showSearchJourney(legs: [], from: .union, to: GOStation.station(forStopCode: "KC")!)
        XCTAssertNotNil(controller.focusSegments)
        XCTAssertTrue(controller.focusSegments?.isEmpty == true)
    }

    func testCorridorIncludesEndpointsAndReversesWithDepartureDirection() throws {
        let stations = GOStation.stationsAlongLine("KI")
        XCTAssertGreaterThan(stations.count, 3)
        let from = stations[1], to = stations[3]
        let forward = ShellMapController.corridorStations(from: from, to: to, stations: stations)
        let reverse = ShellMapController.corridorStations(from: to, to: from, stations: stations)
        XCTAssertEqual(forward.map(\.stopCode), Array(stations[1...3]).map(\.stopCode))
        XCTAssertEqual(reverse.map(\.stopCode), forward.reversed().map(\.stopCode))
    }

    func testSwitchingFromUnionToUPReplacesNetworkAndEndpointLabels() {
        let controller = ShellMapController()
        controller.lineMode = .all
        let stations = UPStation.bundledDefaults.map { $0.asGOStation() }
        let from = stations.first!, to = stations.last!
        controller.showCorridor(from: from, to: to, lineCode: "UP", stations: stations)
        XCTAssertEqual(controller.visibleLineCodes, ["UP"])
        XCTAssertEqual(controller.focusPathLineCode, "UP")
        XCTAssertEqual(controller.focusStartLabel, from.routeHeadlineName)
        XCTAssertEqual(controller.focusEndLabel, to.routeHeadlineName)
        XCTAssertGreaterThanOrEqual(controller.focusPath.count, 2)
        let fits = controller.focusFitTrigger
        controller.showCorridor(from: from, to: to, lineCode: "UP", stations: stations)
        XCTAssertEqual(controller.focusFitTrigger, fits, "Unchanged board refreshes must not reset a rider’s zoom")
    }

    func testBusEndpointsDoNotDrawUnrelatedRailLines() {
        let controller = ShellMapController()
        let from = GOStation.transient(code: "test-from", name: "Bus origin", locationType: "Bus Stop")
        let to = GOStation.transient(code: "test-to", name: "Bus destination", locationType: "Bus Stop")
        XCTAssertEqual(ShellMapController.corridorStations(from: from, to: to, stations: []).map(\.stopCode), [from.stopCode, to.stopCode])
        controller.showCorridor(from: from, to: to, lineCode: nil, stations: [])
        XCTAssertTrue(controller.visibleLineCodes.isEmpty)
    }

    func testLakeshoreWestCorridorFollowsLandTrackInsteadOfLakeOntarioChord() throws {
        let track = GORailTrackShapes.corridorCoordinates(
            lineCode: "LW",
            fromCode: "UN",
            toCode: "AL"
        )
        // Must have detailed GTFS rail shape vertices rather than only station pins.
        XCTAssertGreaterThan(track.count, 100)

        // Check Mimico / Humber Bay area: straight chord UN -> CL at lon -79.48 would be at lat ~43.593 (out in Lake Ontario water),
        // whereas the real rail track curves north around Humber Bay above lat 43.615.
        let humberBayPoints = track.filter { $0.longitude <= -79.46 && $0.longitude >= -79.50 }
        XCTAssertFalse(humberBayPoints.isEmpty)
        for pt in humberBayPoints {
            XCTAssertGreaterThan(pt.latitude, 43.610, "Rail track around Humber Bay must stay on land north of the shoreline")
        }
    }

    func testPolylineSplitAtLiveTrainFormsSingleContinuousPathWithoutGap() throws {
        let track = GORailTrackShapes.corridorCoordinates(
            lineCode: "LW",
            fromCode: "UN",
            toCode: "AL"
        )
        let portCredit = try XCTUnwrap(GOStation.station(forStopCode: "PO"))
        let clarkson = try XCTUnwrap(GOStation.station(forStopCode: "CL"))
        let trainCoord = CLLocationCoordinate2D(latitude: portCredit.latitude, longitude: portCredit.longitude)

        let split = try XCTUnwrap(GORailTrackShapes.splitPolyline(track, at: trainCoord))
        XCTAssertGreaterThanOrEqual(split.passed.count, 2)
        XCTAssertGreaterThanOrEqual(split.upcoming.count, 2)
        XCTAssertLessThan(split.perpendicularDistanceMeters, 5.0)

        // Passed path ends at the exact same point where upcoming path begins (single path, zero gap).
        let passedEnd = try XCTUnwrap(split.passed.last)
        let upcomingStart = try XCTUnwrap(split.upcoming.first)
        XCTAssertLessThan(GORailTrackShapes.distanceMeters(passedEnd, upcomingStart), 0.1)

        // Train at Port Credit must have smaller distanceAlongMeters than Clarkson GO (not yet passed Clarkson).
        let clarksonSplit = try XCTUnwrap(
            GORailTrackShapes.splitPolyline(
                track,
                at: CLLocationCoordinate2D(latitude: clarkson.latitude, longitude: clarkson.longitude)
            )
        )
        XCTAssertLessThan(split.distanceAlongMeters, clarksonSplit.distanceAlongMeters - 1_000)
    }

    func testDataIssueCategoriesAreRankedByLikelihood() throws {
        let firstSection = try XCTUnwrap(DataIssueCategory.sections(isBus: false).first)
        XCTAssertEqual(firstSection.title, "Platform & status")
        XCTAssertEqual(firstSection.categories, [.platform, .departureStatus, .arrivalStatus])
        XCTAssertEqual(
            DataIssueCategory.sections(isBus: false).map(\.title),
            ["Platform & status", "Delay or cancellation", "Live tracking & stops", "Live Activity, widgets & CarPlay"]
        )
        XCTAssertEqual(
            DataIssueCategory.sections(isBus: false)[1].categories,
            [.missingDelay, .wrongTimes, .missingCancellation, .wronglyCancelled]
        )
        XCTAssertEqual(
            DataIssueCategory.allCases,
            [
                .platform, .departureStatus, .arrivalStatus,
                .missingDelay, .wrongTimes, .missingCancellation, .wronglyCancelled,
                .vehicleLocation, .stops,
                .liveActivity, .widget, .carPlay,
                .other,
            ]
        )
    }

    // MARK: - My Trips Current/Past retention + history

    private func makeReminderPayload(id: String, depart: Date, arrive: Date) -> TripReminderPayload {
        TripReminderPayload(
            id: id,
            routeLabel: "Union – Oshawa",
            fromCode: "UN",
            toCode: "OS",
            fromName: "Union",
            toName: "Oshawa",
            departureDate: depart,
            arrivalDate: arrive,
            lineName: "Lakeshore East",
            lineCode: "LE",
            tripNumber: "123",
            platformText: nil,
            statusLabel: "On Time",
            statusDetail: nil,
            mode: "train"
        )
    }

    func testArrivedTripLeavesCurrentOnArrival() {
        let now = Date()
        let arrive = now.addingTimeInterval(-2 * 3600) // arrived 2h ago
        let depart = now.addingTimeInterval(-3 * 3600)
        let payload = makeReminderPayload(id: "retention", depart: depart, arrive: arrive)

        // Still riding: stays in Current.
        XCTAssertFalse(TrainTrackingManager.savedTripShouldPrune(payload, now: arrive.addingTimeInterval(-60)))

        // Train reached the rider's stop: cleared from Current (still lives in Past).
        XCTAssertTrue(TrainTrackingManager.savedTripShouldPrune(payload, now: arrive))
        XCTAssertTrue(TrainTrackingManager.savedTripHasArrived(payload, now: now))
        XCTAssertTrue(TrainTrackingManager.savedTripShouldPrune(payload, now: now))
    }

    func testSavingThenDeletingTripBeforeDepartureDoesNotAddToPast() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "test.history.\(UUID().uuidString)"))
        let store = TransitHistoryStore(defaults: defaults)
        let now = Date()
        // A future trip the rider adds and deletes seconds later.
        let payload = makeReminderPayload(
            id: "fleeting",
            depart: now.addingTimeInterval(3600),
            arrive: now.addingTimeInterval(2 * 3600)
        )

        store.recordSavedTrip(payload, recordedAt: now)

        // Existing history policy requires at least one travelled stop.
        XCTAssertFalse(store.completedTrips.contains { $0.id == "fleeting" })
        // It is also excluded from GO Wrapped.
        XCTAssertFalse(store.hasCompletedRide(id: "fleeting"))
        let arrivalYear = Calendar.current.component(.year, from: payload.arrivalDate)
        XCTAssertTrue(store.trips(in: arrivalYear).isEmpty)
    }

    func testCompletedRideUpsertsWithoutDuplicatingAndCountsInWrapped() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "test.history.\(UUID().uuidString)"))
        let store = TransitHistoryStore(defaults: defaults)
        let now = Date()
        let payload = makeReminderPayload(
            id: "ride",
            depart: now.addingTimeInterval(-3600),
            arrive: now.addingTimeInterval(-600) // arrived 10 min ago
        )

        store.recordSavedTrip(payload, recordedAt: now.addingTimeInterval(-3600)) // saved before arrival
        store.recordCompleted(payload: payload, completedAt: now)

        XCTAssertEqual(store.completedTrips.filter { $0.id == "ride" }.count, 1, "Completion must upsert, not duplicate")
        XCTAssertTrue(store.hasCompletedRide(id: "ride"))
        let year = Calendar.current.component(.year, from: now)
        XCTAssertEqual(store.trips(in: year).count, 1)
    }
}
