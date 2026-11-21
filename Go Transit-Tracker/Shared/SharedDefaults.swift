import Foundation

enum EntitledFeature: String, Codable, CaseIterable, Hashable {
    case widgets
    case reminders
    case tracking
    case platformNumbers
    /// Trip planner / Search tab (plan a FROM→TO corridor, Add Route flow).
    case tripPlanner
    /// Union departures board.
    case unionDepartures
    /// Saving trains to My Trips.
    case savedTrips
    /// Choosing a non-default service date in Routes / Union / UP Express.
    case datePicker
    /// Alternate / custom app icons.
    case appIcons
    /// Location-based automatic FROM-station selection.
    case autoStation
    /// Full-day schedule beyond the free next-N preview.
    case fullSchedule
    /// Saving and opening favourite routes from the line menu.
    case favoriteRoutes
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
    case launch
    case homeUpsell
    case promoBanner
    case reminders
    case tracking
    case platformNumbers
    case widgets
    case lockedWidget
    case managePro
    case commuteRoutine
    case tripPlanner
    case unionDepartures
    case savedTrips
    case datePicker
    case appIcons
    case autoStation
    case fullSchedule
    case removeAds
    case favoriteRoutes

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
    /// Open Trips tab and push trip detail for a specific service.
    case trip(
        fromCode: String,
        toCode: String,
        tripNumber: String?,
        departDate: Date,
        arrivalDate: Date,
        lineCode: String?,
        lineName: String?,
        platformText: String?
    )
    case paywall(source: PurchaseSource)
}

/// Payload carried from a Live Activity / URL into Trips → Trip Detail.
struct PendingTripDeepLink: Hashable {
    let fromCode: String
    let toCode: String
    let tripNumber: String?
    let departDate: Date
    let arrivalDate: Date
    let lineCode: String?
    let lineName: String?
    let platformText: String?
    var serviceMode: String = "train"
    var isSharedTrip: Bool = false
    /// Open trip detail with the service-alerts banner expanded (digest notification tap).
    var focusTripServiceAlerts: Bool = false
}

enum SharedDefaults {
    /// App Group suite — nonisolated so widgets / background code can read defaults safely.
    nonisolated static let appGroupID = "group.com.harryuxd.gotransittracker"
    static let widgetRouteRequestedNotification = Notification.Name("go.widgetRouteRequested")
    static let paywallRequestedNotification = Notification.Name("go.paywallRequested")
    static let trackedTripDeepLinkNotification = Notification.Name("go.trackedTripDeepLinkRequested")
    static let serviceAlertDeepLinkNotification = Notification.Name("go.serviceAlertDeepLinkRequested")
    static let widgetRouteURLScheme = "gotransitwatch"
    static let legacyWidgetRouteURLScheme = "gotransittracker"

    static func supportsDeepLinkScheme(_ scheme: String?) -> Bool {
        scheme == widgetRouteURLScheme || scheme == legacyWidgetRouteURLScheme
    }
    static let widgetRouteURLHost = "route"
    static let tripDetailURLHost = "trip"
    static let paywallURLHost = "paywall"
    /// Deep link a Control Center control wants the app to open once it launches.
    /// Controls run in the widget-extension process, so they can't post app-side
    /// NotificationCenter events — they stash a URL here and the app drains it on activate.
    static let pendingControlDeepLinkKey = "control.pendingDeepLink.v1"
    static let platformPatternsKey = "platform.patterns.v1"
    nonisolated static let stopNameDirectoryCacheKey = "stop.nameDirectory.cache.v1"
    nonisolated static let stopSearchCatalogCacheKey = "stop.searchCatalog.cache.v1"
    nonisolated static let routeCatalogCacheKey = "route.searchCatalog.cache.v1"
    static let widgetInitialFromStopCodeKey = "widget.initialFromStopCode"
    static let widgetInitialToStopCodeKey = "widget.initialToStopCode"
    static let widgetEntitlementSnapshotKey = "widget.entitlement.snapshot.v1"
    static let lastUpsellPresentedAtKey = "monetization.lastUpsellPresentedAt"
    static let purchaseSourceKey = "monetization.purchaseSource"
    static let lastAlertsOpenedAtKey = "alerts.lastOpenedAt"
    static let commuteRoutinesKey = "commute.routines"
    static let commuteLastProcessedKey = "commute.lastProcessed.v1"
    /// Saved / starred My Trips payloads, shared so the My Trips widget can read them.
    nonisolated static let savedTrainsKey = "trainTracking.savedTrips.v1"

