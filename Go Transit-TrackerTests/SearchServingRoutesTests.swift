import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class SearchServingRoutesTests: XCTestCase {
    private final class Service: GOTransitService {
        var requests: [String] = []
        var shouldFail = false
        override func getStopDestinations(stopCode: String, from: String, to: String) async throws -> StopDestinationsResponse {
            requests.append(stopCode)
            if shouldFail { throw APIError.noData }
            let fixtures = try XCTUnwrap(JSONSerialization.jsonObject(with: TestFixtures.data(named: "bus_connection_destinations")) as? [String: Any])
            let payload = try XCTUnwrap(fixtures[stopCode])
            return try JSONDecoder().decode(StopDestinationsResponse.self, from: JSONSerialization.data(withJSONObject: payload))
        }
    }

    func testCombinedStationShowsTrainAndConfirmedBusRoutes() async {
        let model = ShellAddRouteModel()
        let service = Service()
        let entry = GOStopEntry(code: "BR", name: "Brampton Innovation District GO", type: "Train & Bus Station")
        XCTAssertEqual(model.servingRouteCodes(for: entry), ["KI"], "Rail chips should appear without waiting for the network")
        await model.loadServingRoutes(for: entry, service: service)
        XCTAssertEqual(model.servingRouteCodes(for: entry), ["KI", "31", "33"])
        XCTAssertEqual(service.requests, ["00221"])
        await model.loadServingRoutes(for: entry, service: service)
        XCTAssertEqual(service.requests.count, 1, "Repeated appearances should reuse the serving-route list")
    }

    func testBusTerminalDoesNotInheritNearbyRailLine() async {
        let model = ShellAddRouteModel()
        let entry = GOStopEntry(code: "PA", name: "Pearson Airport Terminal 1", type: "Bus Terminal")
        XCTAssertTrue(model.servingRouteCodes(for: entry).isEmpty)
        await model.loadServingRoutes(for: entry, service: Service())
        XCTAssertEqual(model.servingRouteCodes(for: entry), ["35", "94"])
    }

    func testFailedLookupCanRetryWithoutLosingKnownTrainChip() async {
        let model = ShellAddRouteModel()
        let service = Service()
        let entry = GOStopEntry(code: "BR", name: "Brampton Innovation District GO", type: "Train & Bus Station")
        service.shouldFail = true
        await model.loadServingRoutes(for: entry, service: service)
        XCTAssertEqual(model.servingRouteCodes(for: entry), ["KI"])
        service.shouldFail = false
        await model.loadServingRoutes(for: entry, service: service)
        XCTAssertEqual(model.servingRouteCodes(for: entry), ["KI", "31", "33"])
    }

    func testSuggestionKindsIdentifyParkAndRideAndBusStop() {
        XCTAssertEqual(GOStopEntry(code: "lot", name: "Park & Ride", type: "Park & Ride").kind.label, "Park & Ride")
        XCTAssertEqual(GOStopEntry(code: "stop", name: "Street stop", type: "Bus Stop").kind.label, "Bus stop")
        XCTAssertEqual(GOStopEntry(code: "BR", name: "Brampton", type: "Train & Bus Station").kind.label, "Train & bus station")
    }
}


@MainActor
final class SearchEndpointEditingTests: XCTestCase {
    private func stop(_ code: String) -> RouteStop {
        RouteStop(code: code, name: code, order: 0, isMajor: false)
    }

    func testEditingFromPreservesDestinationLineDirectionAndDateForTrainAndBus() {
        for kind in [ShellRouteEntry.Kind.train, .bus] {
            let model = ShellAddRouteModel()
            let line = ShellRouteEntry(code: kind == .train ? "LE" : "96", name: "Test line", kind: kind, directions: [])
            model.selectRoute(line)
            let direction = ShellRouteDirection(lineCode: line.code, direction: "E", display: "Eastbound")
            if kind == .bus { model.selectDirection(direction) }
            model.selectBoarding(stop("UN"))
            model.selectRouteDestination(stop("OS"))
            let selectedDate = Date().addingTimeInterval(86400)
            model.selectedDate = selectedDate
            model.editFrom()
            XCTAssertTrue(model.isEditingFrom)
            XCTAssertEqual(model.result?.toCode, "OS")
            XCTAssertEqual(model.boardingStop?.code, "UN")
            model.selectBoarding(stop("DA"))
            XCTAssertEqual(model.step, .result)
            XCTAssertEqual(model.result?.fromCode, "DA")
            XCTAssertEqual(model.result?.toCode, "OS")
            XCTAssertEqual(model.selectedRoute, line)
            XCTAssertEqual(model.selectedDirection, kind == .bus ? direction : nil)
            XCTAssertEqual(model.selectedDate, selectedDate)
        }
    }

    func testEditingToPreservesDepartureAndSwitchingBetweenFieldsKeepsSelections() {
        let model = ShellAddRouteModel()
        model.selectRoute(.init(code: "LE", name: "Lakeshore East", kind: .train, directions: []))
        model.selectBoarding(stop("UN"))
        model.selectRouteDestination(stop("OS"))
        model.editFrom()
        model.editTo()
        XCTAssertFalse(model.isEditingFrom)
        XCTAssertEqual(model.step, .routeDestination)
        XCTAssertEqual(model.boardingStop?.code, "UN")
        model.selectRouteDestination(stop("DA"))
        XCTAssertEqual(model.result?.fromCode, "UN")
        XCTAssertEqual(model.result?.toCode, "DA")
    }

