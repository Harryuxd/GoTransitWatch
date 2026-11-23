//
//  StationPerformanceService.swift
//  Go Transit-Tracker
//
//  Fetches and caches the public historical performance endpoints served by the
//  live-activity-server:
//    • /api/stations/history  — up to 30 days of OTP + Union platform history, from
//      data.gotrain.cc or our own Metrolinx feed records, never both (whole-trip and per-line metrics with Flighty-style distribution buckets).
//    • /api/stations          — 7-day Metrolinx station stop observations (live + rollups).
//
//  Both endpoints are public and unauthenticated. Snapshots are cached in-memory
//  and on disk (Caches directory) with a short TTL so the Trip Details Arrival
//  Forecast and the Station Details "Performance & Stats" tab stay cheap to render
//  and keep working briefly offline.
//

import Foundation

// MARK: - Wire models (mirror live-activity-server JSON)

/// Flighty-style delay distribution + headline metrics for a line or a single trip.
/// The bucket fields are decoded tolerantly: a cached server snapshot built before
/// these were added simply yields zeros. `earlyCount` and `cancelledTrips` are nil when
/// the source doesn't record them (our own records), and the app hides them.
nonisolated struct HistoryMetrics: Codable, Sendable, Equatable {
    var timedTrips: Int
    var cancelledTrips: Int?
    var withinFiveMinutes: Int
    var averageDelayMinutes: Double?
    var earlyCount: Int?
    var onTimeCount: Int
    var late5To15Count: Int
    var late15To30Count: Int
    var late30PlusCount: Int
    var averageOfLateMinutes: Double?

    init(timedTrips: Int, cancelledTrips: Int?, withinFiveMinutes: Int, averageDelayMinutes: Double?,
         earlyCount: Int?, onTimeCount: Int, late5To15Count: Int, late15To30Count: Int,
         late30PlusCount: Int, averageOfLateMinutes: Double?) {
        self.timedTrips = timedTrips
        self.cancelledTrips = cancelledTrips
        self.withinFiveMinutes = withinFiveMinutes
        self.averageDelayMinutes = averageDelayMinutes
        self.earlyCount = earlyCount
        self.onTimeCount = onTimeCount
        self.late5To15Count = late5To15Count
        self.late15To30Count = late15To30Count
        self.late30PlusCount = late30PlusCount
        self.averageOfLateMinutes = averageOfLateMinutes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        timedTrips = try c.decodeIfPresent(Int.self, forKey: .timedTrips) ?? 0
        cancelledTrips = try c.decodeIfPresent(Int.self, forKey: .cancelledTrips)
        withinFiveMinutes = try c.decodeIfPresent(Int.self, forKey: .withinFiveMinutes) ?? 0
        averageDelayMinutes = try c.decodeIfPresent(Double.self, forKey: .averageDelayMinutes)
        earlyCount = try c.decodeIfPresent(Int.self, forKey: .earlyCount)
        onTimeCount = try c.decodeIfPresent(Int.self, forKey: .onTimeCount) ?? 0
        late5To15Count = try c.decodeIfPresent(Int.self, forKey: .late5To15Count) ?? 0
        late15To30Count = try c.decodeIfPresent(Int.self, forKey: .late15To30Count) ?? 0
        late30PlusCount = try c.decodeIfPresent(Int.self, forKey: .late30PlusCount) ?? 0
        averageOfLateMinutes = try c.decodeIfPresent(Double.self, forKey: .averageOfLateMinutes)
    }

    /// Total observed service records (timed + cancelled, when cancellations are recorded).
    var observedRecords: Int { timedTrips + (cancelledTrips ?? 0) }

    /// Percentage of timed trips that ran more than 5 minutes late (0 when none timed).
    var latePercent: Double {
        guard timedTrips > 0 else { return 0 }
        let late = timedTrips - withinFiveMinutes
        return Double(late) / Double(timedTrips) * 100
    }

    /// Percentage within five minutes (the "on time" headline on the website cards).
    var withinFivePercent: Double {
        guard timedTrips > 0 else { return 0 }
        return Double(withinFiveMinutes) / Double(timedTrips) * 100
    }
}

nonisolated struct HistoricalLineMetrics: Codable, Sendable, Equatable {
    var lineCode: String
    // Server spreads `...metric()` flat next to `lineCode`; decode it tolerantly.
    var metrics: HistoryMetrics

    enum CodingKeys: String, CodingKey { case lineCode }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        lineCode = try container.decode(String.self, forKey: .lineCode)
        metrics = try HistoryMetrics(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(lineCode, forKey: .lineCode)
        try metrics.encode(to: encoder)
    }
}

