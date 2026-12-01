import Foundation

enum TripPayloadFactory {
    /// The served itinerary, including stops on both sides of a walking transfer.
    /// Adjacent transfer duplicates collapse; revisiting a stop later is retained.
    static func servedStopCodes(legs: [GoViewModel.JourneyLeg]) -> [String] {
        var codes: [String] = []
        for leg in legs {
            let served = [leg.boardStopCode].compactMap { $0 }
                + leg.intermediateStops.map(\.code) + [leg.alightStopCode].compactMap { $0 }
            for code in served where !code.isEmpty && codes.last != code { codes.append(code) }
        }
        return codes
    }

    /// Stable My Trips key — not the minute-bucket `GoTrip.id` (live delay shifts that bucket).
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
        // SAFETY: The Live Activity uses `payload.stopCodes` as the authoritative
        // spine for "next stop". Only seed it with ACTUALLY-SERVED stops from the
        // schedule/journey timeline — never line-corridor geometry, which includes
        // express-skipped stations (e.g. Etobicoke North on a Kitchener express).
        // Injecting a skipped stop makes the LA announce a stop the train blows
        // through, which is dangerous. The My Trips list row derives its own
        // geometry fallback for the "N stops" label independently of this payload.
        let timelineCodes = (trip.timelineStops?.filter { !$0.isNotStopping }.map(\.code).filter { !$0.isEmpty }) ?? []
        let legCodes = servedStopCodes(legs: trip.journeyLegs ?? [])
        let servedCodes = (trip.journeyLegs?.count ?? 0) > 1 ? legCodes : (timelineCodes.count >= 2 ? timelineCodes : legCodes)
        let stopCodes = servedCodes.count >= 2 ? servedCodes : [from.stopCode, to.stopCode]
        let platformText = ProFeatureGate.platformTextForPayload(
            platform: trip.platform,
            likelyPlatform: trip.likelyPlatformToken,
            hasPlatformAccess: hasPlatformAccess,
            fromStop: from.stopCode,
            toStop: to.stopCode,
            lineCode: trip.lineCode,
            destination: to.stopCode
        )

        let saveID = stableSaveID(trip: trip, from: from, to: to)
        let legs = trip.journeyLegs.flatMap { $0.isEmpty ? nil : $0 }
            ?? synthesizedBusLeg(trip: trip, from: from, to: to)
        if let legs {
            BusJourneyLegStore.shared.store(legs, forID: saveID)
        }
        return TripReminderPayload(
            id: saveID,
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
            mode: (legs?.first?.mode ?? trip.mode) == .bus ? "bus" : "train",
            stopCodes: stopCodes.count >= 2 ? stopCodes : [from.stopCode, to.stopCode],
            isExpress: trip.isExpress,
            terminusStopCode: TripCorridorTerminus.resolvedTerminusStopCode(for: trip)
        )
    }

    /// A Union-board bus has its stop spine on the trip, not as stored journey legs.
    /// The Live Activity reads those legs at the moment the card is created.
    private static func synthesizedBusLeg(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) -> [GoViewModel.JourneyLeg]? {
        guard trip.mode == .bus else { return nil }
        let stops = (trip.timelineStops ?? []).filter { !$0.isNotStopping }
        guard stops.count >= 2 else { return nil }
        return [GoViewModel.JourneyLeg(
            mode: .bus,
            lineCode: trip.lineCode,
            lineName: trip.lineName,
            tripNumber: trip.tripNumber,
            boardStopCode: from.stopCode,
            boardStopName: from.displayName,
            alightStopCode: to.stopCode,
            alightStopName: to.displayName,
            departDate: trip.departDate,
            arriveDate: trip.arrivalDate,
            intermediateStops: stops.dropFirst().dropLast().map {
                .init(code: $0.code, name: $0.name, time: $0.time, isMajor: $0.isMajor)
            }
        )]
    }
}
