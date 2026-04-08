import Foundation
import Combine
import SwiftUI
import CoreLocation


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
        let time: Date
        let isMajor: Bool

        var id: String { "\(code)-\(time.timeIntervalSince1970)" }
    }

    @Published var fromStation: GOStation = .union
    @Published var toStation: GOStation = .union
    @Published var hasManualFrom = false

    @Published var trips: [GoTrip] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var lastUpdated: Date?
    @Published var searchText: String = ""
    @Published var includeBuses = true
    @Published var routeFare: FareQuote?
    @Published var nextAvailableTrip: GoTrip?
    @Published var selectedServiceDate: Date = Date()

    @Published var showFromPicker = false
    @Published var showToPicker = false

    private let service: GOTransitService
    private let settings: AppSettings
    private let platformPatternsKey = SharedDefaults.platformPatternsKey
    private var refreshTimer: Timer?
    private var platformBootstrapTask: Task<Void, Never>?
    private var loadTripsRequestID = UUID()
    private var cancellables = Set<AnyCancellable>()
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
                likelyPlatform: likelyPlatform ?? scheduled.likelyPlatform,
                likelyPlatformConfidence: likelyPlatformConfidence ?? scheduled.likelyPlatformConfidence,
                likelyPlatformSampleSize: likelyPlatformSampleSize ?? scheduled.likelyPlatformSampleSize,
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

    private var fareRouteKey: String {
        "\(fromStation.stopCode)|\(toStation.stopCode)"
    }

    var filteredTrips: [GoTrip] {
        let modeFiltered = includeBuses ? trips : trips.filter { $0.mode == .train }
        let q = searchText.trimmingCharacters(in: .whitespaces)
        let searched: [GoTrip]
        if q.isEmpty {
            searched = modeFiltered
        } else {
            searched = modeFiltered.filter {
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
        includeBuses = self.settings.showBusesByDefault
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
        observeSettings()
    }

    private func observeSettings() {
        settings.$showBusesByDefault
            .receive(on: RunLoop.main)
            .sink { [weak self] showBuses in
                self?.includeBuses = showBuses
            }
            .store(in: &cancellables)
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
            toStation = (fromStation.stopCode == "UN") ? GOStation.all[1] : .union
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
            fromStation = (toStation.stopCode == "UN") ? GOStation.all[1] : .union
        }
        routeFare = cachedFare(for: fareRouteKey)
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

    func loadTrips() async {
        let requestID = UUID()
        loadTripsRequestID = requestID

        guard !sameStation else {
            trips = []
            routeFare = nil
            nextAvailableTrip = nil
            isLoading = false
            return
        }

        isLoading = true
        error = nil
        routeFare = cachedFare(for: fareRouteKey)
        nextAvailableTrip = nil

        do {
            async let fareTask = loadFareSummary(from: fromStation.stopCode, to: toStation.stopCode, routeKey: fareRouteKey)

            if isSelectedDateToday {
                let liveStopCode = normalizedScheduleStopCode(fromStation.stopCode)
                let response = try await service.getNextService(stopCode: liveStopCode)
                guard loadTripsRequestID == requestID else { return }

                let parsedTrips = parseNextService(response)
                if !parsedTrips.isEmpty {
                    if parsedTrips.count < 6 {
                        let scheduledTrips = await loadScheduledTrips(for: selectedServiceDate)
                        trips = annotateLastTrain(on: selectedServiceDate, mergeLiveTrips(parsedTrips, withScheduled: scheduledTrips))
                    } else {
                        trips = annotateLastTrain(on: selectedServiceDate, parsedTrips)
                    }
                } else {
                    trips = annotateLastTrain(on: selectedServiceDate, await loadScheduledTrips(for: selectedServiceDate))
                }
            } else {
                trips = annotateLastTrain(on: selectedServiceDate, await loadScheduledTrips(for: selectedServiceDate))
            }

            let fare = await fareTask
            guard loadTripsRequestID == requestID else { return }
            routeFare = fare
        } catch {
            guard loadTripsRequestID == requestID else { return }

            async let fareTask = loadFareSummary(from: fromStation.stopCode, to: toStation.stopCode, routeKey: fareRouteKey)

            let scheduledTrips = await loadScheduledTrips(for: selectedServiceDate)
            if scheduledTrips.isEmpty {
                self.error = error.localizedDescription
                trips = []
            } else {
                trips = annotateLastTrain(on: selectedServiceDate, scheduledTrips)
            }

            let fare = await fareTask
            guard loadTripsRequestID == requestID else { return }
            routeFare = fare
        }

        if trips.isEmpty && isSelectedDateToday {
            let upcomingTrips = await loadNextAvailableTrips(from: selectedServiceDate)
            guard loadTripsRequestID == requestID else { return }
            trips = annotateLastTrain(on: selectedServiceDate, Array(upcomingTrips.prefix(10)))
            nextAvailableTrip = upcomingTrips.first
        } else {
            nextAvailableTrip = nil
        }

        guard loadTripsRequestID == requestID else { return }
        lastUpdated = Date()
        isLoading = false
        if settings.autoRefreshDepartures, isSelectedDateToday, refreshTimer != nil {
            scheduleNextRefresh()
        }
        print("[GoViewModel] \(fromStation.stopCode) -> \(toStation.stopCode) | trips=\(trips.count) | sample=\(trips.prefix(3).map { "\($0.departDate.formattedTransitTime(using: settings.timeFormat)) \($0.lineCode ?? "-")" }.joined(separator: ", "))")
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
            let response = try await service.getFares(from: from, to: to)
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
            if !sharedLines.isEmpty, !sharedLines.contains(lineCode) {
                droppedByLine += line.extractedTrips.count
                continue
            }

            let mode: ServiceMode = GOLine.find(code: lineCode) != nil ? .train : .bus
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

    private func isTripCompatibleWithRoute(_ trip: TripService, lineCode: String, directionName: String?) -> Bool {
        let destination = (trip.destinationName ?? directionName ?? "").lowercased()
        let destinationCode = normalizedScheduleStopCode(trip.destinationCode ?? "")

        // Commuter case: when heading to Union, keep only Union-bound trips.
        if toStation.stopCode == "UN" && fromStation.stopCode != "UN" {
            return destination.contains("union") || destinationCode == "UN"
        }

        // Outbound case: from Union to elsewhere, drop Union-bound trips and
        // trains whose destination terminates before the selected station.
        if fromStation.stopCode == "UN" && toStation.stopCode != "UN" {
            guard !(destination.contains("union") || destinationCode == "UN") else { return false }
            if let destinationStation = inferredDestinationStation(code: trip.destinationCode, name: trip.destinationName ?? directionName),
               let destinationIndex = stationIndex(on: lineCode, station: destinationStation),
               let targetIndex = stationIndex(on: lineCode, station: toStation) {
                return destinationIndex >= targetIndex
            }
            return true
        }

        return true
    }

    private func inferredDestinationStation(code: String?, name: String?) -> GOStation? {
        if let station = GOStation.station(forStopCode: code) {
            return station
        }

        guard let name else { return nil }
        let normalizedName = normalizedDestinationName(name)
        return GOStation.all.first { station in
            normalizedDestinationName(station.name) == normalizedName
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

    private func loadScheduledTrips(for serviceDate: Date) async -> [GoTrip] {
        let fromCode = normalizedScheduleStopCode(fromStation.stopCode)
        let toCode = normalizedScheduleStopCode(toStation.stopCode)

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HHmm"
        let calendar = Calendar.current
        let now = Date()
        let startOfDay = calendar.startOfDay(for: serviceDate)
        let endOfDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: startOfDay) ?? serviceDate

        do {
            var result: [GoTrip] = []

            var seenKeys = Set<String>()
            for hourOffset in stride(from: 0, through: 22, by: 2) {
                guard let windowStart = calendar.date(byAdding: .hour, value: hourOffset, to: startOfDay) else { continue }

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
                              departDate >= startOfDay,
                              departDate <= endOfDay else {
                            continue
                        }

                        let travelMinutes = max(1, Int(arriveDate.timeIntervalSince(departDate) / 60))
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
                        let express = inferExpress(
                            for: preferredTrip.stops?.stop,
                            lineCode: lineCode,
                            fromCode: fromCode,
                            toCode: toCode
                        )
                        let minuteBucket = Int(departDate.timeIntervalSince1970 / 60)
                        let key = "\(preferredTrip.number ?? "-")|\(lineCode)|\(minuteBucket)"
                        guard seenKeys.insert(key).inserted else { continue }

                        result.append(GoTrip(
                            tripNumber: preferredTrip.number,
                            lineCode: lineCode,
                            lineName: GOLine.find(code: lineCode)?.name ?? preferredTrip.display ?? lineCode,
                            departDate: departDate,
                            arrivalDate: arriveDate,
                            duration: formattedDuration(minutes: travelMinutes),
                            platform: nil,
                            likelyPlatform: nil,
                            likelyPlatformConfidence: nil,
                            likelyPlatformSampleSize: nil,
                            status: departDate < now ? .departed : .scheduled,
                            statusDetail: nil,
                            mode: mode,
                            timelineStops: buildTimelineStops(
                                from: preferredTrip.stops?.stop,
                                referenceDate: departDate,
                                fromCode: fromCode,
                                toCode: toCode
                            ),
                            isExpress: express
                        ))
                    }
                }

            }

            return result
                .sorted { $0.departDate < $1.departDate }
                .map { trip in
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
        } catch {
            return []
        }
    }

    private func loadNextAvailableTrips(from referenceDate: Date, limit: Int = 20, maxHoursAhead: Int = 36) async -> [GoTrip] {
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
                        guard mode == .train else { continue }
                        let express = inferExpress(
                            for: preferredTrip.stops?.stop,
                            lineCode: lineCode,
                            fromCode: fromCode,
                            toCode: toCode
                        )

                        let minuteBucket = Int(departDate.timeIntervalSince1970 / 60)
                        let key = "\(preferredTrip.number ?? "-")|\(lineCode)|\(minuteBucket)"
                        guard seenKeys.insert(key).inserted else { continue }

                        let travelMinutes = max(1, Int(arriveDate.timeIntervalSince(departDate) / 60))
                        let candidate = GoTrip(
                            tripNumber: preferredTrip.number,
                            lineCode: lineCode,
                            lineName: GOLine.find(code: lineCode)?.name ?? preferredTrip.display ?? lineCode,
                            departDate: departDate,
                            arrivalDate: arriveDate,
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
                                referenceDate: departDate,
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
        switch code {
        case "BP": return "BR"   // Brampton Innovation District
        case "BR2": return "BR"  // Bramalea/Brampton variants in static list
        default: return code
        }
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
                        ?? GOStation.displayName(forStopCode: denormalizedStationCode(code)),
                    time: date,
                    isMajor: stop.isMajor ?? false
                )
            }

        guard !mapped.isEmpty else { return nil }

        let normalizedFrom = normalizedScheduleStopCode(fromCode)
        let normalizedTo = normalizedScheduleStopCode(toCode)

        guard let startIndex = mapped.firstIndex(where: { normalizedScheduleStopCode($0.code) == normalizedFrom }),
              let endIndex = mapped.lastIndex(where: { normalizedScheduleStopCode($0.code) == normalizedTo }),
              startIndex <= endIndex else {
            return mapped
        }

        return Array(mapped[startIndex...endIndex])
    }

    private func denormalizedStationCode(_ code: String) -> String {
        switch code {
        case "BR": return "BP"
        case "MM": return "MM"
        case "LB": return "LB"
        default: return code
        }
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
        let interval = recommendedRefreshInterval()

        refreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.loadTrips()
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

    func loadIfNeeded(for trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) async {
        let tripKey = [trip.tripNumber ?? "-", trip.lineCode ?? "-", String(Int(trip.departDate.timeIntervalSince1970))].joined(separator: "|")

        if loadedTripKey == tripKey { return }
        if let existingStops = trip.timelineStops, !existingStops.isEmpty {
            stops = existingStops
            loadedTripKey = tripKey
            error = nil
            return
        }

        isLoading = true
        error = nil
        defer { isLoading = false }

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
                maxJourney: 5
            )

            let response = try JSONDecoder().decode(ScheduleJourneyResponse.self, from: data)
            let matchedStops = response.schJourneys?
                .flatMap { $0.services ?? [] }
                .compactMap { service -> [GoViewModel.TimelineStop]? in
                    guard let tripStops = matchingTrip(in: service, trip: trip)?.stops?.stop else { return nil }
                    return buildTimelineStops(
                        from: tripStops,
                        referenceDate: trip.departDate,
                        fromCode: from.stopCode,
                        toCode: to.stopCode
                    )
                }
                .first(where: { !$0.isEmpty })

            if let matchedStops, !matchedStops.isEmpty {
                stops = matchedStops
                loadedTripKey = tripKey
            } else {
                try await loadTripScheduleFallback(for: trip, tripKey: tripKey)
            }
        } catch {
            do {
                try await loadTripScheduleFallback(for: trip, tripKey: tripKey)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func loadTripScheduleFallback(for trip: GoViewModel.GoTrip, tripKey: String) async throws {
        guard let tripNumber = trip.tripNumber else {
            error = "No stop-by-stop data available for this trip yet."
            return
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let data = try await service.getTripSchedule(
            date: formatter.string(from: trip.departDate),
            tripNumber: tripNumber
        )
        let parsedStops = try parseTripScheduleStops(from: data, referenceDate: trip.departDate)
        if parsedStops.isEmpty {
            error = "No stop-by-stop data available for this trip yet."
        } else {
            stops = parsedStops
            loadedTripKey = tripKey
            error = nil
        }
    }

    private func matchingTrip(in service: JourneyService,
                              trip: GoViewModel.GoTrip) -> JourneyTrip? {
        let serviceTrips = service.trips?.trip ?? []

        if let exact = serviceTrips.first(where: { $0.number == trip.tripNumber }) {
            return exact
        }

        let normalizedLine = normalizedLineCode(trip.lineCode)
        return serviceTrips.first {
            normalizedLineCode($0.line) == normalizedLine
        }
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
                        ?? GOStation.displayName(forStopCode: denormalizedStationCode(code)),
                    time: date,
                    isMajor: stop.isMajor ?? false
                )
            }

        guard !mapped.isEmpty else { return nil }

        let normalizedFrom = normalizedScheduleStopCode(fromCode)
        let normalizedTo = normalizedScheduleStopCode(toCode)

        guard let startIndex = mapped.firstIndex(where: { normalizedScheduleStopCode($0.code) == normalizedFrom }),
              let endIndex = mapped.lastIndex(where: { normalizedScheduleStopCode($0.code) == normalizedTo }),
              startIndex <= endIndex else {
            return mapped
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
        switch code {
        case "BP": return "BR"
        case "BR2": return "BR"
        default: return code
        }
    }

    private func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    private func denormalizedStationCode(_ code: String) -> String {
        switch code {
        case "BR": return "BP"
        default: return code
        }
    }

    private func parseTripScheduleStops(from data: Data, referenceDate: Date) throws -> [GoViewModel.TimelineStop] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.noData
        }

        let dictionaries = findStopDictionaries(in: object)
        let mapped = dictionaries.compactMap { dictionary -> GoViewModel.TimelineStop? in
            guard let code = value(forKeys: ["Code", "StopCode", "LocationCode"], in: dictionary) as? String else {
                return nil
            }

            let name = (value(forKeys: ["PublicStopName", "StopName", "Name"], in: dictionary) as? String)
                ?? GOStation.displayName(forStopCode: code)

            let rawTime = value(forKeys: ["sortingTime", "SortingTime", "Time", "DepartureTime", "ScheduledTime"], in: dictionary) as? String
            guard let time = parseTimelineDate(rawTime, reference: referenceDate) else { return nil }

            return GoViewModel.TimelineStop(
                code: code,
                name: name,
                time: time,
                isMajor: ((value(forKeys: ["IsMajor", "isMajor"], in: dictionary) as? Bool) ?? false)
            )
        }

        return mapped.sorted { $0.time < $1.time }
    }

    private func findStopDictionaries(in object: Any) -> [[String: Any]] {
        if let dictionary = object as? [String: Any] {
            if let stopsContainer = dictionary["Stops"] as? [String: Any],
               let stops = stopsContainer["Stop"] as? [[String: Any]] {
                return stops
            }
            if let stops = dictionary["Stop"] as? [[String: Any]] {
                return stops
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

    private func value(forKeys keys: [String], in dictionary: [String: Any]) -> Any? {
        for key in keys {
            if let value = dictionary[key] {
                return value
            }
        }
        return nil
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
                ($0.stopCode?.localizedCaseInsensitiveContains(query) ?? false)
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
        guard let stopCode = stop.stopCode else { return }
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
@MainActor
class AlertsViewModel: ObservableObject {
    @Published var serviceAlerts: [ServiceAlert] = []
    @Published var infoAlerts:    [ServiceAlert] = []
    @Published var isLoading = false
    @Published var error: String?

    var allAlerts: [ServiceAlert] { serviceAlerts + infoAlerts }

    private let service: GOTransitService

    init(service: GOTransitService? = nil) {
        self.service = service ?? .shared
    }

    func loadAlerts() async {
        isLoading = true
        async let sa = service.getServiceAlerts()
        async let ia = service.getInfoAlerts()
        do {
            let (s, i) = try await (sa, ia)
            serviceAlerts = s.serviceAlerts ?? []
            infoAlerts    = i.serviceAlerts ?? []
        } catch {
            self.error    = error.localizedDescription
            serviceAlerts = []
            infoAlerts = []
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
                fromStop: from.stopCode ?? "",
                toStop: to.stopCode ?? "",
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

@MainActor
final class TripDetailViewModel: ObservableObject {
    @Published var stops: [GoViewModel.TimelineStop] = []
    @Published var isLoading = false
    @Published var error: String?

    private let departure: Departure
    private let service: GOTransitService

    init(departure: Departure, service: GOTransitService? = nil) {
        self.departure = departure
        self.service = service ?? .shared
    }

    func loadTripStops() async {
        guard let tripNumber = departure.tripNumber else { return }

        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_CA_POSIX")
            formatter.dateFormat = "yyyyMMdd"
            let data = try await service.getTripSchedule(
                date: formatter.string(from: Date()),
                tripNumber: tripNumber
            )
            stops = try parseTripScheduleStops(from: data)
        } catch {
            self.error = error.localizedDescription
            stops = []
        }
    }

    private func parseTripScheduleStops(from data: Data) throws -> [GoViewModel.TimelineStop] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.noData
        }

        let dictionaries = findStopDictionaries(in: object)
        let mapped = dictionaries.compactMap { dictionary -> GoViewModel.TimelineStop? in
            guard let code = value(forKeys: ["Code", "StopCode", "LocationCode"], in: dictionary) as? String else {
                return nil
            }

            let name = (value(forKeys: ["PublicStopName", "StopName", "Name"], in: dictionary) as? String)
                ?? GOStation.displayName(forStopCode: code)

            let rawTime = value(forKeys: ["sortingTime", "SortingTime", "Time", "DepartureTime", "ScheduledTime"], in: dictionary) as? String
            guard let time = parseTimelineDate(rawTime) else { return nil }

            return GoViewModel.TimelineStop(
                code: code,
                name: name,
                time: time,
                isMajor: ((value(forKeys: ["IsMajor", "isMajor"], in: dictionary) as? Bool) ?? false)
            )
        }

        return mapped.sorted { $0.time < $1.time }
    }

    private func findStopDictionaries(in object: Any) -> [[String: Any]] {
        if let dictionary = object as? [String: Any] {
            if let stopsContainer = dictionary["Stops"] as? [String: Any],
               let stops = stopsContainer["Stop"] as? [[String: Any]] {
                return stops
            }
            if let stops = dictionary["Stop"] as? [[String: Any]] {
                return stops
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

    private func value(forKeys keys: [String], in dictionary: [String: Any]) -> Any? {
        for key in keys {
            if let value = dictionary[key] {
                return value
            }
        }
        return nil
    }

    private func parseTimelineDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }

        let fullFormatter = DateFormatter()
        fullFormatter.locale = Locale(identifier: "en_CA_POSIX")
        fullFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let fullDate = fullFormatter.date(from: raw) {
            return fullDate
        }

        if let transitTime = raw.transitDate() {
            let calendar = Calendar.current
            let day = calendar.startOfDay(for: Date())
            let components = calendar.dateComponents([.hour, .minute, .second], from: transitTime)
            return calendar.date(byAdding: components, to: day)
        }

        return nil
    }
}

@MainActor
final class UnionViewModel: ObservableObject {
    enum Filter: String, CaseIterable, Identifiable {
        case all
        case train
        case bus

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "All"
            case .train: return "Train"
            case .bus: return "Bus"
            }
        }
    }

    @Published var departures: [Departure] = []
    @Published var trips: [GoViewModel.GoTrip] = []
    @Published var destinationStations: [String: GOStation] = [:]
    @Published var isLoading = false
    @Published var error: String?
    @Published var filter: Filter = .all
    @Published var lastUpdated: Date?

    private let service: GOTransitService

    init(service: GOTransitService? = nil) {
        self.service = service ?? .shared
    }

    var filteredDepartures: [Departure] {
        departures.filter { departure in
            switch filter {
            case .all:
                return true
            case .train:
                return departure.unionMode == .train
            case .bus:
                return departure.unionMode == .bus
            }
        }
    }

    var filteredTrips: [GoViewModel.GoTrip] {
        trips.filter { trip in
            switch filter {
            case .all:
                return true
            case .train:
                return trip.mode == .train
            case .bus:
                return trip.mode == .bus
            }
        }
    }

    var availableFilters: [Filter] {
        var filters: [Filter] = [.all]
        if trips.contains(where: { $0.mode == .train }) {
            filters.append(.train)
        }
        if trips.contains(where: { $0.mode == .bus }) {
            filters.append(.bus)
        }
        return filters
    }

    func loadDepartures() async {
        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            let response = try await service.getUnionDepartures()
            let unionTrips = response.allDepartures?.trip ?? []
            let mapped = unionTrips
                .compactMap(Self.mapUnionTrip(_:))
                .sorted { $0.trip.departDate < $1.trip.departDate }
            let enriched = await enrichTripsWithSchedule(mapped)
            departures = enriched.map { Self.departure(from: $0.source) }
            trips = enriched.map(\.trip)
            destinationStations = Dictionary(uniqueKeysWithValues: enriched.map { ($0.trip.id, $0.destination) })
            if !availableFilters.contains(filter) {
                filter = .all
            }
            lastUpdated = Date()
        } catch {
            self.error = error.localizedDescription
            departures = []
            trips = []
            destinationStations = [:]
            if !availableFilters.contains(filter) {
                filter = .all
            }
        }
    }

    func destinationStation(for trip: GoViewModel.GoTrip) -> GOStation {
        terminalDestination(for: trip, fallback: destinationStations[trip.id] ?? GOStation.union)
    }

    private func enrichTripsWithSchedule(
        _ entries: [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)]
    ) async -> [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)] {
        var enriched: [(source: UnionDepartureTrip, trip: GoViewModel.GoTrip, destination: GOStation)] = []
        enriched.reserveCapacity(entries.count)

        for entry in entries {
            let targetDestination = terminalDestination(for: entry.trip, fallback: entry.destination)

            guard entry.trip.mode == .train,
                  targetDestination.stopCode != GOStation.union.stopCode,
                  let scheduledTrip = await scheduledMetadata(for: entry.trip, to: targetDestination) else {
                enriched.append((
                    source: entry.source,
                    trip: entry.trip,
                    destination: targetDestination
                ))
                continue
            }

            enriched.append((
                source: entry.source,
                trip: entry.trip.mergedWithScheduledMetadata(scheduledTrip),
                destination: targetDestination
            ))
        }

        return enriched
    }

    private func terminalDestination(for trip: GoViewModel.GoTrip, fallback: GOStation) -> GOStation {
        guard trip.mode == .train else { return fallback }
        let stations = GOStation.stations(forLine: normalizedLineCode(trip.lineCode))
        return stations.last ?? fallback
    }

    private func scheduledMetadata(for trip: GoViewModel.GoTrip, to destination: GOStation) async -> GoViewModel.GoTrip? {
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
                        ?? GOStation.displayName(forStopCode: denormalizedStationCode(code)),
                    time: date,
                    isMajor: stop.isMajor ?? false
                )
            }

        guard !mapped.isEmpty else { return nil }

        let normalizedFrom = normalizedScheduleStopCode(fromCode)
        let normalizedTo = normalizedScheduleStopCode(toCode)

        guard let startIndex = mapped.firstIndex(where: { normalizedScheduleStopCode($0.code) == normalizedFrom }),
              let endIndex = mapped.lastIndex(where: { normalizedScheduleStopCode($0.code) == normalizedTo }),
              startIndex <= endIndex else {
            return mapped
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
        switch code {
        case "BP": return "BR"
        case "BR2": return "BR"
        default: return code
        }
    }

    private func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    private func denormalizedStationCode(_ code: String) -> String {
        switch code {
        case "BR": return "BP"
        default: return code
        }
    }

    private func formattedDuration(minutes: Int) -> String {
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        if hours == 0 { return "\(remainingMinutes)m" }
        if remainingMinutes == 0 { return "\(hours)h" }
        return "\(hours)h \(remainingMinutes)m"
    }
}
