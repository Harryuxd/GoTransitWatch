import Foundation
import Combine
import os

//
//  GOStopSearchCatalog.swift
//  Go Transit-Tracker
//
//  Searchable directory of ALL GO stops (Metrolinx `/Stop/All`) — the 48 Train &
//  Bus Stations, 24 Train Stations, 20 Bus Terminals, 27 Park & Ride lots, and the
//  ~779 individual bus stops. Unlike `StationCatalog` (rail-only, drives the map +
//  train pickers), this catalog powers the From/To *search* so riders can pick bus
//  terminals like Square One that aren't train stations.
//
//  `/Stop/All` gives `LocationCode`, `LocationName`, `LocationType` only — no
//  coordinates — so endpoints selected from here may be coord-less (callers must
//  guard map/GPS features accordingly).
//

/// A single searchable GO stop (rail station, bus terminal, or street bus stop).
nonisolated struct GOStopEntry: Codable, Identifiable, Hashable, Sendable {
    let code: String
    let name: String
    let type: String

    var id: String { code }

    enum Kind: Sendable {
        case trainStation
        case trainAndBusStation
        case busTerminal
        case busStop
        case parkAndRide

        var isRail: Bool { self == .trainStation || self == .trainAndBusStation }
        var servesBus: Bool { self != .trainStation }

        /// SF Symbol matching the stop kind for suggestion rows.
        var systemImage: String {
            switch self {
            case .trainStation: return "tram.fill"
            case .trainAndBusStation: return "arrow.triangle.swap"
            case .busTerminal: return "bus.fill"
            case .parkAndRide: return "parkingsign.circle"
            case .busStop: return "bus"
            }
        }

        /// Human label for the suggestion subtitle.
        var label: String {
            switch self {
            case .trainStation: return String(localized: "Train station")
            case .trainAndBusStation: return String(localized: "Train & bus station")
            case .busTerminal: return String(localized: "Bus terminal")
            case .busStop: return String(localized: "Bus stop")
            case .parkAndRide: return String(localized: "Park & Ride")
            }
        }

        /// Rank tier for search sorting: hubs & rail stations rank highest.
        var tier: Int {
            switch self {
            case .trainAndBusStation: return 5
            case .trainStation: return 4
            case .busTerminal: return 3
            case .parkAndRide: return 2
            case .busStop: return 1
            }
        }
    }

    var kind: Kind {
        let t = type.lowercased()
        if t.contains("train") && t.contains("bus") { return .trainAndBusStation }
        if t.contains("train") { return .trainStation }
        if t.contains("terminal") { return .busTerminal }
        if t.contains("park") { return .parkAndRide }
        return .busStop
    }

    /// Hubs (stations + terminals + Park & Ride) rank above the many street stops.
    var isHub: Bool { kind != .busStop }
}

/// Observable catalog of every GO stop. Safe to read from app UI; refresh runs off-main.
final class GOStopSearchCatalog: ObservableObject, @unchecked Sendable {
    nonisolated static let shared = GOStopSearchCatalog()

    static let didUpdateNotification = Notification.Name("go.stopSearchCatalogDidUpdate")

    private static let cacheTTL: TimeInterval = 24 * 60 * 60

    private struct State: Sendable {
        var entries: [GOStopEntry]
        var byCode: [String: GOStopEntry]
        var lastRefreshedAt: Date?
        var isRefreshing: Bool
        var refreshWaiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state: OSAllocatedUnfairLock<State>
    private let bundledByCode: [String: GOStopEntry]

    nonisolated private struct CachePayload: Codable {
        let savedAt: Date
        let entries: [GOStopEntry]
    }

    nonisolated private init() {
        let cached = Self.loadCache()
        let bundled = Self.loadBundledEntries()
        bundledByCode = Self.index(bundled)
        let cachedEntries = (cached?.entries ?? []).filter(Self.hasUsableName)
        var combined = Dictionary(bundled.map { ($0.code, $0) }, uniquingKeysWith: { _, newest in newest })
        for entry in cachedEntries { combined[entry.code] = entry }
        let entries = combined.values.sorted { $0.code < $1.code }
        state = OSAllocatedUnfairLock(
            initialState: State(
                entries: entries,
                byCode: Self.index(entries),
                lastRefreshedAt: cached?.savedAt,
                isRefreshing: false
            )
        )
    }

    nonisolated var entries: [GOStopEntry] { state.withLock { $0.entries } }
    nonisolated var isEmpty: Bool { state.withLock { $0.entries.isEmpty } }
    nonisolated var lastRefreshedAt: Date? { state.withLock { $0.lastRefreshedAt } }

