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

    // MARK: - Grouped notification → filtered inbox

    private func freshDefaults() -> (UserDefaults, () -> Void) {
        let name = "AlertRouting-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    func testGroupedTripNotificationRoutesToInboxScopedToItsAlerts() {
        let (defaults, cleanup) = freshDefaults()
        defer { cleanup() }
        // Local tracked-trip digest: alertID is the primary alert, serviceAlertIDs the full set.
        let pending = ServiceAlertNotificationRouter.enqueue(userInfo: [
            "type": "service_alert", "alertID": "A", "serviceAlertIDs": "A,B,C,D",
            "serviceAlertDigest": true, "focusTripServiceAlerts": true, "fromCode": "UN", "toCode": "OA",
        ], title: "4 service updates for your trip", body: "Check before you leave", defaults: defaults)
        XCTAssertEqual(pending.alertIDs, ["A", "B", "C", "D"])
        let feed = ["A", "B", "C", "D", "E", "F"].map { ServiceAlert(code: $0, alertTitle: "Alert \($0)") }
        guard case .inbox(let scope?) = ServiceAlertNotificationRouter.destination(for: pending, feed: feed) else {
            return XCTFail("Grouped notification must open a scoped inbox")
        }
        XCTAssertEqual(scope.title, "4 service updates for your trip")
        XCTAssertEqual(scope.filter(feed).map(\.id), ["A", "B", "C", "D"])
    }

    func testRemoteFavouriteBatchPayloadScopesInbox() {
        let (defaults, cleanup) = freshDefaults()
        defer { cleanup() }
        // Shape sent by live-activity-server sendFavouriteAlertPush for 2+ alerts.
        let pending = ServiceAlertNotificationRouter.enqueue(userInfo: [
            "aps": ["alert": ["title": "Lakeshore West: 2 service alerts"]],
            "type": "service_alert", "source": "favourite_alert_remote", "serviceAlertIDs": "X1,X2",
        ], title: "Lakeshore West: 2 service alerts", body: "", defaults: defaults)
        let feed = [ServiceAlert(code: "X2", alertTitle: "b"), ServiceAlert(code: "Z", alertTitle: "z"), ServiceAlert(code: "X1", alertTitle: "a")]
        guard case .inbox(let scope?) = ServiceAlertNotificationRouter.destination(for: pending, feed: feed) else {
            return XCTFail("Expected scoped inbox")
        }
        // Keeps the inbox's own order.
        XCTAssertEqual(scope.filter(feed).map(\.id), ["X2", "X1"])
    }

    func testSingleAlertNotificationStillOpensItsDetail() {
        let (defaults, cleanup) = freshDefaults()
        defer { cleanup() }
        let pending = ServiceAlertNotificationRouter.enqueue(userInfo: ["type": "service_alert", "alertID": "A"],
            title: "Delay", body: "Body", defaults: defaults)
        let exact = ServiceAlert(code: "A", alertTitle: "Current")
        XCTAssertEqual(ServiceAlertNotificationRouter.destination(for: pending, feed: [exact]), .alert(exact))
        // Not in the feed yet: the preview fallback, never the inbox.
        guard case .alert(let fallback) = ServiceAlertNotificationRouter.destination(for: pending, feed: []) else {
            return XCTFail("Single alert must open detail")
        }
        XCTAssertEqual(fallback.id, "A")
    }

    func testNotificationWithoutIDsOpensFullInbox() {
        let (defaults, cleanup) = freshDefaults()
        defer { cleanup() }
        let pending = ServiceAlertNotificationRouter.enqueue(userInfo: ["type": "service_alert"], title: "Alerts", body: "", defaults: defaults)
        XCTAssertEqual(ServiceAlertNotificationRouter.destination(for: pending, feed: []), .inbox(nil))
    }

    func testScopeMatchesStableKeyAndFiltersSections() {
        let scope = NotificationAlertScope(alertIDs: ["A", "C"], title: "t")
        let sections = [
            AlertsSection(id: "recent", title: "Recent", alerts: [ServiceAlert(code: "A", alertTitle: "a"), ServiceAlert(code: "B", alertTitle: "b")]),
            AlertsSection(id: "earlier", title: "Earlier", alerts: [ServiceAlert(code: "B2", alertTitle: "b2")]),
            AlertsSection(id: "older", title: "Older", alerts: [ServiceAlert(code: "C", alertTitle: "c")]),
        ]
        let filtered = scope.filter(sections)
        XCTAssertEqual(filtered.map(\.id), ["recent", "older"])
        XCTAssertEqual(filtered.flatMap(\.alerts).map(\.id), ["A", "C"])
    }

    func testInboxScopeClearsWhenInboxCloses() {
        let navigation = AppShellNavigationModel()
        let scope = NotificationAlertScope(alertIDs: ["A", "B"], title: "2 alerts")
        navigation.presentServiceAlertsInbox(scope: scope)
        XCTAssertEqual(navigation.shellOverlays.last, .serviceAlertsInbox)
        XCTAssertEqual(navigation.serviceAlertsInboxScope, scope)
        navigation.popOverlay()
        XCTAssertNil(navigation.serviceAlertsInboxScope)
        // Opening the inbox normally never inherits an old scope.
        navigation.presentServiceAlertsInbox()
        XCTAssertNil(navigation.serviceAlertsInboxScope)
    }
}
