import Foundation
import Combine
import SwiftUI
import CoreLocation

@MainActor
private enum StopNameDirectory {
    private struct CacheSnapshot: Codable {
        let lookup: [String: String]
        let updatedAt: Date
    }

    private static var lookup: [String: String] = [:]
    private static var hasLoaded = false
    private static let cacheTTL: TimeInterval = 24 * 60 * 60

    static func loadIfNeeded(service: GOTransitService) async {
        guard !hasLoaded else { return }
        hasLoaded = true

        if let cached = cachedLookup() {
            lookup = cached
            return
        }

        do {
            let response = try await service.getAllStops()
            lookup = (response.stops ?? []).reduce(into: [:]) { partial, stop in
                let name = stop.displayName
                [stop.stopCode, stop.locationCode, stop.publicStopId].forEach { code in
                    guard let code, !code.isEmpty else { return }
                    partial[code] = name
                    partial[code.trimmingLeadingZeros()] = name
                }
            }
            persist(lookup)
        } catch {
            lookup = [:]
        }
    }

    static func name(for code: String?) -> String? {
        guard let code, !code.isEmpty else { return nil }
        return lookup[code] ?? lookup[code.trimmingLeadingZeros()]
    }

    private static func cachedLookup() -> [String: String]? {
        guard let data = SharedDefaults.userDefaults().data(forKey: SharedDefaults.stopNameDirectoryCacheKey),
              let snapshot = try? JSONDecoder().decode(CacheSnapshot.self, from: data),
              Date().timeIntervalSince(snapshot.updatedAt) < cacheTTL,
              !snapshot.lookup.isEmpty else {
            return nil
        }
        return snapshot.lookup
    }

    private static func persist(_ lookup: [String: String]) {
        let snapshot = CacheSnapshot(lookup: lookup, updatedAt: Date())
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        SharedDefaults.userDefaults().set(data, forKey: SharedDefaults.stopNameDirectoryCacheKey)
    }
}

private func timelineStopHasPassed(status rawStatus: String?) -> Bool {
    guard let rawStatus else { return false }
    let status = rawStatus
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()
    return ["x", "departed", "passed", "past", "completed", "left"].contains(status)
}

/// Builds a timeline stop from Metrolinx trip JSON, preferring Scheduled + Computed when present.
private func timelineStop(
    from dictionary: [String: Any],
    referenceDate: Date,
    parseDate: (String?) -> Date?
) -> GoViewModel.TimelineStop? {
    func stringValue(forKeys keys: [String], in dict: [String: Any]) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty { return value }
            if let value = dict[key] as? NSNumber { return value.stringValue }
        }
        return nil
    }

    guard let code = stringValue(forKeys: ["Code", "StopCode", "LocationCode"], in: dictionary) else {
        return nil
    }

    let name = stringValue(forKeys: ["PublicStopName", "StopName", "Name", "LocationName"], in: dictionary)
        ?? StopNameDirectory.name(for: code)
        ?? GOStation.displayName(forStopCode: code)

    let departureContainer = dictionary["DepartureTime"] as? [String: Any]
    let arrivalContainer = dictionary["ArrivalTime"] as? [String: Any]

    let scheduledRaw = stringValue(forKeys: ["Scheduled"], in: departureContainer ?? [:])
        ?? stringValue(forKeys: ["Scheduled"], in: arrivalContainer ?? [:])
        ?? stringValue(forKeys: ["ScheduledTime", "sortingTime", "SortingTime", "Time"], in: dictionary)

    let computedRaw = stringValue(forKeys: ["Computed"], in: departureContainer ?? [:])
        ?? stringValue(forKeys: ["Computed"], in: arrivalContainer ?? [:])
        ?? stringValue(forKeys: ["ComputedTime", "EstimatedTime", "ActualTime"], in: dictionary)

    let scheduled = parseDate(scheduledRaw)
    let actual = parseDate(computedRaw)
    guard let primary = actual ?? scheduled ?? parseDate(
        stringValue(forKeys: ["sortingTime", "SortingTime", "Time", "DepartureTime"], in: dictionary)
    ) else {
        return nil
    }

    let rawStatus = stringValue(forKeys: ["Status", "DepartureStatus", "StopStatus"], in: dictionary)
    let isMajor = (dictionary["IsMajor"] as? Bool)
        ?? (dictionary["isMajor"] as? Bool)
        ?? false

    // Only keep an actual time when it differs from schedule (delay / early).
    let distinctActual: Date? = {
        guard let scheduled, let actual else { return actual }
        return abs(actual.timeIntervalSince(scheduled)) >= 45 ? actual : nil
    }()

    return GoViewModel.TimelineStop(
        code: code,
        name: name,
        time: primary,
        scheduledTime: scheduled ?? primary,
        actualTime: distinctActual,
        isMajor: isMajor,
        isPassed: timelineStopHasPassed(status: rawStatus)
    )
}

/// Walks Metrolinx trip JSON and collects stop dictionaries.
/// Handles both shapes: `"Stops": [ {...} ]` and `"Stops": { "Stop": [ {...} ] }`.
private func findTripScheduleStopDictionaries(in object: Any) -> [[String: Any]] {
    if let dictionary = object as? [String: Any] {
        if let stops = dictionary["Stops"] as? [[String: Any]] {
            return stops
        }
        if let stopsContainer = dictionary["Stops"] as? [String: Any],
           let stops = stopsContainer["Stop"] as? [[String: Any]] {
            return stops
        }
        if let singleStop = dictionary["Stops"] as? [String: Any],
           singleStop["Code"] != nil || singleStop["StopCode"] != nil {
            return [singleStop]
        }
        if let stops = dictionary["Stop"] as? [[String: Any]] {
            return stops
        }
        if let singleStop = dictionary["Stop"] as? [String: Any] {
            return [singleStop]
        }

        for value in dictionary.values {
            let nested = findTripScheduleStopDictionaries(in: value)
            if !nested.isEmpty { return nested }
        }
    }

    if let array = object as? [Any] {
        for item in array {
            let nested = findTripScheduleStopDictionaries(in: item)
            if !nested.isEmpty { return nested }
        }
    }

    return []
}

/// Maps any station code onto Metrolinx LocationCode (legacy aliases included).
private func normalizedTripScheduleStopCode(_ code: String) -> String {
    GOStation.scheduleStopCode(for: code)
}

/// Keeps the boarded segment from → to when both codes appear on the trip.
private func sliceTimelineStops(
    _ stops: [GoViewModel.TimelineStop],
    fromCode: String?,
    toCode: String?
) -> [GoViewModel.TimelineStop] {
    guard let fromCode, let toCode,
          !fromCode.isEmpty, !toCode.isEmpty else {
        return stops
    }

    let normalizedFrom = normalizedTripScheduleStopCode(fromCode)
    let normalizedTo = normalizedTripScheduleStopCode(toCode)

    guard let startIndex = stops.firstIndex(where: {
        normalizedTripScheduleStopCode($0.code) == normalizedFrom
    }),
    let endIndex = stops.lastIndex(where: {
        normalizedTripScheduleStopCode($0.code) == normalizedTo
    }),
    startIndex <= endIndex else {
        return stops
    }

    return Array(stops[startIndex...endIndex])
}

// MARK: - Go ViewModel
@MainActor
class GoViewModel: ObservableObject {
    private struct PlatformPattern: Codable {
        var total: Int
        var counts: [String: Int]
        var updatedAt: Date
    }

    private struct PlatformPrediction {
        let platform: String
        let confidence: Double
        let sampleSize: Int
    }

    private enum FareCacheEntry {
        case fare(FareQuote)
        case unavailable
    }

    struct TimelineStop: Identifiable, Hashable {
        let code: String
        let name: String
        /// Primary time used for sorting / “passed” checks (actual when delayed, else scheduled).
        let time: Date
        let scheduledTime: Date?
        let actualTime: Date?
        let isMajor: Bool
        let isPassed: Bool

        var id: String { "\(code)-\(time.timeIntervalSince1970)" }

        /// True when Metrolinx returned a computed time that differs from schedule.
        var showsScheduledAndActual: Bool {
            guard let scheduledTime, let actualTime else { return false }
            return abs(actualTime.timeIntervalSince(scheduledTime)) >= 45
        }

        init(
            code: String,
            name: String,
            time: Date,
            scheduledTime: Date? = nil,
            actualTime: Date? = nil,
            isMajor: Bool,
            isPassed: Bool
        ) {
            self.code = code
            self.name = name
            self.time = time
            self.scheduledTime = scheduledTime ?? time
            self.actualTime = actualTime
            self.isMajor = isMajor
            self.isPassed = isPassed
        }
    }

    @Published var fromStation: GOStation = .union
    @Published var toStation: GOStation = .union
    @Published var hasManualFrom = false

    @Published var trips: [GoTrip] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var isShowingCachedData = false
    @Published var lastUpdated: Date?
    @Published var searchText: String = ""
    @Published var routeFare: FareQuote?
    @Published var nextAvailableTrip: GoTrip?
    @Published var selectedServiceDate: Date = Date()
    @Published var serviceDateNotice: String?
    /// Active train departures at Union — powers the hub carousel badge.
    @Published private(set) var unionActiveTrainCount: Int?

    @Published var showFromPicker = false
    @Published var showToPicker = false

    private let service: GOTransitService
    private let settings: AppSettings
    private let platformPatternsKey = SharedDefaults.platformPatternsKey
    private var refreshTimer: Timer?
    private var platformBootstrapTask: Task<Void, Never>?
    private var loadTripsRequestID = UUID()
    private var platformPatterns: [String: PlatformPattern] = [:]
    private var fareCache: [String: FareCacheEntry] = [:]
    /// In-memory full-day Journey schedule so live polls only hit NextService.
    private var scheduledTripsMemoryCache: ScheduledTripsCacheEntry?

    private struct ScheduledTripsCacheEntry {
        let fromCode: String
        let toCode: String
        let serviceDay: Date
        let includeBuses: Bool
        let trips: [GoTrip]
        let fetchedAt: Date
    }

    enum ServiceMode { case train, bus }

    struct GoTrip: Identifiable {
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
        let status: DepartureStatus
        let statusDetail: String?
        let mode: ServiceMode
        let timelineStops: [TimelineStop]?
        let isExpress: Bool
        let isLastTrainToday: Bool

        init(
            tripNumber: String?,
            lineCode: String?,
            lineName: String?,
            departDate: Date,
            arrivalDate: Date,
            duration: String,
            platform: String?,
            likelyPlatform: String?,
            likelyPlatformConfidence: Double?,
            likelyPlatformSampleSize: Int?,
            status: DepartureStatus,
            statusDetail: String?,
            mode: ServiceMode,
            timelineStops: [TimelineStop]?,
            isExpress: Bool = false,
            isLastTrainToday: Bool = false
        ) {
            self.tripNumber = tripNumber
            self.lineCode = lineCode
            self.lineName = lineName
            self.departDate = departDate
            self.arrivalDate = arrivalDate
            self.duration = duration
            self.platform = platform
            self.likelyPlatform = likelyPlatform
            self.likelyPlatformConfidence = likelyPlatformConfidence
            self.likelyPlatformSampleSize = likelyPlatformSampleSize
            self.status = status
            self.statusDetail = statusDetail
            self.mode = mode
            self.timelineStops = timelineStops
            self.isExpress = isExpress
            self.isLastTrainToday = isLastTrainToday
        }

        var id: String {
            let minuteBucket = Int(departDate.timeIntervalSince1970 / 60)
            return "\(tripNumber ?? "-")|\(lineCode ?? "-")|\(minuteBucket)"
        }

        /// Union board / trip list — still boarding or yet to depart.
        func isActiveForBoard(now: Date = Date()) -> Bool {
            if status == .departed { return false }
            if status == .boarding { return true }
            return departDate > now
        }

        func withLastTrainToday(_ flag: Bool) -> GoTrip {
            GoTrip(
                tripNumber: tripNumber,
                lineCode: lineCode,
                lineName: lineName,
                departDate: departDate,
                arrivalDate: arrivalDate,
                duration: duration,
                platform: platform,
                likelyPlatform: likelyPlatform,
                likelyPlatformConfidence: likelyPlatformConfidence,
                likelyPlatformSampleSize: likelyPlatformSampleSize,
                status: status,
                statusDetail: statusDetail,
                mode: mode,
                timelineStops: timelineStops,
                isExpress: isExpress,
                isLastTrainToday: flag
            )
        }

        func mergedWithScheduledMetadata(_ scheduled: GoTrip) -> GoTrip {
            let adjustedArrivalDate: Date = {
                let departureOffset = departDate.timeIntervalSince(scheduled.departDate)
                return scheduled.arrivalDate.addingTimeInterval(departureOffset)
            }()

            let adjustedDuration: String = {
                let totalMinutes = max(1, Int(round(adjustedArrivalDate.timeIntervalSince(departDate) / 60)))
                let hours = totalMinutes / 60
                let minutes = totalMinutes % 60
                if hours == 0 { return "\(minutes)m" }
                if minutes == 0 { return "\(hours)h" }
                return "\(hours)h \(minutes)m"
            }()

            return GoTrip(
                tripNumber: tripNumber ?? scheduled.tripNumber,
                lineCode: lineCode ?? scheduled.lineCode,
                lineName: lineName ?? scheduled.lineName,
                departDate: departDate,
                arrivalDate: adjustedArrivalDate,
                duration: adjustedDuration,
                platform: platform,
                // Confirmed platform wins — don't keep a stale prediction beside it.
                likelyPlatform: platform == nil ? (likelyPlatform ?? scheduled.likelyPlatform) : nil,
                likelyPlatformConfidence: platform == nil
                    ? (likelyPlatformConfidence ?? scheduled.likelyPlatformConfidence)
                    : nil,
                likelyPlatformSampleSize: platform == nil
                    ? (likelyPlatformSampleSize ?? scheduled.likelyPlatformSampleSize)
                    : nil,
                status: status,
                statusDetail: statusDetail,
                mode: mode,
                timelineStops: timelineStops ?? scheduled.timelineStops,
                isExpress: isExpress || scheduled.isExpress,
                isLastTrainToday: isLastTrainToday || scheduled.isLastTrainToday
            )
        }
    }

    var sameStation: Bool { fromStation.stopCode == toStation.stopCode }

    var isSelectedDateToday: Bool {
        Calendar.current.isDate(selectedServiceDate, inSameDayAs: Date())
    }

    private var isSelectedDateTodayOrEarlier: Bool {
        let calendar = Calendar.current
        return calendar.startOfDay(for: selectedServiceDate) <= calendar.startOfDay(for: Date())
    }

    private var fareRouteKey: String {
        "\(fromStation.stopCode)|\(toStation.stopCode)"
    }

    var filteredTrips: [GoTrip] {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        let searched: [GoTrip]
        if q.isEmpty {
            searched = trips
        } else {
            searched = trips.filter {
                ($0.lineCode?.localizedCaseInsensitiveContains(q) ?? false) ||
                ($0.lineName?.localizedCaseInsensitiveContains(q) ?? false) ||
                ($0.tripNumber?.localizedCaseInsensitiveContains(q) ?? false)
            }
        }
        return searched
    }

    init(service: GOTransitService? = nil, settings: AppSettings? = nil) {
        self.service = service ?? .shared
        self.settings = settings ?? .shared
        let fallbackDestination = GOStation.station(forStopCode: "KI") ?? .union
        if let savedFrom = GOStation.station(forStopCode: self.settings.lastFromStopCode) {
            fromStation = savedFrom
        }
        if let savedTo = GOStation.station(forStopCode: self.settings.lastToStopCode) {
            toStation = savedTo
        } else {
            toStation = fallbackDestination
        }
        loadPlatformPatterns()
        persistRouteSelection()
    }

