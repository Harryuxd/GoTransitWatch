import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class LiveActivityPushAndGoldenTests: XCTestCase {
    func testEncode_sampleTrackingState_under4KB() throws {
        let data = try LiveActivityPushJSON.encodeContentState(LiveActivityPushJSON.sampleTrackingState)
        XCTAssertLessThanOrEqual(data.count, 4096)
        XCTAssertTrue(data.contains("\"kind\"".data(using: .utf8)!))
    }

    func testHexString_pushToken() {
        let bytes = Data([0x00, 0x11, 0xFF, 0xAB])
        XCTAssertEqual(LiveActivityPushJSON.hexString(from: bytes), "0011ffab")
    }

    func testGoldenFixture_decodesContentState() throws {
        let state = try TestFixtures.decodeJSON(
            TripReminderActivityAttributes.ContentState.self,
            named: "content_state_tracking_golden"
        )
        XCTAssertEqual(state.kind, .tracking)
        XCTAssertEqual(state.stopCodes, ["UN", "ET", "BR"])
        XCTAssertEqual(state.lastPassedIndex, -1)
        XCTAssertEqual(state.lineCode, "KI")
    }

    func testGoldenFixture_roundTripEncodeDecode() throws {
        let original = try TestFixtures.decodeJSON(
            TripReminderActivityAttributes.ContentState.self,
            named: "content_state_tracking_golden"
        )
        let data = try LiveActivityPushJSON.encodeContentState(original)
        let roundTrip = try JSONDecoder().decode(TripReminderActivityAttributes.ContentState.self, from: data)
        XCTAssertEqual(roundTrip.kind, original.kind)
        XCTAssertEqual(roundTrip.stopCodes, original.stopCodes)
        XCTAssertEqual(roundTrip.departureDate, original.departureDate)
        XCTAssertEqual(roundTrip.arrivalDate, original.arrivalDate)
    }

    func testGoldenFixture_matchesServerFixtureDates() throws {
        let state = try TestFixtures.decodeJSON(
            TripReminderActivityAttributes.ContentState.self,
            named: "content_state_tracking_golden"
        )
        XCTAssertEqual(state.departureDate.timeIntervalSinceReferenceDate, 748_492_800, accuracy: 0.5)
        XCTAssertEqual(state.arrivalDate.timeIntervalSinceReferenceDate, 748_495_020, accuracy: 0.5)
    }

    func testPlatformText_stopPlatformsMap() throws {
        let state = try TestFixtures.decodeJSON(
            TripReminderActivityAttributes.ContentState.self,
            named: "content_state_tracking_golden"
        )
        XCTAssertEqual(
            LiveActivityStopProgress.platformText(in: state.stopPlatforms, forStopCode: "ET"),
            "Platform 4"
        )
    }

    func testTripReminderPayload_decodesFromRegisterSmokeShape() throws {
        let json = """
        {
          "id": "smoke",
          "routeLabel": "Union Station GO → Brampton GO",
          "fromCode": "UN",
          "toCode": "BR",
          "fromName": "Union Station GO",
          "toName": "Brampton GO",
          "departureDate": 748492800,
          "arrivalDate": 748495020,
          "lineName": "Kitchener",
          "lineCode": "KI",
          "tripNumber": "7432",
          "platformText": "Platform 13",
          "statusLabel": "On Time",
          "statusDetail": null,
          "mode": "train",
          "stopCodes": ["UN", "ET", "BR"]
        }
        """
        let payload = try JSONDecoder().decode(TripReminderPayload.self, from: Data(json.utf8))
        XCTAssertEqual(payload.resolvedStopCodes, ["UN", "ET", "BR"])
        XCTAssertEqual(payload.tripNumber, "7432")
    }

    func testPreferredStopCodes_scheduleWinsWhenLonger() {
        let chosen = LiveActivityContentStateBuilder.preferredStopCodes(
            payloadCodes: ["UN", "BR"],
            scheduleCodes: ["UN", "ET", "BR"]
        )
        XCTAssertEqual(chosen, ["UN", "ET", "BR"])
    }

    func testPreferredStopCodes_payloadWhenTwoOrMore() {
        let chosen = LiveActivityContentStateBuilder.preferredStopCodes(
            payloadCodes: ["UN", "ET", "BR"],
            scheduleCodes: ["UN", "BR"]
        )
        XCTAssertEqual(chosen, ["UN", "ET", "BR"])
    }
}
