import Foundation
import Combine

@MainActor
final class AppSettings: ObservableObject {
    enum TimeFormat: String, CaseIterable, Identifiable {
        case twelveHour
        case twentyFourHour

        var id: String { rawValue }

        var title: String {
            switch self {
            case .twelveHour: "12-hour"
            case .twentyFourHour: "24-hour"
            }
        }

        var sample: String {
            switch self {
            case .twelveHour: "8:15 AM"
            case .twentyFourHour: "08:15"
            }
        }

        var dateFormat: String {
            switch self {
            case .twelveHour: "h:mm a"
            case .twentyFourHour: "HH:mm"
            }
        }
    }

    static let shared = AppSettings()

    @Published var timeFormat: TimeFormat {
        didSet { defaults.set(timeFormat.rawValue, forKey: Keys.timeFormat) }
    }

    @Published var allowAutoSwitchFromStation: Bool {
        didSet { defaults.set(allowAutoSwitchFromStation, forKey: Keys.allowAutoSwitchFromStation) }
    }

    @Published var showBusesByDefault: Bool {
        didSet { defaults.set(showBusesByDefault, forKey: Keys.showBusesByDefault) }
    }

    @Published var preferNearbyStations: Bool {
        didSet { defaults.set(preferNearbyStations, forKey: Keys.preferNearbyStations) }
    }

    @Published var autoRefreshDepartures: Bool {
        didSet { defaults.set(autoRefreshDepartures, forKey: Keys.autoRefreshDepartures) }
    }

    @Published var lastFromStopCode: String? {
        didSet {
            if let value = lastFromStopCode {
                defaults.set(value, forKey: Keys.lastFromStopCode)
            } else {
                defaults.removeObject(forKey: Keys.lastFromStopCode)
            }
        }
    }

    @Published var lastToStopCode: String? {
        didSet {
            if let value = lastToStopCode {
                defaults.set(value, forKey: Keys.lastToStopCode)
            } else {
                defaults.removeObject(forKey: Keys.lastToStopCode)
            }
        }
    }

    @Published var favoriteRouteKeys: [String] {
        didSet { defaults.set(favoriteRouteKeys, forKey: Keys.favoriteRouteKeys) }
    }

    @Published var recentRouteKeys: [String] {
        didSet { defaults.set(recentRouteKeys, forKey: Keys.recentRouteKeys) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let timeFormat = "settings.timeFormat"
        static let allowAutoSwitchFromStation = "settings.allowAutoSwitchFromStation"
        static let showBusesByDefault = "settings.showBusesByDefault"
        static let preferNearbyStations = "settings.preferNearbyStations"
        static let autoRefreshDepartures = "settings.autoRefreshDepartures"
        static let lastFromStopCode = "settings.lastFromStopCode"
        static let lastToStopCode = "settings.lastToStopCode"
        static let favoriteRouteKeys = "settings.favoriteRouteKeys"
        static let recentRouteKeys = "settings.recentRouteKeys"
    }

    static let sharedKeys = [
        Keys.timeFormat,
        Keys.allowAutoSwitchFromStation,
        Keys.showBusesByDefault,
        Keys.preferNearbyStations,
        Keys.autoRefreshDepartures,
        Keys.lastFromStopCode,
        Keys.lastToStopCode,
        Keys.favoriteRouteKeys,
        Keys.recentRouteKeys,
    ]

    init(defaults providedDefaults: UserDefaults? = nil) {
        SharedDefaults.migrate(keys: Self.sharedKeys)
        self.defaults = providedDefaults ?? SharedDefaults.userDefaults()

        let storedFormat = self.defaults.string(forKey: Keys.timeFormat)
        timeFormat = TimeFormat(rawValue: storedFormat ?? "") ?? .twelveHour
        allowAutoSwitchFromStation = self.defaults.object(forKey: Keys.allowAutoSwitchFromStation) as? Bool ?? false
        showBusesByDefault = self.defaults.object(forKey: Keys.showBusesByDefault) as? Bool ?? true
        preferNearbyStations = self.defaults.object(forKey: Keys.preferNearbyStations) as? Bool ?? false
        autoRefreshDepartures = self.defaults.object(forKey: Keys.autoRefreshDepartures) as? Bool ?? true
        lastFromStopCode = self.defaults.string(forKey: Keys.lastFromStopCode)
        lastToStopCode = self.defaults.string(forKey: Keys.lastToStopCode)
        favoriteRouteKeys = self.defaults.stringArray(forKey: Keys.favoriteRouteKeys) ?? []
        recentRouteKeys = self.defaults.stringArray(forKey: Keys.recentRouteKeys) ?? []

        SharedDefaults.seedWidgetRouteIfNeeded(from: lastFromStopCode, to: lastToStopCode)
    }

    func recordRecentRouteKey(_ routeKey: String, limit: Int = 12) {
        guard !routeKey.isEmpty else { return }
        recentRouteKeys.removeAll { $0 == routeKey }
        recentRouteKeys.insert(routeKey, at: 0)
        if recentRouteKeys.count > limit {
            recentRouteKeys = Array(recentRouteKeys.prefix(limit))
        }
    }
}
