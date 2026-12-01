import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class FavouriteAlertPushTests: XCTestCase {
    func testMigrationFingerprintMatchesBackendContract() throws {
        let response = try TestFixtures.decodeJSON(AlertsResponse.self, named: "service_alerts_minimal")
        let alert = try XCTUnwrap(response.serviceAlerts?.first)
        let localFingerprint = alert.pushStableKey + "\u{1e}" + alert.pushContentFingerprint
        XCTAssertEqual(FavouriteAlertPushManager.digest(localFingerprint),
                       "a2a4ac5adc4fc174b2f2445cdf8290159f2345fc286f3edc4b6d9c589e89691d")
    }

    func testOptOutCanSyncWithoutWaitingForAPNsToken() throws {
        let subscription = FavouriteAlertPushManager.Subscription(
            installationID: "00000000-0000-0000-0000-000000000001", pushToken: "",
            environment: "sandbox", lineCodes: ["LW"], stationCodes: [], enabled: false,
            deliveredFingerprints: [], revision: 1000
        )
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(subscription)) as? [String: Any])
        XCTAssertEqual(json["enabled"] as? Bool, false)
        XCTAssertEqual(json["pushToken"] as? String, "")
        XCTAssertEqual(json["revision"] as? Int, 1000)
        XCTAssertEqual(json["installationID"] as? String, subscription.installationID)
    }

    /// 2026-11-29: the server refuses a token APNs already rejected so the app fetches a new one.
    func testServerReplyFlagsRejectedToken() {
        XCTAssertTrue(FavouriteAlertPushManager.serverRejectedToken(Data(#"{"ok":true,"enabled":false,"tokenRejected":true}"#.utf8)))
        XCTAssertFalse(FavouriteAlertPushManager.serverRejectedToken(Data(#"{"ok":true,"enabled":true}"#.utf8)))
        XCTAssertFalse(FavouriteAlertPushManager.serverRejectedToken(Data("not json".utf8)))
    }
}
