import XCTest
@testable import Go_Transit_Tracker

final class TransitHistoryStoreTests: XCTestCase {
    /// Entries saved before the richer snapshot fields existed must still decode —
    /// the new fields should come back nil/false rather than throwing.
    func testCompletedTrackedTrip_decodesLegacyPayloadWithoutSnapshotFields() throws {
        let legacyJSON = """
        {
            "id": "trip-123",
            "routeLabel": "Union \u{2192} Pearson",
            "fromCode": "UN",
            "toCode": "PA",
            "lineCode": "UP",
            "lineName": "UP Express",
            "departureDate": 780000000,
            "arrivalDate": 780001800,
            "completedAt": 780002000,
            "distanceKilometres": 23.4
        }
        """
        let data = Data(legacyJSON.utf8)
        let decoded = try JSONDecoder().decode(CompletedTrackedTrip.self, from: data)

        XCTAssertEqual(decoded.id, "trip-123")
        XCTAssertNil(decoded.fromName)
        XCTAssertNil(decoded.toName)
        XCTAssertNil(decoded.tripNumber)
        XCTAssertNil(decoded.platformText)
        XCTAssertNil(decoded.statusLabel)
        XCTAssertNil(decoded.statusDetail)
        XCTAssertNil(decoded.mode)
        XCTAssertFalse(decoded.isExpress)
        XCTAssertNil(decoded.stopCodes)
    }

    /// Round-trips the richer snapshot fields a current save would include —
    /// this is the "last known details" Trip History reopens with.
    func testCompletedTrackedTrip_roundTripsSnapshotFields() throws {
        let entry = CompletedTrackedTrip(
            id: "trip-456",
            routeLabel: "Union \u{2192} Pearson",
            fromCode: "UN",
            toCode: "PA",
            lineCode: "UP",
            lineName: "UP Express",
            departureDate: Date(timeIntervalSince1970: 780000000),
            arrivalDate: Date(timeIntervalSince1970: 780001800),
            completedAt: Date(timeIntervalSince1970: 780002000),
            distanceKilometres: 23.4,
            fromName: "Union Station",
            toName: "Pearson Airport",
            tripNumber: "20260825-4028",
            platformText: ProFeatureGate.noPlatformInfoBadge,
            statusLabel: "Arrived",
            statusDetail: "5m late",
            mode: "train",
            isExpress: false,
            stopCodes: ["UN", "BL", "MD", "WE", "PA"]
        )

        let data = try JSONEncoder().encode(entry)
        let decoded = try JSONDecoder().decode(CompletedTrackedTrip.self, from: data)

        XCTAssertEqual(decoded, entry)
        XCTAssertEqual(decoded.platformText, ProFeatureGate.noPlatformInfoBadge)
        XCTAssertEqual(decoded.statusDetail, "5m late")
        XCTAssertEqual(decoded.stopCodes, ["UN", "BL", "MD", "WE", "PA"])
    }
}

@MainActor
final class CombinedJourneyHistoryTests: XCTestCase {
    private func fixture() -> (TripReminderPayload, [GoViewModel.JourneyLeg]) {
        let start = Date(timeIntervalSince1970: 1792600000)
        let bus = GoViewModel.JourneyLeg(mode: .bus, lineCode: "15", lineName: "15",
            tripNumber: "1500", boardStopCode: "00202", boardStopName: "Brantford Bus Terminal",
            alightStopCode: "01050", alightStopName: "McMaster University", departDate: start,
            arriveDate: start.addingTimeInterval(2400), intermediateStops: [
                .init(code: "bus-mid", name: "Bus street stop", time: start.addingTimeInterval(1200), isMajor: false)])
        let train = GoViewModel.JourneyLeg(mode: .train, lineCode: "KI", lineName: "Kitchener",
            tripNumber: "3900", boardStopCode: "BE", boardStopName: "Bramalea", alightStopCode: "BR", alightStopName: "Brampton",
            departDate: start.addingTimeInterval(3600), arriveDate: start.addingTimeInterval(4200))
        let payload = TripReminderPayload(id: "history-\(UUID())", routeLabel: "Brantford → Brampton",
            fromCode: "00202", toCode: "BR", fromName: "Brantford Bus Terminal", toName: "Brampton",
            departureDate: start, arrivalDate: start.addingTimeInterval(4200), lineName: "15", lineCode: "15",
            tripNumber: "1500", platformText: nil, statusLabel: DepartureStatus.trackingUnavailable.label,
            statusDetail: "Scheduled times", mode: "bus", stopCodes: ["00202", "bus-mid", "01050", "BE", "BR"])
        return (payload, [bus, train])
    }

