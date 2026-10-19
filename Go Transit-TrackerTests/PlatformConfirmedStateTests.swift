import XCTest
@testable import Go_Transit_Tracker

/// The Live Activity platform chip is yellow once GO assigns the boarding platform and white
/// while it is only scheduled, so `fromPlatformConfirmed` must survive the push round trip.
final class PlatformConfirmedStateTests: XCTestCase {
    private func state(confirmed: Bool?) -> TripReminderActivityAttributes.ContentState {
        var state = TripReminderActivityAttributes.ContentState.tracking(
            routeLabel: "UN → OA", departureDate: Date(timeIntervalSince1970: 1_792_390_620),
            arrivalDate: Date(timeIntervalSince1970: 1_792_393_560), lineName: "Lakeshore West",
            lineCode: "LW", statusLabel: "On Time", statusDetail: nil, fromPlatformText: "Platform 4",
            isInMotion: nil, atStationCode: nil, atStationName: nil
        )
        state.fromPlatformConfirmed = confirmed
        return state
    }

    func testConfirmedFlagRoundTrips() throws {
        for confirmed in [true, false] {
            let data = try JSONEncoder().encode(state(confirmed: confirmed))
            let decoded = try JSONDecoder().decode(TripReminderActivityAttributes.ContentState.self, from: data)
            XCTAssertEqual(decoded.fromPlatformConfirmed, confirmed)
        }
    }

    func testPushWithoutFlagDecodesAsUnknown() throws {
        let data = try JSONEncoder().encode(state(confirmed: true))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "fromPlatformConfirmed")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(TripReminderActivityAttributes.ContentState.self, from: legacy)
        XCTAssertNil(decoded.fromPlatformConfirmed)
    }
}
