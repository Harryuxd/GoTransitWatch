//
//  UPExpressModels.swift
//  Go Transit-Tracker
//
//  UP Express station catalog, board rows, and GTFS / GTFS-RT decode shapes.
//  Corridor order (to Pearson): UN → BL → MD → WE → PA.
//

import Foundation

/// Brand / line identity for Union Pearson Express.
enum UPExpressBrand {
    static let routeID = "UP"
    static let colorHex = "#0075D2"
    static let displayName = "UP Express"
}

/// Travel direction on the UP corridor (matches GTFS `direction_id`).
enum UPDirection: Int, CaseIterable, Identifiable, Hashable {
    /// Toward Pearson Airport (`direction_id` 0).
    case toPearson = 0
    /// Toward Union Station (`direction_id` 1).
    case toUnion = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .toPearson: return "To Pearson"
        case .toUnion: return "To Union"
        }
    }

    var destinationTitle: String {
        switch self {
        case .toPearson: return "Pearson Airport"
        case .toUnion: return "Union Station"
        }
    }

    /// Board stop when the stop filter is “All”.
    var defaultBoardStopID: String {
        switch self {
        case .toPearson: return "UN"
        case .toUnion: return "PA"
        }
    }
}

/// One of the five UP Express stations.
/// Nonisolated so the GTFS snapshot (which holds stations) can be decoded off the main actor.
nonisolated struct UPStation: Identifiable, Hashable, Codable, Sendable {
    let stopID: String
    let name: String
    let latitude: Double
    let longitude: Double

    var id: String { stopID }

    var shortName: String {
        switch stopID {
        case "UN": return "Union"
        case "BL": return "Bloor"
        case "MD": return "Mt Dennis"
        case "WE": return "Weston"
        case "PA": return "Pearson"
        default: return name
        }
    }

    var displayName: String { name }

    /// Westbound corridor order (Union → Pearson).
    nonisolated static let corridorOrder = ["UN", "BL", "MD", "WE", "PA"]

    /// Bundled fallbacks used before GTFS finishes loading.
    static let union = UPStation(
        stopID: "UN",
        name: "UP Express Union Station",
        latitude: 43.644238,
        longitude: -79.383555
    )
    static let pearson = UPStation(
        stopID: "PA",
        name: "UP Express Pearson Airport",
        latitude: 43.682683,
        longitude: -79.612968
    )

    static let bundledDefaults: [UPStation] = [
        union,
        UPStation(stopID: "BL", name: "Bloor GO/UP", latitude: 43.656928, longitude: -79.450192),
        UPStation(stopID: "MD", name: "Mount Dennis GO/UP", latitude: 43.68749, longitude: -79.48703),
        UPStation(stopID: "WE", name: "Weston GO/UP", latitude: 43.70029, longitude: -79.51368),
        pearson,
    ]

    /// Adapter for GoTripCard / detail APIs that expect GOStation.
    @MainActor func asGOStation() -> GOStation {
        GOStation(
            stopCode: stopID,
            name: shortName,
            latitude: latitude,
            longitude: longitude,
            lines: [UPExpressBrand.routeID]
        )
    }

    /// Infer travel direction from corridor indices; nil when same stop or unknown.
    @MainActor static func direction(from fromID: String, to toID: String) -> UPDirection? {
        guard let fromIndex = corridorOrder.firstIndex(of: fromID),
              let toIndex = corridorOrder.firstIndex(of: toID),
              fromIndex != toIndex else { return nil }
        return toIndex > fromIndex ? .toPearson : .toUnion
    }
}

/// A departure row on the UP board after schedule + live overlay.
struct UPBoardTrip: Identifiable, Hashable {
    let tripID: String
    let direction: UPDirection
    let boardStopID: String
    let boardStopName: String
    let arriveStopID: String
    let destinationTitle: String
    let headsign: String
    let scheduledDepart: Date
    let predictedDepart: Date
    let scheduledArrive: Date
    let predictedArrive: Date
    let delaySeconds: Int
    let isCancelled: Bool
    let vehicleLabel: String?
    /// Full corridor timeline for card expand + trip detail (no GO Schedule/Trip).
    let timelineStops: [GoViewModel.TimelineStop]

