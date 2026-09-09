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

    /// Secondary line under boarding copy — never “Departing”.
    static func departsSecondaryPhrase(until departureDate: Date, now: Date = Date()) -> String {
        let seconds = departureDate.timeIntervalSince(now)
        if seconds <= 120 {
            return "Departs shortly"
        }
        let phrase = countdownPhrase(until: departureDate, now: now)
        return "Departs in \(phrase)"
    }

    /// Trip Detail hero secondary — same timing rules, title case “min”.
    static func departsHeroSecondaryPhrase(until departureDate: Date, now: Date = Date()) -> String {
        departsSecondaryPhrase(until: departureDate, now: now)
    }

    static func passengerCodesMatch(_ lhs: String?, _ rhs: String) -> Bool {
        LiveActivityStopProgress.passengerCodesMatch(lhs, rhs)
    }

    private static func statusLabelIndicatesDeparted(_ label: String?) -> Bool {
        let raw = label?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return raw == "x" || raw == "departed" || raw.contains("departed")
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
