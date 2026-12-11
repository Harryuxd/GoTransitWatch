import Foundation
import Combine
import SwiftUI
import CoreLocation
import os

@MainActor
private enum CorridorScheduledTripsCache {
    struct Entry {
        let fromCode: String
        let toCode: String
        let serviceDay: Date
        let mode: RouteServiceMode
        let trips: [GoViewModel.GoTrip]
        let fetchedAt: Date
        /// Planned without transfers because no direct train was left that day.
        var skipsTransfers = false
    }

    private static var entries: [String: Entry] = [:]
    private static let maxEntries = 50

    private static func cacheKey(fromCode: String, toCode: String, serviceDay: Date, mode: RouteServiceMode, upcoming: Bool) -> String {
        let dayString = TransitDataCache.dayFormatter.string(from: serviceDay)
        return "\(fromCode.uppercased())|\(toCode.uppercased())|\(dayString)|\(mode.rawValue)|\(upcoming)"
    }

    /// - Parameter needsTransfers: a day planned without transfers doesn't answer it.
    static func sharedTrips(fromCode: String, toCode: String, serviceDay: Date, mode: RouteServiceMode,
                            upcoming: Bool = false, needsTransfers: Bool = true) -> [GoViewModel.GoTrip]? {
        let key = cacheKey(fromCode: fromCode, toCode: toCode, serviceDay: serviceDay, mode: mode, upcoming: upcoming)
        guard let cached = entries[key],
              Date().timeIntervalSince(cached.fetchedAt) < TransitDataCache.scheduledTripsCacheTTL,
              !(needsTransfers && cached.skipsTransfers) else {
            return nil
        }
        return cached.trips
    }

    static func store(fromCode: String, toCode: String, serviceDay: Date, mode: RouteServiceMode, upcoming: Bool = false,
                      skipsTransfers: Bool = false, trips: [GoViewModel.GoTrip]) {
        let key = cacheKey(fromCode: fromCode, toCode: toCode, serviceDay: serviceDay, mode: mode, upcoming: upcoming)
        if entries.count >= maxEntries {
            entries.removeAll()
        }
        entries[key] = Entry(
            fromCode: fromCode,
            toCode: toCode,
            serviceDay: serviceDay,
            mode: mode,
            trips: trips,
            fetchedAt: Date(),
            skipsTransfers: skipsTransfers
        )
    }

    static func invalidate() {
        entries.removeAll()
    }
}

private enum NextAvailableTripsCache {
    struct Entry {
        let fromCode: String
        let toCode: String
        let serviceDay: Date
        let mode: RouteServiceMode
        let trips: [GoViewModel.GoTrip]
        let fetchedAt: Date
    }

    private static var entries: [String: Entry] = [:]
    private static let maxEntries = 50

    private static func cacheKey(fromCode: String, toCode: String, serviceDay: Date, mode: RouteServiceMode, upcoming: Bool) -> String {
        let dayString = TransitDataCache.dayFormatter.string(from: serviceDay)
        return "\(fromCode.uppercased())|\(toCode.uppercased())|\(dayString)|\(mode.rawValue)|\(upcoming)"
    }

    static func sharedTrips(
        fromCode: String,
        toCode: String,
        serviceDay: Date,
        mode: RouteServiceMode,
        upcoming: Bool = false,
        now: Date = Date()
    ) -> [GoViewModel.GoTrip]? {
        let key = cacheKey(fromCode: fromCode, toCode: toCode, serviceDay: serviceDay, mode: mode, upcoming: upcoming)
        guard let cached = entries[key],
              now.timeIntervalSince(cached.fetchedAt) < TransitDataCache.nextAvailableTripsCacheTTL else {
            return nil
        }
        return cached.trips.filter { $0.departDate > now }
    }

    static func store(
        fromCode: String,
        toCode: String,
        serviceDay: Date,
        mode: RouteServiceMode,
        upcoming: Bool = false,
        trips: [GoViewModel.GoTrip]
    ) {
        let key = cacheKey(fromCode: fromCode, toCode: toCode, serviceDay: serviceDay, mode: mode, upcoming: upcoming)
        if entries.count >= maxEntries {
            entries.removeAll()
        }
        entries[key] = Entry(
            fromCode: fromCode,
            toCode: toCode,
            serviceDay: serviceDay,
            mode: mode,
            trips: trips,
            fetchedAt: Date()
        )
    }

    static func invalidate() {
        entries.removeAll()
    }
}

private enum StopNameDirectory {
    private struct CacheSnapshot: Codable {
        let lookup: [String: String]
        let updatedAt: Date
    }

    private struct State {
        var lookup: [String: String] = [:]
        var hasLoaded = false
        var isLoading = false
    }

    // `loadIfNeeded` writes `lookup` after an off-main `await`, while the trips
    // builder reads `snapshot` / `name(for:)` on the main actor (and other
    // GoViewModel instances can read concurrently). Guard every access behind a
    // lock so the dictionary and its Strings can never be read mid-mutation —
    // that unsynchronized race corrupted a String's refcount and crashed
    // `swift_retain` on the main thread in optimized (Release/TestFlight) builds.
    private static let state = OSAllocatedUnfairLock(initialState: State())
    private static let cacheTTL: TimeInterval = 24 * 60 * 60

    static func loadIfNeeded(service: GOTransitService) async {
        // Only the first caller loads; concurrent callers return immediately.
        let shouldLoad = state.withLock { s -> Bool in
            guard !s.hasLoaded, !s.isLoading else { return false }
            s.isLoading = true
            return true
        }
        guard shouldLoad else { return }

        if let cached = cachedLookup() {
            // Publish the fully-built table in one atomic assignment, and only
            // then mark it loaded, so a reader never sees a half-filled map.
            state.withLock { $0.lookup = cached; $0.hasLoaded = true; $0.isLoading = false }
            return
        }

        do {
            let response = try await service.getAllStops()
            let built: [String: String] = (response.stops ?? []).reduce(into: [:]) { partial, stop in
                let name = stop.displayName
                [stop.stopCode, stop.locationCode, stop.publicStopId].forEach { code in
                    guard let code, !code.isEmpty else { return }
                    partial[code] = name
                    partial[code.trimmingLeadingZeros()] = name
                }
            }
            state.withLock { $0.lookup = built; $0.hasLoaded = true; $0.isLoading = false }
            persist(built)
        } catch {
            // Leave `hasLoaded` false so a later search can retry the directory.
            state.withLock { $0.isLoading = false }
        }
    }

    /// Code → name, for builders that run off the main actor.
    static var snapshot: [String: String] { state.withLock { $0.lookup } }

    static func name(for code: String?) -> String? {
        guard let code, !code.isEmpty else { return nil }
        return state.withLock { $0.lookup[code] ?? $0.lookup[code.trimmingLeadingZeros()] }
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

nonisolated func timelineStopHasPassed(status rawStatus: String?) -> Bool {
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

    // Flat rows carry both: trip-level `Status` (M/S) and the stop's `DepartureStatus`, where a
    // cancellation lands (Nov 13 QA: 7428). Its "E" means estimated, so only C overrides.
    let departureStatus = stringValue(forKeys: ["DepartureStatus"], in: dictionary)
    let rawStatus = departureStatus?.trimmingCharacters(in: .whitespaces).uppercased() == "C"
        ? departureStatus
        : stringValue(forKeys: ["Status", "DepartureStatus", "StopStatus"], in: dictionary)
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

/// Schedule/Trip can be sorted by clock rather than route (00:xx before 23:xx).
/// Rotate an overnight clock split before assigning service days, then order by
/// scheduled timestamps so late/early computed times cannot swap passenger stops.
private func normalizeTripScheduleDays(
    _ stops: [GoViewModel.TimelineStop]
) -> [GoViewModel.TimelineStop] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Toronto")!
    var previousScheduled: Date?

    var ordered = stops.sorted { ($0.scheduledTime ?? $0.time) < ($1.scheduledTime ?? $1.time) }
    if let split = ordered.indices.dropFirst().max(by: { lhs, rhs in
        let lhsGap = (ordered[lhs].scheduledTime ?? ordered[lhs].time)
            .timeIntervalSince(ordered[lhs - 1].scheduledTime ?? ordered[lhs - 1].time)
        let rhsGap = (ordered[rhs].scheduledTime ?? ordered[rhs].time)
            .timeIntervalSince(ordered[rhs - 1].scheduledTime ?? ordered[rhs - 1].time)
        return lhsGap < rhsGap
    }), (ordered[split].scheduledTime ?? ordered[split].time)
        .timeIntervalSince(ordered[split - 1].scheduledTime ?? ordered[split - 1].time) > 12 * 3600 {
        ordered = Array(ordered[split...]) + Array(ordered[..<split])
    }

    return ordered.map { stop in
        let originalScheduled = stop.scheduledTime ?? stop.time
        var scheduled = originalScheduled
        if let previousScheduled {
            while scheduled.timeIntervalSince(previousScheduled) < -12 * 60 * 60 {
                scheduled = calendar.date(byAdding: .day, value: 1, to: scheduled)!
            }
        }
        previousScheduled = scheduled

        // A computed clock can cross midnight independently of its scheduled
        // clock. Match its calendar day to the nearest scheduled occurrence.
        func aligned(_ date: Date) -> Date {
            let shifted = date.addingTimeInterval(scheduled.timeIntervalSince(originalScheduled))
            let candidates = [-1, 0, 1].compactMap {
                calendar.date(byAdding: .day, value: $0, to: shifted)
            }
            return candidates.min {
                abs($0.timeIntervalSince(scheduled)) < abs($1.timeIntervalSince(scheduled))
            } ?? shifted
        }

        return GoViewModel.TimelineStop(
            code: stop.code,
            name: stop.name,
            time: aligned(stop.time),
            scheduledTime: scheduled,
            actualTime: stop.actualTime.map(aligned),
            isMajor: stop.isMajor,
            isPassed: stop.isPassed,
            isNotStopping: stop.isNotStopping
        )
    }.sorted { ($0.scheduledTime ?? $0.time) < ($1.scheduledTime ?? $1.time) }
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

/// Schedule/Trip JSON → stop spine (safe to run off the main actor).
enum TripDetailScheduleStopParser {
    static func parse(from data: Data, referenceDate: Date) throws -> [GoViewModel.TimelineStop] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.noData
        }

        let dictionaries = findTripScheduleStopDictionaries(in: object)
        let mapped = dictionaries.compactMap { dictionary -> GoViewModel.TimelineStop? in
            timelineStop(from: dictionary, referenceDate: referenceDate, parseDate: { raw in
                tripDetailScheduleParseDate(raw, reference: referenceDate)
            })
        }

        return normalizeTripScheduleDays(mapped)
    }
}

private func tripDetailScheduleParseDate(_ raw: String?, reference: Date) -> Date? {
    TransitDateParser.parseTransitDateWithReference(raw, reference: reference)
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
        return orderTimelineStopsChronologically(stops)
    }

    let normalizedFrom = normalizedTripScheduleStopCode(fromCode)
    let normalizedTo = normalizedTripScheduleStopCode(toCode)

    guard let startIndex = stops.firstIndex(where: {
        normalizedTripScheduleStopCode($0.code) == normalizedFrom
    }),
    let endIndex = stops.lastIndex(where: {
        normalizedTripScheduleStopCode($0.code) == normalizedTo
    }) else {
        return []
    }

    let segment: [GoViewModel.TimelineStop]
    if startIndex <= endIndex {
        segment = Array(stops[startIndex...endIndex])
    } else {
        segment = Array(stops[endIndex...startIndex].reversed())
    }
    // The endpoints define travel direction. Never reverse a boarded segment
    // simply because a clock-only arrival falls after midnight.
    return normalizeTripScheduleDays(segment)
}

/// Metrolinx trip JSON is route-ordered, but midnight crossings can look “reversed” by clock.
private func orderTimelineStopsChronologically(
    _ stops: [GoViewModel.TimelineStop]
) -> [GoViewModel.TimelineStop] {
    guard stops.count >= 2 else { return stops }
    let times = stops.map(\.time)
    let ascending = zip(times, times.dropFirst()).allSatisfy { $0.0 <= $0.1 }
    if ascending { return stops }
    let descending = zip(times, times.dropFirst()).allSatisfy { $0.0 >= $0.1 }
    if descending { return Array(stops.reversed()) }
    return stops.sorted { $0.time < $1.time }
}

// MARK: - Go ViewModel
@MainActor
class GoViewModel: ObservableObject {
    private enum FareCacheEntry {
        case fare(FareQuote, RouteFareDual?)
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
        /// Metrolinx Exceptions feed: train runs but will not serve this stop.
        let isNotStopping: Bool

        var id: String { "\(code)-\(time.timeIntervalSince1970)" }

        /// True when Metrolinx returned a computed time that differs from schedule.
        var showsScheduledAndActual: Bool {
            guard let scheduledTime, let actualTime else { return false }
            return abs(actualTime.timeIntervalSince(scheduledTime)) >= 45
        }

        nonisolated init(
            code: String,
            name: String,
            time: Date,
            scheduledTime: Date? = nil,
            actualTime: Date? = nil,
            isMajor: Bool,
            isPassed: Bool,
            isNotStopping: Bool = false
        ) {
            self.code = code
            self.name = name
            self.time = time
            self.scheduledTime = scheduledTime ?? time
            self.actualTime = actualTime
            self.isMajor = isMajor
            self.isPassed = isPassed
            self.isNotStopping = isNotStopping
        }

        func markingNotStopping(_ notStopping: Bool) -> TimelineStop {
            TimelineStop(
                code: code,
                name: name,
                time: time,
                scheduledTime: scheduledTime,
                actualTime: actualTime,
                isMajor: isMajor,
                isPassed: isPassed,
                isNotStopping: notStopping
            )
        }
    }

    @Published var fromStation: GOStation = .union
    @Published var toStation: GOStation = .union
    @Published var hasManualFrom = false

    @Published var trips: [GoTrip] = [] {
        didSet {
            // Every source (live board, Journey, RAPTOR, cache) lands here, so GO's
            // cancellations apply to all of them. Reassigns only when a row changes.
            if let marked = GoTrip.applyingCancellations(trips, isCancelled: {
                ScheduleExceptionsStore.isTripCancelled(tripNumber: $0, departure: $1)
            }) {
                trips = marked
                return
            }
            if !trips.isEmpty, let interval = searchFirstRowInterval {
                ShellOpenSignpost.end(interval)
                searchFirstRowInterval = nil
            }
        }
    }
    /// "search.firstRow": a load that started with an empty board → its first row.
    private var searchFirstRowInterval: (StaticString, OSSignpostIntervalState)?
    @Published var isLoading = false
    /// Entire route lookup, including cache refresh and next-service recovery.
    @Published private(set) var isSearchingTrips = false
    @Published var isLoadingMore = false
    @Published var hasMoreScheduledTrips = false
    @Published var error: String?
    @Published var isShowingCachedData = false
    @Published private(set) var offlineScheduleUpdatedAt: Date?
    @Published var lastUpdated: Date?
    @Published var searchText: String = ""
    @Published var routeFare: FareQuote?
    @Published var routeFareDual: RouteFareDual?
    @Published var nextAvailableTrip: GoTrip?
    /// Next-day rows shown while today's full lookup is still running. Later
    /// partials must not replace them with an empty today.
    private var pinnedNextServiceTrips: [GoTrip] = []
    @Published var selectedServiceDate: Date = Date() {
        didSet { serviceDateFollowsToday = Calendar.current.isDateInToday(selectedServiceDate) }
    }
    @Published var serviceDateNotice: String?
    /// True while the board shows Today; an explicitly picked other day stays put.
    private(set) var serviceDateFollowsToday = true

    /// The board was on Today but the calendar day has since changed (e.g. midnight passed
    /// while suspended), so it is now showing yesterday's departed trains.
    func needsServiceDayRollover(now: Date = Date()) -> Bool {
        serviceDateFollowsToday && !Calendar.current.isDate(selectedServiceDate, inSameDayAs: now)
    }

    @Published var showFromPicker = false
    @Published var showToPicker = false

    private let service: GOTransitService
    private let settings: AppSettings
    private let persistsRouteSelection: Bool
    private let showsUpcomingDepartures: Bool
    private let offersNextServiceDay: Bool
    /// Buses schedules stay uncapped for free riders even if the train preview cap returns.
    private let ignoresFreeTripLimit: Bool
    /// On-device RAPTOR reads the real GTFS feed from disk, not `service`. Tests
    /// that feed a fake timetable turn it off so real trains don't leak in.
    var plansWithLocalNetwork = true
    /// Routes: once today's direct trains are gone, skip planning transfers (the
    /// slow part of the day) until the rider asks for them.
    var defersTransfersWithoutDirect = false
    /// The route and day the rider asked to see transfers for.
    private var transfersRequestedKey: String?
    /// Today's board was planned without transfers; Routes offers them beside
    /// the next service day.
    @Published private(set) var skippedTransfers = false
    /// How long one search source may take before the search stops waiting for it.
    var sourceTimeout: Duration = SourceTimeout.searchBudget
    private let platformPatternsKey = SharedDefaults.platformPatternsKey
    private var refreshTimer: Timer?
    private var platformBootstrapTask: Task<Void, Never>?
    private var loadTripsTask: Task<Void, Never>?
    /// Progressive results: the search they belong to, each source's latest rows,
    /// and the sources still loading.
    private var partialRequestID: UUID?
    private var partialTrips: [TripSource: [GoTrip]] = [:]
    private var pendingSources: Set<TripSource> = []
    /// Sources that failed or timed out in the current search.
    @Published private(set) var failedSources: Set<TripSource> = []
    /// The load doing the work; a newer `loadTrips` cancels it.
    private var activeLoad: Task<Void, Never>?
    private var loadMoreTask: Task<Void, Never>?
    private var loadMoreRequestID = UUID()
    private var lastQueriedCursorTime: Date?
    private var loadTripsRequestID = UUID()
    private var platformPatterns: [String: PlatformPattern] = [:]
    private var fareCache: [String: FareCacheEntry] = [:]

    /// Optional route/line preference (e.g. "15" when searching Bus 15 in Add Route flow).
    private(set) var preferredLineCode: String?

    /// Routes page service-type filter (trains / buses / both). Drives Journey parsing.
    private(set) var serviceMode: RouteServiceMode = .trains

    /// Fastest pure-train travel time (minutes) on the current corridor — benchmark
    /// for the "train is faster" hint shown on slower bus/mixed cards.
    @Published var corridorFastestTrainMinutes: Int?

    /// Sets the mode without reloading — call before the first `selectRoute` so the
    /// initial load already uses the persisted mode (avoids a wasted trains-only fetch).
    func configureInitialServiceMode(_ mode: RouteServiceMode) {
        serviceMode = mode
    }

    /// Switches which service types load, invalidating caches and reloading.
    func applyServiceMode(_ mode: RouteServiceMode) {
        guard mode != serviceMode else { return }
        loadTripsTask?.cancel()
        serviceMode = mode
        trips = []
        isLoading = true
        CorridorScheduledTripsCache.invalidate()
        NextAvailableTripsCache.invalidate()
        nextAvailableTrip = nil
        serviceDateNotice = nil
        loadTripsTask = Task { await loadTrips(forceScheduleRefresh: true) }
    }

    nonisolated enum ServiceMode: Codable, Hashable, Sendable { case train, bus }

    /// One vehicle leg of a journey (a single bus or train). Multi-leg journeys
    /// (bus→train, bus→bus transfers) carry several legs; direct trips carry one.
    struct JourneyLeg: Identifiable, Hashable, Codable {
        /// A stop passed through between this leg's board and alight points
        /// (used for the "Show N stops in between" planner-parity spine).
        struct LegStop: Identifiable, Hashable, Codable {
            let code: String
            let name: String
            let time: Date?
            let isMajor: Bool
            var id: String { code }

            nonisolated init(code: String, name: String, time: Date?, isMajor: Bool) {
                self.code = code
                self.name = name
                self.time = time
                self.isMajor = isMajor
            }
        }

        let id: String
        let mode: ServiceMode
        let lineCode: String?
        let lineName: String?
        let tripNumber: String?
        let boardStopCode: String?
        let boardStopName: String?
        let alightStopCode: String?
        let alightStopName: String?
        let departDate: Date?
        let arriveDate: Date?
        /// Stops between board and alight (exclusive), in service order.
        let intermediateStops: [LegStop]

        /// Count of stops passed through between board and alight.
        var intermediateStopCount: Int { intermediateStops.count }

        /// Passenger stops after boarding, including this leg's alighting stop.
        var passengerStopCount: Int {
            PassengerStopCount.includingDestination(intermediateStops: intermediateStops.count)
        }

        nonisolated init(
            mode: ServiceMode,
            lineCode: String?,
            lineName: String?,
            tripNumber: String?,
            boardStopCode: String?,
            boardStopName: String?,
            alightStopCode: String?,
            alightStopName: String?,
            departDate: Date?,
            arriveDate: Date?,
            intermediateStops: [LegStop] = []
        ) {
            self.id = "\(tripNumber ?? "-")|\(lineCode ?? "-")|\(boardStopCode ?? "-")|\(alightStopCode ?? "-")"
            self.mode = mode
            self.lineCode = lineCode
            self.lineName = lineName
            self.tripNumber = tripNumber
            self.boardStopCode = boardStopCode
            self.boardStopName = boardStopName
            self.alightStopCode = alightStopCode
            self.alightStopName = alightStopName
            self.departDate = departDate
            self.arriveDate = arriveDate
            self.intermediateStops = intermediateStops
        }
    }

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
        /// Scheduled line terminus for this trip (short-turns end before the line’s last stop).
        let terminusStopCode: String?
        /// Vehicle legs for bus/mixed itineraries (nil or single-leg for direct trains).
        let journeyLegs: [JourneyLeg]?
        /// Whether the resolved service is wheelchair-accessible (from Journey `Accessible`).
        let isAccessible: Bool

        nonisolated init(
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
            isLastTrainToday: Bool = false,
            terminusStopCode: String? = nil,
            journeyLegs: [JourneyLeg]? = nil,
            isAccessible: Bool = false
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
            self.terminusStopCode = terminusStopCode
            self.journeyLegs = journeyLegs
            self.isAccessible = isAccessible
        }

        var id: String {
            let minuteBucket = Int(departDate.timeIntervalSince1970 / 60)
            return "\(tripNumber ?? "-")|\(lineCode ?? "-")|\(minuteBucket)"
        }

        /// Vehicle legs, falling back to a single implicit leg for direct trips.
        var legs: [JourneyLeg] {
            if let journeyLegs, !journeyLegs.isEmpty { return journeyLegs }
            return [JourneyLeg(
                mode: mode,
                lineCode: lineCode,
                lineName: lineName,
                tripNumber: tripNumber,
                boardStopCode: nil,
                boardStopName: nil,
                alightStopCode: nil,
                alightStopName: nil,
                departDate: departDate,
                arriveDate: arrivalDate
            )]
        }

        /// True when the itinerary combines at least one bus and one train leg.
        var isMixedMode: Bool {
            guard let journeyLegs, journeyLegs.count > 1 else { return false }
            let hasBus = journeyLegs.contains { $0.mode == .bus }
            let hasTrain = journeyLegs.contains { $0.mode == .train }
            return hasBus && hasTrain
        }

        /// Number of transfers (leg count minus one).
        var transferCount: Int {
            guard let journeyLegs, journeyLegs.count > 1 else { return 0 }
            return journeyLegs.count - 1
        }

        /// Short composition label for cards: "Bus + Train", "2 buses", "Bus", nil for a single train.
        var legCompositionLabel: String? {
            guard let journeyLegs, journeyLegs.count > 1 else {
                return mode == .bus ? String(localized: "Bus", comment: "Trip composition label for a bus-only trip") : nil
            }
            let busCount = journeyLegs.filter { $0.mode == .bus }.count
            let trainCount = journeyLegs.filter { $0.mode == .train }.count
            if busCount > 0 && trainCount > 0 { return String(localized: "Bus + Train", comment: "Trip composition label for a trip that uses both a bus and a train") }
            if busCount > 1 { return String(localized: "\(busCount) buses", comment: "Trip composition label for a trip with multiple bus legs") }
            if trainCount > 1 { return String(localized: "\(trainCount) trains", comment: "Trip composition label for a trip with multiple train legs") }
            return mode == .bus ? String(localized: "Bus", comment: "Trip composition label for a bus-only trip") : nil
        }

        /// Union board / trip list — still boarding or yet to depart.
        func isActiveForBoard(now: Date = Date()) -> Bool {
            if status == .departed { return false }
            if status == .boarding { return true }
            return departDate > now
        }

        /// Train runs in this itinerary (the trip itself, or each train leg).
        var trainRuns: [(tripNumber: String, departure: Date)] {
            if let journeyLegs, journeyLegs.count > 1 {
                return journeyLegs.compactMap { leg -> (tripNumber: String, departure: Date)? in
                    guard leg.mode == .train, let number = leg.tripNumber else { return nil }
                    return (number, leg.departDate ?? departDate)
                }
            }
            guard mode == .train, let tripNumber else { return [] }
            return [(tripNumber, departDate)]
        }

        /// Marks trips cancelled when any of their trains is (GO's Exceptions feed).
        static func applyingCancellations(
            _ trips: [GoTrip],
            isCancelled: (_ tripNumber: String, _ departure: Date) -> Bool
        ) -> [GoTrip]? {
            var changed = false
            let marked = trips.map { trip -> GoTrip in
                guard trip.status != .cancelled,
                      trip.trainRuns.contains(where: { isCancelled($0.tripNumber, $0.departure) }) else { return trip }
                changed = true
                return trip.withCancelledStatus()
            }
            return changed ? marked : nil
        }