    var id: String {
        "\(tripID)|\(boardStopID)|\(arriveStopID)|\(Int(scheduledDepart.timeIntervalSince1970))"
    }

    var status: DepartureStatus {
        if isCancelled { return .cancelled }
        if delaySeconds >= 60 { return .delayed }
        if delaySeconds <= -60 { return .early }
        return .onTime
    }

    var statusDetail: String? {
        guard status == .delayed else { return nil }
        let minutes = max(1, Int((Double(delaySeconds) / 60.0).rounded()))
        return "+\(minutes)"
    }

    var durationLabel: String {
        let totalMinutes = max(1, Int(round(predictedArrive.timeIntervalSince(predictedDepart) / 60)))
        return AppTheme.durationLabel(minutes: totalMinutes)
    }

    /// Map into the shared trip card model (UP blue via lineCode).
    /// Keep the full GTFS `trip_id` so Live Activity tracking can match TripUpdates /
    /// VehiclePosition feeds (e.g. `20260825-4028`).
    func asGoTrip() -> GoViewModel.GoTrip {
        GoViewModel.GoTrip(
            tripNumber: tripID,
            lineCode: UPExpressBrand.routeID,
            lineName: UPExpressBrand.displayName,
            departDate: predictedDepart,
            arrivalDate: predictedArrive,
            duration: durationLabel,
            platform: nil,
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: status,
            statusDetail: statusDetail,
            mode: .train,
            timelineStops: timelineStops,
            isExpress: false,
            isLastTrainToday: false
        )
    }

    /// Short service number for titles (suffix after the day prefix).
    var shortTripNumber: String {
        tripID.split(separator: "-").last.map(String.init) ?? tripID
    }
}

/// GTFS-RT alert summary for the UP hub carousel.
struct UPAlertItem: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String?
}

// MARK: - Parsed GTFS snapshot

/// GTFS data is decoded and encoded on background tasks; keep its Codable conformance nonisolated.
nonisolated struct UPGTFSSnapshot: Codable, Sendable {
    let downloadedAt: Date
    let etag: String?
    let stations: [UPStation]
    let trips: [UPGTFSTrip]
    /// trip_id → ordered stop times
    let stopTimesByTrip: [String: [UPGTFSStopTime]]
    /// YYYYMMDD → service_ids active that day
    let serviceIDsByDate: [String: [String]]
}

nonisolated struct UPGTFSTrip: Codable, Hashable, Sendable {
    let tripID: String
    let serviceID: String
    let headsign: String
    let directionID: Int
}

nonisolated struct UPGTFSStopTime: Codable, Hashable, Sendable {
    let stopID: String
    let arrivalSeconds: Int
    let departureSeconds: Int
    let stopSequence: Int
}

// MARK: - GTFS-RT JSON (Metrolinx returns JSON, not protobuf)

/// The realtime feed is decoded on a detached task; every type in it is nonisolated.
nonisolated struct UPGtfsRealtimeFeed: Codable {
    let header: UPGtfsRealtimeHeader?
    let entity: [UPGtfsRealtimeEntity]?
}

nonisolated struct UPGtfsRealtimeHeader: Codable {
    let gtfsRealtimeVersion: String?
    let timestamp: Int?

    enum CodingKeys: String, CodingKey {
        case gtfsRealtimeVersion = "gtfs_realtime_version"
        case timestamp
    }
}

nonisolated struct UPGtfsRealtimeEntity: Codable {
    let id: String?
    let tripUpdate: UPGtfsTripUpdate?
    let vehicle: UPGtfsVehicleEntity?
    let alert: UPGtfsAlert?

    enum CodingKeys: String, CodingKey {
        case id
        case tripUpdate = "trip_update"
        case vehicle
        case alert
    }
}

