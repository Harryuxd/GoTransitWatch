import Foundation

//
//  RouteStopsProvider.swift
//  Go Transit-Tracker
//
//  Resolves the ordered stops served by a route so the "Add Route" flow can offer
//  From/To options once the rider has entered a bus/line number.
//
//  • Bus routes: query `Schedule/Line/{date}/{code}/{direction}` and take the most
//    complete trip pattern (the all-stops local run) as the corridor order.
//  • Train lines: no API needed — `GOStation.stations(forLine:)` already gives the
//    corridor in sequence.
//
//  App-only.
//

/// One ordered stop along a route (bus stop or train station).
nonisolated struct RouteStop: Identifiable, Hashable, Sendable {
    let code: String
    let name: String
    let order: Int
    let isMajor: Bool

    var id: String { "\(code)|\(order)" }
}

/// Which stops a rider can board at and reach on a single bus.
nonisolated struct BusStopConnections: Sendable {
    private let destinationsByOrigin: [String: Set<String>]

    init(trips: [BusRouteTrip]) {
        var connections: [String: Set<String>] = [:]
        for trip in trips {
            var downstream = Set<String>()
            for stop in trip.stops.reversed() {
                let code = NearbyBusPlanner.normalizedCode(stop.code)
                if stop.pickupAllowed != false {
                    let destinations = downstream.subtracting([code])
                    if !destinations.isEmpty {
                        connections[code, default: []].formUnion(destinations)
                    }
                }
                if stop.dropOffAllowed != false { downstream.insert(code) }
            }
        }
        destinationsByOrigin = connections
    }

    var boardingCodes: Set<String> { Set(destinationsByOrigin.keys) }

    func destinations(from stopCode: String) -> Set<String> {
        destinationsByOrigin[NearbyBusPlanner.normalizedCode(stopCode)] ?? []
    }
}

enum RouteStopsProvider {

    enum ProviderError: Error { case noStops, missingStopNames }

    struct BusPattern: Identifiable {
        let id: String
        let stops: [RouteStop]
        let shapeRequest: GOBusMapGeometry.Request?
        let arrivals: [[BusStopArrival]]
        let direction: String?
    }

    struct BusStopArrival {
        let date: Date
        let trip: BusRouteTrip
        let stopIndex: Int

        /// A terminus opens the arriving run from its origin; there is no onward leg.
        func tripDetail() -> (trip: GoViewModel.GoTrip, from: GOStation, to: GOStation)? {
            guard trip.stops.indices.contains(stopIndex), trip.stops.count > 1 else { return nil }
            let boardIndex = stopIndex == trip.stops.count - 1 ? 0 : stopIndex
            let board = trip.stops[boardIndex]
            guard let departureDate = NearbyBusPlanner.date(of: board) else { return nil }
            let stop = NearbyBusStop(code: board.code, name: RouteStopsProvider.name(forStopCode: board.code),
                                     latitude: 0, longitude: 0, distance: 0)
            let departure = NearbyBusDeparture(
                id: "\(trip.number)|\(departureDate.timeIntervalSince1970)", date: departureDate,
                isLive: false, gate: nil, tripNumber: trip.number, trip: trip, boardIndex: boardIndex
            )
            let bus = NearbyBus(route: trip.lineCode, destination: "", stop: stop, departures: [departure])
            return bus.trip(for: departure)
        }
    }

    /// Uses every scheduled pattern so branches and one-way stops are scoped correctly.
    static func busConnections(route: String?, date: Date) async throws -> BusStopConnections {
        let (_, matching) = try await scheduledBusTrips(route: route, date: date)
        return await Task.detached(priority: .userInitiated) {
            BusStopConnections(trips: matching)
        }.value
    }

