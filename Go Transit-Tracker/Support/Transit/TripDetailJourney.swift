import Foundation

/// The shared detail sheet summarizes every leg. Train location is only
/// meaningful for a single vehicle; boarding platforms are resolved per leg.
enum TripDetailJourney {
    static func legs(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> [GoViewModel.JourneyLeg]? {
        let stored = BusJourneyLegStore.shared.legs(forID: TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to)) ?? []
        let legs = trip.journeyLegs.flatMap { $0.isEmpty ? nil : $0 } ?? stored
        if legs.count > 1 || legs.contains(where: { $0.mode == .bus }) { return legs }
        guard trip.mode == .bus else { return nil }
        let stops = trip.timelineStops ?? []
        return [.init(mode: .bus, lineCode: trip.lineCode, lineName: trip.lineName,
                      tripNumber: trip.tripNumber, boardStopCode: from.stopCode,
                      boardStopName: from.displayName, alightStopCode: to.stopCode,
                      alightStopName: to.displayName, departDate: trip.departDate,
                      arriveDate: trip.arrivalDate,
                      intermediateStops: stops.dropFirst().dropLast().map {
                          .init(code: $0.code, name: $0.name, time: $0.time, isMajor: $0.isMajor)
                      })]
    }

    static func showsTrainPosition(firstLegMode: GoViewModel.ServiceMode, legCount: Int) -> Bool {
        firstLegMode == .train && legCount <= 1
    }
}
