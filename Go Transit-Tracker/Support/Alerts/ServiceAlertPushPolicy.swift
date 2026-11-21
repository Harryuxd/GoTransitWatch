//
//  ServiceAlertPushPolicy.swift
//  Go Transit-Tracker
//
//  Batching, session baselines, and rate limits for tracked-trip service-alert pushes.
//

import Foundation

enum ServiceAlertPushDeliveryMode: String, Codable, CaseIterable {
    case summary
    case individual

    var settingsLabel: String {
        switch self {
        case .summary: return String(localized: "One summary per update")
        case .individual: return String(localized: "Each alert separately")
        }
    }
}

enum ServiceAlertPushPolicy {
    /// Minimum gap between service-alert pushes for the same tracked trip.
    static let rateLimitInterval: TimeInterval = 45 * 60

    struct SessionState {
        var hasSeededBaselines: Bool = false
        var baselines: [String: String] = [:]
        var lastPushAt: Date?
        var lastPushFingerprints: Set<String> = []
    }

    struct PushPlan {
        let alerts: [ServiceAlert]
        let title: String
        let body: String
        let primaryAlertID: String?
        let isDigest: Bool
        let requiresTimeSensitive: Bool
    }

    static func matchingAlerts(
        from allAlerts: [ServiceAlert],
        fromCode: String,
        toCode: String,
        tripNumber: String?
    ) -> [ServiceAlert] {
        allAlerts.filter { $0.matchesTrackedTrip(fromCode: fromCode, toCode: toCode, tripNumber: tripNumber) }
    }

    /// Seed standing alerts when tracking starts — no push on first pass.
    static func seedBaselinesIfNeeded(
        matching: [ServiceAlert],
        session: inout SessionState
    ) {
        guard !session.hasSeededBaselines else { return }
        for alert in matching {
            session.baselines[alert.pushStableKey] = alert.pushContentFingerprint
        }
        session.hasSeededBaselines = true
    }

    static func eligibleAlerts(
        matching: [ServiceAlert],
        session: SessionState,
        feedChangedKeys: Set<String>? = nil
    ) -> [ServiceAlert] {
        guard session.hasSeededBaselines else { return [] }
        return matching.filter { alert in
            if ServiceAlertPushAckStore.isSuppressedForPush(alert) { return false }
            let key = alert.pushStableKey
            let fingerprint = alert.pushContentFingerprint
            guard let baseline = session.baselines[key] else {
                return feedChangedKeys?.contains(key) ?? true
            }
            if baseline != fingerprint && baseline != alert.legacyPushContentFingerprint { return true }
            return false
        }
    }

    static func shouldApplyRateLimit(
        eligible: [ServiceAlert],
        session: SessionState,
        now: Date = Date()
    ) -> Bool {
        guard let last = session.lastPushAt else { return false }
        guard now.timeIntervalSince(last) < rateLimitInterval else { return false }
        let fingerprints = Set(eligible.map(\.pushContentFingerprint))
        return fingerprints == session.lastPushFingerprints
    }

    static func buildPushPlan(
        eligible: [ServiceAlert],
        deliveryMode: ServiceAlertPushDeliveryMode,
        tripNumber: String?
    ) -> PushPlan? {
        guard !eligible.isEmpty else { return nil }

        let sorted = eligible.sorted { lhs, rhs in
            (lhs.postedDate ?? .distantPast) > (rhs.postedDate ?? .distantPast)
        }

        let timeSensitive = sorted.contains { $0.requiresTimeSensitivePush(tripNumber: tripNumber) }

        switch deliveryMode {
        case .individual:
            guard let first = sorted.first else { return nil }
            return PushPlan(
                alerts: [first],
                title: first.pushDisplayTitle,
                body: first.pushDisplayBody,
                primaryAlertID: first.id,
                isDigest: false,
                requiresTimeSensitive: first.requiresTimeSensitivePush(tripNumber: tripNumber)
            )
        case .summary:
            if sorted.count == 1, let only = sorted.first {
                return PushPlan(
                    alerts: [only],
                    title: only.pushDisplayTitle,
                    body: only.pushDisplayBody,
                    primaryAlertID: only.id,
                    isDigest: false,
                    requiresTimeSensitive: only.requiresTimeSensitivePush(tripNumber: tripNumber)
                )
            }
            let headline = sorted.first!
            let title = "\(sorted.count) service updates for your trip"
            let extra = sorted.count - 1
            let body = "\(headline.pushDisplayTitle). Tap for \(extra == 1 ? "1 more alert" : "\(extra) more alerts") on your route."
            return PushPlan(
                alerts: sorted,
                title: title,
                body: body,
                primaryAlertID: headline.id,
                isDigest: true,
                requiresTimeSensitive: timeSensitive
            )
        }
    }

    static func applyBaselinesAfterPush(
        plan: PushPlan,
        session: inout SessionState,
        now: Date = Date()
    ) {
        for alert in plan.alerts {
            session.baselines[alert.pushStableKey] = alert.pushContentFingerprint
        }
        session.lastPushAt = now
        session.lastPushFingerprints = Set(plan.alerts.map(\.pushContentFingerprint))
    }
}