    static func busStopPatterns(route: String, date: Date, now: Date) async throws -> [BusPattern] {
        async let catalog: Void = GOStopSearchCatalog.shared.refreshIfNeeded()
        let (serviceDate, trips) = try await scheduledBusTrips(route: route, date: date)
        let calendar = NearbyBusProvider.serviceCalendar
        var timetable = trips
        if calendar.isDate(date, inSameDayAs: now) {
            let offsets = calendar.component(.hour, from: now) < 5 ? [-1, 1] : [1]
            for offset in offsets {
                try Task.checkCancellation()
                guard let day = calendar.date(byAdding: .day, value: offset, to: date),
                      !calendar.isDate(day, inSameDayAs: serviceDate),
                      let scheduled = try? await GOBusGTFSSchedule.shared.trips(on: day) else { continue }
                timetable += scheduled.filter { BusRouteFilterMenu.matches($0.lineCode, filter: route) }
            }
        }
        await catalog
        return stopPatterns(in: trips).map { codes in
            let id = codes.joined(separator: "|")
            let stops = codes.enumerated().map { index, code in
                RouteStop(code: code, name: name(forStopCode: code), order: index, isMajor: false)
            }
            let trip = trips.first { normalizedStops(in: $0) == codes }
            let shapeRequest: GOBusMapGeometry.Request? = trip.flatMap { trip in
                guard let first = trip.stops.first, let last = trip.stops.last else { return nil }
                return .init(id: id, number: trip.number, line: trip.lineCode,
                             date: serviceDate, from: first.code, to: last.code)
            }
            let arrivals = stopServices(in: timetable, matching: codes, direction: trip?.direction)
            return BusPattern(id: id, stops: stops, shapeRequest: shapeRequest, arrivals: arrivals,
                              direction: trip?.direction)
        }
    }

    /// Map short runs and express trips onto the stops they actually serve in this direction.
    static func stopArrivals(in trips: [BusRouteTrip], matching pattern: [String], direction: String?) -> [[Date]] {
        stopServices(in: trips, matching: pattern, direction: direction).map { $0.map(\.date) }
    }

    static func stopServices(in trips: [BusRouteTrip], matching pattern: [String], direction: String?) -> [[BusStopArrival]] {
        let formatter = NearbyBusPlanner.timeFormatter
        var result = Array(repeating: [BusStopArrival](), count: pattern.count)
        for trip in trips where trip.direction == direction {
            let codes = normalizedStops(in: trip)
            guard codes.last == pattern.last else { continue }
            var remaining = pattern.indices[...]
            var indices: [Int] = []
            for code in codes {
                guard let index = remaining.first(where: { pattern[$0] == code }) else { break }
                indices.append(index)
                remaining = remaining.drop(while: { $0 <= index })
            }
            guard indices.count == codes.count else { continue }
            for (stopIndex, pair) in zip(indices, trip.stops).enumerated() {
                let (index, stop) = pair
                if let raw = stop.arrivalTime ?? stop.time ?? stop.sortingTime,
                   let date = formatter.date(from: raw) {
                    result[index].append(.init(date: date, trip: trip, stopIndex: stopIndex))
                }
            }
        }
        return result.map { $0.sorted { ($0.date, $0.trip.number, $0.stopIndex) < ($1.date, $1.trip.number, $1.stopIndex) } }
    }

    /// Keep both directions and any branch with unique stops or stop ordering.
    static func stopPatterns(in trips: [BusRouteTrip]) -> [[String]] {
        let patterns = Set(trips.map { normalizedStops(in: $0) })
            .filter { $0.count > 1 }
            .sorted {
                $0.count == $1.count ? $0.lexicographicallyPrecedes($1) : $0.count > $1.count
            }
        var distinct: [[String]] = []
        for pattern in patterns {
            let isCovered = distinct.contains { longer in
                var next = 0
                for code in longer where code == pattern[next] {
                    next += 1
                    if next == pattern.count { return true }
                }
                return false
            }
            if !isCovered { distinct.append(pattern) }
        }
        return distinct
    }

    private static func normalizedStops(in trip: BusRouteTrip) -> [String] {
        trip.stops.map { NearbyBusPlanner.normalizedCode($0.code) }
    }

    private static func scheduledBusTrips(route: String?, date: Date) async throws -> (Date, [BusRouteTrip]) {
        let calendar = NearbyBusProvider.serviceCalendar
        for offset in 0...5 {
            try Task.checkCancellation()
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { break }
            let trips = try await GOBusGTFSSchedule.shared.trips(on: day)
            let matching = trips.filter { BusRouteFilterMenu.matches($0.lineCode, filter: route) }
            if !matching.isEmpty || route == nil {
                return (day, matching)
            }
        }
        return (date, [])
    }

    /// All stops served by a bus route across directions/variants, ordered by corridor sequence.
    static func allBusStops(
        route: ShellRouteEntry,
        date: Date = Date()
    ) async throws -> [RouteStop] {
        let directions = route.directions.isEmpty
            ? [
                ShellRouteDirection(lineCode: route.code, direction: "E", display: ""),
                ShellRouteDirection(lineCode: route.code, direction: "W", display: "")
              ]
            : route.directions

        var allStops: [RouteStop] = []
        var seenCodes = Set<String>()

        for direction in directions {
            if let dirStops = try? await busStops(lineCode: direction.lineCode, direction: direction.direction, date: date) {
                for stop in dirStops {
                    if seenCodes.insert(stop.code).inserted {
                        allStops.append(stop)
                    }
                }
            }
        }

        if !allStops.isEmpty {
            return allStops
        }

        // Fallback: try default direction codes E, W, N, S
        for dir in ["E", "W", "N", "S"] {
            if let dirStops = try? await busStops(lineCode: route.code, direction: dir, date: date) {
                for stop in dirStops {
                    if seenCodes.insert(stop.code).inserted {
                        allStops.append(stop)
                    }
                }
            }
        }

        if !allStops.isEmpty {
            return allStops
        }

        throw ProviderError.noStops
    }

