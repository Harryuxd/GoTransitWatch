import Foundation

/// Search fallback when the Journey endpoint omits available GO bus connections.
/// Fetch only routes serving the endpoints and routes shared by reachable hubs.
@MainActor
enum BusConnectionPlanner {
    private struct Request: Hashable, Sendable {
        let line: String
        let direction: String
    }

    private struct Segment {
        let trip: BusRouteTrip
        let stops: [BusRouteStop]
        let departure: Date
        let arrival: Date
        var from: String { stops.first!.code }
        var to: String { stops.last!.code }
    }

    private static let hubs: Set<String> = [
        "PA", "00019", "00132", "00133", "08041", "02728",
        "02673", "02778", "00013", "00011",
        "00310", "02185", // McMaster transfer stops shared by routes 15, 41, and 47.
        "02620", "00732", "01011", "01004" // Hamilton walking-transfer stops.
    ]

    // Verified pedestrian transfers used by GO's published 15 → 16 → 40C
    // itinerary. Keep the two boarding locations distinct in the saved journey.
    nonisolated static let walkingTransfers: [String: (to: String, minimumSeconds: TimeInterval)] = [
        "02620": ("00732", 8 * 60), // McMaster Innovation Park → Main / Longwood
        "01011": ("01004", 5 * 60)  // Main / Pearl → King / Pearl
    ]

    static func busEndpoint(for code: String) -> String {
        // These are separate boarding locations, used only for connection planning.
        switch code {
        case "BR": return "00221"
        case "UN": return "02300"
        case "GL": return "02519"
        default: return code
        }
    }

    static func load(service: GOTransitService, date: Date, from: String, to: String, now: Date = Date()) async -> [GoViewModel.GoTrip] {
        async let origin = destinations(service: service, stop: from)
        async let destination = destinations(service: service, stop: to)
        let (originLines, destinationLines) = await (origin, destination)
        let initial = Set(originLines.map { Request(line: $0.lineCode, direction: $0.direction) }
            + destinationLines.flatMap { [Request(line: $0.lineCode, direction: $0.direction),
                                          Request(line: $0.lineCode, direction: reverse($0.direction))] })
        guard !initial.isEmpty else { return [] }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd"
        let dateString = formatter.string(from: date)
        var trips = await schedules(service: service, date: dateString, requests: initial)
        if trips.isEmpty {
            let fallback = (try? await service.getBusGTFSFallback(for: date)) ?? []
            let start = Calendar.current.startOfDay(for: date)
            let earliest = Calendar.current.isDate(date, inSameDayAs: now) ? max(start, now) : start
            let end = Calendar.current.date(byAdding: .hour, value: 30, to: start)!
            await prepareDateCache(for: fallback)
            guard !Task.isCancelled else { return [] }
            return plan(trips: fallback, from: from, to: to, earliest: earliest, latest: end)
        }

        let reachableCore = Set(trips.filter { $0.stops.contains { $0.code == from } }.flatMap { trip in
            Array(trip.stops.drop(while: { $0.code != from }).dropFirst()).map(\.code)
        }).intersection(hubs)
        let incomingCore = Set(trips.filter { $0.stops.contains { $0.code == to } }.flatMap { trip in
            Array(trip.stops.prefix(while: { $0.code != to })).map(\.code)
        }).intersection(hubs)
        let reachable = reachableCore.union(reachableCore.compactMap { walkingTransfers[$0]?.to })
        let incoming = incomingCore.union(walkingTransfers.compactMap { incomingCore.contains($0.value.to) ? $0.key : nil })
        var hubLines: [String: [StopDestinationLine]] = [:]
        let stops = Array(reachable.union(incoming)).sorted()
        for start in stride(from: 0, to: stops.count, by: 6) {
            let batch = Array(stops[start..<min(start + 6, stops.count)])
            let entries = await withTaskGroup(of: (String, [StopDestinationLine]).self) { group in
                for stop in batch {
                    group.addTask { @MainActor in
                        (stop, await destinations(service: service, stop: stop))
                    }
                }
                var result: [(String, [StopDestinationLine])] = []
                for await entry in group { result.append(entry) }
                return result
            }
            for (stop, lines) in entries { hubLines[stop] = lines }
        }
        let outboundCodes = Set(reachable.flatMap { hubLines[$0] ?? [] }.map(\.lineCode))
        let inboundCodes = Set(incoming.flatMap { hubLines[$0] ?? [] }.map(\.lineCode))
        let bridges = outboundCodes.intersection(inboundCodes)
        let extra = Set(reachable.flatMap { hubLines[$0] ?? [] }
            .filter { bridges.contains($0.lineCode) }
            .map { Request(line: $0.lineCode, direction: $0.direction) }).subtracting(initial)
        trips += await schedules(service: service, date: dateString, requests: extra)
        let start = Calendar.current.startOfDay(for: date)
        let end = Calendar.current.date(byAdding: .hour, value: 30, to: start)!
        await prepareDateCache(for: trips)
        guard !Task.isCancelled else { return [] }
        return plan(trips: trips, from: from, to: to, earliest: start, latest: end)
    }

