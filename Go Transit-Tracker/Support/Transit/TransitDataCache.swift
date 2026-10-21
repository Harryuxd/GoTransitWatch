//
//  TransitDataCache.swift
//  Go Transit-Tracker
//
//  Durable offline snapshots in App Group defaults. Loaders return stale data for
//  instant paint; live refresh updates snapshots in the background.
//

import Foundation

/// JSON snapshots keyed by route / feed, stored in the App Group defaults.
enum TransitDataCache {
    /// Union / UP live-board poll cadence (not Live Activity).
    static let liveRefreshInterval: TimeInterval = 30
    /// Tracking + reminder Live Activity poll while the app is awake.
    static let liveActivityRefreshInterval: TimeInterval = 15
    /// How long a full-day Journey schedule stays reusable for Trips merges.
    static let scheduledTripsCacheTTL: TimeInterval = 15 * 60
    /// End-of-day “next train tomorrow” Journey sweep (many 2h windows).
    static let nextAvailableTripsCacheTTL: TimeInterval = 5 * 60
    /// Auto-refresh when today’s board has no upcoming departures (next is tomorrow).
    static let endOfDayLiveRefreshInterval: TimeInterval = 5 * 60
    /// Same, during late-night hours when the corridor is idle.
    static let overnightLiveRefreshInterval: TimeInterval = 10 * 60
    static let liveStaleThreshold: TimeInterval = 30
    static let offlineMaxAge: TimeInterval = 7 * 24 * 3600
    static let serviceDayGrace: TimeInterval = 24 * 3600
    /// Keep alerts on disk for offline paint even after the freshness window.
    static let alertsOfflineRetention: TimeInterval = 24 * 3600
    /// Skip network reload while the device snapshot is newer than this.
    static let alertsFreshTTL: TimeInterval = 10 * 60
    static let maxTripsRouteDayEntries = 30

    private static let prefix = "transit.cache.v1."
    // Older snapshots can contain bus trips mislabeled with rail corridor codes.
    private static let tripsPrefix = "\(prefix)trips.v2."
    private static let timelinePrefix = "\(prefix)timeline."

    // MARK: - Keys

    static func tripsKey(from: String, to: String, serviceDate: Date, mode: RouteServiceMode = .trains, upcoming: Bool = false) -> String {
        let day = dayFormatter.string(from: serviceDate)
        return "\(tripsPrefix)\(from.uppercased())|\(to.uppercased())|\(day)|\(mode.rawValue)|\(upcoming)"
    }

    static var alertsKey: String { "\(prefix)alerts" }
    static var unionKey: String { "\(prefix)union" }

    static func nextServiceKey(stopCode: String) -> String {
        "\(prefix)nextService.\(stopCode.uppercased())"
    }

    static func stopDetailsKey(stopCode: String) -> String {
        "\(prefix)stopDetails.\(stopCode.uppercased())"
    }

    static func stationPageKey(stopCode: String) -> String {
        "\(prefix)stationPage.\(stopCode.uppercased())"
    }

    static func timelineKey(
        tripNumber: String?,
        lineCode: String?,
        departDate: Date
    ) -> String {
        let day = dayFormatter.string(from: departDate)
        let minuteBucket = Int(departDate.timeIntervalSince1970 / 60)
        return "\(timelinePrefix).\(tripNumber ?? "-")|\(lineCode ?? "-")|\(day)|\(minuteBucket)"
    }

    // MARK: - Trips

    struct CachedTimelineStop: Codable, Hashable {
        let code: String
        let name: String
        let time: Date
        let scheduledTime: Date?
        let actualTime: Date?
        let isMajor: Bool
        let isPassed: Bool
    }

    struct CachedTrip: Codable, Hashable {
        let tripNumber: String?
        let lineCode: String?
        let lineName: String?
        let departDate: Date
        let arrivalDate: Date
        let duration: String
        let platform: String?
        let likelyPlatform: String?
        let likelyPlatformConfidence: Double?
        let likelyPlatformSampleSize: Int?
        let statusRaw: String
        let statusDetail: String?
        let modeRaw: String
        let timelineStops: [CachedTimelineStop]?
        let isExpress: Bool
        let isLastTrainToday: Bool
        let terminusStopCode: String?
        var journeyLegs: [GoViewModel.JourneyLeg]? = nil
        var isAccessible: Bool? = nil
    }

    struct TripsPayload: Codable {
        let trips: [CachedTrip]
        let routeFare: FareQuote?
        let serviceDateNotice: String?
        let selectedServiceDate: Date?
        let savedAt: Date
        /// The trip behind the "Show tomorrow's trains" button. Cached with the notice so a
        /// restored board never shows the notice without its button. Optional for old caches.
        var nextAvailableTrip: CachedTrip? = nil
    }

