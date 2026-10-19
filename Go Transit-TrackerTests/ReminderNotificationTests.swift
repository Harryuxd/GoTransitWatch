import XCTest
import UserNotifications
@testable import Go_Transit_Tracker

@MainActor
final class ReminderNotificationTests: XCTestCase {
    private func payload() -> TripReminderPayload {
        let departure = Date().addingTimeInterval(3600)
        return TripReminderPayload(
            id: "reminder-fixture", routeLabel: "Union → Ajax",
            fromCode: "UN", toCode: "AJ", fromName: "Union", toName: "Ajax",
            departureDate: departure, arrivalDate: departure.addingTimeInterval(2400),
            lineName: "Lakeshore East", lineCode: "LE", tripNumber: "123",
            platformText: "12", statusLabel: "On Time", statusDetail: nil, mode: "GO Train"
        )
    }

    func testLegacyReminderOwnershipIsRetiredWithoutLosingReminder() throws {
        let suite = "ReminderNotificationTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let trip = payload()
        let reminder = PendingTripReminder(
            id: "legacy", payload: trip, fireDate: trip.departureDate.addingTimeInterval(-300),
            leadMinutes: 5, createdAt: Date(), ownsLiveActivity: true
        )
        defaults.set(try JSONEncoder().encode([reminder]), forKey: "reminders.pending")
        defaults.set(reminder.id, forKey: "reminders.activeID")

        let manager = ReminderManager(defaults: defaults)
        XCTAssertEqual(manager.pendingReminders.count, 1)
        XCTAssertEqual(manager.pendingReminders.first?.payload, trip)
        XCTAssertEqual(manager.pendingReminders.first?.fireDate, reminder.fireDate)
        XCTAssertEqual(manager.pendingReminders.first?.ownsLiveActivity, false)
        XCTAssertNil(defaults.string(forKey: "reminders.activeID"))
        let stored = try JSONDecoder().decode([PendingTripReminder].self,
            from: XCTUnwrap(defaults.data(forKey: "reminders.pending")))
        XCTAssertFalse(try XCTUnwrap(stored.first).ownsLiveActivity)
    }

    func testReminderIsOneTimeSensitiveNotificationAtSelectedTime() throws {
        let suite = "ReminderNotificationTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = ReminderManager(defaults: defaults)
        let trip = payload()
        let fireDate = trip.departureDate.addingTimeInterval(-300)
        let request = manager.notificationRequest(for: trip, fireDate: fireDate, identifier: "reminder")

        XCTAssertEqual(request.content.interruptionLevel, .timeSensitive)
        XCTAssertEqual(request.content.categoryIdentifier, ReminderNotificationCategory.leaveSoon)
        XCTAssertEqual(request.content.userInfo["reminderID"] as? String, "reminder")
        XCTAssertNotNil(request.content.sound)
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(try XCTUnwrap(trigger.nextTriggerDate()).timeIntervalSince1970,
            fireDate.timeIntervalSince1970, accuracy: 1)
    }
}

final class LeaveSoonPreferenceTests: XCTestCase {
    func testLeaveSoonFollowsItsOwnToggle() {
        var prefs = TripNotificationPreferences(platforms: true, delays: true, milestones: true)
        XCTAssertTrue(prefs.allows("leave_soon"))
        prefs.leaveSoon = false
        XCTAssertFalse(prefs.allows("leave_soon"))
        XCTAssertTrue(prefs.allows("departed"), "other milestones are unaffected")
    }
}
