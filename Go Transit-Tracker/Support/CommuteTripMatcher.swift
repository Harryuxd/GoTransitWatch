import Foundation

enum TripPayloadFactory {
    /// Stable My Trains key — not the minute-bucket `GoTrip.id` (live delay shifts that bucket).
    static func stableSaveID(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) -> String {
        let day = Calendar.current.startOfDay(for: trip.departDate)
        let num = LiveActivityTripUpdater.normalizeTripNumber(trip.tripNumber ?? "").uppercased()
        let line = (trip.lineCode ?? "-").uppercased()
        return "save|\(num)|\(line)|\(from.stopCode)-\(to.stopCode)|\(Int(day.timeIntervalSince1970))"
    }

    static func makePayload(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation,
        hasPlatformAccess: Bool
    ) -> TripReminderPayload {
        let stopCodes = trip.timelineStops?.map(\.code).filter { !$0.isEmpty } ?? []
        let platformText = ProFeatureGate.platformTextForPayload(
            platform: trip.platform,
            likelyPlatform: trip.likelyPlatform,
            hasPlatformAccess: hasPlatformAccess
        )

        return TripReminderPayload(
            id: stableSaveID(trip: trip, from: from, to: to),
            routeLabel: "\(from.displayName) → \(to.displayName)",
            fromCode: from.stopCode,
            toCode: to.stopCode,
            fromName: from.displayName,
            toName: to.displayName,
            departureDate: trip.departDate,
            arrivalDate: trip.arrivalDate,
            lineName: trip.lineName ?? GOLine.find(code: trip.lineCode)?.name ?? "GO Service",
            lineCode: trip.lineCode,
            tripNumber: trip.tripNumber,
            platformText: platformText,
            statusLabel: trip.status.label,
            statusDetail: trip.statusDetail,
            mode: "train",
            stopCodes: stopCodes.count >= 2 ? stopCodes : [from.stopCode, to.stopCode],
            isExpress: trip.isExpress
        )
    }
}