    /// Ordered stops for a bus route direction. Throws when the API returns no
    /// usable trip/stop data (so callers can show a retry state).
    static func busStops(
        lineCode: String,
        direction: String,
        date: Date = Date(),
        service: GOTransitService? = nil
    ) async throws -> [RouteStop] {
        // Fetch + extract on the main actor (GOTransitService and the response's
        // model helpers are main-actor isolated) so nothing non-Sendable crosses
        // an actor boundary.
        let stops = try await fetchBusStopsOnMain(
            lineCode: lineCode,
            direction: direction,
            date: ShellRouteCatalog.apiDateString(for: date), service: service
        )
        if !stops.isEmpty { return stops }

        // Fallback: if today has no trips (e.g. weekday-only service or weekend query),
        // look ahead up to 5 days so the corridor stop pattern can still be resolved.
        let calendar = Calendar.current
        for offset in 1...5 {
            guard let nextDate = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            let nextDateStops = try await fetchBusStopsOnMain(
                lineCode: lineCode,
                direction: direction,
                date: ShellRouteCatalog.apiDateString(for: nextDate), service: service
            )
            if !nextDateStops.isEmpty { return nextDateStops }
        }

        throw ProviderError.noStops
    }

    @MainActor
    private static func fetchBusStopsOnMain(
        lineCode: String,
        direction: String,
        date: String,
        service: GOTransitService?
    ) async throws -> [RouteStop] {
        let service = service ?? GOTransitService.shared
        let response = try await service.getScheduleByLine(
            date: date,
            lineCode: lineCode,
            direction: direction
        )
        // Pick the trip with the most stops as the canonical corridor pattern.
        let trips = response.busTrips
        guard let pattern = trips.max(by: { $0.stops.count < $1.stops.count }) else {
            return []
        }
        // Schedule stops contain codes only. Ensure their names are available,
        // including when Search's initial directory request is still in flight.
        await GOStopSearchCatalog.shared.refreshIfNeeded(service: service)
        let stops = pattern.stops
            .sorted { $0.order < $1.order }
            .map { stop in
                RouteStop(
                    code: stop.code,
                    name: name(forStopCode: stop.code),
                    order: stop.order,
                    isMajor: stop.isMajor
                )
            }
        let unresolved = stops.filter { !$0.name.contains(where: \.isLetter) }
        DiagLog.app("Search route stop names resolved", level: unresolved.isEmpty ? .info : .error,
                    detail: ["line": lineCode, "stops": "\(stops.count)",
                             "unresolved": unresolved.map(\.code).joined(separator: ",")])
        guard unresolved.isEmpty else { throw ProviderError.missingStopNames }
        return stops
    }

    /// Ordered corridor stations for a train line (no network).
    static func trainStops(lineCode: String) async throws -> [RouteStop] {
        let stops: [RouteStop] = await MainActor.run {
            GOStation.stationsAlongLine(lineCode).enumerated().map { index, station in
                RouteStop(
                    code: station.stopCode,
                    name: station.displayName,
                    order: index,
                    isMajor: true
                )
            }
        }
        guard !stops.isEmpty else { throw ProviderError.noStops }
        return stops
    }

    /// Stops reachable *after* a chosen boarding stop (keeps the downstream order).
    nonisolated static func downstream(of boardingCode: String, in stops: [RouteStop]) -> [RouteStop] {
        guard let index = stops.firstIndex(where: { $0.code == boardingCode }) else {
            return stops.filter { $0.code != boardingCode }
        }
        return Array(stops.suffix(from: stops.index(after: index)))
    }

    // MARK: - Names

    /// Prefer the rail station name, then the stop-search catalog, else the raw code.
    nonisolated static func name(forStopCode code: String) -> String {
        if let station = GOStation.station(forStopCode: code) {
            return station.displayName
        }
        if let entry = GOStopSearchCatalog.shared.entry(forCode: code) {
            return entry.name
        }
        return code
    }
}
