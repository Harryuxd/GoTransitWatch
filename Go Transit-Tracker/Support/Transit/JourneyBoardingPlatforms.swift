import Foundation

/// Platforms belong to a boarding stop, train number and service date, not the
/// itinerary as a whole. Never carry the first train's platform onto a connection.
@MainActor
enum JourneyBoardingPlatforms {
    static func load(
        legs: [GoViewModel.JourneyLeg],
        service: GOTransitService = .shared,
        now: Date = Date()
    ) async -> [String: String] {
        let upcoming = legs.filter {
            guard let departure = $0.departDate, let arrival = $0.arriveDate else { return false }
            return arrival > now && abs(departure.timeIntervalSince(now)) < 24 * 3600
                && !($0.tripNumber?.isEmpty ?? true) && !($0.boardStopCode?.isEmpty ?? true)
        }
        guard !upcoming.isEmpty, !Task.isCancelled else { return [:] }
        let union = upcoming.contains { $0.boardStopCode == "UN" && $0.mode == .train }
            ? (try? await service.getUnionDepartures())?.allDepartures?.trip ?? [] : []
        var results: [String: String] = [:]
        for (code, boardingLegs) in Dictionary(grouping: upcoming, by: { $0.boardStopCode! }) {
            guard !Task.isCancelled else { return [:] }
            let response = try? await service.getNextService(stopCode: code)
            let data = response?.nextService
            let trips = data?.stopCode == code ? data?.lines?.flatMap(\.extractedTrips) ?? [] : []
            for leg in boardingLegs {
                if let platform = resolve(leg: leg, nextServices: trips, unionDepartures: union) {
                    results[leg.id] = platform
                }
            }
        }
        return results
    }

    static func resolve(
        leg: GoViewModel.JourneyLeg,
        nextServices: [TripService],
        unionDepartures: [UnionDepartureTrip]
    ) -> String? {
        guard let number = leg.tripNumber, let departure = leg.departDate else { return nil }
        func matches(_ candidate: String?, _ date: String?) -> Bool {
            guard candidate?.trimmingCharacters(in: .whitespacesAndNewlines) == number,
                  let date = TransitDateParser.parseAPIDateTime(date) else { return false }
            return Calendar.current.isDate(date, inSameDayAs: departure)
        }
        let next = nextServices.first {
            matches($0.tripNumber, $0.scheduledDepartureTime ?? $0.scheduledTime)
        }
        if let next, TripService.normalizedPlatform(next.actualPlatform) != nil {
            return next.resolvedPlatform
        }
        if leg.boardStopCode == "UN", leg.mode == .train,
           let board = unionDepartures.first(where: { matches($0.tripNumber, $0.time) }),
           let platform = TripService.normalizedPlatform(board.platform) {
            return platform
        }
        return next?.resolvedPlatform
    }
}