nonisolated struct HistoricalUnionPlatform: Codable, Sendable, Equatable {
    var mostUsed: String
    var observations: Int
    var total: Int
}

/// Most-used Union departure platform per trip from the 30-day history, used as the
/// "· Scheduled" fallback before Union posts the real platform (~10–15 min out).
/// Metrolinx publishes no advance platforms for Union (Schedule/Trip `Track` is blank).
nonisolated struct UnionPlatformHistory: Sendable, Equatable {
    /// Minimum nights a trip used its top platform, and the share of observed nights.
    static let minimumObservations = 5
    static let minimumShare = 0.6

    struct Entry: Sendable, Equatable {
        let platform: String
        let observations: Int
        let total: Int
        var share: Double { total > 0 ? Double(observations) / Double(total) : 0 }
    }

    /// Keyed by `"LINE|TRIP|group"`, plus `"|TRIP|group"` for feeds without a line code.
    private(set) var entries: [String: Entry] = [:]

    init(snapshot: ExternalHistorySnapshot) {
        var byLine: [String: Entry] = [:]
        var byTrip: [String: [Entry]] = [:]
        for trip in snapshot.trips {
            guard trip.origin.localizedCaseInsensitiveContains("Union"),
                  let platform = trip.platform,
                  let normalized = TripService.normalizedPlatform(platform.mostUsed) else { continue }
            let entry = Entry(platform: normalized, observations: platform.observations, total: platform.total)
            guard entry.observations >= Self.minimumObservations, entry.share >= Self.minimumShare else { continue }
            let group = HistoricalScheduleGroup.classify(trip.schedule)
            guard group != .special else { continue }
            let tripKey = "|\(trip.normalizedTripNumber)|\(group.rawValue)"
            byLine[GOLine.normalizedCode(trip.lineCode) + tripKey] = entry
            byTrip[tripKey, default: []].append(entry)
        }
        // Trip-number-only key only when every line agrees (numbers are reused across lines).
        for (key, list) in byTrip where Set(list.map(\.platform)).count == 1 {
            byLine[key] = list[0]
        }
        entries = byLine
    }

    func prediction(tripNumber: String?, lineCode: String?, departDate: Date,
                    calendar: Calendar = .current) -> Entry? {
        guard let tripNumber else { return nil }
        let trip = StationPerformanceService.normalizeTrip(tripNumber)
        guard !trip.isEmpty else { return nil }
        let group: HistoricalScheduleGroup = calendar.isDateInWeekend(departDate) ? .weekends : .weekdays
        let tripKey = "|\(trip)|\(group.rawValue)"
        let line = GOLine.normalizedCode(lineCode)
        // With a known line, never borrow another line's trip that shares the number.
        return line.isEmpty ? entries[tripKey] : entries[line + tripKey]
    }
}

nonisolated enum HistoricalScheduleGroup: String, CaseIterable, Identifiable {
    case weekdays = "Weekdays"
    case weekends = "Weekends"
    case special = "Special"

    var id: String { rawValue }

    static func classify(_ schedule: String) -> Self {
        switch schedule.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "M-F": return .weekdays
        case "WKEND": return .weekends
        default: return .special
        }
    }

    /// The group a train departing at `date` belongs to. GO's service day turns over at 4 AM,
    /// so a 12:17 AM Saturday train is Friday's.
    static func forDeparture(_ date: Date) -> Self {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        return calendar.isDateInWeekend(date.addingTimeInterval(-4 * 3600)) ? .weekends : .weekdays
    }
}

