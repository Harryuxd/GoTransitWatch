//
//  ShellTripFactory.swift
//  Go Transit-Tracker
//
//  Bridges a saved/active `TripReminderPayload` into the `GoViewModel.GoTrip` +
//  `TripDetailSelection` the trip-detail surfaces expect. Mirrors the conversion
//  in `TrackedTripsView` so the V2 shell reuses the same trip model.
//

import Foundation

enum ShellTripFactory {
    /// Builds a `TripDetailSelection` from a tracking payload, resolving stations.
    static func selection(from payload: TripReminderPayload, now: Date = Date()) -> TripDetailSelection? {
        guard let from = station(for: payload.fromCode, name: payload.fromName),
              let to = station(for: payload.toCode, name: payload.toName) else {
            return nil
        }
        let trip = goTrip(from: payload, now: now)
        return TripDetailSelection(id: trip.id, trip: trip, from: from, to: to)
    }

    /// Board-style GoTrip from a saved tracking payload.
    static func goTrip(from payload: TripReminderPayload, now: Date = Date()) -> GoViewModel.GoTrip {
        let minutes = max(1, Int(round(payload.arrivalDate.timeIntervalSince(payload.departureDate) / 60)))
        let completed = now >= payload.arrivalDate
        let mode: GoViewModel.ServiceMode = payload.mode.lowercased() == "bus" ? .bus : .train

        return GoViewModel.GoTrip(
            tripNumber: payload.tripNumber,
            lineCode: payload.lineCode,
            lineName: payload.lineName,
            departDate: payload.departureDate,
            arrivalDate: payload.arrivalDate,
            duration: FlightyTheme.durationLabel(minutes: minutes),
            platform: platformNumber(from: payload.platformText),
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: completed ? .departed : .onTime,
            statusDetail: payload.statusDetail,
            mode: mode,
            timelineStops: nil,
            isExpress: payload.isExpress
        )
    }

    static func platformNumber(from raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw
            .replacingOccurrences(of: "Scheduled platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Predicted platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Plat ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " · Scheduled", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " (Scheduled)", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Prefer stop code; fall back to display-name match for older payloads.
    static func station(for code: String, name: String) -> GOStation? {
        if let exact = GOStation.station(forStopCode: code) {
            return exact
        }
        let needle = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        return GOStation.all.first {
            $0.displayName.caseInsensitiveCompare(needle) == .orderedSame
                || $0.contextMenuName.caseInsensitiveCompare(needle) == .orderedSame
        }
    }
}
