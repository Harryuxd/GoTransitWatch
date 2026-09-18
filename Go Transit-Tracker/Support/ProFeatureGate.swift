//
//  ProFeatureGate.swift
//  Go Transit-Tracker
//
//  Central helpers for GO Rider Pro gating: platform numbers, tracking,
//  reminders, and widgets. Free riders see schedules without platform numbers.
//  Platform chips stay short (`Platform 2`) — never dump raw Metrolinx
//  “Scheduled platform: 1 · WAS S” strings into the badge.
//

import Foundation

enum ProFeatureGate {
    /// Short label shown on trip cards when platform numbers require Pro.
    static let lockedPlatformBadge = "Pro"

    @MainActor
    static func hasPlatformAccess(_ entitlement: EntitlementManager) -> Bool {
        entitlement.hasAccess(to: .platformNumbers)
    }

    @MainActor
    static func hasTrackingAccess(_ entitlement: EntitlementManager) -> Bool {
        entitlement.hasAccess(to: .tracking)
    }

    /// Center-chip copy on trip cards (GO rail only — buses keep route/BUS labels).
    static func platformBadgeText(for trip: GoViewModel.GoTrip, hasPlatformAccess: Bool) -> String {
        if trip.mode == .bus {
            let route = trip.lineCode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !route.isEmpty, GOLine.find(code: route) == nil {
                return route
            }
            return "BUS"
        }
        if trip.status == .departed {
            return "Departed"
        }
        guard hasPlatformAccess else {
            return lockedPlatformBadge
        }
        if let display = compactPlatformChip(trip.platform) {
            return "Platform \(display)"
        }
        if let display = compactPlatformChip(trip.likelyPlatform) {
            // Same short chip as confirmed — likely is already a softer lime fill.
            return "Platform \(display)"
        }
        return "Platform --"
    }

    /// Detail stat / secondary labels (Trip Detail, map sheet, etc.).
    static func platformDetailValue(
        platform: String?,
        likelyPlatform: String?,
        hasPlatformAccess: Bool
    ) -> String {
        guard hasPlatformAccess else { return lockedPlatformBadge }
        if let display = compactPlatformChip(platform) {
            return display
        }
        if let display = compactPlatformChip(likelyPlatform) {
            return display
        }
        return "—"
    }

    /// Reminder / tracking payloads should omit platform text for free users.
    static func platformTextForPayload(
        platform: String?,
        likelyPlatform: String?,
        hasPlatformAccess: Bool
    ) -> String? {
        guard hasPlatformAccess else { return nil }
        if let display = compactPlatformChip(platform) {
            return "Platform \(display)"
        }
        if let display = compactPlatformChip(likelyPlatform) {
            return "Platform \(display)"
        }
        return nil
    }

    /// Chip-safe platform token(s): `"2"`, `"5 · was 6"`, or nil when the feed is junk.
    private static func compactPlatformChip(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let sanitized = sanitizedPlatformDisplay(trimmed) {
            return sanitized
        }
        return TripService.normalizedPlatform(trimmed)
    }

    /// Drops a bogus ` · was 0910` / ` · WAS S` tail when the scheduled side isn't a real platform.
    private static func sanitizedPlatformDisplay(_ resolved: String) -> String? {
        let lowered = resolved.lowercased()
        let separator = " · was "
        guard let range = lowered.range(of: separator) else {
            return TripService.normalizedPlatform(stripPlatformPrefixes(resolved))
        }

        let separatorOffset = resolved.distance(from: resolved.startIndex, to: range.lowerBound)
        let separatorEndOffset = separatorOffset + separator.count
        let currentStart = resolved.startIndex
        let currentEnd = resolved.index(currentStart, offsetBy: separatorOffset)
        let previousStart = resolved.index(currentStart, offsetBy: separatorEndOffset)

        let current = String(resolved[currentStart..<currentEnd])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = String(resolved[previousStart...])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let currentPlatform = TripService.normalizedPlatform(stripPlatformPrefixes(current)) else {
            return nil
        }
        guard let previousPlatform = TripService.normalizedPlatform(stripPlatformPrefixes(previous)),
              previousPlatform != currentPlatform else {
            return currentPlatform
        }
        return "\(currentPlatform) · was \(previousPlatform)"
    }

    private static func stripPlatformPrefixes(_ value: String) -> String {
        var trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = [
            "Scheduled platform:",
            "Scheduled platform ",
            "Predicted platform:",
            "Predicted platform ",
            "Platform:",
            "Platform ",
            "Plat ",
            "Track ",
        ]
        for prefix in prefixes {
            if trimmed.lowercased().hasPrefix(prefix.lowercased()) {
                trimmed = String(trimmed.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return trimmed
    }
}
