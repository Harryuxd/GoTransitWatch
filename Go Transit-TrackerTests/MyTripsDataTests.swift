import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class MyTripsDataTests: XCTestCase {
    private func shortBusPayload(arrival: Date, now: Date) -> TripReminderPayload {
        let trip = GoViewModel.GoTrip(tripNumber: "bus-lifecycle", lineCode: "17", lineName: "17",
            departDate: now.addingTimeInterval(-13 * 60), arrivalDate: arrival, duration: "10 min",
            platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .trackingUnavailable, statusDetail: nil, mode: .bus, timelineStops: nil)
        return TripPayloadFactory.makePayload(trip: trip,
            from: .transient(code: "00201", name: "University of Guelph", locationType: "Bus Stop"),
            to: .transient(code: "02519", name: "Guelph Central", locationType: "Bus Stop"), hasPlatformAccess: true)
    }

    func testTenMinuteBusPrunesAtActualArrivalEvenIfRecentlySaved() {
        let now = Date()
        let payload = shortBusPayload(arrival: now.addingTimeInterval(-3 * 60), now: now)
        XCTAssertTrue(TrainTrackingManager.savedTripShouldPrune(payload, now: now, trackedAt: now.addingTimeInterval(-240)))
        XCTAssertTrue(TrainTrackingManager.savedTripShouldPrune(payload, now: payload.arrivalDate))
        XCTAssertFalse(TrainTrackingManager.savedTripShouldPrune(payload, now: payload.arrivalDate.addingTimeInterval(-1)))
    }

    func testLiveTrackingOnlyStartsWithinThreeHoursOfDeparture() {
        let now = Date()
        let soon = shortBusPayload(arrival: now.addingTimeInterval(2 * 3600), now: now)
        XCTAssertTrue(TrainTrackingManager.isWithinLiveTrackingWindow(soon, now: now))

        // Same trip seen a day earlier: too far out for a Live Activity.
        XCTAssertFalse(TrainTrackingManager.isWithinLiveTrackingWindow(soon, now: soon.departureDate.addingTimeInterval(-24 * 3600)))
        XCTAssertFalse(TrainTrackingManager.isWithinLiveTrackingWindow(soon, now: soon.departureDate.addingTimeInterval(-3 * 3600 - 60)))
        XCTAssertTrue(TrainTrackingManager.isWithinLiveTrackingWindow(soon, now: soon.departureDate.addingTimeInterval(-3 * 3600)))
    }

    func testDelayedArrivalRemainsVisibleUntilUpdatedETA() {
        let now = Date()
        let payload = shortBusPayload(arrival: now.addingTimeInterval(120), now: now)
        XCTAssertFalse(TrainTrackingManager.savedTripShouldPrune(payload, now: now))
        XCTAssertEqual(TrainTrackingManager.effectiveDestinationArrival(for: payload), payload.arrivalDate)
    }

    func testBusNotificationsUseBusCopyAndDoNotClaimScheduleIsLive() {
        let now = Date()
        let payload = shortBusPayload(arrival: now.addingTimeInterval(120), now: now)
        XCTAssertEqual(TripNotificationCopy.departureTitle(for: payload), "Bus Departed")
        XCTAssertEqual(TripNotificationCopy.departureTitle(for: payload, scheduled: true), "Scheduled Bus Departure")
    }

    func testScheduledBusActivityPreservesWholeJourneyWithoutTrainGPSOrGhostWarning() {
        let now = Date()
        let payload = shortBusPayload(arrival: now.addingTimeInterval(120), now: now)
        let snapshot = LiveActivityTripUpdater.scheduledJourneySnapshot(payload: payload)
        XCTAssertEqual(snapshot.departureDate, payload.departureDate)
        XCTAssertEqual(snapshot.arrivalDate, payload.arrivalDate)
        XCTAssertEqual(snapshot.corridorStopCodes, payload.resolvedStopCodes)
        XCTAssertEqual(snapshot.statusDetail, "Scheduled times")
        XCTAssertNil(snapshot.trainLatitude)
        XCTAssertNil(snapshot.isInMotion)
        XCTAssertNil(snapshot.atStationCode)
        XCTAssertFalse(snapshot.isUnverifiedGhost)
        XCTAssertNotNil(snapshot.lastLiveUpdateAt, "The timetable is the observation, so the card is not born stale")
    }

    func testUnionBusSaveKeepsItsStopsAndStartsFresh() {
        let now = Date()
        let depart = now.addingTimeInterval(10 * 60)
        let mid = depart.addingTimeInterval(20 * 60)
        let arrive = depart.addingTimeInterval(50 * 60)
        let stops = [
            GoViewModel.TimelineStop(code: "02300", name: "Union Station Bus Terminal", time: depart, isMajor: true, isPassed: false),
            GoViewModel.TimelineStop(code: "00123", name: "Square One", time: mid, isMajor: true, isPassed: false),
            GoViewModel.TimelineStop(code: "00221", name: "Brampton Bus Terminal", time: arrive, isMajor: true, isPassed: false),
        ]
        let trip = GoViewModel.GoTrip(tripNumber: "union-bus-spine", lineCode: "21", lineName: "Milton",
            departDate: depart, arrivalDate: arrive, duration: "50 min",
            platform: "14", likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .onTime, statusDetail: nil, mode: .bus, timelineStops: stops)
        let from = GOStation.transient(code: "02300", name: "Union Station Bus Terminal", locationType: "Bus Terminal")
        let to = GOStation.transient(code: "00221", name: "Brampton Bus Terminal", locationType: "Bus Terminal")
        let payload = TripPayloadFactory.makePayload(trip: trip, from: from, to: to, hasPlatformAccess: true)
        let stored = BusJourneyLegStore.shared.legs(forID: payload.id)
        XCTAssertEqual(stored?.first?.intermediateStops.map(\.name), ["Square One"])
        LiveActivityTripUpdater.clearSessionCache(tripID: payload.id)
        let snapshot = LiveActivityTripUpdater.initialSnapshot(payload: payload)
        XCTAssertEqual(snapshot.statusDetail, "Scheduled times")
        let observed = snapshot.lastLiveUpdateAt
        XCTAssertNotNil(observed)
        let stale = LiveActivityClockPolicy.staleDate(
            departure: snapshot.departureDate, arrival: snapshot.arrivalDate, observedAt: observed, now: now)
        XCTAssertGreaterThan(stale, now)
        XCTAssertEqual(
            LiveActivityContentStateBuilder.journeyLegs(payload: payload)?.first?.stopNames,
            ["Union Station Bus Terminal", "Square One", "Brampton Bus Terminal"]
        )
    }

    func testPushUpdatesFollowTheTimetableRuleForBusesAndMixedTrips() {
        func payload(id: String, mode: String, codes: [String]) -> TripReminderPayload {
            TripReminderPayload(id: id, routeLabel: "Trip", fromCode: codes[0], toCode: codes[1],
                fromName: "From", toName: "To", departureDate: Date(), arrivalDate: Date().addingTimeInterval(3600),
                lineName: "Line", lineCode: "31", tripNumber: id, platformText: nil,
                statusLabel: "On Time", statusDetail: nil, mode: mode, stopCodes: codes)
        }
        func leg(mode: GoViewModel.ServiceMode, route: String, from: String, to: String) -> GoViewModel.JourneyLeg {
            GoViewModel.JourneyLeg(mode: mode, lineCode: route, lineName: route, tripNumber: route,
                boardStopCode: from, boardStopName: from, alightStopCode: to, alightStopName: to,
                departDate: Date(), arriveDate: Date().addingTimeInterval(1800))
        }
        let rail = payload(id: "push-rail-transfer", mode: "train", codes: ["UN", "BR"])
        BusJourneyLegStore.shared.store([
            leg(mode: .train, route: "KI", from: "UN", to: "BE"),
            leg(mode: .train, route: "LW", from: "BE", to: "BR"),
        ], forID: rail.id)
        XCTAssertFalse(LiveActivityContentStateBuilder.registersPushUpdates(payload: rail))

        let buses = payload(id: "push-two-buses", mode: "bus", codes: ["02300", "00221"])
        BusJourneyLegStore.shared.store([
            leg(mode: .bus, route: "21", from: "02300", to: "00123"),
            leg(mode: .bus, route: "31", from: "00123", to: "00221"),
        ], forID: buses.id)
        XCTAssertTrue(LiveActivityContentStateBuilder.registersPushUpdates(payload: buses))

        let mixed = payload(id: "push-train-then-bus", mode: "train", codes: ["UN", "00221"])
        BusJourneyLegStore.shared.store([
            leg(mode: .train, route: "KI", from: "UN", to: "00221"),
            leg(mode: .bus, route: "31", from: "00221", to: "02519"),
        ], forID: mixed.id)
        XCTAssertTrue(LiveActivityContentStateBuilder.registersPushUpdates(payload: mixed))
    }

    func testBusGateSurvivesSavingAndReopening() {
        let from = GOStation.transient(code: "00221", name: "Brampton Bus Terminal", locationType: "Bus Terminal")
        let to = GOStation.transient(code: "02300", name: "Union Station Bus Terminal", locationType: "Bus Terminal")
        let trip = GoViewModel.GoTrip(tripNumber: "mytrips-test", lineCode: "31", lineName: "31",
            departDate: Date().addingTimeInterval(3600), arrivalDate: Date().addingTimeInterval(7200), duration: "1h",
            platform: "27", likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .scheduled, statusDetail: nil, mode: .bus, timelineStops: nil)
        let payload = TripPayloadFactory.makePayload(trip: trip, from: from, to: to, hasPlatformAccess: true)
        let reopened = ShellTripFactory.goTrip(from: payload)
        XCTAssertEqual(reopened.mode, .bus)
        XCTAssertEqual(reopened.platform, "27")
        XCTAssertEqual(ShellPlatformChip.displayLabel(payload.platformText, isBus: true), "Gate 27")
        XCTAssertEqual(ShellPlatformChip.displayLabel(reopened.platform, isBus: true), "Gate 27")
        XCTAssertEqual(ShellPlatformChip.displayLabel("27", isBus: false), "Platform 27")
    }

    func testSavedJourneyDetailsSurviveBrowsingMoreThanCacheLimit() throws {
        let suite = "PinnedJourneys-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let payload = shortBusPayload(arrival: Date().addingTimeInterval(3600), now: Date())
        defaults.set(try JSONEncoder().encode([payload]), forKey: SharedDefaults.savedTrainsKey)
        let store = BusJourneyLegStore(defaults: defaults)
        let leg = GoViewModel.JourneyLeg(mode: .bus, lineCode: "31", lineName: "Brampton",
            tripNumber: "test", boardStopCode: "BR", boardStopName: "Brampton",
            alightStopCode: "UN", alightStopName: "Union", departDate: Date(), arriveDate: Date().addingTimeInterval(3600))
        store.store([leg, leg], forID: payload.id)
        for index in 0..<70 { store.store([leg], forID: "browsed-\(index)") }
        XCTAssertEqual(BusJourneyLegStore(defaults: defaults).legs(forID: payload.id), [leg, leg])
    }

    func testTransferDetailsPersistAcrossStoreInstances() {
        let suite = "MyTripsPersistence-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let leg = GoViewModel.JourneyLeg(mode: .bus, lineCode: "31", lineName: "Brampton",
            tripNumber: "test", boardStopCode: "00221", boardStopName: "Brampton",
            alightStopCode: "02300", alightStopName: "Union Bus Terminal",
            departDate: Date(), arriveDate: Date().addingTimeInterval(3600),
            intermediateStops: [.init(code: "00205", name: "Transfer stop", time: Date(), isMajor: true)])
        BusJourneyLegStore(defaults: defaults).store([leg, leg], forID: "saved-test")
        XCTAssertEqual(BusJourneyLegStore(defaults: defaults).legs(forID: "saved-test"), [leg, leg])
    }

    func testTrainFirstTransferKeepsPlatformLabelAndJourneyDetails() throws {
        let from = GOStation.union
        let to = GOStation.station(forStopCode: "BR")!
        let depart = Date().addingTimeInterval(3600)
        let first = GoViewModel.JourneyLeg(mode: .train, lineCode: "KI", lineName: "Kitchener",
            tripNumber: UUID().uuidString, boardStopCode: "UN", boardStopName: "Union",
            alightStopCode: "BE", alightStopName: "Bramalea", departDate: depart,
            arriveDate: depart.addingTimeInterval(1800))
        let second = GoViewModel.JourneyLeg(mode: .bus, lineCode: "31", lineName: "Brampton",
            tripNumber: "transfer", boardStopCode: "BE", boardStopName: "Bramalea",
            alightStopCode: "BR", alightStopName: "Brampton",
            departDate: depart.addingTimeInterval(2000), arriveDate: depart.addingTimeInterval(3600))
        let trip = GoViewModel.GoTrip(tripNumber: first.tripNumber, lineCode: "KI", lineName: "Kitchener",
            departDate: depart, arrivalDate: depart.addingTimeInterval(3600), duration: "1h",
            platform: "4", likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .scheduled, statusDetail: nil, mode: .bus, timelineStops: nil, journeyLegs: [first, second])
        let payload = TripPayloadFactory.makePayload(trip: trip, from: from, to: to, hasPlatformAccess: true)
        let reopened = ShellTripFactory.goTrip(from: payload)
        XCTAssertEqual(payload.mode, "train")
        XCTAssertEqual(ShellPlatformChip.displayLabel(payload.platformText, isBus: payload.mode == "bus"), "Platform 4")
        XCTAssertEqual(reopened.journeyLegs, [first, second])
        XCTAssertEqual(payload.stopCodes, ["UN", "BE", "BR"])
        let resaved = TripPayloadFactory.makePayload(trip: reopened, from: from, to: to, hasPlatformAccess: true)
        XCTAssertEqual(resaved.stopCodes, ["UN", "BE", "BR"])
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as! [String: Any]
        object["stopCodes"] = ["UN", "BR"]
        let legacy = try JSONDecoder().decode(TripReminderPayload.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(LiveActivityTripUpdater.scheduledJourneySnapshot(payload: legacy).corridorStopCodes, ["UN", "BE", "BR"])

        XCTAssertTrue(reopened.isMixedMode)
        XCTAssertTrue(LiveActivityContentStateBuilder.isMultiLegJourney(payload: payload))
        let detailLegs = TripDetailJourney.legs(trip: reopened, from: from, to: to)
        XCTAssertEqual(detailLegs, [first, second])
        XCTAssertFalse(TripDetailJourney.showsTrainPosition(firstLegMode: detailLegs!.first!.mode, legCount: detailLegs!.count))
        let spine = ShellTripListStopData.savedJourneyStopItems(legs: reopened.journeyLegs!, timeFormat: .twelveHour, now: depart)
        XCTAssertEqual(spine.map(\.name), ["Union", "Bramalea", "Brampton"])
        XCTAssertEqual(spine.map(\.isEndpoint), [true, false, true])
        XCTAssertEqual(spine.last?.stopDate, second.arriveDate)
    }

    func testBusFirstMixedTripDoesNotShowTrainPositionAndRetainsWholeJourney() {
        let from = GOStation.transient(code: "00221", name: "Brampton Bus Terminal", locationType: "Bus Terminal")
        let to = GOStation.union
        let depart = Date().addingTimeInterval(3600)
        let bus = GoViewModel.JourneyLeg(mode: .bus, lineCode: "31", lineName: "Brampton",
            tripNumber: UUID().uuidString, boardStopCode: from.stopCode, boardStopName: from.name,
            alightStopCode: "BE", alightStopName: "Bramalea", departDate: depart,
            arriveDate: depart.addingTimeInterval(1800))
        let train = GoViewModel.JourneyLeg(mode: .train, lineCode: "KI", lineName: "Kitchener",
            tripNumber: "transfer", boardStopCode: "BE", boardStopName: "Bramalea",
            alightStopCode: "UN", alightStopName: "Union", departDate: depart.addingTimeInterval(2000),
            arriveDate: depart.addingTimeInterval(3600))
        let trip = GoViewModel.GoTrip(tripNumber: bus.tripNumber, lineCode: "31", lineName: "Brampton",
            departDate: depart, arrivalDate: train.arriveDate!, duration: "1h",
            platform: "27", likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .scheduled, statusDetail: nil, mode: .bus, timelineStops: nil, journeyLegs: [bus, train])
        let payload = TripPayloadFactory.makePayload(trip: trip, from: from, to: to, hasPlatformAccess: true)
        let reopened = ShellTripFactory.goTrip(from: payload)
        let detailLegs = TripDetailJourney.legs(trip: reopened, from: from, to: to)!
        XCTAssertEqual(detailLegs, [bus, train])
        XCTAssertFalse(TripDetailJourney.showsTrainPosition(firstLegMode: detailLegs.first!.mode, legCount: detailLegs.count))
        XCTAssertEqual(payload.mode, "bus")
        XCTAssertEqual(payload.arrivalDate, train.arriveDate)
        XCTAssertEqual(ShellPlatformChip.displayLabel(payload.platformText, isBus: true), "Gate 27")
    }

    func testBoardingLabelsAndNoFabricatedBusGate() {
        XCTAssertEqual(TripService.normalizedPlatform("Gate 43"), "43")
        XCTAssertEqual(TripService.normalizedPlatform("Zone A"), "Zone A")
        XCTAssertNil(TripService.normalizedPlatform("Zone --"))
        XCTAssertEqual(LiveActivityTripUpdater.platformLabel("Zone A"), "Zone A")
        XCTAssertEqual(ShellPlatformChip.displayLabel("Zone A", isBus: true), "Zone A")
        XCTAssertNil(ProFeatureGate.platformChipRawText(platform: nil, likelyPlatform: nil,
            hasPlatformAccess: true, route: .init(fromStop: "BE", toStop: "UN", lineCode: "31", destination: "UN")))
    }

    private final class BusGateService: GOTransitService {
        override func getTripSchedule(date: String, tripNumber: String) async throws -> Data {
            Data(#"{"Trips":{"Stops":[{"Code":"02300","Track":{"Scheduled":"37","Actual":"38"}},{"Code":"00221","Track":{"Scheduled":"99","Actual":"99"}}]}}"#.utf8)
        }
    }

    func testGateLookupUsesBoardingStopAndPrefersActualAssignment() async {
        let gate = await TripSchedulePlatformLookup.originPlatformToken(tripNumber: UUID().uuidString,
            departDate: Date(), fromStopCode: "02300", service: BusGateService())
        XCTAssertEqual(gate, "38")
    }

    private final class ScheduledOnlyService: GOTransitService {
        override func getTripSchedule(date: String, tripNumber: String) async throws -> Data {
            Data(#"{"Trips":{"Stops":[{"Code":"BR","Track":{"Scheduled":"2","Actual":"2"}}]}}"#.utf8)
        }
    }

    func testScheduleTrackKeepsItsMarkerThroughLookupSavingAndReopening() async throws {
        let token = await TripSchedulePlatformLookup.originPlatformToken(tripNumber: UUID().uuidString,
            departDate: Date(), fromStopCode: "BR", service: ScheduledOnlyService())
        XCTAssertTrue(ShellPlatformChip.isScheduledPlatform(token))
        let from = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        let trip = GoViewModel.GoTrip(tripNumber: UUID().uuidString, lineCode: "KI", lineName: "Kitchener",
            departDate: Date().addingTimeInterval(3600), arrivalDate: Date().addingTimeInterval(7200), duration: "1h",
            platform: token, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .scheduled, statusDetail: nil, mode: .train, timelineStops: nil)
        let payload = TripPayloadFactory.makePayload(trip: trip, from: from, to: .union, hasPlatformAccess: true)
        let reopened = ShellTripFactory.goTrip(from: payload)
        XCTAssertNil(reopened.platform)
        XCTAssertEqual(reopened.likelyPlatform, "2")
        let savedAgain = TripPayloadFactory.makePayload(trip: reopened, from: from, to: .union, hasPlatformAccess: true)
        XCTAssertTrue(ShellPlatformChip.isScheduledPlatform(savedAgain.platformText))
        XCTAssertEqual(ShellPlatformChip.displayLabel(savedAgain.platformText), "Platform 2")
    }

    func testMyTripsNavigationTitle() {
        XCTAssertEqual(AppSection.myTrains.title, "My Trips")
    }

    func testSavedBusEndpointsGiveWayToTheTripTimetable() {
        let depart = Date(timeIntervalSince1970: 1_900_000_000)
        let stops = ["02300", "00111", "00112", "ML"].enumerated().map { index, code in
            GoViewModel.TimelineStop(code: code, name: code == "ML" ? "Milton GO" : code,
                time: depart.addingTimeInterval(Double(index) * 600), isMajor: false, isPassed: false)
        }
        let from = GOStation.transient(code: "02300", name: "Union Station Bus Terminal", locationType: "Bus Terminal")
        let to = GOStation.transient(code: "BUS21", name: "Milton", locationType: "bus")
        let trip = GoViewModel.GoTrip(tripNumber: "detail-spine-\(UUID().uuidString)", lineCode: "21", lineName: "Milton",
            departDate: depart, arrivalDate: depart.addingTimeInterval(1800), duration: "30 min",
            platform: "Zone D · Gate 13", likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .onTime, statusDetail: nil, mode: .bus, timelineStops: stops)
        let thin = GoViewModel.JourneyLeg(mode: .bus, lineCode: "21", lineName: "Milton", tripNumber: trip.tripNumber,
            boardStopCode: "02300", boardStopName: "Union Station Bus Terminal",
            alightStopCode: "BUS21", alightStopName: "Milton",
            departDate: depart, arriveDate: depart.addingTimeInterval(1800))
        BusJourneyLegStore.shared.store([thin], forID: TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to))
        let legs = TripDetailJourney.legs(trip: trip, from: from, to: to)
        XCTAssertEqual(legs?.first?.intermediateStops.map(\.code), ["00111", "00112"])
        XCTAssertEqual((legs?.first?.intermediateStops.count ?? 0) + 2, stops.count)
    }
}

@MainActor
final class MyTripsOvernightAndHistoryTests: XCTestCase {
    private func date(_ raw: String) -> Date { TransitDateParser.parseAPIDateTime(raw)! }

    private var payload: TripReminderPayload {
        TripReminderPayload(id: "9140", routeLabel: "Union → Oshawa", fromCode: "UN", toCode: "OS",
            fromName: "Union", toName: "Oshawa", departureDate: date("2026-10-22 00:20:00"),
            arrivalDate: date("2026-10-22 01:22:00"), lineName: "Lakeshore East", lineCode: "LE",
            tripNumber: "9140", platformText: "8", statusLabel: "On Time", statusDetail: nil,
            mode: "train", stopCodes: ["UN", "DA", "OS"])
    }

    func test9140DetailScheduleSavesSameNightAsUnionBoard() throws {
        let trip = payload
        let model = TripDetailViewModel(tripNumber: "9140", serviceDate: trip.departureDate)
        let data = Data(#"{"Stops":[{"Code":"UN","DepartureTime":{"Scheduled":"24:20"}},{"Code":"DA","ArrivalTime":{"Scheduled":"24:32"}},{"Code":"OS","ArrivalTime":{"Scheduled":"25:22"}}]}"#.utf8)
        model.stops = try TripDetailScheduleStopParser.parse(from: data, referenceDate: trip.departureDate)
        let dates = model.scheduledCorridorDates(fallbackDepart: trip.departureDate, fallbackArrive: trip.arrivalDate)
        XCTAssertEqual(dates.depart, trip.departureDate)
        XCTAssertEqual(dates.arrive, trip.arrivalDate)
        XCTAssertEqual(dates.depart.timeIntervalSince(date("2026-10-21 23:58:00")) / 60, 22)
        let displayed = model.displayedCorridorDates(fallbackDepart: trip.departureDate, fallbackArrive: trip.arrivalDate)
        XCTAssertEqual(displayed.depart, dates.depart)
        XCTAssertEqual(displayed.arrive, dates.arrive)
    }

    func testHistoryRequiresOneFullStopIntervalWhileSaved() {
        let trip = payload
        let stops = [("UN", "00:20"), ("DA", "00:32"), ("OS", "01:22")].map { code, clock in
            GoViewModel.TimelineStop(code: code, name: code, time: date("2026-10-22 \(clock):00"),
                scheduledTime: nil, actualTime: nil, isMajor: false, isPassed: false)
        }
        func eligible(_ saved: String, _ removed: String) -> Bool {
            TransitHistoryStore.heldForOneStop(payload: trip, heldSince: date("2026-10-22 \(saved):00"),
                removedAt: date("2026-10-22 \(removed):00"), stops: stops)
        }
        XCTAssertFalse(eligible("00:01", "00:10"))
        XCTAssertFalse(eligible("00:01", "00:21"))
        XCTAssertTrue(eligible("00:01", "00:32"))
        XCTAssertFalse(eligible("00:25", "00:32"))
        XCTAssertTrue(eligible("00:25", "01:22"))
        XCTAssertFalse(TransitHistoryStore.heldForOneStop(payload: trip, heldSince: nil, removedAt: trip.arrivalDate))
        XCTAssertFalse(TransitHistoryStore.heldForOneStop(payload: trip, heldSince: trip.departureDate, removedAt: stops[1].time))
        XCTAssertTrue(TransitHistoryStore.heldForOneStop(payload: trip, heldSince: trip.departureDate, removedAt: trip.arrivalDate))
    }

    func testSaveBeforeDepartureDoesNotCreatePastEntry() {
        let suite = "HistoryEligibility-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TransitHistoryStore(defaults: defaults)
        store.recordSavedTrip(payload, recordedAt: payload.departureDate.addingTimeInterval(-60),
                              heldSince: payload.departureDate.addingTimeInterval(-120))
        XCTAssertTrue(store.completedTrips.isEmpty)
        store.recordSavedTrip(payload, recordedAt: payload.arrivalDate, heldSince: payload.departureDate)
        XCTAssertEqual(store.completedTrips.count, 1)
        XCTAssertTrue(store.completedTrips[0].didComplete)
    }
}
