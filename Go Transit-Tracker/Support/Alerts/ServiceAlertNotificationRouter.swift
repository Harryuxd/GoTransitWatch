import Foundation

/// Notification callbacks can arrive before the app's navigation views exist.
/// Keep the requested alert until a visible root consumes it.
@MainActor
enum ServiceAlertNotificationRouter {
    static let pendingKey = "alerts.pendingNotificationOpen.v1"

    struct Pending: Codable, Equatable {
        let alertIDs: [String]
        let title: String
        let body: String
        let detail: String?

        func alert(in feed: [ServiceAlert]) -> ServiceAlert? {
            feed.first { alertIDs.contains($0.id) || alertIDs.contains($0.pushStableKey) }
        }

        var fallbackAlert: ServiceAlert? {
            guard alertIDs.count == 1 else { return nil }
            let description = detail ?? (body + "\n\nThis is the notification preview. The full alert could not be loaded. Check the Metrolinx service updates link below for the latest details.")
            return ServiceAlert(code: alertIDs[0], alertTitle: title, alertDescription: description)
        }
    }

    @discardableResult
    static func enqueue(userInfo: [AnyHashable: Any], title: String, body: String,
                        defaults: UserDefaults = SharedDefaults.userDefaults()) -> Pending {
        let single = userInfo["alertID"] as? String
        let batch = (userInfo["serviceAlertIDs"] as? String)?.split(separator: ",").map(String.init) ?? []
        var ids: [String] = []
        for raw in (single.map { [$0] } ?? []) + batch {
            let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !id.isEmpty, !ids.contains(id) { ids.append(id) }
        }
        let pending = Pending(alertIDs: ids, title: title, body: body, detail: userInfo["alertDetail"] as? String)
        if let data = try? JSONEncoder().encode(pending) { defaults.set(data, forKey: pendingKey) }
        return pending
    }

    /// Where a tapped service-alert notification should land.
    enum Destination: Equatable {
        /// One alert: its detail sheet.
        case alert(ServiceAlert)
        /// Several alerts: the inbox, limited to `scope` when the notification named them.
        case inbox(NotificationAlertScope?)
    }

    static func destination(for pending: Pending, feed: [ServiceAlert]) -> Destination {
        if pending.alertIDs.count == 1,
           let alert = pending.alert(in: feed) ?? pending.fallbackAlert {
            return .alert(alert)
        }
        guard pending.alertIDs.count > 1 else { return .inbox(nil) }
        return .inbox(NotificationAlertScope(alertIDs: pending.alertIDs, title: pending.title))
    }

    static func notifyPresenterReady() {
        guard peek() != nil else { return }
        NotificationCenter.default.post(name: SharedDefaults.serviceAlertDeepLinkNotification, object: nil)
    }

    static func peek(defaults: UserDefaults = SharedDefaults.userDefaults()) -> Pending? {
        guard let data = defaults.data(forKey: pendingKey) else { return nil }
        return try? JSONDecoder().decode(Pending.self, from: data)
    }

    static func consume(defaults: UserDefaults = SharedDefaults.userDefaults()) -> Pending? {
        guard let data = defaults.data(forKey: pendingKey),
              let pending = try? JSONDecoder().decode(Pending.self, from: data) else { return nil }
        defaults.removeObject(forKey: pendingKey)
        return pending
    }
}

/// The alerts a grouped notification announced ("4 service updates for your trip").
/// Tapping it shows only these, not the whole network inbox.
struct NotificationAlertScope: Equatable {
    let alertIDs: [String]
    /// The notification's title, shown under the inbox header.
    let title: String

    func matches(_ alert: ServiceAlert) -> Bool {
        alertIDs.contains(alert.id) || alertIDs.contains(alert.pushStableKey)
    }

    func filter(_ alerts: [ServiceAlert]) -> [ServiceAlert] {
        alerts.filter(matches)
    }

    func filter(_ sections: [AlertsSection]) -> [AlertsSection] {
        sections.compactMap { section in
            let alerts = filter(section.alerts)
            return alerts.isEmpty ? nil : AlertsSection(id: section.id, title: section.title, alerts: alerts)
        }
    }
}
