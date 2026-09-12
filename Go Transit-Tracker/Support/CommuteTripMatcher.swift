//
//  CommuteTripMatcher.swift
//  Go Transit-Tracker
//
//  Fetches today's merged schedule for a commute corridor and picks a departure
//  inside the rider's saved time window (earliest upcoming in range).
//

import Foundation

enum CommuteTripMatcher {
    /// Loads trips for the routine's route on `serviceDate` and returns the best match.
    @MainActor
    static func match(
        routine: CommuteRoutine,
        serviceDate: Date = Date()
    ) async -> CommuteTripMatch? {
        guard let from = GOStation.station(forStopCode: routine.fromCode),
              let to = GOStation.station(forStopCode: routine.toCode),
              from.stopCode != to.stopCode else {
            return nil
        }

        let viewModel = GoViewModel()
        viewModel.fromStation = from
        viewModel.toStation = to
        viewModel.selectedServiceDate = Calendar.current.startOfDay(for: serviceDate)
        await viewModel.loadTrips()

        guard let trip = pickTrip(
            from: viewModel.trips,
            routine: routine,
            serviceDate: serviceDate
        ) else {
            return nil
        }

        let hasPlatformAccess = EntitlementManager.shared.hasAccess(to: .platformNumbers)
        let payload = makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: hasPlatformAccess
        )
        let platformText = ProFeatureGate.platformTextForPayload(
            platform: trip.platform,
            likelyPlatform: trip.likelyPlatform,
            hasPlatformAccess: hasPlatformAccess
        )

        let deepLink = PendingTripDeepLink(
            fromCode: from.stopCode,
            toCode: to.stopCode,
            tripNumber: trip.tripNumber,
            departDate: trip.departDate,
            arrivalDate: trip.arrivalDate,
            lineCode: trip.lineCode,
            lineName: trip.lineName,
            platformText: platformText
        )

        return CommuteTripMatch(trip: trip, payload: payload, deepLink: deepLink)
    }

    /// Prefers the earliest future departure inside the window; falls back to the next corridor train.
    static func pickTrip(
        from trips: [GoViewModel.GoTrip],
        routine: CommuteRoutine,
        serviceDate: Date,
        now: Date = Date()
    ) -> GoViewModel.GoTrip? {
        let calendar = Calendar.current
        guard let windowStart = routine.windowStartDate(on: serviceDate, calendar: calendar),
              let windowEnd = routine.windowEndDate(on: serviceDate, calendar: calendar) else {
            return nil
        }

        let corridor = trips.filter { trip in
            guard trip.mode == .train else { return false }
            guard trip.departDate > now else { return false }
            if let lineCode = routine.lineCode?.trimmingCharacters(in: .whitespacesAndNewlines),
               !lineCode.isEmpty,
               let tripLine = trip.lineCode,
               !tripLine.isEmpty {
                return tripLine.uppercased() == lineCode.uppercased()
            }
            return true
        }

        let inWindow = corridor.filter { trip in
            trip.departDate >= windowStart && trip.departDate <= windowEnd
        }
        if let earliestInWindow = inWindow.min(by: { $0.departDate < $1.departDate }) {
            return earliestInWindow
        }

        // Window empty (missed or no service) — next same-day train on the corridor.
        return corridor.min(by: { $0.departDate < $1.departDate })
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
            stopCodes: stopCodes.count >= 2 ? stopCodes : [from.stopCode, to.stopCode]
        )
    }
}