    /// Parsing the timetable was the hot path in the symbolicated build-148 hang.
    /// Capture plain strings on the main actor, then build the shared parse cache
    /// off-thread before the synchronous graph search reuses those dates.
    private static func prepareDateCache(for trips: [BusRouteTrip]) async {
        let values = Set(trips.flatMap(\.stops).flatMap { [$0.sortingTime, $0.time].compactMap { $0 } })
        let worker = Task.detached(priority: .userInitiated) {
            for raw in values {
                guard !Task.isCancelled else { return }
                _ = TransitDateParser.parseAPIDateTime(raw)
            }
        }
        await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    /// Drops a transfer itinerary when another trip leaves no earlier, arrives no
    /// later and changes no more often, and is better on at least one of those.
    /// Journey can offer a train out to a transfer that waits for the same bus a
    /// rider could catch directly later (Brampton → Guelph: KI to Mount Pleasant
    /// at 20:19 for the 21:24 route 33 bus, which arrives at the same minute).
    /// Direct trips always stay, and cancelled trips never dominate.
    static func removingDominatedConnections(_ trips: [GoViewModel.GoTrip]) -> [GoViewModel.GoTrip] {
        let minute: TimeInterval = 60
        func arrivalMinute(_ trip: GoViewModel.GoTrip) -> Int { Int(trip.arrivalDate.timeIntervalSince1970 / minute) }
        func departMinute(_ trip: GoViewModel.GoTrip) -> Int { Int(trip.departDate.timeIntervalSince1970 / minute) }
        return trips.filter { trip in
            guard trip.transferCount > 0 else { return true }
            return !trips.contains { alternative in
                guard alternative.status != .cancelled,
                      departMinute(alternative) >= departMinute(trip),
                      arrivalMinute(alternative) <= arrivalMinute(trip),
                      alternative.transferCount <= trip.transferCount else { return false }
                return departMinute(alternative) > departMinute(trip)
                    || arrivalMinute(alternative) < arrivalMinute(trip)
                    || alternative.transferCount < trip.transferCount
            }
        }
    }

    private static func destinations(service: GOTransitService, stop: String) async -> [StopDestinationLine] {
        guard !Task.isCancelled,
              let response = try? await service.getStopDestinations(stopCode: stop, from: "0000", to: "2359") else { return [] }
        return response.destinationLines.filter { GOLine.find(code: $0.lineCode) == nil }
    }

    private static func reverse(_ direction: String) -> String {
        ["E": "W", "W": "E", "N": "S", "S": "N"][direction] ?? direction
    }

    private static func schedules(service: GOTransitService, date: String, requests: Set<Request>) async -> [BusRouteTrip] {
        let ordered = requests.sorted { ($0.line, $0.direction) < ($1.line, $1.direction) }
        var trips: [BusRouteTrip] = []
        // A fixed concurrency limit avoids flooding the API or a sequential catalog scan.
        for start in stride(from: 0, to: ordered.count, by: 6) {
            guard !Task.isCancelled else { return [] }
            let batch = Array(ordered[start..<min(start + 6, ordered.count)])
            trips += await withTaskGroup(of: [BusRouteTrip].self) { group in
                for request in batch {
                    group.addTask { @MainActor in
                        (try? await service.getScheduleByLine(date: date, lineCode: request.line, direction: request.direction))?.busTrips ?? []
                    }
                }
                var result: [BusRouteTrip] = []
                for await value in group { result += value }
                return result
            }
        }
        return trips
    }

    static func plan(trips: [BusRouteTrip], from: String, to: String, earliest: Date, latest: Date) -> [GoViewModel.GoTrip] {
        let nodes = hubs.union([from, to])
        var edges: [String: [Segment]] = [:]
        var seen = Set<String>()
        for trip in trips {
            guard trip.type?.uppercased() != "T", seen.insert(trip.number).inserted else { continue }
            let stops = trip.stops.sorted { $0.order < $1.order }
            for board in stops.indices where nodes.contains(stops[board].code) {
                guard let departure = stopDate(stops[board], reference: earliest), departure >= earliest, departure < latest else { continue }
                for alight in stops.indices where alight > board && nodes.contains(stops[alight].code) {
                    guard let arrival = stopDate(stops[alight], reference: departure), arrival > departure else { continue }
                    edges[stops[board].code, default: []].append(Segment(trip: trip, stops: Array(stops[board...alight]), departure: departure, arrival: arrival))
                }
            }
        }
        var best: [String: [Segment]] = [:]
        func explore(_ path: [Segment], visited: Set<String>) {
            guard let first = path.first, let last = path.last else { return }
            // Square One uses separate direction-specific boarding codes for
            // the same terminal. Keep the actual alighting code in the itinerary.
            let squareOneCodes: Set<String> = ["00132", "00133"]
            if last.to == to || (squareOneCodes.contains(last.to) && squareOneCodes.contains(to)) {
                let key = first.trip.number
                if let existing = best[key], let previous = existing.last {
                    if previous.arrival < last.arrival { return }
                    if previous.arrival == last.arrival {
                        if existing.count < path.count { return }
                        if existing.count == path.count,
                           minimumConnectionBuffer(existing) >= minimumConnectionBuffer(path) { return }
                    }
                }
                best[key] = path
                return
            }
            guard path.count < 3 else { return }
            let boardingCodes = [last.to] + (walkingTransfers[last.to].map { [$0.to] } ?? [])
            for next in boardingCodes.flatMap({ edges[$0] ?? [] }) {
                let minimum = next.from == last.to ? 180 : (walkingTransfers[last.to]?.minimumSeconds ?? .infinity)
                let wait = next.departure.timeIntervalSince(last.arrival)
                guard wait >= minimum, wait <= 75 * 60,
                      !path.contains(where: { $0.trip.number == next.trip.number }),
                      !visited.contains(next.to),
                      next.arrival.timeIntervalSince(first.departure) <= 6 * 3600 else { continue }
                explore(path + [next], visited: visited.union([next.to]))
            }
        }
        for first in edges[from] ?? [] { explore([first], visited: [from, first.to]) }
        return best.values.compactMap { path in
            guard let first = path.first, let last = path.last else { return nil }
            let legs = path.map { segment in
                GoViewModel.JourneyLeg(
                    mode: .bus, lineCode: segment.trip.lineCode, lineName: segment.trip.lineCode,
                    tripNumber: segment.trip.number, boardStopCode: segment.from,
                    boardStopName: name(segment.from), alightStopCode: segment.to,
                    alightStopName: name(segment.to), departDate: segment.departure, arriveDate: segment.arrival,
                    intermediateStops: segment.stops.dropFirst().dropLast().map {
                        .init(code: $0.code, name: name($0.code), time: stopDate($0, reference: segment.departure), isMajor: $0.isMajor)
                    }
                )
            }
            let timeline = path.flatMap { segment in
                segment.stops.compactMap { stop -> GoViewModel.TimelineStop? in
                    guard let time = stopDate(stop, reference: segment.departure) else { return nil }
                    return .init(code: stop.code, name: name(stop.code), time: time, isMajor: stop.isMajor, isPassed: time < Date())
                }
            }
            let minutes = Int(last.arrival.timeIntervalSince(first.departure) / 60)
            return GoViewModel.GoTrip(
                tripNumber: first.trip.number, lineCode: first.trip.lineCode,
                lineName: path.map { $0.trip.lineCode }.joined(separator: " → "),
                departDate: first.departure, arrivalDate: last.arrival,
                duration: AppTheme.durationLabel(minutes: minutes), platform: nil,
                likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
                status: first.departure < Date() ? .departed : .scheduled, statusDetail: nil,
                mode: .bus, timelineStops: timeline, terminusStopCode: last.trip.stops.last?.code,
                journeyLegs: legs
            )
        }.sorted { $0.departDate < $1.departDate }
    }

    /// Equal-arrival, equal-transfer options prefer a less fragile connection.
    /// This also makes the choice stable when GTFS dictionary iteration changes.
    private static func minimumConnectionBuffer(_ path: [Segment]) -> TimeInterval {
        zip(path, path.dropFirst()).map { previous, next in
            let required: TimeInterval = previous.to == next.from
                ? 180 : (walkingTransfers[previous.to]?.minimumSeconds ?? .infinity)
            return next.departure.timeIntervalSince(previous.arrival) - required
        }.min() ?? .infinity
    }

    private static func stopDate(_ stop: BusRouteStop, reference: Date) -> Date? {
        if let raw = stop.sortingTime, let date = TransitDateParser.parseAPIDateTime(raw) { return date }
        guard let raw = stop.time else { return nil }
        return TransitDateParser.parseAPIDateTime(raw)
            ?? TransitDateParser.parseTransitDateWithReference(raw, reference: reference, isArrival: true)
    }

    private static func name(_ code: String) -> String {
        GOStopSearchCatalog.shared.entry(forCode: code)?.name ?? GOStation.displayName(forStopCode: code)
    }
}
