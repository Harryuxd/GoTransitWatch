import Foundation
import Combine

//
//  AppSettings.swift
//  Go Transit-Tracker
//
//  Persisted user preferences (time format, location helpers, route history, onboarding).
//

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

    @Published var preferNearbyStations: Bool {
        didSet { defaults.set(preferNearbyStations, forKey: Keys.preferNearbyStations) }
    }

    @Published var autoRefreshDepartures: Bool {
        didSet { defaults.set(autoRefreshDepartures, forKey: Keys.autoRefreshDepartures) }
    }

    /// When on, Trips mixes GO bus rows with trains by departure time (off by default).
    @Published var includeGOBuses: Bool {
        didSet { defaults.set(includeGOBuses, forKey: Keys.includeGOBuses) }
    }

    @Published var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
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
        static let preferNearbyStations = "settings.preferNearbyStations"
        static let autoRefreshDepartures = "settings.autoRefreshDepartures"
        static let includeGOBuses = "settings.includeGOBuses"
        static let hasCompletedOnboarding = "settings.hasCompletedOnboarding"
        static let lastFromStopCode = "settings.lastFromStopCode"
        static let lastToStopCode = "settings.lastToStopCode"
        static let favoriteRouteKeys = "settings.favoriteRouteKeys"
        static let recentRouteKeys = "settings.recentRouteKeys"
        static let stationCodeMigrationVersion = "settings.stationCodeMigrationVersion"
    }

    static let sharedKeys = [
        Keys.timeFormat,
        Keys.allowAutoSwitchFromStation,
        Keys.preferNearbyStations,
        Keys.autoRefreshDepartures,
        Keys.includeGOBuses,
        Keys.hasCompletedOnboarding,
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
        preferNearbyStations = self.defaults.object(forKey: Keys.preferNearbyStations) as? Bool ?? false
        autoRefreshDepartures = self.defaults.object(forKey: Keys.autoRefreshDepartures) as? Bool ?? true
        includeGOBuses = self.defaults.object(forKey: Keys.includeGOBuses) as? Bool ?? false
        hasCompletedOnboarding = self.defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
        lastFromStopCode = self.defaults.string(forKey: Keys.lastFromStopCode)
        lastToStopCode = self.defaults.string(forKey: Keys.lastToStopCode)
        favoriteRouteKeys = self.defaults.stringArray(forKey: Keys.favoriteRouteKeys) ?? []
        recentRouteKeys = self.defaults.stringArray(forKey: Keys.recentRouteKeys) ?? []

        migrateStationCodesIfNeeded()

        SharedDefaults.seedWidgetRouteIfNeeded(from: lastFromStopCode, to: lastToStopCode)
    }

    /// Rewrites persisted stop codes from pre-Metrolinx aliases (UV/LV/BP/…) to LocationCodes.
    private func migrateStationCodesIfNeeded() {
        let version = defaults.integer(forKey: Keys.stationCodeMigrationVersion)
        guard version < 1 else { return }

        if let from = lastFromStopCode {
            lastFromStopCode = GOStation.migratePersistedStopCode(from)
        }
        if let to = lastToStopCode {
            lastToStopCode = GOStation.migratePersistedStopCode(to)
        }
        favoriteRouteKeys = favoriteRouteKeys.map(Self.migrateRouteKey)
        recentRouteKeys = recentRouteKeys.map(Self.migrateRouteKey)

        defaults.set(1, forKey: Keys.stationCodeMigrationVersion)
    }

    private static func migrateRouteKey(_ key: String) -> String {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2 else { return key }
        let migrated = parts.enumerated().map { index, part in
            index < 2 ? GOStation.migratePersistedStopCode(part) : part
        }
        return migrated.joined(separator: "|")
    }

    func recordRecentRouteKey(_ routeKey: String, limit: Int = 12) {
        guard !routeKey.isEmpty else { return }
        recentRouteKeys.removeAll { $0 == routeKey }
        recentRouteKeys.insert(routeKey, at: 0)
        if recentRouteKeys.count > limit {
            recentRouteKeys = Array(recentRouteKeys.prefix(limit))
        }
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
    }

    func enableLocationBasedSuggestions() {
        allowAutoSwitchFromStation = true
        preferNearbyStations = true
    }
}
