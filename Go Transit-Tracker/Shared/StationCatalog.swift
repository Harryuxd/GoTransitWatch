import Foundation
import Combine
import os

//
//  StationCatalog.swift
//  Go Transit-Tracker
//
//  Live rail-station directory synced from Metrolinx `/Stop/All` (app group cache).
//  New train stations appear without an App Store update; stations dropped from the
//  feed leave the picker. Bundled `GOStation.bundled` is the offline seed and
//  supplies coordinates + line membership for known stops.
//

/// Observable catalog of GO rail stations. Safe to read from app + widget timelines.
///
/// Mutable state is guarded with `OSAllocatedUnfairLock` so refresh can run off the
/// main actor without Swift 6 rejecting `NSLock` from async contexts.
final class StationCatalog: ObservableObject, @unchecked Sendable {
    nonisolated static let shared = StationCatalog()

    /// Posted whenever the in-memory list changes after a successful refresh.
    static let didUpdateNotification = Notification.Name("go.stationCatalogDidUpdate")

    nonisolated private static let cacheKey = "station.catalog.cache.v4"
    private static let cacheTTL: TimeInterval = 24 * 60 * 60
    /// Cap Stop/Details calls for brand-new codes missing coordinates.
    private static let maxDetailFetchesPerRefresh = 24
    /// Stops tagged as "Train & Bus Station" in Metrolinx `/Stop/All` that are UP Express / GO Bus only (no GO Train corridor).
    nonisolated private static let excludedNonGORailCodes: Set<String> = ["PA"]

    /// Snapshot of catalog state shared across sync reads and async refresh.
    private struct State: Sendable {
        var stations: [GOStation]
        var lastRefreshedAt: Date?
        var isRefreshing: Bool
    }

    private let state: OSAllocatedUnfairLock<State>

    nonisolated var stations: [GOStation] {
        state.withLock { $0.stations }
    }

    nonisolated var lastRefreshedAt: Date? {
        state.withLock { $0.lastRefreshedAt }
    }

    nonisolated private struct CachePayload: Codable {
        let savedAt: Date
        let stations: [CachedStation]
    }

    nonisolated private struct CachedStation: Codable {
        let stopCode: String
        let name: String
        let latitude: Double
        let longitude: Double
        let lines: [String]

        /// Nonisolated so App Group cache writes can run off the main actor.
        init(station: GOStation) {
            stopCode = station.stopCode
            name = station.name
            latitude = station.latitude
            longitude = station.longitude
            lines = station.lines
        }

        var asGOStation: GOStation {
            GOStation(
                stopCode: stopCode,
                name: name,
                latitude: latitude,
                longitude: longitude,
                lines: lines
            )
        }
    }

    nonisolated private init() {
        let initial: State
        if let cached = Self.loadCache(), !cached.stations.isEmpty {
            initial = State(
                stations: cached.stations.map(\.asGOStation),
                lastRefreshedAt: cached.savedAt,
                isRefreshing: false
            )
        } else {
            initial = State(
                stations: GOStation.bundled,
                lastRefreshedAt: nil,
                isRefreshing: false
            )
        }
        state = OSAllocatedUnfairLock(initialState: initial)
    }

    nonisolated func station(forCode code: String) -> GOStation? {
        let needle = code.uppercased()
        return stations.first { $0.stopCode == needle }
    }

    /// Refreshes when the cache is missing/stale (or `force` is true).
    /// `service` defaults via MainActor so this catalog can stay off-main.
    func refreshIfNeeded(service: GOTransitService? = nil, force: Bool = false) async {
        let resolvedService = await resolveService(service)
        let refreshedAt = lastRefreshedAt
        let count = stations.count
        if !force,
           let refreshedAt,
           Date().timeIntervalSince(refreshedAt) < Self.cacheTTL,
           count > 0 {
            return
        }
        await refresh(service: resolvedService)
    }

