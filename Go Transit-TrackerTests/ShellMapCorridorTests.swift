import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class ShellMapCorridorTests: XCTestCase {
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
            ["Platform & status", "Delay or cancellation", "Live tracking & stops"]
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

    func testArrivedTripStaysInCurrentForAWeekThenPrunes() {
        let now = Date()
        let arrive = now.addingTimeInterval(-2 * 3600) // arrived 2h ago
        let depart = now.addingTimeInterval(-3 * 3600)
        let payload = makeReminderPayload(id: "retention", depart: depart, arrive: arrive)

        // Arrived (past the 2-minute grace), but still inside the one-week window.
        XCTAssertTrue(TrainTrackingManager.savedTripHasArrived(payload, now: now))
        XCTAssertFalse(TrainTrackingManager.savedTripShouldPrune(payload, now: now))

        // An hour after arrival: still visible in Current.
        XCTAssertFalse(TrainTrackingManager.savedTripShouldPrune(payload, now: arrive.addingTimeInterval(3600)))

        // Eight days after arrival: cleared from Current (still lives in Past).
        XCTAssertTrue(TrainTrackingManager.savedTripShouldPrune(payload, now: arrive.addingTimeInterval(8 * 24 * 3600)))
    }

    func testSavingThenDeletingTripWithin30SecondsKeepsItInPast() throws {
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

        // Shows under Past even though it never ran...
        XCTAssertTrue(store.completedTrips.contains { $0.id == "fleeting" })
        // ...but is NOT counted as a genuine ride in GO Wrapped.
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