    /// Resolve any stored corridor endpoint code to a `GOStation` — rail stations via
    /// the rail catalog (with real coords), else a coord-less transient from the bus
    /// stop catalog. App-only (kept off `GOStation` so the widget target, which is
    /// train-only and lacks this catalog, stays buildable).
    nonisolated func resolveStation(forCode code: String?) -> GOStation? {
        // Check the stop catalog first. Some bus terminals share a legacy/alias
        // code with a nearby rail station (e.g. a terminal physically attached to
        // a GO station) — `GOStation.canonicalStopCode` would otherwise silently
        // rewrite that bus-only code into the rail station, turning a bus corridor
        // search into a train search. Trust an explicit non-rail catalog entry
        // over the ambiguous rail-alias lookup.
        if let entry = entry(forCode: code), !entry.kind.isRail {
            return .transient(code: entry.code, name: entry.name, locationType: entry.type)
        }
        if let rail = GOStation.station(forStopCode: code) { return rail }
        guard let entry = entry(forCode: code) else { return nil }
        return .transient(code: entry.code, name: entry.name, locationType: entry.type)
    }

    /// Resolve a stop by code (rail or numeric bus) — used to rehydrate persisted endpoints.
    nonisolated func entry(forCode code: String?) -> GOStopEntry? {
        guard let suppliedCode = code, !suppliedCode.isEmpty else { return nil }
        let code = suppliedCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let numericCode = String(Int(code) ?? -1)
        let live = state.withLock {
            $0.byCode[code] ?? $0.byCode[code.uppercased()] ?? $0.byCode[numericCode]
        }
        if let live, Self.hasUsableName(live) { return live }
        return bundledByCode[code] ?? bundledByCode[code.uppercased()] ?? bundledByCode[numericCode]
    }

    // MARK: - Refresh

    func refreshIfNeeded(service: GOTransitService? = nil, force: Bool = false) async {
        let refreshedAt = lastRefreshedAt
        let count = state.withLock { $0.entries.count }
        if !force,
           let refreshedAt,
           Date().timeIntervalSince(refreshedAt) < Self.cacheTTL,
           count > 0 {
            return
        }
        await refresh(service: service)
    }

    func refresh(service: GOTransitService? = nil) async {
        let resolvedService: GOTransitService
        if let service {
            resolvedService = service
        } else {
            resolvedService = await MainActor.run { GOTransitService.shared }
        }

        let shouldRefresh = state.withLock { current -> Bool in
            if current.isRefreshing { return false }
            current.isRefreshing = true
            return true
        }
        guard shouldRefresh else {
            // Route stop resolution must await an existing directory load rather
            // than taking a snapshot of an empty/stale catalog.
            await withCheckedContinuation { continuation in
                let waiting = state.withLock { current in
                    guard current.isRefreshing else { return false }
                    current.refreshWaiters.append(continuation)
                    return true
                }
                if !waiting { continuation.resume() }
            }
            return
        }
        defer {
            let waiters = state.withLock { current in
                current.isRefreshing = false
                let waiters = current.refreshWaiters
                current.refreshWaiters = []
                return waiters
            }
            for waiter in waiters { waiter.resume() }
        }

        do {
            let response = try await resolvedService.getAllStops()
            let entries: [GOStopEntry] = (response.stops ?? []).compactMap { stop in
                guard let code = stop.serviceCode, !code.isEmpty else { return nil }
                let name = stop.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return nil }
                return GOStopEntry(code: code, name: name, type: stop.locationType ?? "")
            }
            guard !entries.isEmpty else {
                await MainActor.run {
                    DiagLog.app("Stop directory returned no stops", level: .error)
                }
                return
            }

            // De-dup by code, keep first (hub types come through with distinct codes).
            var seen = Set<String>()
            let deduped = entries.filter { seen.insert($0.code).inserted }

            let savedAt = Date()
            state.withLock {
                $0.entries = deduped
                $0.byCode = Self.index(deduped)
                $0.lastRefreshedAt = savedAt
            }
            Self.saveCache(entries: deduped, savedAt: savedAt)
            await MainActor.run {
                self.objectWillChange.send()
                DiagLog.app("Stop directory loaded", detail: ["stops": "\(deduped.count)"])
            }
            NotificationCenter.default.post(name: Self.didUpdateNotification, object: nil)
        } catch {
            await MainActor.run {
                DiagLog.app("Stop directory load failed; using saved stop names", level: .error,
                            detail: ["reason": error.localizedDescription])
            }
        }
    }

    // MARK: - Search

