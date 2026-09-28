import Foundation
import Combine
import SwiftUI
import CoreLocation

@MainActor
private enum CorridorScheduledTripsCache {
    struct Entry {
        let fromCode: String
        let toCode: String
        let serviceDay: Date
        let trips: [GoViewModel.GoTrip]
        let fetchedAt: Date
    }

    private static var entry: Entry?

    static func sharedTrips(fromCode: String, toCode: String, serviceDay: Date) -> [GoViewModel.GoTrip]? {
        guard let cached = entry,
              cached.fromCode == fromCode,
              cached.toCode == toCode,
              Calendar.current.isDate(cached.serviceDay, inSameDayAs: serviceDay),
              Date().timeIntervalSince(cached.fetchedAt) < TransitDataCache.scheduledTripsCacheTTL else {
            return nil
        }
        return cached.trips
    }

    static func store(fromCode: String, toCode: String, serviceDay: Date, trips: [GoViewModel.GoTrip]) {
        entry = Entry(
            fromCode: fromCode,
            toCode: toCode,
            serviceDay: serviceDay,
            trips: trips,
            fetchedAt: Date()
        )
    }

    static func invalidate() {
        entry = nil
    }
}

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

/// Preserve the API's route order. Clock-only times after midnight belong to
/// the following day; sorting them first would swap the corridor endpoints.
private func normalizeTripScheduleDays(
    _ stops: [GoViewModel.TimelineStop]
) -> [GoViewModel.TimelineStop] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Toronto")!
    var previousScheduled: Date?

    return stops.map { stop in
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
            isPassed: stop.isPassed
        )
    }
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
    return orderTimelineStopsChronologically(segment)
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

enum PlatformPatternsStore {
    static let maxEntries = 1200

    static func platformPatternKey(
        fromStop: String,
        toStop: String?,
        tripNumber: String?,
        lineCode: String?,
        departDate: Date
    ) -> String {
        let weekday = Calendar.current.component(.weekday, from: departDate)
        let components = Calendar.current.dateComponents([.hour, .minute], from: departDate)
        let minuteOfDay = (components.hour ?? 0) * 60 + (components.minute ?? 0)

        return [
            GOStation.scheduleStopCode(for: fromStop),
            toStop.map { GOStation.scheduleStopCode(for: $0) } ?? "*",
            normalizedLineCode(lineCode),
            tripNumber ?? "-",
            String(weekday),
            String(minuteOfDay)
        ].joined(separator: "|")
    }

