import XCTest
@testable import Go_Transit_Tracker

final class APIDecodingTests: XCTestCase {
    func testDecode_unionDepartures_minimal() throws {
        let response = try TestFixtures.decodeJSON(UnionDeparturesResponse.self, named: "union_departures_minimal")
        XCTAssertEqual(response.allDepartures?.trip?.count, 1)
        XCTAssertEqual(response.allDepartures?.trip?.first?.tripNumber, "7432")
        XCTAssertEqual(response.allDepartures?.trip?.first?.stops?.last?.code, "BR")
    }

    func testDecode_nextService_minimal() throws {
        let response = try TestFixtures.decodeJSON(NextServiceResponse.self, named: "next_service_minimal")
        XCTAssertEqual(response.nextService?.stopCode, "UN")
        XCTAssertEqual(response.nextService?.lines?.first?.lineCode, "KI")
        XCTAssertEqual(response.nextService?.lines?.first?.extractedTrips.first?.tripNumber, "7432")
    }

    func testDecode_stops_list_flat() throws {
        let response = try TestFixtures.decodeJSON(StopListResponse.self, named: "stops_list_minimal")
        XCTAssertEqual(response.stops?.count, 1)
        XCTAssertEqual(response.stops?.first?.stopCode, "UN")
    }

    func testDecode_stops_stations_wrapper() throws {
        let response = try TestFixtures.decodeJSON(StopListResponse.self, named: "stops_stations_wrapper")
        XCTAssertEqual(response.stops?.first?.stopCode, "BR")
    }

    func testDecode_serviceAlerts_minimal() throws {
        let response = try TestFixtures.decodeJSON(AlertsResponse.self, named: "service_alerts_minimal")
        XCTAssertEqual(response.serviceAlerts?.count, 1)
        XCTAssertEqual(response.serviceAlerts?.first?.alertTitle, "Kitchener delays")
    }

    func testDecode_stopDetails_minimal() throws {
        let response = try TestFixtures.decodeJSON(StopDetailsResponse.self, named: "stop_details_minimal")
        XCTAssertEqual(response.stop?.code, "UN")
        XCTAssertEqual(response.stop?.latitudeValue, 43.6452)
    }

    func testDecode_activeTrains_glance() throws {
        let response = try TestFixtures.decodeJSON(ActiveTrainsResponse.self, named: "active_trains_minimal")
        XCTAssertEqual(response.activeTrains.count, 1)
        XCTAssertEqual(response.activeTrains.first?.tripNumber, "7432")
        XCTAssertEqual(response.activeTrains.first?.atStationCode, "UN")
        XCTAssertEqual(response.activeTrains.first?.isInMotion, false)
    }

    func testDecode_fares_minimal() throws {
        let response = try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_minimal")
        XCTAssertFalse(response.fares.isEmpty)
    }

    func testUnionDepartureTrip_mode_train() throws {
        let response = try TestFixtures.decodeJSON(UnionDeparturesResponse.self, named: "union_departures_minimal")
        let trip = try XCTUnwrap(response.allDepartures?.trip?.first)
        XCTAssertEqual(trip.mode, .train)
        XCTAssertEqual(trip.departureStatus, .scheduled)
    }

    func testLineService_modifiedStatus_mapsToOnTimeTrip() throws {
        let response = try TestFixtures.decodeJSON(NextServiceResponse.self, named: "next_service_minimal")
        let line = try XCTUnwrap(response.nextService?.lines?.first)
        let trip = try XCTUnwrap(line.extractedTrips.first)
        XCTAssertEqual(DepartureStatus(fromString: trip.status), .onTime)
    }

    func testStopDestination_extract_from_fares_payload() throws {
        let response = try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_minimal")
        XCTAssertNotNil(response.primaryFare)
    }

    func testMetrolinxResult_roundTrip() throws {
        let json = #"{"Status":"OK","Message":"Success"}"#
        let decoded = try JSONDecoder().decode(MetrolinxResult.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.status, "OK")
        XCTAssertEqual(decoded.message, "Success")
    }
}
