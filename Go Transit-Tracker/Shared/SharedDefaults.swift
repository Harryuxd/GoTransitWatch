import Foundation

enum EntitledFeature: String, Codable, CaseIterable, Hashable {
    case widgets
    case reminders
    case favorites
}

enum SubscriptionState: String, Codable {
    case free
    case trial
    case subscribed
    case lifetime
    case expired
}

enum TrialState: String, Codable {
    case inactive
    case active
    case expired
}

enum PurchaseSource: String, Codable, Hashable, Identifiable {
    case homeUpsell
    case promoBanner
    case reminders
    case favorites
    case widgets
    case lockedWidget
    case managePro

    var id: String { rawValue }

    var analyticsValue: String { rawValue }
}

struct WidgetEntitlementSnapshot: Codable, Hashable {
    let isProActive: Bool
    let subscriptionState: SubscriptionState
    let trialState: TrialState
    let unlockedFeatures: Set<EntitledFeature>
    let updatedAt: Date

    static let free = WidgetEntitlementSnapshot(
        isProActive: false,
        subscriptionState: .free,
        trialState: .inactive,
        unlockedFeatures: [],
        updatedAt: .distantPast
    )

    func hasAccess(to feature: EntitledFeature) -> Bool {
        isProActive && unlockedFeatures.contains(feature)
    }
}

enum WidgetLockState: String, Codable, Hashable {
    case premiumRequired
}

enum AppDeepLink: Hashable {
    case route(fromCode: String, toCode: String)
    case paywall(source: PurchaseSource)
}

enum SharedDefaults {
    static let appGroupID = "group.com.harryuxd.gotransittracker"
    static let widgetRouteRequestedNotification = Notification.Name("go.widgetRouteRequested")
    static let paywallRequestedNotification = Notification.Name("go.paywallRequested")
    static let widgetRouteURLScheme = "gotransittracker"
    static let widgetRouteURLHost = "route"
    static let paywallURLHost = "paywall"
    static let platformPatternsKey = "platform.patterns.v1"
    static let widgetInitialFromStopCodeKey = "widget.initialFromStopCode"
    static let widgetInitialToStopCodeKey = "widget.initialToStopCode"
    static let widgetEntitlementSnapshotKey = "widget.entitlement.snapshot.v1"
    static let lastUpsellPresentedAtKey = "monetization.lastUpsellPresentedAt"
    static let purchaseSourceKey = "monetization.purchaseSource"

    static func userDefaults() -> UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    static func migrate(keys: [String], from source: UserDefaults = .standard, to destination: UserDefaults? = UserDefaults(suiteName: appGroupID)) {
        guard let destination else { return }
        for key in keys {
            guard destination.object(forKey: key) == nil, let value = source.object(forKey: key) else { continue }
            destination.set(value, forKey: key)
        }
    }

    static func widgetRouteURL(from fromCode: String, to toCode: String) -> URL? {
        var components = URLComponents()
        components.scheme = widgetRouteURLScheme
        components.host = widgetRouteURLHost
        components.queryItems = [
            URLQueryItem(name: "from", value: fromCode),
            URLQueryItem(name: "to", value: toCode),
        ]
        return components.url
    }

    static func paywallURL(source: PurchaseSource) -> URL? {
        var components = URLComponents()
        components.scheme = widgetRouteURLScheme
        components.host = paywallURLHost
        components.queryItems = [
            URLQueryItem(name: "source", value: source.rawValue),
        ]
        return components.url
    }

    static func deepLink(from url: URL) -> AppDeepLink? {
        guard url.scheme == widgetRouteURLScheme,
              let host = url.host,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        switch host {
        case widgetRouteURLHost:
            guard let fromCode = components.queryItems?.first(where: { $0.name == "from" })?.value,
                  let toCode = components.queryItems?.first(where: { $0.name == "to" })?.value,
                  !fromCode.isEmpty,
                  !toCode.isEmpty else {
                return nil
            }
            return .route(fromCode: fromCode, toCode: toCode)

        case paywallURLHost:
            let raw = components.queryItems?.first(where: { $0.name == "source" })?.value ?? PurchaseSource.lockedWidget.rawValue
            let source = PurchaseSource(rawValue: raw) ?? .lockedWidget
            return .paywall(source: source)

        default:
            return nil
        }
    }

    static func seedWidgetRouteIfNeeded(from fromCode: String?, to toCode: String?) {
        guard let fromCode, let toCode, !fromCode.isEmpty, !toCode.isEmpty, fromCode != toCode else {
            return
        }

        let defaults = userDefaults()
        if defaults.string(forKey: widgetInitialFromStopCodeKey) == nil {
            defaults.set(fromCode, forKey: widgetInitialFromStopCodeKey)
        }
        if defaults.string(forKey: widgetInitialToStopCodeKey) == nil {
            defaults.set(toCode, forKey: widgetInitialToStopCodeKey)
        }
    }

    static func saveWidgetEntitlementSnapshot(_ snapshot: WidgetEntitlementSnapshot) {
        let defaults = userDefaults()
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(snapshot) else { return }
        defaults.set(data, forKey: widgetEntitlementSnapshotKey)
    }

    static func widgetEntitlementSnapshot() -> WidgetEntitlementSnapshot {
        let defaults = userDefaults()
        guard let data = defaults.data(forKey: widgetEntitlementSnapshotKey),
              let snapshot = try? JSONDecoder().decode(WidgetEntitlementSnapshot.self, from: data) else {
            return .free
        }
        return snapshot
    }
}