    static func saveTrips(_ payload: TripsPayload, key: String) {
        save(payload, key: key)
        pruneStaleEntries(now: payload.savedAt)
    }

    static func loadTrips(key: String, now: Date = Date()) -> TripsPayload? {
        guard let payload: TripsPayload = load(key: key) else { return nil }
        guard !isTripsPayloadExpiredForOffline(payload, key: key, now: now) else {
            remove(key: key)
            return nil
        }
        return payload
    }

    // MARK: - Alerts

    struct AlertsPayload: Codable {
        let serviceAlerts: [ServiceAlert]
        let infoAlerts: [ServiceAlert]
        let savedAt: Date
    }

    static func saveAlerts(_ payload: AlertsPayload) {
        save(payload, key: alertsKey)
    }

    static func loadAlerts(now: Date = Date()) -> AlertsPayload? {
        guard let payload: AlertsPayload = load(key: alertsKey) else { return nil }
        guard now.timeIntervalSince(payload.savedAt) <= alertsOfflineRetention else {
            remove(key: alertsKey)
            return nil
        }
        return payload
    }

    /// Fresh enough to skip a Metrolinx ServiceAlert/InfoAlert round-trip.
    static func isAlertsFresh(_ payload: AlertsPayload, now: Date = Date()) -> Bool {
        age(of: payload.savedAt, now: now) < alertsFreshTTL
    }

    // MARK: - Union

    struct UnionPayload: Codable {
        let departures: [Departure]
        let trips: [CachedTrip]
        /// Trip id → destination stop code for rebuilding destinationStations.
        let destinationStopCodes: [String: String]
        let savedAt: Date
    }

    static func saveUnion(_ payload: UnionPayload) {
        save(payload, key: unionKey)
    }

    static func loadUnion(now: Date = Date()) -> UnionPayload? {
        guard let payload: UnionPayload = load(key: unionKey) else { return nil }
        guard now.timeIntervalSince(payload.savedAt) <= offlineMaxAge else {
            remove(key: unionKey)
            return nil
        }
        return payload
    }

    // MARK: - Trip timeline

    struct TimelinePayload: Codable {
        let stops: [CachedTimelineStop]
        let savedAt: Date
        let serviceDate: Date
    }

    static func saveTimeline(_ payload: TimelinePayload, key: String) {
        save(payload, key: key)
        pruneTimelineEntries(now: payload.savedAt)
    }

    static func loadTimeline(key: String, now: Date = Date()) -> TimelinePayload? {
        guard let payload: TimelinePayload = load(key: key) else { return nil }
        guard !isTimelinePayloadExpiredForOffline(payload, now: now) else {
            remove(key: key)
            return nil
        }
        return payload
    }

    // MARK: - Station next service / details (map sheet)

    struct NextServicePayload: Codable {
        let stopCode: String
        let nextService: NextServiceData?
        let savedAt: Date
    }

    struct StopDetailsPayload: Codable {
        let stopCode: String
        let details: StopDetails?
        let savedAt: Date
    }

    static func saveNextService(_ payload: NextServicePayload) {
        save(payload, key: nextServiceKey(stopCode: payload.stopCode))
        pruneStationBoardEntries(now: payload.savedAt)
    }

    static func loadNextService(stopCode: String, now: Date = Date()) -> NextServicePayload? {
        let key = nextServiceKey(stopCode: stopCode)
        guard let payload: NextServicePayload = load(key: key) else { return nil }
        guard now.timeIntervalSince(payload.savedAt) <= offlineMaxAge else {
            remove(key: key)
            return nil
        }
        return payload
    }

    static func saveStopDetails(_ payload: StopDetailsPayload) {
        save(payload, key: stopDetailsKey(stopCode: payload.stopCode))
    }

    static func loadStopDetails(stopCode: String, now: Date = Date()) -> StopDetailsPayload? {
        let key = stopDetailsKey(stopCode: stopCode)
        guard let payload: StopDetailsPayload = load(key: key) else { return nil }
        guard now.timeIntervalSince(payload.savedAt) <= offlineMaxAge else {
            remove(key: key)
            return nil
        }
        return payload
    }

    static func saveStationPage(_ snapshot: GOStationPageSnapshot) {
        save(snapshot, key: stationPageKey(stopCode: snapshot.stopCode))
        pruneStationPageEntries(now: snapshot.savedAt)
    }

    static func loadStationPage(stopCode: String, now: Date = Date()) -> GOStationPageSnapshot? {
        let key = stationPageKey(stopCode: stopCode)
        guard let payload: GOStationPageSnapshot = load(key: key) else { return nil }
        guard now.timeIntervalSince(payload.savedAt) <= offlineMaxAge else {
            remove(key: key)
            return nil
        }
        return payload
    }

