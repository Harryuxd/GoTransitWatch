import Foundation
import SwiftUI
import Combine

//
//  AppSettings.swift
//  Go Transit-Tracker
//
//  Persisted user preferences (time format, appearance, location helpers, route history, onboarding).
//

/// Which service types the Routes page shows in "Upcoming". Buses/mixed itineraries
/// come from the Metrolinx Journey API (bus, train, and transfer legs).
enum RouteServiceMode: String, CaseIterable, Identifiable {
    case trains
    case buses
    case both

    var id: String { rawValue }

    /// Contextual-menu label.
    var menuTitle: String {
        switch self {
        case .trains: return String(localized: "Trains")
        case .buses: return String(localized: "Buses")
        case .both: return String(localized: "Trains & buses")
        }
    }

    /// Uppercase section header for the Upcoming list.
    var upcomingHeader: String {
        switch self {
        case .trains: return String(localized: "UPCOMING TRAINS")
        case .buses: return String(localized: "UPCOMING BUSES")
        case .both: return String(localized: "UPCOMING")
        }
    }

    var systemImage: String {
        switch self {
        case .trains: return "tram.fill"
        case .buses: return "bus.fill"
        case .both: return "arrow.triangle.2.circlepath"
        }
    }

    var includesTrains: Bool { self != .buses }
    var includesBuses: Bool { self != .trains }
}

/// Structured recent search item for the search sheet (supports routes, directions, and stops).
struct ShellRecentSearch: Codable, Identifiable, Hashable, Sendable {
    var id: String {
        "\(routeCode ?? "")|\(directionCode ?? "")|\(fromCode)|\(toCode)"
    }
    let fromCode: String
    let fromName: String
    let toCode: String
    let toName: String
    let routeCode: String?
    let routeName: String?
    let routeKind: String? // "train" or "bus"
    let directionCode: String?
    let directionName: String?
    let modeRaw: String
    let routeLabel: String?
    let timestamp: Date
}

