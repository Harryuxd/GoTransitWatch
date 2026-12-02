//
//  NearbyBusProvider.swift
//  Go Transit-Tracker
//
//  The closest upcoming GO buses. Distances are worked out on the device; only stop
//  codes are ever requested.
//

import Combine
import CoreLocation
import Foundation

nonisolated struct NearbyBusStop: Hashable, Sendable {
    let code: String
    let name: String
    let latitude: Double
    let longitude: Double
    /// Straight-line metres from the rider.
    let distance: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    /// About how long the walk takes, or nil when it's too far to suggest walking.
    var walkMinutes: Int? { Self.walkMinutes(forDistance: distance) }

    static func walkMinutes(forDistance metres: Double) -> Int? {
        // Streets are about 1.3x the straight line; 80 m a minute is an easy pace.
        metres <= 2000 ? max(1, Int((metres * 1.3 / 80).rounded(.up))) : nil
    }
}

nonisolated struct NearbyBusDeparture: Identifiable, Hashable, Sendable {
    let id: String
    let date: Date
    let isLive: Bool
    let gate: String?
    let tripNumber: String?
    /// The timetable trip, when known, and where the rider boards it.
    let trip: BusRouteTrip?
    let boardIndex: Int?
}

nonisolated struct NearbyBus: Identifiable, Hashable, Sendable {
    let route: String
    let destination: String
    let stop: NearbyBusStop
    let departures: [NearbyBusDeparture]
    var id: String { "\(route)|\(destination)" }
}

nonisolated struct NearbyLiveBus: Hashable, Sendable {
    let route: String
    let destination: String
    let date: Date
    let gate: String?
    let tripNumber: String?
}