    static func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    static func loadPatterns() -> [String: PlatformPattern] {
        guard let data = SharedDefaults.userDefaults().data(forKey: SharedDefaults.platformPatternsKey),
              let decoded = try? JSONDecoder().decode([String: PlatformPattern].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func savePatterns(_ patterns: [String: PlatformPattern]) {
        guard let data = try? JSONEncoder().encode(patterns) else { return }
        SharedDefaults.userDefaults().set(data, forKey: SharedDefaults.platformPatternsKey)
    }

    static func prediction(
        from patterns: [String: PlatformPattern],
        fromStop: String,
        toStop: String?,
        tripNumber: String?,
        lineCode: String?,
        departDate: Date
    ) -> PlatformPrediction? {
        let routeKey = platformPatternKey(
            fromStop: fromStop,
            toStop: toStop,
            tripNumber: tripNumber,
            lineCode: lineCode,
            departDate: departDate
        )
        if let pred = predictionFromPattern(patterns[routeKey]) {
            return pred
        }
        let genericKey = platformPatternKey(
            fromStop: fromStop,
            toStop: nil,
            tripNumber: tripNumber,
            lineCode: lineCode,
            departDate: departDate
        )
        return predictionFromPattern(patterns[genericKey])
    }

    static func predictionFromPattern(_ pattern: PlatformPattern?) -> PlatformPrediction? {
        guard let pattern, pattern.total >= 3 else { return nil }
        guard let top = pattern.counts.max(by: { $0.value < $1.value }) else { return nil }

        let confidence = Double(top.value) / Double(pattern.total)
        guard confidence >= 0.75 else { return nil }

        return PlatformPrediction(
            platform: top.key,
            confidence: confidence,
            sampleSize: pattern.total
        )
    }

    static func updatePattern(
        in patterns: inout [String: PlatformPattern],
        key: String,
        platform: String
    ) {
        var pattern = patterns[key] ?? PlatformPattern(total: 0, counts: [:], updatedAt: Date())
        pattern.total += 1
        pattern.counts[platform, default: 0] += 1
        pattern.updatedAt = Date()
        patterns[key] = pattern
    }

    static func trimIfNeeded(patterns: inout [String: PlatformPattern], max: Int = maxEntries) {
        guard patterns.count > max else { return }
        let sortedKeys = patterns
            .sorted { $0.value.updatedAt > $1.value.updatedAt }
            .prefix(max)
            .map(\.key)
        patterns = Dictionary(uniqueKeysWithValues: sortedKeys.compactMap { key in
            guard let value = patterns[key] else { return nil }
            return (key, value)
        })
    }
}

// MARK: - Go ViewModel
@MainActor
class GoViewModel: ObservableObject {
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
        /// Scheduled line terminus for this trip (short-turns end before the line’s last stop).
        let terminusStopCode: String?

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
            terminusStopCode: String? = nil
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
                isLastTrainToday: flag,
                terminusStopCode: terminusStopCode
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
                terminusStopCode: terminusStopCode
            )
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
                terminusStopCode: terminusStopCode
            )
        }

        func mergedWithScheduledMetadata(_ scheduled: GoTrip) -> GoTrip {
            let adjustedArrivalDate: Date = {
                let departureOffset = departDate.timeIntervalSince(scheduled.departDate)
                let rawArrival = scheduled.arrivalDate.addingTimeInterval(departureOffset)
                return TransitDateParser.sanitizeArrivalDate(departureDate: departDate, arrivalDate: rawArrival)
            }()

            let adjustedDuration: String = {
                let totalMinutes = max(1, Int(round(adjustedArrivalDate.timeIntervalSince(departDate) / 60)))
                return FlightyTheme.durationLabel(minutes: totalMinutes)
            }()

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
                terminusStopCode: terminusStopCode ?? scheduled.terminusStopCode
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
        settings: AppSettings? = nil
    ) {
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
        // Saved FROM/TO can disagree after nearest-station auto-switch (e.g. BR + old BU).
        alignDestinationWithOrigin()
        loadPlatformPatterns()
        persistRouteSelection()
    }

    func applyNearestStation(_ station: GOStation, force: Bool = false) {
        guard force || !hasManualFrom else { return }
        hasManualFrom = !force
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
        Task { await loadTrips() }
    }

    func selectRoute(from newFrom: GOStation, to newTo: GOStation) {
        hasManualFrom = true
        fromStation = newFrom
        toStation = newTo
        showFromPicker = false
        showToPicker = false
        trips = []
        isLoading = true
        routeFare = cachedFare(for: fareRouteKey)
        persistRouteSelection()
        Task { await loadTrips() }
    }

    func selectFrom(_ station: GOStation) {
        hasManualFrom = true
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
        routeFare = cachedFare(for: fareRouteKey)
        persistRouteSelection()
        Task { await loadTrips() }
    }

    func selectTo(_ station: GOStation) {
        if let primaryLine = GORouteLineAlignment.primaryLine(for: fromStation),
           !GORouteLineAlignment.stationServesLine(station, lineCode: primaryLine) {
            return
        }
        // Multi-line FROM (e.g. Union): still reject a TO with no shared corridor.
        if GORouteLineAlignment.sharedLines(between: fromStation, and: station).isEmpty,
           station.stopCode != fromStation.stopCode {
            return
        }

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
        routeFare = cachedFare(for: fareRouteKey)
        persistRouteSelection()
        Task { await loadTrips() }
    }

    /// Keeps TO on a line FROM actually serves (Union default when possible).
    private func alignDestinationWithOrigin(fallback: GOStation? = nil) {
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
            serviceDate: selectedServiceDate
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

    /// Loads (or refreshes) the Trips board.
    /// - Parameter forceScheduleRefresh: When true (pull-to-refresh), refetch the full-day
    ///   Journey schedule. Auto-refresh polls keep the cached day schedule and only update live.
    func loadTrips(forceScheduleRefresh: Bool = false) async {
        let requestID = UUID()
        loadTripsRequestID = requestID

        if forceScheduleRefresh {
            CorridorScheduledTripsCache.invalidate()
        }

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
        var parsedLiveTrips: [GoTrip] = []

        do {
            async let fareTask = loadFareSummary(from: fromStation.stopCode, to: toStation.stopCode, routeKey: fareRouteKey)

            if isSelectedDateToday {
                async let unionPlatformsTask = fetchLiveUnionPlatformsIfNeeded()
                let response = try await loadNextServiceResponse(
                    stopCode: fromStation.stopCode,
                    forceRefresh: forceScheduleRefresh
                )
                guard loadTripsRequestID == requestID else { return }

                parsedLiveTrips = parseNextService(response)
                var scheduledTrips = await loadScheduledTrips(
                    for: selectedServiceDate,
                    forceRefresh: forceScheduleRefresh
                )
                guard loadTripsRequestID == requestID else { return }

                let liveUnionPlatforms = await unionPlatformsTask
                if !liveUnionPlatforms.isEmpty {
                    parsedLiveTrips = Self.applyUnionPlatforms(liveUnionPlatforms, to: parsedLiveTrips)
                    scheduledTrips = Self.applyUnionPlatforms(liveUnionPlatforms, to: scheduledTrips)
                }

                if parsedLiveTrips.isEmpty {
                    trips = annotateLastTrain(on: selectedServiceDate, scheduledTrips)
                } else {
                    // Always merge Journey schedule — Union live boards alone miss evening runs.
                    trips = annotateLastTrain(
                        on: selectedServiceDate,
                        mergeLiveTrips(parsedLiveTrips, withScheduled: scheduledTrips)
                    )
                }
                isLoading = false
                lastUpdated = Date()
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

        await handleEndOfDayServiceIfNeeded(
            requestID: requestID,
            parsedLiveTrips: parsedLiveTrips
        )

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
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        if let cachedDate = cached.selectedServiceDate,
           calendar.isDateInToday(Date()),
           !calendar.isDate(cachedDate, inSameDayAs: today) {
            // Stale auto-advance cache — reopen on today instead of tomorrow morning.
            selectedServiceDate = today
            serviceDateNotice = nil
            trips = []
            routeFare = cached.routeFare
            lastUpdated = nil
            isLoading = true
            return
        }

        trips = cached.trips.map(TransitDataCache.decode)
        routeFare = cached.routeFare
        serviceDateNotice = cached.serviceDateNotice
        if let cachedDate = cached.selectedServiceDate {
            selectedServiceDate = cachedDate
        }
        lastUpdated = cached.savedAt
        isLoading = false
    }

    /// Jump to the next calendar day that has service (user-initiated — never auto on today).
    func showNextServiceDay() {
        guard let trip = nextAvailableTrip else { return }
        selectedServiceDate = Calendar.current.startOfDay(for: trip.departDate)
        trips = []
        nextAvailableTrip = nil
        serviceDateNotice = nil
        isLoading = true
        Task { await loadTrips() }
    }

    /// When today's board is empty, try schedule recovery; stay on today instead of auto-advancing.
    private func handleEndOfDayServiceIfNeeded(
        requestID: UUID,
        parsedLiveTrips: [GoTrip]
    ) async {
        guard shouldAdvanceToNextAvailableTrain(trips) else {
            nextAvailableTrip = nil
            if isSelectedDateToday {
                serviceDateNotice = nil
            }
            return
        }

        if isSelectedDateToday {
            let scheduledTrips = await loadScheduledTrips(for: selectedServiceDate, forceRefresh: true)
            guard loadTripsRequestID == requestID else { return }
            if !scheduledTrips.isEmpty {
                if parsedLiveTrips.isEmpty {
                    trips = annotateLastTrain(on: selectedServiceDate, scheduledTrips)
                } else {
                    trips = annotateLastTrain(
                        on: selectedServiceDate,
                        mergeLiveTrips(parsedLiveTrips, withScheduled: scheduledTrips)
                    )
                }
                if !shouldAdvanceToNextAvailableTrain(trips) {
                    nextAvailableTrip = nil
                    serviceDateNotice = nil
                    return
                }
            }
        }

        let upcomingTrips = await loadNextAvailableTrips(from: selectedServiceDate)
        guard loadTripsRequestID == requestID else { return }

        guard let firstTrip = upcomingTrips.first else {
            trips = []
            nextAvailableTrip = nil
            serviceDateNotice = nil
            return
        }

        let calendar = Calendar.current
        if calendar.isDateInToday(selectedServiceDate) {
            nextAvailableTrip = firstTrip
            serviceDateNotice = endOfTodayServiceNotice(nextTrip: firstTrip)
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
        return "No more \(fromName) trains to \(toName) today. Next departure is \(time) tomorrow."
    }

    /// Merges NextService (live ETAs) onto Journey schedule trips.
    /// Match by trip number first — live vs scheduled often land in different minute buckets
    /// (`GoTrip.id`), so id-only merge kept invented distance-based arrivals (e.g. 11:45 vs 11:35).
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
            .prefix(40)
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
        if leftRank != rightRank { return leftRank > rightRank ? lhs : rhs }
        return lhs.departDate >= rhs.departDate ? lhs : rhs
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

        return !trips.contains { trip in
            trip.mode == .train &&
                trip.status != .cancelled &&
                trip.departDate > referenceDate
        }
    }

    private func nextServiceDateNotice(from originalDate: Date, to nextDate: Date) -> String {
        let calendar = Calendar.current
        let fromName = compactStationName(fromStation)
        let toName = compactStationName(toStation)

        if calendar.isDateInToday(originalDate), calendar.isDateInTomorrow(nextDate) {
            return "No more \(fromName) trains to \(toName) today. Tomorrow’s first trains are listed below."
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
                            statusDetail = "+\(delayMinutes)m · was \(scheduledDate.formattedTransitTime(using: settings.timeFormat))"
                        } else {
                            statusDetail = "+\(delayMinutes)m"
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

        // Reuse the day Journey sweep across live polls and other GoViewModel instances (e.g. trip detail alternates).
        if !forceRefresh,
           let cached = CorridorScheduledTripsCache.sharedTrips(
               fromCode: fromCode,
               toCode: toCode,
               serviceDay: serviceDay
           ) {
            return cached
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HHmm"
        let now = Date()
        let startOfDay = serviceDay
        let endOfDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: startOfDay) ?? serviceDate

        var scheduledCandidates: [(trip: GoTrip, resolved: ResolvedRailJourney)] = []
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

        let decodedResponses: [ScheduleJourneyResponse] = await Task.detached(priority: .utility) {
            windowPayloads.compactMap { data in
                try? JSONDecoder().decode(ScheduleJourneyResponse.self, from: data)
            }
        }.value

        for response in decodedResponses {
            guard let journeys = response.schJourneys else { continue }

            for journey in journeys {
                for service in journey.services ?? [] {
                    guard let departDate = dateFromAPIDateTime(service.startTime),
                          let arriveDate = dateFromAPIDateTime(service.endTime),
                          departDate >= startOfDay,
                          departDate <= endOfDay else {
                        continue
                    }

                    let serviceTrips = service.trips?.trip ?? []
                    // Prefer a single through trip. Fall back to rail-only multi-leg
                    // (e.g. Niagara→Aldershot + Aldershot→Union) so afternoon/evening
                    // Niagara services aren't dropped while bus+train Brampton journeys
                    // still stay filtered out.
                    guard let resolved = resolveRailJourneyService(
                        serviceTrips: serviceTrips,
                        fromCode: fromCode,
                        toCode: toCode
                    ) else { continue }

                    let preferredTrip = resolved.boardingTrip
                    let lineCode = normalizedLineCode(preferredTrip.line ?? service.code)
                    let mode: ServiceMode = GOLine.find(code: lineCode) != nil ? .train : .bus
                    guard mode == .train else { continue }
                    let express = !resolved.isMultiLeg && inferExpress(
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
                        on: resolved.alightingTrip,
                        stopCode: toCode,
                        reference: arriveDate,
                        preferArrival: true
                    ) ?? arriveDate
                    let minuteBucket = Int(boardDepartDate.timeIntervalSince1970 / 60)
                    let key = "\(preferredTrip.number ?? "-")|\(lineCode)|\(minuteBucket)"
                    guard seenKeys.insert(key).inserted else { continue }

                    let travelMinutes = max(1, Int(boardArriveDate.timeIntervalSince(boardDepartDate) / 60))
                    let defaultPlatform = StationDefaultPlatforms.defaultPlatform(
                        fromStop: fromCode,
                        toStop: toCode,
                        lineCode: lineCode,
                        destination: toCode
                    )
                    scheduledCandidates.append((
                        GoTrip(
                            tripNumber: preferredTrip.number,
                            lineCode: lineCode,
                            lineName: GOLine.find(code: lineCode)?.name ?? preferredTrip.display ?? lineCode,
                            departDate: boardDepartDate,
                            arrivalDate: boardArriveDate,
                            duration: formattedDuration(minutes: travelMinutes),
                            platform: defaultPlatform,
                            likelyPlatform: nil,
                            likelyPlatformConfidence: nil,
                            likelyPlatformSampleSize: nil,
                            status: boardDepartDate < now ? .departed : .scheduled,
                            statusDetail: nil,
                            mode: mode,
                            timelineStops: buildTimelineStops(
                                for: resolved,
                                referenceDate: boardDepartDate,
                                fromCode: fromCode,
                                toCode: toCode
                            ),
                            isExpress: express,
                            terminusStopCode: TripCorridorTerminus.terminusStopCode(
                                fromJourneyTrip: preferredTrip,
                                lineCode: lineCode
                            )
                        ),
                        resolved
                    ))
                }
            }
        }

        let result = dropTransferItinerariesWhenDirectTrainExists(scheduledCandidates)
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
                    platform: trip.platform,
                    likelyPlatform: trip.platform == nil ? prediction.platform : nil,
                    likelyPlatformConfidence: trip.platform == nil ? prediction.confidence : nil,
                    likelyPlatformSampleSize: trip.platform == nil ? prediction.sampleSize : nil,
                    status: trip.status,
                    statusDetail: trip.statusDetail,
                    mode: trip.mode,
                    timelineStops: trip.timelineStops,
                    isExpress: trip.isExpress,
                    terminusStopCode: trip.terminusStopCode
                )
            }

        CorridorScheduledTripsCache.store(
            fromCode: fromCode,
            toCode: toCode,
            serviceDay: serviceDay,
            trips: finalized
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
            var nextCandidates: [(trip: GoTrip, resolved: ResolvedRailJourney)] = []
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
                        guard let resolved = resolveRailJourneyService(
                            serviceTrips: serviceTrips,
                            fromCode: fromCode,
                            toCode: toCode
                        ) else { continue }

                        let preferredTrip = resolved.boardingTrip
                        let lineCode = normalizedLineCode(preferredTrip.line ?? service.code)
                        let mode: ServiceMode = GOLine.find(code: lineCode) != nil ? .train : .bus
                        guard mode == .train else { continue }
                        let express = !resolved.isMultiLeg && inferExpress(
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
                            on: resolved.alightingTrip,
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
                                for: resolved,
                                referenceDate: boardDepartDate,
                                fromCode: fromCode,
                                toCode: toCode
                            ),
                            isExpress: express,
                            terminusStopCode: TripCorridorTerminus.terminusStopCode(
                                fromJourneyTrip: preferredTrip,
                                lineCode: lineCode
                            )
                        )

                        nextCandidates.append((candidate, resolved))
                    }
                }
            }

            return dropTransferItinerariesWhenDirectTrainExists(nextCandidates)
                .sorted { $0.departDate < $1.departDate }
                .prefix(limit)
                .map { $0 }
        } catch {
            return []
        }
    }

    /// Prefer rail legs when a journey includes multiple serving trips.
    private func preferredServingTrip(from trips: [JourneyTrip]) -> JourneyTrip? {
        trips.first(where: {
            GOLine.find(code: normalizedLineCode($0.line)) != nil
        }) ?? trips.first
    }

    /// Boarding + alighting legs for a journey that gets the rider from → to on rail.
    private struct ResolvedRailJourney {
        let boardingTrip: JourneyTrip
        let alightingTrip: JourneyTrip
        let chain: [JourneyTrip]

        var isMultiLeg: Bool {
            (boardingTrip.number ?? "") != (alightingTrip.number ?? "")
                || chain.count > 1
        }
    }

    /// Journey can return a transfer (e.g. Hamilton leg + Niagara leg) and a direct train
    /// that includes the same trip number — keep the through train only.
    private func dropTransferItinerariesWhenDirectTrainExists(
        _ candidates: [(trip: GoTrip, resolved: ResolvedRailJourney)]
    ) -> [GoTrip] {
        let throughNumbers = Set(
            candidates
                .filter { !$0.resolved.isMultiLeg }
                .compactMap { normalizedJourneyTripNumber($0.trip.tripNumber) }
        )

        return candidates.compactMap { pair -> GoTrip? in
            guard pair.resolved.isMultiLeg else { return pair.trip }
            let chainNumbers = Set(pair.resolved.chain.compactMap { normalizedJourneyTripNumber($0.number) })
            if !chainNumbers.isDisjoint(with: throughNumbers) {
                return nil
            }
            return pair.trip
        }
    }

    private func normalizedJourneyTripNumber(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return LiveActivityTripUpdater.normalizeTripNumber(trimmed).uppercased()
    }

    /// Resolves either a through train or a rail-only transfer chain (Niagara pattern).
    /// Bus→train journeys that never board a train at `fromCode` are rejected.
    private func resolveRailJourneyService(
        serviceTrips: [JourneyTrip],
        fromCode: String,
        toCode: String
    ) -> ResolvedRailJourney? {
        let throughTrips = serviceTrips.filter {
            tripServesDestination($0, fromCode: fromCode, toCode: toCode)
        }
        if let through = preferredServingTrip(from: throughTrips) {
            return ResolvedRailJourney(
                boardingTrip: through,
                alightingTrip: through,
                chain: [through]
            )
        }

        let railTrips = serviceTrips.filter { isRailJourneyTrip($0) }
        guard railTrips.count >= 2 else { return nil }

        guard let boardIndex = railTrips.firstIndex(where: { tripContainsStop($0, stopCode: fromCode) }),
              let alightIndex = railTrips.lastIndex(where: { tripContainsStop($0, stopCode: toCode) }),
              boardIndex <= alightIndex else {
            return nil
        }

        let chain = Array(railTrips[boardIndex...alightIndex])
        guard let boarding = chain.first, let alighting = chain.last else { return nil }
        return ResolvedRailJourney(
            boardingTrip: boarding,
            alightingTrip: alighting,
            chain: chain
        )
    }

    private func isRailJourneyTrip(_ trip: JourneyTrip) -> Bool {
        if GOLine.find(code: normalizedLineCode(trip.line)) != nil {
            return true
        }
        return (trip.type ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "T"
    }

    private func tripContainsStop(_ trip: JourneyTrip, stopCode: String) -> Bool {
        let normalized = normalizedScheduleStopCode(stopCode)
        return trip.stops?.stop?.contains {
            normalizedScheduleStopCode($0.code ?? "") == normalized
        } ?? false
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

    private func buildTimelineStops(
        for resolved: ResolvedRailJourney,
        referenceDate: Date,
        fromCode: String,
        toCode: String
    ) -> [TimelineStop]? {
        if !resolved.isMultiLeg {
            return buildTimelineStops(
                from: resolved.boardingTrip.stops?.stop,
                referenceDate: referenceDate,
                fromCode: fromCode,
                toCode: toCode
            )
        }

        var combined: [TimelineStop] = []
        var seenCodes = Set<String>()
        for (index, trip) in resolved.chain.enumerated() {
            let isFirst = index == 0
            let isLast = index == resolved.chain.count - 1
            let segmentFrom = isFirst ? fromCode : (trip.stops?.stop?.first?.code ?? fromCode)
            let segmentTo = isLast ? toCode : (trip.stops?.stop?.last?.code ?? toCode)
            guard let segment = buildTimelineStops(
                from: trip.stops?.stop,
                referenceDate: referenceDate,
                fromCode: segmentFrom,
                toCode: segmentTo
            ) else {
                continue
            }
            for stop in segment {
                let code = normalizedScheduleStopCode(stop.code)
                if seenCodes.insert(code).inserted {
                    combined.append(stop)
                }
            }
        }
        return combined.isEmpty ? nil : combined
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
        TransitDateParser.parseAPIDateTime(raw)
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
        FlightyTheme.durationLabel(minutes: minutes)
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
        // Drop in-flight `loadTrips` work when a sheet covers Routes (trip detail).
        loadTripsRequestID = UUID()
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
        var primary = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let wasRange = primary.lowercased().range(of: " · was ") {
            primary = String(primary[..<wasRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let normalized = TripService.normalizedPlatform(primary) else { return nil }
        return normalized.uppercased()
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
        TransitDateParser.parseAPIDateTime(raw)
    }

    private func dateFromScheduleTime(_ rawTime: String, reference: Date) -> Date? {
        TransitDateParser.parseTransitDateWithReference(rawTime, reference: reference)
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
    @Published var serviceAlerts: [ServiceAlert] = [] { didSet { recomputeSortedAlerts() } }
    @Published var infoAlerts:    [ServiceAlert] = [] { didSet { recomputeSortedAlerts() } }
    @Published var isLoading = false
    @Published var error: String?

    /// Cached sort so views (Settings badge, alert banners) don't re-sort the full
    /// list on every body pass — recomputed only when the alert arrays change.
    @Published private(set) var sortedAlerts: [ServiceAlert] = []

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
    /// Full ServiceataGlance row when this trip is in service (Where's My Train card).
    @Published var liveActiveTrain: ActiveTrain?
    /// Primary adult/route fare for from → to (Metrolinx `/Fares`).
    @Published var routeFare: FareQuote?
    /// Live platform from Union Station departures when originating at Union.
    @Published var liveUnionPlatform: String?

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
        async let stopsLoad: Void = loadTripStops()
        async let liveLoad: Void = loadLiveTrainSnapshot()
        async let fareLoad: Void = loadRouteFare()
        _ = await (stopsLoad, liveLoad, fareLoad)
    }

    func loadTripStops() async {
        guard let tripNumber else {
            error = "No trip number available for stop times."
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

    /// ServiceataGlance: coach consist, Early/Delayed, motion, and live GPS for the route map.
    func loadLiveTrainSnapshot() async {
        guard let tripNumber else { return }
        let needle = tripNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return }

        do {
            let response = try await service.getActiveTrains()
            guard let match = response.activeTrains.first(where: {
                LiveActivityTripUpdater.tripNumbersMatch($0.tripNumber, needle)
            }) else {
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
                return
            }

            liveActiveTrain = match
            liveAtStationCode = match.atStationCode
            liveIsInMotion = match.isInMotion
            if let lat = match.latitude, let lon = match.longitude,
               abs(lat) > 0.01, abs(lon) > 0.01 {
                liveTrainCoordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                liveTrainCourse = match.course
            } else {
                liveTrainCoordinate = nil
                liveTrainCourse = nil
            }

            if let cars = TrainConsistArt.parseCars(match.cars) {
                coachCount = cars
                coachAssetName = TrainConsistArt.assetName(for: cars)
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
        }
    }

    /// Matches Live Activity threshold: ≥60s late / early before surfacing a chip.
    private func applyLiveDelay(_ delaySeconds: Int?) {
        liveDelaySeconds = delaySeconds
        guard let delaySeconds, abs(delaySeconds) >= 60 else {
            liveStatus = nil
            liveStatusDetail = nil
            return
        }
        let minutes = max(1, Int((Double(abs(delaySeconds)) / 60.0).rounded()))
        if delaySeconds > 0 {
            liveStatus = .delayed
            liveStatusDetail = "+\(minutes)m"
        } else {
            liveStatus = .early
            liveStatusDetail = "−\(minutes)m"
        }
    }

    /// Timetable origin/destination from the stop spine (for Live Activity seeding).
    /// Prefers official Schedule/Trip timetable; falls back to the board card clocks the user tapped.
    func scheduledCorridorDates(fallbackDepart: Date, fallbackArrive: Date) -> (depart: Date, arrive: Date) {
        let spineDepart = stops.first?.scheduledTime
        let spineArrive = stops.last?.scheduledTime
        let depart: Date = spineDepart ?? fallbackDepart
        let arrive: Date = spineArrive ?? fallbackArrive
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
            // Significant delay shifts expected arrival.
            if let delay, abs(delay) >= 60 {
                return scheduled.arrive.addingTimeInterval(TimeInterval(delay))
            }
            if let actual = stops.last?.actualTime { return actual }
            // Prefer schedule spine over board fallback (board may still invent arrival).
            return stops.last?.scheduledTime ?? stops.last?.time ?? fallbackArrive
        }()

        return (depart, arrive)
    }

    func displayedDurationLabel(fallbackDepart: Date, fallbackArrive: Date, fallbackDuration: String) -> String {
        let clocks = displayedCorridorDates(fallbackDepart: fallbackDepart, fallbackArrive: fallbackArrive)
        let minutes = max(1, Int(round(clocks.arrive.timeIntervalSince(clocks.depart) / 60)))
        if stops.isEmpty, liveDelaySeconds == nil {
            return fallbackDuration
        }
        return FlightyTheme.durationLabel(minutes: minutes)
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
            return
        }

        do {
            // Fares API uses schedule codes (BR/BE/WE), not app display codes (BP/BR2/WN).
            let response = try await service.getFares(from: fareFrom, to: fareTo)
            routeFare = response.primaryFare
            await TripDetailFareCache.shared.store(from: fareFrom, to: fareTo, fare: response.primaryFare)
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
            case .all: return "All"
            case .train: return "Train"
            }
        }
    }

    /// Union board can show trains leaving Union (departures) or arriving into Union (arrivals).
    enum BoardDirection: String, CaseIterable, Identifiable {
        case departures
        case arrivals

        var id: String { rawValue }

        var title: String {
            switch self {
            case .departures: return "Departures"
            case .arrivals: return "Arrivals"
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
    @Published var boardDirection: BoardDirection = .departures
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

    func loadDepartures(requestID: UUID? = nil, forceRefresh: Bool = false) async {
        let currentRequestID = requestID ?? boardRequestID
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
                .compactMap(Self.mapUnionTrip(_:))
                .sorted { $0.trip.departDate < $1.trip.departDate }
                .filter { $0.trip.mode == .train }
            let mappedWithNextService = Self.applyNextServicePlatforms(platforms, to: rawMapped)
            let mapped = Self.enrichWithScheduledPlatforms(
                mappedWithNextService,
                patterns: platformPatterns,
                savedTrips: TrainTrackingManager.shared.savedTrips,
                activeTrackingPayload: TrainTrackingManager.shared.activeTrackingPayload
            )

            // Paint the live board immediately; schedule enrichment can finish in the background.
            // Keep already-resolved termini so cards don't flash UNION-#### placeholders.
            applyUnionEntries(mapped, preserveResolvedDestinations: true)
            isLoading = false
            isShowingCachedData = false
            error = nil

            let enriched = await enrichTripsWithSchedule(mapped)
            let enrichedWithScheduled = Self.enrichWithScheduledPlatforms(
                enriched,
                patterns: platformPatterns,
                savedTrips: TrainTrackingManager.shared.savedTrips,
                activeTrackingPayload: TrainTrackingManager.shared.activeTrackingPayload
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
        isLoading = false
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
        activeTrackingPayload: TripReminderPayload? = nil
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
                let updated = entry.trip.withLikelyPlatform(number)
                return (source: entry.source, trip: updated, destination: entry.destination)
            }

            // 2. Check saved trips in My Trains
            if let saved = savedTrips.first(where: {
                ($0.tripNumber != nil && $0.tripNumber == entry.trip.tripNumber) ||
                (abs($0.departureDate.timeIntervalSince(entry.trip.departDate)) < 120 && $0.fromCode == "UN")
            }),
               let savedPlatform = saved.platformText,
               let number = ShellTripFactory.platformNumber(from: savedPlatform) {
                let updated = entry.trip.withLikelyPlatform(number)
                return (source: entry.source, trip: updated, destination: entry.destination)
            }

            // 3. Check historical learned patterns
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

        if isLiveDeparturesPath {
            await loadDepartures(requestID: requestID, forceRefresh: forceRefresh)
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
    func updateServiceDate(_ date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        guard !Calendar.current.isDate(day, inSameDayAs: selectedServiceDate) else { return }
        selectedServiceDate = day
        resetBoardState()
        Task { await reloadBoardForContextChange() }
    }

    /// Switch between departures (leaving Union) and arrivals (into Union).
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

    private func hasSoonUnionDeparture(now: Date) -> Bool {
        trips.contains { isSoonUnionDeparture($0, now: now) }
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

    private func scheduleNextRefresh() {
        refreshTimer?.invalidate()
        guard settings.autoRefreshDepartures, isLiveDeparturesPath else { return }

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
        return upper.hasPrefix("UNION-") || upper == "—" || upper.isEmpty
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

                let validArrival = TransitDateParser.sanitizeArrivalDate(departureDate: departDate, arrivalDate: arrivalDate)
                let travelMinutes = max(1, Int(validArrival.timeIntervalSince(departDate) / 60))
                return GoViewModel.GoTrip(
                    tripNumber: matchedTrip.number ?? trip.tripNumber,
                    lineCode: normalizedLineCode(matchedTrip.line ?? service.code),
                    lineName: trip.lineName,
                    departDate: departDate,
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
                        referenceDate: departDate,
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

    static func mapUnionTrip(_ trip: UnionDepartureTrip) -> (source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)? {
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
            duration: FlightyTheme.durationLabel(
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
            stopCode: "—",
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
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code?.uppercased() ?? ""
        }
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
        FlightyTheme.durationLabel(minutes: minutes)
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
