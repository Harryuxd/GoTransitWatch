//
//  TransitHistoryStore.swift
//  Go Transit-Tracker
//
//  Durable, rider-confirmed history. This is deliberately separate from the
//  24-hour Tracking list so annual stats never imply that a viewed timetable
//  entry was a completed ride.
//

import Foundation
import CoreLocation
import Combine

struct CompletedTrackedTrip: Codable, Hashable, Identifiable {
    let id: String
    let routeLabel: String
    let fromCode: String
    let toCode: String
    let lineCode: String?
    let lineName: String
    let departureDate: Date
    let arrivalDate: Date
    let completedAt: Date
    let distanceKilometres: Double

    /// Last-known trip snapshot at the moment it was recorded as completed — lets
    /// Trip History reopen a historical trip with its real final details (platform,
    /// on-time/delay status, mode, express flag) instead of blank placeholders.
    /// All optional/defaulted so entries saved before these fields existed still decode.
    let fromName: String?
    let toName: String?
    let tripNumber: String?
    let platformText: String?
    let statusLabel: String?
    let statusDetail: String?
    let mode: String?
    let isExpress: Bool
    let stopCodes: [String]?

    /// `true` once the ride actually happened (arrival passed). `false` for trips that
    /// were only ever *saved* to My Trips (e.g. added then deleted before departure).
    /// Past shows every entry; GO Wrapped only counts genuine rides (`didComplete`).
    /// Defaults to `true` when decoding entries saved before this flag existed, since
    /// every pre-existing entry was recorded at completion.
    let didComplete: Bool

    var rideDuration: TimeInterval { arrivalDate.timeIntervalSince(departureDate) }

    init(
        id: String,
        routeLabel: String,
        fromCode: String,
        toCode: String,
        lineCode: String?,
        lineName: String,
        departureDate: Date,
        arrivalDate: Date,
        completedAt: Date,
        distanceKilometres: Double,
        fromName: String? = nil,
        toName: String? = nil,
        tripNumber: String? = nil,
        platformText: String? = nil,
        statusLabel: String? = nil,
        statusDetail: String? = nil,
        mode: String? = nil,
        isExpress: Bool = false,
        stopCodes: [String]? = nil,
        didComplete: Bool = true
    ) {
        self.id = id
        self.routeLabel = routeLabel
        self.fromCode = fromCode
        self.toCode = toCode
        self.lineCode = lineCode
        self.lineName = lineName
        self.departureDate = departureDate
        self.arrivalDate = arrivalDate
        self.completedAt = completedAt
        self.distanceKilometres = distanceKilometres
        self.fromName = fromName
        self.toName = toName
        self.tripNumber = tripNumber
        self.platformText = platformText
        self.statusLabel = statusLabel
        self.statusDetail = statusDetail
        self.mode = mode
        self.isExpress = isExpress
        self.stopCodes = stopCodes
        self.didComplete = didComplete
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        routeLabel = try container.decode(String.self, forKey: .routeLabel)
        fromCode = try container.decode(String.self, forKey: .fromCode)
        toCode = try container.decode(String.self, forKey: .toCode)
        lineCode = try container.decodeIfPresent(String.self, forKey: .lineCode)
        lineName = try container.decode(String.self, forKey: .lineName)
        departureDate = try container.decode(Date.self, forKey: .departureDate)
        arrivalDate = try container.decode(Date.self, forKey: .arrivalDate)
        completedAt = try container.decode(Date.self, forKey: .completedAt)
        distanceKilometres = try container.decode(Double.self, forKey: .distanceKilometres)
        fromName = try container.decodeIfPresent(String.self, forKey: .fromName)
        toName = try container.decodeIfPresent(String.self, forKey: .toName)
        tripNumber = try container.decodeIfPresent(String.self, forKey: .tripNumber)
        platformText = try container.decodeIfPresent(String.self, forKey: .platformText)
        statusLabel = try container.decodeIfPresent(String.self, forKey: .statusLabel)
        statusDetail = try container.decodeIfPresent(String.self, forKey: .statusDetail)
        mode = try container.decodeIfPresent(String.self, forKey: .mode)
        isExpress = try container.decodeIfPresent(Bool.self, forKey: .isExpress) ?? false
        stopCodes = try container.decodeIfPresent([String].self, forKey: .stopCodes)
        didComplete = try container.decodeIfPresent(Bool.self, forKey: .didComplete) ?? true
    }
}

@MainActor
final class TransitHistoryStore: ObservableObject {
    static let shared = TransitHistoryStore()

    @Published private(set) var completedTrips: [CompletedTrackedTrip]
    private let defaults: UserDefaults
    private static let storageKey = "transitHistory.completedTrips.v1"

    init(defaults: UserDefaults = SharedDefaults.userDefaults()) {
        self.defaults = defaults
        completedTrips = Self.load(from: defaults)
    }

    /// Logs a trip the moment it's saved to My Trips so it survives even if the rider
    /// deletes it 30 seconds later — it still shows under My Trips → Past. Not counted
    /// as a genuine ride in GO Wrapped unless/until its arrival passes.
    func recordSavedTrip(_ payload: TripReminderPayload, recordedAt: Date = Date()) {
        let didComplete = recordedAt >= payload.arrivalDate
        upsert(entry(from: payload, completedAt: recordedAt, didComplete: didComplete))
    }

