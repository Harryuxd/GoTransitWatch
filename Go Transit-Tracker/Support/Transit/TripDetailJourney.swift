import Foundation

/// The shared detail sheet summarizes every leg. Train location is only
/// meaningful for a single vehicle; boarding platforms are resolved per leg.
enum TripDetailJourney {
    static func legs(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> [GoViewModel.JourneyLeg]? {
        let stored = BusJourneyLegStore.shared.legs(forID: TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to)) ?? []
        let legs = trip.journeyLegs.flatMap { $0.isEmpty ? nil : $0 } ?? stored
        if legs.count > 1 || legs.contains(where: { $0.mode == .bus }) {
            return replacingShortBusLeg(legs, with: trip.timelineStops, trip: trip, from: from, to: to)
        }
        guard trip.mode == .bus else { return nil }
        return [busLeg(from: from, to: to, trip: trip, stops: trip.timelineStops ?? [])]
    }

    /// A saved bus can be only the two ends. The trip's timetable is the stopping pattern.
    private static func replacingShortBusLeg(
        _ legs: [GoViewModel.JourneyLeg],
        with timeline: [GoViewModel.TimelineStop]?,
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) -> [GoViewModel.JourneyLeg] {
        guard legs.count == 1, legs[0].mode == .bus, let timeline, timeline.count >= 3 else { return legs }
        let middle = Array(timeline.dropFirst().dropLast())
        guard middle.count > legs[0].intermediateStops.count else { return legs }
        return [busLeg(from: from, to: to, trip: trip, stops: timeline)]
    }

    private static func busLeg(
        from: GOStation,
        to: GOStation,
        trip: GoViewModel.GoTrip,
        stops: [GoViewModel.TimelineStop]
    ) -> GoViewModel.JourneyLeg {
        let board = stops.first
        let alight = stops.last
        return .init(mode: .bus, lineCode: trip.lineCode, lineName: trip.lineName,
                     tripNumber: trip.tripNumber,
                     boardStopCode: board?.code ?? from.stopCode,
                     boardStopName: named(board?.name, code: board?.code, fallback: from.displayName),
                     alightStopCode: alight?.code ?? to.stopCode,
                     alightStopName: named(alight?.name, code: alight?.code, fallback: to.displayName),
                     departDate: board?.time ?? trip.departDate,
                     arriveDate: alight?.time ?? trip.arrivalDate,
                     intermediateStops: stops.dropFirst().dropLast().map {
                         .init(code: $0.code, name: named($0.name, code: $0.code, fallback: $0.code), time: $0.time, isMajor: $0.isMajor)
                     })
    }

    private static func named(_ name: String?, code: String?, fallback: String) -> String {
        let text = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty, text.caseInsensitiveCompare(code ?? "") != .orderedSame { return text }
        return fallback
    }

    static func showsTrainPosition(firstLegMode: GoViewModel.ServiceMode, legCount: Int) -> Bool {
        firstLegMode == .train && legCount <= 1
    }
}
