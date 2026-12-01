//
//  BusRouteFollowTests.swift
//  Go Transit-TrackerTests
//
//  buses-in-onboarding: followed GO bus routes are stored in one form and drive
//  service-alert notifications, like followed lines and stations.
//

import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class BusRouteFollowTests: XCTestCase {
    private func alert(_ json: String) throws -> ServiceAlert {
        try JSONDecoder().decode(ServiceAlert.self, from: Data(json.utf8))
    }

    func testBusNumbersNormalizeLikeTheServer() {
        XCTAssertEqual(AppSettings.normalizedBusNumber("019"), "19")
        XCTAssertEqual(AppSettings.normalizedBusNumber(" 16a "), "16A")
        XCTAssertEqual(AppSettings.normalizedBusNumber("000"), "0")
        XCTAssertEqual(AppSettings.normalizedBusNumbers(["40", "040", "19"]), ["40", "19"])
    }

    func testBusOnlyRiderHasAnActiveSubscription() {
        XCTAssertTrue(FavouriteAlertPushManager.subscriptionEnabled(
            authorized: true, serviceAlerts: true, lines: [], stations: [], buses: ["19"]))
        XCTAssertFalse(FavouriteAlertPushManager.subscriptionEnabled(
            authorized: true, serviceAlerts: true, lines: [], stations: [], buses: []))
        XCTAssertFalse(FavouriteAlertPushManager.subscriptionEnabled(
            authorized: true, serviceAlerts: false, lines: [], stations: [], buses: ["19"]))
        XCTAssertFalse(FavouriteAlertPushManager.subscriptionEnabled(
            authorized: false, serviceAlerts: true, lines: [], stations: [], buses: ["19"]))
    }

    func testSubscriptionSendsBusRouteCodes() throws {
        let body = FavouriteAlertPushManager.Subscription(
            installationID: "00000000-0000-0000-0000-000000000001", pushToken: "aa", environment: "sandbox",
            lineCodes: [], stationCodes: [], busRouteCodes: ["19", "40"], enabled: true, deliveredFingerprints: []
        )
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        XCTAssertEqual(json["busRouteCodes"] as? [String], ["19", "40"])
    }

    func testLocalFallbackMatchesFollowedRouteTags() throws {
        let route19 = try alert(#"{"Code":"BUS19","SubjectEnglish":"Bus delay – Route 19","Lines":[{"Code":"019"}]}"#)
        let route40 = try alert(#"{"Code":"BUS40","SubjectEnglish":"Bus delay – Route 40","Lines":[{"Code":"40"}]}"#)
        let buses: Set<String> = ["19"]
        XCTAssertTrue(FavouriteAlertNotifier.matchesFavourites(route19, lines: [], stations: [], buses: buses))
        XCTAssertFalse(FavouriteAlertNotifier.matchesFavourites(route40, lines: [], stations: [], buses: buses))
    }
}