    func applyNearestStation(_ station: GOStation, force: Bool = false) {
        guard force || !hasManualFrom else { return }
        hasManualFrom = !force
        fromStation = station
        if fromStation.stopCode == toStation.stopCode {
            toStation = GOStation.station(forStopCode: "KI") ?? .union
        }
        persistRouteSelection()
        Task { await loadTrips() }
    }

    func selectFrom(_ station: GOStation) {
        hasManualFrom = true
        fromStation = station
        showFromPicker = false
        trips = []
        isLoading = true
        if fromStation.stopCode == toStation.stopCode {
            toStation = (fromStation.stopCode == "UN")
                ? (GOStation.bundled.first { $0.stopCode != "UN" } ?? .union)
                : .union
        } else if Set(fromStation.lines).isDisjoint(with: Set(toStation.lines)) {
            toStation = fromStation.stopCode == "UN"
                ? (GOStation.bundled.first { $0.stopCode != "UN" } ?? .union)
                : .union
        }
        routeFare = cachedFare(for: fareRouteKey)
        persistRouteSelection()
        Task { await loadTrips() }
    }

    func selectTo(_ station: GOStation) {
        toStation = station
        showToPicker = false
        trips = []
        isLoading = true
        if toStation.stopCode == fromStation.stopCode {
            fromStation = (toStation.stopCode == "UN")
                ? (GOStation.bundled.first { $0.stopCode != "UN" } ?? .union)
                : .union
        }
        routeFare = cachedFare(for: fareRouteKey)
        persistRouteSelection()
        Task { await loadTrips() }
    }

    func applyLineScope(_ lineCode: String) {
        let stations = GOStation.stations(forLine: lineCode)
        let nonUnionStations = stations.filter { $0.stopCode != GOStation.union.stopCode }
        guard !stations.isEmpty else { return }

        let fromIsValid = fromStation.lines.contains(lineCode)
        let toIsValid = toStation.lines.contains(lineCode)

        if fromIsValid, toIsValid, fromStation.stopCode != toStation.stopCode {
            return
        }

        if fromStation.stopCode == GOStation.union.stopCode {
            toStation = (toIsValid && toStation.stopCode != GOStation.union.stopCode)
                ? toStation
                : (nonUnionStations.last ?? stations.last ?? GOStation.union)
        } else if toStation.stopCode == GOStation.union.stopCode {
            fromStation = (fromIsValid && fromStation.stopCode != GOStation.union.stopCode)
                ? fromStation
                : (nonUnionStations.first ?? stations.first ?? GOStation.union)
        } else {
            fromStation = fromIsValid ? fromStation : GOStation.union
            toStation = (toIsValid && toStation.stopCode != fromStation.stopCode)
                ? toStation
                : (fromStation.stopCode == GOStation.union.stopCode ? (nonUnionStations.last ?? stations.last ?? GOStation.union) : GOStation.union)
        }

        if fromStation.stopCode == toStation.stopCode {
            if fromStation.stopCode == GOStation.union.stopCode {
                toStation = nonUnionStations.last ?? stations.last ?? toStation
            } else {
                toStation = GOStation.union
            }
        }

        hasManualFrom = true
        trips = []
        routeFare = cachedFare(for: fareRouteKey)
        isLoading = true
        persistRouteSelection()
        Task { await loadTrips() }
    }

    func swapStations() {
        hasManualFrom = true
        let tmp = fromStation
        fromStation = toStation
        toStation = tmp
        persistRouteSelection()
        trips = []
        routeFare = cachedFare(for: fareRouteKey)
        isLoading = true
        Task { await loadTrips() }
    }

    func applyExternalRoute(fromCode: String, toCode: String) {
        guard let fromStation = GOStation.station(forStopCode: fromCode),
              let toStation = GOStation.station(forStopCode: toCode),
              fromStation.stopCode != toStation.stopCode else { return }

        hasManualFrom = true
        self.fromStation = fromStation
        self.toStation = toStation
        trips = []
        routeFare = cachedFare(for: fareRouteKey)
        isLoading = true
        persistRouteSelection()
        Task { await loadTrips() }
    }

