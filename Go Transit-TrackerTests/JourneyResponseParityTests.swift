import XCTest
@testable import Go_Transit_Tracker

/// Recorded public API responses, not hand-authored planner routes. See
/// docs/testing/go-planner-comparison.md for the independent website comparison.
@MainActor
final class JourneyResponseParityTests: XCTestCase {
    private struct WebsiteReference: Decodable {
        struct Itinerary: Decodable {
            struct Leg: Decodable {
                let mode: String
                let from: String
                let to: String
                let departure: String
                let arrival: String
            }
            let id: String
            let legs: [Leg]
        }
        let itineraries: [Itinerary]
    }

    private func website(_ id: String) throws -> WebsiteReference.Itinerary {
        let reference = try TestFixtures.decodeJSON(WebsiteReference.self, named: "go_website_itineraries_20261008")
        return try XCTUnwrap(reference.itineraries.first { $0.id == id })
    }

    private func matchesWebsite(_ legs: [GoViewModel.JourneyLeg], _ reference: WebsiteReference.Itinerary) -> Bool {
        guard legs.count == reference.legs.count else { return false }
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "HH:mm"
        return zip(legs, reference.legs).allSatisfy { actual, expected in
            (actual.mode == .bus ? "bus" : "train") == expected.mode && actual.boardStopCode == expected.from
                && actual.alightStopCode == expected.to
                && actual.departDate.map(formatter.string(from:)) == expected.departure
                && actual.arriveDate.map(formatter.string(from:)) == expected.arrival
        }
    }
    private func legs(_ service: JourneyService, from: String, to: String, allowBus: Bool = true) throws -> [GoViewModel.JourneyLeg] {
        let suite = "JourneyParity-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let vm = GoViewModel(settings: settings, persistsRouteSelection: false)
        let resolved = try XCTUnwrap(vm.resolveJourneyService(serviceTrips: service.trips?.trip ?? [],
            fromCode: from, toCode: to, allowBus: allowBus,
            serviceCode: service.code, serviceType: service.type))
        let reference = try XCTUnwrap(TransitDateParser.parseAPIDateTime(service.startTime))
        return vm.buildJourneyLegs(chain: resolved.chain, referenceDate: reference,
            fromCode: from, toCode: to, serviceCode: service.code, serviceType: service.type)
    }

    private func services(_ fixture: String) throws -> [JourneyService] {
        let response = try TestFixtures.decodeJSON(ScheduleJourneyResponse.self, named: fixture)
        return try XCTUnwrap(response.schJourneys?.first?.services)
    }

    private func assertClock(_ date: Date?, _ expected: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "HH:mm"
        XCTAssertEqual(formatter.string(from: try XCTUnwrap(date)), expected, file: file, line: line)
    }

    func testPublishedBusToTrainPreservesActualBoardingLocationsAndWaitingTime() throws {
        let service = try XCTUnwrap(services("journey_verified_00201_UN").first)
        let result = try legs(service, from: "00201", to: "UN")
        XCTAssertEqual(result.map(\.mode), [.bus, .train])
        XCTAssertEqual(result.map(\.tripNumber), ["33550", "3824"])
        XCTAssertEqual(result.map(\.boardStopCode), ["00201", "GE"])
        XCTAssertEqual(result.map(\.alightStopCode), ["02413", "UN"])
        try assertClock(result[0].departDate, "14:06")
        try assertClock(result[0].arriveDate, "15:04")
        try assertClock(result[1].departDate, "15:36")
        try assertClock(result[1].arriveDate, "16:35")
        XCTAssertEqual(result[1].departDate!.timeIntervalSince(result[0].arriveDate!), 32 * 60)
        XCTAssertEqual(result.last!.arriveDate!.timeIntervalSince(result.first!.departDate!), 149 * 60)
        XCTAssertEqual(result[0].intermediateStops.count, 24)
        XCTAssertEqual(result[1].intermediateStops.count, 7)
    }

    func testDirectBusMatchesWebsiteScheduledTimesRatherThanItsRealtimeDelay() throws {
        // GO website, Oct 8 noon search: route 17 original 12:34–12:44,
        // updated 12:38–12:48. The schedule fallback must retain original times.
        let schedule = try TestFixtures.decodeJSON(ScheduleLineResponse.self, named: "guelph_direct_bus_schedule")
        let start = try XCTUnwrap(TransitDateParser.parseAPIDateTime("2026-10-08 12:00:00"))
        let trips = BusConnectionPlanner.plan(trips: schedule.busTrips, from: "00201", to: "02519",
            earliest: start, latest: start.addingTimeInterval(3600))
        let direct = try XCTUnwrap(trips.first { $0.tripNumber == "17321" })
        try assertClock(direct.departDate, "12:34")
        try assertClock(direct.arrivalDate, "12:44")
        XCTAssertEqual(direct.arrivalDate.timeIntervalSince(direct.departDate), 10 * 60)
        XCTAssertEqual(direct.transferCount, 0)
        XCTAssertEqual(direct.legs.map(\.mode), [.bus])
        XCTAssertTrue(matchesWebsite(direct.legs, try website("guelph-direct-17")))
    }

