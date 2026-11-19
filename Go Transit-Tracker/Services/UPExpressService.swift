//
//  UPExpressService.swift
//  Go Transit-Tracker
//
//  Isolated UP Express networking: static UP-GTFS.zip (cached with ETag) plus
//  GTFS-RT JSON feeds for TripUpdates, VehiclePosition, and Alerts.
//  GO Schedule / NextService do not return UP journeys — do not use them here.
//

import Foundation
import zlib
import os

@MainActor
final class UPExpressService {
    static let shared = UPExpressService()

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? AppBranding.loggerSubsystem,
        category: "UPExpressService"
    )

    private static let gtfsURL = URL(
        string: "https://assets.metrolinx.com/raw/upload/Documents/Metrolinx/Open%20Data/UP-GTFS.zip"
    )!

    private let fileManager = FileManager.default
    private var cachedSnapshot: UPGTFSSnapshot?
    private var inFlightGTFS: Task<UPGTFSSnapshot, Error>?

    // MARK: - Public API

    /// Returns a parsed GTFS snapshot, refreshing from the network when stale or forced.
    func loadSchedule(forceRefresh: Bool = false) async throws -> UPGTFSSnapshot {
        // A snapshot warmed from disk at launch may be stale; only short-circuit
        // on a fresh one so the usual 12 h refresh still happens.
        if !forceRefresh, let cachedSnapshot,
           Date().timeIntervalSince(cachedSnapshot.downloadedAt) < 12 * 3600 {
            return cachedSnapshot
        }

        if !forceRefresh, cachedSnapshot == nil, let disk = await loadSnapshotFromDiskOffMain() {
            cachedSnapshot = disk
            if Date().timeIntervalSince(disk.downloadedAt) < 12 * 3600 {
                return disk
            }
        }

        if let inFlightGTFS {
            return try await inFlightGTFS.value
        }

        let task = Task { @MainActor in
            try await self.downloadAndParseGTFS()
        }
        inFlightGTFS = task
        defer { inFlightGTFS = nil }

        let snapshot = try await task.value
        cachedSnapshot = snapshot
        return snapshot
    }

    /// Loads the saved timetable into memory (off the main thread) without
    /// touching the network, so the first UP Express open skips the disk decode.
    func warmFromDisk() async {
        guard cachedSnapshot == nil, let disk = await loadSnapshotFromDiskOffMain(),
              cachedSnapshot == nil else { return }
        cachedSnapshot = disk
    }

    func fetchTripUpdates() async throws -> UPGtfsRealtimeFeed {
        try await fetchRealtimeFeed(path: "/UP/Gtfs/Feed/TripUpdates")
    }

    func fetchVehiclePositions() async throws -> UPGtfsRealtimeFeed {
        try await fetchRealtimeFeed(path: "/UP/Gtfs/Feed/VehiclePosition")
    }

    func fetchAlerts() async throws -> UPGtfsRealtimeFeed {
        try await fetchRealtimeFeed(path: "/UP/Gtfs/Feed/Alerts")
    }

    /// Builds live overlays keyed by trip_id from a TripUpdates feed.
    func overlays(from feed: UPGtfsRealtimeFeed) -> [String: UPLiveTripOverlay] {
        Self.overlays(from: feed)
    }

    /// Pure feed parsing — safe from background Live Activity refresh paths.
    nonisolated static func overlays(from feed: UPGtfsRealtimeFeed) -> [String: UPLiveTripOverlay] {
        var result: [String: UPLiveTripOverlay] = [:]
        for entity in feed.entity ?? [] {
            guard let update = entity.tripUpdate,
                  let tripID = update.trip?.tripID ?? entity.id else { continue }

            let relationship = (update.trip?.scheduleRelationship ?? "").uppercased()
            let isCancelled = relationship == "CANCELED" || relationship == "CANCELLED"

            var predicted: [String: Date] = [:]
            var maxAbsDelay = 0
            for stu in update.stopTimeUpdate ?? [] {
                guard let stopID = stu.stopID else { continue }
                let event = stu.departure ?? stu.arrival
                if let epoch = event?.time {
                    predicted[stopID] = Date(timeIntervalSince1970: TimeInterval(epoch))
                }
                if let delay = event?.delay {
                    maxAbsDelay = abs(delay) > abs(maxAbsDelay) ? delay : maxAbsDelay
                }
            }

            if let tripDelay = update.delay, abs(tripDelay) > abs(maxAbsDelay) {
                maxAbsDelay = tripDelay
            }

            result[tripID] = UPLiveTripOverlay(
                tripID: tripID,
                delaySeconds: maxAbsDelay,
                isCancelled: isCancelled,
                vehicleLabel: update.vehicle?.label,
                predictedDepartByStop: predicted
            )
        }
        return result
    }

    /// Builds upcoming OD board rows for a from→to pair on the UP corridor.
    func boardTrips(
        snapshot: UPGTFSSnapshot,
        fromStopID: String,
        toStopID: String,
        overlays: [String: UPLiveTripOverlay],
        now: Date = Date(),
        serviceDate: Date? = nil,
        calendar: Calendar = .current
    ) -> [UPBoardTrip] {
        guard let direction = UPStation.direction(from: fromStopID, to: toStopID) else {
            return []
        }

        let serviceDay = calendar.startOfDay(for: serviceDate ?? now)
        let dayKey = Self.dayKey(for: serviceDay, calendar: calendar)
        let activeServices = Set(snapshot.serviceIDsByDate[dayKey] ?? [])
        guard !activeServices.isEmpty else { return [] }

        let stationsByID = Dictionary(uniqueKeysWithValues: snapshot.stations.map { ($0.stopID, $0) })
        var rows: [UPBoardTrip] = []

        for trip in snapshot.trips where trip.directionID == direction.rawValue {
            guard activeServices.contains(trip.serviceID) else { continue }
            guard let stopTimes = snapshot.stopTimesByTrip[trip.tripID], !stopTimes.isEmpty else { continue }
            guard let boardStop = stopTimes.first(where: { $0.stopID == fromStopID }),
                  let arriveStop = stopTimes.first(where: { $0.stopID == toStopID }),
                  boardStop.stopSequence < arriveStop.stopSequence else { continue }

            let scheduledDepart = Self.date(
                on: serviceDay,
                secondsFromMidnight: boardStop.departureSeconds,
                calendar: calendar
            )
            let scheduledArrive = Self.date(
                on: serviceDay,
                secondsFromMidnight: arriveStop.arrivalSeconds,
                calendar: calendar
            )
            let lookback = now.addingTimeInterval(-20 * 60)
            guard scheduledDepart >= lookback else { continue }

            let overlay = Self.overlay(for: trip.tripID, in: overlays)
            let predictedDepart = Self.predictedTime(
                stopID: fromStopID,
                scheduled: scheduledDepart,
                overlay: overlay
            )
            let predictedArrive = Self.predictedTime(
                stopID: toStopID,
                scheduled: scheduledArrive,
                overlay: overlay
            )

            if predictedDepart < now.addingTimeInterval(-2 * 60), overlay?.isCancelled != true {
                continue
            }

            let delaySeconds: Int = {
                if let overlay {
                    if let live = overlay.predictedDepartByStop[fromStopID] {
                        return Int(live.timeIntervalSince(scheduledDepart))
                    }
                    return overlay.delaySeconds
                }
                return 0
            }()

            let boardName = stationsByID[fromStopID]?.shortName
                ?? stationsByID[fromStopID]?.name
                ?? fromStopID
            let destTitle = stationsByID[toStopID]?.shortName
                ?? stationsByID[toStopID]?.name
                ?? direction.destinationTitle

            let timeline = stopTimes.map { stopTime -> GoViewModel.TimelineStop in
                let scheduled = Self.date(
                    on: serviceDay,
                    secondsFromMidnight: stopTime.departureSeconds,
                    calendar: calendar
                )
                let predicted = Self.predictedTime(
                    stopID: stopTime.stopID,
                    scheduled: scheduled,
                    overlay: overlay
                )
                let name = stationsByID[stopTime.stopID]?.name
                    ?? stationsByID[stopTime.stopID]?.shortName
                    ?? stopTime.stopID
                return GoViewModel.TimelineStop(
                    code: stopTime.stopID,
                    name: name,
                    time: predicted,
                    scheduledTime: scheduled,
                    actualTime: predicted == scheduled ? nil : predicted,
                    isMajor: true,
                    isPassed: predicted <= now
                )
            }

            rows.append(
                UPBoardTrip(
                    tripID: trip.tripID,
                    direction: direction,
                    boardStopID: fromStopID,
                    boardStopName: boardName,
                    arriveStopID: toStopID,
                    destinationTitle: destTitle,
                    headsign: trip.headsign.isEmpty ? destTitle : trip.headsign,
                    scheduledDepart: scheduledDepart,
                    predictedDepart: predictedDepart,
                    scheduledArrive: scheduledArrive,
                    predictedArrive: predictedArrive,
                    delaySeconds: delaySeconds,
                    isCancelled: overlay?.isCancelled ?? false,
                    vehicleLabel: overlay?.vehicleLabel,
                    timelineStops: timeline
                )
            )
        }

        return rows.sorted { $0.predictedDepart < $1.predictedDepart }
    }

    /// Parses GTFS-RT Alerts into hub-carousel items.
    func alertItems(from feed: UPGtfsRealtimeFeed) -> [UPAlertItem] {
        (feed.entity ?? []).compactMap { entity in
            guard let alert = entity.alert else { return nil }
            let title = alert.headerText?.bestText?.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = alert.descriptionText?.bestText?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let title, !title.isEmpty else {
                guard let detail, !detail.isEmpty else { return nil }
                return UPAlertItem(id: entity.id ?? detail, title: detail, detail: nil)
            }
            return UPAlertItem(
                id: entity.id ?? title,
                title: title,
                detail: (detail?.isEmpty == false) ? detail : nil
            )
        }
    }

    private static func predictedTime(
        stopID: String,
        scheduled: Date,
        overlay: UPLiveTripOverlay?
    ) -> Date {
        if let live = overlay?.predictedDepartByStop[stopID] {
            return live
        }
        if let delay = overlay?.delaySeconds {
            return scheduled.addingTimeInterval(TimeInterval(delay))
        }
        return scheduled
    }

    /// Matches RT overlays when Metrolinx prefixes trip_ids with the service day
    /// (`20260825-4324`) while static GTFS uses the service_id prefix (`20270124-4324`).
    private static func overlay(
        for tripID: String,
        in overlays: [String: UPLiveTripOverlay]
    ) -> UPLiveTripOverlay? {
        if let exact = overlays[tripID] { return exact }
        let suffix = tripIDSuffix(tripID)
        guard !suffix.isEmpty else { return nil }
        let matches = overlays.filter { key, _ in
            tripIDSuffix(key) == suffix
        }
        return matches.count == 1 ? matches.first?.value : nil
    }

    /// Shared trip_id matching for board overlays + Live Activity tracking.
    nonisolated static func tripIDsMatch(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return false }
        let a = lhs.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = rhs.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a.caseInsensitiveCompare(b) == .orderedSame { return true }
        return tripIDSuffix(a).caseInsensitiveCompare(tripIDSuffix(b)) == .orderedSame
    }

    nonisolated static func tripIDSuffix(_ tripID: String) -> String {
        tripID.split(separator: "-").last.map(String.init) ?? tripID
    }

    // MARK: - GTFS download / parse

    private func downloadAndParseGTFS() async throws -> UPGTFSSnapshot {
        var request = URLRequest(url: Self.gtfsURL)
        request.timeoutInterval = 60
        // Only ask for "not modified" when the saved snapshot is usable; otherwise a 304
        // would keep a broken (empty-calendar) snapshot forever.
        if loadSnapshotFromDisk() != nil, let etag = loadStoredETag() {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.noData }

        if http.statusCode == 304, let disk = loadSnapshotFromDisk() {
            Self.logger.debug("UP GTFS not modified; using disk snapshot")
            return disk
        }

        guard (200...299).contains(http.statusCode) else {
            if let disk = loadSnapshotFromDisk() {
                Self.logger.error("UP GTFS download failed (\(http.statusCode)); using disk snapshot")
                return disk
            }
            throw APIError.serverError(http.statusCode)
        }

        let etag = http.value(forHTTPHeaderField: "ETag")
        // The UP static feed is a sizeable zip + CSV parse. Keep that CPU and
        // temporary-file work off MainActor so selecting the UP tab stays responsive.
        let snapshot = try await Task.detached(priority: .userInitiated) {
            try Self.parseGTFSZip(data: data, etag: etag, downloadedAt: Date())
        }.value
        try saveSnapshotToDisk(snapshot)
        if let etag {
            saveStoredETag(etag)
        }
        try? data.write(to: zipCacheURL(), options: .atomic)
        Self.logger.debug("UP GTFS parsed: \(snapshot.trips.count) trips, \(snapshot.stations.count) stops")
        return snapshot
    }

    private func fetchRealtimeFeed(path: String) async throws -> UPGtfsRealtimeFeed {
        guard var components = URLComponents(string: APIConfig.baseURL + path) else {
            throw APIError.invalidURL
        }
        components.queryItems = [URLQueryItem(name: "key", value: APIConfig.apiKey)]
        guard let url = components.url else { throw APIError.invalidURL }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.noData }
        guard (200...299).contains(http.statusCode) else {
            throw APIError.serverError(http.statusCode)
        }

        return try await Self.decodeRealtimeFeed(data)
    }

    nonisolated private static func decodeRealtimeFeed(_ data: Data) async throws -> UPGtfsRealtimeFeed {
        try await Task.detached(priority: .userInitiated) {
            do {
                return try JSONDecoder().decode(UPGtfsRealtimeFeed.self, from: data)
            } catch {
                throw APIError.decodingError(error)
            }
        }.value
    }

    // MARK: - Disk cache

    private func cacheDirectory() throws -> URL {
        let base = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = base.appendingPathComponent("UPExpress", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func snapshotURL() throws -> URL {
        try cacheDirectory().appendingPathComponent("up-gtfs-snapshot.json")
    }

    private func zipCacheURL() throws -> URL {
        try cacheDirectory().appendingPathComponent("UP-GTFS.zip")
    }

    private func etagURL() throws -> URL {
        try cacheDirectory().appendingPathComponent("up-gtfs.etag")
    }

    private func loadSnapshotFromDisk() -> UPGTFSSnapshot? {
        guard let url = try? snapshotURL() else { return nil }
        return Self.readSnapshot(at: url)
    }

    /// The saved snapshot holds every stop time; reading and decoding it on the
    /// main actor stalled the first UP tab open of each launch.
    private func loadSnapshotFromDiskOffMain() async -> UPGTFSSnapshot? {
        guard let url = try? snapshotURL() else { return nil }
        return await Task.detached(priority: .userInitiated) {
            Self.readSnapshot(at: url)
        }.value
    }

    nonisolated private static func readSnapshot(at url: URL) -> UPGTFSSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(UPGTFSSnapshot.self, from: data) else { return nil }
        // Snapshots parsed before the BOM fix have no service days; treat them as missing.
        return snapshot.serviceIDsByDate.isEmpty ? nil : snapshot
    }

    private func saveSnapshotToDisk(_ snapshot: UPGTFSSnapshot) throws {
        let url = try snapshotURL()
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    private func loadStoredETag() -> String? {
        guard let url = try? etagURL(),
              let data = try? Data(contentsOf: url),
              let etag = String(data: data, encoding: .utf8),
              !etag.isEmpty else { return nil }
        return etag
    }

    private func saveStoredETag(_ etag: String) {
        guard let url = try? etagURL() else { return }
        try? etag.data(using: .utf8)?.write(to: url, options: .atomic)
    }

    // MARK: - GTFS ZIP parsing

    nonisolated private static func parseGTFSZip(
        data: Data,
        etag: String?,
        downloadedAt: Date
    ) throws -> UPGTFSSnapshot {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("up-gtfs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let zipURL = tempRoot.appendingPathComponent("feed.zip")
        try data.write(to: zipURL, options: .atomic)

        guard let archive = UPZipArchive(url: zipURL) else {
            throw APIError.decodingError(NSError(
                domain: "UPExpressService",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Could not open UP GTFS zip"]
            ))
        }

        for entry in archive.entries {
            let outURL = tempRoot.appendingPathComponent(entry.path)
            let parent = outURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            try archive.extract(entry, to: outURL)
        }

        return try parseExtractedGTFS(at: tempRoot, etag: etag, downloadedAt: downloadedAt)
    }

    nonisolated private static func parseExtractedGTFS(
        at root: URL,
        etag: String?,
        downloadedAt: Date
    ) throws -> UPGTFSSnapshot {
        func locate(_ name: String) -> URL? {
            let direct = root.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: direct.path) { return direct }
            if let kids = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
                for kid in kids where kid.hasDirectoryPath {
                    let nested = kid.appendingPathComponent(name)
                    if FileManager.default.fileExists(atPath: nested.path) { return nested }
                }
            }
            return nil
        }

        guard let stopsURL = locate("stops.txt"),
              let tripsURL = locate("trips.txt"),
              let stopTimesURL = locate("stop_times.txt"),
              let calendarDatesURL = locate("calendar_dates.txt") else {
            throw APIError.noData
        }

        let stations = try parseStops(fileURL: stopsURL)
        let trips = try parseTrips(fileURL: tripsURL)
        let stopTimesByTrip = try parseStopTimes(fileURL: stopTimesURL)
        let serviceIDsByDate = try parseCalendarDates(fileURL: calendarDatesURL)

        return UPGTFSSnapshot(
            downloadedAt: downloadedAt,
            etag: etag,
            stations: stations,
            trips: trips,
            stopTimesByTrip: stopTimesByTrip,
            serviceIDsByDate: serviceIDsByDate
        )
    }

    nonisolated private static func parseStops(fileURL: URL) throws -> [UPStation] {
        let rows = try readCSV(fileURL: fileURL)
        return rows.compactMap { row -> UPStation? in
            guard let stopID = row["stop_id"], !stopID.isEmpty else { return nil }
            let name = row["stop_name"] ?? stopID
            let lat = Double(row["stop_lat"] ?? "") ?? 0
            let lon = Double(row["stop_lon"] ?? "") ?? 0
            return UPStation(stopID: stopID, name: name, latitude: lat, longitude: lon)
        }
        .sorted { lhs, rhs in
            let li = UPStation.corridorOrder.firstIndex(of: lhs.stopID) ?? 99
            let ri = UPStation.corridorOrder.firstIndex(of: rhs.stopID) ?? 99
            return li < ri
        }
    }

    nonisolated private static func parseTrips(fileURL: URL) throws -> [UPGTFSTrip] {
        let rows = try readCSV(fileURL: fileURL)
        return rows.compactMap { row in
            guard let tripID = row["trip_id"], !tripID.isEmpty,
                  let serviceID = row["service_id"] else { return nil }
            let headsign = row["trip_headsign"] ?? ""
            let directionID = Int(row["direction_id"] ?? "0") ?? 0
            return UPGTFSTrip(
                tripID: tripID,
                serviceID: serviceID,
                headsign: headsign,
                directionID: directionID
            )
        }
    }

    nonisolated private static func parseStopTimes(fileURL: URL) throws -> [String: [UPGTFSStopTime]] {
        let rows = try readCSV(fileURL: fileURL)
        var grouped: [String: [UPGTFSStopTime]] = [:]
        for row in rows {
            guard let tripID = row["trip_id"],
                  let stopID = row["stop_id"],
                  let seq = Int(row["stop_sequence"] ?? "") else { continue }
            let arrival = parseGTFSTime(row["arrival_time"] ?? "") ?? 0
            let departure = parseGTFSTime(row["departure_time"] ?? "") ?? arrival
            let stopTime = UPGTFSStopTime(
                stopID: stopID,
                arrivalSeconds: arrival,
                departureSeconds: departure,
                stopSequence: seq
            )
            grouped[tripID, default: []].append(stopTime)
        }
        for key in grouped.keys {
            grouped[key]?.sort { $0.stopSequence < $1.stopSequence }
        }
        return grouped
    }

    nonisolated private static func parseCalendarDates(fileURL: URL) throws -> [String: [String]] {
        let rows = try readCSV(fileURL: fileURL)
        var byDate: [String: [String]] = [:]
        for row in rows {
            guard let serviceID = row["service_id"],
                  let date = row["date"],
                  let exception = Int(row["exception_type"] ?? "") else { continue }
            if exception == 1 {
                byDate[date, default: []].append(serviceID)
            } else if exception == 2 {
                byDate[date]?.removeAll { $0 == serviceID }
            }
        }
        return byDate
    }

    /// HH:MM:SS → seconds from midnight (supports times ≥ 24:00).
    nonisolated private static func parseGTFSTime(_ raw: String) -> Int? {
        let parts = raw.split(separator: ":")
        guard parts.count >= 2,
              let hours = Int(parts[0]),
              let minutes = Int(parts[1]) else { return nil }
        let seconds = parts.count > 2 ? (Int(parts[2]) ?? 0) : 0
        return hours * 3600 + minutes * 60 + seconds
    }

    private static func dayKey(for date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    private static func date(
        on reference: Date,
        secondsFromMidnight: Int,
        calendar: Calendar
    ) -> Date {
        let start = calendar.startOfDay(for: reference)
        return start.addingTimeInterval(TimeInterval(secondsFromMidnight))
    }

    nonisolated private static func readCSV(fileURL: URL) throws -> [[String: String]] {
        var text = try String(contentsOf: fileURL, encoding: .utf8)
        // Metrolinx feeds can start with a UTF-8 BOM; left in, it corrupts the first
        // header ("\u{FEFF}service_id") and every lookup on that column fails.
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        text = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let headerLine = lines.first else { return [] }
        lines.removeFirst()
        let headers = parseCSVLine(headerLine)
        return lines.compactMap { line in
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let values = parseCSVLine(line)
            var row: [String: String] = [:]
            for (index, header) in headers.enumerated() {
                row[header] = index < values.count ? values[index] : ""
            }
            return row
        }
    }

    nonisolated static func parseCSVLine(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var index = line.startIndex
        while index < line.endIndex {
            let ch = line[index]
            if ch == "\"" {
                let next = line.index(after: index)
                if inQuotes, next < line.endIndex, line[next] == "\"" {
                    current.append("\"")
                    index = line.index(after: next)
                    continue
                }
                inQuotes.toggle()
                index = line.index(after: index)
                continue
            }
            if ch == ",", !inQuotes {
                fields.append(current)
                current = ""
                index = line.index(after: index)
                continue
            }
            current.append(ch)
            index = line.index(after: index)
        }
        fields.append(current)
        return fields
    }
}

// MARK: - Minimal ZIP reader (stored / deflated)

nonisolated struct UPZipArchive: Sendable {
    nonisolated struct Entry: Sendable {
        let path: String
        let compressionMethod: UInt16
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let dataOffset: Int
    }

    let data: Data
    let entries: [Entry]

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url), data.count > 22 else { return nil }
        self.data = data
        guard let entries = Self.parseCentralDirectory(data: data) else { return nil }
        self.entries = entries
    }

    func extract(_ entry: Entry, to url: URL) throws {
        let start = entry.dataOffset
        let end = start + Int(entry.compressedSize)
        guard start >= 0, end <= data.count else { throw APIError.noData }
        let compressed = data.subdata(in: start..<end)

        let payload: Data
        switch entry.compressionMethod {
        case 0:
            payload = compressed
        case 8:
            payload = try Self.inflateRaw(compressed, expectedSize: Int(entry.uncompressedSize))
        default:
            throw APIError.decodingError(NSError(domain: "UPExpressZIP", code: Int(entry.compressionMethod)))
        }
        try payload.write(to: url, options: .atomic)
    }

    private static func parseCentralDirectory(data: Data) -> [Entry]? {
        let eocdSig = Data([0x50, 0x4b, 0x05, 0x06])
        guard let eocdRange = data.range(of: eocdSig, options: .backwards) else { return nil }
        let eocd = eocdRange.lowerBound
        guard eocd + 22 <= data.count else { return nil }

        let totalEntries = Int(readUInt16(data, eocd + 10))
        let cdOffset = Int(readUInt32(data, eocd + 16))
        var offset = cdOffset
        var entries: [Entry] = []

        for _ in 0..<totalEntries {
            guard offset + 46 <= data.count,
                  readUInt32(data, offset) == 0x02014b50 else { return nil }
            let method = readUInt16(data, offset + 10)
            let compSize = readUInt32(data, offset + 20)
            let uncompSize = readUInt32(data, offset + 24)
            let nameLen = Int(readUInt16(data, offset + 28))
            let extraLen = Int(readUInt16(data, offset + 30))
            let commentLen = Int(readUInt16(data, offset + 32))
            let localHeaderOffset = Int(readUInt32(data, offset + 42))
            let nameStart = offset + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= data.count else { return nil }
            let path = String(data: data.subdata(in: nameStart..<nameEnd), encoding: .utf8) ?? ""

            guard localHeaderOffset + 30 <= data.count,
                  readUInt32(data, localHeaderOffset) == 0x04034b50 else { return nil }
            let localNameLen = Int(readUInt16(data, localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16(data, localHeaderOffset + 28))
            let dataOffset = localHeaderOffset + 30 + localNameLen + localExtraLen

            if !path.hasSuffix("/") {
                entries.append(
                    Entry(
                        path: path,
                        compressionMethod: method,
                        compressedSize: compSize,
                        uncompressedSize: uncompSize,
                        dataOffset: dataOffset
                    )
                )
            }
            offset = nameEnd + extraLen + commentLen
        }
        return entries
    }

    private static func readUInt16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func inflateRaw(_ data: Data, expectedSize: Int) throws -> Data {
        var stream = z_stream()
        let initStatus = zlib.inflateInit2_(
            &stream,
            -MAX_WBITS,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else { throw APIError.noData }
        defer { zlib.inflateEnd(&stream) }

        var output = Data(count: Swift.max(expectedSize, data.count * 2))
        var input = data
        var status: Int32 = Z_OK

        try input.withUnsafeMutableBytes { inBuf in
            guard let inBase = inBuf.bindMemory(to: Bytef.self).baseAddress else {
                throw APIError.noData
            }
            stream.next_in = inBase
            stream.avail_in = uInt(data.count)

            while status != Z_STREAM_END {
                if Int(stream.total_out) >= output.count {
                    output.count += Swift.max(output.count, 64 * 1024)
                }
                try output.withUnsafeMutableBytes { outBuf in
                    guard let outBase = outBuf.bindMemory(to: Bytef.self).baseAddress else {
                        throw APIError.noData
                    }
                    stream.next_out = outBase.advanced(by: Int(stream.total_out))
                    stream.avail_out = uInt(outBuf.count - Int(stream.total_out))
                    status = zlib.inflate(&stream, Z_NO_FLUSH)
                    if status != Z_OK && status != Z_STREAM_END {
                        throw APIError.noData
                    }
                }
            }
        }

        output.count = Int(stream.total_out)
        return output
    }
}
