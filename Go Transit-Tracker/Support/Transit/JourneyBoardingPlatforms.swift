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
            let trips = boardingTrips(in: response?.nextService, stopCode: code)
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

    /// Rows for `stopCode` only. Current flat responses put StopCode on each `Lines` row and
    /// omit it from the envelope; nested ones do the reverse. A row naming another stop, or
    /// one nothing identifies, is never used — a gate belongs to one stop.
    nonisolated static func boardingTrips(in data: NextServiceData?, stopCode: String) -> [TripService] {
        guard let data else { return [] }
        let envelopeMatches = stopCodesEqual(data.stopCode, stopCode)
        return (data.lines ?? []).flatMap { line -> [TripService] in
            let rowStop = line.stopCode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let belongs = rowStop.isEmpty ? envelopeMatches : stopCodesEqual(rowStop, stopCode)
            return belongs ? line.extractedTrips : []
        }
    }

    /// Bus stop numbers can drop leading zeros between feeds ("00221" vs "221").
    nonisolated private static func stopCodesEqual(_ lhs: String?, _ rhs: String) -> Bool {
        let a = lhs?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        let b = rhs.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        if a.allSatisfy(\.isNumber), b.allSatisfy(\.isNumber), let x = Int(a), let y = Int(b) {
            return x == y
        }
        return false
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
