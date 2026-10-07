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

enum RouteStopsProvider {

    enum ProviderError: Error { case noStops, missingStopNames }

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
