//
//  LiveTrainPlausibility.swift
//  Go Transit-Tracker
//
//  ServiceataGlance sometimes keeps a row for a train that isn't running: on 2026-11-27
//  cancelled trip 3230 sat "at Bloor, moving", 58 min early, with a ModifiedDate frozen
//  23 minutes before it was due to leave Bramalea. Trusting it marked four stops passed.
//

import Foundation

enum LiveTrainPlausibility {
    /// GO trains don't run this early away from their first stop. Parked at the origin,
    /// a negative delay is normal (equipment staged early), so that case is allowed.
    static let maxEarlySecondsAwayFromOrigin = 15 * 60
    /// A moving train that hasn't reported for this long is no longer where it says.
    static let maxSilenceWhileMoving: TimeInterval = 10 * 60

    static func isUsable(_ train: ActiveTrain, now: Date = Date()) -> Bool {
        if let delay = train.delaySeconds, delay <= -maxEarlySecondsAwayFromOrigin,
           !isAtFirstStop(train) {
            return false
        }
        if train.isInMotion == true, let modified = modifiedDate(train.modifiedDate),
           now.timeIntervalSince(modified) > maxSilenceWhileMoving {
            return false
        }
        return true
    }

    private static func isAtFirstStop(_ train: ActiveTrain) -> Bool {
        guard let first = train.firstStopCode, !first.isEmpty,
              let at = train.atStationCode, !at.isEmpty else { return false }
        return LiveActivityStopProgress.passengerCodesMatch(first, at)
    }

    private static let modifiedFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    /// GO's `ModifiedDate` ("2026-11-27 18:25:33", Toronto time).
    static func modifiedDate(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return modifiedFormatter.date(from: raw)
    }
}
