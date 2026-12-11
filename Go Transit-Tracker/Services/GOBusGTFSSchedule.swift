import Foundation
import CoreLocation

/// Metrolinx's official GTFS timetable fills service days missing from OpenData,
/// including holiday schedules. Bus and rail timetables share the official feed.
actor GOBusGTFSSchedule {
    static let shared = GOBusGTFSSchedule()
    private static let feedURL = URL(string: "https://assets.metrolinx.com/raw/upload/Documents/Metrolinx/Open%20Data/GO-GTFS.zip")!
    private var byDate: [String: [BusRouteTrip]] = [:]
    private var download: Task<Data, Error>?
    private var raptorByDate: [String: RaptorPlanner.Network] = [:]
    private var raptorBuilds: [String: Task<RaptorPlanner.Network, Error>] = [:]
    /// In-flight day parses. Concurrent callers (each bus line, the rail
    /// timetable, overlapping searches) share one parse of the 15 MB zip instead
    /// of each starting their own (docs/perf/trip-detail-hang-2026-11.md).
    private var tripParses: [String: Task<[BusRouteTrip], Error>] = [:]
    /// The one road-shape scan in progress, and the requests waiting for the next
    /// one. Requests that arrive mid-scan are batched into a single follow-up scan.
    private var mapScan: Task<MapScanResult, Never>?
    private var pendingMapRequests: [String: GOBusMapGeometry.Request] = [:]

    private struct MapScanResult: Sendable {
        let keys: Set<String>
        let failed: Bool
    }

    typealias FeedLoader = @Sendable () async throws -> Data
    typealias TripParser = @Sendable (_ data: Data, _ date: Date, _ rail: Bool) throws -> [BusRouteTrip]
    typealias PathScanner = @Sendable (_ data: Data, _ requests: [GOBusMapGeometry.Request]) throws -> [String: [CLLocationCoordinate2D]]
    typealias FeedFetcher = @Sendable (_ request: URLRequest) async throws -> (Data, URLResponse)

    /// A cached feed is used as-is for a day, and for up to a week while a newer
    /// one downloads in the background. Only a missing or week-old feed waits.
    static let freshFeedAge: TimeInterval = 24 * 3600
    static let usableFeedAge: TimeInterval = 7 * 24 * 3600

    /// Test seams; the app uses the cached Metrolinx zip and the real parsers.
    private let loadFeed: FeedLoader?
    private let parseTrips: TripParser
    private let scanPaths: PathScanner
    private let fetchFeed: FeedFetcher
    private let cacheFile: URL

    init(
        loadFeed: FeedLoader? = nil,
        parseTrips: @escaping TripParser = { try GOBusGTFSSchedule.parse(data: $0, date: $1, rail: $2) },
        scanPaths: @escaping PathScanner = { try GOBusMapGeometry.paths(data: $0, requests: $1) },
        fetchFeed: @escaping FeedFetcher = { try await URLSession.shared.data(for: $0) },
        cacheFile: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("go-bus-gtfs.zip")
    ) {
        self.loadFeed = loadFeed
        self.parseTrips = parseTrips
        self.scanPaths = scanPaths
        self.fetchFeed = fetchFeed
        self.cacheFile = cacheFile
    }

    func trips(on date: Date, rail: Bool = false) async throws -> [BusRouteTrip] {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "yyyyMMdd"
        let key = formatter.string(from: date) + (rail ? "-rail" : "-bus")
        if let cached = byDate[key] { return cached }
        if let parsing = tripParses[key] { return try await parsing.value }
        let parseTrips = parseTrips
        let parse = Task<[BusRouteTrip], Error> {
            let data = try await feedData()
            return try await Task.detached(priority: .userInitiated) {
                try parseTrips(data, date, rail)
            }.value
        }
        tripParses[key] = parse
        defer { tripParses[key] = nil }
        let trips = try await parse.value
        if byDate.count >= 3 { byDate.removeAll() }
        byDate[key] = trips
        return trips
    }

    /// Builds today's RAPTOR network ahead of the first search, only from a cached
    /// feed under a day old: a prewarm never downloads.
    nonisolated static func prewarmToday() {
        Task.detached(priority: .utility) { await shared.prewarmNetworkIfCached(on: Date()) }
    }

    /// Whether a prewarm ran a build (for tests).
    @discardableResult
    func prewarmNetworkIfCached(on date: Date) async -> Bool {
        guard loadFeed == nil,
              let modified = (try? FileManager.default.attributesOfItem(atPath: cacheFile.path))?[.modificationDate] as? Date,
              Date().timeIntervalSince(modified) < Self.freshFeedAge else { return false }
        _ = try? await raptorNetwork(on: date)
        return true
    }

    /// The RAPTOR network (rail + bus) for one Toronto service day, built off the
    /// main thread from the same cached zip. About 0.75 s to build; kept for up to 3 days.
    func raptorNetwork(on date: Date) async throws -> RaptorPlanner.Network {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "yyyyMMdd"
        let key = formatter.string(from: date)
        if let cached = raptorByDate[key] { return cached }
        if let building = raptorBuilds[key] { return try await building.value }
        // Registered before the feed read, so a second caller joins this build.
        let build = Task<RaptorPlanner.Network, Error> {
            let data = try await feedData()
            return try await Task.detached(priority: .userInitiated) {
                try RaptorPlanner.network(gtfsZip: data, serviceDate: date)
            }.value
        }
        raptorBuilds[key] = build
        defer { raptorBuilds[key] = nil }
        let network = try await build.value
        if raptorByDate.count >= 3 { raptorByDate.removeAll() }
        raptorByDate[key] = network
        return network
    }

    private var mapPaths: [String: [CLLocationCoordinate2D]] = [:]

    func mapPaths(for requests: [GOBusMapGeometry.Request]) async throws -> [String: [CLLocationCoordinate2D]] {
        let wanted = Set(requests.map(Self.mapKey))
        for request in requests where mapPaths[Self.mapKey(request)] == nil {
            pendingMapRequests[Self.mapKey(request)] = request
        }
        // One zip scan at a time. Each scan takes every request pending when it
        // starts, so callers that arrive mid-scan share the next scan.
        while wanted.contains(where: { mapPaths[$0] == nil }) {
            let scan: Task<MapScanResult, Never>
            if let running = mapScan {
                scan = running
            } else {
                for request in requests where mapPaths[Self.mapKey(request)] == nil {
                    pendingMapRequests[Self.mapKey(request)] = request
                }
                guard let started = startMapScan() else { break }
                scan = started
            }
            let result = await scan.value
            if result.failed, !result.keys.isDisjoint(with: wanted) { throw APIError.noData }
        }
        return Dictionary(requests.map { ($0.id, mapPaths[Self.mapKey($0)] ?? []) }, uniquingKeysWith: { first, _ in first })
    }

    private static func mapKey(_ request: GOBusMapGeometry.Request) -> String {
        "\(request.id)|\(Int(request.date.timeIntervalSince1970))"
    }

    /// Starts a scan for the pending requests (one per shape ID; repeats wait for the next scan).
    private func startMapScan() -> Task<MapScanResult, Never>? {
        var batch: [String: GOBusMapGeometry.Request] = [:]
        var ids = Set<String>()
        for (key, request) in pendingMapRequests.sorted(by: { $0.key < $1.key })
        where mapPaths[key] == nil && ids.insert(request.id).inserted {
            batch[key] = request
        }
        for key in batch.keys { pendingMapRequests[key] = nil }
        guard !batch.isEmpty else { return nil }
        let requests = Array(batch.values)
        let scanPaths = scanPaths
        let scan = Task<MapScanResult, Never> {
            guard let data = try? await feedData() else {
                mapScan = nil
                return MapScanResult(keys: Set(batch.keys), failed: true)
            }
            let found = (try? await Task.detached(priority: .utility) {
                try scanPaths(data, requests)
            }.value) ?? [:]
            if mapPaths.count > 64 { mapPaths.removeAll() }
            for (key, request) in batch { mapPaths[key] = found[request.id] ?? [] }
            // Cleared by the scan itself, before its value resolves: a waiter
            // re-checking `mapScan` must never see a finished scan, or its
            // `await scan.value` returns at once and it spins on the actor.
            mapScan = nil
            return MapScanResult(keys: Set(batch.keys), failed: false)
        }
        mapScan = scan
        return scan
    }

    private var historyStopCoordinates: [String: CLLocationCoordinate2D] = [:]
    private var lastHistoryStopAttempt: Date?
    private var historyStopsTask: Task<[String: CLLocationCoordinate2D], Never>?

    /// Road-shape distance when available, otherwise an estimate through served bus stops.
    func historyBusDistance(legs: [GoViewModel.JourneyLeg]) async -> Double? {
        let buses = legs.filter { $0.mode == .bus }
        guard !buses.isEmpty else { return 0 }
        if historyStopCoordinates.isEmpty {
            let task: Task<[String: CLLocationCoordinate2D], Never>
            if let loading = historyStopsTask {
                task = loading
            } else {
                guard lastHistoryStopAttempt.map({ Date().timeIntervalSince($0) > 300 }) ?? true else { return nil }
                lastHistoryStopAttempt = Date()
                task = Task {
                    guard let data = try? await feedData() else { return [:] }
                    return (try? await Task.detached(priority: .utility) {
                        try GOBusMapGeometry.stopCoordinates(data: data)
                    }.value) ?? [:]
                }
                historyStopsTask = task
            }
            historyStopCoordinates = await task.value
            historyStopsTask = nil
        }
        var metres = 0.0
        for leg in buses {
            let codes = [leg.boardStopCode].compactMap { $0 } + leg.intermediateStops.map(\.code)
                + [leg.alightStopCode].compactMap { $0 }
            let key = "\(leg.id)|\(Int((leg.departDate ?? .distantPast).timeIntervalSince1970))"
            let road = mapPaths[key] ?? []
            if road.count < 2 {
                guard let from = leg.boardStopCode, let to = leg.alightStopCode,
                      historyStopCoordinates[from] != nil, historyStopCoordinates[to] != nil else { return nil }
            }
            let coordinates = road.count >= 2 ? road : codes.compactMap { historyStopCoordinates[$0] }
            guard coordinates.count >= 2 else { return nil }
            metres += zip(coordinates, coordinates.dropFirst()).reduce(0) { sum, pair in
                sum + CLLocation(latitude: pair.0.latitude, longitude: pair.0.longitude)
                    .distance(from: CLLocation(latitude: pair.1.latitude, longitude: pair.1.longitude))
            }
        }
        return metres / 1000
    }

    /// The cached feed (refreshed as `feedData` does), for indexes built outside this actor.
    func sharedFeedData() async throws -> Data { try await feedData() }

    private func feedData() async throws -> Data {
        if let loadFeed {
            if let download { return try await download.value }
            let task = Task<Data, Error> { try await loadFeed() }
            download = task
            defer { download = nil }
            return try await task.value
        }
        let file = cacheFile
        // Read from disk each time: URL resource values are cached on the URL and
        // would keep reporting the date from before a refresh.
        let modified = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        let age = modified.map { Date().timeIntervalSince($0) }
        if let age, age < Self.freshFeedAge, let cached = try? Data(contentsOf: file) {
            return cached
        }
        // Stale but usable: plan with it now, and refresh it for the next search.
        // A search in progress keeps the network it built from this copy.
        if let age, age < Self.usableFeedAge, let cached = try? Data(contentsOf: file) {
            _ = startFeedDownload(to: file, modified: modified)
            return cached
        }
        return try await startFeedDownload(to: file, modified: modified).value
    }

    /// The one feed download in progress, started if needed.
    private func startFeedDownload(to file: URL, modified: Date?) -> Task<Data, Error> {
        if let download { return download }
        let fetchFeed = fetchFeed
        let task = Task<Data, Error> {
            // Cleared before the value resolves, so the next caller starts fresh.
            defer { download = nil }
            var request = URLRequest(url: Self.feedURL)
            request.timeoutInterval = 30
            // The ~15 MB feed changes about weekly; ask before downloading it again.
            if let modified {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = TimeZone(identifier: "GMT")
                formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
                request.setValue(formatter.string(from: modified), forHTTPHeaderField: "If-Modified-Since")
                request.cachePolicy = .reloadIgnoringLocalCacheData
            }
            do {
                let (data, response) = try await fetchFeed(request)
                guard let http = response as? HTTPURLResponse else { throw APIError.noData }
                if http.statusCode == 304, let cached = try? Data(contentsOf: file) {
                    try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
                    return cached
                }
                guard http.statusCode == 200 else { throw APIError.noData }
                try data.write(to: file, options: .atomic)
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
                return data
            } catch {
                if let cached = try? Data(contentsOf: file) { return cached }
                throw error
            }
        }
        download = task
        return task
    }

    nonisolated static func parse(data: Data, date: Date, rail: Bool = false) throws -> [BusRouteTrip] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let zipURL = directory.appendingPathComponent("feed.zip")
        try data.write(to: zipURL)
        guard let archive = UPZipArchive(url: zipURL) else { throw APIError.noData }
        let required: Set<String> = ["routes.txt", "trips.txt", "stop_times.txt", "calendar_dates.txt", "calendar.txt"]
        for entry in archive.entries where required.contains(URL(fileURLWithPath: entry.path).lastPathComponent) {
            try archive.extract(entry, to: directory.appendingPathComponent(URL(fileURLWithPath: entry.path).lastPathComponent))
        }
        func csv(_ name: String, visit: ([String: String]) -> Void) throws {
            guard FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) else { return }
            let text = try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
            var headers: [String] = []
            for line in text.split(whereSeparator: \.isNewline) {
                let values = UPExpressService.parseCSVLine(String(line))
                if headers.isEmpty {
                    headers = values.map { $0.replacingOccurrences(of: "\u{FEFF}", with: "") }
                } else {
                    visit(Dictionary(uniqueKeysWithValues: zip(headers, values).map { ($0, $1) }))
                }
            }
        }
        return try parseTables(date: date, rail: rail, csv: csv, stopTimesURL: directory.appendingPathComponent("stop_times.txt"))
    }

    nonisolated private static func parseTables(date: Date, rail: Bool,
        csv: (String, ([String: String]) -> Void) throws -> Void, stopTimesURL: URL) throws -> [BusRouteTrip] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        let day = calendar.startOfDay(for: date)
        let formatter = DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyyMMdd"
        let key = formatter.string(from: day)
        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        let weekday = weekdays[calendar.component(.weekday, from: day) - 1]
        var active = Set<String>()
        try csv("calendar.txt") { row in
            if let service = row["service_id"], row[weekday] == "1",
               (row["start_date"] ?? "") <= key, (row["end_date"] ?? "") >= key { active.insert(service) }
        }
        try csv("calendar_dates.txt") { row in
            guard row["date"] == key, let service = row["service_id"] else { return }
            if row["exception_type"] == "1" { active.insert(service) }
            else if row["exception_type"] == "2" { active.remove(service) }
        }
        guard !active.isEmpty else { return [] }
        var routes: [String: String] = [:]
        try csv("routes.txt") { row in
            if row["route_type"] == (rail ? "2" : "3"), let id = row["route_id"], let code = row["route_short_name"] { routes[id] = code }
        }
        var trips: [String: (route: String, number: String, direction: String, display: String?)] = [:]
        try csv("trips.txt") { row in
            guard active.contains(row["service_id"] ?? ""), let id = row["trip_id"],
                  let base = routes[row["route_id"] ?? ""] else { return }
            let variant = row["route_variant"].flatMap { $0.isEmpty ? nil : $0 } ?? base
            trips[id] = (variant, String(id.split(separator: "-").last ?? Substring(id)), row["direction_id"] ?? "", row["trip_headsign"])
        }
        var stops: [String: [BusRouteStop]] = [:]
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let text = try String(contentsOf: stopTimesURL, encoding: .utf8)
        var columns: [String: Int] = [:]
        text.enumerateLines { line, _ in
            // The fields used here precede stop_headsign (which may contain commas).
            let values = line.split(separator: ",", omittingEmptySubsequences: false)
            if columns.isEmpty {
                columns = Dictionary(uniqueKeysWithValues: values.enumerated().map {
                    (String($0.element).replacingOccurrences(of: "\u{FEFF}", with: ""), $0.offset)
                })
                return
            }
            func value(_ name: String) -> String? {
                guard let index = columns[name], index < values.count else { return nil }
                return String(values[index]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
            guard let id = value("trip_id"), trips[id] != nil, let code = value("stop_id"),
                  let order = value("stop_sequence").flatMap(Int.init),
                  let raw = value("departure_time"), let seconds = transitSeconds(raw) else { return }
            // Pickup-only / dropoff-only stops still belong to the passenger pattern.
            // Stops explicitly forbidding both are operational timing points.
            let pickupAllowed = value("pickup_type") != "1"
            let dropOffAllowed = value("drop_off_type") != "1"
            guard pickupAllowed || dropOffAllowed else { return }
            let time = formatter.string(from: day.addingTimeInterval(Double(seconds)))
            let arrivalTime: String? = value("arrival_time").flatMap(transitSeconds).flatMap { arrival in
                arrival == seconds ? nil : formatter.string(from: day.addingTimeInterval(Double(arrival)))
            }
            stops[id, default: []].append(.init(code: code, order: order, time: time, sortingTime: time,
                                                isMajor: false, pickupAllowed: pickupAllowed,
                                                dropOffAllowed: dropOffAllowed, arrivalTime: arrivalTime))
        }
        return trips.compactMap { id, trip in
            guard let pattern = stops[id], pattern.count >= 2 else { return nil }
            return BusRouteTrip(lineCode: trip.route, direction: trip.direction, type: rail ? "T" : "B", number: trip.number,
                display: trip.display, stops: pattern.sorted { $0.order < $1.order })
        }
    }

    nonisolated static func railJourneys(_ trips: [BusRouteTrip], from: String, to: String) -> ScheduleJourneyResponse {
        let services = trips.compactMap { trip -> JourneyService? in
            guard trip.type == "T",
                  let origin = trip.stops.firstIndex(where: { $0.code == from }),
                  let destination = trip.stops.firstIndex(where: { $0.code == to }),
                  origin < destination else { return nil }
            let stops = trip.stops.map { stop in
                JourneyStop(code: stop.code, stopName: nil, publicStopName: nil, name: nil,
                    locationName: nil, status: nil, order: stop.order, time: stop.time,
                    sortingTime: stop.sortingTime, isMajor: stop.isMajor)
            }
            let train = JourneyTrip(number: trip.number, display: trip.display, line: trip.lineCode,
                direction: trip.direction, type: "T", stops: JourneyStopsContainer(stop: stops))
            return JourneyService(colour: nil, type: "T", direction: trip.direction, code: trip.lineCode,
                startTime: trip.stops[origin].time, endTime: trip.stops[destination].time,
                duration: nil, accessible: nil, trips: JourneyTripsContainer(trip: [train]))
        }
        return ScheduleJourneyResponse(schJourneys: [SchJourney(date: nil, time: nil, to: to,
            from: from, services: services)])
    }

    nonisolated static func transitSeconds(_ raw: String) -> Int? {
        let parts = raw.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3, parts[0] >= 0, (0..<60).contains(parts[1]), (0..<60).contains(parts[2]) else { return nil }
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }
}