    func testCorridorFromEditKeepsDestinationAndReturnsToResults() throws {
        let model = ShellAddRouteModel()
        let destination = try XCTUnwrap(GOStation.station(forStopCode: "OS"))
        let replacement = try XCTUnwrap(GOStation.station(forStopCode: "DA"))
        model.beginCorridor(from: .union)
        model.selectCorridorTo(destination)
        model.editFrom()
        XCTAssertEqual(model.corridorFrom?.stopCode, "UN")
        XCTAssertEqual(model.result?.toCode, "OS")
        model.selectCorridorFrom(replacement)
        XCTAssertEqual(model.step, .result)
        XCTAssertEqual(model.result?.fromCode, "DA")
        XCTAssertEqual(model.result?.toCode, "OS")
        model.editTo()
        model.selectCorridorTo(.union)
        XCTAssertEqual(model.result?.fromCode, "DA")
        XCTAssertEqual(model.result?.toCode, "UN")
    }

    func testSearchDefaultsToAllAndResetRestoresAll() {
        let model = ShellAddRouteModel()
        XCTAssertEqual(model.serviceMode, .both)
        model.setServiceMode(.trains)
        model.reset()
        XCTAssertEqual(model.serviceMode, .both)
    }

    func testResultModeChangesKeepRouteEndpointsAndDate() {
        let model = ShellAddRouteModel()
        model.setServiceMode(.both)
        model.selectRoute(.init(code: "LE", name: "Lakeshore East", kind: .train, directions: []))
        model.selectBoarding(stop("UN"))
        model.selectRouteDestination(stop("OS"))
        let original = model.result
        let day = Date().addingTimeInterval(86400)
        model.selectedDate = day
        for mode in [RouteServiceMode.buses, .trains, .both] {
            model.setServiceMode(mode)
            XCTAssertEqual(model.step, .result)
            XCTAssertEqual(model.result, original)
            XCTAssertEqual(model.boardingStop?.code, "UN")
            XCTAssertEqual(model.selectedRoute?.code, "LE")
            XCTAssertEqual(model.selectedDate, day)
            XCTAssertEqual(model.serviceMode, mode)
        }
    }

    func testResultFiltersInspectEveryLegAndAllRestoresEveryOption() {
        func trip(_ modes: [GoViewModel.ServiceMode]) -> GoViewModel.GoTrip {
            let legs = modes.map { mode in
                GoViewModel.JourneyLeg(mode: mode, lineCode: nil, lineName: nil, tripNumber: nil,
                    boardStopCode: nil, boardStopName: nil, alightStopCode: nil, alightStopName: nil,
                    departDate: nil, arriveDate: nil)
            }
            return .init(tripNumber: modes.map { $0 == .bus ? "B" : "T" }.joined(), lineCode: nil, lineName: nil,
                departDate: Date(), arrivalDate: Date().addingTimeInterval(3600), duration: "1h",
                platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
                status: .scheduled, statusDetail: nil, mode: modes[0], timelineStops: nil,
                journeyLegs: modes.count > 1 ? legs : nil)
        }
        let trips = [trip([.train]), trip([.bus]), trip([.train, .train]),
                     trip([.bus, .bus]), trip([.train, .bus]), trip([.bus, .train])]
        XCTAssertEqual(trips.map { ShellAddRouteModel.tripMatches($0, mode: .trains) }, [true, false, true, false, false, false])
        XCTAssertEqual(trips.map { ShellAddRouteModel.tripMatches($0, mode: .buses) }, [false, true, false, true, false, false])
        XCTAssertTrue(trips.allSatisfy { ShellAddRouteModel.tripMatches($0, mode: .both) })
        let model = ShellAddRouteModel()
        model.commitRoute(fromCode: "KC", fromName: "King City", toCode: "BR", toName: "Brampton", mode: .both, routeLabel: nil)
        for (mode, expected) in [(RouteServiceMode.buses, [1, 3]), (.trains, [0, 2]), (.both, [0, 1, 2, 3, 4, 5])] {
            model.setServiceMode(mode)
            let actual = model.filteredTrips(trips)
            XCTAssertEqual(actual.map(\.id), expected.map { trips[$0].id })
            XCTAssertEqual(actual.count, expected.count)
            XCTAssertTrue(actual.allSatisfy { ShellAddRouteModel.tripMatches($0, mode: mode) })
            XCTAssertEqual(model.step, .result)
            XCTAssertEqual(model.result?.fromCode, "KC")
            XCTAssertEqual(model.result?.toCode, "BR")
        }

    }

    func testChangingLineClearsBothStopsButReselectingSameLineKeepsThem() {
        let model = ShellAddRouteModel()
        let line = ShellRouteEntry(code: "LE", name: "Lakeshore East", kind: .train, directions: [])
        model.selectRoute(line)
        model.selectBoarding(stop("UN"))
        model.selectRouteDestination(stop("OS"))
        let original = model.result
        model.selectRoute(line)
        XCTAssertEqual(model.result, original)
        model.editFrom()
        model.selectRoute(.init(code: "LW", name: "Lakeshore West", kind: .train, directions: []))
        XCTAssertNil(model.result)
        XCTAssertNil(model.boardingStop)
        XCTAssertNil(model.corridorFrom)
        XCTAssertNil(model.pickedStop)
        XCTAssertFalse(model.isEditingFrom)
        XCTAssertEqual(model.step, .routeBoarding)
        model.selectBoarding(stop("UN"))
        XCTAssertEqual(model.step, .routeDestination)
        XCTAssertNil(model.result)
    }
}
