import Foundation

/// A departure choice pins the earlier vehicles and replans only the remainder.
nonisolated enum JourneyDepartureOptions {
    struct Option: Identifiable {
        let leg: GoViewModel.JourneyLeg
        let trip: GoViewModel.GoTrip?
        var id: String { leg.id + "|" + String(leg.departDate?.timeIntervalSince1970 ?? 0) }
    }

    /// `@concurrent` so the pattern scan and suffix searches run off the main
    /// actor; as a plain nonisolated async func it ran on the caller's (main)
    /// actor and froze Trip Details for ~2 s (docs/perf/trip-detail-hang-2026-11.md).
    @concurrent
    static func options(in network: RaptorPlanner.Network, legs: [GoViewModel.JourneyLeg],
                        index: Int, now: Date = Date()) async -> [Option] {
        guard legs.indices.contains(index), let selectedDate = legs[index].departDate,
              let board = legs[index].boardStopCode, let alight = legs[index].alightStopCode,
              let destination = legs.last?.alightStopCode else { return [] }
        func key(_ code: String) -> String {
            if network.stopIndex[code] != nil { return code }
            return Int(code).map { String(format: "%05d", $0) } ?? code
        }
        guard let boardID = network.stopIndex[key(board)], let alightID = network.stopIndex[key(alight)] else { return [] }
        let prefix = Array(legs.prefix(index))
        func seconds(_ date: Date) -> Int32 { Int32(clamping: Int(date.timeIntervalSince(network.serviceDayStart))) }
        func buffer(from: String, to: Int32) -> Int32? {
            guard let origin = network.stopIndex[key(from)] else { return nil }
            if origin == to { return network.changeTime[Int(origin)] }
            return network.footpaths[Int(origin)].first { $0.to == to }?.seconds
        }
        var candidates: [RaptorPlanner.Journey] = []
        for (patternIndex, pattern) in network.patterns.enumerated() where
            (pattern.mode == .bus) == (legs[index].mode == .bus) {
            for b in pattern.stops.indices where pattern.stops[b] == boardID {
                for a in pattern.stops.indices where a > b && pattern.stops[a] == alightID {
                    for t in 0..<pattern.tripCount {
                        let bi = network.timeIndex(pattern, trip: t, position: b)
                        let ai = network.timeIndex(pattern, trip: t, position: a)
                        let departure = network.departures[bi]
                        guard network.access[bi] & 1 != 0, network.access[ai] & 2 != 0,
                              departure >= seconds(max(now, selectedDate.addingTimeInterval(-3600))),
                              departure <= seconds(selectedDate.addingTimeInterval(6 * 3600)) else { continue }
                        if let previous = prefix.last {
                            guard let arrival = previous.arriveDate, let stop = previous.alightStopCode,
                                  let needed = buffer(from: stop, to: boardID), departure >= seconds(arrival) + needed else { continue }
                        }
                        candidates.append(.init(legs: [.init(pattern: patternIndex, trip: t, boardPosition: b, alightPosition: a)],
                                                departure: departure, arrival: network.arrivals[ai]))
                    }
                }
            }
        }
        let sorted = candidates.sorted { $0.departure < $1.departure }
        // Keep nearby choices bounded; each suffix search is independent.
        let nearby = Array(sorted.filter { $0.departure < seconds(selectedDate) }.suffix(2))
            + Array(sorted.filter { $0.departure >= seconds(selectedDate) }.prefix(8))
        var options: [Option] = []
        for candidate in nearby {
            guard !Task.isCancelled else { return [] }
            let leg = await RaptorPlanner.trips([candidate], in: network, now: now)[0].legs[0]
            var remainder: [GoViewModel.JourneyLeg] = []
            if !network.stopGroup(for: key(destination)).contains(key(alight)) {
                // Start at the exact alighting stop. Grouping here would erase the
                // walk to a bus bay and could offer an impossible connection.
                let reachable = [(to: alightID, seconds: network.changeTime[Int(alightID)])]
                    + network.footpaths[Int(alightID)]
                var suffixes: [RaptorPlanner.Journey] = []
                for stop in reachable {
                    let earliest = candidate.arrival + stop.seconds
                    suffixes += RaptorPlanner.journeys(in: network, from: [network.stopIDs[Int(stop.to)]],
                        to: network.stopGroup(for: key(destination)), earliest: earliest,
                        latest: earliest + 24 * 3600)
                }
                guard let suffix = suffixes.min(by: { $0.arrival < $1.arrival }) else {
                    options.append(Option(leg: leg, trip: nil))
                    continue
                }
                remainder = await RaptorPlanner.trips([suffix], in: network, now: now)[0].legs
            }
            let updated = prefix + [leg] + remainder
            options.append(Option(leg: leg, trip: makeTrip(legs: updated, now: now)))
        }
        return options
    }

    static func makeTrip(legs: [GoViewModel.JourneyLeg], now: Date = Date()) -> GoViewModel.GoTrip? {
        guard let first = legs.first, let departure = first.departDate, let arrival = legs.last?.arriveDate else { return nil }
        return .init(tripNumber: first.tripNumber, lineCode: first.lineCode,
            lineName: legs.count == 1 ? first.lineName : legs.compactMap(\.lineCode).joined(separator: " → "),
            departDate: departure, arrivalDate: arrival,
            duration: AppTheme.durationLabel(minutes: max(1, Int(arrival.timeIntervalSince(departure) / 60))),
            platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: departure < now ? .departed : .scheduled, statusDetail: nil, mode: first.mode,
            timelineStops: nil, journeyLegs: legs)
    }
}
