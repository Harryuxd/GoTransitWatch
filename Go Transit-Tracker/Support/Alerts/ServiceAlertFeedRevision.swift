//
//  ServiceAlertFeedRevision.swift
//  Go Transit-Tracker
//
//  Tracks the last Metrolinx alert fingerprints seen on feed refresh so pushes
//  can target new/updated rows (not every standing bulletin on track start).
//

import Foundation

enum ServiceAlertFeedRevision {
    private static let storageKey = "alerts.feedFingerprints.v1"
    private static var lastRefreshChangedKeys: Set<String> = []

    static func keysFromLastRefresh() -> Set<String> {
        lastRefreshChangedKeys
    }

    private static func load() -> [String: String] {
        guard let data = SharedDefaults.userDefaults().data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private static func save(_ map: [String: String]) {
        if let data = try? JSONEncoder().encode(map) {
            SharedDefaults.userDefaults().set(data, forKey: storageKey)
        }
    }

    /// Call after painting alerts from network or disk refresh.
    static func noteFeedUpdate(_ alerts: [ServiceAlert]) {
        let previous = load()
        var changed = Set<String>()
        for alert in alerts {
            let key = alert.pushStableKey
            let fingerprint = alert.pushContentFingerprint
            if previous[key] != fingerprint {
                changed.insert(key)
            }
        }
        lastRefreshChangedKeys = changed

        var map = previous
        for alert in alerts {
            map[alert.pushStableKey] = alert.pushContentFingerprint
        }
        save(map)
    }
}