    /// Records a finished ride (arrival reached). Upserts over any earlier saved entry
    /// and marks it as a genuine completed ride for GO Wrapped stats.
    func recordCompleted(payload: TripReminderPayload, completedAt: Date = Date()) {
        upsert(entry(from: payload, completedAt: max(completedAt, payload.arrivalDate), didComplete: true))
    }

    /// Permanently removes a single entry from Past (rider-initiated cleanup).
    func deleteTrip(id: String) {
        guard completedTrips.contains(where: { $0.id == id }) else { return }
        completedTrips.removeAll { $0.id == id }
        persist()
    }

    /// Whether a genuine completed ride is already logged for this trip id.
    func hasCompletedRide(id: String) -> Bool {
        completedTrips.contains { $0.id == id && $0.didComplete }
    }

    private func entry(from payload: TripReminderPayload, completedAt: Date, didComplete: Bool) -> CompletedTrackedTrip {
        CompletedTrackedTrip(
            id: payload.id,
            routeLabel: payload.routeLabel,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            lineCode: payload.lineCode,
            lineName: payload.lineName,
            departureDate: payload.departureDate,
            arrivalDate: payload.arrivalDate,
            completedAt: completedAt,
            distanceKilometres: Self.distanceKilometres(from: payload.fromCode, to: payload.toCode),
            fromName: payload.fromName,
            toName: payload.toName,
            tripNumber: payload.tripNumber,
            platformText: payload.platformText,
            statusLabel: payload.statusLabel,
            statusDetail: payload.statusDetail,
            mode: payload.mode,
            isExpress: payload.isExpress,
            stopCodes: payload.stopCodes,
            didComplete: didComplete
        )
    }

    /// Insert or replace by trip id. Never downgrades a completed ride back to a
    /// merely-saved entry (preserves `didComplete`/`completedAt` once set).
    private func upsert(_ entry: CompletedTrackedTrip) {
        if let index = completedTrips.firstIndex(where: { $0.id == entry.id }) {
            let existing = completedTrips[index]
            if existing.didComplete && !entry.didComplete {
                // Refresh the snapshot but keep its completed status/time.
                completedTrips[index] = CompletedTrackedTrip(
                    id: entry.id,
                    routeLabel: entry.routeLabel,
                    fromCode: entry.fromCode,
                    toCode: entry.toCode,
                    lineCode: entry.lineCode,
                    lineName: entry.lineName,
                    departureDate: entry.departureDate,
                    arrivalDate: entry.arrivalDate,
                    completedAt: existing.completedAt,
                    distanceKilometres: entry.distanceKilometres,
                    fromName: entry.fromName,
                    toName: entry.toName,
                    tripNumber: entry.tripNumber,
                    platformText: entry.platformText,
                    statusLabel: entry.statusLabel,
                    statusDetail: entry.statusDetail,
                    mode: entry.mode,
                    isExpress: entry.isExpress,
                    stopCodes: entry.stopCodes,
                    didComplete: true
                )
            } else {
                completedTrips[index] = entry
            }
        } else {
            completedTrips.insert(entry, at: 0)
        }
        persist()
    }

    /// GO Wrapped stats only count genuine rides — not trips merely saved then removed.
    func trips(in year: Int, calendar: Calendar = .current) -> [CompletedTrackedTrip] {
        completedTrips.filter { $0.didComplete && calendar.component(.year, from: $0.completedAt) == year }
    }

    func summary(for year: Int, calendar: Calendar = .current) -> TransitHistorySummary {
        TransitHistorySummary(trips: trips(in: year, calendar: calendar))
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(completedTrips) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    private static func load(from defaults: UserDefaults) -> [CompletedTrackedTrip] {
        guard let data = defaults.data(forKey: storageKey),
              let trips = try? JSONDecoder().decode([CompletedTrackedTrip].self, from: data) else {
            return []
        }
        return trips.sorted { $0.completedAt > $1.completedAt }
    }

    private static func distanceKilometres(from fromCode: String, to toCode: String) -> Double {
        guard let from = GOStation.station(forStopCode: fromCode),
              let to = GOStation.station(forStopCode: toCode) else { return 0 }
        let start = CLLocation(latitude: from.latitude, longitude: from.longitude)
        let end = CLLocation(latitude: to.latitude, longitude: to.longitude)
        return start.distance(from: end) / 1_000
    }
}

struct TransitHistorySummary: Equatable {
    let rideCount: Int
    let distanceKilometres: Double
    let rideDuration: TimeInterval
    let stationCount: Int
    let lineCount: Int
    let mostRiddenRoute: String?

    init(trips: [CompletedTrackedTrip]) {
        rideCount = trips.count
        distanceKilometres = trips.reduce(0) { $0 + $1.distanceKilometres }
        rideDuration = trips.reduce(0) { $0 + $1.rideDuration }
        stationCount = Set(trips.flatMap { [$0.fromCode, $0.toCode] }).count
        lineCount = Set(trips.compactMap(\.lineCode)).count
        mostRiddenRoute = Dictionary(grouping: trips, by: \.routeLabel)
            .max { $0.value.count < $1.value.count }?.key
    }
}