    func testUnavailableCombinedJourneyBecomesArrivedAtFinalArrival() {
        let (payload, legs) = fixture()
        XCTAssertFalse(SavedJourneyLifecycle.hasArrived(payload: payload, legCount: legs.count, now: payload.arrivalDate.addingTimeInterval(-1)))
        XCTAssertTrue(SavedJourneyLifecycle.hasArrived(payload: payload, legCount: legs.count, now: payload.arrivalDate))
    }

    private func changingStatus(_ payload: TripReminderPayload, to status: String, mode: String = "train") throws -> TripReminderPayload {
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as! [String: Any]
        object["statusLabel"] = status
        object["mode"] = mode
        return try JSONDecoder().decode(TripReminderPayload.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func testFirstTrainArrivalDoesNotFinishConnectionAndCancellationIsNotArrival() throws {
        let (payload, _) = fixture()
        let arrived = try changingStatus(payload, to: "Arrived")
        XCTAssertFalse(SavedJourneyLifecycle.hasArrived(payload: arrived, legCount: 2, now: payload.departureDate.addingTimeInterval(2400)))
        XCTAssertTrue(SavedJourneyLifecycle.hasArrived(payload: arrived, legCount: 1, now: payload.departureDate.addingTimeInterval(2400)))
        let cancelled = try changingStatus(payload, to: "Cancelled")
        XCTAssertFalse(SavedJourneyLifecycle.hasArrived(payload: cancelled, legCount: 2, now: payload.arrivalDate.addingTimeInterval(60)))
    }

    func testBusSegmentsQualifyForHistoryButTransferWaitingDoesNot() {
        let (payload, legs) = fixture()
        XCTAssertTrue(TransitHistoryStore.heldForOneStop(payload: payload,
            heldSince: payload.departureDate.addingTimeInterval(300),
            removedAt: payload.departureDate.addingTimeInterval(2500), legs: legs))
        XCTAssertFalse(TransitHistoryStore.heldForOneStop(payload: payload,
            heldSince: payload.departureDate.addingTimeInterval(2500),
            removedAt: payload.departureDate.addingTimeInterval(3500), legs: legs))
    }

    func testBusOnlyRiderHasBusRoutesStopsAndMinutes() {
        let now = Date()
        let trip = CompletedTrackedTrip(id: "bus-only", routeLabel: "King City to Union", fromCode: "00027", toCode: "02300",
            lineCode: "65E", lineName: "65E", departureDate: now.addingTimeInterval(-2400), arrivalDate: now,
            completedAt: now, distanceKilometres: 35, fromName: "Keele St. @ Station Rd.", toName: "Union Bus Terminal",
            mode: "bus", stopCodes: ["00027", "01166", "02300"])
        let replay = TransitReplay(trips: [trip])
        XCTAssertEqual(replay.rideCount, 1)
        XCTAssertEqual(replay.busOnlyRides, 1)
        XCTAssertEqual(replay.trainOnlyRides, 0)
        XCTAssertEqual(replay.mixedRides, 0)
        XCTAssertEqual(replay.totalMinutes, 40)
        XCTAssertEqual(replay.routesTitle, "Your Top Bus Routes")
        XCTAssertEqual(replay.placesTitle, "Your Top Bus Stops")
        XCTAssertEqual(replay.topLines.first?.name, "Bus 65E")
        XCTAssertTrue(replay.topStations.contains { $0.code == "01166" })
    }

    func testCompletedHistoryPersistsLegsAndMigratesOlderEntries() throws {
        let (payload, legs) = fixture()
        let suite = "wrapped-upgrade-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        BusJourneyLegStore.shared.store(legs, forID: payload.id)
        let store = TransitHistoryStore(defaults: defaults)
        store.recordCompleted(payload: payload, completedAt: payload.arrivalDate)
        let snapshot = try XCTUnwrap(store.completedTrips.first)
        let decoded = try JSONDecoder().decode(CompletedTrackedTrip.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded.journeyLegs, legs)
        var old = snapshot
        old.journeyLegs = nil
        defaults.set(try JSONEncoder().encode([old]), forKey: "transitHistory.completedTrips.v1")
        let migrated = TransitHistoryStore(defaults: defaults)
        XCTAssertEqual(migrated.completedTrips.first?.journeyLegs, legs)
        XCTAssertEqual(TransitHistoryStore(defaults: defaults).completedTrips.first?.journeyLegs, legs)
        XCTAssertEqual(TransitReplay(trips: migrated.completedTrips).mixedRides, 1)
    }

    func testBusDistanceUsesBusStopCoordinatesWithoutRailStations() async throws {
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("go-bus-gtfs.zip")
        guard FileManager.default.fileExists(atPath: cache.path) else { throw XCTSkip("No cached GO feed") }
        let date = TransitDateParser.parseAPIDateTime("2026-10-21 22:55:00")!
        let leg = GoViewModel.JourneyLeg(mode: .bus, lineCode: "65E", lineName: "65E", tripNumber: nil,
            boardStopCode: "00027", boardStopName: "King City bus stop", alightStopCode: "02300", alightStopName: "Union Bus Terminal",
            departDate: date, arriveDate: date.addingTimeInterval(3300))
        let distance = await GOBusGTFSSchedule.shared.historyBusDistance(legs: [leg])
        XCTAssertGreaterThan(try XCTUnwrap(distance), 25)
        XCTAssertLessThan(try XCTUnwrap(distance), 80)
    }

    func testPartialAndCancelledJourneysDoNotInflateWrapped() throws {
        let (payload, legs) = fixture()
        let suite = "wrapped-eligibility-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        BusJourneyLegStore.shared.store(legs, forID: payload.id)
        let store = TransitHistoryStore(defaults: defaults)
        store.recordSavedTrip(payload, recordedAt: payload.departureDate.addingTimeInterval(2500), heldSince: payload.departureDate)
        XCTAssertEqual(store.completedTrips.count, 1)
        XCTAssertFalse(store.hasCompletedRide(id: payload.id))
        XCTAssertEqual(TransitReplay(trips: store.completedTrips).rideCount, 0)
        let cancelled = try changingStatus(payload, to: "Cancelled")
        store.recordCompleted(payload: cancelled, completedAt: payload.arrivalDate)
        XCTAssertFalse(store.hasCompletedRide(id: payload.id))
    }

    func testConcurrentBusHistoryEnrichmentSharesStopLookup() async throws {
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("go-bus-gtfs.zip")
        guard FileManager.default.fileExists(atPath: cache.path) else { throw XCTSkip("No cached GO feed") }
        let date = TransitDateParser.parseAPIDateTime("2026-10-21 22:55:00")!
        let leg = GoViewModel.JourneyLeg(mode: .bus, lineCode: "65E", lineName: "65E", tripNumber: nil,
            boardStopCode: "00027", boardStopName: "King City bus stop", alightStopCode: "02300", alightStopName: "Union Bus Terminal",
            departDate: date, arriveDate: date.addingTimeInterval(3300))
        let service = GOBusGTFSSchedule()
        async let first = service.historyBusDistance(legs: [leg])
        async let second = service.historyBusDistance(legs: [leg])
        let distances = await (first, second)
        XCTAssertGreaterThan(try XCTUnwrap(distances.0), 25)
        XCTAssertEqual(try XCTUnwrap(distances.0), try XCTUnwrap(distances.1), accuracy: 0.001)
    }

    func testWrappedCountsBothVehiclesAndBusStopsAsOneCompletedJourney() throws {
        let (payload, legs) = fixture()
        let suite = "wrapped-mixed-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        BusJourneyLegStore.shared.store(legs, forID: payload.id)
        let store = TransitHistoryStore(defaults: defaults)
        store.recordCompleted(payload: payload, completedAt: payload.arrivalDate)
        store.recordCompleted(payload: payload, completedAt: payload.arrivalDate)
        let replay = TransitReplay(trips: TransitHistoryStore(defaults: defaults).completedTrips)
        XCTAssertEqual(replay.rideCount, 1)
        XCTAssertEqual(Set(replay.topLines.map(\.lineCode)), ["15", "KI"])
        XCTAssertEqual(replay.totalMinutes, 50, "40 bus + 10 train minutes, excluding the connection")
        XCTAssertEqual(replay.topStations.first { $0.code == "bus-mid" }?.name, "Bus street stop")
    }
}
