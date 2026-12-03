//
//  GOStopAmenitiesCatalog.swift
//  Go Transit-Tracker
//
//  Loads Metrolinx’s unofficial GTFS extension `stop_amenities.txt`
//  (shelter / washroom / bike_rack / bench per stop_id). Prefer these
//  official flags in the station sheet Facilities tab; enrich with
//  gotransit.com page data for parking and richer amenity chips.
//  See google/transit#608 for the emerging GTFS amenities standard.
//

import Foundation

// MARK: - Models

/// Presence flags for one stop from Metrolinx `stop_amenities.txt`.
struct GOStopAmenities: Hashable, Codable {
    let stopID: String
    let hasShelter: Bool
    let hasWashroom: Bool
    let hasBikeRack: Bool
    let hasBench: Bool

    /// True when at least one amenity flag is present.
    var hasAnyAmenity: Bool {
        hasShelter || hasWashroom || hasBikeRack || hasBench
    }

    /// Display chips for the Facilities tab (only present amenities).
    var chips: [StationAmenityChip] {
        var result: [StationAmenityChip] = []
        if hasShelter {
            result.append(.gtfs(id: "gtfs.shelter", label: String(localized: "Shelter", comment: "Station amenity chip: shelter"), systemImage: "house"))
        }
        if hasWashroom {
            result.append(.gtfs(id: "gtfs.washroom", label: String(localized: "Washrooms", comment: "Station amenity chip: washrooms"), systemImage: "toilet"))
        }
        if hasBikeRack {
            result.append(.gtfs(id: "gtfs.bike_rack", label: String(localized: "Bike racks", comment: "Station amenity chip: bike racks"), systemImage: "bicycle"))
        }
        if hasBench {
            result.append(.gtfs(id: "gtfs.bench", label: String(localized: "Benches", comment: "Station amenity chip: benches"), systemImage: "chair"))
        }
        return result
    }
}

/// Unified amenity chip shown in the Facilities tab (GTFS or GO website).
struct StationAmenityChip: Identifiable, Hashable {
    enum Source: String, Hashable {
        case gtfs
        case goPage
    }

    let id: String
    let label: String
    /// SF Symbol when no branded asset applies.
    let systemImage: String?
    /// Catalog image (e.g. VIA Rail) preferred over `systemImage` when set.
    let assetName: String?
    let source: Source

    static func gtfs(id: String, label: String, systemImage: String) -> StationAmenityChip {
        StationAmenityChip(
            id: id,
            label: label,
            systemImage: systemImage,
            assetName: nil,
            source: .gtfs
        )
    }

    static func goPage(flag: GOStationFacilityFlag) -> StationAmenityChip {
        // Prefer the bundled VIA mark over a generic tram glyph.
        let asset: String? = flag.key == "HasViaRail" ? BrandLogoAsset.viaRail : nil
        return StationAmenityChip(
            id: "go.\(flag.key)",
            label: flag.displayLabel,
            systemImage: asset == nil ? flag.systemImage : nil,
            assetName: asset,
            source: .goPage
        )
    }
}

// MARK: - Catalog

/// In-memory lookup of bundled (and optionally refreshed) stop amenities.
enum GOStopAmenitiesCatalog {
    private static let lock = NSLock()
    private static var byStopID: [String: GOStopAmenities]?

    /// Amenity flags for a station/stop code (`BR`, `UN`, bus stop ids, …).
    static func amenities(forStopCode stopCode: String) -> GOStopAmenities? {
        let key = stopCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !key.isEmpty else { return nil }
        return loadIfNeeded()[key]
    }

    /// Merges GTFS presence flags (preferred) with GO website facility flags.
    /// Overlapping website keys (bike / washroom / shelter / bench) are skipped
    /// when GTFS already reported that amenity.
    static func mergedAmenityChips(
        stopCode: String,
        stationPage: GOStationPageSnapshot?
    ) -> [StationAmenityChip] {
        let gtfs = amenities(forStopCode: stopCode)
        var chips = gtfs?.chips ?? []
        let pageFlags = (stationPage?.facilityFlags ?? []).filter(\.isAvailable)
        // Retain the more specific published facility instead of reducing a
        // heated shelter to the basic GTFS "shelter present" flag.
        if let heated = pageFlags.first(where: { $0.key == "HasHeatedShelter" }),
           let shelter = chips.firstIndex(where: { $0.id == "gtfs.shelter" }) {
            chips[shelter] = .goPage(flag: heated)
        }
        var covered = Set(chips.map(\.id))

        // Track semantic coverage so GO page duplicates are dropped.
        var coveredKinds = Set<AmenityKind>()
        if gtfs?.hasShelter == true { coveredKinds.insert(.shelter) }
        if gtfs?.hasWashroom == true { coveredKinds.insert(.washroom) }
        if gtfs?.hasBikeRack == true { coveredKinds.insert(.bike) }
        if gtfs?.hasBench == true { coveredKinds.insert(.bench) }

        for flag in pageFlags {
            if let kind = AmenityKind.matching(goPageKey: flag.key), coveredKinds.contains(kind) {
                continue
            }
            let chip = StationAmenityChip.goPage(flag: flag)
            guard !covered.contains(chip.id) else { continue }
            covered.insert(chip.id)
            chips.append(chip)
        }
        return chips
    }

