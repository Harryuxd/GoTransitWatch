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

    /// `true` once the saved ride reached arrival. `false` for trips removed after
    /// at least one stop but before destination. GO Wrapped counts completed rides.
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

    /// A removed trip belongs in Past only after it stayed saved for a full segment.
    /// Timetable stops are used when available; the entire journey is the conservative fallback.
    static func heldForOneStop(payload: TripReminderPayload, heldSince: Date?, removedAt: Date,
                               stops: [GoViewModel.TimelineStop] = []) -> Bool {
        guard let heldSince, removedAt > payload.departureDate else { return false }
        let served = stops.filter { !$0.isNotStopping }
        let dates = served.map { $0.actualTime ?? $0.scheduledTime ?? $0.time }
        if dates.count >= 2 {
            return zip(dates, dates.dropFirst()).contains { start, end in
                start >= heldSince && end > start && end <= removedAt
            }
        }
        return heldSince <= payload.departureDate && removedAt >= payload.arrivalDate
    }

    func recordSavedTrip(_ payload: TripReminderPayload, recordedAt: Date = Date(),
                         heldSince: Date? = nil, stops: [GoViewModel.TimelineStop] = []) {
        guard Self.heldForOneStop(payload: payload, heldSince: heldSince, removedAt: recordedAt, stops: stops) else { return }
        upsert(entry(from: payload, completedAt: recordedAt, didComplete: recordedAt >= payload.arrivalDate))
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

    /// `month` is 1-based; nil returns the whole year.
    func trips(in year: Int, month: Int?, calendar: Calendar = .current) -> [CompletedTrackedTrip] {
        let yearTrips = trips(in: year, calendar: calendar)
        guard let month else { return yearTrips }
        return yearTrips.filter { calendar.component(.month, from: $0.completedAt) == month }
    }

    /// Every year from the rider's first launch to now, plus any year with a
    /// recorded ride (e.g. history restored from before the install anchor). Newest first.
    func availableYears(since firstLaunch: Date, calendar: Calendar = .current) -> [Int] {
        let current = calendar.component(.year, from: Date())
        let first = min(calendar.component(.year, from: firstLaunch), current)
        var years = Set(first...current)
        years.formUnion(completedTrips.filter(\.didComplete).map { calendar.component(.year, from: $0.completedAt) })
        return years.sorted(by: >)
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
        // Discard legacy save-only entries created before the trip had even departed.
        return trips.filter { $0.didComplete || $0.completedAt > $0.departureDate }
            .sorted { $0.completedAt > $1.completedAt }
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

#if DEBUG
extension TransitHistoryStore {
    /// In-memory store seeded with `trips`, for SwiftUI previews.
    static func preview(trips: [CompletedTrackedTrip]) -> TransitHistoryStore {
        let defaults = UserDefaults(suiteName: "transitHistory.preview.\(UUID().uuidString)")!
        if let data = try? JSONEncoder().encode(trips) {
            defaults.set(data, forKey: storageKey)
        }
        return TransitHistoryStore(defaults: defaults)
    }
}
#endif

/// Apple Music Replay–style breakdown of a set of rides: top lines ("artists"),
/// top trips ("songs"), top stations ("albums") and milestones.
struct TransitReplay {
    struct LineStat: Identifiable {
        let lineCode: String
        let name: String
        let minutes: Int
        let rides: Int
        var id: String { lineCode }
    }

    struct TripStat: Identifiable {
        let fromCode: String
        let toCode: String
        let fromName: String
        let toName: String
        let lineCode: String?
        let lineName: String
        let rides: Int
        var id: String { "\(fromCode)-\(toCode)" }
    }

    struct StationStat: Identifiable {
        let code: String
        let name: String
        let lineCode: String?
        let lineName: String
        let visits: Int
        var id: String { code }
    }

    struct Milestone: Identifiable {
        enum Kind: String { case rides, kilometres, minutes }
        let kind: Kind
        let threshold: Int
        let reachedOn: Date
        var id: String { kind.rawValue }

        var title: String {
            switch kind {
            case .rides: return "Rides Taken"
            case .kilometres: return "Kilometres Travelled"
            case .minutes: return "Minutes on Board"
            }
        }
    }

    let rideCount: Int
    let totalMinutes: Int
    let topLines: [LineStat]
    let topTrips: [TripStat]
    let topStations: [StationStat]
    let milestones: [Milestone]

    var isEmpty: Bool { rideCount == 0 }

    init(trips: [CompletedTrackedTrip]) {
        rideCount = trips.count
        totalMinutes = Int((trips.reduce(0) { $0 + $1.rideDuration } / 60).rounded())

        topLines = Dictionary(grouping: trips) { GOLine.normalizedCode($0.lineCode) }
            .filter { !$0.key.isEmpty }
            .map { code, rides in
                LineStat(
                    lineCode: code,
                    name: GOLine.find(code: code)?.name ?? rides[0].lineName,
                    minutes: Int((rides.reduce(0) { $0 + $1.rideDuration } / 60).rounded()),
                    rides: rides.count
                )
            }
            .sorted { ($0.minutes, $0.rides) > ($1.minutes, $1.rides) }

        topTrips = Dictionary(grouping: trips) { "\($0.fromCode)-\($0.toCode)" }
            .values
            .map { rides in
                let first = rides[0]
                let lineCode = Self.dominantLineCode(in: rides)
                return TripStat(
                    fromCode: first.fromCode,
                    toCode: first.toCode,
                    fromName: Self.stationName(first.fromName, code: first.fromCode),
                    toName: Self.stationName(first.toName, code: first.toCode),
                    lineCode: lineCode,
                    lineName: Self.lineName(for: lineCode, fallback: first.lineName),
                    rides: rides.count
                )
            }
            .sorted { ($0.rides, $1.fromName) > ($1.rides, $0.fromName) }

        var stationTrips: [String: [CompletedTrackedTrip]] = [:]
        var stationNames: [String: String] = [:]
        for trip in trips {
            stationTrips[trip.fromCode, default: []].append(trip)
            stationTrips[trip.toCode, default: []].append(trip)
            stationNames[trip.fromCode] = stationNames[trip.fromCode] ?? trip.fromName
            stationNames[trip.toCode] = stationNames[trip.toCode] ?? trip.toName
        }
        topStations = stationTrips
            .map { code, visits in
                let lineCode = Self.dominantLineCode(in: visits)
                return StationStat(
                    code: code,
                    name: Self.stationName(stationNames[code], code: code),
                    lineCode: lineCode,
                    lineName: Self.lineName(for: lineCode, fallback: visits[0].lineName),
                    visits: visits.count
                )
            }
            .sorted { ($0.visits, $1.name) > ($1.visits, $0.name) }

        milestones = Self.milestones(for: trips)
    }

    private static let rideThresholds = [10, 25, 50, 100, 250, 500, 1_000]
    private static let kilometreThresholds = [100, 250, 500, 1_000, 2_500, 5_000, 10_000]
    private static let minuteThresholds = [1_000, 2_500, 5_000, 10_000, 25_000, 50_000]

    /// Highest threshold reached for each stat, dated by the ride that crossed it.
    private static func milestones(for trips: [CompletedTrackedTrip]) -> [Milestone] {
        let ordered = trips.sorted { $0.completedAt < $1.completedAt }
        var rides = 0
        var kilometres = 0.0
        var minutes = 0.0
        var reached: [Milestone.Kind: Milestone] = [:]

        func check(_ kind: Milestone.Kind, value: Double, thresholds: [Int], date: Date) {
            guard let threshold = thresholds.last(where: { Double($0) <= value }),
                  reached[kind]?.threshold != threshold else { return }
            reached[kind] = Milestone(kind: kind, threshold: threshold, reachedOn: date)
        }

        for trip in ordered {
            rides += 1
            kilometres += trip.distanceKilometres
            minutes += trip.rideDuration / 60
            check(.minutes, value: minutes, thresholds: minuteThresholds, date: trip.completedAt)
            check(.kilometres, value: kilometres, thresholds: kilometreThresholds, date: trip.completedAt)
            check(.rides, value: Double(rides), thresholds: rideThresholds, date: trip.completedAt)
        }
        return [Milestone.Kind.minutes, .kilometres, .rides].compactMap { reached[$0] }
    }

    private static func dominantLineCode(in trips: [CompletedTrackedTrip]) -> String? {
        Dictionary(grouping: trips.compactMap(\.lineCode)) { GOLine.normalizedCode($0) }
            .max { $0.value.count < $1.value.count }?.key
    }

    private static func lineName(for code: String?, fallback: String) -> String {
        GOLine.find(code: code)?.name ?? fallback
    }

    private static func stationName(_ stored: String?, code: String) -> String {
        let name = stored ?? GOStation.displayName(forStopCode: code)
        return name.replacingOccurrences(of: " GO", with: "")
    }
}
