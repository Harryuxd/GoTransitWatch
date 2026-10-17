import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class ServiceAlertNotificationRoutingTests: XCTestCase {
    func testTimestampOnlyRefreshIsNotNewButTextEditIs() {
        let original = ServiceAlert(code: "A", status: "INIT", postedDateTime: "2026-10-17 00:12:57", alertTitle: "Service adjustment", alertDescription: "Use the shuttle bus.")
        let refresh = ServiceAlert(code: "A", status: "UPD", postedDateTime: "2026-10-17 00:16:58", alertTitle: "Service adjustment", alertDescription: "Use the shuttle bus.")
        let edit = ServiceAlert(code: "A", alertTitle: "Service adjustment", alertDescription: "Shuttle buses cancelled.")
        XCTAssertEqual(original.pushContentFingerprint, refresh.pushContentFingerprint)
        XCTAssertNotEqual(original.pushContentFingerprint, edit.pushContentFingerprint)
        var session = ServiceAlertPushPolicy.SessionState()
        ServiceAlertPushPolicy.seedBaselinesIfNeeded(matching: [original], session: &session)
        XCTAssertTrue(ServiceAlertPushPolicy.eligibleAlerts(matching: [refresh], session: session).isEmpty)
        XCTAssertEqual(ServiceAlertPushPolicy.eligibleAlerts(matching: [edit], session: session).count, 1)
    }

    func testColdLaunchTapSurvivesUntilConsumedAndResolvesExactAlert() throws {
        let name = "AlertRouting-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        ServiceAlertNotificationRouter.enqueue(userInfo: ["alertID": "A", "alertDetail": "Full message from Metrolinx."],
            title: "Service adjustment", body: "Short preview…", defaults: defaults)
        XCTAssertNotNil(ServiceAlertNotificationRouter.peek(defaults: defaults))
        let pending = try XCTUnwrap(ServiceAlertNotificationRouter.consume(defaults: defaults))
        XCTAssertEqual(pending.fallbackAlert?.alertDescription, "Full message from Metrolinx.")
        let unrelated = ServiceAlert(code: "B", alertTitle: "Other bulletin")
        let exact = ServiceAlert(code: "A", alertTitle: "Current full bulletin")
        XCTAssertEqual(pending.alert(in: [unrelated, exact]), exact)
        XCTAssertNil(ServiceAlertNotificationRouter.consume(defaults: defaults))
    }

    func testBatchTapUsesInboxAndLegacyOfflineTapHasReadableFallback() {
        let name = "AlertRouting-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let batch = ServiceAlertNotificationRouter.enqueue(userInfo: ["serviceAlertIDs": " A,B,A "], title: "2 alerts", body: "Check delays", defaults: defaults)
        XCTAssertEqual(batch.alertIDs, ["A", "B"])
        XCTAssertNil(batch.fallbackAlert)
        let old = ServiceAlertNotificationRouter.enqueue(userInfo: ["alertID": "A"], title: "Adjustment", body: "Notification body", defaults: defaults)
        XCTAssertTrue(old.fallbackAlert?.alertDescription?.contains("Notification body") == true)
        XCTAssertTrue(old.fallbackAlert?.alertDescription?.contains("notification preview") == true)
    }
}
