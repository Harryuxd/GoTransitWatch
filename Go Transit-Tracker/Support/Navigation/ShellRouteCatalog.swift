import Foundation
import Combine
import os

//
//  ShellRouteCatalog.swift
//  Go Transit-Tracker
//
//  Searchable directory of GO *routes* — bus routes (numeric, e.g. 40 Hamilton /
//  Toronto Express) from Metrolinx `Schedule/Line/All`, merged with the seven
//  train lines from `GOLine.all`. Powers the "Add Route" flow where
//  the rider enters a bus/line number first, then picks From/To along that route.
//
//  Bus route directions come from the API's `Variant` list and are what
//  `RouteStopsProvider` queries (`Schedule/Line/{date}/{code}/{direction}`) to
//  resolve the ordered stops. Train lines don't need the API — the corridor is
//  already known from `GOStation.stations(forLine:)`.
//
//  App-only (bus route logic never touches the train-only widget target).
//

/// One direction/variant of a bus route (maps to a `Schedule/Line` query).
nonisolated struct ShellRouteDirection: Codable, Hashable, Sendable {
    /// Line code to query (usually the same as the route code).
    let lineCode: String
    /// Metrolinx direction token (e.g. "E", "W", "N", "S").
    let direction: String
    /// Headsign / destination for the variant (e.g. "Towards Aldershot GO").
    let display: String

    var directionName: String {
        if !display.isEmpty {
            return display
        }
        return cardinalDirection
    }

    var cardinalDirection: String {
        switch direction.uppercased() {
        case "E": return String(localized: "Eastbound")
        case "W": return String(localized: "Westbound")
        case "N": return String(localized: "Northbound")
        case "S": return String(localized: "Southbound")
        default:  return direction.isEmpty ? String(localized: "Direction") : direction
        }
    }
}

