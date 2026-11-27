import Foundation
import CoreLocation

/// Geometry for the actual vehicles in a search result, in passenger order.
@MainActor
enum SearchJourneyMap {
    struct Segment: Identifiable {
        let id: String
        let coordinates: [CLLocationCoordinate2D]
        let lineCode: String?
        var walking = false
        /// A lift to or from a stop.
        var riding = false
    }

    static func legs(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> [GoViewModel.JourneyLeg] {
        if let legs = TripDetailJourney.legs(trip: trip, from: from, to: to), !legs.isEmpty { return legs }
        return [.init(mode: trip.mode, lineCode: trip.lineCode, lineName: trip.lineName, tripNumber: trip.tripNumber,
                      boardStopCode: from.stopCode, boardStopName: from.displayName,
                      alightStopCode: to.stopCode, alightStopName: to.displayName,
                      departDate: trip.departDate, arriveDate: trip.arrivalDate,
                      intermediateStops: (trip.timelineStops ?? []).filter { !$0.isNotStopping }.dropFirst().dropLast().map {
                          .init(code: $0.code, name: $0.name, time: $0.time, isMajor: $0.isMajor)
                      })]
    }

    /// Until (or unless) GTFS has the bus's shape, draw it stop to stop. Needs a stop in
    /// between: one straight line across town would be misleading.
    private static func throughStops(_ codes: [String]) -> [CLLocationCoordinate2D] {
        let points = codes.compactMap { GOStopCoordinateDirectory.coordinate(forCode: $0) }
            .map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        return points.count >= 3 ? points : []
    }

    static func segments(legs: [GoViewModel.JourneyLeg], busPaths: [String: [CLLocationCoordinate2D]] = [:]) -> [Segment] {
        var result: [Segment] = []
        var previousEnd: CLLocationCoordinate2D?
        for leg in legs {
            let stops = [leg.boardStopCode].compactMap { $0 } + leg.intermediateStops.map(\.code)
                + [leg.alightStopCode].compactMap { $0 }
            let fallback = stops.compactMap { code -> CLLocationCoordinate2D? in
                guard let station = GOStation.station(forStopCode: code), station.hasCoordinates else { return nil }
                return .init(latitude: station.latitude, longitude: station.longitude)
            }
            let coordinates = leg.mode == .train
                ? GORailTrackShapes.corridorCoordinates(lineCode: leg.lineCode,
                    fromCode: leg.boardStopCode ?? "", toCode: leg.alightStopCode ?? "", fallback: fallback)
                : busPaths[leg.id] ?? throughStops(stops)
            guard coordinates.count >= 2 else { previousEnd = nil; continue }
            if let last = previousEnd, let first = coordinates.first,
               GORailTrackShapes.distanceMeters(last, first) > 20 {
                result.append(.init(id: "walk-\(leg.id)", coordinates: [last, first], lineCode: nil, walking: true))
            }
            result.append(.init(id: leg.id, coordinates: coordinates, lineCode: leg.lineCode))
            previousEnd = coordinates.last
        }
        return result
    }
}

/// Official GTFS shapes for bus legs. Never substitutes a straight endpoint chord.
enum GOBusMapGeometry {
    struct Request: Sendable {
        let id: String
        let number: String
        let line: String
        let date: Date
        let from: String
        let to: String
    }