nonisolated struct UPGtfsTripUpdate: Codable {
    let trip: UPGtfsTripDescriptor?
    let vehicle: UPGtfsVehicleDescriptor?
    let stopTimeUpdate: [UPGtfsStopTimeUpdate]?
    let timestamp: Int?
    let delay: Int?

    enum CodingKeys: String, CodingKey {
        case trip
        case vehicle
        case stopTimeUpdate = "stop_time_update"
        case timestamp
        case delay
    }
}

nonisolated struct UPGtfsTripDescriptor: Codable {
    let tripID: String?
    let routeID: String?
    let directionID: Int?
    let startTime: String?
    let startDate: String?
    let scheduleRelationship: String?

    enum CodingKeys: String, CodingKey {
        case tripID = "trip_id"
        case routeID = "route_id"
        case directionID = "direction_id"
        case startTime = "start_time"
        case startDate = "start_date"
        case scheduleRelationship = "schedule_relationship"
    }
}

nonisolated struct UPGtfsVehicleDescriptor: Codable {
    let id: String?
    let label: String?
}

nonisolated struct UPGtfsStopTimeUpdate: Codable {
    let stopID: String?
    let arrival: UPGtfsTimeEvent?
    let departure: UPGtfsTimeEvent?
    let scheduleRelationship: String?

    enum CodingKeys: String, CodingKey {
        case stopID = "stop_id"
        case arrival
        case departure
        case scheduleRelationship = "schedule_relationship"
    }
}

nonisolated struct UPGtfsTimeEvent: Codable {
    let delay: Int?
    let time: Int?
    let uncertainty: Int?
}

nonisolated struct UPGtfsVehicleEntity: Codable {
    let trip: UPGtfsTripDescriptor?
    let vehicle: UPGtfsVehicleDescriptor?
    let position: UPGtfsPosition?
    let timestamp: Int?
    /// GTFS-RT stop the vehicle is at / approaching (`STOPPED_AT` / `IN_TRANSIT_TO`).
    let stopID: String?
    let currentStatus: String?

    enum CodingKeys: String, CodingKey {
        case trip
        case vehicle
        case position
        case timestamp
        case stopID = "stop_id"
        case currentStatus = "current_status"
    }
}

nonisolated struct UPGtfsPosition: Codable {
    let latitude: Double?
    let longitude: Double?
    let bearing: Double?
    let speed: Double?
}

nonisolated struct UPGtfsAlert: Codable {
    let headerText: UPGtfsTranslatedString?
    let descriptionText: UPGtfsTranslatedString?

    enum CodingKeys: String, CodingKey {
        case headerText = "header_text"
        case descriptionText = "description_text"
    }

    var summary: String? {
        headerText?.bestText ?? descriptionText?.bestText
    }
}

nonisolated struct UPGtfsTranslatedString: Codable {
    let translation: [UPGtfsTranslation]?

    var bestText: String? {
        translation?.first(where: { ($0.language ?? "en").hasPrefix("en") })?.text
            ?? translation?.first?.text
    }
}

nonisolated struct UPGtfsTranslation: Codable {
    let text: String?
    let language: String?
}

/// Live overlay keyed by trip_id for board merge.
struct UPLiveTripOverlay {
    let tripID: String
    let delaySeconds: Int
    let isCancelled: Bool
    let vehicleLabel: String?
    /// stop_id → predicted departure epoch
    let predictedDepartByStop: [String: Date]
}

// MARK: - Trip display

extension GoViewModel.GoTrip {
    /// User-facing trip id. UP Express GTFS uses `YYYYMMDD-4337`; show `4337` only.
    var displayTripNumber: String? {
        guard let raw = tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        if (lineCode ?? "").uppercased() == UPExpressBrand.routeID {
            return UPExpressService.tripIDSuffix(raw)
        }
        return raw
    }
}