        func withCancelledStatus() -> GoTrip {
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
                status: .cancelled,
                statusDetail: nil,
                mode: mode,
                timelineStops: timelineStops,
                isExpress: isExpress,
                isLastTrainToday: isLastTrainToday,
                terminusStopCode: terminusStopCode,
                journeyLegs: journeyLegs,
                isAccessible: isAccessible
            )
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
                isLastTrainToday: flag,
                terminusStopCode: terminusStopCode,
                journeyLegs: journeyLegs,
                isAccessible: isAccessible
            )
        }

        nonisolated func withLivePlatform(_ newPlatform: String) -> GoTrip {
            GoTrip(
                tripNumber: tripNumber,
                lineCode: lineCode,
                lineName: lineName,
                departDate: departDate,
                arrivalDate: arrivalDate,
                duration: duration,
                platform: newPlatform,
                likelyPlatform: nil,
                likelyPlatformConfidence: nil,
                likelyPlatformSampleSize: nil,
                status: status,
                statusDetail: statusDetail,
                mode: mode,
                timelineStops: timelineStops,
                isExpress: isExpress,
                isLastTrainToday: isLastTrainToday,
                terminusStopCode: terminusStopCode,
                journeyLegs: journeyLegs,
                isAccessible: isAccessible
            )
        }

        /// `likelyPlatform` with its marker: a guess has a confidence, a timetable platform doesn't.
        var likelyPlatformToken: String? {
            likelyPlatform.map { PlatformCertainty.mark($0, as: likelyPlatformConfidence == nil ? .scheduled : .likely) }
        }

        func withLikelyPlatform(
            _ newLikelyPlatform: String,
            confidence: Double? = nil,
            sampleSize: Int? = nil
        ) -> GoTrip {
            guard platform == nil else { return self }
            return GoTrip(
                tripNumber: tripNumber,
                lineCode: lineCode,
                lineName: lineName,
                departDate: departDate,
                arrivalDate: arrivalDate,
                duration: duration,
                platform: nil,
                likelyPlatform: newLikelyPlatform,
                likelyPlatformConfidence: confidence,
                likelyPlatformSampleSize: sampleSize,
                status: status,
                statusDetail: statusDetail,
                mode: mode,
                timelineStops: timelineStops,
                isExpress: isExpress,
                isLastTrainToday: isLastTrainToday,
                terminusStopCode: terminusStopCode,
                journeyLegs: journeyLegs,
                isAccessible: isAccessible
            )
        }

        func mergedWithScheduledMetadata(_ scheduled: GoTrip) -> GoTrip {
            // Use scheduled *travel time* anchored to the live board departure — not a raw
            // calendar offset between departures (post-midnight Union fixes can be ~24h apart).
            let scheduledTravelMinutes = TransitDateParser.corridorTravelMinutes(
                departure: scheduled.departDate,
                arrival: scheduled.arrivalDate
            )
            let delayMinutes = max(0, Int(round(departDate.timeIntervalSince(scheduled.departDate) / 60)))
            let appliedDelay = delayMinutes <= 180 ? delayMinutes : 0
            let totalMinutes = max(1, scheduledTravelMinutes + appliedDelay)
            let adjustedArrivalDate = departDate.addingTimeInterval(TimeInterval(totalMinutes * 60))

            let adjustedDuration = AppTheme.durationLabel(minutes: totalMinutes)

            return GoTrip(
                tripNumber: tripNumber ?? scheduled.tripNumber,
                lineCode: lineCode ?? scheduled.lineCode,
                lineName: lineName ?? scheduled.lineName,
                departDate: departDate,
                arrivalDate: adjustedArrivalDate,
                duration: adjustedDuration,
                platform: platform ?? scheduled.platform,
                // Confirmed platform wins — don't keep a stale prediction beside it.
                likelyPlatform: (platform ?? scheduled.platform) == nil ? (likelyPlatform ?? scheduled.likelyPlatform) : nil,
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
                isLastTrainToday: isLastTrainToday || scheduled.isLastTrainToday,
                terminusStopCode: terminusStopCode ?? scheduled.terminusStopCode,
                journeyLegs: journeyLegs ?? scheduled.journeyLegs,
                isAccessible: isAccessible || scheduled.isAccessible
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
        if q.isEmpty {
            return trips
        }
        return trips.filter {
            ($0.lineCode?.localizedCaseInsensitiveContains(q) ?? false) ||
            ($0.lineName?.localizedCaseInsensitiveContains(q) ?? false) ||
            ($0.tripNumber?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    init(
        service: GOTransitService? = nil,
        settings: AppSettings? = nil,
        persistsRouteSelection: Bool = true,
        showsUpcomingDepartures: Bool = false,
        offersNextServiceDay: Bool = false,
        ignoresFreeTripLimit: Bool = false
    ) {
        self.service = service ?? .shared
        self.settings = settings ?? .shared
        self.persistsRouteSelection = persistsRouteSelection
        self.showsUpcomingDepartures = showsUpcomingDepartures
        self.offersNextServiceDay = offersNextServiceDay
        self.ignoresFreeTripLimit = ignoresFreeTripLimit
        let fallbackDestination = GOStation.station(forStopCode: "KI") ?? .union
        if let savedFrom = GOStation.station(forStopCode: self.settings.lastFromStopCode) {
            fromStation = savedFrom
        }
        if let savedTo = GOStation.station(forStopCode: self.settings.lastToStopCode) {
            toStation = savedTo
        } else {
            toStation = fallbackDestination
        }
        // Saved FROM/TO can disagree after nearest-station auto-switch (e.g. BR + old BU).
        alignDestinationWithOrigin()
        loadPlatformPatterns()
        // Persist explicit route choices; initialization must not replace saved
        // endpoints before the Routes view can recover its last rail corridor.
    }

    /// Departure cap for this board, given the account's cap (`nil` = full board).
    /// The account's preview cap; tests can set `testFreeTripLimit` instead of
    /// launching with `-UITestCappedSchedules`.
    private var accountTripLimit: Int? {
        #if DEBUG
        if let testFreeTripLimit { return testFreeTripLimit }
        #endif
        return EntitlementManager.shared.freeTripLimit
    }

    #if DEBUG
    var testFreeTripLimit: Int?
    #endif

    func tripLimit(accountLimit: Int?) -> Int? {
        ignoresFreeTripLimit ? nil : accountLimit
    }

    func applyNearestStation(_ station: GOStation, force: Bool = false) {
        guard force || !hasManualFrom else { return }
        hasManualFrom = !force
        loadTripsTask?.cancel()
        preferredLineCode = nil
        let previousFrom = fromStation
        let previousTo = toStation
        fromStation = station
        if station.stopCode == previousTo.stopCode {
            // Reversal: rider arrived at their destination, reverse the route!
            toStation = previousFrom
        } else {
            alignDestinationWithOrigin(fallback: previousFrom)
        }
        persistRouteSelection()
        loadTripsTask = Task { await loadTrips() }
    }

    /// Warm the same model later adopted by the Routes sheet behind the splash.
    func prepareLaunchRoute(from: GOStation, to: GOStation) async {
        configureInitialServiceMode(.trains)
        selectRoute(from: from, to: to)
        await loadTripsTask?.value
    }

    func selectRoute(from newFrom: GOStation, to newTo: GOStation, lineCode: String? = nil) {
        // Routes tab calls this on every `onAppear` (including tab-switch-back),
        // not just on an actual From/To change. Without this guard, returning to
        // the tab wiped the already-loaded list and relaunched a full reload every
        // time — a visible flash + delay on every tab switch. Skip the reset when
        // nothing about the route actually changed and we already have data.
        if newFrom.stopCode == fromStation.stopCode,
           newTo.stopCode == toStation.stopCode,
           lineCode == preferredLineCode,
           !trips.isEmpty {
            hasManualFrom = true
            showFromPicker = false
            showToPicker = false
            return
        }

        hasManualFrom = true
        loadTripsTask?.cancel()
        fromStation = newFrom
        toStation = newTo
        preferredLineCode = lineCode
        showFromPicker = false
        showToPicker = false
        trips = []
        nextAvailableTrip = nil
        serviceDateNotice = nil
        isLoading = true
        applyCachedRouteFare()
        persistRouteSelection()
        loadTripsTask = Task { await loadTrips() }
    }

    func selectFrom(_ station: GOStation) {
        hasManualFrom = true
        loadTripsTask?.cancel()
        preferredLineCode = nil
        let previousFrom = fromStation
        let previousTo = toStation
        fromStation = station
        showFromPicker = false
        trips = []
        isLoading = true
        if station.stopCode == previousTo.stopCode {
            // Reversal: rider picked their destination as the new origin, swap to previous origin!
            toStation = previousFrom
        } else {
            alignDestinationWithOrigin(fallback: previousFrom)
        }
        applyCachedRouteFare()
        persistRouteSelection()
        loadTripsTask = Task { await loadTrips() }
    }

    func selectTo(_ station: GOStation) {
        let viaUnion = GORouteLineAlignment.connectsViaUnion(fromStation, station)
        if !viaUnion, let primaryLine = GORouteLineAlignment.primaryLine(for: fromStation),
           !GORouteLineAlignment.stationServesLine(station, lineCode: primaryLine) {
            return
        }
        // Multi-line FROM (e.g. Union): still reject a TO with no shared corridor.
        if !viaUnion, GORouteLineAlignment.sharedLines(between: fromStation, and: station).isEmpty,
           station.stopCode != fromStation.stopCode {
            return
        }

        loadTripsTask?.cancel()
        preferredLineCode = nil
        toStation = station
        showToPicker = false
        trips = []
        isLoading = true
        if toStation.stopCode == fromStation.stopCode {
            if let historyMatch = ShellRouteSearch.fallbackStationFromUserHistory(for: toStation, settings: settings) {
                fromStation = historyMatch
            } else {
                fromStation = (toStation.stopCode == "UN")
                    ? ShellRouteSearch.defaultDestinationForUnion(excludingStop: toStation.stopCode)
                    : .union
            }
        }
        applyCachedRouteFare()
        persistRouteSelection()
        loadTripsTask = Task { await loadTrips() }
    }

    /// Keeps TO on a line FROM actually serves (Union default when possible).
    private func alignDestinationWithOrigin(fallback: GOStation? = nil) {
        if GORouteLineAlignment.connectsViaUnion(fromStation, toStation) { return }
        if fromStation.stopCode == toStation.stopCode {
            if let fallback, fallback.stopCode != fromStation.stopCode,
               !GORouteLineAlignment.sharedLines(between: fromStation, and: fallback).isEmpty {
                toStation = fallback
                return
            }
            if let historyMatch = ShellRouteSearch.fallbackStationFromUserHistory(for: fromStation, settings: settings) {
                toStation = historyMatch
                return
            }
            toStation = (fromStation.stopCode == "UN")
                ? ShellRouteSearch.defaultDestinationForUnion(excludingStop: fromStation.stopCode)
                : .union
            return
        }

        if let primaryLine = GORouteLineAlignment.primaryLine(for: fromStation) {
            toStation = GORouteLineAlignment.normalizedToStation(
                toStation,
                from: fromStation,
                lineCode: primaryLine
            )
            return
        }

        if GORouteLineAlignment.sharedLines(between: fromStation, and: toStation).isEmpty {
            if let fallback, fallback.stopCode != fromStation.stopCode,
               !GORouteLineAlignment.sharedLines(between: fromStation, and: fallback).isEmpty {
                toStation = fallback
                return
            }
            if let historyMatch = ShellRouteSearch.fallbackStationFromUserHistory(for: fromStation, settings: settings) {
                toStation = historyMatch
                return
            }
            toStation = fromStation.stopCode == "UN"
                ? ShellRouteSearch.defaultDestinationForUnion(excludingStop: fromStation.stopCode)
                : .union
        }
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
        applyCachedRouteFare()
        isLoading = true
        persistRouteSelection()
        Task { await loadTrips() }
    }

    func swapStations() {
        hasManualFrom = true
        loadTripsTask?.cancel()
        preferredLineCode = nil
        let tmp = fromStation
        fromStation = toStation
        toStation = tmp
        persistRouteSelection()
        trips = []
        applyCachedRouteFare()
        isLoading = true
        loadTripsTask = Task { await loadTrips() }
    }

    func applyExternalRoute(fromCode: String, toCode: String) {
        guard let fromStation = GOStation.station(forStopCode: fromCode),
              let toStation = GOStation.station(forStopCode: toCode),
              fromStation.stopCode != toStation.stopCode else { return }

        hasManualFrom = true
        loadTripsTask?.cancel()
        preferredLineCode = nil
        self.fromStation = fromStation
        self.toStation = toStation
        trips = []
        applyCachedRouteFare()
        isLoading = true
        persistRouteSelection()
        loadTripsTask = Task { await loadTrips() }
    }

    private func persistRouteSelection() {
        guard persistsRouteSelection else { return }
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
            if fromCode != toCode {
                self.settings.recordRecentRouteKey("\(fromCode)|\(toCode)")
            }
        }
    }

    /// Trip-detail “other trains” — no fare, reuses shared Journey cache (avoids 12× sweep on every open).
    func loadCorridorAlternates(serviceDate: Date = Date()) async {
        let requestID = UUID()
        loadTripsRequestID = requestID

        guard !sameStation else {
            trips = []
            isLoading = false
            return
        }

        selectedServiceDate = Calendar.current.startOfDay(for: serviceDate)

        let cacheKey = TransitDataCache.tripsKey(
            from: fromStation.stopCode,
            to: toStation.stopCode,
            serviceDate: selectedServiceDate,
            mode: serviceMode,
            upcoming: showsUpcomingDepartures
        )
        if trips.isEmpty, let cached = TransitDataCache.loadTrips(key: cacheKey) {
            applyTripsCache(cached)
        }

        isLoading = trips.isEmpty
        defer {
            if loadTripsRequestID == requestID {
                isLoading = false
            }
        }

        let scheduledTrips = await loadScheduledTrips(for: selectedServiceDate, forceRefresh: false)
        guard loadTripsRequestID == requestID else { return }

        if isSelectedDateToday {
            async let unionPlatformsTask = fetchLiveUnionPlatformsIfNeeded()
            if let response = try? await loadNextServiceResponse(
                stopCode: fromStation.stopCode
            ) {
                guard loadTripsRequestID == requestID else { return }
                var parsedLiveTrips = parseNextService(response)
                var scheduled = scheduledTrips
                let liveUnionPlatforms = await unionPlatformsTask
                if !liveUnionPlatforms.isEmpty {
                    parsedLiveTrips = Self.applyUnionPlatforms(liveUnionPlatforms, to: parsedLiveTrips)
                    scheduled = Self.applyUnionPlatforms(liveUnionPlatforms, to: scheduled)
                }
                let stationPlatforms = Self.extractNextServicePlatforms(from: response)
                if !stationPlatforms.isEmpty {
                    parsedLiveTrips = Self.applyStationPlatforms(stationPlatforms, to: parsedLiveTrips)
                    scheduled = Self.applyStationPlatforms(stationPlatforms, to: scheduled)
                }
                trips = parsedLiveTrips.isEmpty
                    ? scheduled
                    : mergeLiveTrips(parsedLiveTrips, withScheduled: scheduled)
            } else {
                trips = scheduledTrips
            }
        } else {
            trips = scheduledTrips
        }
    }

    private func fetchLiveUnionPlatformsIfNeeded() async -> [String: String] {
        guard fromStation.stopCode == "UN" else { return [:] }
        guard let unionDepartures = try? await service.getUnionDepartures() else { return [:] }
        return Self.extractUnionPlatforms(from: unionDepartures)
    }

    nonisolated static func extractUnionPlatforms(from response: UnionDeparturesResponse) -> [String: String] {
        var platformsByTripNumber: [String: String] = [:]
        for trip in response.allDepartures?.trip ?? [] {
            guard let rawTrip = trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawTrip.isEmpty,
                  let rawPlatform = trip.platform?.trimmingCharacters(in: .whitespacesAndNewlines),
                  rawPlatform != "-", !rawPlatform.isEmpty,
                  let normalized = TripService.normalizedPlatform(rawPlatform) else { continue }
            let key = LiveActivityTripUpdater.normalizeTripNumber(rawTrip).uppercased()
            platformsByTripNumber[key] = normalized
        }
        return platformsByTripNumber
    }

    nonisolated static func applyUnionPlatforms(_ platformsByTripNumber: [String: String], to trips: [GoTrip]) -> [GoTrip] {
        guard !platformsByTripNumber.isEmpty else { return trips }
        return trips.map { trip in
            guard let rawTrip = trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawTrip.isEmpty else { return trip }
            let key = LiveActivityTripUpdater.normalizeTripNumber(rawTrip).uppercased()
            if let livePlatform = platformsByTripNumber[key] {
                return trip.withLivePlatform(livePlatform)
            }
            return trip
        }
    }

    nonisolated static func extractNextServicePlatforms(from response: NextServiceResponse) -> [String: String] {
        var platforms: [String: String] = [:]
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        timeFormatter.dateFormat = "HH:mm"

        for line in response.nextService?.lines ?? [] {
            let rawLine = line.lineCode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lineCode = GOLine.normalizedCode(rawLine)
            for trip in line.extractedTrips {
                guard let platform = trip.resolvedPlatform, !platform.isEmpty, platform != "-" else { continue }
                if let tripNumber = trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !tripNumber.isEmpty {
                    platforms[tripNumber] = platform
                    let normalizedNum = LiveActivityTripUpdater.normalizeTripNumber(tripNumber).uppercased()
                    platforms[normalizedNum] = platform
                    if let intVal = Int(tripNumber) {
                        platforms[String(intVal)] = platform
                    }
                }
                let departDate = trip.departureDate ?? TransitDateParser.parseAPIDateTime(trip.departureTimeRaw)
                if let departDate {
                    let timeStr = timeFormatter.string(from: departDate)
                    if !lineCode.isEmpty {
                        platforms["\(lineCode)|\(timeStr)"] = platform
                        let digitsOnly = lineCode.trimmingCharacters(in: CharacterSet.letters)
                        if !digitsOnly.isEmpty && digitsOnly != lineCode {
                            platforms["\(digitsOnly)|\(timeStr)"] = platform
                        }
                    }
                    if !rawLine.isEmpty {
                        platforms["\(rawLine)|\(timeStr)"] = platform
                    }
                }
            }
        }
        return platforms
    }

    nonisolated static func applyStationPlatforms(_ platforms: [String: String], to trips: [GoTrip]) -> [GoTrip] {
        guard !platforms.isEmpty else { return trips }

        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        timeFormatter.dateFormat = "HH:mm"

        return trips.map { trip in
            // Keep existing confirmed live platform (unless empty or scheduled fallback)
            if let existing = trip.platform, !existing.isEmpty, existing != "-", !existing.contains("Scheduled") {
                return trip
            }

            var matchedPlatform: String?

            // 1. Try exact trip number match
            if let rawTrip = trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !rawTrip.isEmpty {
                let normalizedNum = LiveActivityTripUpdater.normalizeTripNumber(rawTrip).uppercased()
                if let platform = platforms[normalizedNum] ?? platforms[rawTrip] {
                    matchedPlatform = platform
                } else if let intVal = Int(rawTrip), let platform = platforms[String(intVal)] {
                    matchedPlatform = platform
                }
            }

            // 2. Try lineCode + departure time match
            if matchedPlatform == nil, let lineCode = trip.lineCode?.trimmingCharacters(in: .whitespacesAndNewlines), !lineCode.isEmpty {
                let normalizedLine = GOLine.normalizedCode(lineCode)
                let timeStr = timeFormatter.string(from: trip.departDate)

                matchedPlatform = platforms["\(normalizedLine)|\(timeStr)"]
                    ?? platforms["\(lineCode)|\(timeStr)"]

                if matchedPlatform == nil {
                    let digitsOnly = lineCode.trimmingCharacters(in: CharacterSet.letters)
                    if !digitsOnly.isEmpty {
                        matchedPlatform = platforms["\(digitsOnly)|\(timeStr)"]
                    }
                }

                // 3. Try +/- 2 minute tolerance around scheduled departure
                if matchedPlatform == nil {
                    for offset in [-2, -1, 1, 2] {
                        let offsetDate = trip.departDate.addingTimeInterval(Double(offset * 60))
                        let offsetTimeStr = timeFormatter.string(from: offsetDate)
                        if let platform = platforms["\(normalizedLine)|\(offsetTimeStr)"]
                            ?? platforms["\(lineCode)|\(offsetTimeStr)"] {
                            matchedPlatform = platform
                            break
                        }
                    }
                }
            }

            guard let matchedPlatform else { return trip }
            return trip.withLivePlatform(matchedPlatform)
        }
    }

    /// NextService with a short-lived disk cache so trip-detail “more trains” can reuse Routes data.
    private func loadNextServiceResponse(stopCode: String, forceRefresh: Bool = false) async throws -> NextServiceResponse {
        let liveStopCode = normalizedScheduleStopCode(stopCode)
        if !forceRefresh,
           let cached = TransitDataCache.loadNextService(stopCode: liveStopCode),
           Date().timeIntervalSince(cached.savedAt) <= TransitDataCache.liveStaleThreshold {
            return NextServiceResponse(nextService: cached.nextService)
        }
        let response = try await service.getNextService(stopCode: liveStopCode)
        TransitDataCache.saveNextService(
            .init(stopCode: liveStopCode, nextService: response.nextService, savedAt: Date())
        )
        return response
    }

    /// Starts a load that replaces (and cancels) any load still running, so a
    /// superseded search stops its network and parsing work instead of finishing
    /// in the background (docs/perf/trip-detail-hang-2026-11.md).
    func restartLoadTrips(forceScheduleRefresh: Bool = false) {
        loadTripsTask?.cancel()
        loadTripsTask = Task { await loadTrips(forceScheduleRefresh: forceScheduleRefresh) }
    }

    /// `restartLoadTrips`, awaited — for pull-to-refresh.
    func reloadTrips(forceScheduleRefresh: Bool = false) async {
        restartLoadTrips(forceScheduleRefresh: forceScheduleRefresh)
        await loadTripsTask?.value
    }

    /// Loads (or refreshes) the Trips board.
    /// - Parameter forceScheduleRefresh: When true (pull-to-refresh), refetch the full-day
    ///   Journey schedule. Auto-refresh polls keep the cached day schedule and only update live.
    func loadTrips(forceScheduleRefresh: Bool = false) async {
        // Every caller (route changes, refresh timer, pull-to-refresh, Search)
        // goes through here, so a new load always cancels the one before it,
        // along with its network and planner work. Cancelling the caller
        // cancels this load too.
        activeLoad?.cancel()
        let load = Task { await runLoadTrips(forceScheduleRefresh: forceScheduleRefresh) }
        activeLoad = load
        await withTaskCancellationHandler {
            await load.value
        } onCancel: {
            load.cancel()
        }
        if activeLoad == load { activeLoad = nil }
    }

    private func reapplyCancellations() {
        if let marked = GoTrip.applyingCancellations(trips, isCancelled: {
            ScheduleExceptionsStore.isTripCancelled(tripNumber: $0, departure: $1)
        }) {
            trips = marked
        }
    }

    /// Still the newest load, and not cancelled.
    private func isCurrentLoad(_ requestID: UUID) -> Bool {
        loadTripsRequestID == requestID && !Task.isCancelled
    }

    private func runLoadTrips(forceScheduleRefresh: Bool) async {
        let requestID = UUID()
        loadTripsRequestID = requestID
        pinnedNextServiceTrips = []
        let completeInterval = ShellOpenSignpost.begin("search.complete")
        defer { ShellOpenSignpost.end(completeInterval) }
        AppAnalytics.beginReplayQuietPeriod()
        defer { AppAnalytics.endReplayQuietPeriod() }
        // Refresh GO's cancellations alongside the load (cached for the alerts TTL);
        // rows already on the board pick them up once they arrive.
        Task { [weak self] in
            await ScheduleExceptionsStore.ensureLoaded()
            self?.reapplyCancellations()
        }
        // Sources publish progressively only onto an empty board; a refresh of a
        // full board keeps its rows until the complete result replaces them.
        let progressive = trips.isEmpty
        if progressive {
            if let stale = searchFirstRowInterval { ShellOpenSignpost.end(stale) }
            searchFirstRowInterval = ShellOpenSignpost.begin("search.firstRow")
            beginPartialResults([], requestID: requestID)
        } else {
            partialRequestID = nil
        }
        let partialID: UUID? = progressive ? requestID : nil
        failedSources = []
        // After 3 s the board shows whatever rows it has, with "Finding more
        // trips…" below them while the remaining sources finish.
        let firstRowsDeadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled, self.loadTripsRequestID == requestID, !self.trips.isEmpty,
                  self.isLoading else { return }
            self.isLoading = false
            self.isLoadingMore = true
        }
        defer { firstRowsDeadline.cancel() }
        isSearchingTrips = true
        cancelLoadMore()

        // Safety net: whenever this load returns while it is still the current
        // request (normal completion OR any early `guard … else { return }`), make
        // sure the spinner is cleared. Previously several guard-returns and task
        // cancellation left `isLoading == true`, stranding the skeleton loaders.
        // If a newer load superseded this one, that newer load owns `isLoading`.
        defer {
            if loadTripsRequestID == requestID {
                isLoading = false
                isSearchingTrips = false
                isLoadingMore = false
                pendingSources = []
            }
        }

        if forceScheduleRefresh {
            CorridorScheduledTripsCache.invalidate()
            NextAvailableTripsCache.invalidate()
            await service.invalidateCache()
        }

        guard !sameStation else {
            trips = []
            routeFare = nil
            routeFareDual = nil
            nextAvailableTrip = nil
            serviceDateNotice = nil
            isLoading = false
            return
        }

        let cacheKey = TransitDataCache.tripsKey(
            from: fromStation.stopCode,
            to: toStation.stopCode,
            serviceDate: selectedServiceDate,
            mode: serviceMode,
            upcoming: showsUpcomingDepartures
        )
        offlineScheduleUpdatedAt = nil
        if !NetworkMonitor.shared.isConnected {
            let saved = TransitDataCache.loadTrips(key: savedScheduleKey(for: selectedServiceDate))
            trips = annotateLastTrain(on: selectedServiceDate, saved?.trips.map(TransitDataCache.decodeScheduled) ?? [])
            routeFare = nil
            routeFareDual = nil
            applyCachedRouteFare()
            lastUpdated = saved?.savedAt
            offlineScheduleUpdatedAt = saved?.savedAt
            isShowingCachedData = true
            isLoading = false
            serviceDateNotice = nil
            nextAvailableTrip = nil
            error = saved == nil ? "No saved schedule for this route and date. Connect to the internet to download it." : nil
            return
        }
        let cachedPayload = TransitDataCache.loadTrips(key: cacheKey)
        // Only hydrate from disk when the list is empty (first paint / route change).
        // Re-applying cache on every poll was resetting lastUpdated and masking live updates.
        var paintedFromCache = false
        if trips.isEmpty, let cached = cachedPayload {
            applyTripsCache(cached)
            paintedFromCache = true
        }

        isLoading = trips.isEmpty || (isSelectedDateToday && !trips.contains { $0.departDate > Date() && $0.status != .cancelled })
        error = nil
        isShowingCachedData = false
        if trips.isEmpty {
            applyCachedRouteFare()
        }
        // Retain the known next-service CTA during refresh. Route/date changes
        // clear it explicitly; a transient refresh must not erase the only action.

        var didRefreshFromNetwork = false
        var parsedLiveTrips: [GoTrip] = []
        var shortTurnNotice: String?

        // The fare loads alongside the trips but is applied after the rows are up,
        // so a slow Fares call never holds the board.
        let fareFrom = fromStation.stopCode, fareTo = toStation.stopCode, fareKey = fareRouteKey
        let fareLoad = Task { @MainActor [weak self] () -> FareQuote? in
            guard let self else { return nil }
            return await self.withinBudget(nil, requestID: requestID) { @MainActor in
                await self.loadFareSummary(from: fareFrom, to: fareTo, routeKey: fareKey)
            } ?? nil
        }
        defer { fareLoad.cancel() }
        // Search asks for "depart now". When the next bus is tomorrow, find it from
        // that route's schedule while today's full lookup is still running.
        var probedNextTrips: [GoTrip] = []
        let looksAhead = offersNextServiceDay && showsUpcomingDepartures && isSelectedDateToday
        // Routes doesn't paint the next day early, but when nothing is left today
        // (as far as the board knows) it still needs the next service. Start that
        // lookup now instead of after today's full load, so the two don't add up
        // on corridors with one or two trains a day.
        let prefetchesNextService = !looksAhead && isSelectedDateToday
            && !hasUpcomingTrip(on: selectedServiceDate, in: trips)
        let nextServiceProbe: Task<[GoTrip], Never>? = looksAhead || prefetchesNextService
            ? Task { @MainActor [weak self] in
                guard let self else { return [] }
                let day = Calendar.current.startOfDay(for: self.selectedServiceDate)
                return await self.fastUpcomingTrips(from: day, now: Date())
            }
            : nil
        defer { nextServiceProbe?.cancel() }
        let earlyPaint = Task { @MainActor [weak self] in
            guard looksAhead, let nextServiceProbe else { return }
            let found = await nextServiceProbe.value
            guard let self, self.isCurrentLoad(requestID), !found.isEmpty else { return }
            guard !self.hasUpcomingTrip(on: self.selectedServiceDate, in: self.trips) else { return }
            self.applyNextServiceTrips(found)
            self.isLoading = false
        }
        defer { earlyPaint.cancel() }
        do {

            if isSelectedDateToday {
                async let unionPlatformsTask = fetchLiveUnionPlatformsIfNeeded()
                // Either source can fill a blank board; a slow live request must
                // not hold completed scheduled departures behind it.
                async let scheduledTripsTask = loadScheduledTripsForFirstPaint(
                    requestID: requestID,
                    for: selectedServiceDate,
                    forceRefresh: forceScheduleRefresh,
                    partialRequestID: partialID
                )
                let liveStop = fromStation.stopCode
                let live = await ShellOpenSignpost.measure("search.live") {
                    await withinBudget(.live, requestID: requestID) { @MainActor () -> Result<NextServiceResponse, Error> in
                        do {
                            return .success(try await self.loadNextServiceResponse(
                                stopCode: liveStop,
                                forceRefresh: forceScheduleRefresh
                            ))
                        } catch {
                            return .failure(error)
                        }
                    }
                }
                guard let live else { throw URLError(.timedOut) }
                let response = try live.get()
                guard isCurrentLoad(requestID) else { return }

                // NextService live rows are train-only; suppress them in Buses mode.
                parsedLiveTrips = serviceMode.includesTrains ? parseNextService(response) : []
                if serviceMode == .trains {
                    shortTurnNotice = shortTurnServiceNotice(from: response)
                }

                let stationPlatforms = Self.extractNextServicePlatforms(from: response)
                if !stationPlatforms.isEmpty {
                    parsedLiveTrips = Self.applyStationPlatforms(stationPlatforms, to: parsedLiveTrips)
                }
                // Any valid live match shows at once on a first paint; later sources
                // merge in around it, and "Finding more trips…" stays below it until
                // they're done. A refresh of a full board keeps the old rule: only a
                // board of four or more live matches replaces it before the schedule.
                if let partialID {
                    if !parsedLiveTrips.isEmpty {
                        publishPartial(parsedLiveTrips, source: .live, requestID: partialID)
                    }
                } else if parsedLiveTrips.count >= 4 {
                    trips = parsedLiveTrips
                        .sorted { $0.departDate < $1.departDate }
                }

                var scheduledTrips = await scheduledTripsTask
                guard isCurrentLoad(requestID) else { return }

                let liveUnionPlatforms = await unionPlatformsTask
                if !liveUnionPlatforms.isEmpty {
                    parsedLiveTrips = Self.applyUnionPlatforms(liveUnionPlatforms, to: parsedLiveTrips)
                    scheduledTrips = Self.applyUnionPlatforms(liveUnionPlatforms, to: scheduledTrips)
                }

                if !stationPlatforms.isEmpty {
                    scheduledTrips = Self.applyStationPlatforms(stationPlatforms, to: scheduledTrips)
                }

                let todayHasService = hasUpcomingTrip(on: selectedServiceDate, in: scheduledTrips)
                    || hasUpcomingTrip(on: selectedServiceDate, in: parsedLiveTrips)
                if todayHasService {
                    nextServiceProbe?.cancel()
                    pinnedNextServiceTrips = []
                    trips = mergedTodayBoard(scheduled: scheduledTrips, live: parsedLiveTrips)
                } else if looksAhead, let nextServiceProbe {
                    let found = await nextServiceProbe.value
                    probedNextTrips = found
                    if !found.isEmpty {
                        applyNextServiceTrips(found)
                    } else {
                        trips = mergedTodayBoard(scheduled: scheduledTrips, live: parsedLiveTrips)
                    }
                } else {
                    trips = mergedTodayBoard(scheduled: scheduledTrips, live: parsedLiveTrips)
                }
                // Keep the loading state until schedule recovery and next-service lookup finish.
                lastUpdated = offlineScheduleUpdatedAt ?? Date()
            } else {
                let serviceDate = selectedServiceDate
                let scheduled = await loadScheduledTrips(for: serviceDate, forceRefresh: forceScheduleRefresh,
                                                         partialRequestID: partialID)
                guard isCurrentLoad(requestID) else { return }
                trips = annotateLastTrain(on: serviceDate, scheduled)
            }

            isShowingCachedData = offlineScheduleUpdatedAt != nil
            error = nil
            didRefreshFromNetwork = offlineScheduleUpdatedAt == nil
        } catch {
            guard isCurrentLoad(requestID) else { return }

            let scheduledTrips = await loadScheduledTrips(
                for: selectedServiceDate,
                forceRefresh: forceScheduleRefresh
            )
            guard isCurrentLoad(requestID) else { return }
            if scheduledTrips.isEmpty {
                if offlineScheduleUpdatedAt != nil {
                    trips = []
                    isShowingCachedData = true
                    self.error = nil
                } else if paintedFromCache || cachedPayload != nil {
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
                isShowingCachedData = offlineScheduleUpdatedAt != nil
                self.error = nil
                didRefreshFromNetwork = offlineScheduleUpdatedAt == nil
            }
        }

        // The lookahead ran beside today's load; collect it (it's usually done)
        // so the end-of-day step doesn't start the same lookup over.
        if probedNextTrips.isEmpty, let nextServiceProbe,
           !hasUpcomingTrip(on: selectedServiceDate, in: trips) {
            probedNextTrips = await nextServiceProbe.value
            guard isCurrentLoad(requestID) else { return }
        }

        await handleEndOfDayServiceIfNeeded(
            requestID: requestID,
            parsedLiveTrips: parsedLiveTrips,
            knownUpcoming: probedNextTrips,
            skipFastProbe: nextServiceProbe != nil
        )

        guard isCurrentLoad(requestID) else { return }

        if let shortTurnNotice, shouldAdvanceToNextAvailableTrain(trips) {
            serviceDateNotice = shortTurnNotice
        }

        // Rows are final: show them, then patch in the fare and schedule platforms.
        isLoading = false
        isLoadingMore = false
        pendingSources = []

        let fare = await fareLoad.value
        guard isCurrentLoad(requestID) else { return }
        routeFare = fare
        routeFareDual = cachedFareDual(for: fareRouteKey)

        if !trips.isEmpty, !isShowingCachedData {
            let shown = trips
            let enriched = await withinBudget(nil, requestID: requestID) { @MainActor in
                await self.enrichPlatformsFromTripSchedule(shown)
            } ?? shown
            guard isCurrentLoad(requestID) else { return }
            // Patched by trip, so rows keep their order and nothing else changes.
            let enrichedByID = Dictionary(enriched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            trips = trips.map { enrichedByID[$0.id] ?? $0 }
        }

        if didRefreshFromNetwork, offlineScheduleUpdatedAt == nil {
            lastUpdated = Date()
            isShowingCachedData = false
            TransitDataCache.saveTrips(
                TransitDataCache.TripsPayload(
                    trips: trips.map(TransitDataCache.encode),
                    routeFare: routeFare,
                    serviceDateNotice: serviceDateNotice,
                    selectedServiceDate: selectedServiceDate,
                    savedAt: lastUpdated ?? Date(),
                    nextAvailableTrip: nextAvailableTrip.map(TransitDataCache.encode)
                ),
                key: TransitDataCache.tripsKey(
                    from: fromStation.stopCode,
                    to: toStation.stopCode,
                    serviceDate: selectedServiceDate,
                    mode: serviceMode,
                    upcoming: showsUpcomingDepartures
                )
            )
        }
        if settings.autoRefreshDepartures, isSelectedDateToday, refreshTimer != nil {
            scheduleNextRefresh()
        }
        print("[GoViewModel] \(fromStation.stopCode) -> \(toStation.stopCode) | trips=\(trips.count) | sample=\(trips.prefix(3).map { "\($0.departDate.formattedTransitTime(using: settings.timeFormat)) \($0.lineCode ?? "-")" }.joined(separator: ", "))")
    }

    private func applyTripsCache(_ cached: TransitDataCache.TripsPayload) {
        let calendar = Calendar.current
        if let cachedDate = cached.selectedServiceDate,
           !calendar.isDate(cachedDate, inSameDayAs: selectedServiceDate) {
            // Cache was written for a different service day than the one we're
            // loading (e.g. a stale auto-advanced board). Keep the caller's
            // selected date — do NOT snap back to today, which previously broke
            // re-picking a future date — and fall through to a fresh load.
            serviceDateNotice = nil
            trips = []
            routeFare = cached.routeFare
            routeFareDual = cachedFareDual(for: fareRouteKey)
            lastUpdated = nil
            isLoading = true
            return
        }

        let decoded = cached.trips.map(TransitDataCache.decode)
        // Discard any cached trips with corrupted/unrealistic durations (> 5 hours)
        let sanitized = decoded.filter { trip in
            let minutes = Int(trip.arrivalDate.timeIntervalSince(trip.departDate) / 60)
            return minutes > 0 && minutes <= 300
                && (!offersNextServiceDay || Calendar.current.isDate(trip.departDate, inSameDayAs: selectedServiceDate))
        }
        if !sanitized.isEmpty || decoded.isEmpty {
            trips = sanitized
        } else {
            trips = []
        }
        routeFare = cached.routeFare
        routeFareDual = cachedFareDual(for: fareRouteKey)
        // Restore the notice and its "Show tomorrow's trains" trip together. An
        // end-of-day notice whose next trip is missing (older cache) or already gone
        // is dropped; the fresh load right after recomputes both.
        let cachedNextTrip = cached.nextAvailableTrip.map(TransitDataCache.decode)
        if let cachedNextTrip, cachedNextTrip.departDate > Date() {
            nextAvailableTrip = cachedNextTrip
            serviceDateNotice = cached.serviceDateNotice
        } else {
            nextAvailableTrip = nil
            serviceDateNotice = isSelectedDateToday ? nil : cached.serviceDateNotice
        }
        if let cachedDate = cached.selectedServiceDate {
            selectedServiceDate = cachedDate
        }
        lastUpdated = cached.savedAt
        isLoading = false
    }

    /// Jump to the next calendar day that has service (user-initiated — never auto on today).
    func showNextServiceDay() {
        guard let trip = nextAvailableTrip else { return }
        loadTripsTask?.cancel()
        selectedServiceDate = Calendar.current.startOfDay(for: trip.departDate)
        trips = []
        nextAvailableTrip = nil
        serviceDateNotice = nil
        isLoading = true
        loadTripsTask = Task { await loadTrips() }
    }

    /// Routes: plan today's transfers after all, since no direct train is left.
    func showTransfersInstead() {
        guard skippedTransfers else { return }
        transfersRequestedKey = transfersKey(fromCode: normalizedScheduleStopCode(fromStation.stopCode),
                                             toCode: normalizedScheduleStopCode(toStation.stopCode),
                                             serviceDay: Calendar.current.startOfDay(for: selectedServiceDate))
        loadTripsTask?.cancel()
        skippedTransfers = false
        trips = []
        nextAvailableTrip = nil
        serviceDateNotice = nil
        isLoading = true
        loadTripsTask = Task { await loadTrips() }
    }

    private func transfersKey(fromCode: String, toCode: String, serviceDay: Date) -> String {
        "\(fromCode.uppercased())|\(toCode.uppercased())|\(TransitDataCache.dayFormatter.string(from: serviceDay))"
    }

    private func wantsTransfers(fromCode: String, toCode: String, serviceDay: Date) -> Bool {
        !defersTransfersWithoutDirect
            || transfersRequestedKey == transfersKey(fromCode: fromCode, toCode: toCode, serviceDay: serviceDay)
    }

    nonisolated static func isUpcomingDirectTrain(_ trip: GoTrip, now: Date) -> Bool {
        trip.mode == .train && !trip.isMixedMode && trip.transferCount == 0
            && trip.status != .cancelled && trip.departDate > now
    }

    /// When today's board is empty, find the next day that runs; stay on today instead of auto-advancing.
    private func handleEndOfDayServiceIfNeeded(
        requestID: UUID,
        parsedLiveTrips: [GoTrip],
        knownUpcoming: [GoTrip] = [],
        skipFastProbe: Bool = false
    ) async {
        if showsUpcomingDepartures, !offersNextServiceDay, isSelectedDateToday {
            if !hasUpcomingTrip(on: selectedServiceDate, in: trips) {
                let upcoming = knownUpcoming.isEmpty
                    ? await loadNextAvailableTrips(from: selectedServiceDate, skipFastProbe: skipFastProbe)
                    : knownUpcoming
                guard loadTripsRequestID == requestID else { return }
                trips = upcoming
            }
            nextAvailableTrip = nil
            serviceDateNotice = nil
            return
        }

        guard shouldAdvanceToNextAvailableTrain(trips) else {
            nextAvailableTrip = nil
            if isSelectedDateToday {
                serviceDateNotice = nil
            }
            return
        }

        let upcomingTrips = knownUpcoming.isEmpty
            ? await loadNextAvailableTrips(from: selectedServiceDate, skipFastProbe: skipFastProbe)
            : knownUpcoming
        guard loadTripsRequestID == requestID else { return }

        guard let firstTrip = upcomingTrips.first else {
            // Keep a known future suggestion on failure, but clear it when a
            // successful fresh timetable confirms it is no longer available.
            if (error != nil || isShowingCachedData),
               (nextAvailableTrip?.departDate ?? .distantPast) > Date() { return }
            nextAvailableTrip = nil
            serviceDateNotice = nil
            return
        }

        let calendar = Calendar.current
        if calendar.isDateInToday(selectedServiceDate) {
            if showsUpcomingDepartures && offersNextServiceDay {
                // Depart now shows the next trips, including tomorrow morning,
                // instead of holding the skeletons until a later day is opened.
                applyNextServiceTrips(Array(upcomingTrips.prefix(20)))
            } else {
                nextAvailableTrip = firstTrip
                serviceDateNotice = endOfTodayServiceNotice(nextTrip: firstTrip)
            }
            return
        }

        let originalDate = selectedServiceDate
        let nextServiceDate = calendar.startOfDay(for: firstTrip.departDate)
        selectedServiceDate = nextServiceDate
        trips = annotateLastTrain(on: nextServiceDate, Array(upcomingTrips.prefix(10)))
        nextAvailableTrip = nil
        serviceDateNotice = nextServiceDateNotice(from: originalDate, to: nextServiceDate)
        if !isSelectedDateToday {
            stopAutoRefresh()
        }
    }

    private func endOfTodayServiceNotice(nextTrip: GoTrip) -> String {
        let fromName = compactStationName(fromStation)
        let toName = compactStationName(toStation)
        let time = nextTrip.departDate.formattedTransitTime(using: settings.timeFormat)
        let calendar = Calendar.current
        if calendar.isDateInTomorrow(nextTrip.departDate) {
            if serviceMode == .trains {
                return String(localized: "No upcoming direct trains from \(fromName) to \(toName) today. Next departure is \(time) tomorrow.", comment: "Banner notice when today's direct trains have ended and next departure is tomorrow. Do not translate station names.")
            } else {
                return String(localized: "No upcoming trips from \(fromName) to \(toName) today. Next departure is \(time) tomorrow.", comment: "Banner notice when today's trips have ended and next departure is tomorrow. Do not translate station names.")
            }
        } else {
            let dayName = nextTrip.departDate.formatted(.dateTime.weekday(.wide).locale(.autoupdatingCurrent))
            if serviceMode == .trains {
                return String(localized: "No upcoming direct trains from \(fromName) to \(toName) today. Next departure is \(time) on \(dayName).", comment: "Banner notice when today's direct trains have ended and next departure is on a later weekday. Do not translate station names.")
            } else {
                return String(localized: "No upcoming trips from \(fromName) to \(toName) today. Next departure is \(time) on \(dayName).", comment: "Banner notice when today's trips have ended and next departure is on a later weekday. Do not translate station names.")
            }
        }
    }

    /// Merges NextService (live ETAs) onto Journey schedule trips.
    /// Match by trip number first — live vs scheduled often land in different minute buckets
    /// (`GoTrip.id`), so id-only merge kept invented distance-based arrivals (e.g. 11:45 vs 11:35).
    // MARK: - Progressive results

    /// Where a batch of board rows came from. Each source publishes on its own.
    enum TripSource: String, CaseIterable, Sendable {
        /// The saved day, shown until a fresh schedule arrives.
        case saved
        /// NextService live departures.
        case live
        /// The Journey window starting now.
        case journeyNow
        /// The rest of the day's Journey windows (and the rail timetable).
        case journeyDay
        /// The line timetable's direct trains, shown before the Journey windows finish.
        case timetable
        /// The local GTFS planner.
        case raptor
    }

    /// Starts tracking a search's sources. Rows from earlier searches are dropped.
    func beginPartialResults(_ sources: Set<TripSource>, requestID: UUID) {
        partialRequestID = requestID
        partialTrips = [:]
        pendingSources = sources
        failedSources = []
        isLoadingMore = !sources.isEmpty
    }

    /// Merges one source's trips into the board. Stale requests are ignored, so
    /// a superseded search can never overwrite a newer one.
    func publishPartial(_ newTrips: [GoTrip], source: TripSource, requestID: UUID) {
        guard requestID == partialRequestID else { return }
        partialTrips[source] = newTrips
        pendingSources.remove(source)
        isLoadingMore = !pendingSources.isEmpty
        var merged = mergedPartialTrips()
        if !hasUpcomingTrip(on: selectedServiceDate, in: merged), !pinnedNextServiceTrips.isEmpty {
            merged = pinnedNextServiceTrips
        }
        trips = annotateLastTrain(on: selectedServiceDate, merged)
    }

    /// Runs one search source within the time budget. A timeout is recorded in
    /// `failedSources` for that load and returns nil.
    private func withinBudget<T: Sendable>(
        _ source: TripSource?,
        requestID: UUID,
        _ operation: @escaping @Sendable () async -> T
    ) async -> T? {
        let result = await SourceTimeout.run(sourceTimeout, operation)
        if case .none = result, let source, !Task.isCancelled, loadTripsRequestID == requestID {
            failedSources.insert(source)
            pendingSources.remove(source)
        }
        return result
    }

    /// A source that failed or timed out stops holding the search.
    func failPartialSource(_ source: TripSource, requestID: UUID) {
        guard requestID == partialRequestID else { return }
        failedSources.insert(source)
        pendingSources.remove(source)
        isLoadingMore = !pendingSources.isEmpty
    }

    /// The board for the sources published so far, in a fixed order so arrival
    /// order never changes the result: Journey rows (now window first), then the
    /// planner's itineraries where Journey has none, then live rows on top.
    private func mergedPartialTrips() -> [GoTrip] {
        var seen = Set<String>()
        var scheduled: [GoTrip] = []
        // Journey rows first so they win matching trips (they carry platforms).
        for source in [TripSource.journeyNow, .journeyDay, .timetable] {
            for trip in partialTrips[source] ?? [] {
                let minute = Int(trip.departDate.timeIntervalSince1970 / 60)
                if seen.insert("\(trip.tripNumber ?? "-")|\(trip.lineCode ?? "-")|\(minute)").inserted {
                    scheduled.append(trip)
                }
            }
        }
        if scheduled.isEmpty, partialTrips[.journeyDay] == nil {
            scheduled = partialTrips[.saved] ?? []
        }
        if let planned = partialTrips[.raptor], !planned.isEmpty {
            scheduled = Self.merging(planned, into: scheduled)
        }
        let live = partialTrips[.live] ?? []
        guard !live.isEmpty else { return scheduled.sorted { $0.departDate < $1.departDate } }
        return mergeLiveTrips(live, withScheduled: scheduled)
    }

    private func mergeLiveTrips(_ live: [GoTrip], withScheduled scheduled: [GoTrip]) -> [GoTrip] {
        var merged = Dictionary(uniqueKeysWithValues: live.map { ($0.id, $0) })

        // tripNumber → live row id, so delayed boards still pick up schedule arrivals.
        var liveIDByTripNumber: [String: String] = [:]
        for trip in live {
            guard let raw = trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { continue }
            liveIDByTripNumber[LiveActivityTripUpdater.normalizeTripNumber(raw).uppercased()] = trip.id
        }

        for trip in scheduled {
            if let raw = trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty,
               let liveID = liveIDByTripNumber[LiveActivityTripUpdater.normalizeTripNumber(raw).uppercased()],
               let existing = merged[liveID] {
                merged[liveID] = existing.mergedWithScheduledMetadata(trip)
            } else if let existing = merged[trip.id] {
                merged[trip.id] = existing.mergedWithScheduledMetadata(trip)
            } else {
                merged[trip.id] = trip
            }
        }

        let combined = Array(merged.values)
        return dedupeMergedTripsByTripNumber(combined)
            .sorted { $0.departDate < $1.departDate }
            .prefix(120)
            .map { $0 }
    }

    /// One row per trip number — live/delayed beats a stale scheduled-only duplicate (different minute buckets).
    private func dedupeMergedTripsByTripNumber(_ trips: [GoTrip]) -> [GoTrip] {
        var bestByTripNumber: [String: GoTrip] = [:]
        var withoutNumber: [GoTrip] = []

        for trip in trips {
            guard let raw = trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else {
                withoutNumber.append(trip)
                continue
            }
            let key = LiveActivityTripUpdater.normalizeTripNumber(raw).uppercased()
            if let existing = bestByTripNumber[key] {
                bestByTripNumber[key] = preferredMergedTrip(existing, trip)
            } else {
                bestByTripNumber[key] = trip
            }
        }

        return Array(bestByTripNumber.values) + withoutNumber
    }

    private func preferredMergedTrip(_ lhs: GoTrip, _ rhs: GoTrip) -> GoTrip {
        func rank(_ trip: GoTrip) -> Int {
            switch trip.status {
            case .delayed, .boarding, .departed, .early, .cancelled: return 2
            case .onTime: return 1
            case .scheduled, .trackingUnavailable: return 0
            }
        }
        let leftRank = rank(lhs)
        let rightRank = rank(rhs)
        if leftRank != rightRank {
            return leftRank > rightRank
                ? lhs.mergedWithScheduledMetadata(rhs)
                : rhs.mergedWithScheduledMetadata(lhs)
        }
        let primary = lhs.departDate >= rhs.departDate ? lhs : rhs
        let secondary = primary.id == lhs.id ? rhs : lhs
        return primary.mergedWithScheduledMetadata(secondary)
    }

    private func routePlatformContext(for trip: GoTrip) -> ProFeatureGate.RouteContext {
        ProFeatureGate.RouteContext(
            fromStop: fromStation.stopCode,
            toStop: toStation.stopCode,
            lineCode: trip.lineCode,
            destination: toStation.stopCode
        )
    }

    private func tripNeedsSchedulePlatformEnrichment(_ trip: GoTrip) -> Bool {
        guard let rawNumber = trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawNumber.isEmpty else { return false }

        let route = routePlatformContext(for: trip)
        guard let chipRaw = ProFeatureGate.platformChipRawText(
            platform: trip.platform,
            likelyPlatform: trip.likelyPlatformToken,
            hasPlatformAccess: true,
            route: route
        ) else {
            return true
        }
        return ShellPlatformChip.displayLabel(chipRaw, isBus: trip.mode == .bus) == nil
    }

    /// Fills missing platform chips using Schedule/Trip (same path as My Trips refresh).
    private func enrichPlatformsFromTripSchedule(_ trips: [GoTrip]) async -> [GoTrip] {
        // Free riders only see the next train's platform, so only look that one up.
        let hasPlatformAccess = EntitlementManager.shared.hasAccess(to: .platformNumbers)
        let freeNextID = hasPlatformAccess ? nil : ProFeatureGate.freeNextTripID(in: trips)
        guard hasPlatformAccess || freeNextID != nil else { return trips }

        let candidates = trips.enumerated().filter {
            (hasPlatformAccess || $0.element.id == freeNextID) && tripNeedsSchedulePlatformEnrichment($0.element)
        }
        guard !candidates.isEmpty else { return trips }

        var updated = trips
        let fromCode = fromStation.stopCode

        await withTaskGroup(of: (Int, String?).self) { group in
            for (index, trip) in candidates {
                guard let tripNumber = trip.tripNumber else { continue }
                group.addTask { [service] in
                    let token = await TripSchedulePlatformLookup.originPlatformToken(
                        tripNumber: tripNumber,
                        departDate: trip.departDate,
                        fromStopCode: fromCode,
                        service: service
                    )
                    return (index, token)
                }
            }

            for await (index, token) in group {
                guard let token,
                      !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                updated[index] = updated[index].withLivePlatform(token)
            }
        }

        return updated
    }

    func setSelectedServiceDate(_ date: Date) {
        let normalizedDate = Calendar.current.startOfDay(for: date)
        if Calendar.current.isDate(normalizedDate, inSameDayAs: selectedServiceDate) && !trips.isEmpty {
            return
        }
        loadTripsTask?.cancel()
        loadTripsRequestID = UUID()
        selectedServiceDate = normalizedDate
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
        loadTripsTask = Task { await loadTrips() }
    }

    /// Returning to a retained screen must refresh immediately, independently
    /// of the user's periodic-refresh setting and the suspended polling timer.
    func refreshAfterResume(previouslyActiveAt: Date, now: Date = Date()) async {
        stopAutoRefresh()
        if needsServiceDayRollover(now: now) {
            selectedServiceDate = Calendar.current.startOfDay(for: now)
        } else {
            selectedServiceDate = ScheduleResumePolicy.serviceDate(selected: selectedServiceDate,
                previouslyActiveAt: previouslyActiveAt, now: now)
        }
        if Calendar.current.isDate(selectedServiceDate, inSameDayAs: now) {
            trips.removeAll { $0.arrivalDate <= now }
        }
        nextAvailableTrip = nil
        serviceDateNotice = nil
        await loadTrips(forceScheduleRefresh: true)
        if settings.autoRefreshDepartures { startAutoRefresh() }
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

        return !trips.contains { trip in
            if offersNextServiceDay {
                // Search already loads the selected mode, including bus/mixed trips.
                return trip.status != .cancelled && trip.departDate > referenceDate
                    && Calendar.current.isDate(trip.departDate, inSameDayAs: selectedServiceDate)
            }
            return trip.mode == .train &&
                trip.status != .cancelled &&
                trip.departDate > referenceDate &&
                (showsUpcomingDepartures || Calendar.current.isDate(trip.departDate, inSameDayAs: selectedServiceDate))
        }
    }

    private func nextServiceDateNotice(from originalDate: Date, to nextDate: Date) -> String {
        let calendar = Calendar.current
        let fromName = compactStationName(fromStation)
        let toName = compactStationName(toStation)

        if calendar.isDateInToday(originalDate), calendar.isDateInTomorrow(nextDate) {
            return String(localized: "No upcoming direct trains from \(fromName) to \(toName) today. Tomorrow’s first trains are listed below.", comment: "Banner notice when showing tomorrow's first trains after today's service has ended. Do not translate station names.")
        }

        let nextLabel = nextDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(.autoupdatingCurrent))
        return String(localized: "No direct trains from \(fromName) to \(toName) were found for that day. Showing service for \(nextLabel).", comment: "Banner notice when showing service for the next available service date. Do not translate station names.")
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
        case .fare(let fare, _):
            return fare
        default:
            return nil
        }
    }

    private func cachedFareDual(for routeKey: String) -> RouteFareDual? {
        switch fareCache[routeKey] {
        case .fare(_, let dual):
            return dual
        default:
            return nil
        }
    }

    /// Optimistically prefill both the primary and dual fare from the in-memory
    /// cache (called before `loadTrips` on route/date changes).
    private func applyCachedRouteFare() {
        routeFare = cachedFare(for: fareRouteKey)
        routeFareDual = cachedFareDual(for: fareRouteKey)
    }

    private func loadFareSummary(from: String, to: String, routeKey: String) async -> FareQuote? {
        switch fareCache[routeKey] {
        case .fare(let fare, _):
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
                fareCache[routeKey] = .fare(fare, response.adultDualFare)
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

    func parseNextService(_ response: NextServiceResponse) -> [GoTrip] {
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
            guard mode == .train else { continue }

            // Rail corridors filter by shared station line codes.
            // Empty shared set (e.g. Brampton KI → Burlington LW) must not invent live rows.
            if mode == .train {
                if sharedLines.isEmpty {
                    droppedByLine += 1
                    continue
                }
                if !sharedLines.contains(lineCode) {
                    droppedByLine += 1
                    continue
                }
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
                        if let scheduledDate {
                            statusDetail = "+\(delayMinutes) min · was \(scheduledDate.formattedTransitTime(using: settings.timeFormat))"
                        } else {
                            statusDetail = "+\(delayMinutes) min"
                        }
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
                    platform: trip.resolvedPlatform ?? StationDefaultPlatforms.defaultPlatform(
                        fromStop: fromStation.stopCode,
                        toStop: toStation.stopCode,
                        lineCode: lineCode,
                        destination: trip.destinationCode ?? line.directionName
                    ),
                    likelyPlatform: nil,
                    likelyPlatformConfidence: nil,
                    likelyPlatformSampleSize: nil,
                    status: status,
                    statusDetail: statusDetail,
                    mode: mode,
                    timelineStops: nil,
                    isExpress: false,
                    terminusStopCode: TripCorridorTerminus.terminusStopCode(
                        fromTripService: trip,
                        directionName: line.directionName
                    )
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
                isExpress: trip.isExpress,
                terminusStopCode: trip.terminusStopCode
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

    /// Explain active trains that stop before the selected destination without presenting
    /// them as through service or claiming that the origin has no trains left.
    func shortTurnServiceNotice(from response: NextServiceResponse, referenceDate: Date = Date()) -> String? {
        let sharedLines = Set(fromStation.lines).intersection(Set(toStation.lines))
        var candidates: [(departure: Date, terminal: GOStation)] = []
        for line in response.nextService?.lines ?? [] {
            let lineCode = normalizedLineCode(line.lineCode)
            guard sharedLines.contains(lineCode), GOLine.find(code: lineCode) != nil,
                  let fromIndex = stationIndex(on: lineCode, station: fromStation),
                  let toIndex = stationIndex(on: lineCode, station: toStation) else { continue }
            for trip in line.extractedTrips {
                guard DepartureStatus(fromString: trip.status) != .cancelled,
                      let departure = dateFromTransitTime(trip.departureTimeRaw ?? "", reference: referenceDate),
                      departure > referenceDate,
                      let terminal = inferredDestinationStation(code: trip.destinationCode, name: trip.destinationName ?? line.directionName),
                      let terminalIndex = stationIndex(on: lineCode, station: terminal) else { continue }
                let stopsBeforeDestination = fromIndex < toIndex
                    ? terminalIndex > fromIndex && terminalIndex < toIndex
                    : terminalIndex < fromIndex && terminalIndex > toIndex
                if stopsBeforeDestination {
                    candidates.append((departure, terminal))
                }
            }
        }
        guard let nearest = candidates.min(by: { $0.departure < $1.departure }) else { return nil }
        let terminalName = compactStationName(nearest.terminal)
        return "The next train from \(compactStationName(fromStation)) toward \(compactStationName(toStation)) terminates at \(terminalName). Choose \(terminalName) in Routes, or use Search for connections to \(compactStationName(toStation))."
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

    private func loadScheduledTripsForFirstPaint(
        requestID: UUID,
        for serviceDate: Date,
        forceRefresh: Bool,
        partialRequestID: UUID? = nil
    ) async -> [GoTrip] {
        let scheduled = await loadScheduledTrips(for: serviceDate, forceRefresh: forceRefresh,
                                                 partialRequestID: partialRequestID)
        if let partialRequestID, !Task.isCancelled, loadTripsRequestID == requestID, !scheduled.isEmpty {
            // The whole day joins whatever live or early rows are already up.
            publishPartial(scheduled, source: .journeyDay, requestID: partialRequestID)
            if !isSelectedDateToday || trips.contains(where: { $0.departDate > Date() && $0.status != .cancelled }) {
                isLoading = false
            }
        } else if !Task.isCancelled, loadTripsRequestID == requestID, trips.isEmpty, !scheduled.isEmpty {
            trips = annotateLastTrain(on: serviceDate, scheduled)
            if !isSelectedDateToday || trips.contains(where: { $0.departDate > Date() && $0.status != .cancelled }) {
                isLoading = false
            }
        }
        return scheduled
    }

    /// Where the downloaded day for the current corridor and mode is kept offline.
    func savedScheduleKey(for serviceDate: Date) -> String {
        TransitDataCache.tripsKey(
            from: fromStation.stopCode, to: toStation.stopCode, serviceDate: serviceDate,
            mode: serviceMode,
            upcoming: serviceMode == .trains ? false : showsUpcomingDepartures
        ) + (serviceMode.includesTrains ? ".schedule-v2" : ".schedule")
    }

    /// RAPTOR itineraries for the selected modes: a train-only search hides
    /// options with a bus leg, and a bus-only search hides ones with a train.
    private func raptorTrips(from fromCode: String, to toCode: String, serviceDay: Date,
                             until endOfDay: Date) async -> [GoTrip]? {
        guard let network = try? await ShellOpenSignpost.measure("search.raptorNetwork", {
                  try await GOBusGTFSSchedule.shared.raptorNetwork(on: serviceDay)
              }),
              !Task.isCancelled else { return nil }
        let raptorInterval = ShellOpenSignpost.begin("search.raptor")
        defer { ShellOpenSignpost.end(raptorInterval) }
        let start = network.serviceDayStart
        let origins = network.stopGroup(for: fromCode), targets = network.stopGroup(for: toCode)
        let earliest = Int32(clamping: Int(serviceDay.timeIntervalSince(start)))
        let latest = Int32(clamping: Int(endOfDay.timeIntervalSince(start)))
        let includesTrains = serviceMode.includesTrains, includesBuses = serviceMode.includesBuses
        // Building the trips is as heavy as the search itself, so both stay off the main actor.
        return await Task.detached(priority: .userInitiated) {
            let found = RaptorPlanner.journeys(in: network, from: origins, to: targets, earliest: earliest, latest: latest)
            return RaptorPlanner.trips(found, in: network).filter { trip in
                let modes = Set((trip.journeyLegs ?? []).map(\.mode))
                return (!modes.contains(.train) || includesTrains) && (!modes.contains(.bus) || includesBuses)
            }
        }.value
    }

    /// Whether to plan connections beside Journey's trips. With buses allowed,
    /// always: one direct train must not hide the rest of the day (Niagara Falls
    /// has a single weekday train to Union, at 06:36). A trains-only search
    /// needs connections only when no direct train runs.
    /// Whether connections are needed, from the stops alone, so RAPTOR can start
    /// with the Journey sweep: buses allowed, a bus-only stop, or stations with no
    /// shared line (including Union transfers). A trains-only search on one line
    /// returns false and falls back to `plansConnections(around:)`.
    /// True when both stops are on the same GO train line, so the line timetable
    /// can answer the corridor. Bus terminals have no train lines.
    static func sharesRailLine(from: GOStation, to: GOStation) -> Bool {
        let fromLines = Set(from.lines.filter { GOLine.find(code: $0) != nil })
        let toLines = Set(to.lines.filter { GOLine.find(code: $0) != nil })
        return !fromLines.isDisjoint(with: toLines)
    }

    static func plansConnectionsBeforeJourney(from: GOStation, to: GOStation, mode: RouteServiceMode) -> Bool {
        mode.includesBuses
            || from.isBusOnlyStop || to.isBusOnlyStop
            || Set(from.lines).isDisjoint(with: to.lines)
            || RailTransferPlanner.needsUnionTransfer(fromCode: from.stopCode, toCode: to.stopCode)
    }

    static func plansConnections(around journeyTrips: [GoTrip], mode: RouteServiceMode) -> Bool {
        mode.includesBuses
            || !journeyTrips.contains(where: { $0.mode == .train && !$0.isMixedMode && $0.status != .cancelled })
    }

    /// Journey's trips win where both have the same vehicle leaving at the same
    /// time (they carry platforms and live status), unless RAPTOR's itinerary
    /// arrives sooner. Options a later, faster, simpler trip beats are dropped.
    static func merging(_ planned: [GoTrip], into journeyTrips: [GoTrip]) -> [GoTrip] {
        var merged = journeyTrips
        for trip in planned {
            if let index = merged.firstIndex(where: {
                $0.tripNumber == trip.tripNumber && abs($0.departDate.timeIntervalSince(trip.departDate)) < 60
            }) {
                if trip.arrivalDate < merged[index].arrivalDate { merged[index] = trip }
            } else {
                merged.append(trip)
            }
        }
        return BusConnectionPlanner.removingDominatedConnections(merged).sorted { $0.departDate < $1.departDate }
    }

    /// - Parameter partialRequestID: when set, early rows (RAPTOR, the Journey window
    ///   starting now) are published to the board as they land, for that search.
    func loadScheduledTrips(for serviceDate: Date, forceRefresh: Bool = false,
                            partialRequestID: UUID? = nil) async -> [GoTrip] {
        let fromCode = normalizedScheduleStopCode(fromStation.stopCode)
        let toCode = normalizedScheduleStopCode(toStation.stopCode)
        let calendar = Calendar.current
        let serviceDay = calendar.startOfDay(for: serviceDate)
        // Non-Pro riders past their grace window only generate the next couple of
        // departures — the rest of the board is withheld behind the Pro paywall.
        let freePreviewLimit = tripLimit(accountLimit: accountTripLimit)

        let scheduleKey = savedScheduleKey(for: serviceDate)
        let savedSchedule = TransitDataCache.loadTrips(key: scheduleKey)
        if !NetworkMonitor.shared.isConnected {
            offlineScheduleUpdatedAt = savedSchedule?.savedAt
            lastUpdated = savedSchedule?.savedAt
            isShowingCachedData = true
            return savedSchedule?.trips.map(TransitDataCache.decodeScheduled) ?? []
        }

        // Reuse the day Journey sweep across live polls and other GoViewModel instances (e.g. trip detail alternates).
        // Free riders bypass the shared full-day cache so they never read (or poison
        // it with) more than the free preview.
        let wantsTransfers = wantsTransfers(fromCode: fromCode, toCode: toCode, serviceDay: serviceDay)
        if freePreviewLimit == nil,
           !forceRefresh,
           let cached = CorridorScheduledTripsCache.sharedTrips(
               fromCode: fromCode,
               toCode: toCode,
               serviceDay: serviceDay,
               mode: serviceMode,
               upcoming: showsUpcomingDepartures,
               needsTransfers: wantsTransfers
           ) {
            return cached
        }

        // Stations on different lines share no direct timetable; Journey usually
        // returns nothing for them, so plan the Union transfer from both halves.
        let plansUnionTransfer = serviceMode.includesTrains
            && RailTransferPlanner.needsUnionTransfer(fromCode: fromCode, toCode: toCode)
        // Every source below runs within the search's time budget; a timeout
        // counts as "no results" and is recorded in `failedSources`.
        let loadID = loadTripsRequestID
        let budget = sourceTimeout
        let scheduleService = service
        // A bus terminal and a station on another line share no timetable. The rail
        // fallback then parses the whole GTFS zip and blocks the local planner.
        let sharesRailLine = Self.sharesRailLine(from: fromStation, to: toStation)
        let loadsRailTimetable = serviceMode.includesTrains && !plansUnionTransfer && sharesRailLine
        async let unionTransferTask: [GoTrip]? = plansUnionTransfer
            ? (await withinBudget(.journeyDay, requestID: loadID) { @MainActor in
                await RailTransferPlanner.load(service: scheduleService, date: serviceDate, from: fromCode, to: toCode)
            } ?? nil)
            : nil
        // First search after launch fetches the stop-name directory; let it run
        // alongside the bus and Journey requests instead of ahead of them.
        async let stopNamesReady: Void? = SourceTimeout.run(budget) { @MainActor in
            await StopNameDirectory.loadIfNeeded(service: scheduleService)
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HHmm"
        let now = Date()
        let startOfDay = serviceDay
        let endOfDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: startOfDay) ?? serviceDate

        // 1. Direct bus route schedule fetching (e.g. Bus 15 Brantford -> Aldershot)
        var busLinesToCheck: [String] = []
        if let preferred = preferredLineCode, !preferred.isEmpty, GOLine.find(code: preferred) == nil {
            busLinesToCheck.append(preferred)
        }
        for line in fromStation.lines + toStation.lines {
            // Only consider bus lines — train lines are handled by NextService & Journey API.
            guard GOLine.find(code: line) == nil else { continue }
            if !line.isEmpty && !busLinesToCheck.contains(line) {
                busLinesToCheck.append(line)
            }
        }

        // Bus lines load concurrently with each other and with the Journey sweep
        // below (they used to run one by one before it started). Results are
        // merged in the original line order so dedupe still prefers the same trip.
        let busFromCode = fromStation.stopCode
        let busToCode = toStation.stopCode
        let busLines = serviceMode.includesBuses ? busLinesToCheck : []
        // Early rows go to the board only for a first paint, and never for the free
        // preview (its rows are trimmed to the limit at the end).
        let publishesEarly = partialRequestID != nil && freePreviewLimit == nil
        // Gather direct-bus schedules on an unstructured, explicitly main-actor
        // task rather than an `async let`. An `async let`'s child task is
        // nonisolated, so its `withTaskGroup` coordination (and the `[[GoTrip]]`
        // it returns) ran on a background executor and was then handed to the
        // main-actor builder below. In Release/TestFlight that cross-executor
        // handoff of a COW array tore: the builder read a wild inner-array
        // pointer and hit SIGSEGV inside `ScheduledTripBuilder.build` (invisible
        // to TSan — a lifetime/ARC bug, not a data race; ASan caught the wild
        // read). Keeping the whole gather on the main actor means the array never
        // crosses an executor boundary. Concurrency with the Journey sweep is
        // preserved: the task starts now and both sides yield the main actor at
        // their network `await`s, so bus loads still overlap the sweep.
        let busTripsTask: Task<[[GoTrip]], Never> = Task { @MainActor [self] in
            await withTaskGroup(of: (Int, [GoTrip]).self) { group in
                for (index, busLine) in busLines.enumerated() {
                    group.addTask { @MainActor in
                        (index, await self.withinBudget(.journeyDay, requestID: loadID) { @MainActor in
                            await self.loadDirectBusTrips(
                                for: serviceDate,
                                fromCode: busFromCode,
                                toCode: busToCode,
                                lineCode: busLine
                            )
                        } ?? [])
                    }
                }
                var ordered = Array(repeating: [GoTrip](), count: busLines.count)
                var published: [GoTrip] = []
                for await (index, trips) in group {
                    ordered[index] = trips
                    // A numbered bus route is one schedule call. Show those rows before
                    // the rest of the day's Journey windows finish.
                    guard publishesEarly, let partialRequestID else { continue }
                    let upcoming = trips.filter { $0.status != .cancelled && $0.departDate > Date() }
                    guard !upcoming.isEmpty else { continue }
                    published.append(contentsOf: upcoming)
                    self.publishPartial(published, source: .journeyDay, requestID: partialRequestID)
                }
                return ordered
            }
        }

        // 2. Fetch day windows concurrently for Journey API (trains, transfers, general itineraries).
        // Free riders fetch a single window from "now" (just enough for the preview);
        // Pro/grace riders sweep the whole day.
        let journeyMaxPerWindow = freePreviewLimit.map { max(1, $0 + 1) } ?? 5
        let windowStarts: [Date]
        if freePreviewLimit != nil {
            windowStarts = [max(now, startOfDay)]
        } else {
            let strideStep = (fromStation.isBusOnlyStop || toStation.isBusOnlyStop) ? 4 : 2
            let allWindows = stride(from: 0, through: 22, by: strideStep).compactMap { hourOffset in
                calendar.date(byAdding: .hour, value: hourOffset, to: startOfDay)
            }
            // Today's boards only show trips still to leave, and later windows cover
            // those. Windows that start more than one window before now only return
            // departed trips, and GO's Journey API answers them slowly (4–5 s each for
            // Union → Niagara Falls at 13:00, against 0.1 s for later windows).
            if calendar.isDateInToday(startOfDay),
               let nowWindow = allWindows.last(where: { $0 <= now }) {
                let earliestUseful = nowWindow.addingTimeInterval(-Double(strideStep) * 3600)
                windowStarts = allWindows.filter { $0 >= earliestUseful }
            } else {
                windowStarts = allWindows
            }
        }
        // RAPTOR starts with the Journey sweep when the stop types alone say it's
        // needed; a trains-only search on one line still waits for Journey's result.
        let raptorAllowed = plansWithLocalNetwork && AppSettings.plansWithRaptor
        // A place search already planned this pair: show those trips at once.
        // The full-day plan below still runs and replaces them with a superset.
        if raptorAllowed, publishesEarly, let partialRequestID,
           let seeded = PlannedTripSeeds.take(from: fromStation.stopCode, to: toStation.stopCode, serviceDay: startOfDay) {
            let includesTrains = serviceMode.includesTrains, includesBuses = serviceMode.includesBuses
            let allowed = seeded.filter { trip in
                let modes = Set((trip.journeyLegs ?? []).map(\.mode))
                return (!modes.contains(.train) || includesTrains) && (!modes.contains(.bus) || includesBuses)
            }
            if !allowed.isEmpty { publishPartial(allowed, source: .raptor, requestID: partialRequestID) }
        }
        let earlyRaptor: Task<[GoTrip]?, Never>?
        if raptorAllowed, Self.plansConnectionsBeforeJourney(from: fromStation, to: toStation, mode: serviceMode) {
            earlyRaptor = Task { [weak self] in
                guard let self else { return nil }
                let found = await self.raptorTrips(from: fromCode, to: toCode, serviceDay: startOfDay, until: endOfDay)
                if publishesEarly, let partialRequestID, let found, !Task.isCancelled {
                    self.publishPartial(found, source: .raptor, requestID: partialRequestID)
                }
                return found
            }
        } else {
            earlyRaptor = nil
        }
        defer { earlyRaptor?.cancel() }

        // The window covering "now" is published alone as soon as it lands, so
        // near-term trips show before the rest of the day.
        let nowWindowIndex: Int? = publishesEarly && windowStarts.count > 1
            ? windowStarts.lastIndex(where: { $0 <= max(now, startOfDay) })
            : nil
        let nowWindowInput: @Sendable (ScheduleJourneyResponse) -> ScheduledTripBuilder.Input = { [fromCode, toCode,
            platformFrom = fromStation.stopCode, platformTo = toStation.stopCode,
            includesTrains = serviceMode.includesTrains, includesBuses = serviceMode.includesBuses,
            platformPatterns, startOfDay, endOfDay, now] response in
            ScheduledTripBuilder.Input(
                fromCode: fromCode, toCode: toCode, platformFromStop: platformFrom, platformToStop: platformTo,
                includesTrains: includesTrains, includesBuses: includesBuses, serviceDay: startOfDay,
                endOfDay: endOfDay, now: now, busTripsByLine: [], responses: [response],
                platformPatterns: platformPatterns, stopNames: [:]
            )
        }

        // The line timetable has every direct train for the day and answers in well
        // under a second, while GO's Journey windows each take 0.1–8 s at random
        // (St. Catharines → Union, Dec 2026: the slowest of 12 windows set the board
        // at 7–9 s). Show the timetable's trains as soon as they land; the full
        // build below still merges Journey's rows (platforms, transfers) over them.
        let railTimetableLoad: Task<ScheduleJourneyResponse?, Never>? = loadsRailTimetable
            ? Task { @MainActor [weak self] in
                guard let self else { return nil }
                let timetable = await self.withinBudget(.journeyDay, requestID: loadID) {
                    try? await scheduleService.getRailGTFSJourneys(for: serviceDate, from: fromCode, to: toCode)
                } ?? nil
                if publishesEarly, let partialRequestID, let timetable, !Task.isCancelled {
                    let rows = ScheduledTripBuilder.build(nowWindowInput(timetable)).trips
                    if !rows.isEmpty { self.publishPartial(rows, source: .timetable, requestID: partialRequestID) }
                }
                return timetable
            }
            : nil
        defer { railTimetableLoad?.cancel() }

        let journeyService = service
        let journeyInterval = ShellOpenSignpost.begin("search.journey")
        var journeyTimedOut = false
        let windowPayloads: [Data] = await withTaskGroup(of: (Int, Data?, Bool).self, returning: [Data].self) { group in
            for (index, windowStart) in windowStarts.enumerated() {
                let dateString = dateFormatter.string(from: windowStart)
                let timeString = timeFormatter.string(from: windowStart)
                group.addTask {
                    let result = await SourceTimeout.run(budget) {
                        try? await journeyService.getJourney(
                            date: dateString,
                            fromStop: fromCode,
                            toStop: toCode,
                            startTime: timeString,
                            maxJourney: journeyMaxPerWindow
                        )
                    }
                    guard let result else { return (index, nil, true) }
                    return (index, result, false)
                }
            }

            var payloads: [Data] = []
            payloads.reserveCapacity(windowStarts.count)
            var nowWindowPublish: Task<Void, Never>?
            for await (index, data, timedOut) in group {
                if timedOut { journeyTimedOut = true }
                guard let data else { continue }
                payloads.append(data)
                if index == nowWindowIndex, let partialRequestID {
                    nowWindowPublish = Task { @MainActor [weak self] in
                        // Direct trips only: one window can't tell whether a transfer just
                        // waits for a through train it doesn't include (Union → Niagara
                        // Falls lists trains to Oakville that wait hours for the 16:59).
                        // Transfers arrive with the full day, where those are dropped.
                        // Decode off-main (pure, on the Sendable `Data`); run the builder
                        // on the main actor — see the note in `loadScheduledTrips`.
                        guard let response = await Task.detached(priority: .userInitiated, operation: {
                            try? JSONDecoder().decode(ScheduleJourneyResponse.self, from: data)
                        }).value else { return }
                        let built = ScheduledTripBuilder.build(nowWindowInput(response)).trips.filter { $0.transferCount == 0 }
                        guard !built.isEmpty else { return }
                        self?.publishPartial(built, source: .journeyNow, requestID: partialRequestID)
                    }
                }
            }
            // Settled before the build, so an early publish never lands after the final board.
            await nowWindowPublish?.value
            return payloads
        }

        ShellOpenSignpost.end(journeyInterval)
        if journeyTimedOut, !Task.isCancelled, loadTripsRequestID == loadID {
            failedSources.insert(.journeyDay)
        }
        guard !Task.isCancelled else { return [] }
        // From here to the end of the build: the awaits plus the detached builder.
        let buildInterval = ShellOpenSignpost.begin("search.buildMain")
        _ = await stopNamesReady
        var decodedResponses: [ScheduleJourneyResponse] = await Task.detached(priority: .utility) {
            windowPayloads.compactMap { data in
                try? JSONDecoder().decode(ScheduleJourneyResponse.self, from: data)
            }
        }.value

        let journeySweepComplete = decodedResponses.count == windowStarts.count
        // Rail is required only when these stops actually share a train line, or the
        // trip is a Union transfer. A bus-only pair must not wait on the rail zip.
        let railTimetableRequired = serviceMode.includesTrains && (plansUnionTransfer || sharesRailLine)
        // Journey returns only five itineraries per window and can return no
        // services for an otherwise operating corridor/date. The official full
        // timetable fills those gaps; API candidates win matching trip keys.
        var railTimetableLoaded = false
        if let timetable = await railTimetableLoad?.value {
            railTimetableLoaded = true
            decodedResponses.append(timetable)
        }

        // Candidate building, dedupe, transfer pruning and platform prediction,
        // run synchronously on the main actor (the expensive concurrent network
        // sweep and JSON decode above already ran off-main).
        // The direct-bus task (started above, main-actor isolated) is awaited
        // HERE, right before the build. Its `[[GoTrip]]` is produced and consumed
        // entirely on the main actor, so it is not handed across an executor.
        let directBusTrips = await busTripsTask.value
        let builderInput = ScheduledTripBuilder.Input(
            fromCode: fromCode,
            toCode: toCode,
            platformFromStop: fromStation.stopCode,
            platformToStop: toStation.stopCode,
            includesTrains: serviceMode.includesTrains,
            includesBuses: serviceMode.includesBuses,
            serviceDay: startOfDay,
            endOfDay: endOfDay,
            now: now,
            busTripsByLine: directBusTrips,
            responses: decodedResponses,
            platformPatterns: platformPatterns,
            stopNames: StopNameDirectory.snapshot
        )
        let built = ScheduledTripBuilder.build(builderInput)
        let fastestTrainMinutes = built.fastestTrainMinutes
        // Also when RAPTOR doesn't run: drop transfers that leave earlier only to
        // wait for the same arrival as a simpler trip.
        var finalized = BusConnectionPlanner.removingDominatedConnections(built.trips)

        ShellOpenSignpost.end(buildInterval)
        guard !Task.isCancelled else { return [] }
        // Journey's own trips, before any planner fills gaps (RAPTOR replaces those).
        let journeyTrips = finalized

        // RAPTOR plans first; the Union and bus planners only run when it can't
        // (no GTFS feed), since its itineraries replace theirs.
        guard !Task.isCancelled else { return [] }
        let planned: [GoTrip]?
        // Routes, today, with no direct train left: the rider picks tomorrow's
        // trains or transfers, so don't plan a whole day of transfers up front.
        // Only on one line: stations without a shared line (Union transfers) have
        // no direct trains to offer instead.
        let skipsTransfers = !wantsTransfers && earlyRaptor == nil && calendar.isDateInToday(startOfDay)
            && sharesRailLine && !plansUnionTransfer && serviceMode == .trains
            && !journeyTrips.contains { Self.isUpcomingDirectTrain($0, now: Date()) }
        if let earlyRaptor {
            planned = await withinBudget(.raptor, requestID: loadID) { await earlyRaptor.value } ?? nil
        } else if skipsTransfers {
            planned = nil
            finalized = journeyTrips.filter { $0.transferCount == 0 && !$0.isMixedMode }
        } else if raptorAllowed, Self.plansConnections(around: journeyTrips, mode: serviceMode) {
            planned = await withinBudget(.raptor, requestID: loadID) { @MainActor in
                await self.raptorTrips(from: fromCode, to: toCode, serviceDay: startOfDay, until: endOfDay)
            } ?? nil
        } else {
            planned = nil
        }
        if calendar.isDate(startOfDay, inSameDayAs: selectedServiceDate),
           fromCode == normalizedScheduleStopCode(fromStation.stopCode),
           toCode == normalizedScheduleStopCode(toStation.stopCode) {
            skippedTransfers = skipsTransfers
        }
        guard !Task.isCancelled else { return [] }
        if let raptorTrips = planned {
            #if DEBUG
            NSLog("[RAPTOR] %@→%@: %d options (%@) beside %d from Journey", fromCode, toCode, raptorTrips.count,
                  Dictionary(grouping: raptorTrips, by: \.transferCount).sorted { $0.key < $1.key }
                      .map { "\($0.value.count)×\($0.key) changes" }.joined(separator: ", "), journeyTrips.count)
            #endif
            railTimetableLoaded = true
            finalized = Self.merging(raptorTrips, into: journeyTrips)
        } else {
            if plansUnionTransfer, !skipsTransfers, let unionTransfers = await unionTransferTask {
                railTimetableLoaded = true
                if !finalized.contains(where: { $0.mode == .train && !$0.isMixedMode }) {
                    finalized = (finalized + unionTransfers).sorted { $0.departDate < $1.departDate }
                }
            }

            if showsUpcomingDepartures, serviceMode.includesBuses, !skipsTransfers,
               !finalized.contains(where: { $0.mode == .train && !$0.isMixedMode && $0.departDate > Date() && $0.status != .cancelled }) {
                let busFrom = BusConnectionPlanner.busEndpoint(for: fromCode)
                let busTo = BusConnectionPlanner.busEndpoint(for: toCode)
                let connections = await withinBudget(.journeyDay, requestID: loadID) { @MainActor in
                    await BusConnectionPlanner.load(service: scheduleService, date: serviceDate, from: busFrom, to: busTo)
                } ?? []
                for connection in connections {
                    if let index = finalized.firstIndex(where: {
                        $0.tripNumber == connection.tripNumber && abs($0.departDate.timeIntervalSince(connection.departDate)) < 60
                    }) {
                        if connection.arrivalDate < finalized[index].arrivalDate {
                            finalized[index] = connection
                        }
                    } else {
                        finalized.append(connection)
                    }
                }
                finalized = BusConnectionPlanner.removingDominatedConnections(finalized)
                finalized.sort { $0.departDate < $1.departDate }
            }
        }

        guard !Task.isCancelled else { return [] }
        // Free preview: return only the next few departures and never cache the
        // (intentionally withheld) rest of the day, locally or in the shared cache.
        if let freePreviewLimit {
            corridorFastestTrainMinutes = fastestTrainMinutes
            let upcoming = finalized
                .filter { $0.departDate > Date() }
                .sorted { $0.departDate < $1.departDate }
            return Array(upcoming.prefix(freePreviewLimit))
        }

        // A partial/failed Journey sweep must not replace a complete saved day
        // or advance its timestamp. Keep the last successful download instead.
        let completeSchedule = journeySweepComplete && (!railTimetableRequired || railTimetableLoaded) && !Task.isCancelled
        if !completeSchedule, let savedSchedule {
            offlineScheduleUpdatedAt = savedSchedule.savedAt
            lastUpdated = savedSchedule.savedAt
            isShowingCachedData = true
            return savedSchedule.trips.map(TransitDataCache.decodeScheduled)
        }
        if completeSchedule {
            TransitDataCache.saveTrips(.init(
                trips: finalized.map(TransitDataCache.encode), routeFare: nil,
                serviceDateNotice: nil, selectedServiceDate: serviceDate, savedAt: Date()
            ), key: scheduleKey)
        }
        corridorFastestTrainMinutes = fastestTrainMinutes

        if completeSchedule {
            CorridorScheduledTripsCache.store(
                fromCode: fromCode,
                toCode: toCode,
                serviceDay: serviceDay,
                mode: serviceMode,
                upcoming: showsUpcomingDepartures,
                skipsTransfers: skipsTransfers,
                trips: finalized
            )
        }
        hasMoreScheduledTrips = finalized.count >= 5
        lastQueriedCursorTime = nil
        return finalized
    }

    /// A newer board load replaces whatever page was still in flight.
    private func cancelLoadMore() {
        loadMoreTask?.cancel()
        loadMoreTask = nil
        loadMoreRequestID = UUID()
        isLoadingMore = false
    }

    /// Cursor-based progressive pagination for `/Schedule/Journey`.
    /// When the user scrolls near the bottom of the trip list, this fetches the next
    /// Journey window starting 1 minute after the last known departure time.
    func loadMoreTripsIfNeeded() {
        guard !isLoading, !isLoadingMore, hasMoreScheduledTrips,
              tripLimit(accountLimit: EntitlementManager.shared.freeTripLimit) == nil else { return }
        guard let lastTrip = trips.max(by: { $0.departDate < $1.departDate }) else { return }

        let calendar = Calendar.current
        let serviceDay = calendar.startOfDay(for: selectedServiceDate)
        let endOfDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: serviceDay) ?? selectedServiceDate
        let nextStart = lastTrip.departDate.addingTimeInterval(60)
        guard nextStart < endOfDay else {
            hasMoreScheduledTrips = false
            return
        }
        if let lastCursor = lastQueriedCursorTime, abs(nextStart.timeIntervalSince(lastCursor)) < 60 {
            hasMoreScheduledTrips = false
            return
        }

        lastQueriedCursorTime = nextStart
        isLoadingMore = true
        let requestID = loadTripsRequestID
        let pageRequestID = UUID()
        loadMoreRequestID = pageRequestID
        let fromCode = normalizedScheduleStopCode(fromStation.stopCode)
        let toCode = normalizedScheduleStopCode(toStation.stopCode)
        let serviceDate = selectedServiceDate

        loadMoreTask?.cancel()
        loadMoreTask = Task { @MainActor [weak self] in
            guard let self else { return }
            // Keyed to this page, not the board load: a live refresh landing
            // mid-request must not leave the placeholder rows on screen.
            defer {
                if self.loadMoreRequestID == pageRequestID {
                    self.isLoadingMore = false
                }
            }

            let dateFormatter = DateFormatter()
            dateFormatter.locale = Locale(identifier: "en_CA_POSIX")
            dateFormatter.dateFormat = "yyyyMMdd"
            let timeFormatter = DateFormatter()
            timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
            timeFormatter.dateFormat = "HHmm"

            let dateString = dateFormatter.string(from: nextStart)
            let timeString = timeFormatter.string(from: nextStart)

            guard let data = try? await self.service.getJourney(
                date: dateString,
                fromStop: fromCode,
                toStop: toCode,
                startTime: timeString,
                maxJourney: 5
            ),
            let response = try? JSONDecoder().decode(ScheduleJourneyResponse.self, from: data),
            self.loadTripsRequestID == requestID else {
                if self.loadMoreRequestID == pageRequestID { self.hasMoreScheduledTrips = false }
                return
            }

            // One Journey window: small enough to build here.
            let builder = self.tripBuilder
            var seenKeys = Set<String>()
            let page = builder.journeyCandidates(
                in: [response],
                fromCode: fromCode,
                toCode: toCode,
                serviceDay: serviceDay,
                endOfDay: endOfDay,
                now: Date(),
                seenKeys: &seenKeys,
                dedupesByKey: false,
                tracksFastestTrain: false
            )

            if page.rawServiceCount == 0 {
                self.hasMoreScheduledTrips = false
                return
            }

            let newTrips = builder.finalize(page.candidates)
            var merged = self.trips
            var addedAny = false
            for candidate in newTrips {
                let exists = merged.contains { existing in
                    if let a = existing.tripNumber, let b = candidate.tripNumber, !a.isEmpty, !b.isEmpty, a == b {
                        return true
                    }
                    return abs(existing.departDate.timeIntervalSince(candidate.departDate)) < 60
                        && existing.lineCode == candidate.lineCode
                }
                if !exists {
                    merged.append(candidate)
                    addedAny = true
                }
            }

            if addedAny {
                merged.sort { $0.departDate < $1.departDate }
                self.trips = self.annotateLastTrain(on: serviceDate, merged)
            } else {
                self.hasMoreScheduledTrips = false
            }
        }
    }

    private func loadDirectBusTrips(
        for serviceDate: Date,
        fromCode: String,
        toCode: String,
        lineCode: String
    ) async -> [GoTrip] {
        // Rail corridors are queried via NextService & Journey API; do not poll bus schedules for trains.
        guard GOLine.find(code: lineCode) == nil else { return [] }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let dateString = dateFormatter.string(from: serviceDate)
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: serviceDate)
        let endOfDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: startOfDay) ?? serviceDate
        let now = Date()

        let directionsToCheck: [String] = {
            if let entry = ShellRouteCatalog.shared.entry(forID: "B-\(lineCode)") {
                let dirs = entry.directions.map(\.direction)
                if !dirs.isEmpty { return dirs }
            }
            return ["E", "W", "N", "S"]
        }()

        let busService = service
        var candidates: [GoTrip] = []
        var seenTripNumbers = Set<String>()

        // Directions used to load one after another, so a slow eastbound call held
        // the westbound trips that actually answer the search.
        let responses: [ScheduleLineResponse] = await withTaskGroup(of: (Int, ScheduleLineResponse?).self) { group in
            for (index, dir) in directionsToCheck.enumerated() {
                group.addTask { @MainActor in
                    let response = try? await busService.getScheduleByLine(
                        date: dateString,
                        lineCode: lineCode,
                        direction: dir
                    )
                    return (index, response)
                }
            }
            var ordered = Array<ScheduleLineResponse?>(repeating: nil, count: directionsToCheck.count)
            for await (index, response) in group {
                ordered[index] = response
            }
            return ordered.compactMap { $0 }
        }

        for response in responses {
            let trips = response.busTrips
            for trip in trips {
                guard let fromIndex = trip.stops.firstIndex(where: { stopsMatch($0.code, fromCode) }),
                      let toIndex = trip.stops.lastIndex(where: { stopsMatch($0.code, toCode) }),
                      fromIndex < toIndex else {
                    continue
                }

                let boardStop = trip.stops[fromIndex]
                let alightStop = trip.stops[toIndex]

                let departDate: Date? = {
                    if let sortingTime = boardStop.sortingTime,
                       let d = TransitDateParser.parseAPIDateTime(sortingTime) {
                        return d
                    }
                    if let time = boardStop.time {
                        return TransitDateParser.parseTransitDateWithReference(time, reference: startOfDay)
                    }
                    return nil
                }()

                let arriveDate: Date? = {
                    if let sortingTime = alightStop.sortingTime,
                       let d = TransitDateParser.parseAPIDateTime(sortingTime) {
                        return d
                    }
                    if let time = alightStop.time {
                        return TransitDateParser.parseTransitDateWithReference(time, reference: startOfDay, isArrival: true)
                    }
                    return nil
                }()

                guard let departDate, let arriveDate else { continue }
                guard departDate >= startOfDay && departDate <= endOfDay else { continue }
                guard seenTripNumbers.insert(trip.number).inserted else { continue }

                let travelMinutes = max(1, Int(arriveDate.timeIntervalSince(departDate) / 60))
                let intermediate = Array(trip.stops[(fromIndex + 1)..<toIndex]).compactMap { stop -> JourneyLeg.LegStop? in
                    let stopTime: Date? = {
                        if let st = stop.sortingTime, let d = TransitDateParser.parseAPIDateTime(st) { return d }
                        if let t = stop.time { return TransitDateParser.parseTransitDateWithReference(t, reference: startOfDay) }
                        return nil
                    }()
                    return JourneyLeg.LegStop(
                        code: stop.code,
                        name: stopDisplayName(stop.code),
                        time: stopTime,
                        isMajor: stop.isMajor
                    )
                }

                // Resolve variant code from trip-level display (e.g. "41B McMaster University")
                // or from the trip's own lineCode (which may differ from the route-level lineCode).
                let resolvedLineCode = resolveBusLineCode(baseLine: trip.lineCode, display: trip.display)
                let lineName = GOLine.find(code: lineCode)?.name
                    ?? trip.display
                    ?? ShellRouteCatalog.shared.entry(forID: "B-\(lineCode)")?.name
                    ?? resolvedLineCode

                let leg = JourneyLeg(
                    mode: .bus,
                    lineCode: resolvedLineCode,
                    lineName: lineName,
                    tripNumber: trip.number,
                    boardStopCode: fromCode,
                    boardStopName: stopDisplayName(fromCode),
                    alightStopCode: toCode,
                    alightStopName: stopDisplayName(toCode),
                    departDate: departDate,
                    arriveDate: arriveDate,
                    intermediateStops: intermediate
                )

                let timelineStops: [TimelineStop] = trip.stops[fromIndex...toIndex].compactMap { stop in
                    let stopTime: Date? = {
                        if let st = stop.sortingTime, let d = TransitDateParser.parseAPIDateTime(st) { return d }
                        if let t = stop.time { return TransitDateParser.parseTransitDateWithReference(t, reference: startOfDay) }
                        return nil
                    }()
                    guard let stopTime else { return nil }
                    return TimelineStop(
                        code: stop.code,
                        name: stopDisplayName(stop.code),
                        time: stopTime,
                        isMajor: stop.isMajor,
                        isPassed: stopTime < now
                    )
                }

                let goTrip = GoTrip(
                    tripNumber: trip.number,
                    lineCode: resolvedLineCode,
                    lineName: lineName,
                    departDate: departDate,
                    arrivalDate: arriveDate,
                    duration: formattedDuration(minutes: travelMinutes),
                    platform: nil,
                    likelyPlatform: nil,
                    likelyPlatformConfidence: nil,
                    likelyPlatformSampleSize: nil,
                    status: departDate < now ? .departed : .scheduled,
                    statusDetail: nil,
                    mode: .bus,
                    timelineStops: timelineStops.isEmpty ? nil : timelineStops,
                    isExpress: false,
                    terminusStopCode: trip.stops.last?.code,
                    journeyLegs: [leg],
                    isAccessible: true
                )
                candidates.append(goTrip)
            }
        }

        return candidates
    }

    private func stopsMatch(_ lhs: String, _ rhs: String) -> Bool {
        let cleanA = lhs.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanB = rhs.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if cleanA == cleanB { return true }

        if let canA = GOStation.canonicalStopCode(for: cleanA),
           let canB = GOStation.canonicalStopCode(for: cleanB),
           canA == canB {
            return true
        }

        let strippedA = String(cleanA.drop(while: { $0 == "0" }))
        let strippedB = String(cleanB.drop(while: { $0 == "0" }))
        if !strippedA.isEmpty && strippedA == strippedB {
            return true
        }

        if let stA = GOStation.station(forStopCode: cleanA),
           let stB = GOStation.station(forStopCode: cleanB),
           stA.stopCode == stB.stopCode {
            return true
        }

        return false
    }

    private struct HubLegCandidate {
        let journeyTrip: JourneyTrip
        let lineCode: String
        let lineName: String
        let depart: Date
        let arrive: Date
        let leg: JourneyLeg
        let timelineStops: [TimelineStop]
    }

    private func loadConnectingLegCandidates(
        for serviceDate: Date,
        fromCode: String,
        toCode: String
    ) async -> [HubLegCandidate] {
        var candidates: [HubLegCandidate] = []
        var seenKeys = Set<String>()

        // 1. Direct bus lines from catalog & popular routes
        let busLinesToCheck = [
            "15", "41", "47", "18", "21", "25", "27", "29", "31", "33",
            "40", "48", "56", "65", "68", "71", "88", "92", "96"
        ]

        for busLine in busLinesToCheck {
            let directTrips = await loadDirectBusTrips(
                for: serviceDate,
                fromCode: fromCode,
                toCode: toCode,
                lineCode: busLine
            )
            for trip in directTrips {
                let depart = trip.departDate
                let arrive = trip.arrivalDate
                let key = "\(trip.tripNumber ?? "-")|\(trip.lineCode ?? "-")|\(Int(depart.timeIntervalSince1970 / 60))"
                if seenKeys.insert(key).inserted {
                    let jTrip = JourneyTrip(
                        number: trip.tripNumber,
                        display: trip.lineName,
                        line: trip.lineCode,
                        type: "B",
                        stops: nil
                    )
                    let leg = trip.journeyLegs?.first ?? JourneyLeg(
                        mode: .bus,
                        lineCode: trip.lineCode ?? busLine,
                        lineName: trip.lineName ?? busLine,
                        tripNumber: trip.tripNumber,
                        boardStopCode: fromCode,
                        boardStopName: stopDisplayName(fromCode),
                        alightStopCode: toCode,
                        alightStopName: stopDisplayName(toCode),
                        departDate: depart,
                        arriveDate: arrive,
                        intermediateStops: []
                    )
                    candidates.append(HubLegCandidate(
                        journeyTrip: jTrip,
                        lineCode: trip.lineCode ?? busLine,
                        lineName: trip.lineName ?? busLine,
                        depart: depart,
                        arrive: arrive,
                        leg: leg,
                        timelineStops: trip.timelineStops ?? []
                    ))
                }
            }
        }

        // If direct bus lines provided schedules for the full day, return immediately for instant loading.
        guard candidates.isEmpty else {
            return candidates.sorted { $0.depart < $1.depart }
        }

        // 2. Journey API single-vehicle queries (captures direct trains or other bus routes)
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let dateString = dateFormatter.string(from: serviceDate)
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: serviceDate)
        let endOfDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: startOfDay) ?? serviceDate

        let windowStarts = ["0600", "1200", "1800"]
        let hubService = self.service
        let journeyData = await withTaskGroup(of: Data?.self, returning: [Data].self) { group in
            for window in windowStarts {
                group.addTask {
                    try? await hubService.getJourney(
                        date: dateString,
                        fromStop: fromCode,
                        toStop: toCode,
                        startTime: window,
                        maxJourney: 5
                    )
                }
            }
            var out: [Data] = []
            for await d in group { if let d { out.append(d) } }
            return out
        }

        let decoded = journeyData.compactMap { try? JSONDecoder().decode(ScheduleJourneyResponse.self, from: $0) }
        for resp in decoded {
            for journey in resp.schJourneys ?? [] {
                for svc in journey.services ?? [] {
                    guard let svcTrips = svc.trips?.trip,
                          svcTrips.count == 1,
                          let firstTrip = svcTrips.first,
                          let depart = dateFromAPIDateTime(svc.startTime),
                          let arrive = dateFromAPIDateTime(svc.endTime),
                          depart >= startOfDay && depart <= endOfDay,
                          arrive > depart else {
                        continue
                    }

                    let rawLineCode = normalizedLineCode(firstTrip.line ?? svc.code)
                    let lineCode = resolveBusLineCode(baseLine: rawLineCode, lineVariant: firstTrip.lineVariant, display: firstTrip.display)
                    let key = "\(firstTrip.number ?? "-")|\(lineCode)|\(Int(depart.timeIntervalSince1970 / 60))"
                    if seenKeys.insert(key).inserted {
                        let legMode: ServiceMode = isRailJourneyTrip(firstTrip, serviceCode: svc.code, serviceType: svc.type) ? .train : .bus
                        let leg = JourneyLeg(
                            mode: legMode,
                            lineCode: lineCode,
                            lineName: GOLine.find(code: rawLineCode)?.name ?? firstTrip.display?.nonEmpty ?? lineCode,
                            tripNumber: firstTrip.number,
                            boardStopCode: fromCode,
                            boardStopName: stopDisplayName(fromCode),
                            alightStopCode: toCode,
                            alightStopName: stopDisplayName(toCode),
                            departDate: depart,
                            arriveDate: arrive,
                            intermediateStops: []
                        )
                        candidates.append(HubLegCandidate(
                            journeyTrip: firstTrip,
                            lineCode: lineCode,
                            lineName: GOLine.find(code: rawLineCode)?.name ?? firstTrip.display?.nonEmpty ?? lineCode,
                            depart: depart,
                            arrive: arrive,
                            leg: leg,
                            timelineStops: []
                        ))
                    }
                }
            }
        }

        return candidates.sorted { $0.depart < $1.depart }
    }

    private func loadHubTransferTrips(
        for serviceDate: Date,
        fromCode: String,
        toCode: String
    ) async -> [(trip: GoTrip, resolved: ResolvedRailJourney)] {
        let normalizedFrom = normalizedScheduleStopCode(fromCode)
        let normalizedTo = normalizedScheduleStopCode(toCode)
        guard normalizedFrom != normalizedTo else { return [] }

        let potentialHubs: [String] = [
            "00310", // McMaster University
            "AL",    // Aldershot GO
            "00132", // Square One Bus Terminal
            "00133", // Square One
            "02673", // Hwy 407 Bus Terminal
            "00019", // Yorkdale Bus Terminal
            "00013", // Finch Bus Terminal
            "00011", // York Mills Bus Terminal
            "02816", // Scarborough Centre Bus Terminal
            "00221", // Brampton Bus Terminal
            "00225", // Bramalea Bus Terminal
            "02778", // Kipling Bus Terminal
            "02300", // Union Station Bus Terminal
            "UN",    // Union Station
            "00018", // Richmond Hill Centre
            "HA"     // Hamilton GO Centre
        ]

        let activeHubs = potentialHubs.filter {
            let n = normalizedScheduleStopCode($0)
            return !stopsMatch(n, normalizedFrom) && !stopsMatch(n, normalizedTo)
        }

        let now = Date()
        var results: [(trip: GoTrip, resolved: ResolvedRailJourney)] = []

        for hub in activeHubs {
            let leg1Candidates = await loadConnectingLegCandidates(for: serviceDate, fromCode: normalizedFrom, toCode: hub)
            guard !leg1Candidates.isEmpty else { continue }

            let leg2Candidates = await loadConnectingLegCandidates(for: serviceDate, fromCode: hub, toCode: normalizedTo)
            guard !leg2Candidates.isEmpty else { continue }

            // Match leg1 -> leg2 with valid connection window (3 to 75 min)
            // For each leg1 departure, pick the earliest-arriving connecting leg2
            for l1 in leg1Candidates {
                var validL2: [(wait: Int, totalMinutes: Int, candidate: HubLegCandidate)] = []
                for l2 in leg2Candidates {
                    let waitMinutes = Int(l2.depart.timeIntervalSince(l1.arrive) / 60)
                    guard waitMinutes >= 3 && waitMinutes <= 75 else { continue }
                    let totalMinutes = Int(l2.arrive.timeIntervalSince(l1.depart) / 60)
                    guard totalMinutes > 0 else { continue }
                    validL2.append((waitMinutes, totalMinutes, l2))
                }

                guard let best = validL2.min(by: { $0.candidate.arrive < $1.candidate.arrive }) else {
                    continue
                }

                let l2 = best.candidate
                let totalMinutes = best.totalMinutes
                let chain = [l1.journeyTrip, l2.journeyTrip]
                let resolved = ResolvedRailJourney(
                    boardingTrip: l1.journeyTrip,
                    alightingTrip: l2.journeyTrip,
                    chain: chain
                )

                let legs = [l1.leg, l2.leg]
                let combinedTimeline = (l1.timelineStops + l2.timelineStops)

                let goTrip = GoTrip(
                    tripNumber: l1.journeyTrip.number,
                    lineCode: l1.lineCode,
                    lineName: "\(l1.lineCode) → \(l2.lineCode)",
                    departDate: l1.depart,
                    arrivalDate: l2.arrive,
                    duration: formattedDuration(minutes: totalMinutes),
                    platform: nil,
                    likelyPlatform: nil,
                    likelyPlatformConfidence: nil,
                    likelyPlatformSampleSize: nil,
                    status: l1.depart < now ? .departed : .scheduled,
                    statusDetail: nil,
                    mode: .bus,
                    timelineStops: combinedTimeline.isEmpty ? nil : combinedTimeline,
                    isExpress: false,
                    isLastTrainToday: false,
                    terminusStopCode: l2.journeyTrip.stops?.stop?.last?.code,
                    journeyLegs: legs,
                    isAccessible: true
                )

                results.append((goTrip, resolved))
            }

            if !results.isEmpty {
                break
            }
        }

        return results
    }

    private func mergedTodayBoard(scheduled: [GoTrip], live: [GoTrip]) -> [GoTrip] {
        if live.isEmpty {
            return annotateLastTrain(on: selectedServiceDate, scheduled)
        }
        return annotateLastTrain(on: selectedServiceDate, mergeLiveTrips(live, withScheduled: scheduled))
    }

    private func hasUpcomingTrip(on day: Date, in trips: [GoTrip], now: Date = Date()) -> Bool {
        let calendar = Calendar.current
        return trips.contains {
            $0.status != .cancelled && $0.departDate > now && calendar.isDate($0.departDate, inSameDayAs: day)
        }
    }

    /// Rows for a search whose next departure is later than the selected day.
    /// Pins them so a following empty partial can't put the skeletons back.
    private func applyNextServiceTrips(_ found: [GoTrip]) {
        trips = annotateLastTrain(on: selectedServiceDate, found)
        guard let first = found.first else { return }
        if Calendar.current.isDate(first.departDate, inSameDayAs: selectedServiceDate) {
            pinnedNextServiceTrips = []
            nextAvailableTrip = nil
            if isSelectedDateToday { serviceDateNotice = nil }
            return
        }
        pinnedNextServiceTrips = found
        nextAvailableTrip = first
        serviceDateNotice = endOfTodayServiceNotice(nextTrip: first)
    }

    private func upcomingHorizon(from now: Date, maxHoursAhead: Int) -> Date {
        showsUpcomingDepartures && !offersNextServiceDay
            ? now.addingTimeInterval(Double(maxHoursAhead) * 3600)
            : .distantFuture
    }

    /// The bus route the rider picked, when this search is for that route.
    private var preferredBusLineCode: String? {
        guard serviceMode.includesBuses,
              let preferred = preferredLineCode, !preferred.isEmpty,
              GOLine.find(code: preferred) == nil else { return nil }
        return preferred
    }

    /// The next departures from one route's schedule, or from a single Journey
    /// window when no route was picked. Stops at the first day that has one.
    /// Every day's check runs at once: corridors like St. Catharines and Niagara
    /// Falls have no weekend trains, so from a Friday evening the next train is
    /// Monday morning, and checking one day at a time cost a round trip (up to
    /// the per-day budget) for each empty day. The earliest day with trips wins
    /// as soon as every day before it has answered; the rest are cancelled.
    private func fastUpcomingTrips(from serviceDay: Date, now: Date, limit: Int = 20) async -> [GoTrip] {
        let calendar = Calendar.current
        let horizon = upcomingHorizon(from: now, maxHoursAhead: 36)
        let cap = tripLimit(accountLimit: accountTripLimit) ?? limit
        var days: [Date] = []
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: serviceDay), day <= horizon else { break }
            days.append(day)
        }
        guard !days.isEmpty else { return [] }
        return await withTaskGroup(of: (Int, [GoTrip]).self) { group in
            for (index, day) in days.enumerated() {
                group.addTask { @MainActor [weak self] in
                    guard let self else { return (index, []) }
                    return (index, await self.fastTrips(on: day, now: now, horizon: horizon))
                }
            }
            var answered = [[GoTrip]?](repeating: nil, count: days.count)
            var next = 0
            for await (index, trips) in group {
                answered[index] = trips
                while next < days.count, let trips = answered[next] {
                    if !trips.isEmpty {
                        group.cancelAll()
                        return Array(trips.prefix(cap))
                    }
                    next += 1
                }
                if Task.isCancelled {
                    group.cancelAll()
                    return []
                }
            }
            return []
        }
    }

    /// One day's next trips, without the full Journey sweep or the rail zip.
    private func fastTrips(on day: Date, now: Date, horizon: Date) async -> [GoTrip] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: start) ?? day
        let earliest = max(now, start)
        guard earliest < end, earliest <= horizon else { return [] }
        let budget: Duration = .seconds(6)
        let fromCode = fromStation.stopCode
        let toCode = toStation.stopCode
        let trips: [GoTrip]
        if let line = preferredBusLineCode {
            trips = await SourceTimeout.run(budget) { @MainActor in
                await self.loadDirectBusTrips(for: day, fromCode: fromCode, toCode: toCode, lineCode: line)
            } ?? []
        } else {
            trips = await SourceTimeout.run(budget) { @MainActor in
                await self.singleJourneyWindowTrips(on: start, startingAt: earliest)
            } ?? []
        }
        return trips
            .filter { $0.status != .cancelled && $0.departDate > now && $0.departDate <= horizon }
            .sorted { $0.departDate < $1.departDate }
    }

    /// The next few itineraries from one Journey call, starting at `earliest`.
    private func singleJourneyWindowTrips(on serviceDay: Date, startingAt earliest: Date) async -> [GoTrip] {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_CA_POSIX")
        dateFormatter.dateFormat = "yyyyMMdd"
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = "HHmm"
        let fromCode = normalizedScheduleStopCode(fromStation.stopCode)
        let toCode = normalizedScheduleStopCode(toStation.stopCode)
        guard let data = try? await service.getJourney(
            date: dateFormatter.string(from: earliest),
            fromStop: fromCode,
            toStop: toCode,
            startTime: timeFormatter.string(from: earliest),
            maxJourney: 5
        ), !Task.isCancelled else { return [] }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: serviceDay)
        let end = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: start) ?? serviceDay
        let input = ScheduledTripBuilder.Input(
            fromCode: fromCode,
            toCode: toCode,
            platformFromStop: fromStation.stopCode,
            platformToStop: toStation.stopCode,
            includesTrains: serviceMode.includesTrains,
            includesBuses: serviceMode.includesBuses,
            serviceDay: start,
            endOfDay: end,
            now: Date(),
            busTripsByLine: [],
            responses: [],
            platformPatterns: platformPatterns,
            stopNames: StopNameDirectory.snapshot
        )
        // Decode off-main (it operates purely on the Sendable `Data`); run the
        // builder on the main actor — see the note in `loadScheduledTrips` for
        // why the builder must not read the main-actor input graph off-main.
        guard let response = await Task.detached(priority: .userInitiated, operation: {
            try? JSONDecoder().decode(ScheduleJourneyResponse.self, from: data)
        }).value else { return [] }
        var built = input
        built.responses = [response]
        return ScheduledTripBuilder.build(built).trips
    }

    private func loadNextAvailableTrips(from referenceDate: Date, limit: Int = 20, maxHoursAhead: Int = 36,
                                        skipFastProbe: Bool = false) async -> [GoTrip] {
        await StopNameDirectory.loadIfNeeded(service: service)

        let fromCode = normalizedScheduleStopCode(fromStation.stopCode)
        let toCode = normalizedScheduleStopCode(toStation.stopCode)
        let calendar = Calendar.current
        let serviceDay = calendar.startOfDay(for: referenceDate)

        if let cached = NextAvailableTripsCache.sharedTrips(
            fromCode: fromCode,
            toCode: toCode,
            serviceDay: serviceDay,
            mode: serviceMode,
            upcoming: showsUpcomingDepartures
        ), !cached.isEmpty {
            return Array(cached.prefix(limit))
        }

        let now = max(Date(), referenceDate)
        let horizon = upcomingHorizon(from: now, maxHoursAhead: maxHoursAhead)

        if !skipFastProbe {
            let fast = await fastUpcomingTrips(from: serviceDay, now: now, limit: limit)
            if !fast.isEmpty {
                NextAvailableTripsCache.store(
                    fromCode: fromCode,
                    toCode: toCode,
                    serviceDay: serviceDay,
                    mode: serviceMode,
                    upcoming: showsUpcomingDepartures,
                    trips: fast
                )
                return fast
            }
        }

        // 1. Check if there are any remaining scheduled departures today
        let todayTrips = await loadScheduledTrips(for: serviceDay, forceRefresh: false)
        let todayUpcoming = todayTrips.filter { $0.departDate > now && $0.departDate <= horizon && $0.status != .cancelled }
        if !todayUpcoming.isEmpty {
            NextAvailableTripsCache.store(
                fromCode: fromCode,
                toCode: toCode,
                serviceDay: serviceDay,
                mode: serviceMode,
                upcoming: showsUpcomingDepartures,
                trips: todayUpcoming
            )
            return Array(todayUpcoming.prefix(limit))
        }

        // Cover a full week so weekday-only corridors survive weekends/holidays.
        // Search's rolling horizon still bounds its own scan.
        for dayOffset in 1...7 {
            guard let nextDay = calendar.date(byAdding: .day, value: dayOffset, to: serviceDay), nextDay <= horizon else { break }
            let dayTrips = await loadScheduledTrips(for: nextDay, forceRefresh: false)
            let upcoming = dayTrips.filter { $0.departDate > now && $0.departDate <= horizon && $0.status != .cancelled }
            if !upcoming.isEmpty {
                NextAvailableTripsCache.store(
                    fromCode: fromCode,
                    toCode: toCode,
                    serviceDay: serviceDay,
                    mode: serviceMode,
                    upcoming: showsUpcomingDepartures,
                    trips: upcoming
                )
                return Array(upcoming.prefix(limit))
            }
        }

        return []
    }

    /// Candidate building and the Journey helpers live in `ScheduledTripBuilder`
    /// so the search can run them off the main actor.
    typealias ResolvedRailJourney = ScheduledTripBuilder.ResolvedJourney

    private var tripBuilder: ScheduledTripBuilder {
        ScheduledTripBuilder(
            includesTrains: serviceMode.includesTrains,
            includesBuses: serviceMode.includesBuses,
            stopNames: StopNameDirectory.snapshot
        )
    }

    func resolveJourneyService(
        serviceTrips: [JourneyTrip],
        fromCode: String,
        toCode: String,
        allowBus: Bool,
        serviceCode: String? = nil,
        serviceType: String? = nil
    ) -> ResolvedRailJourney? {
        tripBuilder.resolveJourneyService(serviceTrips: serviceTrips, fromCode: fromCode, toCode: toCode,
                                          allowBus: allowBus, serviceCode: serviceCode, serviceType: serviceType)
    }

    func buildJourneyLegs(
        chain: [JourneyTrip],
        referenceDate: Date,
        fromCode: String,
        toCode: String,
        serviceCode: String? = nil,
        serviceType: String? = nil
    ) -> [JourneyLeg] {
        tripBuilder.buildJourneyLegs(chain: chain, referenceDate: referenceDate, fromCode: fromCode,
                                     toCode: toCode, serviceCode: serviceCode, serviceType: serviceType)
    }

    private func stopDisplayName(_ code: String) -> String {
        tripBuilder.stopDisplayName(code)
    }

    private func isRailJourneyTrip(_ trip: JourneyTrip, serviceCode: String? = nil, serviceType: String? = nil) -> Bool {
        tripBuilder.isRailJourneyTrip(trip, serviceCode: serviceCode, serviceType: serviceType)
    }

    private func dateFromAPIDateTime(_ raw: String?) -> Date? {
        TransitDateParser.parseAPIDateTime(raw)
    }

    private func normalizedScheduleStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    private func normalizedLineCode(_ code: String?) -> String {
        GOLine.normalizedCode(code)
    }

    private func resolveBusLineCode(baseLine: String, lineVariant: String? = nil, display: String? = nil) -> String {
        tripBuilder.resolveBusLineCode(baseLine: baseLine, lineVariant: lineVariant, display: display)
    }

    private func formattedDuration(minutes: Int) -> String {
        AppTheme.durationLabel(minutes: minutes)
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
        loadTripsTask?.cancel()
        loadTripsTask = nil
        // Drop in-flight `loadTrips` work when a sheet covers Routes (trip detail).
        // Bump the request ID so the cancelled load's `defer` won't touch state, and
        // clear the spinner here since nothing else will (otherwise the board could
        // return to stranded skeleton loaders).
        loadTripsRequestID = UUID()
        isLoading = false
        cancelLoadMore()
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
                await self.loadTrips(forceScheduleRefresh: false)
                guard self.settings.autoRefreshDepartures else { return }
                self.scheduleNextRefresh()
            }
        }
    }

    private func recommendedRefreshInterval(reference: Date = Date()) -> TimeInterval {
        if isSelectedDateToday, shouldAdvanceToNextAvailableTrain(trips, referenceDate: reference) {
            return endOfDayRefreshInterval(reference: reference)
        }

        let nextDeparture = trips
            .filter { $0.departDate > reference }
            .map(\.departDate)
            .min()

        guard let nextDeparture else {
            return endOfDayRefreshInterval(reference: reference)
        }

        let minutes = max(0, Int(nextDeparture.timeIntervalSince(reference) / 60))
        if minutes > 30 { return 180 }
        if minutes > 20 { return 120 }
        if minutes > 10 { return 60 }
        if minutes > 5 { return 30 }
        return 15
    }

    /// When the next departure is tomorrow (or none), Journey/NextService polls can idle longer.
    private func endOfDayRefreshInterval(reference: Date = Date()) -> TimeInterval {
        let hour = Calendar.current.component(.hour, from: reference)
        if hour >= 22 || hour < 4 {
            return TransitDataCache.overnightLiveRefreshInterval
        }
        return TransitDataCache.endOfDayLiveRefreshInterval
    }

    private func platformPatternKey(fromStop: String,
                                    toStop: String?,
                                    tripNumber: String?,
                                    lineCode: String?,
                                    departDate: Date) -> String {
        ScheduledTripBuilder.platformPatternKey(fromStop: fromStop, toStop: toStop, tripNumber: tripNumber,
                                                lineCode: lineCode, departDate: departDate)
    }

    private func normalizedPlatformLabel(_ value: String?) -> String? {
        guard let value else { return nil }
        var primary = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let wasRange = primary.lowercased().range(of: " · was ") {
            primary = String(primary[..<wasRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let normalized = TripService.normalizedPlatform(primary) else { return nil }
        return normalized.uppercased()
    }

    private func predictedPlatform(for trip: GoTrip) -> PlatformPrediction? {
        ScheduledTripBuilder.predictedPlatform(for: trip, fromStop: fromStation.stopCode,
                                               toStop: toStation.stopCode, patterns: platformPatterns)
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
                error = String(localized: "No stop-by-stop data available for this trip yet.", comment: "Error shown when a trip has no detailed stop timeline yet")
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
        TransitDateParser.parseAPIDateTime(raw)
    }

    private func dateFromScheduleTime(_ rawTime: String, reference: Date) -> Date? {
        TransitDateParser.parseTransitDateWithReference(rawTime, reference: reference)
    }

    private func normalizedScheduleStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    private func normalizedLineCode(_ code: String?) -> String {
        GOLine.normalizedCode(code)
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

        return normalizeTripScheduleDays(mapped)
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
    @Published var serviceAlerts: [ServiceAlert] = [] {
        didSet { if serviceAlerts != oldValue { recomputeSortedAlerts() } }
    }
    @Published var infoAlerts:    [ServiceAlert] = [] {
        didSet { if infoAlerts != oldValue { recomputeSortedAlerts() } }
    }
    @Published var isLoading = false
    @Published var error: String?

    /// Cached sort so views (Settings badge, alert banners) don't re-sort the full
    /// list on every body pass — recomputed only when the alert arrays change.
    @Published private(set) var sortedAlerts: [ServiceAlert] = []
    private static let readRevisionsKey = "alerts.readRevisions.v1"
    @Published private var readRevisions: [String: String] =
        SharedDefaults.userDefaults().dictionary(forKey: readRevisionsKey) as? [String: String] ?? [:]
    /// Unread count against the last-opened time. Fingerprinting every alert body is too
    /// slow to repeat on each body pass, so it's refreshed only when alerts or reads change.
    @Published private(set) var unreadAlertCount = 0

    private func refreshUnreadAlertCount() {
        let count = unreadCount()
        if count != unreadAlertCount { unreadAlertCount = count }
    }

    var allAlerts: [ServiceAlert] { serviceAlerts + infoAlerts }

    private var preparationTask: Task<Void, Never>?
    private var preparationRevision = 0

    private func recomputeSortedAlerts() {
        preparationTask?.cancel()
        preparationRevision += 1
        let revision = preparationRevision
        preparationTask = Task { [weak self] in
            // Both feed assignments in the same actor turn become one snapshot.
            await Task.yield()
            guard !Task.isCancelled, let self else { return }
            let alerts = self.allAlerts
            var keys: [(id: String, lines: Set<String>, stops: Set<String>, trips: Set<String>)] = []
            for alert in alerts {
                guard !Task.isCancelled else { return }
                keys.append((alert.id, alert.indexedGOLineCodes(), alert.indexedStopCodes(), alert.indexedTripNumbers()))
                // Matching uses the main-actor station directory; yield between
                // records so a full feed never monopolizes the UI thread.
                await Task.yield()
            }
            let prepared = await Task.detached(priority: .utility) {
                let sorted = alerts.map { (alert: $0, date: $0.postedDate) }.sorted { lhs, rhs in
                    switch (lhs.date, rhs.date) {
                    case let (left?, right?):
                        return left > right
                    case (_?, nil):
                        return true
                    case (nil, _?):
                        return false
                    default:
                        return (lhs.alert.alertTitle ?? "") < (rhs.alert.alertTitle ?? "")
                    }
                }.map(\.alert)
                return (sorted, AlertsTripIndex.build(sortedAlerts: sorted, keys: keys))
            }.value
            guard !Task.isCancelled, revision == self.preparationRevision else { return }
            AlertsTripIndex.shared = prepared.1
            self.sortedAlerts = prepared.0
            self.refreshUnreadAlertCount()
        }
    }

    init() {
        if let cached = ServiceAlertsStore.cachedPayload() {
            serviceAlerts = cached.serviceAlerts
            infoAlerts = cached.infoAlerts
            ServiceAlertFeedRevision.noteFeedUpdate(cached.serviceAlerts + cached.infoAlerts)
        }
        recomputeSortedAlerts()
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
            sections.append(AlertsSection(id: "recent", title: String(localized: "Recent", comment: "Section header for recent service alerts"), alerts: recent))
        }
        if !earlier.isEmpty {
            sections.append(AlertsSection(id: "earlier", title: String(localized: "Earlier", comment: "Section header for earlier service alerts"), alerts: earlier))
        }
        return sections
    }

    func unreadCount(since lastOpened: Date? = nil) -> Int {
        sortedAlerts.filter { isUnread($0, since: lastOpened) }.count
    }

    func isUnread(_ alert: ServiceAlert, since lastOpened: Date? = nil) -> Bool {
        if let revision = readRevisions[alert.pushStableKey] {
            return revision != alert.pushContentFingerprint && revision != alert.legacyPushContentFingerprint
        }
        let reference = lastOpened ?? SharedDefaults.lastAlertsOpenedAt
        return alert.isUnread(since: reference)
    }

    func markAlertsOpened() {
        // Read the loaded feed rather than timestamps alone: some bulletins have
        // future effective dates, and sorting may still be preparing on entry.
        var revisions = readRevisions
        for alert in allAlerts {
            revisions[alert.pushStableKey] = alert.pushContentFingerprint
        }
        if revisions != readRevisions {
            readRevisions = revisions
            SharedDefaults.userDefaults().set(revisions, forKey: Self.readRevisionsKey)
        }
        SharedDefaults.lastAlertsOpenedAt = Date()
        refreshUnreadAlertCount()
    }

    /// Paints from device cache only — no Metrolinx round-trip (trip-detail banner).
    func hydrateFromCacheOnly() {
        guard allAlerts.isEmpty else { return }
        if let cached = ServiceAlertsStore.cachedPayload() {
            serviceAlerts = cached.serviceAlerts
            infoAlerts = cached.infoAlerts
        }
        isLoading = false
        error = nil
    }

    func loadAlerts(forceRefresh: Bool = false, allowNetwork: Bool = true) async {
        // Always prefer an on-device snapshot for instant paint.
        var paintedFromCache = false
        if let cached = ServiceAlertsStore.cachedPayload() {
            serviceAlerts = cached.serviceAlerts
            infoAlerts = cached.infoAlerts
            paintedFromCache = true

            if !allowNetwork {
                isLoading = false
                error = nil
                return
            }

            // Fresh device cache — skip the Metrolinx round-trip entirely.
            if !forceRefresh, ServiceAlertsStore.isFresh(cached) {
                isLoading = false
                error = nil
                return
            }
        }

        guard allowNetwork else {
            isLoading = false
            return
        }

        isLoading = !paintedFromCache
        error = nil
        do {
            let payload = try await ServiceAlertsStore.load(forceRefresh: forceRefresh)
            serviceAlerts = payload.serviceAlerts
            infoAlerts = payload.infoAlerts
            ServiceAlertFeedRevision.noteFeedUpdate(payload.serviceAlerts + payload.infoAlerts)
            error = nil
        } catch {
            if !paintedFromCache {
                self.error = error.localizedDescription
                serviceAlerts = []
                infoAlerts = []
            }
        }
        isLoading = false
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
    /// Live Early/Delayed from ServiceataGlance `DelaySeconds` (same source as Live Activity).
    @Published var liveStatus: DepartureStatus?
    @Published var liveStatusDetail: String?
    /// Raw glance delay used to shift corridor clocks when stop Computed is missing.
    @Published var liveDelaySeconds: Int?
    /// Glance motion — used for origin boarding detection on trip detail.
    @Published var liveAtStationCode: String?
    @Published var liveIsInMotion: Bool?
    /// Live GPS from ServiceataGlance when Metrolinx publishes it (trip detail map pin).
    @Published var liveTrainCoordinate: CLLocationCoordinate2D?
    /// Optional heading degrees from glance `Course` (0–360) for map rotation.
    @Published var liveTrainCourse: Double?
    private var mapHeading = TrainMapHeading()
    /// Full ServiceataGlance row when this trip is in service (Where's My Train card).
    @Published var liveActiveTrain: ActiveTrain?
    /// Primary adult/route fare for from → to (Metrolinx `/Fares`).
    @Published var routeFare: FareQuote?
    /// Dual adult fares (e-ticket + PRESTO) for from → to (Metrolinx `/Fares`).
    @Published var routeFareDual: RouteFareDual?
    /// Live platform from Union Station departures when originating at Union.
    @Published var liveUnionPlatform: String?
    /// GO's Exceptions feed lists this trip as cancelled.
    @Published var isTripCancelled = false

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

    /// Reloads stops, live train snapshot, and fare — used by pull-to-refresh.
    func refreshAll() async {
        async let exceptionsLoad: Void = ScheduleExceptionsStore.ensureLoaded(forceRefresh: true)
        async let stopsLoad: Void = loadTripStops()
        async let liveLoad: Void = loadLiveTrainSnapshot()
        async let fareLoad: Void = loadRouteFare()
        _ = await (exceptionsLoad, stopsLoad, liveLoad, fareLoad)
    }

    func loadTripStops() async {
        guard let tripNumber else {
            error = String(localized: "No trip number available for stop times.", comment: "Error shown when a trip is missing the trip number needed to load stop times")
            stops = []
            return
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let dayKey = formatter.string(from: serviceDate)

        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            let apiService = service
            let referenceDate = serviceDate
            let parsed = try await TripDetailScheduleCache.shared.loadFullSpine(
                day: dayKey,
                tripNumber: tripNumber
            ) {
                async let directoryLoad: Void = StopNameDirectory.loadIfNeeded(service: apiService)
                let data = try await apiService.getTripSchedule(date: dayKey, tripNumber: tripNumber)
                _ = await directoryLoad
                // Parser + StopNameDirectory read main-actor cache state, so parse on
                // the main actor (fixes Swift 6 actor-isolation error + latent race).
                return try await MainActor.run {
                    try TripDetailScheduleStopParser.parse(from: data, referenceDate: referenceDate)
                }
            }
            await ScheduleExceptionsStore.ensureLoaded()
            let sliced = sliceTimelineStops(parsed, fromCode: fromStopCode, toCode: toStopCode)
            stops = applyScheduleExceptions(to: sliced)
            if stops.isEmpty {
                error = String(localized: "No stop-by-stop data available for this trip yet.", comment: "Error shown when a trip has no detailed stop timeline yet")
            }
        } catch {
            self.error = error.localizedDescription
            stops = []
        }
    }

    private func applyScheduleExceptions(to stops: [GoViewModel.TimelineStop]) -> [GoViewModel.TimelineStop] {
        guard let tripNumber else { return stops }
        guard let exception = ScheduleExceptionsStore.exception(forTripNumber: tripNumber),
              !exception.isTripCancelled else {
            return stops
        }
        let affected = exception.nonServingStopCodes
        guard !affected.isEmpty else { return stops }

        return stops.map { stop in
            let skipped = affected.contains { LiveActivityStopProgress.passengerCodesMatch($0, stop.code) }
            return skipped ? stop.markingNotStopping(true) : stop
        }
    }

    /// ServiceataGlance: coach consist, Early/Delayed, motion, and live GPS for the route map.
    func loadLiveTrainSnapshot() async {
        // Keep the confirmed platform while the next request is in flight.
        // Clearing it here briefly reveals the scheduled fallback every poll.
        guard let tripNumber else { return }
        let needle = tripNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return }

        // A cancelled trip can keep a frozen glance row (3230 sat "at Bloor" before it was
        // due to leave Bramalea), so GO's cancellation wins over any live position.
        await ScheduleExceptionsStore.ensureLoaded()
        let cancelled = ScheduleExceptionsStore.isTripCancelled(tripNumber: needle, departure: serviceDate)
        if isTripCancelled != cancelled { isTripCancelled = cancelled }
        if cancelled {
            clearLiveTrain()
            return
        }

        do {
            let response = try await service.getActiveTrains()
            guard let match = response.activeTrains.first(where: {
                LiveActivityTripUpdater.tripNumbersMatch($0.tripNumber, needle)
            }), LiveTrainPlausibility.isUsable(match) else {
                clearLiveTrain()
                return
            }

            liveActiveTrain = match
            // Assign only on change: each @Published write re-renders trip
            // detail, including the train-length card, on every 15 s poll.
            if liveAtStationCode != match.atStationCode { liveAtStationCode = match.atStationCode }
            if liveIsInMotion != match.isInMotion { liveIsInMotion = match.isInMotion }
            if let lat = match.latitude, let lon = match.longitude,
               abs(lat) > 0.01, abs(lon) > 0.01 {
                liveTrainCoordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                liveTrainCourse = mapHeading.update(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                                    course: match.course, isInMotion: match.isInMotion)
            } else {
                liveTrainCoordinate = nil
                liveTrainCourse = nil
            }

            if let cars = TrainConsistArt.parseCars(match.cars) {
                if coachCount != cars { coachCount = cars }
                let assetName = TrainConsistArt.assetName(for: cars)
                if coachAssetName != assetName { coachAssetName = assetName }
            } else {
                coachCount = nil
                coachAssetName = nil
            }

            applyLiveDelay(match.delaySeconds)
            reconcileLiveStatusWithBoarding()

            if fromStopCode == "UN" || stops.first?.code == "UN" {
                if let unionResponse = try? await service.getUnionDepartures() {
                    let platforms = GoViewModel.extractUnionPlatforms(from: unionResponse)
                    let key = LiveActivityTripUpdater.normalizeTripNumber(needle).uppercased()
                    if let platform = platforms[key] {
                        liveUnionPlatform = platform
                    }
                }
            }
        } catch {
            #if DEBUG
            print("[TripDetailViewModel] live train snapshot failed: \(error.localizedDescription)")
            #endif
            clearLiveTrain()
        }
    }

    private func clearLiveTrain() {
        coachCount = nil
        coachAssetName = nil
        liveStatus = nil
        liveStatusDetail = nil
        liveDelaySeconds = nil
        liveAtStationCode = nil
        liveIsInMotion = nil
        liveTrainCoordinate = nil
        liveTrainCourse = nil
        liveActiveTrain = nil
    }

    /// Live status for UI — boarding at origin wins over glance delay seconds.
    func resolvedLiveStatus(fromCode: String, fallbackDepart: Date, now: Date = Date()) -> DepartureStatus? {
        if isBoardingAtOrigin(fromCode: fromCode, fallbackDepart: fallbackDepart, now: now) {
            return .boarding
        }
        return liveStatus
    }

    /// True when glance shows the train stopped at the corridor origin before leave.
    func isBoardingAtOrigin(fromCode: String, fallbackDepart: Date, now: Date = Date()) -> Bool {
        let hasLeft = hasLeftOriginCorridor(fallbackDepart: fallbackDepart, now: now)
        return OriginBoardingState.isBoardingAtOrigin(
            fromCode: fromCode,
            atStationCode: liveAtStationCode,
            isInMotion: liveIsInMotion,
            hasLeftOrigin: hasLeft,
            statusLabel: liveStatus?.label
        )
    }

    private func hasLeftOriginCorridor(fallbackDepart: Date, now: Date) -> Bool {
        _ = (fallbackDepart, now)
        if let first = stops.first, first.isPassed { return true }
        return false
    }

    private func reconcileLiveStatusWithBoarding() {
        guard let fromCode = fromStopCode?.trimmingCharacters(in: .whitespacesAndNewlines),
              !fromCode.isEmpty else { return }
        let fallbackDepart = stops.first?.scheduledTime ?? serviceDate
        if isBoardingAtOrigin(fromCode: fromCode, fallbackDepart: fallbackDepart) {
            liveStatus = .boarding
            liveStatusDetail = nil
            if (liveDelaySeconds ?? 0) <= 0 {
                liveDelaySeconds = nil
            }
        }
    }

    /// Matches Live Activity threshold: ≥60s late before surfacing a delay chip.
    /// Negative delay from ServiceataGlance indicates equipment staging or boarding at origin early;
    /// passenger trains do not depart early, so negative delay must not alter timetable schedules.
    private func applyLiveDelay(_ delaySeconds: Int?) {
        guard let delaySeconds, delaySeconds >= 60 else {
            liveDelaySeconds = nil
            liveStatus = nil
            liveStatusDetail = nil
            return
        }
        liveDelaySeconds = delaySeconds
        let minutes = max(1, Int((Double(delaySeconds) / 60.0).rounded()))
        liveStatus = .delayed
        liveStatusDetail = "+\(minutes) min"
    }

    /// Timetable origin/destination from the stop spine (for Live Activity seeding).
    /// Prefers official Schedule/Trip timetable; falls back to the board card clocks the user tapped.
    func scheduledCorridorDates(fallbackDepart: Date, fallbackArrive: Date) -> (depart: Date, arrive: Date) {
        let spineDepart = stops.first?.scheduledTime
        let spineArrive = stops.last?.scheduledTime
        let depart = spineDepart.map { TransitDateParser.snapToTripDay($0, anchor: fallbackDepart) } ?? fallbackDepart
        let arrive = spineArrive.map { TransitDateParser.snapToTripDay($0, anchor: depart, isArrival: true) } ?? fallbackArrive
        return (depart, arrive)
    }

    /// Live Departs/Arrives for the header — schedule + glance delay when significant.
    /// Avoids painting the invented NextService arrival when the spine already has KI at 11:26.
    func displayedCorridorDates(fallbackDepart: Date, fallbackArrive: Date) -> (depart: Date, arrive: Date) {
        let scheduled = scheduledCorridorDates(fallbackDepart: fallbackDepart, fallbackArrive: fallbackArrive)
        let delay = liveDelaySeconds

        let depart: Date = {
            // Positive glance delay pushes departure back; negative delay (train equipment
            // arriving at platform early) cannot advance an origin passenger departure ahead of timetable.
            if let delay, delay >= 60 {
                return scheduled.depart.addingTimeInterval(TimeInterval(delay))
            }
            if let actual = stops.first?.actualTime { return actual }
            return stops.first?.time ?? scheduled.depart
        }()

        let arrive: Date = {
            // Significant positive delay shifts expected arrival. Early equipment arrival / boarding
            // at origin platform must NEVER shift destination arrival earlier than timetable.
            if let delay, delay >= 60 {
                return scheduled.arrive.addingTimeInterval(TimeInterval(delay))
            }
            if let actual = stops.last?.actualTime { return actual }
            // Prefer schedule spine over board fallback (board may still invent arrival).
            return stops.last?.scheduledTime ?? stops.last?.time ?? fallbackArrive
        }()

        return (TransitDateParser.snapToTripDay(depart, anchor: scheduled.depart),
                TransitDateParser.snapToTripDay(arrive, anchor: scheduled.depart, isArrival: true))
    }

    func displayedDurationLabel(fallbackDepart: Date, fallbackArrive: Date, fallbackDuration: String) -> String {
        let clocks = displayedCorridorDates(fallbackDepart: fallbackDepart, fallbackArrive: fallbackArrive)
        let minutes = max(1, Int(round(clocks.arrive.timeIntervalSince(clocks.depart) / 60)))
        if stops.isEmpty, liveDelaySeconds == nil {
            return fallbackDuration
        }
        return AppTheme.durationLabel(minutes: minutes)
    }

    /// Loads the primary fare for this origin → destination pair.
    func loadRouteFare() async {
        guard let fromStopCode, let toStopCode,
              !fromStopCode.isEmpty, !toStopCode.isEmpty else {
            routeFare = nil
            return
        }

        let fareFrom = Self.normalizedFareStopCode(fromStopCode)
        let fareTo = Self.normalizedFareStopCode(toStopCode)

        // Static within a session — skip the network on reopen.
        if let cached = await TripDetailFareCache.shared.cached(from: fareFrom, to: fareTo) {
            routeFare = cached.fare
            routeFareDual = cached.dual
            return
        }

        do {
            // Fares API uses schedule codes (BR/BE/WE), not app display codes (BP/BR2/WN).
            let response = try await service.getFares(from: fareFrom, to: fareTo)
            routeFare = response.primaryFare
            routeFareDual = response.adultDualFare
            await TripDetailFareCache.shared.store(from: fareFrom, to: fareTo, fare: response.primaryFare, dual: response.adultDualFare)
        } catch {
            #if DEBUG
            print("[TripDetailViewModel] fare fetch failed: \(error.localizedDescription)")
            #endif
            routeFare = nil
            routeFareDual = nil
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

        return normalizeTripScheduleDays(mapped)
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

/// Union board disclaimer with optional bold segments (service dates).
struct UnionBoardBanner: Equatable {
    struct Segment: Equatable {
        let text: String
        let emphasized: Bool
    }

    let segments: [Segment]

    static func plain(_ text: String) -> UnionBoardBanner {
        UnionBoardBanner(segments: [Segment(text: text, emphasized: false)])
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
            case .all: return String(localized: "All", comment: "Union board filter: show all departures")
            case .train: return String(localized: "Train", comment: "Union board filter: show train departures only")
            }
        }
    }

    /// What the Union tab is showing. Trains is the rail departure board.
    /// Buses is the Union Station Bus Terminal board.
    enum BoardMode: String, CaseIterable, Identifiable {
        case trains
        case buses

        var id: String { rawValue }

        var title: String {
            switch self {
            case .trains: return String(localized: "Trains")
            case .buses: return String(localized: "Buses")
            }
        }
    }

    /// Union board can show trains leaving Union (departures) or arriving into Union (arrivals).
    /// The tab no longer offers this switch. The arrivals sweep stays available and unused.
    enum BoardDirection: String, CaseIterable, Identifiable {
        case departures
        case arrivals

        var id: String { rawValue }

        var title: String {
            switch self {
            case .departures: return String(localized: "Departures", comment: "Union board direction: trains leaving Union Station")
            case .arrivals: return String(localized: "Arrivals", comment: "Union board direction: trains arriving into Union Station")
            }
        }
    }

    @Published var departures: [Departure] = []
    @Published var trips: [GoViewModel.GoTrip] = []
    @Published var destinationStations: [String: GOStation] = [:]
    /// Origin station per trip id — populated on the arrivals board (mirror of `destinationStations`).
    @Published var originStations: [String: GOStation] = [:]
    @Published var isLoading = false
    @Published var error: String?
    @Published var isShowingCachedData = false
    @Published var filter: Filter = .all
    @Published var lastUpdated: Date?

    /// Service day the board is showing (start of day). Defaults to today.
    @Published var selectedServiceDate: Date = Calendar.current.startOfDay(for: Date())
    /// Departures (leaving Union) vs arrivals (into Union).
    /// The Union tab stays on departures. Arrivals loading is not started from the tab.
    @Published var boardDirection: BoardDirection = .departures
    /// Trains (rail departures) or Buses (Union Station Bus Terminal). Opens on trains.
    @Published var boardMode: BoardMode = .trains
    /// Live upcoming buses for stop 02300. Kept separate so a bus failure cannot clear the train board.
    @Published var busDepartures: [UnionBusDeparture] = []
    /// Replaced in tests so the bus board never hits the network.
    var loadUnionBuses: @MainActor () async throws -> [UnionBusDeparture] = {
        try await UnionBusDeparturesClient().load()
    }
    /// Adds the GTFS stop spine. Tests replace this so the board never downloads the timetable.
    var attachBusTimetable: @MainActor ([UnionBusDeparture]) async -> [UnionBusDeparture] = { rows in
        await UnionBusDeparture.attachingTimetable(to: rows)
    }
    /// Short rider-facing message explaining a preview / non-today / arrivals board.
    @Published var boardNotice: UnionBoardBanner?
    /// True when today's live board is exhausted and we're previewing the next service day.
    @Published var isPreviewingNextService = false

    private let service: GOTransitService
    private let settings: AppSettings
    private var refreshTimer: Timer?
    /// Guards against overlapping board loads when date/direction changes mid-flight.
    private var boardRequestID = UUID()
    /// In-memory cache of swept schedule boards, keyed by "startOfDay|direction".
    private var scheduleBoardCache: [String: BoardCacheEntry] = [:]
    private static let scheduleBoardCacheTTL: TimeInterval = 10 * 60
    private var platformPatterns: [String: PlatformPattern] = [:]
    /// 30-day Union platform history ("· Scheduled" fallback); loaded off the critical path.
    private(set) var unionPlatformHistory: UnionPlatformHistory?

    private struct BoardCacheEntry {
        let trips: [GoViewModel.GoTrip]
        let endpoints: [String: GOStation]
        let fetchedAt: Date
    }

    /// The live Union departures feed only exists for *today's* outbound board.
    var isLiveDeparturesPath: Bool {
        boardDirection == .departures
            && Calendar.current.isDateInToday(selectedServiceDate)
    }

    var isViewingToday: Bool {
        Calendar.current.isDateInToday(selectedServiceDate)
    }

    init(service: GOTransitService? = nil, settings: AppSettings? = nil) {
        self.service = service ?? .shared
        self.settings = settings ?? .shared
        self.platformPatterns = PlatformPatternsStore.loadPatterns()
    }

    /// Set loading state before the first request so the tab can display its
    /// skeleton in the same frame as the selection transition.
    func prepareInitialLoad() {
        guard trips.isEmpty, departures.isEmpty else { return }
        isLoading = true
        error = nil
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

    /// How far ahead a rolled-forward post-midnight Union trip may land. The live board only
    /// lists the next few hours, so anything further out is a stale leftover, not the quirk.
    static let unionRolloverMaxLead: TimeInterval = 4 * 3600

    static func activeTrainTrips(from response: UnionDeparturesResponse) -> [GoViewModel.GoTrip] {
        (response.allDepartures?.trip ?? [])
            .compactMap { mapUnionTrip($0)?.trip }
            .filter { $0.mode == .train }
    }

    /// `holdsLoadingWhenQuiet`: `loadBoard` falls back to the full-day schedule when nothing
    /// leaves soon, so keep the skeleton up instead of flashing "No Union departures".
    func loadDepartures(requestID: UUID? = nil, forceRefresh: Bool = false, holdsLoadingWhenQuiet: Bool = false) async {
        let currentRequestID = requestID ?? boardRequestID
        func finishLoading() {
            if !holdsLoadingWhenQuiet || error != nil || hasSoonUnionDeparture(now: Date()) {
                isLoading = false
            }
        }
        let cachedPayload = forceRefresh ? nil : TransitDataCache.loadUnion()
        var paintedFromCache = false
        // First paint only — avoid resetting lastUpdated on every live poll.
        if !forceRefresh, trips.isEmpty, departures.isEmpty, let cached = cachedPayload, isLiveDeparturesPath {
            applyUnionCache(cached)
            paintedFromCache = true
        }

        isLoading = trips.isEmpty && departures.isEmpty
        error = nil
        isShowingCachedData = false

        do {
            async let unionDeparturesTask = service.getUnionDepartures()
            async let nextServicePlatformsTask = fetchNextServicePlatforms()

            let response = try await unionDeparturesTask
            let platforms = await nextServicePlatformsTask
            guard boardRequestID == currentRequestID, isLiveDeparturesPath else { return }
            platformPatterns = PlatformPatternsStore.loadPatterns()
            let unionTrips = response.allDepartures?.trip ?? []
            let rawMapped = unionTrips
                .compactMap { Self.mapUnionTrip($0) }
                .sorted { $0.trip.departDate < $1.trip.departDate }
                .filter { $0.trip.mode == .train }
            let mappedWithNextService = Self.applyNextServicePlatforms(platforms, to: rawMapped)
            let mapped = Self.enrichWithScheduledPlatforms(
                mappedWithNextService,
                patterns: platformPatterns,
                savedTrips: TrainTrackingManager.shared.savedTrips,
                activeTrackingPayload: TrainTrackingManager.shared.activeTrackingPayload,
                history: unionPlatformHistory
            )

            // Paint the live board immediately; schedule enrichment can finish in the background.
            // Keep already-resolved termini so cards don't flash UNION-#### placeholders.
            applyUnionEntries(mapped, preserveResolvedDestinations: true)
            finishLoading()
            isShowingCachedData = false
            error = nil

            let enriched = await enrichTripsWithSchedule(mapped)
            let enrichedWithScheduled = Self.enrichWithScheduledPlatforms(
                enriched,
                patterns: platformPatterns,
                savedTrips: TrainTrackingManager.shared.savedTrips,
                activeTrackingPayload: TrainTrackingManager.shared.activeTrackingPayload,
                history: unionPlatformHistory
            )
            guard boardRequestID == currentRequestID, isLiveDeparturesPath else { return }
            applyUnionEntries(enrichedWithScheduled, preserveResolvedDestinations: false)

            for item in enrichedWithScheduled {
                if let platform = item.trip.platform {
                    recordUnionObservedPlatform(
                        platform,
                        tripNumber: item.trip.tripNumber,
                        lineCode: item.trip.lineCode,
                        departDate: item.trip.departDate,
                        destinationCode: item.destination.stopCode
                    )
                }
            }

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
            guard boardRequestID == currentRequestID, isLiveDeparturesPath else { return }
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

        guard boardRequestID == currentRequestID, isLiveDeparturesPath else { return }
        finishLoading()
    }

    private func fetchNextServicePlatforms() async -> [String: String] {
        do {
            let response = try await service.getNextService(stopCode: "UN")
            return Self.extractNextServicePlatforms(from: response)
        } catch {
            return [:]
        }
    }

    static func extractNextServicePlatforms(from response: NextServiceResponse) -> [String: String] {
        var platforms: [String: String] = [:]
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = "HH:mm"

        for line in response.nextService?.lines ?? [] {
            let lineCode = normalizedLineCodeStatic(line.lineCode)
            for trip in line.extractedTrips {
                guard let platform = trip.resolvedPlatform, !platform.isEmpty, platform != "-" else { continue }
                if let tripNumber = trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !tripNumber.isEmpty {
                    platforms[tripNumber] = platform
                    if let intVal = Int(tripNumber) {
                        platforms[String(intVal)] = platform
                    }
                }
                if let departDate = trip.departureDate {
                    let timeKey = "\(lineCode)|\(timeFormatter.string(from: departDate))"
                    if platforms[timeKey] == nil {
                        platforms[timeKey] = platform
                    }
                }
            }
        }
        return platforms
    }

    static func applyNextServicePlatforms(
        _ platforms: [String: String],
        to entries: [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)]
    ) -> [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)] {
        guard !platforms.isEmpty else { return entries }

        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = "HH:mm"

        return entries.map { entry in
            if let existing = entry.trip.platform, !existing.isEmpty, existing != "-" {
                return entry
            }

            var matchedPlatform: String?
            if let tripNumber = entry.trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !tripNumber.isEmpty {
                if let platform = platforms[tripNumber] {
                    matchedPlatform = platform
                } else if let intVal = Int(tripNumber), let platform = platforms[String(intVal)] {
                    matchedPlatform = platform
                }
            }

            if matchedPlatform == nil, let lineCode = entry.trip.lineCode {
                let normalizedLine = normalizedLineCodeStatic(lineCode)
                let timeKey = "\(normalizedLine)|\(timeFormatter.string(from: entry.trip.departDate))"
                matchedPlatform = platforms[timeKey]
            }

            guard let matchedPlatform else { return entry }

            let updatedTrip = entry.trip.withLivePlatform(matchedPlatform)
            return (source: entry.source, trip: updatedTrip, destination: entry.destination)
        }
    }

    static func enrichWithScheduledPlatforms(
        _ entries: [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)],
        patterns: [String: PlatformPattern],
        savedTrips: [TripReminderPayload] = [],
        activeTrackingPayload: TripReminderPayload? = nil,
        history: UnionPlatformHistory? = nil
    ) -> [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)] {
        guard !entries.isEmpty else { return entries }

        return entries.map { entry in
            guard entry.trip.platform == nil else { return entry }

            // 1. Check active tracking payload
            if let active = activeTrackingPayload,
               (active.tripNumber != nil && active.tripNumber == entry.trip.tripNumber) ||
               (abs(active.departureDate.timeIntervalSince(entry.trip.departDate)) < 120 && active.fromCode == "UN"),
               let activePlatform = active.platformText,
               let number = ShellTripFactory.platformNumber(from: activePlatform) {
                let updated = entry.trip.withLikelyPlatform(PlatformCertainty.keepingGuess(number, from: activePlatform))
                return (source: entry.source, trip: updated, destination: entry.destination)
            }

            // 2. Check saved trips in My Trips
            if let saved = savedTrips.first(where: {
                ($0.tripNumber != nil && $0.tripNumber == entry.trip.tripNumber) ||
                (abs($0.departureDate.timeIntervalSince(entry.trip.departDate)) < 120 && $0.fromCode == "UN")
            }),
               let savedPlatform = saved.platformText,
               let number = ShellTripFactory.platformNumber(from: savedPlatform) {
                let updated = entry.trip.withLikelyPlatform(PlatformCertainty.keepingGuess(number, from: savedPlatform))
                return (source: entry.source, trip: updated, destination: entry.destination)
            }

            // 3. 30-day Union platform history (many more nights than one device sees)
            if let history, let pred = history.prediction(
                tripNumber: entry.trip.tripNumber,
                lineCode: entry.trip.lineCode,
                departDate: entry.trip.departDate
            ) {
                let updated = entry.trip.withLikelyPlatform(
                    pred.platform,
                    confidence: pred.share,
                    sampleSize: pred.total
                )
                return (source: entry.source, trip: updated, destination: entry.destination)
            }

            // 4. Check historical learned patterns
            if let pred = PlatformPatternsStore.prediction(
                from: patterns,
                fromStop: "UN",
                toStop: entry.destination.stopCode,
                tripNumber: entry.trip.tripNumber,
                lineCode: entry.trip.lineCode,
                departDate: entry.trip.departDate
            ) {
                let updated = entry.trip.withLikelyPlatform(
                    pred.platform,
                    confidence: pred.confidence,
                    sampleSize: pred.sampleSize
                )
                return (source: entry.source, trip: updated, destination: entry.destination)
            }

            return entry
        }
    }

    private func recordUnionObservedPlatform(
        _ platform: String,
        tripNumber: String?,
        lineCode: String?,
        departDate: Date,
        destinationCode: String?
    ) {
        guard let normalized = ShellTripFactory.platformNumber(from: platform) else { return }
        let routeKey = PlatformPatternsStore.platformPatternKey(
            fromStop: "UN",
            toStop: destinationCode,
            tripNumber: tripNumber,
            lineCode: lineCode,
            departDate: departDate
        )
        PlatformPatternsStore.updatePattern(in: &platformPatterns, key: routeKey, platform: normalized)
        let genericKey = PlatformPatternsStore.platformPatternKey(
            fromStop: "UN",
            toStop: nil,
            tripNumber: tripNumber,
            lineCode: lineCode,
            departDate: departDate
        )
        PlatformPatternsStore.updatePattern(in: &platformPatterns, key: genericKey, platform: normalized)
        PlatformPatternsStore.trimIfNeeded(patterns: &platformPatterns)
        PlatformPatternsStore.savePatterns(platformPatterns)
    }

    // MARK: - Board loading (date / direction / always-on)

    /// Primary entry point for the V2 Union board. Chooses the live feed for today's
    /// departures, otherwise sweeps the Journey schedule, and always leaves the list
    /// populated (previews the next service day when today's board is exhausted).
    func loadBoard(forceRefresh: Bool = false) async {
        let requestID = UUID()
        boardRequestID = requestID
        Task { await refreshPlatformHistory() }

        if isLiveDeparturesPath {
            await loadDepartures(requestID: requestID, forceRefresh: forceRefresh, holdsLoadingWhenQuiet: true)
            guard boardRequestID == requestID, isLiveDeparturesPath else { return }

            let now = Date()
            if hasSoonUnionDeparture(now: now) {
                boardNotice = nil
                isPreviewingNextService = false
                originStations = [:]
            } else {
                // Overnight / between trains: live Union feed is empty — use the same
                // full-day Journey sweep as a picked future date (not a sparse preview).
                await loadScheduleBoard(requestID: requestID, forceRefresh: forceRefresh)
                guard boardRequestID == requestID, isLiveDeparturesPath else { return }
                if boardDirection == .departures {
                    isPreviewingNextService = !trips.isEmpty
                    boardNotice = todayQuietPeriodDeparturesNotice(now: now)
                }
            }
        } else {
            await loadScheduleBoard(requestID: requestID, forceRefresh: forceRefresh)
        }
    }

    /// Change the service day and reload (start-of-day normalized).
    func refreshAfterResume(previouslyActiveAt: Date, now: Date = Date()) async {
        stopLiveRefresh()
        boardRequestID = UUID()
        selectedServiceDate = ScheduleResumePolicy.serviceDate(selected: selectedServiceDate,
            previouslyActiveAt: previouslyActiveAt, now: now)
        if boardMode == .buses {
            await loadBusBoard(forceRefresh: true)
            if settings.autoRefreshDepartures { scheduleBusRefresh() }
            return
        }
        resetBoardState()
        await loadBoard(forceRefresh: true)
        if settings.autoRefreshDepartures { startLiveRefresh() }
    }

    func updateServiceDate(_ date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        guard !Calendar.current.isDate(day, inSameDayAs: selectedServiceDate) else { return }
        selectedServiceDate = day
        resetBoardState()
        Task { await reloadBoardForContextChange() }
    }

    /// Switch the Union tab between train departures and the bus terminal board.
    /// Does not change the selected train service day, and does not start an arrivals load.
    func updateBoardMode(_ mode: BoardMode) async {
        guard mode != boardMode else { return }
        boardMode = mode
        error = nil
        boardNotice = nil
        stopLiveRefresh()
        if mode == .buses {
            if busDepartures.isEmpty { isLoading = true }
            await loadBusBoard(forceRefresh: false)
            if settings.autoRefreshDepartures { scheduleBusRefresh() }
        } else {
            if trips.isEmpty { isLoading = true }
            await loadBoard(forceRefresh: false)
            if settings.autoRefreshDepartures { startLiveRefresh() }
        }
    }

    /// Upcoming Union Station Bus Terminal departures. A failed refresh keeps the last rows.
    func loadBusBoard(forceRefresh: Bool = false) async {
        _ = forceRefresh
        let requestID = UUID()
        boardRequestID = requestID
        let hadRows = !busDepartures.isEmpty
        if !hadRows {
            isLoading = true
            error = nil
        }
        do {
            let rows = try await loadUnionBuses()
            let patterned = await attachBusTimetable(rows)
            guard boardRequestID == requestID, boardMode == .buses else { return }
            busDepartures = patterned
            error = nil
            isLoading = false
            lastUpdated = Date()
        } catch {
            guard boardRequestID == requestID, boardMode == .buses else { return }
            isLoading = false
            if busDepartures.isEmpty {
                self.error = error.localizedDescription
            }
        }
    }

    func startBusRefresh() {
        scheduleBusRefresh()
    }

    /// Distinct route numbers on the loaded bus board, for the all-routes menu.
    /// `21A` is offered as `21`, matching `BusRouteFilterMenu.matches`.
    static func busRouteChoices(from rows: [UnionBusDeparture]) -> [String] {
        var seen = Set<String>()
        var codes: [String] = []
        for row in rows {
            let digits = String(row.lineCode.prefix { $0.isNumber })
            let code = digits.isEmpty ? row.lineCode : digits
            if seen.insert(code).inserted { codes.append(code) }
        }
        return codes.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Switch between departures (leaving Union) and arrivals (into Union).
    /// The Union tab does not call this. The arrivals sweep remains for a future use.
    func updateDirection(_ direction: BoardDirection) {
        guard direction != boardDirection else { return }
        boardDirection = direction
        resetBoardState()
        Task { await reloadBoardForContextChange() }
    }

    private func resetBoardState() {
        trips = []
        departures = []
        destinationStations = [:]
        originStations = [:]
        isPreviewingNextService = false
        boardNotice = nil
    }

    private func reloadBoardForContextChange() async {
        isLoading = true
        await loadBoard(forceRefresh: false)
        // Keep the live poll running only where a live feed exists.
        if isLiveDeparturesPath, settings.autoRefreshDepartures {
            scheduleNextRefresh()
        } else {
            stopLiveRefresh()
        }
    }

    /// Row endpoints for the current direction: departures leave Union, arrivals arrive at Union.
    func rowEndpoints(for trip: GoViewModel.GoTrip) -> (from: GOStation, to: GOStation) {
        switch boardDirection {
        case .departures:
            return (from: .union, to: destinationStation(for: trip))
        case .arrivals:
            let origin = originStations[trip.id]
                ?? trip.tripNumber.flatMap { originStations[$0] }
                ?? trip.timelineStops?.first.flatMap { GOStation.station(forStopCode: $0.code) }
                ?? Self.lineTerminus(for: trip.lineCode)
                ?? GOStation.stations(forLine: trip.lineCode ?? "").first(where: { $0.stopCode != GOStation.union.stopCode })
                ?? GOStation.union
            return (from: origin, to: .union)
        }
    }

    /// Sort key for the active direction (depart time vs arrival time).
    func boardSortDate(for trip: GoViewModel.GoTrip) -> Date {
        boardDirection == .departures ? trip.departDate : trip.arrivalDate
    }

    /// A train the rider can still catch at Union (boarding or not yet departed).
    /// Differs from `GoTripList.isActiveTrip`, which keeps recently departed rows visible.
    func isSoonUnionDeparture(_ trip: GoViewModel.GoTrip, now: Date = Date()) -> Bool {
        guard trip.mode == .train, trip.status != .cancelled else { return false }
        if trip.status == .boarding { return true }
        return trip.departDate > now
    }

    func shouldShowOnLiveDeparturesBoard(_ trip: GoViewModel.GoTrip, now: Date) -> Bool {
        guard GoTripList.isActiveTrip(trip, now: now) else { return false }
        return isSoonUnionDeparture(trip, now: now)
    }

    /// The live Union feed only lists the next train or two overnight (e.g. just the
    /// 6:05 at 2am), so it counts as "live" only when a train leaves within this window.
    /// Otherwise the board shows the full-day schedule.
    static let liveBoardSoonWindow: TimeInterval = 60 * 60

    private func hasSoonUnionDeparture(now: Date) -> Bool {
        trips.contains {
            isSoonUnionDeparture($0, now: now)
                && ($0.status == .boarding || $0.departDate.timeIntervalSince(now) <= Self.liveBoardSoonWindow)
        }
    }

    // MARK: - Schedule sweep with progressive window loading

    /// Full-day board for a non-live context (future/past day, or arrivals).
    /// Loads the most relevant time window first for instant rendering, then
    /// progressively streams in remaining windows in the background.
    private func loadScheduleBoard(requestID: UUID, forceRefresh: Bool) async {
        isLoading = trips.isEmpty
        error = nil
        isShowingCachedData = false

        let calendar = Calendar.current
        let day = calendar.startOfDay(for: selectedServiceDate)
        let cacheKey = "\(Int(day.timeIntervalSince1970))|\(boardDirection.rawValue)"

        if !forceRefresh,
           let cached = scheduleBoardCache[cacheKey],
           Date().timeIntervalSince(cached.fetchedAt) < Self.scheduleBoardCacheTTL {
            applySweptResult(cached.trips, endpoints: cached.endpoints, day: day, requestID: requestID)
            return
        }

        // Line schedules list every trip that serves Union with its real terminus.
        let lineSwept = await sweepScheduleLines(direction: boardDirection, day: day)
        guard boardRequestID == requestID else { return }
        if !lineSwept.trips.isEmpty {
            applySweptResult(lineSwept.trips, endpoints: lineSwept.endpoints, day: day, requestID: requestID)
            scheduleBoardCache[cacheKey] = BoardCacheEntry(
                trips: lineSwept.trips,
                endpoints: lineSwept.endpoints,
                fetchedAt: Date()
            )
            isLoading = false
            return
        }

        // Fallback: per-terminus Journey sweep (if the Line endpoint is unavailable).
        let now = Date()
        let isToday = calendar.isDateInToday(day)
        let windows = orderedWindowStarts(for: day, isToday: isToday, calendar: calendar, now: now)
        let termini = lineTermini()

        var accumulatedTrips: [GoViewModel.GoTrip] = []
        var accumulatedEndpoints: [String: GOStation] = [:]
        var seenKeys = Set<String>()

        for window in windows {
            guard boardRequestID == requestID else { return }
            let swept = await sweepJourneyWindow(direction: boardDirection, windowStart: window, lineTermini: termini)
            guard boardRequestID == requestID else { return }

            var hasNewTrips = false
            for trip in swept.trips {
                let refDate = boardSortDate(for: trip)
                let bucket = Int(refDate.timeIntervalSince1970 / 60)
                let key = "\(trip.tripNumber ?? "-")|\(trip.lineCode ?? "-")|\(bucket)"
                if seenKeys.insert(key).inserted {
                    accumulatedTrips.append(trip)
                    hasNewTrips = true
                }
            }
            for (k, v) in swept.endpoints {
                accumulatedEndpoints[k] = v
            }

            if hasNewTrips {
                applySweptResult(accumulatedTrips, endpoints: accumulatedEndpoints, day: day, requestID: requestID)
            }
        }

        guard boardRequestID == requestID else { return }
        scheduleBoardCache[cacheKey] = BoardCacheEntry(
            trips: accumulatedTrips,
            endpoints: accumulatedEndpoints,
            fetchedAt: Date()
        )
        isLoading = false
    }

    private func applySweptResult(
        _ allTrips: [GoViewModel.GoTrip],
        endpoints: [String: GOStation],
        day: Date,
        requestID: UUID
    ) {
        guard boardRequestID == requestID else { return }
        let calendar = Calendar.current
        let now = Date()
        let isToday = calendar.isDateInToday(day)

        let sorted = allTrips
            .filter { calendar.isDate(boardSortDate(for: $0), inSameDayAs: day) }
            .filter { trip in
                guard isToday else { return true }
                return boardSortDate(for: trip) > now.addingTimeInterval(-15 * 60)
            }
            .sorted { boardSortDate(for: $0) < boardSortDate(for: $1) }

        trips = sorted
        departures = []
        if boardDirection == .arrivals {
            originStations = endpoints
            destinationStations = [:]
        } else {
            destinationStations = endpoints
            originStations = [:]
        }
        isPreviewingNextService = false
        boardNotice = scheduleBoardNotice(day: day, direction: boardDirection, isEmpty: sorted.isEmpty)
        lastUpdated = Date()
        isLoading = false
        if !availableFilters.contains(filter) { filter = .all }
        applyPlatformHistoryToBoard()
    }

    /// Fetches the 30-day Union history (service caches it 30 min) and fills any rows
    /// still missing a platform guess, e.g. on the first paint before it arrived.
    private func refreshPlatformHistory() async {
        guard let snapshot = await StationPerformanceService.shared.history(forStationCode: GOStation.union.stopCode),
              snapshot.available else { return }
        unionPlatformHistory = UnionPlatformHistory(snapshot: snapshot)
        applyPlatformHistoryToBoard()
    }

    /// Departures only: the history describes trains leaving Union. Never touches a row
    /// that already has a live platform or another guess.
    private func applyPlatformHistoryToBoard() {
        guard boardDirection == .departures, let history = unionPlatformHistory else { return }
        var changed = false
        let updated = trips.map { trip -> GoViewModel.GoTrip in
            guard trip.mode == .train, trip.platform == nil, trip.likelyPlatform == nil,
                  let pred = history.prediction(tripNumber: trip.tripNumber, lineCode: trip.lineCode,
                                                departDate: trip.departDate) else { return trip }
            changed = true
            return trip.withLikelyPlatform(pred.platform, confidence: pred.share, sampleSize: pred.total)
        }
        if changed { trips = updated }
    }

    private func orderedWindowStarts(for day: Date, isToday: Bool, calendar: Calendar, now: Date) -> [Date] {
        let allStarts: [Date] = stride(from: 0, through: 23, by: 3).compactMap {
            calendar.date(byAdding: .hour, value: $0, to: day)
        }
        guard isToday else {
            return allStarts.sorted { a, b in
                let hourA = calendar.component(.hour, from: a)
                let hourB = calendar.component(.hour, from: b)
                let prioA = hourA >= 6 ? hourA : hourA + 24
                let prioB = hourB >= 6 ? hourB : hourB + 24
                return prioA < prioB
            }
        }
        let cutoff = now.addingTimeInterval(-3 * 3600)
        let relevant = allStarts.filter { window in
            let windowEnd = window.addingTimeInterval(3 * 3600)
            return windowEnd >= cutoff
        }
        return relevant.sorted { a, b in
            let diffA = abs(a.timeIntervalSince(now))
            let diffB = abs(b.timeIntervalSince(now))
            let aIsPast = a.addingTimeInterval(3 * 3600) < now
            let bIsPast = b.addingTimeInterval(3 * 3600) < now
            if aIsPast != bIsPast {
                return !aIsPast
            }
            return diffA < diffB
        }
    }

    private func sweepJourneyWindow(
        direction: BoardDirection,
        windowStart: Date,
        lineTermini: [(line: GOLine, terminus: GOStation)]
    ) async -> BoardSweepResult {
        let unionCode = normalizedScheduleStopCode(GOStation.union.stopCode)
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_CA_POSIX")
        dateFormatter.dateFormat = "yyyyMMdd"
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = "HHmm"

        let dateString = dateFormatter.string(from: windowStart)
        let timeString = timeFormatter.string(from: windowStart)
        let journeyService = service

        let payloads: [Data?] = await withTaskGroup(of: (Int, Data?).self) { group in
            for (index, entry) in lineTermini.enumerated() {
                let terminusCode = normalizedScheduleStopCode(entry.terminus.stopCode)
                let fromStop = direction == .departures ? unionCode : terminusCode
                let toStop = direction == .departures ? terminusCode : unionCode
                group.addTask {
                    let data = try? await journeyService.getJourney(
                        date: dateString,
                        fromStop: fromStop,
                        toStop: toStop,
                        startTime: timeString,
                        maxJourney: 5
                    )
                    return (index, data)
                }
            }
            var out = [Data?](repeating: nil, count: lineTermini.count)
            for await (index, data) in group { out[index] = data }
            return out
        }

        var trips: [GoViewModel.GoTrip] = []
        var endpoints: [String: GOStation] = [:]
        for (index, data) in payloads.enumerated() {
            guard let data,
                  let response = try? JSONDecoder().decode(ScheduleJourneyResponse.self, from: data) else {
                continue
            }
            let entry = lineTermini[index]
            for service in response.schJourneys?.flatMap({ $0.services ?? [] }) ?? [] {
                guard let (trip, endpoint) = boardTrip(
                    from: service,
                    direction: direction,
                    terminus: entry.terminus,
                    line: entry.line
                ) else { continue }

                trips.append(trip)
                endpoints[trip.id] = endpoint
                if let num = trip.tripNumber {
                    endpoints[num] = endpoint
                }
            }
        }
        return BoardSweepResult(trips: trips, endpoints: endpoints)
    }

    /// Full-day Union board from `/Schedule/Line/{Date}/{Line}/{Direction}`: every scheduled
    /// trip on every line that serves Union, with its real terminus and full stop pattern.
    ///
    /// Preferred over the per-terminus Journey sweep, which only asked for trips to each
    /// line's *farthest* station — so short-turns (e.g. weekend Lakeshore West trains ending
    /// at Aldershot or West Harbour) never appeared, and multi-leg bus journeys leaked in.
    private func sweepScheduleLines(direction: BoardDirection, day: Date) async -> BoardSweepResult {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_CA_POSIX")
        dateFormatter.dateFormat = "yyyyMMdd"
        let dateString = dateFormatter.string(from: day)

        var requests: [(apiLine: String, appLine: String, direction: String)] = []
        for line in GOLine.all {
            let apiLine = line.code == "KI" ? "GT" : line.code
            let directions = ["BR", "RH", "ST"].contains(line.code) ? ["N", "S"] : ["E", "W"]
            for dir in directions { requests.append((apiLine, line.code, dir)) }
        }

        let journeyService = service
        let batches: [(appLine: String, trips: [BusRouteTrip])] = await withTaskGroup(
            of: (String, [BusRouteTrip]).self
        ) { group in
            for req in requests {
                group.addTask { @MainActor in
                    let response = try? await journeyService.getScheduleByLine(
                        date: dateString, lineCode: req.apiLine, direction: req.direction
                    )
                    return (req.appLine, response?.busTrips ?? [])
                }
            }
            var out: [(String, [BusRouteTrip])] = []
            for await batch in group { out.append(batch) }
            return out
        }

        var trips: [GoViewModel.GoTrip] = []
        var endpoints: [String: GOStation] = [:]
        var seen = Set<String>()
        for batch in batches {
            for lineTrip in batch.trips {
                guard seen.insert(lineTrip.number).inserted,
                      let (trip, endpoint) = Self.unionBoardTrip(
                          from: lineTrip,
                          lineCode: batch.appLine,
                          direction: direction,
                          patterns: platformPatterns
                      ) else { continue }
                trips.append(trip)
                endpoints[trip.id] = endpoint
                endpoints[lineTrip.number] = endpoint
            }
        }
        return BoardSweepResult(trips: trips, endpoints: endpoints)
    }

    /// Maps one Schedule/Line trip onto a Union board row, or nil when it doesn't
    /// leave Union (departures) / arrive at Union (arrivals).
    static func unionBoardTrip(
        from lineTrip: BusRouteTrip,
        lineCode: String,
        direction: BoardDirection,
        patterns: [String: PlatformPattern] = [:]
    ) -> (GoViewModel.GoTrip, GOStation)? {
        let unionCode = GOStation.scheduleStopCode(for: GOStation.union.stopCode)
        let stops = lineTrip.stops.sorted { $0.order < $1.order }
        guard let unionIndex = stops.firstIndex(where: { GOStation.scheduleStopCode(for: $0.code) == unionCode }) else {
            return nil
        }

        let segment: ArraySlice<BusRouteStop>
        switch direction {
        case .departures:
            guard unionIndex < stops.count - 1 else { return nil }
            segment = stops[unionIndex...]
        case .arrivals:
            guard unionIndex > 0 else { return nil }
            segment = stops[...unionIndex]
        }

        let timeline: [GoViewModel.TimelineStop] = segment.compactMap { stop in
            guard let time = TransitDateParser.parseAPIDateTime(stop.sortingTime ?? stop.time) else { return nil }
            return GoViewModel.TimelineStop(
                code: stop.code,
                name: StopNameDirectory.name(for: stop.code)
                    ?? GOStation.displayName(forStopCode: GOStation.canonicalStopCode(for: stop.code) ?? stop.code),
                time: time,
                isMajor: stop.isMajor,
                isPassed: false
            )
        }
        guard let first = timeline.first, let last = timeline.last, timeline.count >= 2 else { return nil }

        let endpointCode = direction == .departures ? last.code : first.code
        guard let endpoint = GOStation.station(forStopCode: endpointCode),
              endpoint.stopCode != GOStation.union.stopCode else { return nil }

        let line = GOLine.find(code: lineCode)
        let travelMinutes = max(1, Int(last.time.timeIntervalSince(first.time) / 60))
        let prediction: PlatformPrediction? = direction == .departures
            ? PlatformPatternsStore.prediction(
                from: patterns,
                fromStop: "UN",
                toStop: endpoint.stopCode,
                tripNumber: lineTrip.number,
                lineCode: lineCode,
                departDate: first.time
            )
            : nil

        let trip = GoViewModel.GoTrip(
            tripNumber: lineTrip.number,
            lineCode: lineCode,
            lineName: line?.name ?? lineCode,
            departDate: first.time,
            arrivalDate: last.time,
            duration: AppTheme.durationLabel(minutes: travelMinutes),
            platform: nil,
            likelyPlatform: prediction?.platform,
            likelyPlatformConfidence: prediction?.confidence,
            likelyPlatformSampleSize: prediction?.sampleSize,
            status: .scheduled,
            statusDetail: nil,
            mode: .train,
            timelineStops: timeline,
            isExpress: false
        )
        return (trip, endpoint)
    }

    private func boardTrip(
        from service: JourneyService,
        direction: BoardDirection,
        terminus: GOStation,
        line: GOLine
    ) -> (GoViewModel.GoTrip, GOStation)? {
        guard let departDate = dateFromAPIDateTime(service.startTime),
              let arriveDate = dateFromAPIDateTime(service.endTime) else {
            return nil
        }
        let serviceTrips = service.trips?.trip ?? []
        let matched = serviceTrips.first { normalizedLineCode($0.line) == line.code } ?? serviceTrips.first
        let lineCode = normalizedLineCode(matched?.line ?? service.code)
        let mode: GoViewModel.ServiceMode = GOLine.find(code: lineCode) != nil ? .train : .bus
        guard mode == .train else { return nil }

        let stopsList = matched?.stops?.stop ?? []
        let endpointStation: GOStation
        if direction == .arrivals {
            if let firstCode = stopsList.first?.code,
               let st = GOStation.station(forStopCode: firstCode),
               st.stopCode != GOStation.union.stopCode {
                endpointStation = st
            } else {
                endpointStation = terminus
            }
        } else {
            if let lastCode = stopsList.last?.code,
               let st = GOStation.station(forStopCode: lastCode),
               st.stopCode != GOStation.union.stopCode {
                endpointStation = st
            } else {
                endpointStation = terminus
            }
        }

        let fromCode = direction == .departures ? GOStation.union.stopCode : endpointStation.stopCode
        let toCode = direction == .departures ? endpointStation.stopCode : GOStation.union.stopCode
        let travelMinutes = max(1, Int(arriveDate.timeIntervalSince(departDate) / 60))

        let prediction: PlatformPrediction? = {
            guard direction == .departures else { return nil }
            return PlatformPatternsStore.prediction(
                from: platformPatterns,
                fromStop: "UN",
                toStop: endpointStation.stopCode,
                tripNumber: matched?.number,
                lineCode: lineCode,
                departDate: departDate
            )
        }()

        let goTrip = GoViewModel.GoTrip(
            tripNumber: matched?.number,
            lineCode: lineCode,
            lineName: line.name,
            departDate: departDate,
            arrivalDate: arriveDate,
            duration: formattedDuration(minutes: travelMinutes),
            platform: nil,
            likelyPlatform: prediction?.platform,
            likelyPlatformConfidence: prediction?.confidence,
            likelyPlatformSampleSize: prediction?.sampleSize,
            status: .scheduled,
            statusDetail: nil,
            mode: .train,
            timelineStops: buildTimelineStops(
                from: stopsList,
                referenceDate: departDate,
                fromCode: fromCode,
                toCode: toCode
            ),
            isExpress: false
        )
        // Endpoint = origin for arrivals, destination for departures.
        return (goTrip, endpointStation)
    }

    /// One representative terminus per GO line (the corridor station farthest from Union).
    private func lineTermini() -> [(line: GOLine, terminus: GOStation)] {
        let unionLocation = CLLocation(
            latitude: GOStation.union.latitude,
            longitude: GOStation.union.longitude
        )
        return GOLine.all.compactMap { line in
            let stations = GOStation.stations(forLine: line.code)
                .filter { $0.stopCode != GOStation.union.stopCode }
            guard let terminus = stations.max(by: {
                $0.distance(from: unionLocation) < $1.distance(from: unionLocation)
            }) else { return nil }
            return (line, terminus)
        }
    }

    static func lineTerminus(for lineCode: String?) -> GOStation? {
        guard let lineCode else { return nil }
        let unionLocation = CLLocation(
            latitude: GOStation.union.latitude,
            longitude: GOStation.union.longitude
        )
        let stations = GOStation.stations(forLine: lineCode)
            .filter { $0.stopCode != GOStation.union.stopCode }
        return stations.max(by: {
            $0.distance(from: unionLocation) < $1.distance(from: unionLocation)
        })
    }

    private func scheduleBoardNotice(day: Date, direction: BoardDirection, isEmpty: Bool) -> UnionBoardBanner? {
        let calendar = Calendar.current
        let noun = direction == .departures ? "departures from Union" : "arrivals into Union"
        if isEmpty {
            return .plain("No \(noun) found for this day.")
        }
        if calendar.isDateInToday(day) {
            if direction == .arrivals {
                return UnionBoardBanner(segments: [
                    .init(text: "Showing ", emphasized: false),
                    .init(text: "today's", emphasized: true),
                    .init(text: " \(noun).", emphasized: false),
                ])
            }
            return nil
        }
        let label = day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return UnionBoardBanner(segments: [
            .init(text: "Showing \(noun) for ", emphasized: false),
            .init(text: label, emphasized: true),
            .init(text: ".", emphasized: false),
        ])
    }

    /// Banner when today’s live board is quiet but the full-day schedule is shown.
    private func todayQuietPeriodDeparturesNotice(now: Date) -> UnionBoardBanner? {
        guard boardDirection == .departures else { return nil }
        guard !trips.isEmpty else {
            return .plain("No departures from Union right now. Pick another day to see the schedule.")
        }
        let upcoming = trips.filter { $0.departDate > now }.sorted { $0.departDate < $1.departDate }
        guard let first = upcoming.first else {
            return UnionBoardBanner(segments: [
                .init(text: "Showing ", emphasized: false),
                .init(text: "today's", emphasized: true),
                .init(text: " departures from Union.", emphasized: false),
            ])
        }
        let time = first.departDate.formattedTransitTime(using: settings.timeFormat)
        let calendar = Calendar.current
        // Trains are scheduled within the hour but the live feed listed none: the feed is
        // lagging, not service being quiet — don't tell riders nothing is leaving.
        if first.departDate.timeIntervalSince(now) <= 3600 {
            return UnionBoardBanner(segments: [
                .init(text: "Live board unavailable. Showing ", emphasized: false),
                .init(text: "scheduled", emphasized: true),
                .init(text: " departures from Union (next at \(time)).", emphasized: false),
            ])
        }
        if calendar.isDateInToday(first.departDate) {
            return UnionBoardBanner(segments: [
                .init(text: "No departures right now. Showing all of ", emphasized: false),
                .init(text: "today's", emphasized: true),
                .init(text: " departures from Union (next at \(time)).", emphasized: false),
            ])
        }
        let label = first.departDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return UnionBoardBanner(segments: [
            .init(text: "No departures right now. Showing upcoming departures from Union (next ", emphasized: false),
            .init(text: label, emphasized: true),
            .init(text: " at \(time)).", emphasized: false),
        ])
    }

    private struct BoardSweepResult {
        var trips: [GoViewModel.GoTrip]
        var endpoints: [String: GOStation]
    }

    func startLiveRefresh() {
        scheduleNextRefresh()
    }

    func stopLiveRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func scheduleBusRefresh() {
        refreshTimer?.invalidate()
        guard settings.autoRefreshDepartures, boardMode == .buses else { return }

        refreshTimer = Timer.scheduledTimer(withTimeInterval: TransitDataCache.liveRefreshInterval, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.loadBusBoard(forceRefresh: true)
                guard self.settings.autoRefreshDepartures, self.boardMode == .buses else { return }
                self.scheduleBusRefresh()
            }
        }
    }

    private func scheduleNextRefresh() {
        refreshTimer?.invalidate()
        guard settings.autoRefreshDepartures, isLiveDeparturesPath, boardMode == .trains else { return }

        refreshTimer = Timer.scheduledTimer(withTimeInterval: TransitDataCache.liveRefreshInterval, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.loadBoard()
                guard self.settings.autoRefreshDepartures, self.isLiveDeparturesPath else { return }
                self.scheduleNextRefresh()
            }
        }
    }

    private func applyUnionCache(_ cached: TransitDataCache.UnionPayload) {
        departures = cached.departures
        trips = cached.trips.map(TransitDataCache.decode)
        destinationStations = Dictionary(
            uniqueKeysWithValues: cached.destinationStopCodes.compactMap { id, code in
                // Skip legacy placeholder codes from older builds (UNION-9118).
                guard !Self.isPlaceholderDestinationCode(code),
                      let station = GOStation.station(forStopCode: code) else {
                    return nil
                }
                return (id, station)
            }
        )
        lastUpdated = cached.savedAt
        isLoading = false
    }

    private func applyUnionEntries(
        _ entries: [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)],
        preserveResolvedDestinations: Bool = false
    ) {
        departures = entries.map { Self.departure(from: $0.source, resolvedPlatform: $0.trip.platform) }
        trips = entries.map(\.trip)

        var nextDestinations: [String: GOStation] = [:]
        for entry in entries {
            var destination = entry.destination
            // First paint after a live poll often lacks stop codes — keep the last good
            // terminus so the card doesn't flash UNION-#### / wrong line-end codes.
            if preserveResolvedDestinations || Self.isPlaceholderDestination(destination),
               let previous = previousResolvedDestination(for: entry.trip) {
                destination = previous
            }
            nextDestinations[entry.trip.id] = destination
        }
        destinationStations = nextDestinations

        if !availableFilters.contains(filter) {
            filter = .all
        }
    }

    private func previousResolvedDestination(for trip: GoViewModel.GoTrip) -> GOStation? {
        if let existing = destinationStations[trip.id], !Self.isPlaceholderDestination(existing) {
            return existing
        }
        guard let tripNumber = trip.tripNumber else { return nil }
        let prefix = "\(tripNumber)|"
        return destinationStations.first(where: { key, station in
            key.hasPrefix(prefix) && !Self.isPlaceholderDestination(station)
        })?.value
    }

    private static func isPlaceholderDestination(_ station: GOStation) -> Bool {
        isPlaceholderDestinationCode(station.stopCode)
    }

    private static func isPlaceholderDestinationCode(_ code: String) -> Bool {
        let upper = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return upper.hasPrefix("UNION-") || upper == "—" || upper == "--" || upper.isEmpty
    }

    func destinationStation(for trip: GoViewModel.GoTrip) -> GOStation {
        // Always the terminus for *this* trip (short turns included) — never the line's last stop.
        if let stored = destinationStations[trip.id], !Self.isPlaceholderDestination(stored) {
            return stored
        }
        if let num = trip.tripNumber, let stored = destinationStations[num], !Self.isPlaceholderDestination(stored) {
            return stored
        }
        return tripSpecificDestination(for: trip)
            ?? Self.lineTerminus(for: trip.lineCode)
            ?? GOStation.union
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
        // Prefer Schedule/Trip last stop when available so short turns (e.g. ST→Mount Joy)
        // don't get rewritten to the corridor end (Old Elm).
        let targetDestination: GOStation
        var scheduledTrack: String?
        if let tripNumber = entry.trip.tripNumber {
            let details = await scheduledTripDetails(
                tripNumber: tripNumber,
                departureDate: entry.trip.departDate
            )
            targetDestination = details.terminal ?? entry.destination
            scheduledTrack = details.scheduledPlatform
        } else {
            targetDestination = entry.destination
        }

        var currentTrip = entry.trip
        if currentTrip.platform == nil, currentTrip.likelyPlatform == nil, let scheduledTrack {
            currentTrip = currentTrip.withLikelyPlatform(scheduledTrack)
        }

        guard currentTrip.mode == .train,
              targetDestination.stopCode != GOStation.union.stopCode,
              let scheduledTrip = await scheduledMetadata(for: currentTrip, to: targetDestination) else {
            return (
                source: entry.source,
                trip: currentTrip,
                destination: targetDestination
            )
        }

        return (
            source: entry.source,
            trip: currentTrip.mergedWithScheduledMetadata(scheduledTrip),
            destination: targetDestination
        )
    }

    /// Line-end fallback only when we have no stop list / destination name for the trip.
    private func tripSpecificDestination(for trip: GoViewModel.GoTrip) -> GOStation? {
        if let code = trip.timelineStops?.last?.code,
           let station = GOStation.station(forStopCode: code) {
            return station
        }
        let stations = GOStation.stations(forLine: normalizedLineCode(trip.lineCode))
        return stations.last
    }

    struct ScheduledTripDetails {
        let terminal: GOStation?
        let scheduledPlatform: String?
    }

    /// Authoritative last stop and Union platform for a trip number from Schedule/Trip (handles short turns).
    private func scheduledTripDetails(tripNumber: String, departureDate: Date) async -> ScheduledTripDetails {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let day = formatter.string(from: departureDate)

        do {
            let data = try await service.getTripSchedule(date: day, tripNumber: tripNumber)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ScheduledTripDetails(terminal: nil, scheduledPlatform: nil)
            }
            let tripObject: [String: Any]? = {
                if let trips = root["Trips"] as? [[String: Any]] { return trips.first }
                if let trip = root["Trips"] as? [String: Any] { return trip }
                return root
            }()
            guard let tripObject else { return ScheduledTripDetails(terminal: nil, scheduledPlatform: nil) }

            var terminal: GOStation?
            if let dest = stringValue(["Destination", "DestinationCode"], in: tripObject),
               let station = GOStation.station(forStopCode: dest) {
                terminal = station
            }

            let stops = tripStopDictionaries(in: tripObject)
            if terminal == nil,
               let lastCode = stops.reversed().compactMap({ stringValue(["Code", "StopCode"], in: $0) }).first,
               let station = GOStation.station(forStopCode: lastCode) {
                terminal = station
            }

            var unionPlatform: String?
            for stop in stops {
                let code = stringValue(["Code", "StopCode", "LocationCode"], in: stop)
                if code == "UN" {
                    if let track = stringValue(["Track", "Platform", "PlatformNumber", "LineTrack"], in: stop) {
                        let cleaned = ShellTripFactory.platformNumber(from: track) ?? track
                        if !cleaned.isEmpty && cleaned != "-" {
                            unionPlatform = cleaned
                            break
                        }
                    }
                }
            }

            return ScheduledTripDetails(terminal: terminal, scheduledPlatform: unionPlatform)
        } catch {
            #if DEBUG
            print("[UnionViewModel] Schedule/Trip details failed for \(tripNumber): \(error.localizedDescription)")
            #endif
            return ScheduledTripDetails(terminal: nil, scheduledPlatform: nil)
        }
    }

    private func tripStopDictionaries(in object: Any) -> [[String: Any]] {
        if let dictionary = object as? [String: Any] {
            if let trips = dictionary["Trips"] as? [[String: Any]] {
                return trips.flatMap { tripStopDictionaries(in: $0) }
            }
            if let trip = dictionary["Trips"] as? [String: Any] {
                return tripStopDictionaries(in: trip)
            }
            if let stops = dictionary["Stops"] as? [[String: Any]] {
                return stops
            }
            if let stopsContainer = dictionary["Stops"] as? [String: Any],
               let stops = stopsContainer["Stop"] as? [[String: Any]] {
                return stops
            }
            if let stops = dictionary["Stop"] as? [[String: Any]] {
                return stops
            }
        }
        if let array = object as? [[String: Any]] {
            return array.flatMap { tripStopDictionaries(in: $0) }
        }
        return []
    }

    private func stringValue(_ keys: [String], in dict: [String: Any]) -> String? {
        for key in keys {
            if let value = dict[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if let value = dict[key] as? NSNumber {
                return value.stringValue
            }
        }
        return nil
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

        func findMatch(in data: Data) -> GoViewModel.GoTrip? {
            guard let response = try? JSONDecoder().decode(ScheduleJourneyResponse.self, from: data) else { return nil }
            for service in response.schJourneys?.flatMap({ $0.services ?? [] }) ?? [] {
                guard let matchedTrip = matchingTrip(in: service, trip: trip),
                      let departDate = dateFromAPIDateTime(service.startTime),
                      let arrivalDate = dateFromAPIDateTime(service.endTime) else {
                    continue
                }

                guard abs(departDate.timeIntervalSince(trip.departDate)) <= 30 * 60 else { continue }

                let reconciled = TransitDateParser.reconcileCorridorTravelDates(
                    departure: trip.departDate,
                    arrival: arrivalDate
                )
                let boardDepart = trip.departDate
                let travelMinutes = TransitDateParser.corridorTravelMinutes(
                    departure: boardDepart,
                    arrival: reconciled.arrival
                )
                let validArrival = boardDepart.addingTimeInterval(TimeInterval(travelMinutes * 60))
                return GoViewModel.GoTrip(
                    tripNumber: matchedTrip.number ?? trip.tripNumber,
                    lineCode: normalizedLineCode(matchedTrip.line ?? service.code),
                    lineName: trip.lineName,
                    departDate: boardDepart,
                    arrivalDate: validArrival,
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
                        referenceDate: boardDepart,
                        fromCode: GOStation.union.stopCode,
                        toCode: destination.stopCode
                    ),
                    isExpress: false
                )
            }
            return nil
        }

        // 1. Primary search using calendar departure date
        if let data = try? await service.getJourney(
            date: dateFormatter.string(from: trip.departDate),
            fromStop: normalizedScheduleStopCode(GOStation.union.stopCode),
            toStop: normalizedScheduleStopCode(destination.stopCode),
            startTime: timeFormatter.string(from: searchStart),
            maxJourney: 5
        ), let match = findMatch(in: data) {
            return match
        }

        // 2. Operational service day fallback for post-midnight trips (00:00 to 04:00)
        let hour = Calendar.current.component(.hour, from: trip.departDate)
        if hour < 4,
           let previousDay = Calendar.current.date(byAdding: .day, value: -1, to: trip.departDate) {
            if let data = try? await service.getJourney(
                date: dateFormatter.string(from: previousDay),
                fromStop: normalizedScheduleStopCode(GOStation.union.stopCode),
                toStop: normalizedScheduleStopCode(destination.stopCode),
                startTime: "2300",
                maxJourney: 5
            ), let match = findMatch(in: data) {
                return match
            }
        }

        return nil
    }

    private static func departure(from trip: UnionDepartureTrip, resolvedPlatform: String? = nil) -> Departure {
        let platform: String? = {
            let direct = resolvedPlatform?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let direct, !direct.isEmpty, direct != "-" { return direct }
            let source = trip.platform?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let source, !source.isEmpty, source != "-" { return source }
            return nil
        }()

        return Departure(
            lineCode: trip.lineCode,
            lineName: trip.service,
            tripNumber: trip.tripNumber,
            scheduledDepartureTime: trip.time,
            estimatedDepartureTime: trip.time,
            actualDepartureTime: nil,
            status: trip.info,
            platform: platform,
            direction: nil,
            destinationCode: trip.stops?.last?.code,
            destinationName: trip.destinationName
        )
    }

    static func mapUnionTrip(_ trip: UnionDepartureTrip, now: Date = Date()) -> (source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)? {
        guard let rawTime = trip.time else { return nil }
        guard var departDate = TransitDateParser.parseAPIDateTime(rawTime) else { return nil }

        // Union Departures sometimes stamps post-midnight trips with the *service day's*
        // calendar date instead of bumping the hour past 24 (e.g. "2026-10-02 00:08:00" for
        // a trip that's actually departing imminently just after midnight on Oct 3). Roll
        // forward a day only when that lands the trip in the near future — the rollover
        // quirk. The feed can also go stale and keep serving last night's final train well
        // into the next morning; rolling that forward invented a departure ~14h away, which
        // made the board think a train was coming and skip the schedule fallback.
        if departDate < now.addingTimeInterval(-3 * 3600) {
            let rolled = departDate.addingTimeInterval(86400)
            if rolled <= now.addingTimeInterval(Self.unionRolloverMaxLead) {
                departDate = rolled
            }
        }

        let destinationName = trip.destinationName ?? trip.service ?? "Destination"
        let stopCount = max(1, trip.stops?.count ?? 1)
        var arrivalDate = Calendar.current.date(byAdding: .minute, value: max(12, stopCount * 7), to: departDate) ?? departDate
        let reconciled = TransitDateParser.reconcileCorridorTravelDates(departure: departDate, arrival: arrivalDate)
        departDate = reconciled.departure
        arrivalDate = reconciled.arrival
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
            duration: AppTheme.durationLabel(
                minutes: max(1, Int(arrivalDate.timeIntervalSince(departDate) / 60))
            ),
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
        // Union Departures often omits stop Codes (null) and only sends names.
        if let code = trip.stops?.last?.code,
           let station = GOStation.station(forStopCode: code) {
            return station
        }

        if let matchedByName = matchStation(destinationName: destinationName) {
            return matchedByName
        }

        // Prefer a real line terminus over inventing UNION-<tripNumber> stop codes
        // (those were flashing on every refresh before Schedule/Trip enrichment).
        if let lineCode = fallbackLineCode {
            let stations = GOStation.stations(forLine: normalizedLineCodeStatic(lineCode))
                .filter { $0.stopCode != GOStation.union.stopCode }
            if let terminal = stations.last {
                return terminal
            }
        }

        // Last resort: still a readable name, but never a UNION-#### code on the card.
        return GOStation(
            stopCode: "--",
            name: destinationName,
            latitude: GOStation.union.latitude,
            longitude: GOStation.union.longitude,
            lines: fallbackLineCode.map { [$0] } ?? []
        )
    }

    /// Maps Union feed destination names (often missing Codes) onto catalog stations.
    private static func matchStation(destinationName: String) -> GOStation? {
        let needle = normalizedDestinationName(destinationName)
        guard !needle.isEmpty else { return nil }

        if let aliasCode = destinationNameAliases[needle],
           let station = GOStation.station(forStopCode: aliasCode) {
            return station
        }

        let stations = GOStation.all
        if let exact = stations.first(where: {
            normalizedDestinationName($0.name) == needle
                || normalizedDestinationName($0.contextMenuName) == needle
        }) {
            return exact
        }

        // Unique containment (e.g. "Allandale Waterfront" → "Allandale Waterfront GO").
        let contained = stations.filter { station in
            let candidate = normalizedDestinationName(station.name)
            let shortName = normalizedDestinationName(station.contextMenuName)
            return candidate == needle
                || shortName == needle
                || candidate.hasPrefix(needle)
                || needle.hasPrefix(shortName)
                || candidate.contains(needle)
                || needle.contains(shortName)
        }
        if contained.count == 1 {
            return contained[0]
        }
        // Prefer the longest short-name match when several contain the needle.
        return contained.max(by: {
            normalizedDestinationName($0.contextMenuName).count
                < normalizedDestinationName($1.contextMenuName).count
        })
    }

    /// Union feed nicknames that don't match catalog names 1:1.
    private static let destinationNameAliases: [String: String] = [
        "dc oshawa": "OS",
        "dc oshawa go": "OS",
        "oshawa": "OS",
        "durham college oshawa": "OS",
        "west harbour": "WR",
        "west harbour go": "WR",
        "hamilton": "HA",
        "hamilton go centre": "HA",
        "confederation": "CF",
        "confederation go": "CF",
        "st catharines": "SCTH",
        "st. catharines": "SCTH",
        "st catharines go": "SCTH",
        "st. catharines go": "SCTH",
        "niagara falls": "NI",
        "niagara falls go": "NI",
        "stratford": "SF",
        "stratford go": "SF",
        "old elm": "LI",
        "lincolnville": "LI",
    ]

    private static func normalizedDestinationName(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "^[A-Z]{2}\\s*-\\s*", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+go\\b", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\s+station\\b", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\s+centre\\b", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\s+center\\b", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "[^a-zA-Z0-9\\s]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static func normalizedLineCodeStatic(_ code: String?) -> String {
        GOLine.normalizedCode(code)
    }

    private func matchingTrip(in service: JourneyService, trip: GoViewModel.GoTrip) -> JourneyTrip? {
        let serviceTrips = service.trips?.trip ?? []

        if let exact = serviceTrips.first(where: { LiveActivityTripUpdater.tripNumbersMatch($0.number, trip.tripNumber) }) {
            return exact
        }

        // If tripNumber was specified on the trip, DO NOT match a different trip number.
        if let tripNumber = trip.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !tripNumber.isEmpty {
            return nil
        }

        // When tripNumber is absent, require line match AND departure time within 15 minutes of trip.departDate
        guard let serviceStart = dateFromAPIDateTime(service.startTime),
              abs(serviceStart.timeIntervalSince(trip.departDate)) <= 15 * 60 else {
            return nil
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
        TransitDateParser.parseAPIDateTime(raw)
    }

    private func dateFromScheduleTime(_ rawTime: String, reference: Date) -> Date? {
        TransitDateParser.parseTransitDateWithReference(rawTime, reference: reference)
    }

    private func normalizedScheduleStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    private func normalizedLineCode(_ code: String?) -> String {
        GOLine.normalizedCode(code)
    }

    private func denormalizedStationCode(_ code: String) -> String {
        // App codes now match Metrolinx LocationCodes.
        GOStation.canonicalStopCode(for: code) ?? code.uppercased()
    }

    private func formattedDuration(minutes: Int) -> String {
        AppTheme.durationLabel(minutes: minutes)
    }
}

private extension String {
    nonisolated func trimmingLeadingZeros() -> String {
        let trimmed = drop { $0 == "0" }
        return trimmed.isEmpty ? "0" : String(trimmed)
    }

    /// Returns nil when the trimmed string is empty (Metrolinx often returns "" for bus displays).
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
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
