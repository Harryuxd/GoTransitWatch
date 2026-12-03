import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class UnionBusDeparturesTests: XCTestCase {
    func testRequestTargetsUnionBusBoardInOnePage() {
        let url = UnionBusDeparturesClient.requestURL
        XCTAssertEqual(url.host, "api.metrolinx.com")
        XCTAssertTrue(url.path.hasSuffix("/stops/02300/departures"))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertTrue(items.contains(URLQueryItem(name: "transitTypeName", value: "B")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "pageLimit", value: "50")))
        XCTAssertFalse(url.absoluteString.contains("status/departures"))
    }

    func testFixtureDecodesZoneGateAndTreatsBlanksAsAbsent() async throws {
        let rows = try await load(status: 200, body: fixture())
        let codes = rows.map(\.lineCode)
        let zoneOnly = rows[0]
        let zoneAndGate = rows[1]
        let blank = rows[3]
        XCTAssertEqual(codes, ["16", "21", "21A", "18"])
        XCTAssertEqual(zoneOnly.zone, "A")
        XCTAssertNil(zoneOnly.gate)
        XCTAssertEqual(zoneOnly.boardingChipText, "Zone A")
        XCTAssertEqual(ShellPlatformChip.displayLabel("Zone \(zoneOnly.zone ?? "")", isBus: true), "Zone A")
        XCTAssertNil(ShellPlatformChip.displayLabel(zoneOnly.gate, isBus: true))
        XCTAssertEqual(zoneAndGate.zone, "D")
        XCTAssertEqual(zoneAndGate.gate, "13")
        XCTAssertEqual(zoneAndGate.boardingChipText, "Zone D · Gate 13")
        XCTAssertEqual(ShellPlatformChip.displayLabel("Zone \(zoneAndGate.zone ?? "")", isBus: true), "Zone D")
        XCTAssertEqual(ShellPlatformChip.displayLabel(zoneAndGate.gate, isBus: true), "Gate 13")
        XCTAssertNil(blank.zone)
        XCTAssertNil(blank.gate)
        XCTAssertNil(blank.boardingChipText)
        XCTAssertEqual(BusBoardingPlace.parse(zoneAndGate.boardingChipText), BusBoardingPlace(zone: "D", gate: "13"))
        XCTAssertEqual(BusBoardingPlace.parse(zoneOnly.boardingChipText), BusBoardingPlace(zone: "A", gate: nil))
        XCTAssertEqual(BusBoardingPlace.parse("Gate 14"), BusBoardingPlace(zone: nil, gate: "14"))
        XCTAssertNil(BusBoardingPlace.parse(blank.boardingChipText))
        XCTAssertNil(ShellPlatformChip.displayLabel(blank.zone, isBus: true))
        XCTAssertNil(ShellPlatformChip.displayLabel(blank.gate, isBus: true))
    }

    func testRouteFilterUsesBusNumberMatching() async throws {
        let rows = try await load(status: 200, body: fixture())
        let route21 = rows.filter { BusRouteFilterMenu.matches($0.lineCode, filter: "21") }
        XCTAssertEqual(route21.map(\.lineCode), ["21", "21A"])
    }

    func testForbiddenRetriesOnceWithBrowserUserAgentAndNoKey() async throws {
        let transport = ScriptedTransport(responses: [
            (Data(), 403),
            (try fixture(), 200)
        ])
        let client = UnionBusDeparturesClient(transport: transport)
        let rows = try await client.load()
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertNil(transport.requests[0].value(forHTTPHeaderField: "User-Agent"))
        XCTAssertEqual(
            transport.requests[1].value(forHTTPHeaderField: "User-Agent"),
            UnionBusDeparturesClient.browserUserAgent
        )
        for request in transport.requests {
            XCTAssertNil(request.value(forHTTPHeaderField: "Subscription-Key"))
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        }
    }

    func testSecondForbiddenIsALoadError() async {
        let transport = ScriptedTransport(responses: [
            (Data(), 403),
            (Data(), 403)
        ])
        let client = UnionBusDeparturesClient(transport: transport)
        do {
            _ = try await client.load()
            XCTFail("Expected a load error")
        } catch let error as UnionBusDeparturesError {
            XCTAssertEqual(error.statusCode, 403)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
        XCTAssertEqual(transport.requests.count, 2)
    }

    func testNonForbiddenFailureDoesNotRetry() async {
        let transport = ScriptedTransport(responses: [(Data(), 500)])
        let client = UnionBusDeparturesClient(transport: transport)
        do {
            _ = try await client.load()
            XCTFail("Expected a load error")
        } catch is UnionBusDeparturesError {
            XCTAssertEqual(transport.requests.count, 1)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    private func fixture() throws -> Data {
        try TestFixtures.data(named: "union_bus_departures_02300")
    }

    func testStopPatternStartsAtUnionAndNamesTheLastStop() {
        let pattern = [
            BusRouteStop(code: "00001", order: 1, time: "2026-12-01 09:00:00", sortingTime: nil, isMajor: false),
            BusRouteStop(code: "02300", order: 2, time: "2026-12-01 10:55:00", sortingTime: nil, isMajor: false),
            BusRouteStop(code: "ML", order: 3, time: "2026-12-01 11:40:00", sortingTime: nil, isMajor: false)
        ]
        XCTAssertEqual(UnionBusDeparture.stopsFromUnion(pattern).map(\.code), ["02300", "ML"])
        let depart = Date(timeIntervalSince1970: 0)
        let arrive = Date(timeIntervalSince1970: 3600)
        let row = UnionBusDeparture(
            lineCode: "21",
            service: "Milton",
            tripNumber: "1",
            scheduledTime: "10:55",
            zone: "D",
            gate: nil
        ).withStops([
            UnionBusBoardStop(code: "02300", name: "Union Station Bus Terminal", time: depart),
            UnionBusBoardStop(code: "ML", name: "Milton GO", time: arrive)
        ])
        XCTAssertEqual(row.destinationName, "Milton GO")
        let trip = row.scheduleTrip(now: Date(timeIntervalSince1970: 10))
        XCTAssertEqual(trip.timelineStops?.map(\.name), ["Union Station Bus Terminal", "Milton GO"])
        XCTAssertEqual(trip.arrivalDate, arrive)
        XCTAssertEqual(trip.duration, AppTheme.durationLabel(minutes: 60))
        XCTAssertEqual(row.scheduleEndpoints.to.name, "Milton GO")

        // Without its timetable the row has no arrival, so no duration.
        let bare = UnionBusDeparture(lineCode: "21", service: "Milton", tripNumber: "1",
                                     scheduledTime: "10:55", zone: nil, gate: nil)
        XCTAssertEqual(bare.scheduleTrip(now: Date(timeIntervalSince1970: 10)).duration, "")
    }

    func testLaterTimetableTripsJoinTheLiveBoard() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 11, minute: 30))!
        let live = UnionBusDeparture(
            lineCode: "21", service: "Milton", tripNumber: "21353",
            scheduledTime: "11:55", zone: "D", gate: "13"
        )
        let rows = UnionBusDeparture.supplementing([live], with: [
            trip("21353", "21A", [("02300", "2026-12-01 11:55:00"), ("ML", "2026-12-01 12:40:00")]),
            trip("31001", "31", [("02300", "2026-12-01 16:10:00"), ("00221", "2026-12-01 17:00:00")]),
            trip("31002", "31", [("02300", "2026-12-01 08:00:00"), ("00221", "2026-12-01 09:00:00")]),
            trip("16001", "16", [("00100", "2026-12-01 16:00:00"), ("02300", "2026-12-01 17:00:00")])
        ], now: now)
        XCTAssertEqual(rows.map(\.tripNumber), ["21353", "31001"])
        XCTAssertEqual(rows[0].zone, "D")
        XCTAssertEqual(rows[0].lineCode, "21A", "The board's bare 21 takes the timetable's branch letter")
        XCTAssertEqual(rows[0].stops.map(\.code), ["02300", "ML"])
        XCTAssertNil(rows[1].zone)
        XCTAssertEqual(rows[1].lineCode, "31")
        XCTAssertEqual(rows[1].scheduledTime, "16:10")
    }

    func testTripDetailBusConnectionsTakeUnionZoneGateAndBranch() {
        let departure = Date(timeIntervalSince1970: 1_800_000_000)
        let connections = [
            StationDetailViewModel.BusConnection(id: "a", route: "21", destination: "Milton GO",
                                                 departure: departure, platform: nil, tripNumber: "21353"),
            StationDetailViewModel.BusConnection(id: "b", route: "16", destination: "Hamilton GO Centre",
                                                 departure: departure, platform: "7", tripNumber: "16001"),
            StationDetailViewModel.BusConnection(id: "c", route: "40", destination: "Richmond Hill Centre",
                                                 departure: departure, platform: "5", tripNumber: nil)
        ]
        let board = [
            UnionBusDeparture(lineCode: "21C", service: "", tripNumber: "21353", scheduledTime: "11:55", zone: "D", gate: "13"),
            UnionBusDeparture(lineCode: "16", service: "", tripNumber: "16001", scheduledTime: "12:00", zone: nil, gate: nil)
        ]
        let merged = ShellTripBusConnectionsSection.addingUnionBoarding(to: connections, from: board)
        XCTAssertEqual(merged.map(\.route), ["21C", "16", "40"])
        XCTAssertEqual(merged.map(\.platform), ["Zone D · Gate 13", "7", "5"],
                       "Nothing posted on the board keeps NextService's gate")
    }

    func testBranchLetterOnlyComesFromTheSameRoute() {
        XCTAssertEqual(UnionBusDeparture.specificLineCode(board: "21", timetable: "21c"), "21C")
        XCTAssertEqual(UnionBusDeparture.specificLineCode(board: "21B", timetable: "21"), "21B")
        XCTAssertEqual(UnionBusDeparture.specificLineCode(board: "21B", timetable: "21C"), "21B")
        XCTAssertEqual(UnionBusDeparture.specificLineCode(board: "2", timetable: "21"), "2",
                       "A longer number is another route, not a branch")
        XCTAssertEqual(UnionBusDeparture.specificLineCode(board: "21", timetable: ""), "21")
    }

    func testPatternKeepsEveryStopFromUnionThroughTheEnd() {
        let trip = trip("21355", "21", [
            ("00001", "2026-12-01 11:00:00"),
            ("02300", "2026-12-01 12:10:00"),
            ("00111", "2026-12-01 12:30:00"),
            ("00112", "2026-12-01 12:50:00"),
            ("ML", "2026-12-01 13:25:00"),
        ])
        let timeline = BusTripPattern.timeline(from: trip, boardingCode: "02300")
        XCTAssertEqual(timeline.map(\.code), ["02300", "00111", "00112", "ML"])
        // 12:10 EST (UTC-5) on 2026-12-01.
        XCTAssertEqual(timeline.first?.time, Date(timeIntervalSince1970: 1_796_145_000))
        XCTAssertEqual(BusTripPattern.slice(trip.stops, boardingCode: "2300").map(\.code),
                       ["02300", "00111", "00112", "ML"])
    }

    private func trip(_ number: String, _ line: String, _ times: [(String, String)]) -> BusRouteTrip {
        BusRouteTrip(
            lineCode: line, direction: "W", type: "B", number: number, display: "Guelph",
            stops: times.enumerated().map { index, pair in
                BusRouteStop(
                    code: pair.0, order: index + 1, time: pair.1, sortingTime: nil, isMajor: false,
                    pickupAllowed: true, dropOffAllowed: true
                )
            }
        )
    }

    private func load(status: Int, body: Data) async throws -> [UnionBusDeparture] {
        let client = UnionBusDeparturesClient(transport: ScriptedTransport(responses: [(body, status)]))
        return try await client.load()
    }
}

private final class ScriptedTransport: UnionBusDeparturesTransport, @unchecked Sendable {
    var responses: [(Data, Int)]
    private(set) var requests: [URLRequest] = []

    init(responses: [(Data, Int)]) {
        self.responses = responses
    }

    func response(for request: URLRequest) async throws -> (Data, Int) {
        requests.append(request)
        guard !responses.isEmpty else {
            return (Data(), 500)
        }
        return responses.removeFirst()
    }
}
