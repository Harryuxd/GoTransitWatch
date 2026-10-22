import Foundation

/// Platforms belong to a boarding stop, train number and service date, not the
/// itinerary as a whole. Never carry the first train's platform onto a connection.
@MainActor
enum JourneyBoardingPlatforms {
    static func load(
        legs: [GoViewModel.JourneyLeg],
        service: GOTransitService? = nil,
        now: Date = Date()
    ) async -> [String: String] {
        let service = service ?? .shared
        let eligible = legs.filter {
            $0.departDate != nil && !($0.tripNumber?.isEmpty ?? true) && !($0.boardStopCode?.isEmpty ?? true)
        }
        let upcoming = eligible.filter {
            ($0.arriveDate ?? .distantPast) > now && abs($0.departDate!.timeIntervalSince(now)) < 24 * 3600
        }
        guard !eligible.isEmpty, !Task.isCancelled else { return [:] }
        let liveIDs = Set(upcoming.map(\.id))
        let union = upcoming.contains { $0.boardStopCode == "UN" && $0.mode == .train }
            ? (try? await service.getUnionDepartures())?.allDepartures?.trip ?? [] : []
        var results: [String: String] = [:]
        for (code, boardingLegs) in Dictionary(grouping: eligible, by: { $0.boardStopCode! }) {
            guard !Task.isCancelled else { return [:] }
            let response = boardingLegs.contains(where: { liveIDs.contains($0.id) })
                ? try? await service.getNextService(stopCode: code) : nil
            let data = response?.nextService
            let trips = data?.stopCode == code ? data?.lines?.flatMap(\.extractedTrips) ?? [] : []
            for leg in boardingLegs {
                if let platform = resolve(leg: leg, nextServices: trips, unionDepartures: union) {
                    results[leg.id] = platform
                } else if let number = leg.tripNumber, let departure = leg.departDate {
                    results[leg.id] = await TripSchedulePlatformLookup.originPlatformToken(
                        tripNumber: number, departDate: departure, fromStopCode: code, service: service)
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