    private func persistRouteSelection() {
        let fromCode = fromStation.stopCode
        let toCode = toStation.stopCode

        // Defer settings writes to the next run loop tick to avoid publishing
        // changes while SwiftUI is in the middle of a view update pass.
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.settings.lastFromStopCode != fromCode {
                self.settings.lastFromStopCode = fromCode
            }
            if self.settings.lastToStopCode != toCode {
                self.settings.lastToStopCode = toCode
            }
        }
    }

    /// Loads (or refreshes) the Trips board.
    /// - Parameter forceScheduleRefresh: When true (pull-to-refresh), refetch the full-day
    ///   Journey schedule. Auto-refresh polls keep the cached day schedule and only update live.
    func refreshUnionTrainCount() async {
        let now = Date()
        if let cached = TransitDataCache.loadUnion() {
            let trains = cached.trips
                .map(TransitDataCache.decode)
                .filter { $0.mode == .train }
            unionActiveTrainCount = trains.filter { $0.isActiveForBoard(now: now) }.count
        }

        do {
            let response = try await service.getUnionDepartures()
            let trains = UnionViewModel.activeTrainTrips(from: response)
            unionActiveTrainCount = trains.filter { $0.isActiveForBoard(now: now) }.count
        } catch {
            // Keep the cached count when live refresh fails.
        }
    }

    func loadTrips(forceScheduleRefresh: Bool = false) async {
        let requestID = UUID()
        loadTripsRequestID = requestID

        guard !sameStation else {
            trips = []
            routeFare = nil
            nextAvailableTrip = nil
            serviceDateNotice = nil
            isLoading = false
            return
        }

        let cacheKey = TransitDataCache.tripsKey(
            from: fromStation.stopCode,
            to: toStation.stopCode,
            serviceDate: selectedServiceDate
        )
        let cachedPayload = TransitDataCache.loadTrips(key: cacheKey)
        // Only hydrate from disk when the list is empty (first paint / route change).
        // Re-applying cache on every poll was resetting lastUpdated and masking live updates.
        var paintedFromCache = false
        if trips.isEmpty, let cached = cachedPayload {
            applyTripsCache(cached)
            paintedFromCache = true
        }

        isLoading = trips.isEmpty
        error = nil
        isShowingCachedData = false
        if trips.isEmpty {
            routeFare = cachedFare(for: fareRouteKey)
        }
        nextAvailableTrip = nil
        if !paintedFromCache, trips.isEmpty {
            serviceDateNotice = nil
        }

        var didRefreshFromNetwork = false

        do {
            async let fareTask = loadFareSummary(from: fromStation.stopCode, to: toStation.stopCode, routeKey: fareRouteKey)

            if isSelectedDateToday {
                let liveStopCode = normalizedScheduleStopCode(fromStation.stopCode)
                let response = try await service.getNextService(stopCode: liveStopCode)
                guard loadTripsRequestID == requestID else { return }

                let parsedTrips = parseNextService(response)
                if !parsedTrips.isEmpty {
                    // Paint live trips immediately so route switches aren't blank during the day sweep.
                    trips = annotateLastTrain(on: selectedServiceDate, parsedTrips)
                    isLoading = false
                    lastUpdated = Date()

                    if parsedTrips.count < 6 {
                        // Sparse live board: enrich with day schedule (cached / parallel windows).
                        let scheduledTrips = await loadScheduledTrips(
                            for: selectedServiceDate,
                            forceRefresh: forceScheduleRefresh
                        )
                        guard loadTripsRequestID == requestID else { return }
                        trips = annotateLastTrain(
                            on: selectedServiceDate,
                            mergeLiveTrips(parsedTrips, withScheduled: scheduledTrips)
                        )
                    }
                } else {
                    trips = annotateLastTrain(
                        on: selectedServiceDate,
                        await loadScheduledTrips(for: selectedServiceDate, forceRefresh: forceScheduleRefresh)
                    )
                }
            } else {
                trips = annotateLastTrain(
                    on: selectedServiceDate,
                    await loadScheduledTrips(for: selectedServiceDate, forceRefresh: forceScheduleRefresh)
                )
            }

            let fare = await fareTask
            guard loadTripsRequestID == requestID else { return }
            routeFare = fare
            isShowingCachedData = false
            error = nil
            didRefreshFromNetwork = true
        } catch {
            guard loadTripsRequestID == requestID else { return }

            async let fareTask = loadFareSummary(from: fromStation.stopCode, to: toStation.stopCode, routeKey: fareRouteKey)

            let scheduledTrips = await loadScheduledTrips(
                for: selectedServiceDate,
                forceRefresh: forceScheduleRefresh
            )
            if scheduledTrips.isEmpty {
                if paintedFromCache || cachedPayload != nil {
                    if let cached = cachedPayload ?? TransitDataCache.loadTrips(key: cacheKey) {
                        applyTripsCache(cached)
                    }
                    isShowingCachedData = true
                    self.error = nil
                } else {
                    self.error = error.localizedDescription
                    trips = []
                }
            } else {
                trips = annotateLastTrain(on: selectedServiceDate, scheduledTrips)
                isShowingCachedData = false
                self.error = nil
                didRefreshFromNetwork = true
            }

            let fare = await fareTask
            guard loadTripsRequestID == requestID else { return }
            routeFare = fare
        }

        if shouldAdvanceToNextAvailableTrain(trips) {
            let upcomingTrips = await loadNextAvailableTrips(from: selectedServiceDate)
            guard loadTripsRequestID == requestID else { return }
            if let firstTrip = upcomingTrips.first {
                let originalDate = selectedServiceDate
                let nextServiceDate = Calendar.current.startOfDay(for: firstTrip.departDate)
                selectedServiceDate = nextServiceDate
                trips = annotateLastTrain(on: nextServiceDate, Array(upcomingTrips.prefix(10)))
                nextAvailableTrip = nil
                serviceDateNotice = nextServiceDateNotice(from: originalDate, to: nextServiceDate)
                if !isSelectedDateToday {
                    stopAutoRefresh()
                }
            } else {
                trips = []
                nextAvailableTrip = nil
                serviceDateNotice = nil
            }
        } else {
            nextAvailableTrip = nil
            // Drop a stale end-of-day banner if we're back on today's live board.
            if isSelectedDateToday {
                serviceDateNotice = nil
            }
        }

        guard loadTripsRequestID == requestID else { return }
        isLoading = false
        if didRefreshFromNetwork {
            lastUpdated = Date()
            isShowingCachedData = false
            TransitDataCache.saveTrips(
                TransitDataCache.TripsPayload(
                    trips: trips.map(TransitDataCache.encode),
                    routeFare: routeFare,
                    serviceDateNotice: serviceDateNotice,
                    selectedServiceDate: selectedServiceDate,
                    savedAt: lastUpdated ?? Date()
                ),
                key: TransitDataCache.tripsKey(
                    from: fromStation.stopCode,
                    to: toStation.stopCode,
                    serviceDate: selectedServiceDate
                )
            )
        }
        if settings.autoRefreshDepartures, isSelectedDateToday, refreshTimer != nil {
            scheduleNextRefresh()
        }
        print("[GoViewModel] \(fromStation.stopCode) -> \(toStation.stopCode) | trips=\(trips.count) | sample=\(trips.prefix(3).map { "\($0.departDate.formattedTransitTime(using: settings.timeFormat)) \($0.lineCode ?? "-")" }.joined(separator: ", "))")
    }

    private func applyTripsCache(_ cached: TransitDataCache.TripsPayload) {
        trips = cached.trips.map(TransitDataCache.decode)
        routeFare = cached.routeFare
        serviceDateNotice = cached.serviceDateNotice
        if let cachedDate = cached.selectedServiceDate {
            selectedServiceDate = cachedDate
        }
        lastUpdated = cached.savedAt
        isLoading = false
    }

    private func mergeLiveTrips(_ live: [GoTrip], withScheduled scheduled: [GoTrip]) -> [GoTrip] {
        var merged = Dictionary(uniqueKeysWithValues: live.map { ($0.id, $0) })

        for trip in scheduled {
            if let existing = merged[trip.id] {
                merged[trip.id] = existing.mergedWithScheduledMetadata(trip)
            } else {
                merged[trip.id] = trip
            }
        }

        return Array(merged.values)
            .sorted { $0.departDate < $1.departDate }
            .prefix(40)
            .map { $0 }
    }

    func setSelectedServiceDate(_ date: Date) {
        selectedServiceDate = date
        trips = []
        nextAvailableTrip = nil
        serviceDateNotice = nil
        isLoading = true
        if isSelectedDateToday {
            if settings.autoRefreshDepartures {
                startAutoRefresh()
            }
        } else {
            stopAutoRefresh()
        }
        Task { await loadTrips() }
    }

    private func annotateLastTrain(on serviceDate: Date, _ trips: [GoTrip]) -> [GoTrip] {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: serviceDate)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay
        let lastTrainTodayID = trips
            .filter {
                $0.mode == .train &&
                $0.status != .cancelled &&
                $0.departDate >= startOfDay &&
                $0.departDate < endOfDay
            }
            .max(by: { $0.departDate < $1.departDate })?
            .id

        return trips.map { trip in
            trip.withLastTrainToday(lastTrainTodayID == trip.id)
        }
    }

    private func shouldAdvanceToNextAvailableTrain(_ trips: [GoTrip], referenceDate: Date = Date()) -> Bool {
        guard isSelectedDateTodayOrEarlier else { return false }

        // Stay on today when buses remain and the user opted into GO buses.
        return !trips.contains {
            let isAllowedMode = $0.mode == .train || (settings.includeGOBuses && $0.mode == .bus)
            return isAllowedMode &&
                $0.status != .cancelled &&
                $0.departDate > referenceDate
        }
    }

    private func nextServiceDateNotice(from originalDate: Date, to nextDate: Date) -> String {
        let calendar = Calendar.current
        let fromName = compactStationName(fromStation)
        let toName = compactStationName(toStation)
        let busHint = settings.includeGOBuses
            ? "Tomorrow’s first trains are listed below."
            : "Late-night GO buses may still run — turn on Show GO buses in Settings."

        if calendar.isDateInToday(originalDate), calendar.isDateInTomorrow(nextDate) {
            return "No more \(fromName) trains to \(toName) today. \(busHint)"
        }

        let nextLabel = nextDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return "No more \(fromName) trains to \(toName) for that day. Showing service for \(nextLabel)."
    }

    private func compactStationName(_ station: GOStation) -> String {
        station.name
            .replacingOccurrences(of: " Station", with: "")
            .replacingOccurrences(of: " Innovation District", with: "")
            .replacingOccurrences(of: " GO", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cachedFare(for routeKey: String) -> FareQuote? {
        switch fareCache[routeKey] {
        case .fare(let fare):
            return fare
        default:
            return nil
        }
    }

    private func loadFareSummary(from: String, to: String, routeKey: String) async -> FareQuote? {
        switch fareCache[routeKey] {
        case .fare(let fare):
            return fare
        case .unavailable:
            return nil
        case nil:
            break
        }

        do {
            // Fares API uses schedule codes (BR/BE/WE), not app display codes (BP/BR2/WN).
            let response = try await service.getFares(
                from: normalizedFareStopCode(from),
                to: normalizedFareStopCode(to)
            )
            if let fare = response.primaryFare {
                fareCache[routeKey] = .fare(fare)
                return fare
            }
            fareCache[routeKey] = .unavailable
            return nil
        } catch {
            fareCache[routeKey] = .unavailable
            return nil
        }
    }

    /// Maps app station codes to the codes Metrolinx `/Fares` expects.
    private func normalizedFareStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    private func parseNextService(_ response: NextServiceResponse) -> [GoTrip] {
        guard let lines = response.nextService?.lines else { return [] }

        let now = Date()
        let horizonEnd = now.addingTimeInterval(8 * 60 * 60)
        let sharedLines = Set(fromStation.lines).intersection(Set(toStation.lines))
        var result: [GoTrip] = []
        var scannedTrips = 0
        var droppedByLine = 0
        var droppedByDirection = 0

        for line in lines {
            let lineCode = normalizedLineCode(line.lineCode)
            let mode: ServiceMode = GOLine.find(code: lineCode) != nil ? .train : .bus
            // NextService can include bus lines; only keep them when the setting is on.
            guard mode == .train || settings.includeGOBuses else { continue }

            // Rail corridors filter by shared station line codes; buses are not on those codes.
            if mode == .train, !sharedLines.isEmpty, !sharedLines.contains(lineCode) {
                droppedByLine += line.extractedTrips.count
                continue
            }

            let trips = line.extractedTrips

            for trip in trips {
                scannedTrips += 1
                if !isTripCompatibleWithRoute(trip, lineCode: lineCode, directionName: line.directionName) {
                    droppedByDirection += 1
                    continue
                }

                let scheduledDate = dateFromTransitTime(trip.scheduledDepartureTime ?? trip.scheduledTime ?? "", reference: now)
                let computedDate = dateFromTransitTime(trip.computedDepartureTime ?? trip.estimatedTime ?? "", reference: now)
                let fallbackDate: Date? = {
                    guard let raw = trip.departureTimeRaw, !raw.isEmpty else { return nil }
                    return dateFromTransitTime(raw, reference: now)
                }()
                let initialDepartDate = scheduledDate ?? computedDate ?? fallbackDate
                guard let initialDepartDate else { continue }
                guard initialDepartDate <= horizonEnd else { continue }
                let reportedStatus = DepartureStatus(fromString: trip.status)

                let delayMinutesFromTimes: Int? = {
                    guard let scheduledDate, let computedDate else { return nil }
                    return Int(round(computedDate.timeIntervalSince(scheduledDate) / 60))
                }()

                // Use scheduled departure for countdown unless we have a real positive delay.
                // This prevents "in 7 mins" style drift when the train is effectively on time.
                let departDate: Date = {
                    if let delayMinutesFromTimes, delayMinutesFromTimes > 0, let computedDate {
                        return computedDate
                    }
                    return scheduledDate ?? computedDate ?? initialDepartDate
                }()

                let speedKmh: Double = mode == .train ? 50 : 30
                let distanceKm = fromStation.distance(from: CLLocation(latitude: toStation.latitude, longitude: toStation.longitude)) / 1000
                let travelMin = max(5, Int(distanceKm / speedKmh * 60))
                let arriveDate = Calendar.current.date(byAdding: .minute, value: travelMin, to: departDate) ?? departDate

                let status: DepartureStatus
                if let delay = delayMinutesFromTimes {
                    if delay > 0 {
                        status = .delayed
                    } else if reportedStatus == .cancelled || reportedStatus == .boarding || reportedStatus == .departed {
                        status = reportedStatus
                    } else {
                        status = departDate < now ? .departed : .onTime
                    }
                } else {
                    if reportedStatus == .onTime || reportedStatus == .scheduled {
                        status = departDate < now ? .departed : reportedStatus
                    } else {
                        status = reportedStatus
                    }
                }

                let statusDetail: String?
                if status == .delayed, let delayMinutes = delayMinutesFromTimes {
                    if delayMinutes > 0 {
                        statusDetail = "+\(delayMinutes)m"
                    } else if let computedDate {
                        statusDetail = "ETA \(computedDate.formattedTransitTime(using: settings.timeFormat))"
                    } else {
                        statusDetail = nil
                    }
                } else {
                    statusDetail = nil
                }

                result.append(GoTrip(
                    tripNumber: trip.tripNumber,
                    lineCode: lineCode,
                    lineName: line.lineName ?? trip.destinationName ?? GOLine.find(code: lineCode)?.name ?? lineCode,
                    departDate: departDate,
                    arrivalDate: arriveDate,
                    duration: formattedDuration(minutes: travelMin),
                    platform: trip.resolvedPlatform,
                    likelyPlatform: nil,
                    likelyPlatformConfidence: nil,
                    likelyPlatformSampleSize: nil,
                    status: status,
                    statusDetail: statusDetail,
                    mode: mode,
                    timelineStops: nil,
                    isExpress: false
                ))
            }
        }

        let sorted = result.sorted { $0.departDate < $1.departDate }
        var enhanced: [GoTrip] = []
        enhanced.reserveCapacity(sorted.count)

        for trip in sorted {
            if let observed = trip.platform {
                recordObservedPlatform(observed,
                                       tripNumber: trip.tripNumber,
                                       lineCode: trip.lineCode,
                                       departDate: trip.departDate,
                                       fromStop: fromStation.stopCode,
                                       toStop: toStation.stopCode)
                enhanced.append(trip)
                continue
            }

            guard let prediction = predictedPlatform(for: trip) else {
                enhanced.append(trip)
                continue
            }

            enhanced.append(GoTrip(
                tripNumber: trip.tripNumber,
                lineCode: trip.lineCode,
                lineName: trip.lineName,
                departDate: trip.departDate,
                arrivalDate: trip.arrivalDate,
                duration: trip.duration,
                platform: nil,
                likelyPlatform: prediction.platform,
                likelyPlatformConfidence: prediction.confidence,
                likelyPlatformSampleSize: prediction.sampleSize,
                status: trip.status,
                statusDetail: trip.statusDetail,
                mode: trip.mode,
                timelineStops: trip.timelineStops,
                isExpress: trip.isExpress
            ))
        }

        #if DEBUG
        print(
            "[GoViewModel][NextServiceFilter] route=\(fromStation.stopCode)->\(toStation.stopCode) " +
            "sharedLines=\(sharedLines.sorted().joined(separator: ",")) " +
            "scanned=\(scannedTrips) droppedByLine=\(droppedByLine) " +
            "droppedByDirection=\(droppedByDirection) kept=\(enhanced.count)"
        )
        #endif

        return enhanced
    }

    /// Keeps live NextService trips that actually serve from → to on this corridor.
    /// Drops short-turns (e.g. BP→KI must not show a Mount Pleasant terminator) and reverse-direction runs.
    private func isTripCompatibleWithRoute(_ trip: TripService, lineCode: String, directionName: String?) -> Bool {
        let destinationLabel = trip.destinationName ?? directionName ?? ""
        let destination = destinationLabel.lowercased()
        let destinationCode = normalizedScheduleStopCode(trip.destinationCode ?? "")

        // Into Union: NextService almost always labels these "Union Station".
        if toStation.stopCode == "UN", fromStation.stopCode != "UN" {
            return destination.contains("union") || destinationCode == "UN"
        }

        guard let fromIndex = stationIndex(on: lineCode, station: fromStation),
              let toIndex = stationIndex(on: lineCode, station: toStation) else {
            return true
        }

        if let destinationStation = inferredDestinationStation(
            code: trip.destinationCode,
            name: trip.destinationName ?? directionName
        ),
           let destIndex = stationIndex(on: lineCode, station: destinationStation) {
            // Same direction as the selected route; terminal must reach at least `to`.
            if fromIndex < toIndex {
                return destIndex >= toIndex
            }
            if fromIndex > toIndex {
                return destIndex <= toIndex
            }
            return false
        }

        // Unknown terminal text — only keep an explicit mention of the selected destination.
        let toName = normalizedDestinationName(toStation.name)
        let label = normalizedDestinationName(destinationLabel)
        guard !label.isEmpty else { return false }
        return label.contains(toName)
            || toName.contains(label)
            || destination.contains(toStation.stopCode.lowercased())
    }

    private func inferredDestinationStation(code: String?, name: String?) -> GOStation? {
        if let station = GOStation.station(forStopCode: code) {
            return station
        }

        guard let name else { return nil }
        let normalizedName = normalizedDestinationName(name)
        if normalizedName.isEmpty { return nil }

        if let exact = GOStation.all.first(where: {
            normalizedDestinationName($0.name) == normalizedName
        }) {
            return exact
        }

        // DirectionName is often "GT - Mount Pleasant GO" / "Kitchener GO" — allow contains match.
        return GOStation.all.first { station in
            let stationName = normalizedDestinationName(station.name)
            return !stationName.isEmpty
                && (normalizedName.contains(stationName) || stationName.contains(normalizedName))
        }
    }

    private func stationIndex(on lineCode: String, station: GOStation) -> Int? {
        GOStation.stations(forLine: lineCode).firstIndex(where: { $0.stopCode == station.stopCode })
    }

    private func normalizedDestinationName(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "^[A-Z]{2}\\s*-\\s*", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func loadScheduledTrips(for serviceDate: Date, forceRefresh: Bool = false) async -> [GoTrip] {
        await StopNameDirectory.loadIfNeeded(service: service)

        let fromCode = normalizedScheduleStopCode(fromStation.stopCode)
        let toCode = normalizedScheduleStopCode(toStation.stopCode)
        let calendar = Calendar.current
        let serviceDay = calendar.startOfDay(for: serviceDate)
        let includeBuses = settings.includeGOBuses

        // Reuse the day Journey sweep across live polls — schedule barely moves minute-to-minute.
        if !forceRefresh,
           let cached = scheduledTripsMemoryCache,
           cached.fromCode == fromCode,
           cached.toCode == toCode,
           calendar.isDate(cached.serviceDay, inSameDayAs: serviceDay),
           cached.includeBuses == includeBuses,
           Date().timeIntervalSince(cached.fetchedAt) < TransitDataCache.scheduledTripsCacheTTL {
            return cached.trips
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HHmm"
        let now = Date()
        let startOfDay = serviceDay
        let endOfDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: startOfDay) ?? serviceDate

        var result: [GoTrip] = []
        var seenKeys = Set<String>()

        // Fetch all day windows concurrently — sequential awaits were ~5–8s on route change.
        let windowStarts: [Date] = stride(from: 0, through: 22, by: 2).compactMap { hourOffset in
            calendar.date(byAdding: .hour, value: hourOffset, to: startOfDay)
        }
        let journeyService = service
        let windowPayloads: [Data] = await withTaskGroup(of: Data?.self, returning: [Data].self) { group in
            for windowStart in windowStarts {
                let dateString = dateFormatter.string(from: windowStart)
                let timeString = timeFormatter.string(from: windowStart)
                group.addTask {
                    try? await journeyService.getJourney(
                        date: dateString,
                        fromStop: fromCode,
                        toStop: toCode,
                        startTime: timeString,
                        maxJourney: 5
                    )
                }
            }

            var payloads: [Data] = []
            payloads.reserveCapacity(windowStarts.count)
            for await data in group {
                if let data { payloads.append(data) }
            }
            return payloads
        }

        for data in windowPayloads {
            guard let response = try? JSONDecoder().decode(ScheduleJourneyResponse.self, from: data),
                  let journeys = response.schJourneys else {
                continue
            }

            for journey in journeys {
                for service in journey.services ?? [] {
                    guard let departDate = dateFromAPIDateTime(service.startTime),
                          let arriveDate = dateFromAPIDateTime(service.endTime),
                          departDate >= startOfDay,
                          departDate <= endOfDay else {
                        continue
                    }

                    let serviceTrips = service.trips?.trip ?? []
                    // Only keep trips that actually call at both ends. Falling back to
                    // any train in a multi-leg journey (e.g. bus BR→BE + train BE→UN)
                    // incorrectly shows Bramalea-origin trains as Brampton departures.
                    let destinationServingTrips = serviceTrips.filter {
                        tripServesDestination($0, fromCode: fromCode, toCode: toCode)
                    }
                    let preferredTrip = destinationServingTrips.first(where: {
                        GOLine.find(code: normalizedLineCode($0.line)) != nil
                    }) ?? destinationServingTrips.first
                    guard let preferredTrip else { continue }

                    let lineCode = normalizedLineCode(preferredTrip.line ?? service.code)
                    let mode: ServiceMode = GOLine.find(code: lineCode) != nil ? .train : .bus
                    guard mode == .train || includeBuses else { continue }
                    let express = inferExpress(
                        for: preferredTrip.stops?.stop,
                        lineCode: lineCode,
                        fromCode: fromCode,
                        toCode: toCode
                    )
                    // Prefer board time at the FROM stop over journey-level start
                    // (journey start can be an earlier bus/transfer leg).
                    let boardDepartDate = boardDate(
                        on: preferredTrip,
                        stopCode: fromCode,
                        reference: departDate
                    ) ?? departDate
                    let boardArriveDate = boardDate(
                        on: preferredTrip,
                        stopCode: toCode,
                        reference: arriveDate,
                        preferArrival: true
                    ) ?? arriveDate
                    let minuteBucket = Int(boardDepartDate.timeIntervalSince1970 / 60)
                    let key = "\(preferredTrip.number ?? "-")|\(lineCode)|\(minuteBucket)"
                    guard seenKeys.insert(key).inserted else { continue }

                    let travelMinutes = max(1, Int(boardArriveDate.timeIntervalSince(boardDepartDate) / 60))
                    result.append(GoTrip(
                        tripNumber: preferredTrip.number,
                        lineCode: lineCode,
                        lineName: GOLine.find(code: lineCode)?.name ?? preferredTrip.display ?? lineCode,
                        departDate: boardDepartDate,
                        arrivalDate: boardArriveDate,
                        duration: formattedDuration(minutes: travelMinutes),
                        platform: nil,
                        likelyPlatform: nil,
                        likelyPlatformConfidence: nil,
                        likelyPlatformSampleSize: nil,
                        status: boardDepartDate < now ? .departed : .scheduled,
                        statusDetail: nil,
                        mode: mode,
                        timelineStops: buildTimelineStops(
                            from: preferredTrip.stops?.stop,
                            referenceDate: boardDepartDate,
                            fromCode: fromCode,
                            toCode: toCode
                        ),
                        isExpress: express
                    ))
                }
            }
        }

        let finalized = result
            .sorted { $0.departDate < $1.departDate }
            .map { trip -> GoTrip in
                guard let prediction = predictedPlatform(for: trip) else { return trip }
                return GoTrip(
                    tripNumber: trip.tripNumber,
                    lineCode: trip.lineCode,
                    lineName: trip.lineName,
                    departDate: trip.departDate,
                    arrivalDate: trip.arrivalDate,
                    duration: trip.duration,
                    platform: nil,
                    likelyPlatform: prediction.platform,
                    likelyPlatformConfidence: prediction.confidence,
                    likelyPlatformSampleSize: prediction.sampleSize,
                    status: trip.status,
                    statusDetail: trip.statusDetail,
                    mode: trip.mode,
                    timelineStops: trip.timelineStops,
                    isExpress: trip.isExpress
                )
            }

        scheduledTripsMemoryCache = ScheduledTripsCacheEntry(
            fromCode: fromCode,
            toCode: toCode,
            serviceDay: serviceDay,
            includeBuses: includeBuses,
            trips: finalized,
            fetchedAt: Date()
        )
        return finalized
    }

    private func loadNextAvailableTrips(from referenceDate: Date, limit: Int = 20, maxHoursAhead: Int = 36) async -> [GoTrip] {
        await StopNameDirectory.loadIfNeeded(service: service)

        let fromCode = normalizedScheduleStopCode(fromStation.stopCode)
        let toCode = normalizedScheduleStopCode(toStation.stopCode)

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HHmm"
        let now = max(Date(), referenceDate)
        let calendar = Calendar.current

        do {
            var results: [GoTrip] = []
            var seenKeys = Set<String>()

            for hourOffset in stride(from: 0, through: maxHoursAhead, by: 2) {
                guard let windowStart = calendar.date(byAdding: .hour, value: hourOffset, to: now) else { continue }

                let data = try await service.getJourney(
                    date: dateFormatter.string(from: windowStart),
                    fromStop: fromCode,
                    toStop: toCode,
                    startTime: timeFormatter.string(from: windowStart),
                    maxJourney: 5
                )

                guard let response = try? JSONDecoder().decode(ScheduleJourneyResponse.self, from: data),
                      let journeys = response.schJourneys else {
                    continue
                }

                for journey in journeys {
                    for service in journey.services ?? [] {
                        guard let departDate = dateFromAPIDateTime(service.startTime),
                              let arriveDate = dateFromAPIDateTime(service.endTime),
                              departDate > now else {
                            continue
                        }

                        let serviceTrips = service.trips?.trip ?? []
                        let destinationServingTrips = serviceTrips.filter {
                            tripServesDestination($0, fromCode: fromCode, toCode: toCode)
                        }
                        let preferredTrip = destinationServingTrips.first(where: {
                            GOLine.find(code: normalizedLineCode($0.line)) != nil
                        }) ?? destinationServingTrips.first
                        guard let preferredTrip else { continue }

                        let lineCode = normalizedLineCode(preferredTrip.line ?? service.code)
                        let mode: ServiceMode = GOLine.find(code: lineCode) != nil ? .train : .bus
                        guard mode == .train || settings.includeGOBuses else { continue }
                        let express = inferExpress(
                            for: preferredTrip.stops?.stop,
                            lineCode: lineCode,
                            fromCode: fromCode,
                            toCode: toCode
                        )

                        let boardDepartDate = boardDate(
                            on: preferredTrip,
                            stopCode: fromCode,
                            reference: departDate
                        ) ?? departDate
                        let boardArriveDate = boardDate(
                            on: preferredTrip,
                            stopCode: toCode,
                            reference: arriveDate,
                            preferArrival: true
                        ) ?? arriveDate
                        guard boardDepartDate > now else { continue }

                        let minuteBucket = Int(boardDepartDate.timeIntervalSince1970 / 60)
                        let key = "\(preferredTrip.number ?? "-")|\(lineCode)|\(minuteBucket)"
                        guard seenKeys.insert(key).inserted else { continue }

                        let travelMinutes = max(1, Int(boardArriveDate.timeIntervalSince(boardDepartDate) / 60))
                        let candidate = GoTrip(
                            tripNumber: preferredTrip.number,
                            lineCode: lineCode,
                            lineName: GOLine.find(code: lineCode)?.name ?? preferredTrip.display ?? lineCode,
                            departDate: boardDepartDate,
                            arrivalDate: boardArriveDate,
                            duration: formattedDuration(minutes: travelMinutes),
                            platform: nil,
                            likelyPlatform: nil,
                            likelyPlatformConfidence: nil,
                            likelyPlatformSampleSize: nil,
                            status: .scheduled,
                            statusDetail: nil,
                            mode: mode,
                            timelineStops: buildTimelineStops(
                                from: preferredTrip.stops?.stop,
                                referenceDate: boardDepartDate,
                                fromCode: fromCode,
                                toCode: toCode
                            ),
                            isExpress: express
                        )

                        results.append(candidate)
                    }
                }
            }

            return results
                .sorted { $0.departDate < $1.departDate }
                .prefix(limit)
                .map { $0 }
        } catch {
            return []
        }
    }

    private func tripServesDestination(_ trip: JourneyTrip, fromCode: String, toCode: String) -> Bool {
        let normalizedFrom = normalizedScheduleStopCode(fromCode)
        let normalizedTo = normalizedScheduleStopCode(toCode)
        guard let stops = trip.stops?.stop, !stops.isEmpty else { return false }

        let normalizedStops = stops.compactMap { stop in
            stop.code.map(normalizedScheduleStopCode)
        }

        guard let fromIndex = normalizedStops.firstIndex(of: normalizedFrom),
              let toIndex = normalizedStops.lastIndex(of: normalizedTo) else {
            return false
        }

        return fromIndex < toIndex
    }

    private func inferExpress(for stops: [JourneyStop]?,
                              lineCode: String?,
                              fromCode: String,
                              toCode: String) -> Bool {
        let normalizedLine = normalizedLineCode(lineCode)
        guard GOLine.find(code: normalizedLine) != nil else { return false }
        guard let stops, !stops.isEmpty else { return false }

        let corridor = GOStation.stations(forLine: normalizedLine).map { normalizedScheduleStopCode($0.stopCode) }
        let normalizedFrom = normalizedScheduleStopCode(fromCode)
        let normalizedTo = normalizedScheduleStopCode(toCode)

        guard let corridorFromIndex = corridor.firstIndex(of: normalizedFrom),
              let corridorToIndex = corridor.lastIndex(of: normalizedTo),
              corridorFromIndex < corridorToIndex else {
            return false
        }

        let tripStopCodes = stops.compactMap { stop in
            stop.code.map(normalizedScheduleStopCode)
        }
        .reduce(into: [String]()) { partial, code in
            if partial.last != code {
                partial.append(code)
            }
        }

        guard let tripFromIndex = tripStopCodes.firstIndex(of: normalizedFrom),
              let tripToIndex = tripStopCodes.lastIndex(of: normalizedTo),
              tripFromIndex < tripToIndex else {
            return false
        }

        let corridorSegment = Array(corridor[corridorFromIndex...corridorToIndex])
        let intermediateCorridorStops = Array(corridorSegment.dropFirst().dropLast())
        guard intermediateCorridorStops.count >= 2 else { return false }

        let servedSegment = Array(tripStopCodes[tripFromIndex...tripToIndex])
        let servedSet = Set(servedSegment)
        let skippedIntermediateStops = intermediateCorridorStops.filter { !servedSet.contains($0) }

        return skippedIntermediateStops.count >= 2
    }

    private func dateFromAPIDateTime(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: raw)
    }

    private func normalizedScheduleStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    private func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"   // Metrolinx schedule code for Kitchener corridor
        default: return code ?? ""
        }
    }

    private func formattedDuration(minutes: Int) -> String {
        let hrs = minutes / 60
        let mins = minutes % 60
        if hrs == 0 { return "\(mins)m" }
        if mins == 0 { return "\(hrs)h" }
        return "\(hrs)h \(mins)m"
    }

    private func dateFromScheduleTime(_ rawTime: String, reference: Date) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = rawTime.count > 5 ? "HH:mm:ss" : "HH:mm"
        guard let time = formatter.date(from: rawTime) else { return nil }

        let calendar = Calendar.current
        let day = calendar.startOfDay(for: reference)
        let components = calendar.dateComponents([.hour, .minute, .second], from: time)
        return calendar.date(byAdding: components, to: day)
    }

    private func dateFromTransitTime(_ rawTime: String, reference: Date) -> Date? {
        let fullFormatter = DateFormatter()
        fullFormatter.locale = Locale(identifier: "en_CA_POSIX")
        fullFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let fullDate = fullFormatter.date(from: rawTime) {
            return fullDate
        }

        return dateFromScheduleTime(rawTime, reference: reference)
    }

    private func buildTimelineStops(from stops: [JourneyStop]?,
                                    referenceDate: Date,
                                    fromCode: String,
                                    toCode: String) -> [TimelineStop]? {
        guard let stops else { return nil }

        let mapped = stops
            .sorted {
                if let lhs = $0.order, let rhs = $1.order, lhs != rhs { return lhs < rhs }
                return ($0.sortingTime ?? $0.time ?? "") < ($1.sortingTime ?? $1.time ?? "")
            }
            .compactMap { stop -> TimelineStop? in
                guard let code = stop.code else { return nil }
                let date = dateFromAPIDateTime(stop.sortingTime)
                    ?? dateFromScheduleTime(stop.time ?? "", reference: referenceDate)
                guard let date else { return nil }
                return TimelineStop(
                    code: code,
                    name: stop.publicStopName
                        ?? stop.stopName
                        ?? stop.name
                        ?? stop.locationName
                        ?? StopNameDirectory.name(for: code)
                        ?? GOStation.displayName(forStopCode: denormalizedStationCode(code)),
                    time: date,
                    isMajor: stop.isMajor ?? false,
                    isPassed: timelineStopHasPassed(status: stop.status)
                )
            }

        guard !mapped.isEmpty else { return nil }

        let normalizedFrom = normalizedScheduleStopCode(fromCode)
        let normalizedTo = normalizedScheduleStopCode(toCode)

        guard let startIndex = mapped.firstIndex(where: { normalizedScheduleStopCode($0.code) == normalizedFrom }),
              let endIndex = mapped.lastIndex(where: { normalizedScheduleStopCode($0.code) == normalizedTo }),
              startIndex <= endIndex else {
            // Don't return an unrelated segment (e.g. Bramalea→Union for a Brampton query).
            return nil
        }

        return Array(mapped[startIndex...endIndex])
    }

    /// Departure (or arrival) time for a stop on a journey trip, when present.
    private func boardDate(
        on trip: JourneyTrip,
        stopCode: String,
        reference: Date,
        preferArrival: Bool = false
    ) -> Date? {
        let normalized = normalizedScheduleStopCode(stopCode)
        guard let stop = trip.stops?.stop?.first(where: {
            normalizedScheduleStopCode($0.code ?? "") == normalized
        }) else {
            return nil
        }

        if preferArrival {
            return dateFromAPIDateTime(stop.sortingTime)
                ?? dateFromScheduleTime(stop.time ?? "", reference: reference)
        }
        return dateFromAPIDateTime(stop.sortingTime)
            ?? dateFromScheduleTime(stop.time ?? "", reference: reference)
    }

    private func denormalizedStationCode(_ code: String) -> String {
        // App codes now match Metrolinx LocationCodes.
        GOStation.canonicalStopCode(for: code) ?? code.uppercased()
    }

    func startLiveRefresh() {
        guard isSelectedDateToday else {
            stopAutoRefresh()
            return
        }
        scheduleNextRefresh()
    }

    func startAutoRefresh(interval: TimeInterval = 30) {
        startLiveRefresh()
    }

    func stopAutoRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func startPlatformBootstrap() {
        guard platformBootstrapTask == nil else { return }
        platformBootstrapTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.collectPlatformBootstrapSample()
                try? await Task.sleep(nanoseconds: 120_000_000_000)
            }
        }
    }

    func stopPlatformBootstrap() {
        platformBootstrapTask?.cancel()
        platformBootstrapTask = nil
    }

    private func scheduleNextRefresh() {
        refreshTimer?.invalidate()
        guard settings.autoRefreshDepartures, isSelectedDateToday else { return }

        // Adaptive cadence: 15s when a train is soon, up to 3 minutes when far out.
        // Avoids the old fixed 5s poll that re-hammered Metrolinx while idle.
        let interval = recommendedRefreshInterval()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                async let tripsLoad: Void = self.loadTrips(forceScheduleRefresh: false)
                async let unionCountLoad: Void = self.refreshUnionTrainCount()
                _ = await (tripsLoad, unionCountLoad)
                guard self.settings.autoRefreshDepartures else { return }
                self.scheduleNextRefresh()
            }
        }
    }

    private func recommendedRefreshInterval(reference: Date = Date()) -> TimeInterval {
        let nextDeparture = trips
            .filter { $0.departDate > reference }
            .map(\.departDate)
            .min()

        guard let nextDeparture else { return 30 }

        let minutes = max(0, Int(nextDeparture.timeIntervalSince(reference) / 60))
        if minutes > 30 { return 180 }
        if minutes > 20 { return 120 }
        if minutes > 10 { return 60 }
        if minutes > 5 { return 30 }
        return 15
    }

    private func platformPatternKey(fromStop: String,
                                    toStop: String?,
                                    tripNumber: String?,
                                    lineCode: String?,
                                    departDate: Date) -> String {
        let weekday = Calendar.current.component(.weekday, from: departDate)
        let components = Calendar.current.dateComponents([.hour, .minute], from: departDate)
        let minuteOfDay = (components.hour ?? 0) * 60 + (components.minute ?? 0)

        return [
            normalizedScheduleStopCode(fromStop),
            toStop.map(normalizedScheduleStopCode) ?? "*",
            normalizedLineCode(lineCode),
            tripNumber ?? "-",
            String(weekday),
            String(minuteOfDay)
        ].joined(separator: "|")
    }

    private func normalizedPlatformLabel(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-" else { return nil }
        return trimmed.uppercased()
    }

    private func predictedPlatform(for trip: GoTrip) -> PlatformPrediction? {
        let minutesToDeparture = trip.departDate.timeIntervalSinceNow / 60
        guard minutesToDeparture <= 180 else { return nil }

        let routeKey = platformPatternKey(fromStop: fromStation.stopCode,
                                          toStop: toStation.stopCode,
                                          tripNumber: trip.tripNumber,
                                          lineCode: trip.lineCode,
                                          departDate: trip.departDate)
        if let routePrediction = predictionFromPattern(platformPatterns[routeKey]) {
            return routePrediction
        }

        let genericKey = platformPatternKey(fromStop: fromStation.stopCode,
                                            toStop: nil,
                                            tripNumber: trip.tripNumber,
                                            lineCode: trip.lineCode,
                                            departDate: trip.departDate)
        return predictionFromPattern(platformPatterns[genericKey])
    }

    private func recordObservedPlatform(_ platform: String,
                                        tripNumber: String?,
                                        lineCode: String?,
                                        departDate: Date,
                                        fromStop: String,
                                        toStop: String?) {
        guard let normalized = normalizedPlatformLabel(platform) else { return }
        let routeKey = platformPatternKey(fromStop: fromStop,
                                          toStop: toStop,
                                          tripNumber: tripNumber,
                                          lineCode: lineCode,
                                          departDate: departDate)
        updatePattern(routeKey, platform: normalized)

        if toStop != nil {
            let genericKey = platformPatternKey(fromStop: fromStop,
                                                toStop: nil,
                                                tripNumber: tripNumber,
                                                lineCode: lineCode,
                                                departDate: departDate)
            updatePattern(genericKey, platform: normalized)
        }

        trimPlatformPatternsIfNeeded()
        savePlatformPatterns()
    }

    private func updatePattern(_ key: String, platform: String) {
        var pattern = platformPatterns[key] ?? PlatformPattern(total: 0, counts: [:], updatedAt: Date())
        pattern.total += 1
        pattern.counts[platform, default: 0] += 1
        pattern.updatedAt = Date()
        platformPatterns[key] = pattern
    }

    private func predictionFromPattern(_ pattern: PlatformPattern?) -> PlatformPrediction? {
        guard let pattern, pattern.total >= 8 else { return nil }
        guard let top = pattern.counts.max(by: { $0.value < $1.value }) else { return nil }

        let confidence = Double(top.value) / Double(pattern.total)
        guard confidence >= 0.92 else { return nil }

        return PlatformPrediction(
            platform: top.key,
            confidence: confidence,
            sampleSize: pattern.total
        )
    }

    private func collectPlatformBootstrapSample() async {
        do {
            let response = try await service.getNextService(stopCode: "UN")
            let now = Date()
            let horizon = now.addingTimeInterval(4 * 60 * 60)

            for line in response.nextService?.lines ?? [] {
                let lineCode = normalizedLineCode(line.lineCode)
                for trip in line.extractedTrips {
                    guard let platform = trip.resolvedPlatform else { continue }
                    guard let raw = trip.departureTimeRaw,
                          let departDate = dateFromTransitTime(raw, reference: now) else { continue }
                    guard departDate >= now.addingTimeInterval(-5 * 60), departDate <= horizon else { continue }

                    recordObservedPlatform(platform,
                                           tripNumber: trip.tripNumber,
                                           lineCode: lineCode,
                                           departDate: departDate,
                                           fromStop: "UN",
                                           toStop: nil)
                }
            }
        } catch {
            // Keep bootstrap silent; it will retry on the next cycle.
        }
    }

    private func trimPlatformPatternsIfNeeded(maxEntries: Int = 1200) {
        guard platformPatterns.count > maxEntries else { return }
        let sortedKeys = platformPatterns
            .sorted { $0.value.updatedAt > $1.value.updatedAt }
            .prefix(maxEntries)
            .map(\.key)
        platformPatterns = Dictionary(uniqueKeysWithValues: sortedKeys.compactMap { key in
            guard let value = platformPatterns[key] else { return nil }
            return (key, value)
        })
    }

    private func loadPlatformPatterns() {
        let defaults = SharedDefaults.userDefaults()
        guard let data = defaults.data(forKey: platformPatternsKey),
              let decoded = try? JSONDecoder().decode([String: PlatformPattern].self, from: data) else {
            platformPatterns = [:]
            return
        }
        platformPatterns = decoded
    }

    private func savePlatformPatterns() {
        guard let data = try? JSONEncoder().encode(platformPatterns) else { return }
        SharedDefaults.userDefaults().set(data, forKey: platformPatternsKey)
    }
}

