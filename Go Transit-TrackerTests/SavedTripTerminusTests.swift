//
//  SavedTripTerminusTests.swift
//  Saved trips keep where the train ends, so My Trips rows show "Train ends at …".
//

import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class SavedTripTerminusTests: XCTestCase {
    private func station(named name: String, on line: String) throws -> GOStation {
        try XCTUnwrap(GOStation.stations(forLine: line).first { $0.name.localizedCaseInsensitiveContains(name) })
    }

    func testSavedShortTurnTrainKeepsEndsAtLabelAfterRoundTrip() throws {
        let union = try station(named: "Union", on: "KI")
        let bramalea = try station(named: "Bramalea", on: "KI")
        let mountPleasant = try station(named: "Mount Pleasant", on: "KI")
        let depart = Date().addingTimeInterval(3600)
        let payload = TripReminderPayload(
            id: "test-short-turn", routeLabel: "Union → Bramalea",
            fromCode: union.stopCode, toCode: bramalea.stopCode,
            fromName: union.displayName, toName: bramalea.displayName,
            departureDate: depart, arrivalDate: depart.addingTimeInterval(40 * 60),
            lineName: "Kitchener", lineCode: "KI", tripNumber: "9999",
            platformText: nil, statusLabel: "On time", statusDetail: nil, mode: "train",
            terminusStopCode: mountPleasant.stopCode
        )
        let decoded = try JSONDecoder().decode(TripReminderPayload.self, from: JSONEncoder().encode(payload))
        XCTAssertEqual(decoded.terminusStopCode, mountPleasant.stopCode)

        let label = TripCorridorTerminus.endsAtLabel(
            trip: ShellTripFactory.goTrip(from: decoded), from: union, to: bramalea
        )
        XCTAssertEqual(label, "Train ends at \(mountPleasant.routeHeadlineName)")
    }

    func testOlderSavesWithoutTerminusStillDecode() throws {
        let json = """
        {"id":"old","routeLabel":"A → B","fromCode":"UN","toCode":"BR","fromName":"Union","toName":"Bramalea",
         "departureDate":0,"arrivalDate":2400,"lineName":"Kitchener","statusLabel":"On time","mode":"train"}
        """
        let decoded = try JSONDecoder().decode(TripReminderPayload.self, from: Data(json.utf8))
        XCTAssertNil(decoded.terminusStopCode)
    }
}
