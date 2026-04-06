import Foundation

enum SharedDefaults {
    static let appGroupID = "group.com.harryuxd.GoTransit-Rider"
    static let widgetRouteRequestedNotification = Notification.Name("go.widgetRouteRequested")
    static let widgetRouteURLScheme = "gotransitrider"
    static let widgetRouteURLHost = "route"
    static let platformPatternsKey = "platform.patterns.v1"
    static let widgetInitialFromStopCodeKey = "widget.initialFromStopCode"
    static let widgetInitialToStopCodeKey = "widget.initialToStopCode"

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

    static func route(from url: URL) -> (fromCode: String, toCode: String)? {
        guard url.scheme == widgetRouteURLScheme,
              url.host == widgetRouteURLHost,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let fromCode = components.queryItems?.first(where: { $0.name == "from" })?.value,
              let toCode = components.queryItems?.first(where: { $0.name == "to" })?.value,
              !fromCode.isEmpty,
              !toCode.isEmpty else {
            return nil
        }

        return (fromCode, toCode)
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
}
