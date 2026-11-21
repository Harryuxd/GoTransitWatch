//
//  ProFeatureGate.swift
//  Go Transit-Tracker
//
//  Central helpers for GO transit watch Pro gating: platform numbers, tracking,
//  reminders, and widgets. Free riders see the platform for the next train only.
//  Platform chips stay short (`Platform 2`) — never dump raw Metrolinx
//  “Scheduled platform: 1 · WAS S” strings into the badge.
//

import Foundation

enum ProFeatureGate {
    /// Short label shown on trip cards when platform numbers require Pro.
    static let lockedPlatformBadge = "Pro"

    /// Shown instead of a platform/gate number when the service structurally never
    /// publishes one (e.g. UP Express — its GTFS/GTFS-RT feeds carry no platform
    /// field) — distinct from "Platform —" which implies the number is just pending.
    static let noPlatformInfoBadge = "No platform info"

    struct RouteContext {
        var fromStop: String
        var toStop: String
        var lineCode: String?
        var destination: String?
    }

    static func hasPlatformAccess(_ entitlement: EntitlementManager) -> Bool {
        entitlement.hasAccess(to: .platformNumbers)
    }

    // MARK: Free next-trip platform

    /// Trips whose platform a free rider has been shown in a list, so the same
    /// trip keeps its platform when opened in trip detail.
    @MainActor private static var freeNextTripIDs: [String] = []

    /// The first train in a list that hasn't left yet. Free riders see the
    /// platform for this one trip; every other row stays locked.
    @MainActor
    static func freeNextTripID(in trips: [GoViewModel.GoTrip], now: Date = Date()) -> String? {
        let cutoff = now.addingTimeInterval(-OriginBoardingState.departsNowSeconds)
        guard let id = trips.first(where: {
            $0.mode != .bus && $0.status != .cancelled && $0.status != .departed && $0.departDate > cutoff
        })?.id else { return nil }
        if !freeNextTripIDs.contains(id) {
            freeNextTripIDs.append(id)
            if freeNextTripIDs.count > 40 { freeNextTripIDs.removeFirst(freeNextTripIDs.count - 40) }
        }
        return id
    }

    /// Whether a free rider was shown this trip as the next train in a list.
    @MainActor
    static func isFreeNextTrip(_ tripID: String) -> Bool {
        freeNextTripIDs.contains(tripID)
    }

