//
//  ServiceAlertsStore.swift
//  Go Transit-Tracker
//
//  Shared service + information alerts loader. Paints from the App Group device
//  cache, skips network when the snapshot is still within alertsFreshTTL, and
//  coalesces concurrent callers so Trips / Settings / Map / Alerts don't each
//  re-hit Metrolinx on every appearance.
//

import Foundation

@MainActor
enum ServiceAlertsStore {
    /// In-flight network refresh — shared across all alert call sites.
    private static var inFlightRefresh: Task<TransitDataCache.AlertsPayload, Error>?
    private static var memoryPayload: TransitDataCache.AlertsPayload?
    private static var didReadDisk = false

    /// Returns the on-device snapshot when present and within offline retention.
    static func cachedPayload(now: Date = Date()) -> TransitDataCache.AlertsPayload? {
        if !didReadDisk {
            memoryPayload = TransitDataCache.loadAlerts(now: now).map(deduplicated)
            didReadDisk = true
        }
        guard let payload = memoryPayload,
              now.timeIntervalSince(payload.savedAt) <= TransitDataCache.alertsOfflineRetention else { return nil }
        return payload
    }

    /// Snapshots saved before duplicate merging existed still hold every copy.
    private static func deduplicated(_ payload: TransitDataCache.AlertsPayload) -> TransitDataCache.AlertsPayload {
        let merged = ServiceAlert.mergingDuplicates(service: payload.serviceAlerts, info: payload.infoAlerts)
        return TransitDataCache.AlertsPayload(serviceAlerts: merged.service, infoAlerts: merged.info, savedAt: payload.savedAt)
    }

    /// True when the device snapshot is new enough that a network reload is unnecessary.
    static func isFresh(_ payload: TransitDataCache.AlertsPayload, now: Date = Date()) -> Bool {
        TransitDataCache.isAlertsFresh(payload, now: now)
    }

    /// Load alerts: prefer fresh cache; otherwise fetch once (coalesced) and persist.
    /// - Parameter forceRefresh: Bypass freshness (pull-to-refresh / explicit retry).
    static func load(forceRefresh: Bool = false, now: Date = Date()) async throws -> TransitDataCache.AlertsPayload {
        if !forceRefresh,
           let cached = cachedPayload(now: now),
           isFresh(cached, now: now) {
            return cached
        }

        if let inFlightRefresh {
            return try await inFlightRefresh.value
        }

        let task = Task<TransitDataCache.AlertsPayload, Error> {
            do {
                let service = GOTransitService.shared
                async let serviceResponse = service.getServiceAlerts()
                async let infoResponse = service.getInfoAlerts()
                let (s, i) = try await (serviceResponse, infoResponse)

                // Tag severity for Alerts inbox filters; StationDetail filters ignore alertType.
                // Metrolinx posts one notice per line / bus route / station; show it once.
                let merged = ServiceAlert.mergingDuplicates(
                    service: (s.serviceAlerts ?? []).map { $0.tagged(as: "Service") },
                    info: (i.serviceAlerts ?? []).map { $0.tagged(as: "Information") }
                )
                let payload = TransitDataCache.AlertsPayload(
                    serviceAlerts: merged.service,
                    infoAlerts: merged.info,
                    savedAt: Date()
                )
                TransitDataCache.saveAlerts(payload)
                return payload
            } catch {
                // Soft-fail to stale device cache so concurrent waiters stay painted offline.
                if let cached = TransitDataCache.loadAlerts() {
                    return deduplicated(cached)
                }
                throw error
            }
        }

        inFlightRefresh = task
        defer { inFlightRefresh = nil }
        let payload = try await task.value
        memoryPayload = payload
        didReadDisk = true
        return payload
    }
}
