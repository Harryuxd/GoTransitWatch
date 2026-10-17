//
//  ServiceAlert+PushNotifications.swift
//  Go Transit-Tracker
//
//  Stable keys, content fingerprints, and trip matching for tracked-train alert pushes.
//

import Foundation

extension ServiceAlert {
    /// Metrolinx `Code` when present; otherwise falls back to `id`.
    var pushStableKey: String {
        let trimmed = code?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty { return trimmed }
        return id
    }

    /// A feed refresh can republish the same message with a new posting time.
    /// Only passenger-visible text changes warrant another notification.
    var pushContentFingerprint: String {
        [alertTitle, alertDescription, subjectEnglish, bodyEnglish]
            .compactMap { $0?.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: "\u{1e}")
    }

    /// Recognize existing delivery/read records during the fingerprint migration.
    var legacyPushContentFingerprint: String {
        let parts = [
            alertTitle,
            alertDescription,
            subjectEnglish,
            bodyEnglish,
            postedDateTime,
            startDate,
            endDate,
            status,
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        return parts.joined(separator: "\u{1e}")
    }

    /// Same gate as tracked-trip pushes: explicit from/to stop or trip number only.
    func matchesTrackedTrip(fromCode: String, toCode: String, tripNumber: String?) -> Bool {
        let from = fromCode.uppercased()
        let to = toCode.uppercased()

        if let tripNumber, !tripNumber.isEmpty {
            let tripMatch = trips?.contains {
                LiveActivityTripUpdater.tripNumbersMatch($0.number, tripNumber)
            } == true
            if tripMatch { return true }
        }

        let fromMatch = stops?.contains {
            guard let code = $0.code else { return false }
            return LiveActivityStopProgress.passengerCodesMatch(code, from)
        } == true
        let toMatch = stops?.contains {
            guard let code = $0.code else { return false }
            return LiveActivityStopProgress.passengerCodesMatch(code, to)
        } == true
        return fromMatch || toMatch
    }

    /// Trip-specific cancellation → time-sensitive; other service alerts stay active.
    func requiresTimeSensitivePush(tripNumber: String?) -> Bool {
        guard let tripNumber, !tripNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        let tripMatch = trips?.contains {
            LiveActivityTripUpdater.tripNumbersMatch($0.number, tripNumber)
        } == true
        guard tripMatch else { return false }

        let corpus = [
            alertTitle,
            alertDescription,
            subjectEnglish,
            bodyEnglish,
            status,
            alertType,
            category,
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")
        .lowercased()

        if corpus.contains("cancel") { return true }
        if status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "cancelled" {
            return true
        }
        return false
    }

    var pushDisplayTitle: String {
        alertTitle ?? subjectEnglish ?? "Service alert"
    }

    var pushDisplayBody: String {
        let body = alertDescription ?? bodyEnglish ?? "Service alert affecting your trip."
        if body.count > 180 {
            let idx = body.index(body.startIndex, offsetBy: 177, limitedBy: body.endIndex) ?? body.endIndex
            return String(body[..<idx]) + "…"
        }
        return body
    }
}
