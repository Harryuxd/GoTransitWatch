//
//  AlertsFeed.swift
//  Go Transit-Tracker
//
//  Single in-memory + on-disk alerts snapshot for trip detail, Settings, Alerts tab,
//  and station sheets. Warmed at launch so banners don't block navigation.
//

import Foundation

@MainActor
enum AlertsFeed {
    private static var ensureTask: Task<Void, Never>?
    /// Successful in-memory load — avoids re-hitting Metrolinx on every trip-detail open.
    private static var sessionLoadedAt: Date?

    static let shared: AlertsViewModel = {
        let model = AlertsViewModel()
        if let cached = ServiceAlertsStore.cachedPayload(),
           ServiceAlertsStore.isFresh(cached),
           !model.allAlerts.isEmpty {
            sessionLoadedAt = Date()
        }
        return model
    }()

    /// Paint from disk immediately (trip detail banner, no await).
    static func hydrateIfNeeded() {
        if !shared.allAlerts.isEmpty { return }
        shared.hydrateFromCacheOnly()
    }

    /// Paint from disk even when memory is empty (e.g. after a failed network pass).
    static func hydrateFromDisk() {
        shared.hydrateFromCacheOnly()
    }

    /// Warmed at launch — coalesced with trip-detail `ensureLoaded`.
    static func warmOnLaunch() {
        Task(priority: .utility) {
            await ensureLoaded(forceRefresh: false)
        }
    }

    private static func isSessionFresh(now: Date = Date()) -> Bool {
        guard let sessionLoadedAt else { return false }
        return now.timeIntervalSince(sessionLoadedAt) < TransitDataCache.alertsFreshTTL
    }

    private static func markSessionLoaded() {
        if !shared.allAlerts.isEmpty {
            sessionLoadedAt = Date()
        }
    }

    /// Loads alerts once for all consumers; concurrent callers await the same task.
    static func ensureLoaded(forceRefresh: Bool = false) async {
        if forceRefresh {
            await shared.loadAlerts(forceRefresh: true)
            markSessionLoaded()
            return
        }

        // Trip detail / Settings re-open: memory already warm — no Metrolinx wait.
        if isSessionFresh(), !shared.allAlerts.isEmpty {
            return
        }

        if let cached = ServiceAlertsStore.cachedPayload(),
           ServiceAlertsStore.isFresh(cached),
           !shared.allAlerts.isEmpty {
            markSessionLoaded()
            return
        }

        if let ensureTask {
            await ensureTask.value
            return
        }

        let task = Task { @MainActor in
            shared.hydrateFromCacheOnly()

            if let cached = ServiceAlertsStore.cachedPayload(),
               ServiceAlertsStore.isFresh(cached),
               !shared.allAlerts.isEmpty {
                markSessionLoaded()
                return
            }

            await shared.loadAlerts(forceRefresh: false)
            markSessionLoaded()
        }
        ensureTask = task
        await task.value
        ensureTask = nil
    }

    /// Instant trip-detail banner lookup (pre-indexed at launch / refresh).
    static func tripAlerts(
        for trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) -> [ServiceAlert] {
        AlertsTripIndex.shared.alerts(for: trip, from: from, to: to)
    }
}
