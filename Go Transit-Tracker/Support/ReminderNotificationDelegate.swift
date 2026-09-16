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

        if content.categoryIdentifier == ReminderNotificationCategory.trackedTrip {
            Task { @MainActor in
                handleTrackedTripNotification(content.userInfo)
                completionHandler()
            }
            return
        }

        // Tapping opens the app; we intentionally do not remove the delivered
        // notification so it persists until the user clears it manually.
        completionHandler()
    }

    @MainActor
    private func handleTrackedTripNotification(_ userInfo: [AnyHashable: Any]) {
        guard let fromCode = userInfo["fromCode"] as? String,
              let toCode = userInfo["toCode"] as? String,
              !fromCode.isEmpty, !toCode.isEmpty else {
            return
        }
        let tripNumber = userInfo["tripNumber"] as? String
        let lineCode = userInfo["lineCode"] as? String
        let lineName = userInfo["lineName"] as? String
        let platformText = userInfo["platformText"] as? String

        let departDate: Date
        if let depSeconds = userInfo["departDate"] as? TimeInterval {
            departDate = Date(timeIntervalSince1970: depSeconds)
        } else {
            departDate = Date()
        }

        let arrivalDate: Date
        if let arrSeconds = userInfo["arrivalDate"] as? TimeInterval {
            arrivalDate = Date(timeIntervalSince1970: arrSeconds)
        } else {
            arrivalDate = departDate.addingTimeInterval(30 * 60)
        }

        let pending = PendingTripDeepLink(
            fromCode: fromCode,
            toCode: toCode,
            tripNumber: tripNumber,
            departDate: departDate,
            arrivalDate: arrivalDate,
            lineCode: lineCode,
            lineName: lineName,
            platformText: platformText
        )

        NotificationCenter.default.post(
            name: SharedDefaults.trackedTripDeepLinkNotification,
            object: nil,
            userInfo: ["deepLink": pending]
        )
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