    private static let maxStationBoardEntries = 40
    private static let maxStationPageEntries = 60

    private static func pruneStationBoardEntries(now: Date = Date()) {
        let defaults = SharedDefaults.userDefaults()
        let prefix = "\(Self.prefix)nextService."
        var entries: [(key: String, savedAt: Date)] = []

        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            if let payload: NextServicePayload = load(key: key),
               now.timeIntervalSince(payload.savedAt) <= offlineMaxAge {
                entries.append((key, payload.savedAt))
            } else {
                remove(key: key)
            }
        }

        if entries.count > maxStationBoardEntries {
            let sorted = entries.sorted { $0.savedAt > $1.savedAt }
            for entry in sorted.dropFirst(maxStationBoardEntries) {
                remove(key: entry.key)
            }
        }
    }

    private static func pruneStationPageEntries(now: Date = Date()) {
        let defaults = SharedDefaults.userDefaults()
        let prefix = "\(Self.prefix)stationPage."
        var entries: [(key: String, savedAt: Date)] = []

        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            if let payload: GOStationPageSnapshot = load(key: key),
               now.timeIntervalSince(payload.savedAt) <= offlineMaxAge {
                entries.append((key, payload.savedAt))
            } else {
                remove(key: key)
            }
        }

        if entries.count > maxStationPageEntries {
            let sorted = entries.sorted { $0.savedAt > $1.savedAt }
            for entry in sorted.dropFirst(maxStationPageEntries) {
                remove(key: entry.key)
            }
        }
    }

    // MARK: - Freshness helpers

    static func age(of savedAt: Date, now: Date = Date()) -> TimeInterval {
        max(0, now.timeIntervalSince(savedAt))
    }

    static func isLiveStale(_ savedAt: Date, now: Date = Date(), threshold: TimeInterval = liveStaleThreshold) -> Bool {
        age(of: savedAt, now: now) > threshold
    }

    // MARK: - Mapping helpers

    @MainActor
    static func encode(_ stop: GoViewModel.TimelineStop) -> CachedTimelineStop {
        CachedTimelineStop(
            code: stop.code,
            name: stop.name,
            time: stop.time,
            scheduledTime: stop.scheduledTime,
            actualTime: stop.actualTime,
            isMajor: stop.isMajor,
            isPassed: stop.isPassed
        )
    }

    @MainActor
    static func decode(_ stop: CachedTimelineStop) -> GoViewModel.TimelineStop {
        GoViewModel.TimelineStop(
            code: stop.code,
            name: stop.name,
            time: stop.time,
            scheduledTime: stop.scheduledTime,
            actualTime: stop.actualTime,
            isMajor: stop.isMajor,
            isPassed: stop.isPassed
        )
    }

    @MainActor
    static func encode(_ trip: GoViewModel.GoTrip) -> CachedTrip {
        CachedTrip(
            tripNumber: trip.tripNumber,
            lineCode: trip.lineCode,
            lineName: trip.lineName,
            departDate: trip.departDate,
            arrivalDate: trip.arrivalDate,
            duration: trip.duration,
            platform: trip.platform,
            likelyPlatform: trip.likelyPlatform,
            likelyPlatformConfidence: trip.likelyPlatformConfidence,
            likelyPlatformSampleSize: trip.likelyPlatformSampleSize,
            statusRaw: statusString(trip.status),
            statusDetail: trip.statusDetail,
            modeRaw: trip.mode == .bus ? "bus" : "train",
            timelineStops: trip.timelineStops?.map(encode),
            isExpress: trip.isExpress,
            isLastTrainToday: trip.isLastTrainToday,
            terminusStopCode: trip.terminusStopCode,
            journeyLegs: trip.journeyLegs,
            isAccessible: trip.isAccessible
        )
    }

    @MainActor
    static func decode(_ trip: CachedTrip) -> GoViewModel.GoTrip {
        GoViewModel.GoTrip(
            tripNumber: trip.tripNumber,
            lineCode: trip.lineCode,
            lineName: trip.lineName,
            departDate: trip.departDate,
            arrivalDate: trip.arrivalDate,
            duration: trip.duration,
            platform: trip.platform,
            likelyPlatform: trip.likelyPlatform,
            likelyPlatformConfidence: trip.likelyPlatformConfidence,
            likelyPlatformSampleSize: trip.likelyPlatformSampleSize,
            status: DepartureStatus(fromString: trip.statusRaw),
            statusDetail: trip.statusDetail,
            mode: trip.modeRaw == "bus" ? .bus : .train,
            timelineStops: trip.timelineStops?.map(decode),
            isExpress: trip.isExpress,
            isLastTrainToday: trip.isLastTrainToday,
            terminusStopCode: trip.terminusStopCode,
            journeyLegs: trip.journeyLegs,
            isAccessible: trip.isAccessible ?? false
        )
    }

    /// Saved Journey data represents a timetable, never a current live status.
    @MainActor
    static func decodeScheduled(_ trip: CachedTrip) -> GoViewModel.GoTrip {
        GoViewModel.GoTrip(
            tripNumber: trip.tripNumber, lineCode: trip.lineCode, lineName: trip.lineName,
            departDate: trip.departDate, arrivalDate: trip.arrivalDate, duration: trip.duration,
            platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil, status: .scheduled, statusDetail: nil,
            mode: trip.modeRaw == "bus" ? .bus : .train,
            timelineStops: trip.timelineStops?.map { stop in
                GoViewModel.TimelineStop(code: stop.code, name: stop.name,
                    time: stop.scheduledTime ?? stop.time, scheduledTime: stop.scheduledTime,
                    actualTime: nil, isMajor: stop.isMajor, isPassed: false)
            },
            isExpress: trip.isExpress, isLastTrainToday: trip.isLastTrainToday,
            terminusStopCode: trip.terminusStopCode,
            journeyLegs: trip.journeyLegs,
            isAccessible: trip.isAccessible ?? false
        )
    }

    // MARK: - Storage

    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        return formatter
    }()

    private static func statusString(_ status: DepartureStatus) -> String {
        switch status {
        case .onTime: return "on time"
        case .early: return "early"
        case .delayed: return "delayed"
        case .cancelled: return "cancelled"
        case .boarding: return "boarding"
        case .departed: return "departed"
        case .scheduled: return "scheduled"
        case .trackingUnavailable: return "unavailable"
        }
    }

    private static func isTripsPayloadExpiredForOffline(
        _ payload: TripsPayload,
        key: String,
        now: Date
    ) -> Bool {
        if now.timeIntervalSince(payload.savedAt) > offlineMaxAge { return true }
        guard let serviceDate = payload.selectedServiceDate ?? serviceDate(fromTripsKey: key) else {
            return false
        }
        return isServiceDayExpired(serviceDate, now: now)
    }

    private static func isTimelinePayloadExpiredForOffline(_ payload: TimelinePayload, now: Date) -> Bool {
        if now.timeIntervalSince(payload.savedAt) > offlineMaxAge { return true }
        return isServiceDayExpired(payload.serviceDate, now: now)
    }

    private static func isServiceDayExpired(_ serviceDate: Date, now: Date) -> Bool {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: serviceDate)
        guard let endOfGrace = calendar.date(byAdding: .second, value: Int(serviceDayGrace), to: start) else {
            return false
        }
        guard let dayAfter = calendar.date(byAdding: .day, value: 1, to: start) else {
            return now > endOfGrace
        }
        let expiry = dayAfter.addingTimeInterval(serviceDayGrace)
        return now > expiry
    }

    private static func serviceDate(fromTripsKey key: String) -> Date? {
        guard let dayToken = key.split(separator: "|").last else { return nil }
        return dayFormatter.date(from: String(dayToken))
    }

    private static func pruneStaleEntries(now: Date = Date()) {
        let defaults = SharedDefaults.userDefaults()
        var tripEntries: [(key: String, savedAt: Date)] = []

        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(tripsPrefix) {
            if let payload: TripsPayload = load(key: key),
               !isTripsPayloadExpiredForOffline(payload, key: key, now: now) {
                tripEntries.append((key, payload.savedAt))
            } else {
                remove(key: key)
            }
        }

        if tripEntries.count > maxTripsRouteDayEntries {
            let sorted = tripEntries.sorted { $0.savedAt > $1.savedAt }
            for entry in sorted.dropFirst(maxTripsRouteDayEntries) {
                remove(key: entry.key)
            }
        }
    }

    private static func pruneTimelineEntries(now: Date = Date()) {
        let defaults = SharedDefaults.userDefaults()
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(timelinePrefix) {
            if let payload: TimelinePayload = load(key: key),
               !isTimelinePayloadExpiredForOffline(payload, now: now) {
                continue
            }
            remove(key: key)
        }
    }

    private static func save<T: Encodable>(_ value: T, key: String) {
        do {
            let data = try JSONEncoder().encode(value)
            SharedDefaults.userDefaults().set(data, forKey: key)
        } catch {
            print("[TransitDataCache] save failed \(key): \(error.localizedDescription)")
        }
    }

    private static func load<T: Decodable>(key: String) -> T? {
        guard let data = SharedDefaults.userDefaults().data(forKey: key) else { return nil }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            print("[TransitDataCache] load failed \(key): \(error.localizedDescription)")
            return nil
        }
    }

    private static func remove(key: String) {
        SharedDefaults.userDefaults().removeObject(forKey: key)
    }
}