@MainActor
final class GoTripTimelineLoader: ObservableObject {
    @Published var stops: [GoViewModel.TimelineStop] = []
    @Published var isLoading = false
    @Published var error: String?

    private let service: GOTransitService
    private var loadedTripKey: String?

    init(service: GOTransitService? = nil) {
        self.service = service ?? .shared
    }

    /// Max gap between the trip card's depart time and the schedule origin stop.
    /// Wider than a typical delay so live +2–10m still matches; rejects a later train (~1h off).
    private static let originTimeMatchTolerance: TimeInterval = 15 * 60

    func loadIfNeeded(for trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) async {
        let tripKey = [trip.tripNumber ?? "-", trip.lineCode ?? "-", String(Int(trip.departDate.timeIntervalSince1970))].joined(separator: "|")
        let cacheKey = TransitDataCache.timelineKey(
            tripNumber: trip.tripNumber,
            lineCode: trip.lineCode,
            departDate: trip.departDate
        )

        if loadedTripKey == tripKey { return }
        await StopNameDirectory.loadIfNeeded(service: service)

        // Only trust an embedded / cached spine when the origin time matches the card.
        if let existingStops = trip.timelineStops, !existingStops.isEmpty,
           timelineMatchesDeparture(existingStops, trip: trip, from: from) {
            stops = existingStops
            loadedTripKey = tripKey
            error = nil
            return
        }

        if let cached = TransitDataCache.loadTimeline(key: cacheKey) {
            let decoded = cached.stops.map(TransitDataCache.decode)
            if timelineMatchesDeparture(decoded, trip: trip, from: from) {
                stops = decoded
                loadedTripKey = tripKey
                error = nil
            }
        }

        isLoading = stops.isEmpty
        error = nil
        defer { isLoading = false }

        // Prefer Schedule/Trip/{number} — keyed to this train, not "next journeys on the line".
        if let tripNumber = trip.tripNumber, !tripNumber.isEmpty {
            do {
                if let scheduleStops = try await fetchTripScheduleStops(for: trip, from: from, to: to),
                   timelineMatchesDeparture(scheduleStops, trip: trip, from: from) {
                    stops = scheduleStops
                    loadedTripKey = tripKey
                    error = nil
                    saveTimelineCache(scheduleStops, for: trip)
                    return
                }
            } catch {
                // Fall through to journey matching.
            }
        }

        do {
            let dateFormatter = DateFormatter()
            dateFormatter.locale = Locale(identifier: "en_CA_POSIX")
            dateFormatter.dateFormat = "yyyyMMdd"

            let timeFormatter = DateFormatter()
            timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
            timeFormatter.dateFormat = "HHmm"

            let searchStart = Calendar.current.date(byAdding: .minute, value: -20, to: trip.departDate) ?? trip.departDate
            let data = try await service.getJourney(
                date: dateFormatter.string(from: trip.departDate),
                fromStop: normalizedScheduleStopCode(from.stopCode),
                toStop: normalizedScheduleStopCode(to.stopCode),
                startTime: timeFormatter.string(from: searchStart),
                maxJourney: 8
            )

            let response = try JSONDecoder().decode(ScheduleJourneyResponse.self, from: data)
            if let matchedStops = bestMatchingTimeline(in: response, trip: trip, from: from, to: to) {
                stops = matchedStops
                loadedTripKey = tripKey
                saveTimelineCache(matchedStops, for: trip)
            } else if stops.isEmpty {
                error = "No stop-by-stop data available for this trip yet."
            }
        } catch {
            if stops.isEmpty {
                self.error = error.localizedDescription
            }
        }
    }

