import Foundation
import Combine
import WatchConnectivity
import WidgetKit

/// Receives the iPhone's `WatchSyncPayload`, keeps the last copy on disk so the watch works with the phone away,
/// and mirrors the pieces the shared loader reads (time format, last route, Pro snapshot) into the defaults it expects.
@MainActor
final class WatchSessionStore: NSObject, ObservableObject {
    static let shared = WatchSessionStore()

    @Published private(set) var payload: WatchSyncPayload?

    private static let storageKey = "watch.lastPayload.v1"

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode(WatchSyncPayload.self, from: data) {
            payload = saved
            mirrorIntoSharedDefaults(saved)
        }
    }

    func start() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    fileprivate func apply(_ newPayload: WatchSyncPayload) {
        guard newPayload != payload else { return }
        payload = newPayload
        if let data = try? JSONEncoder().encode(newPayload) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
        mirrorIntoSharedDefaults(newPayload)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func mirrorIntoSharedDefaults(_ payload: WatchSyncPayload) {
        let defaults = SharedDefaults.userDefaults()
        defaults.set(payload.timeFormatRaw, forKey: "settings.timeFormat")
        defaults.set(payload.lastFromStopCode, forKey: "settings.lastFromStopCode")
        defaults.set(payload.lastToStopCode, forKey: "settings.lastToStopCode")
        SharedDefaults.saveWidgetEntitlementSnapshot(payload.entitlement)
    }
}

extension WatchSessionStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        // The phone may have sent a context while the watch app was not running.
        guard let latest = WatchSyncPayload.decode(context: session.receivedApplicationContext) else { return }
        Task { @MainActor in self.apply(latest) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let latest = WatchSyncPayload.decode(context: applicationContext) else { return }
        Task { @MainActor in self.apply(latest) }
    }
}
