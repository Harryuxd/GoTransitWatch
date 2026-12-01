//
//  FavouriteAlertNotifier.swift
//  Go Transit-Tracker
//
//  Legacy fallback before remote subscription succeeds. Fires a local notification
//  when a Metrolinx service alert matches one of the
//  rider's favourite lines or stations (chosen in onboarding / Settings). Runs on
//  every scene-active alerts refresh. De-duplicates with a per-alert fingerprint
//  persisted in AppSettings so a still-active alert isn't re-notified each launch,
//  and prunes fingerprints once their alert leaves the feed.
//
//  Taps route through ReminderNotificationDelegate → serviceAlertDeepLinkNotification,
//  so tapping a favourite-alert banner opens that alert's detail sheet.
//

import Foundation
import UserNotifications

@MainActor
enum FavouriteAlertNotifier {
    private static var isProcessing = false
    /// Matches the active feed against favourite lines/stations and delivers one
    /// notification per newly-seen matching alert.
    static func process(
        alerts: [ServiceAlert],
        settings: AppSettings,
        center: UNUserNotificationCenter = .current()
    ) async {
        guard !isProcessing else { return }
        isProcessing = true
        defer { isProcessing = false }
        // Remote delivery owns deduplication after subscription succeeds, even offline.
        guard !FavouriteAlertPushManager.shared.usesRemoteDelivery else { return }
        let favouriteLines = Set(settings.favoriteLineCodes.map { $0.uppercased() })
        let favouriteStations = Set(settings.favoriteStationCodes.map { $0.uppercased() })
        let favouriteBuses = Set(AppSettings.normalizedBusNumbers(settings.favoriteBusNumbers))

        // Nothing favourited → clear bookkeeping and bail.
        guard !favouriteLines.isEmpty || !favouriteStations.isEmpty || !favouriteBuses.isEmpty else {
            settings.retainNotifiedFavouriteAlerts([])
            return
        }

        // Respect the user's "Line & station service alerts" preference.
        guard TripNotificationPreferences.current.serviceAlerts else { return }

        // Only deliver when the system permission is actually granted — onboarding /
        // Settings own the request flow; we never prompt here.
        let authStatus = await center.notificationSettings().authorizationStatus
        guard authStatus == .authorized || authStatus == .provisional || authStatus == .ephemeral else {
            return
        }

        // Find alerts touching a favourite line or station.
        let matching = alerts.filter {
            matchesFavourites($0, lines: favouriteLines, stations: favouriteStations, buses: favouriteBuses)
        }

        let legacyFingerprints = Set(matching.map { $0.pushStableKey + "\u{1e}" + $0.legacyPushContentFingerprint })
        let activeFingerprints = Set(matching.map(fingerprint(for:))).union(legacyFingerprints)
        // Drop records whose alert is no longer active so a recurrence can re-notify.
        settings.retainNotifiedFavouriteAlerts(activeFingerprints)

        for alert in matching where settings.hasNotifiedFavouriteAlert(
            fingerprint(for: alert)) || settings.hasNotifiedFavouriteAlert(
                alert.pushStableKey + "\u{1e}" + alert.legacyPushContentFingerprint) {
            settings.markFavouriteAlertNotified(fingerprint(for: alert))
        }
        let newAlerts = matching.filter { !settings.hasNotifiedFavouriteAlert(fingerprint(for: $0)) }
        guard !newAlerts.isEmpty else { return }

        if newAlerts.count == 1, let only = newAlerts.first {
            await deliver(alert: only, settings: settings, center: center)
        } else {
            await deliverBatch(alerts: newAlerts, settings: settings, center: center)
        }
        for alert in newAlerts {
            settings.markFavouriteAlertNotified(fingerprint(for: alert))
        }
    }

    /// A followed line or station, or a GO-tagged followed bus route.
    static func matchesFavourites(_ alert: ServiceAlert, lines: Set<String>, stations: Set<String>, buses: Set<String>) -> Bool {
        !lines.isDisjoint(with: alert.indexedGOLineCodes())
            || !stations.isDisjoint(with: alert.indexedStopCodes())
            || alert.scopeRouteCodes.contains { buses.contains(AppSettings.normalizedBusNumber($0)) }
    }

    /// Notification title for one alert, with the scope label ("[Danforth] Elevator closures").
    static func singleTitle(for alert: ServiceAlert, favouriteStations: [String], favouriteLines: [String]) -> String {
        alert.labelledPushTitle(favouriteStations: favouriteStations, favouriteLines: favouriteLines)
    }

    /// Notification title for a batch; labelled only when every alert shares one scope.
    static func batchTitle(for alerts: [ServiceAlert], favouriteStations: [String], favouriteLines: [String]) -> String {
        if let label = ServiceAlert.sharedBatchLabel(alerts, favouriteStations: favouriteStations, favouriteLines: favouriteLines) {
            return String(localized: "\(label) \(alerts.count) service alerts", comment: "Batched notification title when every alert shares one place, e.g. '[Union] 3 service alerts'. The first value is the bracket label; keep it first and untranslated.")
        }
        return String(localized: "\(alerts.count) service alerts", comment: "Batched notification title for several service alerts, e.g. '3 service alerts'")
    }

    private static func fingerprint(for alert: ServiceAlert) -> String {
        alert.pushStableKey + "\u{1e}" + alert.pushContentFingerprint
    }

    private static func deliver(
        alert: ServiceAlert,
        settings: AppSettings,
        center: UNUserNotificationCenter
    ) async {
        let content = UNMutableNotificationContent()
        content.badge = 1
        content.title = singleTitle(
            for: alert,
            favouriteStations: settings.favoriteStationCodes,
            favouriteLines: settings.favoriteLineCodes
        )
        content.body = alert.pushDisplayBody
        content.sound = .default
        content.interruptionLevel = .active
        content.relevanceScore = 0.7
        // Reuse the tracked-trip category so ReminderNotificationDelegate deep-links
        // on tap via the "alertID" key.
        content.categoryIdentifier = ReminderNotificationCategory.trackedTrip
        content.userInfo = [
            "type": "service_alert",
            "alertID": alert.id,
            "source": "favourite_alert"
        ]

        let request = UNNotificationRequest(
            identifier: "favourite-alert-\(alert.id)",
            content: content,
            trigger: nil
        )
        try? await NotificationBadgeCoordinator.shared.add(request)
    }

    /// One notification for several newly-matching alerts at once, instead of a burst
    /// of individual pushes (e.g. right after favouriting a line with active alerts).
    private static func deliverBatch(
        alerts: [ServiceAlert],
        settings: AppSettings,
        center: UNUserNotificationCenter
    ) async {
        let content = UNMutableNotificationContent()
        content.badge = 1
        content.title = batchTitle(
            for: alerts,
            favouriteStations: settings.favoriteStationCodes,
            favouriteLines: settings.favoriteLineCodes
        )
        content.body = String(localized: "There are \(alerts.count) alerts on your favourited lines and stations. Check for delays.", comment: "Batched notification body summarising alerts on favourited lines and stations")
        content.sound = .default
        content.interruptionLevel = .active
        content.relevanceScore = 0.7
        content.categoryIdentifier = ReminderNotificationCategory.trackedTrip
        content.userInfo = [
            "type": "service_alert",
            "serviceAlertIDs": alerts.map(\.id).joined(separator: ","),
            "source": "favourite_alert_batch"
        ]

        let request = UNNotificationRequest(
            identifier: "favourite-alert-batch-\(UUID().uuidString.prefix(6))",
            content: content,
            trigger: nil
        )
        try? await NotificationBadgeCoordinator.shared.add(request)
    }
}
