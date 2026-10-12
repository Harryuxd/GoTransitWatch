import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class BusLiveActivityJourneyTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_900_000_000)

    private func leg(route: String = "12", mode: String = "bus", offset: Double = 0) -> TripLiveActivityJourneyLeg {
        .init(route: route, mode: mode, colorHex: mode == "bus" ? "98002E" : "00853F",
              stopCodes: ["BU", "00101", "02402"],
              stopNames: ["Burlington GO", "Fairview St. @ Maple Ave.", "St. Catharines Fairview Mall"],
              stopTimes: [start.addingTimeInterval(offset), start.addingTimeInterval(offset + 600), start.addingTimeInterval(offset + 1200)])
    }

    func testBeforeDepartureShowsBoardingWithoutAnOnboardStopCount() throws {
        let guidance = try XCTUnwrap(TripLiveActivityJourneyProgress.guidance(legs: [leg()], now: start.addingTimeInterval(-60)))
        XCTAssertEqual(guidance.phase, .boarding)
        XCTAssertNil(guidance.remainingStops)
        XCTAssertEqual(guidance.lastPassedIndex, -1)
    }

    func testStopCountIncludesAlightingStopAndDecreasesAfterIntermediateStop() throws {
        let first = try XCTUnwrap(TripLiveActivityJourneyProgress.guidance(legs: [leg()], now: start.addingTimeInterval(120)))
        XCTAssertEqual(first.remainingStops, 2)
        XCTAssertEqual(first.nextStopName, "Fairview St. @ Maple Ave.")
        let last = try XCTUnwrap(TripLiveActivityJourneyProgress.guidance(legs: [leg()], now: start.addingTimeInterval(900)))
        XCTAssertEqual(last.remainingStops, 1)
        XCTAssertEqual(last.nextStopName, "St. Catharines Fairview Mall")
    }

    func testTransferChangesCurrentVehicleBeforeNextDeparture() throws {
        let legs = [leg(), leg(route: "47D", offset: 1500)]
        let guidance = try XCTUnwrap(TripLiveActivityJourneyProgress.guidance(legs: legs, now: start.addingTimeInterval(1300)))
        XCTAssertEqual(guidance.phase, .transfer)
        XCTAssertEqual(guidance.legIndex, 1)
        XCTAssertEqual(legs[guidance.legIndex].route, "47D")
        XCTAssertNil(guidance.remainingStops)
    }

    func testBusToTrainProgressUsesTrainLegAndItsStops() throws {
        let legs = [leg(), leg(route: "LW", mode: "train", offset: 1500)]
        let guidance = try XCTUnwrap(TripLiveActivityJourneyProgress.guidance(legs: legs, now: start.addingTimeInterval(1600)))
        XCTAssertEqual(guidance.phase, .riding)
        XCTAssertEqual(legs[guidance.legIndex].mode, "train")
        XCTAssertEqual(guidance.remainingStops, 2)
    }

    func testScheduledArrivalHasZeroRemainingStops() throws {
        let guidance = try XCTUnwrap(TripLiveActivityJourneyProgress.guidance(legs: [leg()], now: start.addingTimeInterval(1200)))
        XCTAssertEqual(guidance.phase, .arrived)
        XCTAssertEqual(guidance.remainingStops, 0)
    }

    func testUnknownTimetableDoesNotInventRemainingStops() throws {
        let unknown = TripLiveActivityJourneyLeg(route: "12", mode: "bus", colorHex: "98002E",
            stopCodes: ["BU", "02402"], stopNames: ["Burlington GO", "St. Catharines Fairview Mall"],
            stopTimes: [start, start.addingTimeInterval(1200)], hasKnownStoppingPattern: false)
        let guidance = try XCTUnwrap(TripLiveActivityJourneyProgress.guidance(legs: [unknown], now: start.addingTimeInterval(600)))
        XCTAssertNil(guidance.remainingStops)
        XCTAssertNil(guidance.nextStopName)
    }

    func testNamesAndColorsSurviveActivityAttributesRoundTripAndLegacyDecode() throws {
        let attributes = TripReminderActivityAttributes(sessionID: "bus", kind: .tracking,
            routeLabel: "Burlington → St. Catharines", fromCode: "BU", toCode: "02402",
            fromName: "Burlington GO", toName: "St. Catharines Fairview Mall", lineName: "12", lineCode: "12",
            tripNumber: "12121", fireDate: start, mode: "bus", journeyLegs: [leg()])
        let data = try JSONEncoder().encode(attributes)
        let decoded = try JSONDecoder().decode(TripReminderActivityAttributes.self, from: data)
        XCTAssertEqual(decoded.journeyLegs, attributes.journeyLegs)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "journeyLegs")
        let legacy = try JSONDecoder().decode(TripReminderActivityAttributes.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(legacy.journeyLegs)
        XCTAssertTrue(legacy.isBus)
    }

    func testPublishedConnectionMetadataIncludesActualNamesAndBothRouteColorsWithinBudget() throws {
        let schedule = try TestFixtures.decodeJSON(ScheduleLineResponse.self, named: "brantford_square_one_bus_schedule")
        let day = try XCTUnwrap(TransitDateParser.parseAPIDateTime("2026-10-13 00:00:00"))
        let trip = try XCTUnwrap(BusConnectionPlanner.plan(trips: schedule.busTrips, from: "02617", to: "00132",
            earliest: day, latest: day.addingTimeInterval(24 * 3600)).first)
        let from = GOStation.transient(code: "02617", name: "Brantford Bus Terminal", locationType: "Bus Terminal")
        let to = GOStation.transient(code: "00132", name: "Square One", locationType: "Bus Terminal")
        let payload = TripPayloadFactory.makePayload(trip: trip, from: from, to: to, hasPlatformAccess: true)
        let legs = try XCTUnwrap(LiveActivityContentStateBuilder.journeyLegs(payload: payload))
        XCTAssertEqual(legs.map(\.route), ["15", "47D"])
        XCTAssertEqual(legs.map(\.colorHex), [GOBusRouteColor.fillHex(for: "15"), GOBusRouteColor.fillHex(for: "47D")])
        XCTAssertEqual(legs.first?.boardingName, "Brantford Bus Terminal")
        XCTAssertEqual(legs.last?.alightingName, "Square One")
        let attributes = TripReminderActivityAttributes(sessionID: "connection", kind: .tracking,
            routeLabel: payload.routeLabel, fromCode: payload.fromCode, toCode: payload.toCode,
            fromName: payload.fromName, toName: payload.toName, lineName: payload.lineName, lineCode: payload.lineCode,
            tripNumber: payload.tripNumber, fireDate: day, mode: payload.mode, journeyLegs: legs)
        let state = LiveActivityContentStateBuilder.trackingState(snapshot: LiveActivityTripUpdater.scheduledJourneySnapshot(payload: payload), payload: payload)
        XCTAssertLessThan(try JSONEncoder().encode(attributes).count + JSONEncoder().encode(state).count, 4096)
    }
}
