import Foundation

/// Train-to-train itineraries between GO rail stations on different lines.
///
/// The Journey endpoint returns no services for many cross-line pairs
/// (King City → Brampton, Aurora → Oakville), although each half runs to Union.
/// Every GO line meets at Union, so pair the origin → Union timetable with the
/// Union → destination timetable for the same service day.
nonisolated enum RailTransferPlanner {
    static let hubStopCode = "UN"
    /// Shortest connection offered at Union: platform change plus the concourse walk.
    static let minimumTransferBuffer: TimeInterval = 10 * 60
    /// Longer waits are not a useful connection; a later first train is offered instead.
    static let maximumTransferWait: TimeInterval = 90 * 60

    /// One train's run between two stations, taken from a rail timetable.
    nonisolated struct LegTrain: Equatable {
        nonisolated struct Stop: Equatable {
            let code: String
            let time: Date
            let isMajor: Bool
        }

        let tripNumber: String
        let lineCode: String
        /// Board through alight, inclusive.
        let stops: [Stop]

        var departure: Date { stops[0].time }
        var arrival: Date { stops[stops.count - 1].time }
    }

    /// True for two rail stations that no single GO line serves together.
    static func needsUnionTransfer(fromCode: String, toCode: String) -> Bool {
        guard let origin = GOStation.station(forStopCode: fromCode),
              let destination = GOStation.station(forStopCode: toCode) else { return false }
        return GORouteLineAlignment.connectsViaUnion(origin, destination)
    }

    /// Loads both halves for the service day. Returns nil when either timetable
    /// failed to load, so the caller can keep a previously saved day instead.
    @MainActor
    static func load(service: GOTransitService, date: Date, from: String, to: String) async -> [GoViewModel.GoTrip]? {
        async let firstResponse = try? service.getRailGTFSJourneys(for: date, from: from, to: hubStopCode)
        async let secondResponse = try? service.getRailGTFSJourneys(for: date, from: hubStopCode, to: to)
        let (first, second) = await (firstResponse, secondResponse)
        guard let first, let second, !Task.isCancelled else { return nil }
        return trips(
            pairs: pair(
                first: legTrains(in: first, from: from, to: hubStopCode),
                second: legTrains(in: second, from: hubStopCode, to: to)
            ),
            now: Date()
        )
    }

    /// Train runs in a rail timetable response, trimmed to `from`…`to`.
    static func legTrains(in response: ScheduleJourneyResponse, from: String, to: String) -> [LegTrain] {
        var seen = Set<String>()
        return (response.schJourneys ?? []).flatMap { $0.services ?? [] }.compactMap { service in
            guard let trip = service.trips?.trip?.first, let number = trip.number,
                  let raw = trip.stops?.stop else { return nil }
            let ordered = raw.sorted { ($0.order ?? 0) < ($1.order ?? 0) }
            guard let board = ordered.firstIndex(where: { $0.code == from }),
                  let alight = ordered.lastIndex(where: { $0.code == to }),
                  board < alight else { return nil }
            let stops = ordered[board...alight].compactMap { stop -> LegTrain.Stop? in
                guard let code = stop.code,
                      let time = TransitDateParser.parseAPIDateTime(stop.sortingTime)
                        ?? TransitDateParser.parseAPIDateTime(stop.time) else { return nil }
                return .init(code: code, time: time, isMajor: stop.isMajor ?? false)
            }
            guard stops.first?.code == from, stops.last?.code == to,
                  stops[0].time < stops[stops.count - 1].time,
                  seen.insert("\(number)|\(stops[0].time.timeIntervalSince1970)").inserted else { return nil }
            return LegTrain(tripNumber: number, lineCode: trip.line ?? service.code ?? "", stops: stops)
        }
        .sorted { $0.departure < $1.departure }
    }

    /// Each first train connects to the earliest second train leaving Union at
    /// least `buffer` after it arrives. When several first trains make the same
    /// connection, only the latest-leaving one is kept (the others just wait longer).
    static func pair(
        first: [LegTrain],
        second: [LegTrain],
        buffer: TimeInterval = minimumTransferBuffer,
        maximumWait: TimeInterval = maximumTransferWait
    ) -> [(first: LegTrain, second: LegTrain)] {
        let departures = second.sorted { $0.departure < $1.departure }
        var bestBySecond: [String: (first: LegTrain, second: LegTrain)] = [:]
        for train in first {
            guard let connection = departures.first(where: {
                $0.tripNumber != train.tripNumber && $0.departure.timeIntervalSince(train.arrival) >= buffer
            }), connection.departure.timeIntervalSince(train.arrival) <= maximumWait else { continue }
            let key = "\(connection.tripNumber)|\(connection.departure.timeIntervalSince1970)"
            if let existing = bestBySecond[key], existing.first.departure >= train.departure { continue }
            bestBySecond[key] = (train, connection)
        }
        return bestBySecond.values.sorted { $0.first.departure < $1.first.departure }
    }

    /// App models (GOLine, TimelineStop, AppTheme) are main-actor isolated.
    @MainActor
    static func trips(pairs: [(first: LegTrain, second: LegTrain)], now: Date) -> [GoViewModel.GoTrip] {
        pairs.map { first, second in
            let legs = [first, second].map { train in
                GoViewModel.JourneyLeg(
                    mode: .train,
                    lineCode: train.lineCode,
                    lineName: GOLine.find(code: train.lineCode)?.name ?? train.lineCode,
                    tripNumber: train.tripNumber,
                    boardStopCode: train.stops[0].code,
                    boardStopName: stationName(train.stops[0].code),
                    alightStopCode: train.stops[train.stops.count - 1].code,
                    alightStopName: stationName(train.stops[train.stops.count - 1].code),
                    departDate: train.departure,
                    arriveDate: train.arrival,
                    intermediateStops: train.stops.dropFirst().dropLast().map {
                        .init(code: $0.code, name: stationName($0.code), time: $0.time, isMajor: $0.isMajor)
                    }
                )
            }
            // Union appears once, at the first train's arrival.
            let timeline = (first.stops + second.stops.dropFirst()).map { stop in
                GoViewModel.TimelineStop(code: stop.code, name: stationName(stop.code), time: stop.time,
                                         isMajor: stop.isMajor, isPassed: stop.time < now)
            }
            let minutes = max(1, Int(second.arrival.timeIntervalSince(first.departure) / 60))
            return GoViewModel.GoTrip(
                tripNumber: first.tripNumber,
                lineCode: first.lineCode,
                lineName: GOLine.find(code: first.lineCode)?.name ?? first.lineCode,
                departDate: first.departure,
                arrivalDate: second.arrival,
                duration: AppTheme.durationLabel(minutes: minutes),
                platform: nil,
                likelyPlatform: nil,
                likelyPlatformConfidence: nil,
                likelyPlatformSampleSize: nil,
                status: first.departure < now ? .departed : .scheduled,
                statusDetail: nil,
                mode: .train,
                timelineStops: timeline,
                journeyLegs: legs
            )
        }
    }

    private static func stationName(_ code: String) -> String {
        GOStation.station(forStopCode: code)?.displayName ?? code
    }
}
