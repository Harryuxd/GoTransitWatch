import XCTest
import UserNotifications
@testable import Go_Transit_Tracker

@MainActor
final class NotificationBadgeTests: XCTestCase {
    private let center = UNUserNotificationCenter.current()
    private let badges = NotificationBadgeCoordinator.shared

    /// These tests use the real notification center. If the simulator has
    /// notifications turned off for the app, `add` fails with UNErrorDomain 2003,
    /// which is a device setting rather than an app bug, so skip instead of failing.
    override func setUp() async throws {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        try XCTSkipIf(status == .denied,
                      "Notifications are turned off for the app on this simulator (Settings › GO transit watch › Notifications).")
    }

    private func request(_ id: String, delay: TimeInterval? = nil) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Badge fixture"
        content.body = "Content must survive badge updates"
        content.badge = 1
        return UNNotificationRequest(identifier: id, content: content,
            trigger: delay.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) })
    }

    func testScheduledCountsFollowDeliveryOrderAndCloseGapAfterCancellation() async throws {
        await badges.clearOnOpen()
        let first = "badge-first-" + UUID().uuidString
        let second = "badge-second-" + UUID().uuidString
        defer { center.removePendingNotificationRequests(withIdentifiers: [first, second]) }
        try await badges.add(request(second, delay: 3600))
        try await badges.add(request(first, delay: 1800))
        var pending = await center.pendingNotificationRequests()
        XCTAssertEqual(pending.first { $0.identifier == first }?.content.badge, 1)
        XCTAssertEqual(pending.first { $0.identifier == second }?.content.badge, 2)
        badges.removePendingNotificationRequests(withIdentifiers: [first])
        await badges.refreshPending()
        pending = await center.pendingNotificationRequests()
        XCTAssertEqual(pending.first { $0.identifier == second }?.content.badge, 1)
        XCTAssertEqual(pending.first { $0.identifier == second }?.content.body, "Content must survive badge updates")
    }

    func testClosedAppPushesIncrementDeduplicateAndResetOnOpen() async {
        await badges.clearOnOpen()
        let first = request("badge-push-" + UUID().uuidString)
        let second = request("badge-push-" + UUID().uuidString)
        let one = await badges.prepareRemote(first)
        let two = await badges.prepareRemote(second)
        let repeated = await badges.prepareRemote(second)
        XCTAssertEqual(one.badge, 1)
        XCTAssertEqual(two.badge, 2)
        XCTAssertEqual(repeated.badge, 2)
        await badges.clearOnOpen()
        let reset = await badges.prepareRemote(request("badge-push-new-" + UUID().uuidString))
        XCTAssertEqual(reset.badge, 1)
        await badges.clearOnOpen()
    }
}