    /// Saved My Trips still relevant now (arrival in the future), soonest-departure first.
    /// Read by the My Trips widget; the app owns writes via `TrainTrackingManager`.
    nonisolated static func savedTrainsForWidget(now: Date = Date()) -> [TripReminderPayload] {
        guard let data = userDefaults().data(forKey: savedTrainsKey) else { return [] }
        let all = (try? JSONDecoder().decode([TripReminderPayload].self, from: data)) ?? []
        return all
            .filter { $0.arrivalDate > now }
            .sorted { $0.departureDate < $1.departureDate }
    }

    nonisolated static func userDefaults() -> UserDefaults {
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

    /// Deep link opened when the user taps a leave-soon or tracking Live Activity.
    static func tripDetailURL(
        from fromCode: String,
        to toCode: String,
        tripNumber: String?,
        departDate: Date,
        arrivalDate: Date,
        lineCode: String?,
        lineName: String?,
        platformText: String?
    ) -> URL? {
        var components = URLComponents()
        components.scheme = widgetRouteURLScheme
        components.host = tripDetailURLHost
        var items: [URLQueryItem] = [
            URLQueryItem(name: "from", value: fromCode),
            URLQueryItem(name: "to", value: toCode),
            URLQueryItem(name: "depart", value: String(Int(departDate.timeIntervalSince1970))),
            URLQueryItem(name: "arrive", value: String(Int(arrivalDate.timeIntervalSince1970))),
        ]
        if let tripNumber, !tripNumber.isEmpty {
            items.append(URLQueryItem(name: "trip", value: tripNumber))
        }
        if let lineCode, !lineCode.isEmpty {
            items.append(URLQueryItem(name: "line", value: lineCode))
        }
        if let lineName, !lineName.isEmpty {
            items.append(URLQueryItem(name: "lineName", value: lineName))
        }
        if let platformText, !platformText.isEmpty {
            items.append(URLQueryItem(name: "platform", value: platformText))
        }
        components.queryItems = items
        return components.url
    }

    /// Stash a deep link a Control Center control wants opened after the app launches.
    static func setPendingControlDeepLink(_ url: URL) {
        userDefaults().set(url.absoluteString, forKey: pendingControlDeepLinkKey)
    }

    /// Read + clear the pending control deep link (call when the app becomes active).
    static func consumePendingControlDeepLink() -> URL? {
        let defaults = userDefaults()
        guard let raw = defaults.string(forKey: pendingControlDeepLinkKey),
              let url = URL(string: raw) else { return nil }
        defaults.removeObject(forKey: pendingControlDeepLinkKey)
        return url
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
        guard supportsDeepLinkScheme(url.scheme),
              let host = url.host,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        let items = components.queryItems ?? []
        func query(_ name: String) -> String? {
            items.first(where: { $0.name == name })?.value
        }

        switch host {
        case widgetRouteURLHost:
            guard let fromCode = query("from"),
                  let toCode = query("to"),
                  !fromCode.isEmpty,
                  !toCode.isEmpty else {
                return nil
            }
            return .route(fromCode: fromCode, toCode: toCode)

        case tripDetailURLHost:
            guard let fromCode = query("from"),
                  let toCode = query("to"),
                  !fromCode.isEmpty,
                  !toCode.isEmpty,
                  let departRaw = query("depart"),
                  let arriveRaw = query("arrive"),
                  let departEpoch = TimeInterval(departRaw),
                  let arriveEpoch = TimeInterval(arriveRaw) else {
                return nil
            }
            return .trip(
                fromCode: fromCode,
                toCode: toCode,
                tripNumber: query("trip"),
                departDate: Date(timeIntervalSince1970: departEpoch),
                arrivalDate: Date(timeIntervalSince1970: arriveEpoch),
                lineCode: query("line"),
                lineName: query("lineName"),
                platformText: query("platform")
            )

        case paywallURLHost:
            let raw = query("source") ?? PurchaseSource.lockedWidget.rawValue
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

    static var lastAlertsOpenedAt: Date? {
        get {
            let value = userDefaults().double(forKey: lastAlertsOpenedAtKey)
            return value > 0 ? Date(timeIntervalSince1970: value) : nil
        }
        set {
            if let newValue {
                userDefaults().set(newValue.timeIntervalSince1970, forKey: lastAlertsOpenedAtKey)
            } else {
                userDefaults().removeObject(forKey: lastAlertsOpenedAtKey)
            }
        }
    }
}