    private func saveTimelineCache(_ timelineStops: [GoViewModel.TimelineStop], for trip: GoViewModel.GoTrip) {
        let key = TransitDataCache.timelineKey(
            tripNumber: trip.tripNumber,
            lineCode: trip.lineCode,
            departDate: trip.departDate
        )
        let serviceDate = Calendar.current.startOfDay(for: trip.departDate)
        TransitDataCache.saveTimeline(
            TransitDataCache.TimelinePayload(
                stops: timelineStops.map(TransitDataCache.encode),
                savedAt: Date(),
                serviceDate: serviceDate
            ),
            key: key
        )
    }

    /// Full trip schedule sliced to from → to, when Metrolinx has that trip number.
    private func fetchTripScheduleStops(
        for trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) async throws -> [GoViewModel.TimelineStop]? {
        guard let tripNumber = trip.tripNumber else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let data = try await service.getTripSchedule(
            date: formatter.string(from: trip.departDate),
            tripNumber: tripNumber
        )
        let parsedStops = try parseTripScheduleStops(from: data, referenceDate: trip.departDate)
        let sliced = sliceTimelineStops(parsedStops, fromCode: from.stopCode, toCode: to.stopCode)
        return sliced.isEmpty ? nil : sliced
    }

    /// Picks the journey spine whose origin board time matches the trip card — never "first KI train".
    private func bestMatchingTimeline(
        in response: ScheduleJourneyResponse,
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) -> [GoViewModel.TimelineStop]? {
        struct Candidate {
            let stops: [GoViewModel.TimelineStop]
            let score: Int
            let originDelta: TimeInterval
        }

        var candidates: [Candidate] = []

        for service in response.schJourneys?.flatMap({ $0.services ?? [] }) ?? [] {
            for journeyTrip in service.trips?.trip ?? [] {
                guard let built = buildTimelineStops(
                    from: journeyTrip.stops?.stop,
                    referenceDate: trip.departDate,
                    fromCode: from.stopCode,
                    toCode: to.stopCode
                ), let origin = built.first else {
                    continue
                }

                let originDelta = abs(origin.time.timeIntervalSince(trip.departDate))
                guard originDelta <= Self.originTimeMatchTolerance else { continue }

                var score = max(0, 15 - Int(originDelta / 60))
                if tripNumbersMatch(journeyTrip.number, trip.tripNumber) {
                    score += 100
                }
                if normalizedLineCode(journeyTrip.line) == normalizedLineCode(trip.lineCode) {
                    score += 10
                }

                candidates.append(Candidate(stops: built, score: score, originDelta: originDelta))
            }
        }

        return candidates
            .sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.originDelta < $1.originDelta
            }
            .first?
            .stops
    }

    /// True when the schedule's from-stop time agrees with the departures card.
    private func timelineMatchesDeparture(
        _ stops: [GoViewModel.TimelineStop],
        trip: GoViewModel.GoTrip,
        from: GOStation
    ) -> Bool {
        guard let origin = originStop(in: stops, from: from) else { return false }
        return abs(origin.time.timeIntervalSince(trip.departDate)) <= Self.originTimeMatchTolerance
    }

    private func originStop(
        in stops: [GoViewModel.TimelineStop],
        from: GOStation
    ) -> GoViewModel.TimelineStop? {
        let normalizedFrom = normalizedScheduleStopCode(from.stopCode)
        return stops.first {
            normalizedScheduleStopCode($0.code) == normalizedFrom
        } ?? stops.first
    }

    private func tripNumbersMatch(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return false }
        let a = lhs.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = rhs.trimmingCharacters(in: .whitespacesAndNewlines)
        if a == b { return true }
        let strippedA = String(a.drop(while: { $0 == "0" }))
        let strippedB = String(b.drop(while: { $0 == "0" }))
        return !strippedA.isEmpty && strippedA == strippedB
    }

    private func buildTimelineStops(from stops: [JourneyStop]?,
                                    referenceDate: Date,
                                    fromCode: String,
                                    toCode: String) -> [GoViewModel.TimelineStop]? {
        guard let stops else { return nil }

        let mapped = stops
            .sorted {
                if let lhs = $0.order, let rhs = $1.order, lhs != rhs { return lhs < rhs }
                return ($0.sortingTime ?? $0.time ?? "") < ($1.sortingTime ?? $1.time ?? "")
            }
            .compactMap { stop -> GoViewModel.TimelineStop? in
                guard let code = stop.code else { return nil }
                let date = dateFromAPIDateTime(stop.sortingTime)
                    ?? dateFromScheduleTime(stop.time ?? "", reference: referenceDate)
                guard let date else { return nil }
                return GoViewModel.TimelineStop(
                    code: code,
                    name: stop.publicStopName
                        ?? stop.stopName
                        ?? stop.name
                        ?? stop.locationName
                        ?? StopNameDirectory.name(for: code)
                        ?? GOStation.displayName(forStopCode: denormalizedStationCode(code)),
                    time: date,
                    isMajor: stop.isMajor ?? false,
                    isPassed: timelineStopHasPassed(status: stop.status)
                )
            }

        guard !mapped.isEmpty else { return nil }

        let normalizedFrom = normalizedScheduleStopCode(fromCode)
        let normalizedTo = normalizedScheduleStopCode(toCode)

        guard let startIndex = mapped.firstIndex(where: { normalizedScheduleStopCode($0.code) == normalizedFrom }),
              let endIndex = mapped.lastIndex(where: { normalizedScheduleStopCode($0.code) == normalizedTo }),
              startIndex <= endIndex else {
            // Avoid showing an unrelated segment (e.g. Bramalea→Union for Brampton).
            return nil
        }

        return Array(mapped[startIndex...endIndex])
    }

    private func dateFromAPIDateTime(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: raw)
    }

    private func dateFromScheduleTime(_ rawTime: String, reference: Date) -> Date? {
        guard !rawTime.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = rawTime.count > 5 ? "HH:mm:ss" : "HH:mm"
        guard let time = formatter.date(from: rawTime) else { return nil }

        let calendar = Calendar.current
        let day = calendar.startOfDay(for: reference)
        let components = calendar.dateComponents([.hour, .minute, .second], from: time)
        return calendar.date(byAdding: components, to: day)
    }

    private func normalizedScheduleStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    private func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    private func denormalizedStationCode(_ code: String) -> String {
        // App codes now match Metrolinx LocationCodes.
        GOStation.canonicalStopCode(for: code) ?? code.uppercased()
    }

    private func parseTripScheduleStops(from data: Data, referenceDate: Date) throws -> [GoViewModel.TimelineStop] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.noData
        }

        let dictionaries = findTripScheduleStopDictionaries(in: object)
        let mapped = dictionaries.compactMap { dictionary -> GoViewModel.TimelineStop? in
            timelineStop(from: dictionary, referenceDate: referenceDate, parseDate: { raw in
                parseTimelineDate(raw, reference: referenceDate)
            })
        }

        return mapped.sorted { $0.time < $1.time }
    }

    private func parseTimelineDate(_ raw: String?, reference: Date) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }

        let fullFormatter = DateFormatter()
        fullFormatter.locale = Locale(identifier: "en_CA_POSIX")
        fullFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let fullDate = fullFormatter.date(from: raw) {
            return fullDate
        }

        return dateFromScheduleTime(raw, reference: reference)
    }
}

// MARK: - Stops ViewModel
@MainActor
class StopsViewModel: ObservableObject {
    @Published var stops: [Stop] = []
    @Published var filteredStops: [Stop] = []
    @Published var searchText = ""
    @Published var isLoading = false
    @Published var error: String?

    private let service: GOTransitService
    private var cancellables = Set<AnyCancellable>()

    init(service: GOTransitService? = nil) {
        self.service = service ?? .shared
        setupSearch()
    }

    private func setupSearch() {
        $searchText
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] text in self?.filterStops(query: text) }
            .store(in: &cancellables)
    }

    private func filterStops(query: String) {
        if query.isEmpty {
            filteredStops = stops
        } else {
            filteredStops = stops.filter {
                $0.displayName.localizedCaseInsensitiveContains(query) ||
                ($0.serviceCode?.localizedCaseInsensitiveContains(query) ?? false) ||
                ($0.publicStopId?.localizedCaseInsensitiveContains(query) ?? false)
            }
        }
    }

    func loadStops() async {
        isLoading = true
        do {
            let response = try await service.getAllStops()
            stops = response.stops ?? []
            filteredStops = stops
        } catch {
            self.error = error.localizedDescription
            stops = []
            filteredStops = stops
        }
        isLoading = false
    }
}

// MARK: - Stop Detail ViewModel
@MainActor
class StopDetailViewModel: ObservableObject {
    @Published var nextService: NextServiceData?
    @Published var isLoading = false
    @Published var error: String?

    let stop: Stop
    private let service: GOTransitService

    init(stop: Stop, service: GOTransitService? = nil) {
        self.stop    = stop
        self.service = service ?? .shared
    }

