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

    /// Rebuilds a `TripReminderPayload` from a durable history entry so Past trips open
    /// the full trip detail (with trip number + stop codes) exactly like a saved trip.
    static func payload(from trip: CompletedTrackedTrip) -> TripReminderPayload {
        if let legs = trip.journeyLegs, !legs.isEmpty, BusJourneyLegStore.shared.legs(forID: trip.id) != legs {
            BusJourneyLegStore.shared.store(legs, forID: trip.id)
        }
        let served = TripPayloadFactory.servedStopCodes(legs: trip.journeyLegs ?? [])
        return TripReminderPayload(
            id: trip.id,
            routeLabel: trip.routeLabel,
            fromCode: trip.fromCode,
            toCode: trip.toCode,
            fromName: trip.fromName ?? trip.fromCode,
            toName: trip.toName ?? trip.toCode,
            departureDate: trip.departureDate,
            arrivalDate: trip.arrivalDate,
            lineName: trip.lineName,
            lineCode: trip.lineCode,
            tripNumber: trip.tripNumber,
            platformText: trip.platformText,
            statusLabel: trip.statusLabel ?? "Arrived",
            statusDetail: trip.statusDetail,
            mode: trip.mode ?? "train",
            stopCodes: served.count >= 2 ? served : trip.stopCodes,
            isExpress: trip.isExpress
        )
    }

    /// `TripDetailSelection` from a durable history entry (My Trips → Past).
    static func selection(from trip: CompletedTrackedTrip, now: Date = Date()) -> TripDetailSelection? {
        selection(from: payload(from: trip), now: now)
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
            duration: AppTheme.durationLabel(minutes: minutes),
            platform: ShellPlatformChip.isScheduledPlatform(payload.platformText) ? nil : platformNumber(from: payload.platformText),
            likelyPlatform: ShellPlatformChip.isScheduledPlatform(payload.platformText) ? platformNumber(from: payload.platformText) : nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: completed ? .departed : .onTime,
            statusDetail: payload.statusDetail,
            mode: mode,
            timelineStops: nil,
            isExpress: payload.isExpress,
            terminusStopCode: payload.terminusStopCode,
            journeyLegs: BusJourneyLegStore.shared.legs(forID: payload.id)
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

    /// Prefer stop code; fall back to display-name match for older payloads, then to
    /// a coord-less transient stop so bus terminals/stops (numeric codes) still resolve.
    static func station(for code: String, name: String) -> GOStation? {
        if let exact = GOStation.station(forStopCode: code) {
            return exact
        }
        if let fromCatalog = GOStopSearchCatalog.shared.resolveStation(forCode: code) {
            return fromCatalog
        }
        let needle = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty,
           let byName = GOStation.all.first(where: {
               $0.displayName.caseInsensitiveCompare(needle) == .orderedSame
                   || $0.contextMenuName.caseInsensitiveCompare(needle) == .orderedSame
           }) {
            return byName
        }
        // Bus stop with a numeric code we couldn't map to a rail station — synthesize a
        // transient endpoint so the trip still opens with the correct name.
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCode.isEmpty, !needle.isEmpty else { return nil }
        return .transient(code: trimmedCode, name: needle, locationType: nil)
    }
}
