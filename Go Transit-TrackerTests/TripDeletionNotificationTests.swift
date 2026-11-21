import XCTest
import UserNotifications
@testable import Go_Transit_Tracker

@MainActor
final class TripDeletionNotificationTests: XCTestCase {
    private let center = UNUserNotificationCenter.current()

    /// These tests use the real notification center. If the simulator has
    /// notifications turned off for the app, `add` fails with UNErrorDomain 2003,
    /// which is a device setting rather than an app bug, so skip instead of failing.
    override func setUp() async throws {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        try XCTSkipIf(status == .denied,
                      "Notifications are turned off for the app on this simulator (Settings › GO transit watch › Notifications).")
    }

    private func schedule(id: String, tripID: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = "Deletion regression fixture"
        content.userInfo = ["tripID": tripID]
        try await center.add(UNNotificationRequest(identifier: id, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)))
    }

    func testCleanupWithoutLiveActivityRemovesScheduledAndDynamicRequestsForExactTrip() async throws {
        let trip = "delete-fixture-" + UUID().uuidString
        let otherTrip = trip + "-other"
        let fixed = "track-\(trip)-sched-departed"
        let dynamic = "track-\(trip)-departed-random"
        let retained = "track-\(otherTrip)-sched-departed"
        defer { center.removePendingNotificationRequests(withIdentifiers: [fixed, dynamic, retained]) }
        try await schedule(id: fixed, tripID: trip)
        try await schedule(id: dynamic, tripID: trip)
        try await schedule(id: retained, tripID: otherTrip)
        let before = Set(await center.pendingNotificationRequests().map(\.identifier))
        XCTAssertTrue(before.contains(fixed))
        XCTAssertTrue(before.contains(dynamic))
        await TrackedTripNotificationManager.shared.clearState(for: trip)
        let after = Set(await center.pendingNotificationRequests().map(\.identifier))
        XCTAssertFalse(after.contains(fixed))
        XCTAssertFalse(after.contains(dynamic))
        XCTAssertTrue(after.contains(retained), "Deleting a trip must preserve another trip with a similar ID")
    }

    func testReconciliationRemovesOrphansButPreservesSavedTripsAndUnrelatedReminders() async throws {
        let trip = "orphan-fixture-" + UUID().uuidString
        let saved = trip + "-saved"
        let orphanID = "track-\(trip)-sched-departed"
        let savedID = "track-\(saved)-sched-departed"
        let unrelated = "independent-reminder-" + trip
        defer { center.removePendingNotificationRequests(withIdentifiers: [orphanID, savedID, unrelated]) }
        try await schedule(id: orphanID, tripID: trip)
        try await schedule(id: savedID, tripID: saved)
        try await schedule(id: unrelated, tripID: trip)
        await TrackedTripNotificationManager.shared.removeOrphanedNotifications(savedTripIDs: [saved])
        let remaining = Set(await center.pendingNotificationRequests().map(\.identifier))
        XCTAssertFalse(remaining.contains(orphanID))
        XCTAssertTrue(remaining.contains(savedID))
        XCTAssertTrue(remaining.contains(unrelated))
    }
}