@MainActor
final class AppSettings: ObservableObject {
    enum AppAppearance: String, CaseIterable, Identifiable {
        case system
        case light
        case dark

        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: String(localized: "System")
            case .light: String(localized: "Light")
            case .dark: String(localized: "Dark")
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
        /// `nil` follows the device. Echoing the current scheme back instead would pin
        /// it, so switching iOS appearance wouldn't update the app until relaunch.
        var preferredColorScheme: ColorScheme? {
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
            case .twelveHour: String(localized: "12-hour")
            case .twentyFourHour: String(localized: "24-hour")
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

    @Published var stationPhotoLayoutEnabled: Bool {
        didSet { defaults.set(stationPhotoLayoutEnabled, forKey: Keys.stationPhotoLayoutEnabled) }
    }

    @Published var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.hapticsEnabled) }
    }

    /// Tab bar taps felt heavier/more frequent than other haptics since every
    /// switch (including re-tapping the active tab) fires one — off by default,
    /// opt back in from Settings.
    @Published var navBarHapticsEnabled: Bool {
        didSet { defaults.set(navBarHapticsEnabled, forKey: Keys.navBarHapticsEnabled) }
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

    /// Buses tab pair, kept apart from the train pair so neither overwrites the other.
    @Published var lastBusFromStopCode: String? {
        didSet { defaults.set(lastBusFromStopCode, forKey: Keys.lastBusFromStopCode) }
    }

    @Published var lastBusToStopCode: String? {
        didSet { defaults.set(lastBusToStopCode, forKey: Keys.lastBusToStopCode) }
    }

    /// Trial Search design, switched in Settings → Developer. Release builds keep the current one.
    @Published var debugPlacesSearchDesign: Bool {
        didSet { defaults.set(debugPlacesSearchDesign, forKey: Keys.debugPlacesSearchDesign) }
    }

    var usesPlacesSearchDesign: Bool {
        #if DEBUG
        debugPlacesSearchDesign
        #else
        false
        #endif
    }

    /// Saved "FROM|TO" bus stop pairs, newest first.
    @Published var favoriteBusRouteKeys: [String] {
        didSet { defaults.set(favoriteBusRouteKeys, forKey: Keys.favoriteBusRouteKeys) }
    }

    @Published private(set) var favoriteBusNumbers: [String] {
        didSet { defaults.set(favoriteBusNumbers, forKey: Keys.favoriteBusNumbers) }
    }

    @Published private(set) var favoriteBusStopCodes: [String] {
        didSet { defaults.set(favoriteBusStopCodes, forKey: Keys.favoriteBusStopCodes) }
    }

    /// Bus stops recently picked in the Buses tab search, newest first. Kept on this phone.
    @Published private(set) var recentBusStopCodes: [String] {
        didSet { defaults.set(recentBusStopCodes, forKey: Keys.recentBusStopCodes) }
    }

    /// Places and stops saved in Search. Kept on this phone.
    @Published var favoritePlaces: [SearchPlace] {
        didSet { defaults.set(try? JSONEncoder().encode(favoritePlaces), forKey: Keys.favoritePlaces) }
    }

    /// Places and stops recently chosen in Search. Kept on this phone.
    @Published var recentPlaces: [SearchPlace] {
        didSet { defaults.set(try? JSONEncoder().encode(recentPlaces), forKey: Keys.recentPlaces) }
    }

    @Published var favoriteRouteKeys: [String] {
        didSet { defaults.set(favoriteRouteKeys, forKey: Keys.favoriteRouteKeys) }
    }

    /// Line codes (LW, LE, KI, …) the rider favourited in onboarding / settings.
    /// Drives favourite-based service-alert notifications. Shared with the widget target.
    @Published var favoriteLineCodes: [String] {
        didSet { defaults.set(favoriteLineCodes, forKey: Keys.favoriteLineCodes) }
    }

    /// Station stop codes (UN, BR, …) the rider favourited. Drives favourite-based alerts.
    @Published var favoriteStationCodes: [String] {
        didSet { defaults.set(favoriteStationCodes, forKey: Keys.favoriteStationCodes) }
    }

    /// Trip search hides itineraries with a transfer (Search and Routes boards).
    @Published var searchDirectOnly: Bool {
        didSet { defaults.set(searchDirectOnly, forKey: Keys.searchDirectOnly) }
    }

    /// Fingerprints of favourite-alert local notifications already delivered, so a
    /// still-active alert isn't re-notified on every scene-active refresh. Capped FIFO.
    @Published var notifiedFavouriteAlertIDs: [String] {
        didSet { defaults.set(notifiedFavouriteAlertIDs, forKey: Keys.notifiedFavouriteAlertIDs) }
    }

    @Published var recentRouteKeys: [String] {
        didSet { defaults.set(recentRouteKeys, forKey: Keys.recentRouteKeys) }
    }

    /// Full search states for the Add Route / Search sheet (supports route, direction, and stop restoration).
    @Published var shellRecentSearches: [ShellRecentSearch] {
        didSet {
            if let data = try? JSONEncoder().encode(shellRecentSearches) {
                defaults.set(data, forKey: Keys.shellRecentSearches)
            }
        }
    }

    /// Shell Home: user picked From/To (menus, line chips, popular stations, or swap).
    /// Hides the popular-stations suggestion row once true.
    @Published var hasChosenShellHomeRoute: Bool {
        didSet { defaults.set(hasChosenShellHomeRoute, forKey: Keys.hasChosenShellHomeRoute) }
    }

    /// Routes page: Trains / Buses / Trains & buses.
    @Published var routeServiceMode: RouteServiceMode {
        didSet { defaults.set(routeServiceMode.rawValue, forKey: Keys.routeServiceMode) }
    }

    /// One-shot, in-memory only: the date chosen in the Add Route flow's date
    /// chip, when it isn't today. `ShellSearchView` applies it to the Routes
    /// board's service date on the next appearance, then clears it. Not
    /// persisted — a stale future date should never survive a relaunch.
    @Published var pendingRouteServiceDate: Date?

    #if DEBUG
    /// Hides Apple’s Metal Performance HUD (FPS / GPU overlay) for marketing screenshots.
    @Published var debugSuppressMetalHUD: Bool {
        // NOTE: only persists the flag here. Applying it walks the live window
        // tree via `UIApplication.shared` (unavailable in app extensions), so the
        // reapply is driven from the app-only SettingsView toggle instead — this
        // model is shared into the widget target.
        didSet { defaults.set(debugSuppressMetalHUD, forKey: Keys.debugSuppressMetalHUD) }
    }

    /// Plans with RailTransferPlanner / BusConnectionPlanner instead of RAPTOR,
    /// to compare results against the planners RAPTOR replaced.
    @Published var debugUseLegacyPlanners: Bool {
        didSet { defaults.set(debugUseLegacyPlanners, forKey: Keys.debugUseLegacyPlanners) }
    }
    #endif

    /// Whether searches use the on-device RAPTOR planner for cross-line, train + bus
    /// and bus connections. Always on in release; DEBUG can switch back to the legacy planners.
    static var plansWithRaptor: Bool {
        #if DEBUG
        !shared.debugUseLegacyPlanners
        #else
        true
        #endif
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let appearance = "settings.appearance"
        static let timeFormat = "settings.timeFormat"
        static let allowAutoSwitchFromStation = "settings.allowAutoSwitchFromStation"
        static let preferNearbyStations = "settings.preferNearbyStations"
        static let autoRefreshDepartures = "settings.autoRefreshDepartures"
        static let stationPhotoLayoutEnabled = "settings.stationPhotoLayoutEnabled"
        static let hapticsEnabled = "settings.hapticsEnabled"
        static let navBarHapticsEnabled = "settings.navBarHapticsEnabled"
        static let hasCompletedOnboarding = "settings.hasCompletedOnboarding"
        static let lastFromStopCode = "settings.lastFromStopCode"
        static let lastToStopCode = "settings.lastToStopCode"
        static let lastBusFromStopCode = "settings.lastBusFromStopCode"
        static let lastBusToStopCode = "settings.lastBusToStopCode"
        static let favoriteRouteKeys = "settings.favoriteRouteKeys"
        static let favoriteBusRouteKeys = "settings.favoriteBusRouteKeys"
        static let favoriteBusNumbers = "settings.favoriteBusNumbers"
        static let favoriteBusStopCodes = "settings.favoriteBusStopCodes"
        static let recentBusStopCodes = "settings.recentBusStopCodes"
        static let favoritePlaces = "settings.favoritePlaces"
        static let recentPlaces = "settings.recentPlaces"
        static let debugPlacesSearchDesign = "settings.debugPlacesSearchDesign"
        static let favoriteLineCodes = "settings.favoriteLineCodes"
        static let favoriteStationCodes = "settings.favoriteStationCodes"
        static let searchDirectOnly = "settings.searchDirectOnly"
        static let notifiedFavouriteAlertIDs = "settings.notifiedFavouriteAlertIDs"
        static let recentRouteKeys = "settings.recentRouteKeys"
        static let shellRecentSearches = "settings.shellRecentSearches"
        static let stationCodeMigrationVersion = "settings.stationCodeMigrationVersion"
        static let hasChosenShellHomeRoute = "settings.hasChosenShellHomeRoute"
        static let routeServiceMode = "settings.routeServiceMode"
        static let debugSuppressMetalHUD = "settings.debugSuppressMetalHUD"
        static let debugUseLegacyPlanners = "settings.debugUseLegacyPlanners"
    }

    /// One-time Routes coach marks (`ShellSpotlightTour`), stored in `UserDefaults.standard`.
    static let routesSpotlightSeenKey = "tips.routesSpotlightSeen.v1"

    static let sharedKeys = [
        Keys.appearance,
        Keys.timeFormat,
        Keys.allowAutoSwitchFromStation,
        Keys.preferNearbyStations,
        Keys.autoRefreshDepartures,
        Keys.stationPhotoLayoutEnabled,
        Keys.hapticsEnabled,
        Keys.navBarHapticsEnabled,
        Keys.hasCompletedOnboarding,
        Keys.lastFromStopCode,
        Keys.lastToStopCode,
        Keys.favoriteRouteKeys,
        Keys.favoriteLineCodes,
        Keys.favoriteStationCodes,
        Keys.recentRouteKeys,
        Keys.shellRecentSearches,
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
        stationPhotoLayoutEnabled = self.defaults.object(forKey: Keys.stationPhotoLayoutEnabled) as? Bool ?? true
        hapticsEnabled = self.defaults.object(forKey: Keys.hapticsEnabled) as? Bool ?? true
        navBarHapticsEnabled = self.defaults.object(forKey: Keys.navBarHapticsEnabled) as? Bool ?? false
        hasCompletedOnboarding = self.defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
        let storedFromStopCode = self.defaults.string(forKey: Keys.lastFromStopCode)
        let storedToStopCode = self.defaults.string(forKey: Keys.lastToStopCode)
        lastFromStopCode = storedFromStopCode
        lastToStopCode = storedToStopCode
        lastBusFromStopCode = self.defaults.string(forKey: Keys.lastBusFromStopCode)
        lastBusToStopCode = self.defaults.string(forKey: Keys.lastBusToStopCode)
        favoriteRouteKeys = self.defaults.stringArray(forKey: Keys.favoriteRouteKeys) ?? []
        favoriteBusRouteKeys = self.defaults.stringArray(forKey: Keys.favoriteBusRouteKeys) ?? []
        let storedBusNumbers = self.defaults.stringArray(forKey: Keys.favoriteBusNumbers) ?? []
        // One-time migration: stars saved before normalization ("019") read as "19".
        let normalizedBusNumbers = Self.normalizedBusNumbers(storedBusNumbers)
        favoriteBusNumbers = normalizedBusNumbers
        if normalizedBusNumbers != storedBusNumbers {
            self.defaults.set(normalizedBusNumbers, forKey: Keys.favoriteBusNumbers)
        }
        favoriteBusStopCodes = self.defaults.stringArray(forKey: Keys.favoriteBusStopCodes) ?? []
        recentBusStopCodes = self.defaults.stringArray(forKey: Keys.recentBusStopCodes) ?? []
        favoritePlaces = self.defaults.data(forKey: Keys.favoritePlaces)
            .flatMap { try? JSONDecoder().decode([SearchPlace].self, from: $0) } ?? []
        recentPlaces = self.defaults.data(forKey: Keys.recentPlaces)
            .flatMap { try? JSONDecoder().decode([SearchPlace].self, from: $0) } ?? []
        debugPlacesSearchDesign = self.defaults.object(forKey: Keys.debugPlacesSearchDesign) as? Bool ?? false
            || UserDefaults.standard.bool(forKey: Keys.debugPlacesSearchDesign)
        favoriteLineCodes = self.defaults.stringArray(forKey: Keys.favoriteLineCodes) ?? []
        favoriteStationCodes = self.defaults.stringArray(forKey: Keys.favoriteStationCodes) ?? []
        searchDirectOnly = self.defaults.bool(forKey: Keys.searchDirectOnly)
        notifiedFavouriteAlertIDs = self.defaults.stringArray(forKey: Keys.notifiedFavouriteAlertIDs) ?? []
        recentRouteKeys = self.defaults.stringArray(forKey: Keys.recentRouteKeys) ?? []

        if let data = self.defaults.data(forKey: Keys.shellRecentSearches),
           let items = try? JSONDecoder().decode([ShellRecentSearch].self, from: data) {
            shellRecentSearches = items
        } else {
            shellRecentSearches = []
        }

        let storedRouteServiceMode = self.defaults.string(forKey: Keys.routeServiceMode)
        routeServiceMode = RouteServiceMode(rawValue: storedRouteServiceMode ?? "") ?? .trains

        #if DEBUG
        debugSuppressMetalHUD = self.defaults.bool(forKey: Keys.debugSuppressMetalHUD)
        // Also readable from a launch argument: `-settings.debugUseLegacyPlanners YES`.
        debugUseLegacyPlanners = self.defaults.bool(forKey: Keys.debugUseLegacyPlanners)
            || UserDefaults.standard.bool(forKey: Keys.debugUseLegacyPlanners)
        #endif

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

    /// Saved "FROM|TO" train routes, newest first. Shown as quick picks in the
    /// Routes line menu; capped so the menu stays short.
    static let favoriteRouteLimit = 8

    func isFavoriteRoute(from: String, to: String) -> Bool {
        favoriteRouteKeys.contains("\(from)|\(to)")
    }

    /// Adds or removes a route. Returns `true` when the route is now a favourite.
    @discardableResult
    func toggleFavoriteRoute(from: String, to: String) -> Bool {
        let key = "\(from)|\(to)"
        if favoriteRouteKeys.contains(key) {
            favoriteRouteKeys.removeAll { $0 == key }
            return false
        }
        var updated = favoriteRouteKeys
        updated.insert(key, at: 0)
        favoriteRouteKeys = Array(updated.prefix(Self.favoriteRouteLimit))
        return true
    }

    func isFavoriteBusRoute(from: String, to: String) -> Bool {
        favoriteBusRouteKeys.contains("\(from)|\(to)")
    }

    func toggleFavoriteBusNumber(_ number: String) {
        let number = Self.normalizedBusNumber(number)
        guard !number.isEmpty else { return }
        if favoriteBusNumbers.contains(number) {
            favoriteBusNumbers.removeAll { $0 == number }
        } else {
            favoriteBusNumbers.insert(number, at: 0)
        }
    }

    func replaceFavoriteBusNumbers(_ numbers: [String]) {
        favoriteBusNumbers = Self.normalizedBusNumbers(numbers)
    }

    func isFavoriteBusNumber(_ number: String) -> Bool {
        favoriteBusNumbers.contains(Self.normalizedBusNumber(number))
    }

    /// GO bus route number in one form: "019" → "19", "16a" → "16A". Mirrors the push
    /// server's `normalizeBusRoute`, so app stars and alert tags compare equal.
    nonisolated static func normalizedBusNumber(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let match = trimmed.wholeMatch(of: /0*(\d+)([A-Z]?)/) else { return trimmed }
        return String(match.1) + String(match.2)
    }

    nonisolated static func normalizedBusNumbers(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        return raw.map(normalizedBusNumber).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    func isFavoriteBusStop(_ code: String) -> Bool {
        favoriteBusStopCodes.contains(Self.favoriteBusStopKey(code))
    }

    func toggleFavoriteBusStop(_ code: String) {
        let normalized = Self.favoriteBusStopKey(code)
        if favoriteBusStopCodes.contains(normalized) {
            favoriteBusStopCodes.removeAll { $0 == normalized }
        } else {
            favoriteBusStopCodes.insert(normalized, at: 0)
        }
    }

    static let recentBusStopLimit = 8

    func recordRecentBusStop(_ code: String) {
        let key = Self.favoriteBusStopKey(code)
        guard !key.isEmpty else { return }
        recentBusStopCodes = Array(([key] + recentBusStopCodes.filter { $0 != key }).prefix(Self.recentBusStopLimit))
    }

    func clearRecentBusStops() {
        recentBusStopCodes = []
    }

    private static func favoriteBusStopKey(_ code: String) -> String {
        Int(code).map { String($0) } ?? code.uppercased()
    }

    /// Adds or removes a bus stop pair. Returns `true` when it is now a favourite.
    @discardableResult
    func toggleFavoriteBusRoute(from: String, to: String) -> Bool {
        let key = "\(from)|\(to)"
        if favoriteBusRouteKeys.contains(key) {
            favoriteBusRouteKeys.removeAll { $0 == key }
            return false
        }
        favoriteBusRouteKeys = Array(([key] + favoriteBusRouteKeys).prefix(Self.favoriteRouteLimit))
        return true
    }

    func isFavoritePlace(_ place: SearchPlace) -> Bool { favoritePlaces.contains { $0.id == place.id } }

    func toggleFavoritePlace(_ place: SearchPlace) {
        if isFavoritePlace(place) {
            favoritePlaces.removeAll { $0.id == place.id }
        } else {
            favoritePlaces = Array(([place] + favoritePlaces).prefix(12))
        }
    }

    func recordRecentPlace(_ place: SearchPlace) {
        recentPlaces = Array(([place] + recentPlaces.filter { $0.id != place.id }).prefix(8))
    }

    func recordShellRecentSearch(_ item: ShellRecentSearch, limit: Int = 12) {
        // Also keep legacy recentRouteKeys in sync for widgets and departures
        recordRecentRouteKey("\(item.fromCode)|\(item.toCode)")

        var current = shellRecentSearches
        current.removeAll {
            $0.id == item.id || ($0.fromCode == item.fromCode && $0.toCode == item.toCode && $0.routeCode == item.routeCode)
        }
        current.insert(item, at: 0)
        if current.count > limit {
            current = Array(current.prefix(limit))
        }
        shellRecentSearches = current
    }

    func removeShellRecentSearch(_ item: ShellRecentSearch) {
        shellRecentSearches.removeAll { $0.id == item.id }
        // The Search sheet falls back to these keys when structured history is empty.
        // Remove the matching fallback as well so deleted searches cannot reappear.
        let routeKey = "\(item.fromCode)|\(item.toCode)"
        recentRouteKeys.removeAll { $0 == routeKey }
    }

    func removeShellRecentSearch(id: String) {
        guard let item = shellRecentSearches.first(where: { $0.id == id }) else { return }
        removeShellRecentSearch(item)
    }

    func removeShellRecentSearch(atOffsets offsets: IndexSet) {
        let items = offsets.compactMap { shellRecentSearches.indices.contains($0) ? shellRecentSearches[$0] : nil }
        for item in items { removeShellRecentSearch(item) }
    }

    func clearShellRecentSearches() {
        recentRouteKeys = []
        shellRecentSearches = []
        recentPlaces = []
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
    }

    // MARK: - Favourite lines & stations

    func isFavoriteLine(_ code: String) -> Bool {
        favoriteLineCodes.contains(GOLine.normalizedCode(code))
    }

    func toggleFavoriteLine(_ code: String) {
        let norm = GOLine.normalizedCode(code)
        guard !norm.isEmpty else { return }
        if let index = favoriteLineCodes.firstIndex(of: norm) {
            favoriteLineCodes.remove(at: index)
        } else {
            favoriteLineCodes.append(norm)
        }
    }

    func isFavoriteStation(_ code: String) -> Bool {
        favoriteStationCodes.contains(code.uppercased())
    }

    func toggleFavoriteStation(_ code: String) {
        let norm = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !norm.isEmpty else { return }
        if let index = favoriteStationCodes.firstIndex(of: norm) {
            favoriteStationCodes.remove(at: index)
        } else {
            favoriteStationCodes.append(norm)
        }
    }

    // MARK: - Favourite-alert notification bookkeeping

    /// True once a favourite-alert notification with this fingerprint has been delivered.
    func hasNotifiedFavouriteAlert(_ fingerprint: String) -> Bool {
        notifiedFavouriteAlertIDs.contains(fingerprint)
    }

    /// Records a delivered favourite-alert fingerprint (FIFO-capped to avoid unbounded growth).
    func markFavouriteAlertNotified(_ fingerprint: String, limit: Int = 200) {
        guard !notifiedFavouriteAlertIDs.contains(fingerprint) else { return }
        notifiedFavouriteAlertIDs.append(fingerprint)
        if notifiedFavouriteAlertIDs.count > limit {
            notifiedFavouriteAlertIDs = Array(notifiedFavouriteAlertIDs.suffix(limit))
        }
    }

    /// Prunes delivered fingerprints that are no longer in the active alert feed, so a
    /// resolved-then-recurring alert can notify again.
    func retainNotifiedFavouriteAlerts(_ activeFingerprints: Set<String>) {
        let retained = notifiedFavouriteAlertIDs.filter { activeFingerprints.contains($0) }
        if retained.count != notifiedFavouriteAlertIDs.count {
            notifiedFavouriteAlertIDs = retained
        }
    }

    /// Skips onboarding and other first-launch flows when `Go Transit-TrackerUITests` launches the app.
    func prepareForUITesting() {
        hasCompletedOnboarding = true
    }

    /// DEBUG: send the user back through welcome → feature highlights → favourites →
    /// permissions → finish. Clears onboarding-owned state (favourites, chosen route,
    /// notified-alert bookkeeping) so the whole flow can be re-tested from scratch.
    ///
    /// NOTE: this canNOT reset the *system* location / notification permission prompts —
    /// iOS only lets the user do that (Settings → GO transit watch, or delete + reinstall).
    /// On Simulator run `xcrun simctl privacy <device> reset all <bundle-id>` to re-arm them.
    func resetOnboardingForDebug() {
        hasCompletedOnboarding = false
        hasChosenShellHomeRoute = false
        favoriteLineCodes = []
        favoriteStationCodes = []
        notifiedFavouriteAlertIDs = []
        lastFromStopCode = nil
        lastToStopCode = nil
        UserDefaults.standard.removeObject(forKey: Self.routesSpotlightSeenKey)
    }

    /// Closest-first station sorting stays opt-in from Settings.
    func enableLocationBasedSuggestions() {
        allowAutoSwitchFromStation = true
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

    func body(content: Content) -> some View {
        content.preferredColorScheme(settings.appearance.preferredColorScheme)
    }
}

extension View {
    func appPreferredColorScheme() -> some View {
        modifier(AppPreferredColorSchemeModifier())
    }
}

/// A place or GO stop saved from Search. Here because the widget builds this file too.
nonisolated struct SearchPlace: Codable, Hashable, Identifiable, Sendable {
    let name: String
    let address: String
    let latitude: Double
    let longitude: Double
    /// Set when this is a GO stop rather than an address.
    var stopCode: String? = nil

    var id: String { stopCode.map { "stop|\($0)" } ?? "\(name)|\(latitude)|\(longitude)" }
}
