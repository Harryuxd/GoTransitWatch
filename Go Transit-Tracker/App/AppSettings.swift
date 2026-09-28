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

        /// Legacy optional for call sites that intentionally defer to the window.
        var colorScheme: ColorScheme? {
            switch self {
            case .system: return nil
            case .light: return .light
            case .dark: return .dark
            }
        }

        /// Always `.light` or `.dark` — use with `preferredColorScheme` so sheets and
        /// dynamic `ShellTheme` colors update when switching System ↔ Light/Dark.
        func resolvedColorScheme(system: ColorScheme) -> ColorScheme {
            switch self {
            case .system: return system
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

    @Published var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.hapticsEnabled) }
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

    /// Shell Home: user picked From/To (menus, line chips, popular stations, or swap).
    /// Hides the popular-stations suggestion row once true.
    @Published var hasChosenShellHomeRoute: Bool {
        didSet { defaults.set(hasChosenShellHomeRoute, forKey: Keys.hasChosenShellHomeRoute) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let appearance = "settings.appearance"
        static let timeFormat = "settings.timeFormat"
        static let allowAutoSwitchFromStation = "settings.allowAutoSwitchFromStation"
        static let preferNearbyStations = "settings.preferNearbyStations"
        static let autoRefreshDepartures = "settings.autoRefreshDepartures"
        static let hapticsEnabled = "settings.hapticsEnabled"
        static let hasCompletedOnboarding = "settings.hasCompletedOnboarding"
        static let lastFromStopCode = "settings.lastFromStopCode"
        static let lastToStopCode = "settings.lastToStopCode"
        static let favoriteRouteKeys = "settings.favoriteRouteKeys"
        static let recentRouteKeys = "settings.recentRouteKeys"
        static let stationCodeMigrationVersion = "settings.stationCodeMigrationVersion"
        static let hasChosenShellHomeRoute = "settings.hasChosenShellHomeRoute"
    }

    static let sharedKeys = [
        Keys.appearance,
        Keys.timeFormat,
        Keys.allowAutoSwitchFromStation,
        Keys.preferNearbyStations,
        Keys.autoRefreshDepartures,
        Keys.hapticsEnabled,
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
        hapticsEnabled = self.defaults.object(forKey: Keys.hapticsEnabled) as? Bool ?? true
        hasCompletedOnboarding = self.defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
        let storedFromStopCode = self.defaults.string(forKey: Keys.lastFromStopCode)
        let storedToStopCode = self.defaults.string(forKey: Keys.lastToStopCode)
        lastFromStopCode = storedFromStopCode
        lastToStopCode = storedToStopCode
        favoriteRouteKeys = self.defaults.stringArray(forKey: Keys.favoriteRouteKeys) ?? []
        recentRouteKeys = self.defaults.stringArray(forKey: Keys.recentRouteKeys) ?? []

        if self.defaults.object(forKey: Keys.hasChosenShellHomeRoute) != nil {
            hasChosenShellHomeRoute = self.defaults.bool(forKey: Keys.hasChosenShellHomeRoute)
        } else {
            hasChosenShellHomeRoute = Self.inferPriorShellHomeRouteChoice(
                from: storedFromStopCode,
                to: storedToStopCode
            )
            self.defaults.set(hasChosenShellHomeRoute, forKey: Keys.hasChosenShellHomeRoute)
        }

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

    /// Skips onboarding and other first-launch flows when `Go Transit-TrackerUITests` launches the app.
    func prepareForUITesting() {
        hasCompletedOnboarding = true
    }

    /// DEBUG: send the user back through welcome → location → notifications → finish (always dark).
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

    func recordShellHomeRouteChoice() {
        guard !hasChosenShellHomeRoute else { return }
        hasChosenShellHomeRoute = true
    }

    /// Onboarding seeds Union → Brampton once; treat any other persisted corridor as an existing user choice.
    private static func inferPriorShellHomeRouteChoice(from: String?, to: String?) -> Bool {
        guard let from, let to else { return false }
        let isOnboardingFallback = from == GOStation.union.stopCode && to == "BR"
        return !isOnboardingFallback
    }
}

// MARK: - Appearance (Settings → shell)

/// Applies Settings → Appearance using the *window* color scheme for System mode
/// (read before overriding), so switching from forced Dark to System picks up
/// the phone’s light/dark mode and re-tints sheet UI + `ShellTheme`.
private struct AppPreferredColorSchemeModifier: ViewModifier {
    /// Shared instance — nested sheets / presentation modifiers often omit
    /// `environmentObject`, which crashes `@EnvironmentObject` here.
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var systemColorScheme

    func body(content: Content) -> some View {
        content.preferredColorScheme(settings.appearance.resolvedColorScheme(system: systemColorScheme))
    }
}

extension View {
    func appPreferredColorScheme() -> some View {
        modifier(AppPreferredColorSchemeModifier())
    }
}
