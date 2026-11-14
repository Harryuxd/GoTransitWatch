//
//  OriginBoardingState.swift
//  Go Transit-Tracker
//
//  Detects when a train is physically at the corridor origin (boarding passengers)
//  but has not left yet — shared by Trip Detail, Live Activity, and the updater.
//  Copy helpers keep “Boarding” vs “Departs in …” consistent across surfaces.
//

import Foundation

/// Origin boarding detection + departure countdown secondary copy.
nonisolated enum OriginBoardingState {
    /// Glance still places the train at the origin platform (not rolling).
    /// Clock-based “has left” must not win over this — ServiceataGlance lags a few minutes (1017).
    static func isStoppedAtOrigin(
        fromCode: String,
        atStationCode: String?,
        isInMotion: Bool?
    ) -> Bool {
        // Require explicit stopped — nil motion is unknown, not “at platform”.
        passengerCodesMatch(atStationCode, fromCode) && isInMotion == false
    }

    /// True only when glance places the train stopped at the FROM stop (no status-label guesswork).
    static func isBoardingAtOrigin(
        fromCode: String,
        atStationCode: String?,
        isInMotion: Bool?,
        hasLeftOrigin: Bool,
        statusLabel: String? = nil
    ) -> Bool {
        guard !hasLeftOrigin else { return false }
        if statusLabelIndicatesDeparted(statusLabel) { return false }
        return isStoppedAtOrigin(
            fromCode: fromCode,
            atStationCode: atStationCode,
            isInMotion: isInMotion
        )
    }

    /// GO closes doors just before departure, so inside this window every surface reads
    /// "Departs now" / "Now" instead of a 1–2 minute countdown.
    static let departsNowSeconds: TimeInterval = 120

    /// Secondary line under boarding copy — never “Departing”.
    static func departsSecondaryPhrase(until departureDate: Date, now: Date = Date()) -> String {
        let seconds = departureDate.timeIntervalSince(now)
        if seconds <= departsNowSeconds {
            return "Departs now"
        }
        let phrase = countdownPhrase(until: departureDate, now: now)
        return "Departs in \(phrase)"
    }

    /// Trip Detail hero secondary — same timing rules, title case “min”.
    static func departsHeroSecondaryPhrase(until departureDate: Date, now: Date = Date()) -> String {
        departsSecondaryPhrase(until: departureDate, now: now)
    }

    /// Orange delay chips / late clock tint — not while the train is boarding at the corridor origin.
    static func shouldSurfaceDelayUI(
        statusLabel: String,
        statusDetail: String? = nil,
        fromCode: String? = nil,
        atStationCode: String? = nil,
        isInMotion: Bool? = nil,
        hasLeftOrigin: Bool = false
    ) -> Bool {
        if statusLabelIndicatesBoarding(statusLabel) { return false }

        if let fromCode,
           isBoardingAtOrigin(
               fromCode: fromCode,
               atStationCode: atStationCode,
               isInMotion: isInMotion,
               hasLeftOrigin: hasLeftOrigin,
               statusLabel: statusLabel
           ) {
            return false
        }

        if statusLabelIndicatesDelayed(statusLabel) { return true }

        let lower = statusLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("delay") || lower.contains("late") { return true }

        guard let raw = statusDetail?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return false
        }
        let detail = raw.lowercased()
        return detail.hasPrefix("+") || detail.contains("delay") || detail.contains("late")
    }

    static func passengerCodesMatch(_ lhs: String?, _ rhs: String) -> Bool {
        LiveActivityStopProgress.passengerCodesMatch(lhs, rhs)
    }

    private static func statusLabelIndicatesDeparted(_ label: String?) -> Bool {
        let raw = label?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return raw == "x" || raw == "departed" || raw.contains("departed")
    }

    /// Mirrors `DepartureStatus(fromString:)` without touching main-actor–isolated types.
    private static func statusLabelIndicatesBoarding(_ label: String) -> Bool {
        let raw = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return raw == "b" || raw == "boarding"
    }

    private static func statusLabelIndicatesDelayed(_ label: String) -> Bool {
        let raw = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch raw {
        case "d", "delayed", "late":
            return true
        default:
            return raw.contains("delay") || raw.contains("late")
        }
    }

    private static func countdownPhrase(until date: Date, now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return "shortly" }
        let totalMinutes = max(1, Int(ceil(seconds / 60)))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 {
            return totalMinutes == 1 ? "1 min" : "\(totalMinutes) min"
        }
        if minutes == 0 {
            return hours == 1 ? "1 hr" : "\(hours) hr"
        }
        return "\(hours) hr \(minutes) min"
    }
}
