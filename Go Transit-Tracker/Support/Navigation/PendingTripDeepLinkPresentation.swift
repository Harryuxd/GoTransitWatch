//
//  PendingTripDeepLinkPresentation.swift
//  Go Transit-Tracker
//
//  Builds a trip-detail selection from notification / Live Activity deep links.
//

import Foundation

enum PendingTripDeepLinkPresentation {
    static func tripDetailSelection(
        from pending: PendingTripDeepLink,
        fromStation: GOStation,
        toStation: GOStation
    ) -> TripDetailSelection {
        let trip = GoViewModel.GoTrip(
            tripNumber: pending.tripNumber,
            lineCode: pending.lineCode,
            lineName: pending.lineName ?? GOLine.find(code: pending.lineCode)?.name,
            departDate: pending.departDate,
            arrivalDate: pending.arrivalDate,
            duration: durationLabel(from: pending.departDate, to: pending.arrivalDate),
            platform: platformNumber(pending.platformText),
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: pending.isSharedTrip ? .trackingUnavailable : .onTime,
            statusDetail: nil,
            mode: pending.serviceMode == "bus" ? .bus : .train,
            timelineStops: nil
        )
        return TripDetailSelection(
            id: "deeplink-\(trip.id)",
            trip: trip,
            from: fromStation,
            to: toStation,
            focusServiceAlerts: pending.focusTripServiceAlerts,
            addsToMyTrips: pending.isSharedTrip
        )
    }

    private static func durationLabel(from start: Date, to end: Date) -> String {
        let totalMinutes = max(1, Int(round(end.timeIntervalSince(start) / 60)))
        return AppTheme.durationLabel(minutes: totalMinutes)
    }

    private static func platformNumber(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw
            .replacingOccurrences(of: "Platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Scheduled platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Predicted platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Plat ", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