    func testWebsiteBusTrainTargetIsMissingFromCapturedPublicResponse() throws {
        // A coverage audit, not a passing parity assertion. Once the planner has
        // a supplementary schedule source, this target must also be tested there.
        let expected = try website("guelph-bus-train-union")
        let actual = try services("journey_verified_00201_UN").map { try legs($0, from: "00201", to: "UN") }
        XCTAssertFalse(actual.contains { matchesWebsite($0, expected) }, "Update the recorded source-gap report if GO now supplies this route")
        XCTAssertFalse(actual.contains { $0.first?.lineCode == "48" })
    }

    func testWebsiteTrainBusTargetIsMissingFromCapturedPublicResponse() throws {
        let expected = try website("union-train-bus-guelph")
        let actual = try services("journey_verified_UN_00201").map { try legs($0, from: "UN", to: "00201") }
        XCTAssertFalse(actual.contains { matchesWebsite($0, expected) }, "Update the recorded source-gap report if GO now supplies this route")
        XCTAssertFalse(actual.contains { $0.last?.lineCode == "17" })
    }

    func testPublishedTrainToBusKeepsBramptonRailAndBusStopsDistinct() throws {
        let service = try XCTUnwrap(services("journey_verified_UN_00201").first)
        let result = try legs(service, from: "UN", to: "00201")
        XCTAssertEqual(result.map(\.mode), [.train, .bus])
        XCTAssertEqual(result.map(\.tripNumber), ["3817", "33411"])
        XCTAssertEqual(result[0].alightStopCode, "BR")
        XCTAssertEqual(result[1].boardStopCode, "00221")
        try assertClock(result[0].departDate, "12:34")
        try assertClock(result[0].arriveDate, "13:19")
        try assertClock(result[1].departDate, "13:26")
        try assertClock(result[1].arriveDate, "15:20")
        XCTAssertEqual(result[1].departDate!.timeIntervalSince(result[0].arriveDate!), 7 * 60)
        XCTAssertEqual(result.last!.arriveDate!.timeIntervalSince(result.first!.departDate!), 166 * 60)
    }

    func testPublishedTwoTrainsAndBusPreservesEveryVehicleChange() throws {
        let service = try services("journey_verified_UN_00201")[1]
        let result = try legs(service, from: "UN", to: "00201")
        XCTAssertEqual(result.map(\.mode), [.train, .train, .bus])
        XCTAssertEqual(result.map(\.tripNumber), ["3017", "3817", "33411"])
        XCTAssertEqual(result.map(\.boardStopCode), ["UN", "BE", "00221"])
        XCTAssertEqual(result.map(\.alightStopCode), ["BE", "BR", "00201"])
        try assertClock(result.first?.departDate, "12:04")
        try assertClock(result.last?.arriveDate, "15:20")
        XCTAssertEqual(result[1].departDate!.timeIntervalSince(result[0].arriveDate!), 29 * 60)
        XCTAssertEqual(result.count - 1, 2)
    }

    func testPublishedTwoBusesAndTrainDoesNotDropTheMiddleLeg() throws {
        let service = try services("journey_verified_00201_UN")[2]
        let result = try legs(service, from: "00201", to: "UN")
        XCTAssertEqual(result.map(\.mode), [.bus, .bus, .train])
        XCTAssertEqual(result.map(\.tripNumber), ["33490", "33550", "3824"])
        XCTAssertEqual(result.map(\.boardStopCode), ["00201", "02413", "MO"])
        XCTAssertEqual(result.map(\.alightStopCode), ["02413", "00296", "UN"])
        XCTAssertEqual(result[1].departDate!.timeIntervalSince(result[0].arriveDate!), 55 * 60)
        XCTAssertEqual(result[2].departDate!.timeIntervalSince(result[1].arriveDate!), 15 * 60)
    }

    func testTrainsOnlyDoesNotStripBusLegAndPretendItServesTheOrigin() throws {
        let service = try XCTUnwrap(services("journey_verified_00201_UN").first)
        let vm = GoViewModel(persistsRouteSelection: false)
        XCTAssertNil(vm.resolveJourneyService(serviceTrips: service.trips?.trip ?? [],
            fromCode: "00201", toCode: "UN", allowBus: false,
            serviceCode: service.code, serviceType: service.type))
    }

    func testEveryRecordedMixedJourneyRetainsResponseEndpointsAndDuration() throws {
        for (fixture, from, to) in [("journey_verified_00201_UN", "00201", "UN"),
                                    ("journey_verified_UN_00201", "UN", "00201")] {
            for service in try services(fixture) {
                let result = try legs(service, from: from, to: to)
                XCTAssertEqual(result.first?.boardStopCode, from)
                XCTAssertEqual(result.last?.alightStopCode, to)
                XCTAssertEqual(result.first?.departDate, TransitDateParser.parseAPIDateTime(service.startTime))
                XCTAssertEqual(result.last?.arriveDate, TransitDateParser.parseAPIDateTime(service.endTime))
                for leg in result { XCTAssertLessThan(try XCTUnwrap(leg.departDate), try XCTUnwrap(leg.arriveDate)) }
                for index in 1..<result.count {
                    XCTAssertGreaterThanOrEqual(try XCTUnwrap(result[index].departDate), try XCTUnwrap(result[index - 1].arriveDate))
                }
            }
        }
    }
}
