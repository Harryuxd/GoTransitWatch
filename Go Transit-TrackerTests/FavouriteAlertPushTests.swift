import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class FavouriteAlertPushTests: XCTestCase {
    func testMigrationFingerprintMatchesBackendContract() throws {
        let response = try TestFixtures.decodeJSON(AlertsResponse.self, named: "service_alerts_minimal")
        let alert = try XCTUnwrap(response.serviceAlerts?.first)
        let localFingerprint = alert.pushStableKey + "\u{1e}" + alert.pushContentFingerprint
        XCTAssertEqual(FavouriteAlertPushManager.digest(localFingerprint),
                       "75e2484ad9782032f75dc414132848074f70efdc35879d9d7e4bdf4ae11dad55")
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
}