nonisolated struct HistoricalTripMetrics: Codable, Sendable, Equatable {
    var lineCode: String
    var tripNumber: String
    var variant: String
    var schedule: String
    var start: String
    var end: String?
    var origin: String
    var destination: String
    var from: String?
    var to: String?
    var platform: HistoricalUnionPlatform?
    // Server spreads `...metric()` flat alongside the identity fields.
    var metrics: HistoryMetrics

    enum CodingKeys: String, CodingKey {
        case lineCode, tripNumber, variant, schedule, start, end, origin, destination, from, to, platform
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lineCode = try c.decode(String.self, forKey: .lineCode)
        tripNumber = try c.decode(String.self, forKey: .tripNumber)
        variant = try c.decodeIfPresent(String.self, forKey: .variant) ?? ""
        schedule = try c.decodeIfPresent(String.self, forKey: .schedule) ?? ""
        start = try c.decodeIfPresent(String.self, forKey: .start) ?? ""
        end = try c.decodeIfPresent(String.self, forKey: .end)
        origin = try c.decodeIfPresent(String.self, forKey: .origin) ?? ""
        destination = try c.decodeIfPresent(String.self, forKey: .destination) ?? ""
        from = try c.decodeIfPresent(String.self, forKey: .from)
        to = try c.decodeIfPresent(String.self, forKey: .to)
        platform = try c.decodeIfPresent(HistoricalUnionPlatform.self, forKey: .platform)
        metrics = try HistoryMetrics(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(lineCode, forKey: .lineCode)
        try c.encode(tripNumber, forKey: .tripNumber)
        try c.encode(variant, forKey: .variant)
        try c.encode(schedule, forKey: .schedule)
        try c.encode(start, forKey: .start)
        try c.encodeIfPresent(end, forKey: .end)
        try c.encode(origin, forKey: .origin)
        try c.encode(destination, forKey: .destination)
        try c.encodeIfPresent(from, forKey: .from)
        try c.encodeIfPresent(to, forKey: .to)
        try c.encodeIfPresent(platform, forKey: .platform)
        try metrics.encode(to: encoder)
    }

    /// Normalized trip number (strips a leading variant letter and leading zeros).
    var normalizedTripNumber: String { StationPerformanceService.normalizeTrip(tripNumber) }
}

nonisolated struct ExternalHistorySnapshot: Codable, Sendable, Equatable {
    var available: Bool
    var stale: Bool?
    var source: String?
    var importedAt: String?
    var performanceUpdatedAt: String?
    var from: String?
    var to: String?
    /// Days recorded; only our own records report it.
    var days: Int?
    var lines: [HistoricalLineMetrics]
    var trips: [HistoricalTripMetrics]

    /// This train's own figures for the kind of day it runs on. Many numbers run on weekdays
    /// and weekends with very different punctuality, so the other group is never used instead.
    func trip(number: String, lineCode: String?, departing date: Date) -> HistoricalTripMetrics? {
        let target = StationPerformanceService.normalizeTrip(number)
        let group = HistoricalScheduleGroup.forDeparture(date)
        let matches = trips.filter {
            $0.normalizedTripNumber == target && HistoricalScheduleGroup.classify($0.schedule) == group
        }
        let line = GOLine.normalizedCode(lineCode)
        let onLine = matches.filter { GOLine.normalizedCode($0.lineCode) == line }
        // Prefer the variant with the most observations.
        return (onLine.isEmpty ? matches : onLine).max { $0.metrics.observedRecords < $1.metrics.observedRecords }
    }

    /// Days covered when the figures come from our own Metrolinx feed records, else nil
    /// (30 days from data.gotrain.cc). Decides the credit and the period shown.
    var ownRecordedDays: Int? { source == "metrolinx-observations" ? days : nil }

    static let empty = ExternalHistorySnapshot(available: false, stale: nil, source: nil,
                                               importedAt: nil, performanceUpdatedAt: nil,
                                               from: nil, to: nil, lines: [], trips: [])

    /// Matches the server's snapshot lifetime.
    static let maxAge: TimeInterval = 30 * 86_400

    /// True for an available snapshot imported within the last 30 days.
    func isUsable(now: Date) -> Bool {
        guard available, let imported = Self.importDate(importedAt) else { return false }
        return now.timeIntervalSince(imported) <= Self.maxAge
    }

    /// What to show and keep after a fetch: an unavailable response doesn't replace a good
    /// copy under 30 days old (the publisher can refuse the server for weeks).
    static func resolved(fetched: ExternalHistorySnapshot, saved: ExternalHistorySnapshot?,
                         now: Date) -> ExternalHistorySnapshot {
        guard !fetched.available, var kept = saved, kept.isUsable(now: now) else { return fetched }
        kept.stale = true
        return kept
    }

    private static func importDate(_ text: String?) -> Date? {
        guard let text else { return nil }
        return (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }
}

// MARK: Station observation models

nonisolated struct StationLiveObservations: Codable, Sendable, Equatable {
    var trains: Int
    var delayed: Int
    var maxDelayMinutes: Int?
    var updatedAt: String?
}

nonisolated struct StationHistoryTotals: Codable, Sendable, Equatable {
    var observedTrips: Int
    var delayedTrips: Int
    var averageDelayMinutes: Double?
    var days: Int?
}

nonisolated struct StationDailyHistory: Codable, Sendable, Equatable, Identifiable {
    var day: String
    var observedTrips: Int
    var delayedTrips: Int
    var averageDelayMinutes: Double?

    var id: String { day }
}

nonisolated struct StationTodayCounts: Codable, Sendable, Equatable {
    var scheduled: Int?
    var scheduledSoFar: Int?
    var observed: Int
}

/// A single station row inside the `/api/stations` snapshot.
nonisolated struct StationObservationEntry: Codable, Sendable, Equatable {
    var code: String
    var name: String
    var lines: [String]
    var live: StationLiveObservations?
    var history: StationHistoryTotals?
    var historyDaily: [StationDailyHistory]?
    var today: StationTodayCounts?
}

nonisolated struct StationObservationSnapshot: Codable, Sendable, Equatable {
    var source: String?
    var updatedAt: String?
    var historyStartedAt: String?
    var stale: Bool?
    var stations: [StationObservationEntry]

    static let empty = StationObservationSnapshot(source: nil, updatedAt: nil, historyStartedAt: nil,
                                                  stale: nil, stations: [])

    func station(code: String) -> StationObservationEntry? {
        let target = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return stations.first { $0.code.uppercased() == target }
    }
}

// MARK: - Service

actor StationPerformanceService {
    static let shared = StationPerformanceService()

    /// GO rail corridors that data.gotrain.cc covers.
    static let railLineCodes: Set<String> = ["BR", "KI", "LE", "LW", "MI", "RH", "ST"]

    /// Public data.gotrain.cc base (used for attribution links, trailing slash kept).
    static let historyPublicBase = "https://data.gotrain.cc/"
    /// Community Grafana OTP dashboard referenced from the Performance & Stats tab.
    static let grafanaDashboardURL = "https://grafana.jeremy.click/public-dashboards/313d04bc852e4a3882457597261dcb48"

    private let stationTTL: TimeInterval = 10 * 60      // /api/stations
    private let historyTTL: TimeInterval = 30 * 60      // /api/stations/history
    private let session: URLSession

    private struct CacheEntry<Value> {
        let value: Value
        let storedAt: Date
    }

    private var historyCache: [String: CacheEntry<ExternalHistorySnapshot>] = [:]
    private var stationCache: [String: CacheEntry<StationObservationSnapshot>] = [:]
    private var inflightHistory: [String: Task<ExternalHistorySnapshot?, Never>] = [:]
    private var inflightStations: [String: Task<StationObservationSnapshot?, Never>] = [:]

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        return decoder
    }()

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: Public API

    /// 30-day history for every line/trip serving a station (`?code=`).
    func history(forStationCode code: String) async -> ExternalHistorySnapshot? {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalized.isEmpty else { return nil }
        return await fetchHistory(cacheKey: "code:\(normalized)",
                                  query: [URLQueryItem(name: "code", value: normalized)])
    }

    /// 30-day history for a single train number, optionally narrowed to a line.
    /// Returns the snapshot filtered server-side to the matching trip(s).
    func history(forTripNumber tripNumber: String, lineCode: String? = nil) async -> ExternalHistorySnapshot? {
        let trip = Self.normalizeTrip(tripNumber)
        guard !trip.isEmpty else { return nil }
        let line = lineCode?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let key = "trip:\(trip)|\(line ?? "")"
        let query = [URLQueryItem(name: "trip", value: trip)]
        let snapshot = await fetchHistory(cacheKey: key, query: query)
        guard let snapshot, let line, !line.isEmpty else { return snapshot }
        // Prefer the trip variant matching the requested line when several share a number.
        let lineTrips = snapshot.trips.filter { $0.lineCode.uppercased() == line }
        guard !lineTrips.isEmpty else { return snapshot }
        var filtered = snapshot
        filtered.trips = lineTrips
        return filtered
    }

    /// 7-day station stop observations (`/api/stations?code=`).
    func stationObservations(forStationCode code: String) async -> StationObservationSnapshot? {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalized.isEmpty else { return nil }
        return await fetchStations(cacheKey: normalized,
                                   query: [URLQueryItem(name: "code", value: normalized)])
    }

    // MARK: History fetch

    private func fetchHistory(cacheKey: String, query: [URLQueryItem]) async -> ExternalHistorySnapshot? {
        if let entry = historyCache[cacheKey], Date().timeIntervalSince(entry.storedAt) < historyTTL {
            return entry.value
        }
        if let existing = inflightHistory[cacheKey] { return await existing.value }

        // This version credits whichever source answers, so it may receive our own records.
        let query = query + [URLQueryItem(name: "own", value: "1")]
        let task = Task<ExternalHistorySnapshot?, Never> { [weak self] in
            guard let self else { return nil }
            return await self.loadHistory(cacheKey: cacheKey, query: query)
        }
        inflightHistory[cacheKey] = task
        let result = await task.value
        inflightHistory[cacheKey] = nil
        return result
    }

    private func loadHistory(cacheKey: String, query: [URLQueryItem]) async -> ExternalHistorySnapshot? {
        guard let url = Self.makeURL(path: "api/stations/history", query: query) else {
            return diskHistory(cacheKey)
        }
        do {
            let (data, response) = try await session.data(for: Self.request(url))
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return cachedHistoryFallback(cacheKey)
            }
            let fetched = try decoder.decode(ExternalHistorySnapshot.self, from: data)
            let saved: ExternalHistorySnapshot? = fetched.available ? nil : readDisk(name: Self.historyDiskName(cacheKey))
            let snapshot = ExternalHistorySnapshot.resolved(fetched: fetched, saved: saved, now: Date())
            historyCache[cacheKey] = CacheEntry(value: snapshot, storedAt: Date())
            writeDisk(snapshot, name: Self.historyDiskName(cacheKey))
            return snapshot
        } catch {
            return cachedHistoryFallback(cacheKey)
        }
    }

    private func cachedHistoryFallback(_ cacheKey: String) -> ExternalHistorySnapshot? {
        if let entry = historyCache[cacheKey] { return entry.value }
        return diskHistory(cacheKey)
    }

    private func diskHistory(_ cacheKey: String) -> ExternalHistorySnapshot? {
        guard let snapshot: ExternalHistorySnapshot = readDisk(name: Self.historyDiskName(cacheKey)) else { return nil }
        historyCache[cacheKey] = CacheEntry(value: snapshot, storedAt: .distantPast)
        return snapshot
    }

    // MARK: Station fetch

    private func fetchStations(cacheKey: String, query: [URLQueryItem]) async -> StationObservationSnapshot? {
        if let entry = stationCache[cacheKey], Date().timeIntervalSince(entry.storedAt) < stationTTL {
            return entry.value
        }
        if let existing = inflightStations[cacheKey] { return await existing.value }

        let task = Task<StationObservationSnapshot?, Never> { [weak self] in
            guard let self else { return nil }
            return await self.loadStations(cacheKey: cacheKey, query: query)
        }
        inflightStations[cacheKey] = task
        let result = await task.value
        inflightStations[cacheKey] = nil
        return result
    }

    private func loadStations(cacheKey: String, query: [URLQueryItem]) async -> StationObservationSnapshot? {
        guard let url = Self.makeURL(path: "api/stations", query: query) else {
            return diskStations(cacheKey)
        }
        do {
            let (data, response) = try await session.data(for: Self.request(url))
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return cachedStationsFallback(cacheKey)
            }
            let snapshot = try decoder.decode(StationObservationSnapshot.self, from: data)
            stationCache[cacheKey] = CacheEntry(value: snapshot, storedAt: Date())
            writeDisk(snapshot, name: Self.stationDiskName(cacheKey))
            return snapshot
        } catch {
            return cachedStationsFallback(cacheKey)
        }
    }

    private func cachedStationsFallback(_ cacheKey: String) -> StationObservationSnapshot? {
        if let entry = stationCache[cacheKey] { return entry.value }
        return diskStations(cacheKey)
    }

    private func diskStations(_ cacheKey: String) -> StationObservationSnapshot? {
        guard let snapshot: StationObservationSnapshot = readDisk(name: Self.stationDiskName(cacheKey)) else { return nil }
        stationCache[cacheKey] = CacheEntry(value: snapshot, storedAt: .distantPast)
        return snapshot
    }

    // MARK: Helpers

    static func normalizeTrip(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        // Strip a leading variant letter, then leading zeros (keep a single digit).
        var digits = trimmed
        if let first = digits.first, first.isLetter { digits.removeFirst() }
        while digits.count > 1, digits.first == "0" { digits.removeFirst() }
        return digits
    }

    private static func makeURL(path: String, query: [URLQueryItem]) -> URL? {
        guard let base = LiveActivityPushConfig.baseURL else { return nil }
        guard var components = URLComponents(url: base.appendingPathComponent(path),
                                             resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = query.isEmpty ? nil : query
        return components.url
    }

    private static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private static func historyDiskName(_ key: String) -> String {
        "station-performance-history-\(safe(key)).json"
    }
    private static func stationDiskName(_ key: String) -> String {
        "station-performance-stations-\(safe(key)).json"
    }
    private static func safe(_ key: String) -> String {
        key.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
    }

    private static var cacheDirectory: URL? {
        try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: true)
    }

    private func writeDisk<Value: Encodable>(_ value: Value, name: String) {
        guard let directory = Self.cacheDirectory else { return }
        let url = directory.appendingPathComponent(name)
        if let data = try? JSONEncoder().encode(value) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func readDisk<Value: Decodable>(name: String) -> Value? {
        guard let directory = Self.cacheDirectory else { return nil }
        let url = directory.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }
}