    func loadNextService() async {
        guard let stopCode = stop.serviceCode else { return }
        isLoading = true
        do {
            let response = try await service.getNextService(stopCode: stopCode)
            nextService  = response.nextService
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Alerts ViewModel

enum AlertsFilter: String, CaseIterable, Identifiable {
    case all         = "All"
    case service     = "Service"
    case information = "Info"

    var id: String { rawValue }
}

struct AlertsSection: Identifiable {
    let id: String
    let title: String
    let alerts: [ServiceAlert]
}

@MainActor
class AlertsViewModel: ObservableObject {
    @Published var serviceAlerts: [ServiceAlert] = []
    @Published var infoAlerts:    [ServiceAlert] = []
    @Published var isLoading = false
    @Published var error: String?

    var allAlerts: [ServiceAlert] { serviceAlerts + infoAlerts }

    var sortedAlerts: [ServiceAlert] {
        allAlerts.sorted { lhs, rhs in
            switch (lhs.postedDate, rhs.postedDate) {
            case let (left?, right?):
                return left > right
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                return (lhs.alertTitle ?? "") < (rhs.alertTitle ?? "")
            }
        }
    }

    private let service: GOTransitService

    init(service: GOTransitService? = nil) {
        self.service = service ?? .shared
        if let cached = TransitDataCache.loadAlerts() {
            serviceAlerts = cached.serviceAlerts
            infoAlerts = cached.infoAlerts
        }
    }

    func filteredAlerts(for filter: AlertsFilter) -> [ServiceAlert] {
        switch filter {
        case .all:
            return sortedAlerts
        case .service:
            return sortedAlerts.filter { $0.severity == .service }
        case .information:
            return sortedAlerts.filter { $0.severity == .information }
        }
    }

    func groupedSections(for filter: AlertsFilter) -> [AlertsSection] {
        let alerts = filteredAlerts(for: filter)
        let recentCutoff = Date().addingTimeInterval(-48 * 3600)
        var recent: [ServiceAlert] = []
        var earlier: [ServiceAlert] = []

        for alert in alerts {
            if let date = alert.postedDate {
                if date >= recentCutoff {
                    recent.append(alert)
                } else {
                    earlier.append(alert)
                }
            } else {
                recent.append(alert)
            }
        }

        var sections: [AlertsSection] = []
        if !recent.isEmpty {
            sections.append(AlertsSection(id: "recent", title: "Recent", alerts: recent))
        }
        if !earlier.isEmpty {
            sections.append(AlertsSection(id: "earlier", title: "Earlier", alerts: earlier))
        }
        return sections
    }

    func unreadCount(since lastOpened: Date? = nil) -> Int {
        let reference = lastOpened ?? SharedDefaults.lastAlertsOpenedAt
        return sortedAlerts.filter { $0.isUnread(since: reference) }.count
    }

    func isUnread(_ alert: ServiceAlert, since lastOpened: Date? = nil) -> Bool {
        let reference = lastOpened ?? SharedDefaults.lastAlertsOpenedAt
        return alert.isUnread(since: reference)
    }

    func markAlertsOpened() {
        SharedDefaults.lastAlertsOpenedAt = Date()
    }

    func loadAlerts() async {
        var paintedFromCache = false
        if serviceAlerts.isEmpty && infoAlerts.isEmpty,
           let cached = TransitDataCache.loadAlerts() {
            serviceAlerts = cached.serviceAlerts
            infoAlerts = cached.infoAlerts
            paintedFromCache = true
        }

        isLoading = !paintedFromCache
        error = nil
        async let sa = service.getServiceAlerts()
        async let ia = service.getInfoAlerts()
        do {
            let (s, i) = try await (sa, ia)
            serviceAlerts = (s.serviceAlerts ?? []).map { $0.tagged(as: "Service") }
            infoAlerts    = (i.serviceAlerts ?? []).map { $0.tagged(as: "Information") }
            TransitDataCache.saveAlerts(
                TransitDataCache.AlertsPayload(
                    serviceAlerts: serviceAlerts,
                    infoAlerts: infoAlerts,
                    savedAt: Date()
                )
            )
        } catch {
            if !paintedFromCache {
                self.error    = error.localizedDescription
                serviceAlerts = []
                infoAlerts = []
            }
        }
        isLoading = false
    }
}

// MARK: - Journey ViewModel
@MainActor
class JourneyViewModel: ObservableObject {
    enum TimePreference: String, CaseIterable, Identifiable {
        case departAt
        case arriveBy

        var id: String { rawValue }
        var title: String {
            switch self {
            case .departAt: return "Depart At"
            case .arriveBy: return "Arrive By"
            }
        }
    }

    enum ModeFilter: String, CaseIterable, Identifiable {
        case all
        case trainOnly
        case busOnly

        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "All"
            case .trainOnly: return "Train"
            case .busOnly: return "Bus"
            }
        }
    }

    struct SearchOptions {
        let timePreference: TimePreference
        let modeFilter: ModeFilter
        let accessibleOnly: Bool
    }

    @Published var journeyResults: [JourneyOption] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var hasSearched = false

    struct JourneyOption: Identifiable {
        let id = UUID()
        let departDate: Date
        let arriveDate: Date
        let duration:   String
        let transfers:  String
        let lineCode:   String
        let platform:   String?
        let isAccessible: Bool
        let includesTrain: Bool
        let includesBus: Bool
        let legSummary: String
    }

    private let service: GOTransitService

    init(service: GOTransitService? = nil) {
        self.service = service ?? .shared
    }

    func searchJourney(from: Stop, to: Stop, date: Date, options: SearchOptions) async {
        isLoading    = true
        hasSearched  = true
        error        = nil

        let referenceDate: Date
        switch options.timePreference {
        case .departAt:
            referenceDate = date
        case .arriveBy:
            referenceDate = Calendar.current.date(byAdding: .hour, value: -4, to: date) ?? date
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let dateStr = formatter.string(from: referenceDate)

        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = "HHmm"
        let timeStr = timeFormatter.string(from: referenceDate)

        do {
            let data = try await service.getJourney(
                date: dateStr,
                fromStop: from.serviceCode ?? "",
                toStop: to.serviceCode ?? "",
                startTime: timeStr,
                maxJourney: 5
            )
            let response = try JSONDecoder().decode(ScheduleJourneyResponse.self, from: data)
            journeyResults = parseJourneyResults(response, requestedDate: date, options: options)
        } catch {
            self.error = error.localizedDescription
            journeyResults = []
        }
        isLoading = false
    }

    private func parseJourneyResults(_ response: ScheduleJourneyResponse,
                                     requestedDate: Date,
                                     options: SearchOptions) -> [JourneyOption] {
        let journeys = response.schJourneys ?? []

        let results = journeys.compactMap { journey -> JourneyOption? in
            let services = journey.services ?? []
            guard let firstService = services.first,
                  let lastService = services.last,
                  let departDate = dateFromAPIDateTime(firstService.startTime),
                  let arriveDate = dateFromAPIDateTime(lastService.endTime) else {
                return nil
            }

            let preferredTrip = services
                .compactMap { service in
                    let trips = service.trips?.trip ?? []
                    return trips.first(where: { GOLine.find(code: normalizedLineCode($0.line)) != nil }) ?? trips.first
                }
                .first

            let lineCode = normalizedLineCode(preferredTrip?.line ?? firstService.code)
            let transferCount = max(0, services.count - 1)
            let durationMinutes = max(1, Int(arriveDate.timeIntervalSince(departDate) / 60))
            let accessible = services.allSatisfy { ($0.accessible ?? "").uppercased() == "Y" }
            let includesTrain = services.contains { service in
                let code = normalizedLineCode(service.code)
                return GOLine.find(code: code) != nil
            }
            let includesBus = services.contains { service in
                let code = normalizedLineCode(service.code)
                return GOLine.find(code: code) == nil
            }
            let legCodes = services.compactMap { service -> String? in
                let normalized = normalizedLineCode(service.code)
                if normalized.isEmpty { return nil }
                return normalized
            }
            let legSummary = legCodes.isEmpty ? "Route unavailable" : legCodes.joined(separator: " • ")

            return JourneyOption(
                departDate: departDate,
                arriveDate: arriveDate,
                duration: formattedDuration(minutes: durationMinutes),
                transfers: transferCount == 0 ? "Direct" : "\(transferCount) Transfer" + (transferCount == 1 ? "" : "s"),
                lineCode: lineCode,
                platform: nil,
                isAccessible: accessible,
                includesTrain: includesTrain,
                includesBus: includesBus,
                legSummary: legSummary
            )
        }

        let timeFiltered = results.filter { option in
            switch options.timePreference {
            case .departAt:
                return option.departDate >= requestedDate
            case .arriveBy:
                return option.arriveDate <= requestedDate
            }
        }

        let modeFiltered = timeFiltered.filter { option in
            switch options.modeFilter {
            case .all:
                return true
            case .trainOnly:
                return option.includesTrain
            case .busOnly:
                return option.includesBus
            }
        }

        let accessibleFiltered = modeFiltered.filter { option in
            !options.accessibleOnly || option.isAccessible
        }

        return accessibleFiltered.sorted {
            switch options.timePreference {
            case .departAt:
                return $0.departDate < $1.departDate
            case .arriveBy:
                return $0.arriveDate > $1.arriveDate
            }
        }
    }

    private func dateFromAPIDateTime(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: raw)
    }

    private func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    private func formattedDuration(minutes: Int) -> String {
        let hrs = minutes / 60
        let mins = minutes % 60
        if hrs == 0 { return "\(mins)m" }
        if mins == 0 { return "\(hrs)h" }
        return "\(hrs)h \(mins)m"
    }

    func reset() {
        journeyResults = []
        hasSearched    = false
        error          = nil
    }
}

// MARK: - Bus Planner ViewModel
@MainActor
final class BusPlannerViewModel: ObservableObject {
    struct RouteStopDisplay: Identifiable, Hashable {
        let code: String
        let name: String
        let timeText: String?
        let isMajor: Bool
        let order: Int

        var id: String { "\(code)|\(order)|\(timeText ?? "")" }
    }

    struct NearbyDeparture: Identifiable, Hashable {
        let id: String
        let routeNumber: String
        let destination: String
        let stopName: String
        let stopCode: String
        let tripNumber: String?
        let departureDate: Date?
        let rawTime: String?
        let status: DepartureStatus
        let distanceMeters: Double?
        let liveLatitude: Double?
        let liveLongitude: Double?

        var minutesText: String {
            guard let departureDate else { return "Nearby" }
            let minutes = max(0, Int(ceil(departureDate.timeIntervalSinceNow / 60)))
            return "\(minutes)"
        }

        var minutesUnitText: String {
            guard departureDate != nil else {
                if let distanceMeters {
                    if distanceMeters < 1_000 { return "now • \(Int(distanceMeters.rounded())) m" }
                    return String(format: "now • %.1f km", distanceMeters / 1_000)
                }
                return "now"
            }
            return minutesText == "1" ? "minute" : "minutes"
        }

        var isSoon: Bool {
            guard let departureDate else { return false }
            return departureDate.timeIntervalSinceNow <= 6 * 60
        }
    }

    @Published var routes: [BusRouteSummary] = []
    @Published var selectedRoute: BusRouteSummary?
    @Published var selectedVariant: BusRouteVariant?
    @Published var routeTrips: [BusRouteTrip] = []
    @Published var routeStops: [RouteStopDisplay] = []
    @Published var reachableStops: [Stop] = []
    @Published var nearbyDepartures: [NearbyDeparture] = []
    @Published var selectedNearbyDeparture: NearbyDeparture?
    @Published var nearbyDepartureStops: [RouteStopDisplay] = []
    @Published var isLoadingRoutes = false
    @Published var isLoadingReachableStops = false
    @Published var isLoadingRouteDetail = false
    @Published var isLoadingNearbyDepartures = false
    @Published var isLoadingNearbyDepartureStops = false
    @Published var routeError: String?
    @Published var reachableStopsError: String?
    @Published var nearbyDeparturesError: String?
    @Published var nearbyDepartureDetailError: String?

    private let service: GOTransitService
    private var loadedRoutesDate: String?
    private var reachableCache: [String: [Stop]] = [:]

    init(service: GOTransitService? = nil) {
        self.service = service ?? .shared
    }

    func loadRoutes(for date: Date) async {
        let dateString = apiDateString(from: date)
        guard loadedRoutesDate != dateString || routes.isEmpty else { return }

        isLoadingRoutes = true
        routeError = nil

        do {
            let response = try await service.getAllLinesForDate(date: dateString)
            routes = response.busRoutes
            loadedRoutesDate = dateString
        } catch {
            routeError = error.localizedDescription
            routes = []
        }

        isLoadingRoutes = false
    }

    func routeMatches(for query: String, limit: Int = 6) -> [BusRouteSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Array(routes.prefix(4)) }

        return routes.filter { route in
            route.code.localizedCaseInsensitiveContains(trimmed) ||
            route.name.localizedCaseInsensitiveContains(trimmed) ||
            route.variants.contains { variant in
                variant.code.localizedCaseInsensitiveContains(trimmed) ||
                variant.display.localizedCaseInsensitiveContains(trimmed) ||
                variant.directionName.localizedCaseInsensitiveContains(trimmed)
            }
        }
        .prefix(limit)
        .map { $0 }
    }

    func loadNearbyDepartures(for stops: [Stop]) async {
        let candidateStops = Array(stops.prefix(4))
        guard !candidateStops.isEmpty else {
            nearbyDepartures = []
            nearbyDeparturesError = nil
            return
        }

        isLoadingNearbyDepartures = true
        nearbyDeparturesError = nil
        defer { isLoadingNearbyDepartures = false }

        do {
            var departures: [NearbyDeparture] = []
            for stop in candidateStops {
                guard let stopCode = stop.serviceCode else { continue }
                let response = try await service.getNextService(stopCode: stopCode)
                departures.append(contentsOf: parseNearbyDepartures(response, stop: stop))
            }

            nearbyDepartures = departures
                .sorted { lhs, rhs in
                    (lhs.departureDate ?? .distantFuture) < (rhs.departureDate ?? .distantFuture)
                }
                .prefix(8)
                .map { $0 }
        } catch {
            nearbyDeparturesError = error.localizedDescription
            nearbyDepartures = []
        }
    }

    func loadNearbyActiveBuses(userLocation: CLLocation, allStops: [Stop]) async {
        isLoadingNearbyDepartures = true
        nearbyDeparturesError = nil
        defer { isLoadingNearbyDepartures = false }

        do {
            let response = try await service.getActiveBuses()
            let stopLookup = stopNameLookup(from: allStops)
            nearbyDepartures = response.activeBuses
                .compactMap { bus -> (BusPlannerViewModel.NearbyDeparture, Double)? in
                    guard let latitude = bus.latitude,
                          let longitude = bus.longitude,
                          latitude != -1,
                          longitude != -1 else {
                        return nil
                    }

                    let busLocation = CLLocation(latitude: latitude, longitude: longitude)
                    let distance = busLocation.distance(from: userLocation)
                    let stopCode = bus.bestStopCode ?? "-"
                    let stopName = stopLookup[normalizedStopCode(stopCode)]
                        ?? StopNameDirectory.name(for: stopCode)
                        ?? "Near stop \(stopCode)"
                    let id = [
                        "active",
                        bus.tripNumber ?? UUID().uuidString,
                        bus.displayRouteNumber,
                        stopCode,
                    ].joined(separator: "|")

                    return (
                        NearbyDeparture(
                            id: id,
                            routeNumber: bus.displayRouteNumber,
                            destination: bus.displayDestination,
                            stopName: stopName,
                            stopCode: stopCode,
                            tripNumber: bus.tripNumber,
                            departureDate: nil,
                            rawTime: "Nearby now",
                            status: DepartureStatus(fromString: bus.status),
                            distanceMeters: distance,
                            liveLatitude: latitude,
                            liveLongitude: longitude
                        ),
                        distance
                    )
                }
                .sorted { $0.1 < $1.1 }
                .prefix(8)
                .map(\.0)
        } catch {
            nearbyDeparturesError = error.localizedDescription
            nearbyDepartures = []
        }
    }

    func loadReachableStops(from stop: Stop?, date: Date, allStops: [Stop]) async {
        guard let fromCode = stop?.serviceCode else {
            reachableStops = []
            reachableStopsError = nil
            return
        }

        let dateString = apiDateString(from: date)
        let cacheKey = "\(normalizedStopCode(fromCode))|\(dateString)"
        if let cached = reachableCache[cacheKey] {
            reachableStops = cached
            return
        }

        isLoadingReachableStops = true
        reachableStopsError = nil

        do {
            let response = try await service.getStopDestinations(stopCode: fromCode, from: "0000", to: "2359")
            let destinationLines = response.destinationLines
            var reachableCodes = Set(destinationLines.map(\.destinationStop))
            let routePairs = Array(
                Set(destinationLines.map { "\($0.lineCode)|\($0.direction)" })
            )
            .prefix(10)

            for pair in routePairs {
                let parts = pair.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                guard parts.count == 2 else { continue }
                let lineCode = parts[0]
                let direction = parts[1]

                guard let schedule = try? await service.getScheduleByLine(
                    date: dateString,
                    lineCode: lineCode,
                    direction: direction
                ) else {
                    continue
                }

                for trip in schedule.busTrips {
                    guard let fromIndex = trip.stops.firstIndex(where: { normalizedStopCode($0.code) == normalizedStopCode(fromCode) }) else {
                        continue
                    }
                    let downstreamStops = trip.stops.dropFirst(fromIndex + 1)
                    downstreamStops.forEach { reachableCodes.insert($0.code) }
                }
            }

            let matchedStops = stops(for: reachableCodes, allStops: allStops)
                .filter { normalizedStopCode($0.serviceCode) != normalizedStopCode(fromCode) }

            reachableCache[cacheKey] = matchedStops
            reachableStops = matchedStops
        } catch {
            reachableStopsError = error.localizedDescription
            reachableStops = []
        }

        isLoadingReachableStops = false
    }

