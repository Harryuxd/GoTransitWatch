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
