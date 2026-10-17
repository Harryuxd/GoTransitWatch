//
//  ServiceAlertPushAckStore.swift
//  Go Transit-Tracker
//
//  Cross-session memory for service-alert pushes (read in app / already notified).
//

import Foundation

enum ServiceAlertPushAckStore {
    private static let storageKey = "alerts.pushAcknowledged.v1"

    struct Record: Codable, Equatable {
        var lastNotifiedFingerprint: String?
        var lastNotifiedAt: Date?
        var acknowledgedFingerprint: String?
        var acknowledgedAt: Date?
    }

    private static func loadRecords() -> [String: Record] {
        guard let data = SharedDefaults.userDefaults().data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: Record].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private static func saveRecords(_ records: [String: Record]) {
        if let data = try? JSONEncoder().encode(records) {
            SharedDefaults.userDefaults().set(data, forKey: storageKey)
        }
    }

    /// Skip push when the rider already acknowledged this exact Metrolinx revision.
    static func isSuppressedForPush(_ alert: ServiceAlert) -> Bool {
        let key = alert.pushStableKey
        let fingerprint = alert.pushContentFingerprint
        guard let record = loadRecords()[key] else { return false }
        return record.acknowledgedFingerprint == fingerprint
            || record.acknowledgedFingerprint == alert.legacyPushContentFingerprint
    }

    static func recordNotifications(for alerts: [ServiceAlert], at date: Date = Date()) {
        guard !alerts.isEmpty else { return }
        var records = loadRecords()
        for alert in alerts {
            let key = alert.pushStableKey
            var record = records[key] ?? Record()
            record.lastNotifiedFingerprint = alert.pushContentFingerprint
            record.lastNotifiedAt = date
            records[key] = record
        }
        pruneOldRecords(&records)
        saveRecords(records)
    }

    static func acknowledge(_ alert: ServiceAlert, at date: Date = Date()) {
        let key = alert.pushStableKey
        var records = loadRecords()
        var record = records[key] ?? Record()
        record.acknowledgedFingerprint = alert.pushContentFingerprint
        record.acknowledgedAt = date
        records[key] = record
        pruneOldRecords(&records)
        saveRecords(records)
    }

    static func acknowledge(ids: [String], in feed: [ServiceAlert], at date: Date = Date()) {
        let byID = Dictionary(uniqueKeysWithValues: feed.map { ($0.id, $0) })
        for id in ids {
            if let alert = byID[id] {
                acknowledge(alert, at: date)
            }
        }
    }

    private static func pruneOldRecords(_ records: inout [String: Record], maxEntries: Int = 200) {
        guard records.count > maxEntries else { return }
        let sorted = records.sorted { lhs, rhs in
            let l = lhs.value.lastNotifiedAt ?? lhs.value.acknowledgedAt ?? .distantPast
            let r = rhs.value.lastNotifiedAt ?? rhs.value.acknowledgedAt ?? .distantPast
            return l > r
        }
        records = Dictionary(uniqueKeysWithValues: sorted.prefix(maxEntries).map { ($0.key, $0.value) })
    }
}