    func clearReachableStops() {
        reachableStops = []
        reachableStopsError = nil
    }

    func toggleNearbyDeparture(_ departure: NearbyDeparture, allStops: [Stop]) async {
        if selectedNearbyDeparture?.id == departure.id {
            selectedNearbyDeparture = nil
            nearbyDepartureStops = []
            nearbyDepartureDetailError = nil
            return
        }

        selectedNearbyDeparture = departure
        await loadNearbyDepartureStops(for: departure, allStops: allStops)
    }

    func loadNearbyDepartureStops(for departure: NearbyDeparture, allStops: [Stop]) async {
        guard let tripNumber = departure.tripNumber, !tripNumber.isEmpty else {
            nearbyDepartureStops = []
            nearbyDepartureDetailError = "Stop schedule is not available for this live bus yet."
            return
        }

        isLoadingNearbyDepartureStops = true
        nearbyDepartureDetailError = nil
        defer { isLoadingNearbyDepartureStops = false }

        do {
            let referenceDate = departure.departureDate ?? Date()
            let data = try await service.getTripSchedule(
                date: apiDateString(from: referenceDate),
                tripNumber: tripNumber
            )
            nearbyDepartureStops = try parseTripScheduleStops(from: data, referenceDate: referenceDate, allStops: allStops)
        } catch {
            nearbyDepartureStops = []
            nearbyDepartureDetailError = error.localizedDescription
        }
    }

    func selectRoute(_ route: BusRouteSummary, date: Date, allStops: [Stop]) async {
        selectedRoute = route
        selectedVariant = preferredVariant(for: route)
        await loadSelectedRouteDetail(date: date, allStops: allStops)
    }

    func selectVariant(_ variant: BusRouteVariant, date: Date, allStops: [Stop]) async {
        selectedVariant = variant
        await loadSelectedRouteDetail(date: date, allStops: allStops)
    }

    func loadSelectedRouteDetail(date: Date, allStops: [Stop]) async {
        guard let route = selectedRoute else { return }
        let variant = selectedVariant ?? preferredVariant(for: route)
        guard let variant else { return }

        selectedVariant = variant
        isLoadingRouteDetail = true
        routeError = nil

        do {
            let response = try await service.getScheduleByLine(
                date: apiDateString(from: date),
                lineCode: variant.code,
                direction: variant.direction
            )
            let trips = response.busTrips.sorted { lhs, rhs in
                (routeTripStartDate(lhs) ?? .distantFuture) < (routeTripStartDate(rhs) ?? .distantFuture)
            }
            let upcomingTrips = trips.filter { trip in
                guard let startTime = routeTripStartDate(trip) else { return false }
                return startTime >= date
            }
            routeTrips = upcomingTrips.isEmpty ? trips : upcomingTrips

            let upcomingTrip = trips.first { trip in
                guard let lastTime = trip.stops.compactMap({ apiDate(from: $0.sortingTime ?? $0.time) }).last else {
                    return false
                }
                return lastTime >= date
            } ?? trips.first

            routeStops = (upcomingTrip?.stops ?? []).map { stop in
                RouteStopDisplay(
                    code: stop.code,
                    name: displayName(for: stop.code, allStops: allStops),
                    timeText: formattedShortTime(stop.sortingTime ?? stop.time),
                    isMajor: stop.isMajor,
                    order: stop.order
                )
            }
        } catch {
            routeError = error.localizedDescription
            routeTrips = []
            routeStops = []
        }

        isLoadingRouteDetail = false
    }

    private func preferredVariant(for route: BusRouteSummary) -> BusRouteVariant? {
        route.variants.first
    }

    private func parseNearbyDepartures(_ response: NextServiceResponse, stop: Stop) -> [NearbyDeparture] {
        guard let lines = response.nextService?.lines else { return [] }
        let now = Date()
        let horizonEnd = now.addingTimeInterval(4 * 60 * 60)

        return lines.flatMap { line -> [NearbyDeparture] in
            let lineCode = normalizedLineCode(line.lineCode)
            let trips = line.extractedTrips

            return trips.compactMap { trip -> NearbyDeparture? in
                let rawTime = trip.computedDepartureTime
                    ?? trip.estimatedTime
                    ?? trip.scheduledDepartureTime
                    ?? trip.scheduledTime
                    ?? trip.departureTimeRaw
                let departureDate = dateFromTransitTime(rawTime, reference: now)

                if let departureDate,
                   departureDate < now.addingTimeInterval(-60) || departureDate > horizonEnd {
                    return nil
                }

                let destination = trip.destinationName
                    ?? line.directionName
                    ?? line.lineName
                    ?? "GO bus"
                let stopCode = stop.serviceCode ?? response.nextService?.stopCode ?? "-"
                let id = [
                    stopCode,
                    lineCode,
                    trip.tripNumber ?? "-",
                    rawTime ?? "-",
                    destination,
                ].joined(separator: "|")

                return NearbyDeparture(
                    id: id,
                    routeNumber: lineCode.isEmpty ? (line.lineName ?? "GO") : lineCode,
                    destination: destination,
                    stopName: stop.displayName,
                    stopCode: stopCode,
                    tripNumber: trip.tripNumber,
                    departureDate: departureDate,
                    rawTime: rawTime,
                    status: DepartureStatus(fromString: trip.status),
                    distanceMeters: nil,
                    liveLatitude: nil,
                    liveLongitude: nil
                )
            }
        }
    }

    private func stops(for codes: Set<String>, allStops: [Stop]) -> [Stop] {
        var lookup: [String: Stop] = [:]
        for stop in allStops {
            [stop.stopCode, stop.locationCode, stop.publicStopId, stop.serviceCode].forEach { code in
                guard let code, !code.isEmpty else { return }
                lookup[normalizedStopCode(code)] = stop
            }
        }

        return codes
            .compactMap { lookup[normalizedStopCode($0)] }
            .uniquedByServiceCode()
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    private func displayName(for code: String, allStops: [Stop]) -> String {
        if let stop = stops(for: [code], allStops: allStops).first {
            return stop.displayName
        }
        return StopNameDirectory.name(for: code) ?? "Stop \(code)"
    }

    private func stopNameLookup(from allStops: [Stop]) -> [String: String] {
        allStops.reduce(into: [:]) { partial, stop in
            [stop.stopCode, stop.locationCode, stop.publicStopId, stop.serviceCode].forEach { code in
                guard let code, !code.isEmpty else { return }
                partial[normalizedStopCode(code)] = stop.displayName
            }
        }
    }

    private func parseTripScheduleStops(from data: Data, referenceDate: Date, allStops: [Stop]) throws -> [RouteStopDisplay] {
        let object = try JSONSerialization.jsonObject(with: data)
        let stopDictionaries = findStopDictionaries(in: object)
        let lookup = stopNameLookup(from: allStops)

        return stopDictionaries.enumerated().compactMap { index, dictionary -> RouteStopDisplay? in
            guard let code = stringValue(forKeys: ["Code", "StopCode", "LocationCode"], in: dictionary) else {
                return nil
            }

            let departureContainer = dictionary["DepartureTime"] as? [String: Any]
            let arrivalContainer = dictionary["ArrivalTime"] as? [String: Any]
            let rawTime = stringValue(forKeys: ["Computed", "Scheduled"], in: departureContainer ?? [:])
                ?? stringValue(forKeys: ["Computed", "Scheduled"], in: arrivalContainer ?? [:])
                ?? stringValue(forKeys: ["Time", "ScheduledTime", "DepartureTime"], in: dictionary)

            let name = lookup[normalizedStopCode(code)]
                ?? StopNameDirectory.name(for: code)
                ?? "Stop \(code)"

            return RouteStopDisplay(
                code: code,
                name: name,
                timeText: formatScheduleStopTime(rawTime, referenceDate: referenceDate),
                isMajor: false,
                order: index
            )
        }
    }

    private func findStopDictionaries(in object: Any) -> [[String: Any]] {
        if let dictionary = object as? [String: Any] {
            if let stops = dictionary["Stops"] as? [[String: Any]] {
                return stops
            }
            if let stopsContainer = dictionary["Stops"] as? [String: Any],
               let stops = stopsContainer["Stop"] as? [[String: Any]] {
                return stops
            }
            if let stop = dictionary["Stop"] as? [[String: Any]] {
                return stop
            }

            for value in dictionary.values {
                let nested = findStopDictionaries(in: value)
                if !nested.isEmpty { return nested }
            }
        }

        if let array = object as? [Any] {
            for item in array {
                let nested = findStopDictionaries(in: item)
                if !nested.isEmpty { return nested }
            }
        }

        return []
    }

    private func stringValue(forKeys keys: [String], in dictionary: [String: Any]) -> String? {
        for key in keys {
            if let value = dictionary[key] as? String, !value.isEmpty {
                return value
            }
            if let value = dictionary[key] as? NSNumber {
                return value.stringValue
            }
        }
        return nil
    }

    private func formatScheduleStopTime(_ raw: String?, referenceDate: Date) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if let date = dateFromTransitTime(raw, reference: referenceDate) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return raw.to12Hour()
    }

    private func routeTripStartDate(_ trip: BusRouteTrip) -> Date? {
        trip.stops.compactMap { apiDate(from: $0.sortingTime ?? $0.time) }.first
    }

    private func apiDateString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        return formatter.string(from: date)
    }

    private func apiDate(from raw: String?) -> Date? {
        guard let raw else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: raw)
    }

    private func formattedShortTime(_ raw: String?) -> String? {
        guard let date = apiDate(from: raw) else { return nil }
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func dateFromTransitTime(_ raw: String?, reference: Date) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }

        let fullFormatter = DateFormatter()
        fullFormatter.locale = Locale(identifier: "en_CA_POSIX")
        fullFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let fullDate = fullFormatter.date(from: raw) {
            return fullDate
        }

        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = raw.count > 5 ? "HH:mm:ss" : "HH:mm"
        guard let time = timeFormatter.date(from: raw) else { return nil }

        let calendar = Calendar.current
        let day = calendar.startOfDay(for: reference)
        let components = calendar.dateComponents([.hour, .minute, .second], from: time)
        var resolved = calendar.date(byAdding: components, to: day)
        if let date = resolved, date < reference.addingTimeInterval(-2 * 60 * 60) {
            resolved = calendar.date(byAdding: .day, value: 1, to: date)
        }
        return resolved
    }

    private func normalizedStopCode(_ code: String?) -> String {
        (code ?? "").trimmingLeadingZeros().uppercased()
    }

    private func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }
}

@MainActor
final class TripDetailViewModel: ObservableObject {
    @Published var stops: [GoViewModel.TimelineStop] = []
    @Published var isLoading = false
    @Published var error: String?
    /// Live coach count from ServiceataGlance when this trip is in service.
    @Published var coachCount: Int?
    /// Asset catalog name (`6_coaches` / `10_coaches` / `12_coaches`) when known.
    @Published var coachAssetName: String?
    /// Primary adult/route fare for from → to (Metrolinx `/Fares`).
    @Published var routeFare: FareQuote?

    private let tripNumber: String?
    private let fromStopCode: String?
    private let toStopCode: String?
    /// Calendar day / reference used for Schedule/Trip and HH:mm stop times.
    private let serviceDate: Date
    private let service: GOTransitService

    init(
        tripNumber: String?,
        fromStopCode: String? = nil,
        toStopCode: String? = nil,
        serviceDate: Date = Date(),
        service: GOTransitService? = nil
    ) {
        self.tripNumber = tripNumber
        self.fromStopCode = fromStopCode
        self.toStopCode = toStopCode
        self.serviceDate = serviceDate
        self.service = service ?? .shared
    }

    init(departure: Departure, service: GOTransitService? = nil) {
        self.tripNumber = departure.tripNumber
        self.fromStopCode = nil
        self.toStopCode = nil
        self.serviceDate = Date()
        self.service = service ?? .shared
    }

    /// Reloads stops, coach consist, and fare — used by pull-to-refresh.
    func refreshAll() async {
        async let stopsLoad: Void = loadTripStops()
        async let coachLoad: Void = loadCoachConsist()
        async let fareLoad: Void = loadRouteFare()
        _ = await (stopsLoad, coachLoad, fareLoad)
    }

    func loadTripStops() async {
        guard let tripNumber else {
            error = "No trip number available for stop times."
            stops = []
            return
        }

        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            await StopNameDirectory.loadIfNeeded(service: service)

            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_CA_POSIX")
            formatter.dateFormat = "yyyyMMdd"
            let data = try await service.getTripSchedule(
                date: formatter.string(from: serviceDate),
                tripNumber: tripNumber
            )
            let parsed = try parseTripScheduleStops(from: data, referenceDate: serviceDate)
            let sliced = sliceTimelineStops(parsed, fromCode: fromStopCode, toCode: toStopCode)
            stops = sliced
            if sliced.isEmpty {
                error = "No stop-by-stop data available for this trip yet."
            }
        } catch {
            self.error = error.localizedDescription
            stops = []
        }
    }

    /// Matches this trip against live trains and sets coach art when `Cars` is present.
    func loadCoachConsist() async {
        guard let tripNumber else { return }
        let needle = tripNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return }

        do {
            let response = try await service.getActiveTrains()
            guard let match = response.activeTrains.first(where: {
                ($0.tripNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == needle
            }),
            let cars = TrainConsistArt.parseCars(match.cars) else {
                coachCount = nil
                coachAssetName = nil
                return
            }
            coachCount = cars
            coachAssetName = TrainConsistArt.assetName(for: cars)
        } catch {
            #if DEBUG
            print("[TripDetailViewModel] coach consist fetch failed: \(error.localizedDescription)")
            #endif
            coachCount = nil
            coachAssetName = nil
        }
    }

    /// Loads the primary fare for this origin → destination pair.
    func loadRouteFare() async {
        guard let fromStopCode, let toStopCode,
              !fromStopCode.isEmpty, !toStopCode.isEmpty else {
            routeFare = nil
            return
        }

        do {
            // Fares API uses schedule codes (BR/BE/WE), not app display codes (BP/BR2/WN).
            let response = try await service.getFares(
                from: Self.normalizedFareStopCode(fromStopCode),
                to: Self.normalizedFareStopCode(toStopCode)
            )
            routeFare = response.primaryFare
        } catch {
            #if DEBUG
            print("[TripDetailViewModel] fare fetch failed: \(error.localizedDescription)")
            #endif
            routeFare = nil
        }
    }

    /// Maps app station codes to the codes Metrolinx `/Fares` expects.
    private static func normalizedFareStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    private func parseTripScheduleStops(from data: Data, referenceDate: Date) throws -> [GoViewModel.TimelineStop] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.noData
        }

        let dictionaries = findTripScheduleStopDictionaries(in: object)
        let mapped = dictionaries.compactMap { dictionary -> GoViewModel.TimelineStop? in
            timelineStop(from: dictionary, referenceDate: referenceDate, parseDate: { raw in
                parseTimelineDate(raw, reference: referenceDate)
            })
        }

        return mapped.sorted { $0.time < $1.time }
    }

    private func parseTimelineDate(_ raw: String?, reference: Date) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }

        let fullFormatter = DateFormatter()
        fullFormatter.locale = Locale(identifier: "en_CA_POSIX")
        fullFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let fullDate = fullFormatter.date(from: raw) {
            return fullDate
        }

        if let transitTime = raw.transitDate() {
            let calendar = Calendar.current
            let day = calendar.startOfDay(for: reference)
            let components = calendar.dateComponents([.hour, .minute, .second], from: transitTime)
            return calendar.date(byAdding: components, to: day)
        }

        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = raw.count > 5 ? "HH:mm:ss" : "HH:mm"
        guard let time = timeFormatter.date(from: raw) else { return nil }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: reference)
        let components = calendar.dateComponents([.hour, .minute, .second], from: time)
        return calendar.date(byAdding: components, to: day)
    }
}