    nonisolated static func paths(data: Data, requests: [Request]) throws -> [String: [CLLocationCoordinate2D]] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("feed.zip")
        try data.write(to: file)
        guard let archive = UPZipArchive(url: file) else { throw APIError.noData }
        let required: Set<String> = ["trips.txt", "routes.txt", "stops.txt", "shapes.txt", "calendar.txt", "calendar_dates.txt"]
        for entry in archive.entries where required.contains(URL(fileURLWithPath: entry.path).lastPathComponent) {
            try archive.extract(entry, to: directory.appendingPathComponent(URL(fileURLWithPath: entry.path).lastPathComponent))
        }
        func rows(_ name: String, visit: @escaping ([String: String]) -> Void) throws {
            let file = directory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            let text = try String(contentsOf: file, encoding: .utf8)
            var headers: [String] = []
            text.enumerateLines { line, _ in
                let values = UPExpressService.parseCSVLine(line)
                if headers.isEmpty { headers = values.map { $0.replacingOccurrences(of: "\u{FEFF}", with: "") } }
                else { visit(Dictionary(zip(headers, values), uniquingKeysWith: { first, _ in first })) }
            }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        let formatter = DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyyMMdd"
        var activeByDay: [String: Set<String>] = [:]
        for request in requests {
            var days = [request.date]
            if calendar.component(.hour, from: request.date) < 4,
               let previous = calendar.date(byAdding: .day, value: -1, to: request.date) { days.append(previous) }
            for date in days {
                let day = formatter.string(from: date)
                guard activeByDay[day] == nil else { continue }
                let weekday = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"][calendar.component(.weekday, from: date) - 1]
                var active: Set<String> = []
                try rows("calendar.txt") { row in
                    if let service = row["service_id"], row[weekday] == "1",
                       (row["start_date"] ?? "") <= day, (row["end_date"] ?? "") >= day { active.insert(service) }
                }
                try rows("calendar_dates.txt") { row in
                    guard row["date"] == day, let service = row["service_id"] else { return }
                    if row["exception_type"] == "1" { active.insert(service) }
                    else if row["exception_type"] == "2" { active.remove(service) }
                }
                activeByDay[day] = active
            }
        }
        var routes: [String: String] = [:]
        try rows("routes.txt") { row in
            if row["route_type"] == "3", let id = row["route_id"] { routes[id] = row["route_short_name"] }
        }
        var shapeForRequest: [String: String] = [:]
        var serviceForRequest: [String: String] = [:]
        try rows("trips.txt") { row in
            guard let id = row["trip_id"], let shape = row["shape_id"], !shape.isEmpty,
                  let base = routes[row["route_id"] ?? ""], let service = row["service_id"] else { return }
            let number = String(id.split(separator: "-").last ?? Substring(id))
            let variant = row["route_variant"].flatMap { $0.isEmpty ? nil : $0 } ?? base
            for request in requests where request.number == number && (request.line == variant || request.line == base) {
                let today = formatter.string(from: request.date)
                let previous = calendar.date(byAdding: .day, value: -1, to: request.date).map { formatter.string(from: $0) } ?? ""
                let isToday = activeByDay[today]?.contains(service) == true
                let isPrevious = calendar.component(.hour, from: request.date) < 4 && activeByDay[previous]?.contains(service) == true
                if isToday || (isPrevious && serviceForRequest[request.id] == nil) {
                    shapeForRequest[request.id] = shape
                    serviceForRequest[request.id] = service
                }
            }
        }
        var stops: [String: CLLocationCoordinate2D] = [:]
        let codes = Set(requests.flatMap { [$0.from, $0.to] })
        try rows("stops.txt") { row in
            guard let code = row["stop_id"], codes.contains(code),
                  let lat = row["stop_lat"].flatMap(Double.init), let lon = row["stop_lon"].flatMap(Double.init) else { return }
            let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            if CLLocationCoordinate2DIsValid(coordinate) { stops[code] = coordinate }
        }
        let wanted = Set(shapeForRequest.values)
        var points: [String: [(Int, CLLocationCoordinate2D)]] = [:]
        if !wanted.isEmpty {
            try rows("shapes.txt") { row in
                guard let id = row["shape_id"], wanted.contains(id), let sequence = row["shape_pt_sequence"].flatMap(Int.init),
                      let lat = row["shape_pt_lat"].flatMap(Double.init), let lon = row["shape_pt_lon"].flatMap(Double.init) else { return }
                let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                if CLLocationCoordinate2DIsValid(coordinate) { points[id, default: []].append((sequence, coordinate)) }
            }
        }
        var result: [String: [CLLocationCoordinate2D]] = [:]
        for request in requests {
            guard let shape = shapeForRequest[request.id], let points = points[shape],
                  let from = stops[request.from], let to = stops[request.to] else { continue }
            let clipped = clip(points.sorted { $0.0 < $1.0 }.map(\.1), from: from, to: to)
            if clipped.count >= 2 { result[request.id] = clipped }
        }
        return result
    }

    nonisolated static func stopCoordinates(data: Data) throws -> [String: CLLocationCoordinate2D] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let zipURL = directory.appendingPathComponent("feed.zip")
        try data.write(to: zipURL)
        guard let archive = UPZipArchive(url: zipURL),
              let entry = archive.entries.first(where: { URL(fileURLWithPath: $0.path).lastPathComponent == "stops.txt" }) else { return [:] }
        let file = directory.appendingPathComponent("stops.txt")
        try archive.extract(entry, to: file)
        let text = try String(contentsOf: file, encoding: .utf8)
        var headers: [String] = []
        var coordinates: [String: CLLocationCoordinate2D] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let values = UPExpressService.parseCSVLine(String(line))
            if headers.isEmpty { headers = values.map { $0.replacingOccurrences(of: "\u{FEFF}", with: "") }; continue }
            let row = Dictionary(zip(headers, values), uniquingKeysWith: { first, _ in first })
            guard let code = row["stop_id"], let lat = row["stop_lat"].flatMap(Double.init),
                  let lon = row["stop_lon"].flatMap(Double.init) else { continue }
            let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            if CLLocationCoordinate2DIsValid(coordinate) { coordinates[code] = coordinate }
        }
        return coordinates
    }

    /// Find the best ordered boarding/alighting pair, including loop-shaped routes.
    nonisolated static func clip(_ points: [CLLocationCoordinate2D], from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> [CLLocationCoordinate2D] {
        guard points.count >= 2 else { return [] }
        func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
            CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
        }
        var bestFrom = 0
        var startDistance = distance(points[0], from)
        var best: (start: Int, end: Int, score: Double)?
        for end in 1..<points.count {
            let score = startDistance + distance(points[end], to)
            if best == nil || score < best!.score { best = (bestFrom, end, score) }
            let candidate = distance(points[end], from)
            if candidate < startDistance { bestFrom = end; startDistance = candidate }
        }
        guard let best, distance(points[best.start], from) < 750, distance(points[best.end], to) < 750 else { return [] }
        return Array(points[best.start...best.end])
    }
}
