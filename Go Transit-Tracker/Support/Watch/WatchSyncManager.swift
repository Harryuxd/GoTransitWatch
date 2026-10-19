import Foundation
import Combine
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

/// Pushes saved trips, favourites, last route, time format and the Pro snapshot to the Apple Watch app.
/// Uses `updateApplicationContext`: only the latest state matters, and the system delivers it when the watch is reachable.
@MainActor
final class WatchSyncManager: NSObject, ObservableObject {
    static let shared = WatchSyncManager()

    private var cancellables = Set<AnyCancellable>()
    private var syncTask: Task<Void, Never>?
    private var lastSentData: Data?
    private var started = false

    func start() {
        #if canImport(WatchConnectivity)
        guard !started, WCSession.isSupported() else { return }
        started = true

        let session = WCSession.default
        session.delegate = self
        session.activate()

        let settings = AppSettings.shared
        let tracking = TrainTrackingManager.shared
        Publishers.MergeMany([
            tracking.$savedTrips.map { _ in () }.eraseToAnyPublisher(),
            settings.$favoriteRouteKeys.map { _ in () }.eraseToAnyPublisher(),
            settings.$recentRouteKeys.map { _ in () }.eraseToAnyPublisher(),
            settings.$lastFromStopCode.map { _ in () }.eraseToAnyPublisher(),
            settings.$lastToStopCode.map { _ in () }.eraseToAnyPublisher(),
            settings.$timeFormat.map { _ in () }.eraseToAnyPublisher(),
        ])
        .sink { [weak self] in self?.scheduleSync() }
        .store(in: &cancellables)
        #endif
    }

    /// Coalesces bursts of changes (e.g. several settings written together) into one send.
    func scheduleSync() {
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    func syncNow(force: Bool = false) {
        #if canImport(WatchConnectivity)
        guard started else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }

        let settings = AppSettings.shared
        let now = Date()
        let trips = TrainTrackingManager.shared.savedTrips
            .filter { $0.arrivalDate > now }
            .sorted { $0.departureDate < $1.departureDate }
            .prefix(WatchSyncPayload.maxSavedTrips)
        let payload = WatchSyncPayload(
            savedTrips: Array(trips),
            favoriteRouteKeys: settings.favoriteRouteKeys,
            recentRouteKeys: Array(settings.recentRouteKeys.prefix(WatchSyncPayload.maxRoutes)),
            lastFromStopCode: settings.lastFromStopCode,
            lastToStopCode: settings.lastToStopCode,
            timeFormatRaw: settings.timeFormat.rawValue,
            entitlement: SharedDefaults.widgetEntitlementSnapshot()
        )
        guard let data = try? JSONEncoder().encode(payload) else { return }
        if !force, data == lastSentData { return }
        do {
            try session.updateApplicationContext([WatchSyncPayload.contextKey: data])
            lastSentData = data
            DiagLog.lifecycle("Watch sync sent", detail: ["trips": "\(trips.count)", "bytes": "\(data.count)"])
        } catch {
            DiagLog.lifecycle("Watch sync failed", detail: ["error": error.localizedDescription])
        }
        #endif
    }
}

#if canImport(WatchConnectivity)
extension WatchSyncManager: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.syncNow(force: true) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // A new watch may have been paired; reactivate so the next context reaches it.
        session.activate()
    }

    /// Fires when the watch app is installed/removed or the pairing changes, so a fresh install gets data right away.
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.syncNow(force: true) }
    }
}
#endif