@MainActor
final class UnionViewModel: ObservableObject {
    enum Filter: String, CaseIterable, Identifiable {
        case all
        case train

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "All"
            case .train: return "Train"
            }
        }
    }

    @Published var departures: [Departure] = []
    @Published var trips: [GoViewModel.GoTrip] = []
    @Published var destinationStations: [String: GOStation] = [:]
    @Published var isLoading = false
    @Published var error: String?
    @Published var isShowingCachedData = false
    @Published var filter: Filter = .all
    @Published var lastUpdated: Date?

    private let service: GOTransitService
    private let settings: AppSettings
    private var refreshTimer: Timer?

    init(service: GOTransitService? = nil, settings: AppSettings? = nil) {
        self.service = service ?? .shared
        self.settings = settings ?? .shared
    }

    var filteredDepartures: [Departure] {
        departures.filter { departure in
            switch filter {
            case .all:
                return departure.unionMode == .train
            case .train:
                return departure.unionMode == .train
            }
        }
    }

    var filteredTrips: [GoViewModel.GoTrip] {
        trips.filter { trip in
            switch filter {
            case .all:
                return trip.mode == .train
            case .train:
                return trip.mode == .train
            }
        }
    }

    var availableFilters: [Filter] {
        var filters: [Filter] = [.all]
        if trips.contains(where: { $0.mode == .train }) {
            filters.append(.train)
        }
        return filters
    }

    static func activeTrainTrips(from response: UnionDeparturesResponse) -> [GoViewModel.GoTrip] {
        (response.allDepartures?.trip ?? [])
            .compactMap { mapUnionTrip($0)?.trip }
            .filter { $0.mode == .train }
    }

    func loadDepartures() async {
        let cachedPayload = TransitDataCache.loadUnion()
        var paintedFromCache = false
        // First paint only — avoid resetting lastUpdated on every live poll.
        if trips.isEmpty, departures.isEmpty, let cached = cachedPayload {
            applyUnionCache(cached)
            paintedFromCache = true
        }

        isLoading = trips.isEmpty && departures.isEmpty
        error = nil
        isShowingCachedData = false

        do {
            let response = try await service.getUnionDepartures()
            let unionTrips = response.allDepartures?.trip ?? []
            let mapped = unionTrips
                .compactMap(Self.mapUnionTrip(_:))
                .sorted { $0.trip.departDate < $1.trip.departDate }
                .filter { $0.trip.mode == .train }

            // Paint the live board immediately; schedule enrichment can finish in the background.
            applyUnionEntries(mapped)
            isLoading = false
            isShowingCachedData = false
            error = nil

            let enriched = await enrichTripsWithSchedule(mapped)
            applyUnionEntries(enriched)
            lastUpdated = Date()
            TransitDataCache.saveUnion(
                TransitDataCache.UnionPayload(
                    departures: departures,
                    trips: trips.map(TransitDataCache.encode),
                    destinationStopCodes: Dictionary(
                        uniqueKeysWithValues: destinationStations.map { ($0.key, $0.value.stopCode) }
                    ),
                    savedAt: lastUpdated ?? Date()
                )
            )
        } catch {
            if paintedFromCache || cachedPayload != nil {
                if let cached = cachedPayload ?? TransitDataCache.loadUnion() {
                    applyUnionCache(cached)
                }
                isShowingCachedData = true
                self.error = nil
            } else {
                self.error = error.localizedDescription
                departures = []
                trips = []
                destinationStations = [:]
            }
            if !availableFilters.contains(filter) {
                filter = .all
            }
        }

        isLoading = false
    }

    func startLiveRefresh() {
        scheduleNextRefresh()
    }

    func stopLiveRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func scheduleNextRefresh() {
        refreshTimer?.invalidate()
        guard settings.autoRefreshDepartures else { return }

        refreshTimer = Timer.scheduledTimer(withTimeInterval: TransitDataCache.liveRefreshInterval, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.loadDepartures()
                guard self.settings.autoRefreshDepartures else { return }
                self.scheduleNextRefresh()
            }
        }
    }

    private func applyUnionCache(_ cached: TransitDataCache.UnionPayload) {
        departures = cached.departures
        trips = cached.trips.map(TransitDataCache.decode)
        destinationStations = Dictionary(
            uniqueKeysWithValues: cached.destinationStopCodes.compactMap { id, code in
                GOStation.station(forStopCode: code).map { (id, $0) }
            }
        )
        lastUpdated = cached.savedAt
        isLoading = false
    }

    private func applyUnionEntries(
        _ entries: [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)]
    ) {
        departures = entries.map { Self.departure(from: $0.source) }
        trips = entries.map(\.trip)
        destinationStations = Dictionary(uniqueKeysWithValues: entries.map { ($0.trip.id, $0.destination) })
        if !availableFilters.contains(filter) {
            filter = .all
        }
    }

    func destinationStation(for trip: GoViewModel.GoTrip) -> GOStation {
        terminalDestination(for: trip, fallback: destinationStations[trip.id] ?? GOStation.union)
    }

    private func enrichTripsWithSchedule(
        _ entries: [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)]
    ) async -> [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)] {
        guard !entries.isEmpty else { return [] }

        var enriched = entries
        let batchSize = 4

        for batchStart in stride(from: 0, to: entries.count, by: batchSize) {
            let batchEnd = min(batchStart + batchSize, entries.count)
            let batch = Array(entries[batchStart..<batchEnd])

            let batchResults = await withTaskGroup(
                of: (Int, (source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)).self
            ) { group in
                for (offset, entry) in batch.enumerated() {
                    let index = batchStart + offset
                    group.addTask { [self] in
                        let enrichedEntry = await self.enrichTripEntry(entry)
                        return (index, enrichedEntry)
                    }
                }

                var results: [(Int, (source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation))] = []
                for await result in group {
                    results.append(result)
                }
                return results
            }

            for (index, entry) in batchResults {
                enriched[index] = entry
            }
        }

        return enriched
    }

    private func enrichTripEntry(
        _ entry: (source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)
    ) async -> (source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation) {
        let targetDestination = terminalDestination(for: entry.trip, fallback: entry.destination)

        guard entry.trip.mode == .train,
              targetDestination.stopCode != GOStation.union.stopCode,
              let scheduledTrip = await scheduledMetadata(for: entry.trip, to: targetDestination) else {
            return (
                source: entry.source,
                trip: entry.trip,
                destination: targetDestination
            )
        }

        return (
            source: entry.source,
            trip: entry.trip.mergedWithScheduledMetadata(scheduledTrip),
            destination: targetDestination
        )
    }

    private func terminalDestination(for trip: GoViewModel.GoTrip, fallback: GOStation) -> GOStation {
        guard trip.mode == .train else { return fallback }
        let stations = GOStation.stations(forLine: normalizedLineCode(trip.lineCode))
        return stations.last ?? fallback
    }

    private func scheduledMetadata(for trip: GoViewModel.GoTrip, to destination: GOStation) async -> GoViewModel.GoTrip? {
        await StopNameDirectory.loadIfNeeded(service: service)

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_CA_POSIX")
        dateFormatter.dateFormat = "yyyyMMdd"

        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = "HHmm"

        let searchStart = Calendar.current.date(byAdding: .minute, value: -20, to: trip.departDate) ?? trip.departDate

        do {
            let data = try await service.getJourney(
                date: dateFormatter.string(from: trip.departDate),
                fromStop: normalizedScheduleStopCode(GOStation.union.stopCode),
                toStop: normalizedScheduleStopCode(destination.stopCode),
                startTime: timeFormatter.string(from: searchStart),
                maxJourney: 5
            )

            let response = try JSONDecoder().decode(ScheduleJourneyResponse.self, from: data)
            for service in response.schJourneys?.flatMap({ $0.services ?? [] }) ?? [] {
                guard let matchedTrip = matchingTrip(in: service, trip: trip),
                      let departDate = dateFromAPIDateTime(service.startTime),
                      let arrivalDate = dateFromAPIDateTime(service.endTime) else {
                    continue
                }

                let travelMinutes = max(1, Int(arrivalDate.timeIntervalSince(departDate) / 60))
                return GoViewModel.GoTrip(
                    tripNumber: matchedTrip.number ?? trip.tripNumber,
                    lineCode: normalizedLineCode(matchedTrip.line ?? service.code),
                    lineName: trip.lineName,
                    departDate: departDate,
                    arrivalDate: arrivalDate,
                    duration: formattedDuration(minutes: travelMinutes),
                    platform: trip.platform,
                    likelyPlatform: nil,
                    likelyPlatformConfidence: nil,
                    likelyPlatformSampleSize: nil,
                    status: trip.status,
                    statusDetail: trip.statusDetail,
                    mode: trip.mode,
                    timelineStops: buildTimelineStops(
                        from: matchedTrip.stops?.stop,
                        referenceDate: departDate,
                        fromCode: GOStation.union.stopCode,
                        toCode: destination.stopCode
                    ),
                    isExpress: false
                )
            }
        } catch {
            return nil
        }

        return nil
    }

    private static func departure(from trip: UnionDepartureTrip) -> Departure {
        Departure(
            lineCode: trip.lineCode,
            lineName: trip.service,
            tripNumber: trip.tripNumber,
            scheduledDepartureTime: trip.time,
            estimatedDepartureTime: trip.time,
            actualDepartureTime: nil,
            status: trip.info,
            platform: trip.platform,
            direction: nil,
            destinationCode: trip.stops?.last?.code,
            destinationName: trip.destinationName
        )
    }

    private static func mapUnionTrip(_ trip: UnionDepartureTrip) -> (source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)? {
        guard let rawTime = trip.time else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let departDate = formatter.date(from: rawTime) else { return nil }

        let destinationName = trip.destinationName ?? trip.service ?? "Destination"
        let stopCount = max(1, trip.stops?.count ?? 1)
        let arrivalDate = Calendar.current.date(byAdding: .minute, value: max(12, stopCount * 7), to: departDate) ?? departDate
        let lineCode = trip.lineCode ?? trip.serviceType?.uppercased()
        let mode: GoViewModel.ServiceMode = trip.mode == .bus ? .bus : .train
        let platform: String? = {
            let trimmed = trip.platform?.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed == "-" || trimmed?.isEmpty == true { return nil }
            return trimmed
        }()

        let destinationStation = inferDestinationStation(for: trip, fallbackLineCode: lineCode, destinationName: destinationName)

        let goTrip = GoViewModel.GoTrip(
            tripNumber: trip.tripNumber,
            lineCode: lineCode,
            lineName: trip.service ?? destinationName,
            departDate: departDate,
            arrivalDate: arrivalDate,
            duration: "\(Int(arrivalDate.timeIntervalSince(departDate) / 60))m",
            platform: platform,
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: trip.departureStatus,
            statusDetail: nil,
            mode: mode,
            timelineStops: nil,
            isExpress: false
        )

        return (trip, goTrip, destinationStation)
    }

    private static func inferDestinationStation(for trip: UnionDepartureTrip,
                                                fallbackLineCode: String?,
                                                destinationName: String) -> GOStation {
        if let code = trip.stops?.last?.code,
           let station = GOStation.station(forStopCode: code) {
            return station
        }

        if let matchedByName = GOStation.all.first(where: {
            normalizedDestinationName($0.name) == normalizedDestinationName(destinationName)
        }) {
            return matchedByName
        }

        return GOStation(
            stopCode: trip.stops?.last?.code ?? "UNION-\(trip.tripNumber ?? UUID().uuidString)",
            name: destinationName,
            latitude: GOStation.union.latitude,
            longitude: GOStation.union.longitude,
            lines: fallbackLineCode.map { [$0] } ?? []
        )
    }

    private static func normalizedDestinationName(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "^[A-Z]{2}\\s*-\\s*", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func matchingTrip(in service: JourneyService, trip: GoViewModel.GoTrip) -> JourneyTrip? {
        let serviceTrips = service.trips?.trip ?? []

        if let exact = serviceTrips.first(where: { $0.number == trip.tripNumber }) {
            return exact
        }

        let normalizedLine = normalizedLineCode(trip.lineCode)
        return serviceTrips.first { normalizedLineCode($0.line) == normalizedLine }
    }

    private func buildTimelineStops(from stops: [JourneyStop]?,
                                    referenceDate: Date,
                                    fromCode: String,
                                    toCode: String) -> [GoViewModel.TimelineStop]? {
        guard let stops else { return nil }

        let mapped = stops
            .sorted {
                if let lhs = $0.order, let rhs = $1.order, lhs != rhs { return lhs < rhs }
                return ($0.sortingTime ?? $0.time ?? "") < ($1.sortingTime ?? $1.time ?? "")
            }
            .compactMap { stop -> GoViewModel.TimelineStop? in
                guard let code = stop.code else { return nil }
                let date = dateFromAPIDateTime(stop.sortingTime)
                    ?? dateFromScheduleTime(stop.time ?? "", reference: referenceDate)
                guard let date else { return nil }

                return GoViewModel.TimelineStop(
                    code: code,
                    name: stop.publicStopName
                        ?? stop.stopName
                        ?? stop.name
                        ?? stop.locationName
                        ?? StopNameDirectory.name(for: code)
                        ?? GOStation.displayName(forStopCode: denormalizedStationCode(code)),
                    time: date,
                    isMajor: stop.isMajor ?? false,
                    isPassed: timelineStopHasPassed(status: stop.status)
                )
            }

        guard !mapped.isEmpty else { return nil }

        let normalizedFrom = normalizedScheduleStopCode(fromCode)
        let normalizedTo = normalizedScheduleStopCode(toCode)

        guard let startIndex = mapped.firstIndex(where: { normalizedScheduleStopCode($0.code) == normalizedFrom }),
              let endIndex = mapped.lastIndex(where: { normalizedScheduleStopCode($0.code) == normalizedTo }),
              startIndex <= endIndex else {
            // Avoid showing an unrelated segment (e.g. Bramalea→Union for Brampton).
            return nil
        }

        return Array(mapped[startIndex...endIndex])
    }

    private func dateFromAPIDateTime(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: raw)
    }

    private func dateFromScheduleTime(_ rawTime: String, reference: Date) -> Date? {
        guard !rawTime.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = rawTime.count > 5 ? "HH:mm:ss" : "HH:mm"
        guard let time = formatter.date(from: rawTime) else { return nil }

        let calendar = Calendar.current
        let day = calendar.startOfDay(for: reference)
        let components = calendar.dateComponents([.hour, .minute, .second], from: time)
        return calendar.date(byAdding: components, to: day)
    }

    private func normalizedScheduleStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    private func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    private func denormalizedStationCode(_ code: String) -> String {
        // App codes now match Metrolinx LocationCodes.
        GOStation.canonicalStopCode(for: code) ?? code.uppercased()
    }

    private func formattedDuration(minutes: Int) -> String {
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        if hours == 0 { return "\(remainingMinutes)m" }
        if remainingMinutes == 0 { return "\(hours)h" }
        return "\(hours)h \(remainingMinutes)m"
    }
}

private extension String {
    func trimmingLeadingZeros() -> String {
        let trimmed = drop { $0 == "0" }
        return trimmed.isEmpty ? "0" : String(trimmed)
    }
}

private extension Array where Element == Stop {
    func uniquedByServiceCode() -> [Stop] {
        var seen = Set<String>()
        return filter { stop in
            let key = (stop.serviceCode ?? stop.displayName).trimmingLeadingZeros().uppercased()
            return seen.insert(key).inserted
        }
    }
}
