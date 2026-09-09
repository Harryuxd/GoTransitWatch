//
//  ReminderNotificationDelegate.swift
//  Go Transit-Tracker
//
//  Presents leave-soon reminder banners while the app is in the foreground.
//  Delivered notifications stay in Notification Center until the user clears them.
//

import Foundation
import UserNotifications

final class ReminderNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderNotificationDelegate()

    /// Show banner + list entry even when the app is already open so the reminder
    /// is visible and remains listed until the user dismisses it.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.content.categoryIdentifier == CommuteNotificationCategory.dailyCommute {
            Task { @MainActor in
                await handleCommuteNotification(notification.request.content.userInfo)
            }
        }
        completionHandler([.banner, .list, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let content = response.notification.request.content
        if content.categoryIdentifier == CommuteNotificationCategory.dailyCommute {
            Task { @MainActor in
                await handleCommuteNotification(content.userInfo, fromUserTap: true)
                completionHandler()
            }
            return
        }

        // Tapping opens the app; we intentionally do not remove the delivered
        // notification so it persists until the user clears it manually.
        completionHandler()
    }

    @MainActor
    private func handleCommuteNotification(
        _ userInfo: [AnyHashable: Any],
        fromUserTap: Bool = false
    ) async {
        guard let routineIDString = userInfo["routineID"] as? String,
              let routineID = UUID(uuidString: routineIDString) else {
            return
        }
        await CommuteRoutineManager.shared.handleNotificationResponse(routineID: routineID)
    }
}