    /// Ranked, mode-filtered search. Runs synchronously on the caller's queue —
    /// invoke off the main actor (e.g. `Task.detached`) for large result sets.
    nonisolated func search(query rawQuery: String, mode: RouteServiceMode, limit: Int = 40,
                            accepts: (GOStopEntry) -> Bool = { _ in true }) -> [GOStopEntry] {
        let all = entries
        let pool = all.filter { modeAllows($0, mode: mode) && accepts($0) }
        let query = SearchText.normalized(rawQuery)

        guard !query.isEmpty else {
            // Empty query: hubs first (highest tier), shorter codes (rail codes e.g. "UN", "BE") first, alphabetical.
            let sorted = pool.sorted { lhs, rhs in
                if lhs.kind.tier != rhs.kind.tier { return lhs.kind.tier > rhs.kind.tier }
                if lhs.code.count != rhs.code.count { return lhs.code.count < rhs.code.count }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            var seen = Set<String>()
            var deduped: [GOStopEntry] = []
            for entry in sorted {
                let key = Self.dedupeKey(for: entry)
                if seen.insert(key).inserted {
                    deduped.append(entry)
                    if deduped.count >= limit { break }
                }
            }
            return deduped
        }

        struct Scored { let entry: GOStopEntry; let score: Int }
        let scored: [Scored] = pool.compactMap { entry in
            let name = SearchText.normalized(entry.name)
            guard let score = Self.matchScore(name: name, query: query, isHub: entry.isHub) else {
                return nil
            }
            return Scored(entry: entry, score: score)
        }
        let sorted = scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.entry.kind.tier != rhs.entry.kind.tier { return lhs.entry.kind.tier > rhs.entry.kind.tier }
            if lhs.entry.code.count != rhs.entry.code.count { return lhs.entry.code.count < rhs.entry.code.count }
            return lhs.entry.name.localizedCaseInsensitiveCompare(rhs.entry.name) == .orderedAscending
        }

        var seen = Set<String>()
        var deduped: [GOStopEntry] = []
        for item in sorted {
            let key = Self.dedupeKey(for: item.entry)
            if seen.insert(key).inserted {
                deduped.append(item.entry)
                if deduped.count >= limit { break }
            }
        }
        return deduped
    }

    private nonisolated static func dedupeKey(for entry: GOStopEntry) -> String {
        entry.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private nonisolated func modeAllows(_ entry: GOStopEntry, mode: RouteServiceMode) -> Bool {
        switch mode {
        case .trains: return entry.kind.isRail
        case .buses:  return entry.kind.servesBus
        case .both:   return true
        }
    }

    /// Higher = better. `nil` = no match. Prefix > word-prefix > contains; hubs boosted.
    private nonisolated static func matchScore(name: String, query: String, isHub: Bool) -> Int? {
        let hubBoost = isHub ? 100 : 0
        if name == query { return 1000 + hubBoost }
        if name.hasPrefix(query) { return 500 + hubBoost }
        // Word-boundary prefix (e.g. "square" matches "… Square One").
        if name.contains(" " + query) {
            return 300 + hubBoost
        }
        if name.contains(query) { return 100 + hubBoost }
        return nil
    }

    // MARK: - Cache

    nonisolated static func hasUsableName(_ entry: GOStopEntry) -> Bool {
        entry.name.contains(where: \.isLetter)
    }

    private nonisolated static func loadBundledEntries() -> [GOStopEntry] {
        struct Directory: Decodable, Sendable { let entries: [GOStopEntry] }
        guard let url = Bundle.main.url(forResource: "go-stop-directory", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let directory = try? JSONDecoder().decode(Directory.self, from: data) else { return [] }
        return directory.entries.filter(hasUsableName)
    }

    private nonisolated static func index(_ entries: [GOStopEntry]) -> [String: GOStopEntry] {
        var map: [String: GOStopEntry] = [:]
        for entry in entries {
            map[entry.code] = entry
            map[entry.code.uppercased()] = entry
            if let n = Int(entry.code) { map[String(n)] = entry } // strip leading zeros
        }
        return map
    }

    private nonisolated static func loadCache() -> CachePayload? {
        guard let data = SharedDefaults.userDefaults().data(forKey: SharedDefaults.stopSearchCatalogCacheKey),
              let payload = try? JSONDecoder().decode(CachePayload.self, from: data),
              !payload.entries.isEmpty else {
            return nil
        }
        return payload
    }

    private nonisolated static func saveCache(entries: [GOStopEntry], savedAt: Date) {
        let payload = CachePayload(savedAt: savedAt, entries: entries)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        SharedDefaults.userDefaults().set(data, forKey: SharedDefaults.stopSearchCatalogCacheKey)
    }
}