    /// Pro, or the trip is the next train a free rider was shown.
    @MainActor
    static func hasPlatformAccess(_ entitlement: EntitlementManager, tripID: String) -> Bool {
        hasPlatformAccess(entitlement) || isFreeNextTrip(tripID)
    }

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
        return platformChipText(
            platform: trip.platform,
            likelyPlatform: trip.likelyPlatform,
            hasPlatformAccess: hasPlatformAccess
        )
    }

    /// ShellPlatformChip / list row / widget copy (includes corridor scheduled fallback).
    static func platformChipText(
        platform: String?,
        likelyPlatform: String?,
        hasPlatformAccess: Bool,
        isBus: Bool = false,
        route: RouteContext? = nil
    ) -> String {
        guard hasPlatformAccess else { return lockedPlatformBadge }
        if let label = platformChipText(fromRaw: platformChipRawText(
            platform: platform,
            likelyPlatform: likelyPlatform,
            hasPlatformAccess: true,
            route: route
        ), isBus: isBus) {
            return label
        }
        return isBus ? "Gate --" : "Platform --"
    }

    /// Metrolinx-style token for chips/widgets (`9`, `2 · Scheduled`, corridor fallback).
    static func platformChipRawText(
        platform: String?,
        likelyPlatform: String?,
        hasPlatformAccess: Bool,
        route: RouteContext? = nil
    ) -> String? {
        // UP Express never publishes platform/track — not a Pro feature, just no data.
        if route?.lineCode?.uppercased() == "UP" {
            return noPlatformInfoBadge
        }
        guard hasPlatformAccess else { return lockedPlatformBadge }
        let resolved = resolvePlatformSources(
            platform: platform,
            likelyPlatform: likelyPlatform,
            route: route
        )
        if let platform = resolved.platform?.trimmingCharacters(in: .whitespacesAndNewlines),
           !platform.isEmpty {
            return platform
        }
        if let likely = resolved.likelyPlatform?.trimmingCharacters(in: .whitespacesAndNewlines),
           !likely.isEmpty {
            if isScheduledToken(likely) { return likely }
            return "\(likely) · Scheduled"
        }
        return nil
    }

    private static func platformChipText(fromRaw raw: String?, isBus: Bool = false) -> String? {
        guard let raw else { return nil }
        return ShellPlatformChip.displayLabel(raw, isBus: isBus)
    }

    /// Large stat-card value — number only (`"9"`), with `"—"` / Pro / no-info fallbacks.
    static func platformStatValue(
        platform: String?,
        likelyPlatform: String?,
        hasPlatformAccess: Bool,
        isBus: Bool = false,
        fromStop: String? = nil,
        toStop: String? = nil,
        lineCode: String? = nil,
        destination: String? = nil
    ) -> String {
        if lineCode?.uppercased() == "UP" {
            return "--"
        }
        guard hasPlatformAccess else { return lockedPlatformBadge }
        let route: RouteContext? = {
            guard let fromStop, let toStop else { return nil }
            return RouteContext(
                fromStop: fromStop,
                toStop: toStop,
                lineCode: lineCode,
                destination: destination ?? toStop
            )
        }()
        guard let raw = platformChipRawText(
            platform: platform,
            likelyPlatform: likelyPlatform,
            hasPlatformAccess: true,
            route: route
        ) else {
            return "--"
        }
        if raw.caseInsensitiveCompare(noPlatformInfoBadge) == .orderedSame {
            return "--"
        }
        if let scheduled = ScheduledPlatformFormatting.platformNumber(fromCorridorDefault: raw) {
            return scheduled
        }
        if let chip = ShellPlatformChip.displayLabel(raw, isBus: isBus) {
            let prefixes = isBus ? ["Gate ", "Bay ", "Zone "] : ["Platform "]
            for prefix in prefixes where chip.hasPrefix(prefix) {
                let tail = String(chip.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if !tail.isEmpty { return tail }
            }
            if chip.contains("|") || chip.first?.isNumber == true || chip.hasPrefix("Zone") {
                return chip
            }
        }
        return TripService.normalizedPlatform(raw) ?? "--"
    }

    /// Detail stat / secondary labels (Trip Detail, map sheet, etc.).
    static func platformDetailValue(
        platform: String?,
        likelyPlatform: String?,
        hasPlatformAccess: Bool,
        isBus: Bool = false,
        fromStop: String? = nil,
        toStop: String? = nil,
        lineCode: String? = nil,
        destination: String? = nil
    ) -> String {
        let route: RouteContext? = {
            guard let fromStop, let toStop else { return nil }
            return RouteContext(
                fromStop: fromStop,
                toStop: toStop,
                lineCode: lineCode,
                destination: destination ?? toStop
            )
        }()
        return platformChipText(
            platform: platform,
            likelyPlatform: likelyPlatform,
            hasPlatformAccess: hasPlatformAccess,
            isBus: isBus,
            route: route
        )
    }

    /// Reminder / tracking payloads should omit platform text for free users.
    static func platformTextForPayload(
        platform: String?,
        likelyPlatform: String?,
        hasPlatformAccess: Bool,
        fromStop: String? = nil,
        toStop: String? = nil,
        lineCode: String? = nil,
        destination: String? = nil
    ) -> String? {
        guard hasPlatformAccess else { return nil }
        return platformChipRawText(
            platform: platform,
            likelyPlatform: likelyPlatform,
            hasPlatformAccess: true,
            route: {
                guard let fromStop, let toStop else { return nil }
                return RouteContext(
                    fromStop: fromStop,
                    toStop: toStop,
                    lineCode: lineCode,
                    destination: destination ?? toStop
                )
            }()
        )
    }

    private static func resolvePlatformSources(
        platform: String?,
        likelyPlatform: String?,
        route: RouteContext?
    ) -> (platform: String?, likelyPlatform: String?) {
        if let platform, !platform.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (platform, likelyPlatform)
        }
        if let likelyPlatform, !likelyPlatform.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (platform, likelyPlatform)
        }
        guard let route,
              let fallback = StationDefaultPlatforms.defaultPlatform(
                fromStop: route.fromStop,
                toStop: route.toStop,
                lineCode: route.lineCode,
                destination: route.destination
              ) else {
            return (platform, likelyPlatform)
        }
        if isScheduledToken(fallback) {
            return (nil, fallback)
        }
        return (fallback, likelyPlatform)
    }

    private static func isScheduledToken(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let lower = raw.lowercased()
        return lower.contains("scheduled") || lower.contains("predicted")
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