nonisolated enum NearbyBusPlanner {
    static let maxDistance: Double = 15_000
    static let maxStops = 6
    static let laterDeparturesPerBus = 3
    static let departuresPerBus = 1 + laterDeparturesPerBus

    static func normalizedCode(_ code: String) -> String {
        Int(code).map { String(format: "%05d", $0) } ?? code.uppercased()
    }

    /// Bus stops within range, nearest first.
    static func stops(near location: CLLocation, entries: [GOStopEntry],
                      coordinate: (String) -> (latitude: Double, longitude: Double)?) -> [NearbyBusStop] {
        var seen = Set<String>()
        return entries.compactMap { entry -> NearbyBusStop? in
            guard entry.kind.servesBus, let point = coordinate(entry.code) else { return nil }
            let code = normalizedCode(entry.code)
            guard seen.insert(code).inserted else { return nil }
            let distance = location.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
            guard distance <= maxDistance else { return nil }
            return NearbyBusStop(code: code, name: entry.name, latitude: point.latitude,
                                 longitude: point.longitude, distance: distance)
        }
        .sorted { $0.distance < $1.distance }
    }

    /// Shared because building a `DateFormatter` costs far more than parsing with one, and rows parse
    /// every stop time on each render. Never mutate it: `DateFormatter` is only thread-safe while unchanged.
    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func date(of stop: BusRouteStop) -> Date? {
        stop.time.flatMap { timeFormatter.date(from: $0) }
    }

    /// "21E - Square One" reads "Square One": the badge already says the route.
    static func destination(_ display: String?, route: String, fallback: String) -> String {
        guard var text = display?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return fallback }
        if text.uppercased().hasPrefix(route.uppercased()) {
            text = String(text.dropFirst(route.count)).trimmingCharacters(in: CharacterSet(charactersIn: " -–·"))
        }
        return text.isEmpty ? fallback : text
    }

    /// Live feeds say "21" to "C - Square One"; riders know it as 21C to Square One.
    static func variant(route: String, destination: String) -> (route: String, destination: String) {
        let parts = destination.components(separatedBy: " - ")
        guard parts.count >= 2, parts[0].count == 1, parts[0].first?.isLetter == true, route.last?.isNumber == true else {
            return (route, destination)
        }
        return (route + parts[0].uppercased(), parts.dropFirst().joined(separator: " - "))
    }

    /// One row per route and destination, at its closest stop.
    static func buses(stops: [NearbyBusStop], trips: [BusRouteTrip], live: [String: [NearbyLiveBus]],
                      now: Date, horizon: TimeInterval = 12 * 3600,
                      firstDepartureHorizon: TimeInterval? = nil,
                      departureLimit: Int = departuresPerBus,
                      stopName: (String) -> String) -> [NearbyBus] {
        let formatter = timeFormatter
        let wanted = Set(stops.map(\.code))
        var byStop: [String: [(trip: BusRouteTrip, index: Int, date: Date)]] = [:]
        for trip in trips {
            // The last stop is where riders get off.
            for (index, stop) in trip.stops.enumerated().dropLast() {
                let code = normalizedCode(stop.code)
                guard wanted.contains(code), let raw = stop.time, let date = formatter.date(from: raw),
                      date > now, date < now.addingTimeInterval(horizon) else { continue }
                byStop[code, default: []].append((trip, index, date))
            }
        }

        // A delayed bus can be past its timetable time but still coming.
        let tripsByNumber = Dictionary(grouping: trips) { trimmedNumber($0.number) }
        let firstDepartureCutoff = firstDepartureHorizon.map { now.addingTimeInterval($0) }
        var claimed = Set<String>()
        var result: [NearbyBus] = []
        var usedStops = 0

        for stop in stops where usedStops < maxStops {
            var rows: [String: (route: String, destination: String, departures: [NearbyBusDeparture])] = [:]
            var replacedSchedules = Set<String>()

            func scheduledID(trip: BusRouteTrip, date: Date) -> String {
                "\(trip.lineCode)|\(trimmedNumber(trip.number))|\(date.timeIntervalSince1970)"
            }

            func add(route: String, destination: String, _ departure: NearbyBusDeparture) {
                rows["\(route)|\(destination)", default: (route, destination, [])].departures.append(departure)
            }

            for bus in live[stop.code] ?? [] where bus.date > now.addingTimeInterval(-30) {
                let number = bus.tripNumber.map(trimmedNumber)
                let scheduled = number.flatMap { tripsByNumber[$0] }?.compactMap { trip -> (trip: BusRouteTrip, index: Int, date: Date)? in
                    guard let index = trip.stops.firstIndex(where: { normalizedCode($0.code) == stop.code }),
                          let time = trip.stops[index].time, let date = formatter.date(from: time) else { return nil }
                    return (trip, index, date)
                }.min { abs($0.date.timeIntervalSince(bus.date)) < abs($1.date.timeIntervalSince(bus.date)) }
                let trip = scheduled?.trip
                let index = scheduled?.index
                if let scheduled {
                    if scheduled.index == scheduled.trip.stops.count - 1 { continue }
                    replacedSchedules.insert(scheduledID(trip: scheduled.trip, date: scheduled.date))
                }
                let liveName = Self.variant(route: bus.route, destination: Self.destination(bus.destination, route: bus.route, fallback: bus.destination))
                let destination = trip.map {
                    Self.destination($0.display, route: $0.lineCode, fallback: stopName($0.stops.last?.code ?? ""))
                } ?? liveName.destination
                add(route: trip?.lineCode ?? liveName.route, destination: destination, NearbyBusDeparture(
                    id: "\(bus.route)|\(number ?? "")|\(bus.date.timeIntervalSince1970)", date: bus.date, isLive: true,
                    gate: bus.gate, tripNumber: bus.tripNumber, trip: trip, boardIndex: index))
            }
            for item in byStop[stop.code] ?? [] {
                let id = scheduledID(trip: item.trip, date: item.date)
                guard !replacedSchedules.contains(id) else { continue }
                add(route: item.trip.lineCode,
                    destination: Self.destination(item.trip.display, route: item.trip.lineCode,
                                                  fallback: stopName(item.trip.stops.last?.code ?? "")),
                    NearbyBusDeparture(id: id,
                                       date: item.date, isLive: false, gate: nil, tripNumber: item.trip.number,
                                       trip: item.trip, boardIndex: item.index))
            }

            var contributed = false
            for (key, row) in rows.sorted(by: { $0.key < $1.key }) where !claimed.contains(key) {
                var seen = Set<String>()
                let departures = row.departures.sorted { $0.date < $1.date }.filter { seen.insert($0.id).inserted }
                if let firstDepartureCutoff,
                   !departures.contains(where: { $0.date > now && $0.date < firstDepartureCutoff }) { continue }
                claimed.insert(key)
                contributed = true
                result.append(NearbyBus(route: row.route, destination: row.destination, stop: stop,
                                        departures: Array(departures.prefix(departureLimit))))
            }
            if contributed { usedStops += 1 }
        }
        return result.sorted {
            $0.stop.distance == $1.stop.distance
                ? ($0.departures.first?.date ?? .distantFuture) < ($1.departures.first?.date ?? .distantFuture)
                : $0.stop.distance < $1.stop.distance
        }
    }

    static func trimmedNumber(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        return Int(trimmed).map(String.init) ?? trimmed
    }
}

