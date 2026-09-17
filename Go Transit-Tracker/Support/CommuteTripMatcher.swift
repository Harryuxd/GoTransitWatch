import Foundation

enum TripPayloadFactory {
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
            id: trip.id,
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
