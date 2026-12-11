//
//  GOBusShapeIndex.swift
//  Go Transit-Tracker
//
//  Every GO bus road shape from the official GTFS feed, keyed so a live bus can be
//  snapped to the road it is actually driving: by its trip number (exact shape and
//  direction), else by its route. Built once per launch from the cached feed.
//

import Foundation
import CoreLocation
import os

struct GOBusShapeIndex: Sendable {
    /// Trip number (the last part of `trip_id`, as Service at a Glance reports it) → shape ID.
    let tripShape: [String: String]
    /// Route number or variant, uppercased (e.g. "12", "12B") → its shape IDs.
    let routeShapes: [String: [String]]
    /// Shape ID → points, thinned to about one every 10 m.
    let shapes: [String: [CLLocationCoordinate2D]]

    static let empty = GOBusShapeIndex(tripShape: [:], routeShapes: [:], shapes: [:])

    /// Reads trips, routes and shapes from the GTFS zip. Bus routes only.
    nonisolated static func build(data: Data) throws -> GOBusShapeIndex {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("feed.zip")
        try data.write(to: file)
        guard let archive = UPZipArchive(url: file) else { throw APIError.noData }
        let required: Set<String> = ["trips.txt", "routes.txt", "shapes.txt"]
        for entry in archive.entries where required.contains(URL(fileURLWithPath: entry.path).lastPathComponent) {
            try archive.extract(entry, to: directory.appendingPathComponent(URL(fileURLWithPath: entry.path).lastPathComponent))
        }

        /// Rows as plain arrays with a column lookup: shapes.txt has ~430k rows, so no per-row dictionaries.
        func rows(_ name: String, visit: ([String: Int], [Substring]) -> Void) throws {
            let text = try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
            var columns: [String: Int]?
            for line in text.split(whereSeparator: \.isNewline) {
                // GTFS from Metrolinx quotes nothing in these files; fall back to the CSV parser if it ever does.
                let values: [Substring] = line.contains("\"")
                    ? UPExpressService.parseCSVLine(String(line)).map { Substring($0) }
                    : line.split(separator: ",", omittingEmptySubsequences: false)
                if let columns {
                    visit(columns, values)
                } else {
                    var header: [String: Int] = [:]
                    for (index, name) in values.enumerated() {
                        header[name.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespaces)] = index
                    }
                    columns = header
                }
            }
        }
        func value(_ columns: [String: Int], _ values: [Substring], _ name: String) -> String? {
            guard let index = columns[name], index < values.count else { return nil }
            let text = values[index].trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : text
        }

        var busRoutes: [String: String] = [:]
        try rows("routes.txt") { columns, values in
            if value(columns, values, "route_type") == "3", let id = value(columns, values, "route_id") {
                busRoutes[id] = value(columns, values, "route_short_name")
            }
        }

        var tripShape: [String: String] = [:]
        var routeShapes: [String: Set<String>] = [:]
        try rows("trips.txt") { columns, values in
            guard let route = value(columns, values, "route_id"), let base = busRoutes[route],
                  let tripID = value(columns, values, "trip_id"), let shape = value(columns, values, "shape_id") else { return }
            let number = String(tripID.split(separator: "-").last ?? Substring(tripID)).uppercased()
            tripShape[number] = shape
            routeShapes[base.uppercased(), default: []].insert(shape)
            if let variant = value(columns, values, "route_variant") {
                routeShapes[variant.uppercased(), default: []].insert(shape)
            }
        }

        let wanted = Set(tripShape.values)
        var raw: [String: [(Int, CLLocationCoordinate2D)]] = [:]
        try rows("shapes.txt") { columns, values in
            guard let id = value(columns, values, "shape_id"), wanted.contains(id),
                  let sequence = value(columns, values, "shape_pt_sequence").flatMap(Int.init),
                  let lat = value(columns, values, "shape_pt_lat").flatMap(Double.init),
                  let lon = value(columns, values, "shape_pt_lon").flatMap(Double.init) else { return }
            let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            if CLLocationCoordinate2DIsValid(coordinate) { raw[id, default: []].append((sequence, coordinate)) }
        }
        var shapes: [String: [CLLocationCoordinate2D]] = [:]
        for (id, points) in raw {
            let thinned = thin(points.sorted { $0.0 < $1.0 }.map(\.1), metres: 10)
            if thinned.count >= 2 { shapes[id] = thinned }
        }
        return GOBusShapeIndex(
            tripShape: tripShape.filter { shapes[$0.value] != nil },
            routeShapes: routeShapes.mapValues { $0.filter { shapes[$0] != nil }.sorted() },
            shapes: shapes
        )
    }

    /// Drops points closer than `metres` to the last kept one (always keeps the ends).
    nonisolated static func thin(_ points: [CLLocationCoordinate2D], metres: Double) -> [CLLocationCoordinate2D] {
        guard var last = points.first else { return [] }
        var kept = [last]
        let threshold = metres * metres
        for point in points.dropFirst() {
            let dy = (point.latitude - last.latitude) * 111_000
            let dx = (point.longitude - last.longitude) * 111_000 * cos(point.latitude * .pi / 180)
            if dx * dx + dy * dy >= threshold {
                kept.append(point)
                last = point
            }
        }
        if points.count > 1, let end = points.last, let tail = kept.last,
           tail.latitude != end.latitude || tail.longitude != end.longitude {
            kept.append(end)
        }
        return kept
    }
}

extension GOBusGTFSSchedule {
    /// The bus shape index, built once from the cached feed (downloading it if needed).
    func busShapeIndex() async -> GOBusShapeIndex? {
        await GOBusShapeIndexStore.shared.index(using: self)
    }
}

/// Holds the one index build; later callers share it.
actor GOBusShapeIndexStore {
    static let shared = GOBusShapeIndexStore()
    private static let logger = Logger(subsystem: "com.harryuxd.gotransittracker", category: "LiveVehicles")
    private var built: GOBusShapeIndex?
    private var building: Task<GOBusShapeIndex?, Never>?

    func index(using schedule: GOBusGTFSSchedule) async -> GOBusShapeIndex? {
        if let built { return built }
        if let building { return await building.value }
        let task = Task<GOBusShapeIndex?, Never> {
            guard let data = try? await schedule.sharedFeedData() else { return nil }
            let start = Date()
            let index = try? await Task.detached(priority: .utility) { try GOBusShapeIndex.build(data: data) }.value
            let seconds = Date().timeIntervalSince(start)
            Self.logger.info("Bus shape index: \(index?.tripShape.count ?? 0) trips, \(index?.shapes.count ?? 0) shapes in \(seconds, format: .fixed(precision: 2)) s")
            return index
        }
        building = task
        let result = await task.value
        building = nil
        built = result
        return result
    }
}
