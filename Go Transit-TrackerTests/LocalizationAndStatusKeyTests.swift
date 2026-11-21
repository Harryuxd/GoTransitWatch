import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class LocalizationAndStatusKeyTests: XCTestCase {
    func testAppLocaleResolver_mapsSupportedAndRegionalTags() {
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["en-CA"]), "en")
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["fr-CA"]), "fr-CA")
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["fr_FR"]), "fr-CA")
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["zh-Hans-CA"]), "zh-Hans")
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["zh-Hant-HK"]), "zh-Hant")
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["zh-TW"]), "zh-Hant")
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["pa-IN"]), "pa")
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["es-419"]), "es-MX")
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["hi-IN"]), "hi")
    }

    func testAppLocaleResolver_fallsBackToEnglish() {
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["de-DE", "ja-JP"]), "en")
        XCTAssertEqual(AppLocaleResolver.resolve(from: []), "en")
        XCTAssertEqual(AppLocaleResolver.resolve(from: ["de-DE", "pa-CA"]), "pa")
    }

    func testTripStatusKey_mapsWireLabels() {
        XCTAssertEqual(TripStatusKey(statusLabel: "On Time"), .onTime)
        XCTAssertEqual(TripStatusKey(statusLabel: "Early"), .early)
        XCTAssertEqual(TripStatusKey(statusLabel: "Delayed"), .delayed)
        XCTAssertEqual(TripStatusKey(statusLabel: "Cancelled"), .cancelled)
        XCTAssertEqual(TripStatusKey(statusLabel: "Boarding"), .boarding)
        XCTAssertEqual(TripStatusKey(statusLabel: "Departed"), .departed)
        XCTAssertEqual(TripStatusKey(statusLabel: "Arrived"), .arrived)
        XCTAssertEqual(TripStatusKey(statusLabel: "Scheduled"), .scheduled)
        XCTAssertEqual(TripStatusKey(statusLabel: "Live tracking unavailable"), .trackingUnavailable)
    }

    func testContentState_preservesExplicitStatusKeyAcrossCodable() throws {
        var state = LiveActivityPushJSON.sampleTrackingState
        state.statusKey = .delayed
        let data = try LiveActivityPushJSON.encodeContentState(state)
        let decoded = try JSONDecoder().decode(TripReminderActivityAttributes.ContentState.self, from: data)
        XCTAssertEqual(decoded.resolvedStatusKey, .delayed)
    }
}