@MainActor
final class NearbyBusProvider: ObservableObject {
    struct StopScheduleRequest: Equatable {
        struct Destination: Equatable {
            let stopCode: String
            let direction: String?

            func matches(_ trip: BusRouteTrip) -> Bool {
                guard let last = trip.stops.last else { return false }
                return NearbyBusPlanner.normalizedCode(last.code) == NearbyBusPlanner.normalizedCode(stopCode)
                    && (direction == nil || trip.direction == direction)
            }
        }

        let stopCode: String
        let route: String?
        let day: Date
        var allowsOtherRoutes = true
        var destination: Destination? = nil
        var includesLaterDepartures = false
    }

    @Published private(set) var buses: [NearbyBus] = []
    @Published private(set) var isLoading = false
    @Published private(set) var nearbyDeparturesArePartial = false
    @Published private(set) var failed = false
    @Published private(set) var lastUpdated: Date?
    /// Closest stop with a bus coming, or simply the closest until that is known.
    @Published private(set) var closestStop: NearbyBusStop?

    private(set) var stopScheduleRequest: StopScheduleRequest?
    private(set) var stopScheduleDay: Date?
    private(set) var showsOtherRoutes = false

    static var serviceCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }

    private let service: GOTransitService
    private var loadID = UUID()
    private var loadedLocation: CLLocation?
    private var loadedRoute: String?
    private var pendingNearbyLoad: (id: UUID, location: CLLocation, route: String?, task: Task<Void, Never>)?

    init(service: GOTransitService? = nil) {
        self.service = service ?? .shared
    }

    /// The full remaining day at a single stop, with tomorrow as a fallback.
    func loadDepartures(from station: GOStation, request: StopScheduleRequest, now: Date) async {
        guard !Task.isCancelled else { return }
        let id = UUID()
        loadID = id
        if stopScheduleRequest != request {
            stopScheduleRequest = request
            buses = []
            lastUpdated = nil
            stopScheduleDay = nil
        }
        isLoading = true
        failed = false
        defer { if loadID == id { isLoading = false } }

        let calendar = Self.serviceCalendar
        let day = calendar.startOfDay(for: request.day)
        guard let previous = calendar.date(byAdding: .day, value: -1, to: day),
              let next = calendar.date(byAdding: .day, value: 1, to: day),
              let nextEnd = calendar.date(byAdding: .day, value: 1, to: next) else { return }
        let stop = NearbyBusStop(code: NearbyBusPlanner.normalizedCode(station.stopCode),
                                 name: station.displayName, latitude: station.latitude,
                                 longitude: station.longitude, distance: 0)
        let isToday = calendar.isDate(day, inSameDayAs: now)
        async let live = isToday ? loadLive([stop]) : [:]
        async let earlier = GOBusGTFSSchedule.shared.trips(on: previous)
        async let scheduled = GOBusGTFSSchedule.shared.trips(on: day)
        let previousTrips = try? await earlier
        let dayTrips = try? await scheduled
        let liveByStop = await live
        guard loadID == id, !Task.isCancelled else { return }

        let timetable = (previousTrips ?? []) + (dayTrips ?? [])
        let liveBuses = liveByStop[stop.code] ?? []
        let start = isToday ? now : day.addingTimeInterval(-1)
        let nextStart = next.addingTimeInterval(-1)
        var result = stopRows(stop, trips: timetable, live: liveBuses,
                              route: request.route, after: start, before: next, destination: request.destination)
        var resultDay = day
        var hasSchedule = previousTrips != nil && dayTrips != nil
        var usesOtherRoutes = false
        let needsMoreDepartures = request.includesLaterDepartures
            && result.reduce(0) { $0 + $1.departures.count } < NearbyBusPlanner.departuresPerBus
        if (result.isEmpty || needsMoreDepartures), hasSchedule {
            let nextTrips = try? await GOBusGTFSSchedule.shared.trips(on: next)
            guard loadID == id, !Task.isCancelled else { return }
            hasSchedule = nextTrips != nil
            let nextTimetable = (dayTrips ?? []) + (nextTrips ?? [])
            let nextRows = stopRows(stop, trips: nextTimetable, live: liveBuses, route: request.route,
                                    after: nextStart, before: nextEnd, destination: request.destination)
            if result.isEmpty, !nextRows.isEmpty { resultDay = next }
            result += nextRows
            if result.isEmpty, request.route != nil, request.allowsOtherRoutes, hasSchedule {
                result = stopRows(stop, trips: timetable, live: liveBuses, route: nil, after: start, before: next)
                if result.isEmpty {
                    result = stopRows(stop, trips: nextTimetable, live: liveBuses, route: nil,
                                      after: nextStart, before: nextEnd)
                    if !result.isEmpty { resultDay = next }
                }
                usesOtherRoutes = !result.isEmpty
            }
        }

        failed = result.isEmpty && !hasSchedule
        stopScheduleDay = resultDay
        showsOtherRoutes = usesOtherRoutes
        buses = result
        lastUpdated = now
    }

    private func stopRows(_ stop: NearbyBusStop, trips: [BusRouteTrip], live: [NearbyLiveBus],
                          route: String?, after start: Date, before end: Date,
                          destination: StopScheduleRequest.Destination? = nil) -> [NearbyBus] {
        let matchingTrips = trips.filter { trip in
            BusRouteFilterMenu.matches(trip.lineCode, filter: route) && (destination?.matches(trip) ?? true)
        }
        let directionTripNumbers = destination.map { _ in Set(matchingTrips.map { NearbyBusPlanner.trimmedNumber($0.number) }) }
        let matchingLive = live.filter {
            guard $0.date > start, $0.date < end, BusRouteFilterMenu.matches($0.route, filter: route) else { return false }
            guard let directionTripNumbers else { return true }
            return $0.tripNumber.map { directionTripNumbers.contains(NearbyBusPlanner.trimmedNumber($0)) } ?? false
        }
        return NearbyBusPlanner.buses(stops: [stop], trips: matchingTrips, live: [stop.code: matchingLive],
                                     now: start, horizon: end.timeIntervalSince(start),
                                     departureLimit: .max) {
            GOStopSearchCatalog.shared.entry(forCode: $0)?.name ?? $0
        }
    }

    /// Startup and the Buses tab share the same in-flight nearby request.
    func load(near location: CLLocation, route: String? = nil, now: Date = Date(),
              reuseFreshResult: Bool = false) async {
        guard !Task.isCancelled else { return }
        if let pendingNearbyLoad, route == pendingNearbyLoad.route,
           location.distance(from: pendingNearbyLoad.location) <= 1_000 {
            await pendingNearbyLoad.task.value
            return
        }
        if reuseFreshResult, !failed, route == loadedRoute, let loadedLocation, let lastUpdated,
           location.distance(from: loadedLocation) <= 1_000, now.timeIntervalSince(lastUpdated) < 60 {
            return
        }
        pendingNearbyLoad?.task.cancel()
        let id = UUID()
        let task = Task { await loadNearby(near: location, route: route, now: now) }
        pendingNearbyLoad = (id, location, route, task)
        await task.value
        if pendingNearbyLoad?.id == id { pendingNearbyLoad = nil }
    }

    private func loadNearby(near location: CLLocation, route: String?, now: Date) async {
        let id = UUID()
        loadID = id
        isLoading = true
        failed = false
        defer {
            if loadID == id {
                nearbyDeparturesArePartial = false
                isLoading = false
            }
        }
        // Old rows would carry the wrong distances after a move.
        if (loadedLocation.map { $0.distance(from: location) > 1_000 } ?? false) || loadedRoute != route {
            buses = []
            lastUpdated = nil
        }
        loadedLocation = location
        loadedRoute = route
        nearbyDeparturesArePartial = lastUpdated == nil && !buses.isEmpty

        let catalog = GOStopSearchCatalog.shared
        if catalog.isEmpty { await catalog.refreshIfNeeded() }
        guard loadID == id, !Task.isCancelled else { return }
        let stops = await Task.detached(priority: .userInitiated) {
            Array(NearbyBusPlanner.stops(near: location, entries: catalog.entries) {
                GOStopCoordinateDirectory.coordinate(forCode: $0)
            }.prefix(route == nil ? 40 : 300))
        }.value
        guard loadID == id, !Task.isCancelled else { return }
        if route == nil, closestStop == nil || !stops.contains(where: { $0.code == closestStop?.code }) { closestStop = stops.first }
        guard !stops.isEmpty else {
            buses = []
            lastUpdated = now
            return
        }

        async let timetable = loadTimetable(now: now)
        // Show something before the timetable arrives.
        if buses.isEmpty {
            let early = await loadLive(Array(stops.prefix(NearbyBusPlanner.maxStops)))
            guard loadID == id, !Task.isCancelled else { return }
            let rows = plan(stops, [], early, now, route)
            if !rows.isEmpty {
                nearbyDeparturesArePartial = true
                buses = rows
            }
        }
        let trips = await timetable
        guard loadID == id, !Task.isCancelled else { return }
        let scheduled = plan(stops, trips ?? [], [:], now, route)
        var targets: [NearbyBusStop] = []
        for bus in scheduled where !targets.contains(bus.stop) { targets.append(bus.stop) }
        if targets.isEmpty { targets = Array(stops.prefix(NearbyBusPlanner.maxStops)) }
        let live = await loadLive(targets)
        guard loadID == id, !Task.isCancelled else { return }
        let rows = plan(stops, trips ?? [], live, now, route)
        failed = rows.isEmpty && trips == nil
        nearbyDeparturesArePartial = false
        if !failed { buses = rows; lastUpdated = now }
        if route == nil { closestStop = rows.first?.stop ?? stops.first }
    }

    /// Just the closest stop, for when a trip is already on screen.
    func findClosestStop(near location: CLLocation) async {
        let catalog = GOStopSearchCatalog.shared
        let stop = await Task.detached(priority: .userInitiated) {
            NearbyBusPlanner.stops(near: location, entries: catalog.entries) {
                GOStopCoordinateDirectory.coordinate(forCode: $0)
            }.first
        }.value
        guard !Task.isCancelled else { return }
        closestStop = stop
    }

    func cancel() {
        pendingNearbyLoad?.task.cancel()
        pendingNearbyLoad = nil
        loadID = UUID()
        nearbyDeparturesArePartial = false
        isLoading = false
    }

    private func plan(_ stops: [NearbyBusStop], _ trips: [BusRouteTrip],
                      _ live: [String: [NearbyLiveBus]], _ now: Date, _ route: String?) -> [NearbyBus] {
        let trips = trips.filter { BusRouteFilterMenu.matches($0.lineCode, filter: route) }
        let live = live.mapValues { $0.filter { BusRouteFilterMenu.matches($0.route, filter: route) } }
        func buses(within hours: Double) -> [NearbyBus] {
            NearbyBusPlanner.buses(stops: stops, trips: trips, live: live, now: now,
                                  horizon: 48 * 3600, firstDepartureHorizon: hours * 3600) {
                GOStopSearchCatalog.shared.entry(forCode: $0)?.name ?? $0
            }
        }
        // Only reach for the morning's buses when nothing leaves soon.
        let soon = buses(within: 3)
        return soon.isEmpty ? buses(within: 12) : soon
    }

    private func loadTimetable(now: Date) async -> [BusRouteTrip]? {
        let calendar = Self.serviceCalendar
        var days = [now]
        // Last night's buses run past midnight. Later departures can be on tomorrow's timetable.
        if calendar.component(.hour, from: now) < 5,
           let yesterday = calendar.date(byAdding: .day, value: -1, to: now) { days.append(yesterday) }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) { days.append(tomorrow) }
        var trips: [BusRouteTrip]?
        for day in days {
            if let found = try? await GOBusGTFSSchedule.shared.trips(on: day) { trips = (trips ?? []) + found }
        }
        return trips
    }

    private func loadLive(_ stops: [NearbyBusStop]) async -> [String: [NearbyLiveBus]] {
        await withTaskGroup(of: (String, [NearbyLiveBus]).self) { group in
            for stop in stops {
                group.addTask { [service] in
                    guard let response = try? await service.getNextService(stopCode: stop.code) else { return (stop.code, []) }
                    let buses = await StationDetailViewModel.busConnections(from: response.nextService)
                    return (stop.code, buses.map {
                        NearbyLiveBus(route: $0.route, destination: $0.destination, date: $0.departure,
                                      gate: $0.platform, tripNumber: $0.tripNumber)
                    })
                }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }
}