    // MARK: - Loading

    @discardableResult
    private static func loadIfNeeded() -> [String: GOStopAmenities] {
        lock.lock()
        defer { lock.unlock() }
        if let byStopID { return byStopID }

        // Prefer a refreshed copy from Application Support when present.
        if let refreshed = loadFromApplicationSupport() {
            byStopID = refreshed
            return refreshed
        }

        let bundled = loadFromBundle()
        byStopID = bundled
        return bundled
    }

    /// Replace in-memory + disk snapshot (e.g. after extracting a newer GTFS feed).
    static func replaceCatalog(_ amenities: [GOStopAmenities]) {
        var map: [String: GOStopAmenities] = [:]
        map.reserveCapacity(amenities.count)
        for row in amenities {
            map[row.stopID.uppercased()] = row
        }
        lock.lock()
        byStopID = map
        lock.unlock()
        saveToApplicationSupport(map)
    }

    private static func loadFromBundle() -> [String: GOStopAmenities] {
        guard let url = Bundle.main.url(forResource: "stop_amenities", withExtension: "txt") else {
            return [:]
        }
        return (try? parseAmenitiesFile(at: url)) ?? [:]
    }

    private static func applicationSupportURL() -> URL? {
        guard let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = root.appendingPathComponent("GOTransitTracker", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("stop_amenities.txt")
    }

    private static func loadFromApplicationSupport() -> [String: GOStopAmenities]? {
        guard let url = applicationSupportURL(),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? parseAmenitiesFile(at: url)
    }

    private static func saveToApplicationSupport(_ map: [String: GOStopAmenities]) {
        guard let url = applicationSupportURL() else { return }
        var lines = ["stop_id,shelter,washroom,bike_rack,bench"]
        for key in map.keys.sorted() {
            guard let row = map[key] else { continue }
            lines.append(
                "\(row.stopID),\(row.hasShelter ? 1 : 0),\(row.hasWashroom ? 1 : 0),\(row.hasBikeRack ? 1 : 0),\(row.hasBench ? 1 : 0)"
            )
        }
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// Parses Metrolinx `stop_amenities.txt` CSV into a stop_id → flags map.
    static func parseAmenitiesFile(at url: URL) throws -> [String: GOStopAmenities] {
        let raw = try String(contentsOf: url, encoding: .utf8)
        return try parseAmenitiesCSV(raw)
    }

    static func parseAmenitiesCSV(_ raw: String) throws -> [String: GOStopAmenities] {
        var text = raw
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        let lines = text.split(whereSeparator: \.isNewline)
        guard let headerLine = lines.first else { return [:] }

        let headers = splitCSVLine(String(headerLine)).map { $0.lowercased() }
        guard let stopIdx = headers.firstIndex(of: "stop_id") else { return [:] }
        let shelterIdx = headers.firstIndex(of: "shelter")
        let washroomIdx = headers.firstIndex(of: "washroom")
        let bikeIdx = headers.firstIndex(of: "bike_rack")
        let benchIdx = headers.firstIndex(of: "bench")

        var map: [String: GOStopAmenities] = [:]
        map.reserveCapacity(max(0, lines.count - 1))

        for line in lines.dropFirst() {
            let cols = splitCSVLine(String(line))
            guard stopIdx < cols.count else { continue }
            let stopID = cols[stopIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !stopID.isEmpty else { continue }

            let row = GOStopAmenities(
                stopID: stopID,
                hasShelter: boolFlag(cols, shelterIdx),
                hasWashroom: boolFlag(cols, washroomIdx),
                hasBikeRack: boolFlag(cols, bikeIdx),
                hasBench: boolFlag(cols, benchIdx)
            )
            map[stopID.uppercased()] = row
        }
        return map
    }

    private static func boolFlag(_ cols: [String], _ index: Int?) -> Bool {
        guard let index, index < cols.count else { return false }
        let value = cols[index].trimmingCharacters(in: .whitespacesAndNewlines)
        return value == "1" || value.lowercased() == "true"
    }

    /// Minimal CSV splitter (GTFS amenities rows have no quoted commas).
    private static func splitCSVLine(_ line: String) -> [String] {
        line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    }
}

// MARK: - Overlap kinds

private enum AmenityKind {
    case shelter
    case washroom
    case bike
    case bench

    static func matching(goPageKey key: String) -> AmenityKind? {
        switch key {
        case "HasBusTrainShelter", "HasHeatedShelter":
            return .shelter
        case "HasPublicWashroom":
            return .washroom
        case "HasBikeRack":
            return .bike
        case "HasBench":
            return .bench
        default:
            return nil
        }
    }
}
