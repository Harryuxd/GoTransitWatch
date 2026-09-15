import Foundation
import SwiftUI
import Combine

//
//  AppSettings.swift
//  Go Transit-Tracker
//
//  Persisted user preferences (time format, appearance, location helpers, route history, onboarding).
//

@MainActor
final class AppSettings: ObservableObject {
    enum AppAppearance: String, CaseIterable, Identifiable {
        case system
        case light
        case dark

        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: "System"
            case .light: "Light"
            case .dark: "Dark"
            }
        }

        var iconName: String {
            switch self {
            case .system: "gearshape"
            case .light: "sun.max"
            case .dark: "circle.righthalf.filled"
            }
        }

        var colorScheme: ColorScheme? {
            switch self {
            case .system: return nil
            case .light: return .light
            case .dark: return .dark
            }
        }
    }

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

    @Published var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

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

    /// Experiment flag: use the Transit V2 Flighty-style shell (persistent map +
    /// light sheet + floating chrome) on iPhone. Defaults on so the new shell is
    /// the experience while we iterate; flip off in Settings → Developer to fall
    /// back to the classic tab shell.
    @Published var useTransitV2Shell: Bool {
        didSet { defaults.set(useTransitV2Shell, forKey: Keys.useTransitV2Shell) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let appearance = "settings.appearance"
        static let timeFormat = "settings.timeFormat"
        static let allowAutoSwitchFromStation = "settings.allowAutoSwitchFromStation"
        static let preferNearbyStations = "settings.preferNearbyStations"
        static let autoRefreshDepartures = "settings.autoRefreshDepartures"
        static let hasCompletedOnboarding = "settings.hasCompletedOnboarding"
        static let lastFromStopCode = "settings.lastFromStopCode"
        static let lastToStopCode = "settings.lastToStopCode"
        static let favoriteRouteKeys = "settings.favoriteRouteKeys"
        static let recentRouteKeys = "settings.recentRouteKeys"
        static let stationCodeMigrationVersion = "settings.stationCodeMigrationVersion"
        static let useTransitV2Shell = "settings.useTransitV2Shell"
    }

    static let sharedKeys = [
        Keys.appearance,
        Keys.timeFormat,
        Keys.allowAutoSwitchFromStation,
        Keys.preferNearbyStations,
        Keys.autoRefreshDepartures,
        Keys.hasCompletedOnboarding,
        Keys.lastFromStopCode,
        Keys.lastToStopCode,
        Keys.favoriteRouteKeys,
        Keys.recentRouteKeys,
    ]

    init(defaults providedDefaults: UserDefaults? = nil) {
        SharedDefaults.migrate(keys: Self.sharedKeys)
        self.defaults = providedDefaults ?? SharedDefaults.userDefaults()

        let storedAppearance = self.defaults.string(forKey: Keys.appearance)
        appearance = AppAppearance(rawValue: storedAppearance ?? "") ?? .system
        let storedFormat = self.defaults.string(forKey: Keys.timeFormat)
        timeFormat = TimeFormat(rawValue: storedFormat ?? "") ?? .twelveHour
        allowAutoSwitchFromStation = self.defaults.object(forKey: Keys.allowAutoSwitchFromStation) as? Bool ?? false
        preferNearbyStations = self.defaults.object(forKey: Keys.preferNearbyStations) as? Bool ?? false
        autoRefreshDepartures = self.defaults.object(forKey: Keys.autoRefreshDepartures) as? Bool ?? true
        hasCompletedOnboarding = self.defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
        lastFromStopCode = self.defaults.string(forKey: Keys.lastFromStopCode)
        lastToStopCode = self.defaults.string(forKey: Keys.lastToStopCode)
        favoriteRouteKeys = self.defaults.stringArray(forKey: Keys.favoriteRouteKeys) ?? []
        recentRouteKeys = self.defaults.stringArray(forKey: Keys.recentRouteKeys) ?? []
        useTransitV2Shell = self.defaults.object(forKey: Keys.useTransitV2Shell) as? Bool ?? true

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

    /// DEBUG: send the user back through welcome → location → notifications → commute → finish (always dark).
    func resetOnboardingForDebug() {
        hasCompletedOnboarding = false
    }

    func enableLocationBasedSuggestions() {
        allowAutoSwitchFromStation = true
        preferNearbyStations = true
    }

    /// Turns off location-based station features when the user skips or denies location during onboarding.
    func disableLocationBasedSuggestions() {
        allowAutoSwitchFromStation = false
        preferNearbyStations = false
    }

    /// Ensures manual station picking works when location is unavailable — seeds a sensible default route once.
    func applyOnboardingFallbackRouteIfNeeded() {
        guard lastFromStopCode == nil, lastToStopCode == nil else { return }
        lastFromStopCode = GOStation.union.stopCode
        lastToStopCode = "BR"
        SharedDefaults.seedWidgetRouteIfNeeded(from: lastFromStopCode, to: lastToStopCode)
    }
}