/// A single searchable route (bus route or train line).
nonisolated struct ShellRouteEntry: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case bus, train }

    let code: String
    let name: String
    let kind: Kind
    /// Direction variants (buses). Empty for trains (corridor comes from `GOStation`).
    let directions: [ShellRouteDirection]

    var id: String { "\(kind == .bus ? "B" : "T")-\(code)" }

    /// e.g. "40 · Hamilton / Toronto Express" (bus) or "Lakeshore West" (train).
    var displayTitle: String {
        kind == .bus ? "\(code) · \(name)" : name
    }

    /// Clean title for menus and pickers where an icon/badge already provides the route code.
    var menuTitle: String {
        if kind == .train {
            return name
        }
        var clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix(code) {
            clean = String(clean.dropFirst(code.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.hasPrefix("-") || clean.hasPrefix("·") || clean.hasPrefix(":") {
                clean = String(clean.dropFirst(1)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return clean.isEmpty ? name : clean
    }

    var subtitle: String {
        kind == .bus ? String(localized: "Bus route") : String(localized: "Train line")
    }

    var systemImage: String {
        kind == .bus ? "bus.fill" : "tram.fill"
    }
}

/// Observable catalog of every GO route. Safe to read from app UI; refresh runs off-main.
final class ShellRouteCatalog: ObservableObject, @unchecked Sendable {
    nonisolated static let shared = ShellRouteCatalog()

    static let didUpdateNotification = Notification.Name("go.routeCatalogDidUpdate")

    private static let cacheTTL: TimeInterval = 24 * 60 * 60

    private struct State: Sendable {
        var trainEntries: [ShellRouteEntry]
        var busEntries: [ShellRouteEntry]
        var busRefreshedAt: Date?
        var isRefreshing: Bool
    }

    private let state: OSAllocatedUnfairLock<State>

    nonisolated private struct CachePayload: Codable {
        let savedAt: Date
        let entries: [ShellRouteEntry]
    }

    nonisolated private init() {
        let cached = Self.loadCache()
        let seededTrains = GOLine.all.map { line in
            ShellRouteEntry(
                code: line.code,
                name: line.name,
                kind: .train,
                directions: []
            )
        }
        state = OSAllocatedUnfairLock(
            initialState: State(
                trainEntries: seededTrains,
                busEntries: cached?.entries ?? [],
                busRefreshedAt: cached?.savedAt,
                isRefreshing: false
            )
        )
    }

    /// Trains first (stable ordering), then bus routes by numeric/lexical code.
    nonisolated var entries: [ShellRouteEntry] {
        state.withLock { $0.trainEntries + $0.busEntries }
    }

    nonisolated var trainLines: [ShellRouteEntry] {
        state.withLock { $0.trainEntries }
    }

    nonisolated var busRoutes: [ShellRouteEntry] {
        state.withLock { $0.busEntries }
    }

    nonisolated var isEmpty: Bool {
        state.withLock { $0.trainEntries.isEmpty && $0.busEntries.isEmpty }
    }

    nonisolated var busRefreshedAt: Date? { state.withLock { $0.busRefreshedAt } }

    nonisolated func entry(forID id: String) -> ShellRouteEntry? {
        entries.first { $0.id == id }
    }

    nonisolated func entry(forCode code: String, kind: ShellRouteEntry.Kind? = nil) -> ShellRouteEntry? {
        state.withLock { s in
            if let kind {
                let pool = kind == .train ? s.trainEntries : s.busEntries
                return pool.first { $0.code.caseInsensitiveCompare(code) == .orderedSame }
            }
            return s.trainEntries.first { $0.code.caseInsensitiveCompare(code) == .orderedSame }
                ?? s.busEntries.first { $0.code.caseInsensitiveCompare(code) == .orderedSame }
        }
    }

    // MARK: - Refresh

    func refreshIfNeeded(force: Bool = false) async {
        // Train lines are static — always ensure they're seeded (cheap, offline-safe).
        await seedTrainsIfNeeded()

        let refreshedAt = busRefreshedAt
        let count = state.withLock { $0.busEntries.count }
        if !force,
           let refreshedAt,
           Date().timeIntervalSince(refreshedAt) < Self.cacheTTL,
           count > 0 {
            return
        }
        await refreshBuses()
    }

    /// Populate the seven train lines from `GOLine.all` (read on the main actor).
    private func seedTrainsIfNeeded() async {
        let alreadySeeded = state.withLock { !$0.trainEntries.isEmpty }
        guard !alreadySeeded else { return }

        let trains: [ShellRouteEntry] = await MainActor.run {
            GOLine.all.map { line in
                ShellRouteEntry(
                    code: line.code,
                    name: line.name,
                    kind: .train,
                    directions: []
                )
            }
        }
        state.withLock { $0.trainEntries = trains }
    }

    private func refreshBuses() async {
        let shouldRefresh = state.withLock { current -> Bool in
            if current.isRefreshing { return false }
            current.isRefreshing = true
            return true
        }
        guard shouldRefresh else { return }
        defer { state.withLock { $0.isRefreshing = false } }

        // Fetch + extract entirely on the main actor: `GOTransitService` and the
        // response's model helpers are main-actor isolated under the app target's
        // default isolation, so nothing non-Sendable crosses an actor boundary.
        guard let entries = await Self.loadBusEntriesOnMain(date: Self.apiDateString()),
              !entries.isEmpty else {
            return
        }

        var seen = Set<String>()
        let deduped = entries.filter { seen.insert($0.code).inserted }

        let savedAt = Date()
        state.withLock {
            $0.busEntries = deduped
            $0.busRefreshedAt = savedAt
        }
        Self.saveCache(entries: deduped, savedAt: savedAt)
        await MainActor.run { self.objectWillChange.send() }
        NotificationCenter.default.post(name: Self.didUpdateNotification, object: nil)
    }

    @MainActor
    private static func loadBusEntriesOnMain(date: String) async -> [ShellRouteEntry]? {
        do {
            let response = try await GOTransitService.shared.getAllLinesForDate(date: date)
            return response.busRoutes.map { summary in
                // Build clean unique directions with intuitive destination endpoints (e.g. "Towards Aldershot GO").
                var directions: [ShellRouteDirection] = []
                var seen = Set<String>()

                for variant in summary.variants {
                    let dirKey = variant.direction.uppercased()
                    guard !dirKey.isEmpty, seen.insert(dirKey).inserted else { continue }
                    let destination = variant.display.isEmpty
                        ? destinationName(forRouteCode: summary.code, direction: variant.direction, routeName: summary.name)
                        : variant.display

                    directions.append(
                        ShellRouteDirection(
                            lineCode: summary.code,
                            direction: variant.direction,
                            display: destination
                        )
                    )
                }

                // If no variants were parsed from the API response, provide fallback cardinal directions
                if directions.isEmpty {
                    directions = [
                        ShellRouteDirection(
                            lineCode: summary.code,
                            direction: "E",
                            display: destinationName(forRouteCode: summary.code, direction: "E", routeName: summary.name)
                        ),
                        ShellRouteDirection(
                            lineCode: summary.code,
                            direction: "W",
                            display: destinationName(forRouteCode: summary.code, direction: "W", routeName: summary.name)
                        )
                    ]
                }

                return ShellRouteEntry(
                    code: summary.code,
                    name: summary.name,
                    kind: .bus,
                    directions: directions
                )
            }
        } catch {
            #if DEBUG
            print("[ShellRouteCatalog] bus refresh failed: \(error.localizedDescription)")
            #endif
            return nil
        }
    }

    /// Resolves human-friendly destination (e.g. "Towards Aldershot GO") for riders who are directionally challenged.
    nonisolated static func destinationName(forRouteCode code: String, direction: String, routeName: String) -> String {
        let dir = direction.uppercased()
        switch (code, dir) {
        case ("11", "E"): return "Towards Aldershot GO"
        case ("11", "W"): return "Towards Brock University"
        case ("12", "E"): return "Towards Burlington / Dundas St"
        case ("12", "W"): return "Towards Niagara Falls"
        case ("15", "E"): return "Towards Aldershot GO"
        case ("15", "W"): return "Towards Brantford"
        case ("16", "E"): return "Towards Union Station"
        case ("16", "W"): return "Towards Hamilton GO Centre"
        case ("17", "N"): return "Towards University of Waterloo"
        case ("17", "S"): return "Towards Hamilton GO Centre"
        case ("18", "E"): return "Towards Union Station"
        case ("18", "W"): return "Towards Hamilton / West Harbour"
        case ("19", "E"): return "Towards North York / Finch"
        case ("19", "W"): return "Towards Mississauga / Square One"
        case ("21", "E"): return "Towards Union Station"
        case ("21", "W"): return "Towards Milton"
        case ("22", "N"): return "Towards Milton"
        case ("22", "S"): return "Towards Oakville"
        case ("25", "E"): return "Towards Square One / Mississauga"
        case ("25", "W"): return "Towards University of Waterloo"
        case ("27", "E"): return "Towards North York / Finch"
        case ("27", "W"): return "Towards Milton"
        case ("29", "E"): return "Towards Square One"
        case ("29", "W"): return "Towards Guelph"
        case ("30", "E"): return "Towards Bramalea GO"
        case ("30", "W"): return "Towards Kitchener"
        case ("31", "E"): return "Towards Union Station"
        case ("31", "W"): return "Towards Guelph"
        case ("32", "E"): return "Towards York Mills"
        case ("32", "W"): return "Towards Trinity Common"
        case ("33", "E"): return "Towards York Mills"
        case ("33", "W"): return "Towards Guelph"
        case ("36", "E"): return "Towards York Mills"
        case ("36", "W"): return "Towards Brampton"
        case ("37", "N"): return "Towards Orangeville"
        case ("37", "S"): return "Towards Brampton"
        case ("38", "N"): return "Towards Bolton"
        case ("38", "S"): return "Towards Malton"
        case ("40", "E"): return "Towards Richmond Hill Centre"
        case ("40", "W"): return "Towards Hamilton GO Centre"
        case ("41", "E"): return "Towards Pickering"
        case ("41", "W"): return "Towards Hamilton GO Centre"
        case ("43", "E"): return "Towards Mount Pleasant"
        case ("43", "W"): return "Towards McMaster University"
        case ("47", "E"): return "Towards Hwy 407 Bus Terminal"
        case ("47", "W"): return "Towards Hamilton GO Centre"
        case ("48", "E"): return "Towards Hwy 407 Bus Terminal"
        case ("48", "W"): return "Towards Guelph"
        case ("52", "E"): return "Towards Oshawa"
        case ("52", "W"): return "Towards Hwy 407 Bus Terminal"
        case ("56", "E"): return "Towards Oshawa"
        case ("56", "W"): return "Towards Oakville"
        case ("61", "N"): return "Towards Richmond Hill"
        case ("61", "S"): return "Towards Union Station"
        case ("65", "N"): return "Towards East Gwillimbury / Newmarket"
        case ("65", "S"): return "Towards Union Station"
        case ("67", "N"): return "Towards Keswick"
        case ("67", "S"): return "Towards Finch"
        case ("68", "N"): return "Towards Barrie"
        case ("68", "S"): return "Towards Newmarket"
        case ("70", "N"): return "Towards Uxbridge"
        case ("70", "S"): return "Towards Mount Joy"
        case ("71", "N"): return "Towards Stouffville / Uxbridge"
        case ("71", "S"): return "Towards Union Station"
        case ("88", "N"): return "Towards Peterborough"
        case ("88", "S"): return "Towards Oshawa"
        case ("90", "E"): return "Towards Oshawa / Newcastle"
        case ("90", "W"): return "Towards Union Station"
        case ("92", "E"): return "Towards Oshawa"
        case ("92", "W"): return "Towards Yorkdale"
        case ("94", "E"): return "Towards Pickering"
        case ("94", "W"): return "Towards Square One"
        case ("96", "E"): return "Towards Oshawa"
        case ("96", "W"): return "Towards Finch"
        default:
            break
        }

        let parts = routeName.components(separatedBy: " / ").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count >= 2 {
            return (dir == "E" || dir == "N") ? "Towards \(parts[1])" : "Towards \(parts[0])"
        } else if let first = parts.first, !first.isEmpty {
            return "Towards \(first)"
        }

        switch dir {
        case "E": return "Eastbound"
        case "W": return "Westbound"
        case "N": return "Northbound"
        case "S": return "Southbound"
        default:  return "Towards Destination"
        }
    }

    // MARK: - Search

    /// Ranked search across bus routes + train lines. Runs synchronously on the
    /// caller's queue — invoke off the main actor for large result sets.
    nonisolated func search(query rawQuery: String, limit: Int = 40, kind: ShellRouteEntry.Kind? = nil) -> [ShellRouteEntry] {
        let all = kind.map { wanted in entries.filter { $0.kind == wanted } } ?? entries
        let query = SearchText.normalized(rawQuery)

        guard !query.isEmpty else {
            // Empty query: trains first, then bus routes ordered by number.
            let trains = all.filter { $0.kind == .train }
            let buses = all.filter { $0.kind == .bus }
                .sorted { $0.code.localizedStandardCompare($1.code) == .orderedAscending }
            return Array((trains + buses).prefix(limit))
        }

        struct Scored { let entry: ShellRouteEntry; let score: Int }
        let scored: [Scored] = all.compactMap { entry in
            guard let score = Self.matchScore(entry: entry, query: query) else { return nil }
            return Scored(entry: entry, score: score)
        }
        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.entry.code.localizedStandardCompare(rhs.entry.code) == .orderedAscending
            }
            .prefix(limit)
            .map(\.entry)
    }

    /// Higher = better. Exact code match wins, then code prefix, then name matches.
    private nonisolated static func matchScore(entry: ShellRouteEntry, query: String) -> Int? {
        let code = SearchText.normalized(entry.code)
        let name = SearchText.normalized(entry.name)
        if code == query { return 1000 }
        if code.hasPrefix(query) { return 700 }
        if name.hasPrefix(query) { return 500 }
        if name.contains(" " + query) { return 300 }
        if name.contains(query) { return 150 }
        if code.contains(query) { return 120 }
        return nil
    }

    // MARK: - Helpers

    nonisolated static func apiDateString(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd"
        return formatter.string(from: date)
    }

    // MARK: - Cache

    private nonisolated static func loadCache() -> CachePayload? {
        guard let data = SharedDefaults.userDefaults().data(forKey: SharedDefaults.routeCatalogCacheKey),
              let payload = try? JSONDecoder().decode(CachePayload.self, from: data),
              !payload.entries.isEmpty else {
            return nil
        }
        return payload
    }

    private nonisolated static func saveCache(entries: [ShellRouteEntry], savedAt: Date) {
        let payload = CachePayload(savedAt: savedAt, entries: entries)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        SharedDefaults.userDefaults().set(data, forKey: SharedDefaults.routeCatalogCacheKey)
    }
}