    func refresh(service: GOTransitService? = nil) async {
        let resolvedService = await resolveService(service)
        // Claim the refresh slot under scoped lock — never hold it across awaits.
        let shouldRefresh = state.withLock { current -> Bool in
            if current.isRefreshing { return false }
            current.isRefreshing = true
            return true
        }
        guard shouldRefresh else { return }

        defer {
            state.withLock { $0.isRefreshing = false }
        }

        do {
            let response = try await resolvedService.getAllStops()
            let railStops = (response.stops ?? []).filter(Self.isRailStop)
            guard !railStops.isEmpty else { return }

            let bundledByCode = Dictionary(
                uniqueKeysWithValues: GOStation.bundled.map { ($0.stopCode.uppercased(), $0) }
            )

            var merged: [String: GOStation] = [:]
            var needsCoordinates: [String] = []

            for stop in railStops {
                guard let raw = stop.serviceCode,
                      let code = GOStation.canonicalStopCode(for: raw)?.uppercased(),
                      Self.isRailLocationCode(code) else {
                    continue
                }

                let apiName = stop.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                if let bundled = bundledByCode[code] {
                    merged[code] = GOStation(
                        stopCode: code,
                        name: apiName.isEmpty ? bundled.name : apiName,
                        latitude: bundled.latitude,
                        longitude: bundled.longitude,
                        lines: bundled.lines
                    )
                } else {
                    let lat = stop.latitude ?? 0
                    let lon = stop.longitude ?? 0
                    if abs(lat) < 0.01, abs(lon) < 0.01 {
                        needsCoordinates.append(code)
                    }
                    merged[code] = GOStation(
                        stopCode: code,
                        name: apiName.isEmpty ? code : apiName,
                        latitude: lat,
                        longitude: lon,
                        lines: []
                    )
                }
            }

            // Stations Metrolinx no longer lists are omitted (removed from picker).
            if merged["UN"] == nil, let union = bundledByCode["UN"] {
                merged["UN"] = union
            }

            for code in needsCoordinates.prefix(Self.maxDetailFetchesPerRefresh) {
                guard var station = merged[code] else { continue }
                guard abs(station.latitude) < 0.01, abs(station.longitude) < 0.01 else { continue }
                do {
                    let details = try await resolvedService.getStopDetails(stopCode: code)
                    guard let detail = details.stop else { continue }
                    let lat = detail.latitudeValue ?? station.latitude
                    let lon = detail.longitudeValue ?? station.longitude
                    let name = (detail.stopName ?? station.name)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    station = GOStation(
                        stopCode: code,
                        name: name.isEmpty ? station.name : name,
                        latitude: lat,
                        longitude: lon,
                        lines: station.lines
                    )
                    merged[code] = station
                } catch {
                    continue
                }
            }

            let ordered = Self.orderedStations(from: merged, bundledOrder: GOStation.bundled)
            let savedAt = Date()

            state.withLock {
                $0.stations = ordered
                $0.lastRefreshedAt = savedAt
            }

            Self.saveCache(stations: ordered, savedAt: savedAt)

            await MainActor.run {
                self.objectWillChange.send()
            }
            NotificationCenter.default.post(name: Self.didUpdateNotification, object: nil)
        } catch {
            #if DEBUG
            print("[StationCatalog] refresh failed: \(error.localizedDescription)")
            #endif
        }
    }

    /// Hop to the main actor only to grab `GOTransitService.shared` when callers omit it.
    private func resolveService(_ service: GOTransitService?) async -> GOTransitService {
        if let service { return service }
        return await MainActor.run { GOTransitService.shared }
    }

    // MARK: - Filtering / ordering

    private static func isRailStop(_ stop: Stop) -> Bool {
        let type = (stop.locationType ?? "").lowercased()
        if type.contains("train") { return true }
        if type.isEmpty, let code = stop.serviceCode, isRailLocationCode(code) {
            return true
        }
        return false
    }

    private static func isRailLocationCode(_ raw: String) -> Bool {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        // Most rail codes are 2–3 letters, but St. Catharines is `SCTH`.
        guard (2...4).contains(code.count), !excludedNonGORailCodes.contains(code) else { return false }
        return code.contains { $0.isLetter }
    }

    private static func orderedStations(
        from merged: [String: GOStation],
        bundledOrder: [GOStation]
    ) -> [GOStation] {
        var result: [GOStation] = []
        var seen = Set<String>()

        for bundled in bundledOrder {
            let code = bundled.stopCode.uppercased()
            guard let station = merged[code] else { continue }
            result.append(station)
            seen.insert(code)
        }

        let newcomers = merged.values
            .filter { !seen.contains($0.stopCode.uppercased()) }
            .sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        result.append(contentsOf: newcomers)
        return result
    }

    // MARK: - Cache

    nonisolated private static func loadCache() -> CachePayload? {
        let defaults = SharedDefaults.userDefaults()
        guard let data = defaults.data(forKey: cacheKey),
              let payload = try? JSONDecoder().decode(CachePayload.self, from: data),
              !payload.stations.isEmpty else {
            return nil
        }
        return payload
    }

    private static func saveCache(stations: [GOStation], savedAt: Date) {
        let payload = CachePayload(
            savedAt: savedAt,
            stations: stations.map(CachedStation.init(station:))
        )
        guard let data = try? JSONEncoder().encode(payload) else { return }
        SharedDefaults.userDefaults().set(data, forKey: cacheKey)
    }
}
