import Foundation
import CoreLocation

enum WidgetServiceScopeValue: String, Codable, CaseIterable, Sendable {
    case trainsOnly
    case includeBuses

    var includesBuses: Bool {
        false
    }
}

enum WidgetDepartureMode: String, Codable, Hashable {
    case train
    case bus
}

struct WidgetRouteSelection: Hashable {
    let fromStation: GOStation
    let toStation: GOStation
    let serviceScope: WidgetServiceScopeValue

    var routeLabel: String {
        "\(fromStation.displayName) → \(toStation.displayName)"
    }
}

struct WidgetDepartureItem: Identifiable, Hashable {
    let id: String
    let tripNumber: String?
    let lineCode: String?
    let lineName: String
    let departDate: Date
    let status: DepartureStatus
    let statusDetail: String?
    let mode: WidgetDepartureMode
    let platform: String?
    let predictedPlatform: String?
    let fareSummary: String?
    let isExpress: Bool
    let isLastTrainToday: Bool

    init(
        id: String,
        tripNumber: String?,
        lineCode: String?,
        lineName: String,
        departDate: Date,
        status: DepartureStatus,
        statusDetail: String?,
        mode: WidgetDepartureMode,
        platform: String?,
        predictedPlatform: String?,
        fareSummary: String?,
        isExpress: Bool = false,
        isLastTrainToday: Bool = false
    ) {
        self.id = id
        self.tripNumber = tripNumber
        self.lineCode = lineCode
        self.lineName = lineName
        self.departDate = departDate
        self.status = status
        self.statusDetail = statusDetail
        self.mode = mode
        self.platform = platform
        self.predictedPlatform = predictedPlatform
        self.fareSummary = fareSummary
        self.isExpress = isExpress
        self.isLastTrainToday = isLastTrainToday
    }

    var badgeText: String? {
        switch mode {
        case .train:
            if let platform, !platform.isEmpty {
                return "Platform \(platform)"
            }
            if let predictedPlatform, !predictedPlatform.isEmpty {
                return "Platform \(predictedPlatform)"
            }
            return "Platform --"
        case .bus:
            return fareSummary ?? "Bus"
        }
    }

    var usesPlatformPlaceholder: Bool {
        mode == .train && (platform == nil || platform?.isEmpty == true) && (predictedPlatform == nil || predictedPlatform?.isEmpty == true)
    }

    func mergedWithScheduledMetadata(_ scheduled: WidgetDepartureItem) -> WidgetDepartureItem {
        WidgetDepartureItem(
            id: id,
            tripNumber: tripNumber ?? scheduled.tripNumber,
            lineCode: lineCode ?? scheduled.lineCode,
            lineName: lineName.isEmpty ? scheduled.lineName : lineName,
            departDate: departDate,
            status: status,
            statusDetail: statusDetail,
            mode: mode,
            platform: platform,
            predictedPlatform: predictedPlatform ?? scheduled.predictedPlatform,
            fareSummary: fareSummary ?? scheduled.fareSummary,
            isExpress: isExpress || scheduled.isExpress,
            isLastTrainToday: isLastTrainToday || scheduled.isLastTrainToday
        )
    }
}

struct WidgetRouteSnapshot {
    let selection: WidgetRouteSelection
    let departures: [WidgetDepartureItem]
    let lastUpdated: Date
    let errorMessage: String?
    let lockState: WidgetLockState?
}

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

struct GOTransitWidgetDataLoader {
    private let service: GOTransitService
    private let defaults: UserDefaults
    private let maxRows = 5

    init(service: GOTransitService? = nil, defaults: UserDefaults = SharedDefaults.userDefaults()) {
        self.service = service ?? .shared
        self.defaults = defaults
    }

    func defaultSelection(serviceScope: WidgetServiceScopeValue = .trainsOnly) -> WidgetRouteSelection {
        let fromCode = defaults.string(forKey: SharedDefaults.widgetInitialFromStopCodeKey)
            ?? defaults.string(forKey: "settings.lastFromStopCode")
        let toCode = defaults.string(forKey: SharedDefaults.widgetInitialToStopCodeKey)
            ?? defaults.string(forKey: "settings.lastToStopCode")

        let defaultFrom = GOStation.station(forStopCode: fromCode) ?? .union
        let fallbackTo = GOStation.station(forStopCode: "KI")
            ?? GOStation.all.first(where: { $0.stopCode != defaultFrom.stopCode })
            ?? .union
        let defaultTo = GOStation.station(forStopCode: toCode).flatMap { station in
            station.stopCode == defaultFrom.stopCode ? nil : station
        } ?? fallbackTo

        return WidgetRouteSelection(fromStation: defaultFrom, toStation: defaultTo, serviceScope: serviceScope)
    }

    func timeFormat() -> AppSettings.TimeFormat {
        let raw = defaults.string(forKey: "settings.timeFormat") ?? ""
        return AppSettings.TimeFormat(rawValue: raw) ?? .twelveHour
    }

    func placeholderSnapshot() -> WidgetRouteSnapshot {
        let selection = WidgetRouteSelection(
            fromStation: GOStation.station(forStopCode: "UN") ?? .union,
            toStation: GOStation.station(forStopCode: "KI") ?? .union,
            serviceScope: .trainsOnly
        )

        let now = Date()
        let sample = [
            WidgetDepartureItem(
                id: "placeholder-1",
                tripNumber: "3529",
                lineCode: "KI",
                lineName: "Kitchener",
                departDate: now.addingTimeInterval(12 * 60),
                status: .onTime,
                statusDetail: nil,
                mode: .train,
                platform: "4",
                predictedPlatform: nil,
                fareSummary: nil,
                isExpress: true,
                isLastTrainToday: false
            ),
            WidgetDepartureItem(
                id: "placeholder-2",
                tripNumber: "3531",
                lineCode: "KI",
                lineName: "Kitchener",
                departDate: now.addingTimeInterval(42 * 60),
                status: .delayed,
                statusDetail: "+6m",
                mode: .train,
                platform: nil,
                predictedPlatform: "5",
                fareSummary: nil,
                isExpress: false,
                isLastTrainToday: false
            ),
        ]

        return WidgetRouteSnapshot(selection: selection, departures: sample, lastUpdated: now, errorMessage: nil, lockState: nil)
    }

    func loadSnapshot(selection: WidgetRouteSelection) async -> WidgetRouteSnapshot {
        let entitlementSnapshot = SharedDefaults.widgetEntitlementSnapshot()
        guard entitlementSnapshot.hasAccess(to: .widgets) else {
            return WidgetRouteSnapshot(
                selection: selection,
                departures: [],
                lastUpdated: Date(),
                errorMessage: nil,
                lockState: .premiumRequired
            )
        }

        guard selection.fromStation.stopCode != selection.toStation.stopCode else {
            return WidgetRouteSnapshot(selection: selection, departures: [], lastUpdated: Date(), errorMessage: nil, lockState: nil)
        }

        do {
            async let fareTask = loadFareSummary(from: selection.fromStation.stopCode, to: selection.toStation.stopCode)
            let response = try await service.getNextService(stopCode: normalizedScheduleStopCode(selection.fromStation.stopCode))
            var trips = parseNextService(response, selection: selection)
            if trips.count < 6 {
                let scheduled = await loadScheduledTrips(selection: selection)
                trips = mergeTrips(live: trips, scheduled: scheduled)
            }

            let fare = await fareTask
            var decorated = annotateLastTrainToday(decorateFare(trips: trips, fare: fare, selection: selection))
            if decorated.isEmpty {
                let nextTrips = await loadNextAvailableTrips(selection: selection)
                decorated = annotateLastTrainToday(decorateFare(trips: nextTrips, fare: fare, selection: selection))
            }
            return WidgetRouteSnapshot(selection: selection, departures: Array(decorated.prefix(maxRows)), lastUpdated: Date(), errorMessage: nil, lockState: nil)
        } catch {
            var scheduled = await loadScheduledTrips(selection: selection)
            if scheduled.isEmpty {
                scheduled = await loadNextAvailableTrips(selection: selection)
            }
            let fare = await loadFareSummary(from: selection.fromStation.stopCode, to: selection.toStation.stopCode)
            let decorated = annotateLastTrainToday(decorateFare(trips: scheduled, fare: fare, selection: selection))
            return WidgetRouteSnapshot(
                selection: selection,
                departures: Array(decorated.prefix(maxRows)),
                lastUpdated: Date(),
                errorMessage: decorated.isEmpty ? error.localizedDescription : nil,
                lockState: nil
            )
        }
    }

    private func loadNextAvailableTrips(selection: WidgetRouteSelection, limit: Int = 20, maxHoursAhead: Int = 36) async -> [WidgetDepartureItem] {
        let fromCode = normalizedScheduleStopCode(selection.fromStation.stopCode)
        let toCode = normalizedScheduleStopCode(selection.toStation.stopCode)
        let now = Date()
        let calendar = Calendar.current
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HHmm"

        do {
            var results: [WidgetDepartureItem] = []
            var seen = Set<String>()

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
                              departDate > now else { continue }

                        let serviceTrips = service.trips?.trip ?? []
                        let destinationServingTrips = serviceTrips.filter {
                            tripServesDestination($0, fromCode: fromCode, toCode: toCode)
                        }
                        let preferredTrip = destinationServingTrips.first(where: {
                            GOLine.find(code: normalizedLineCode($0.line)) != nil
                        }) ?? destinationServingTrips.first
                        guard let preferredTrip else { continue }

                        let lineCode = normalizedLineCode(preferredTrip.line ?? service.code)
                        let mode: WidgetDepartureMode = GOLine.find(code: lineCode) != nil ? .train : .bus
                        guard selection.serviceScope.includesBuses || mode == .train else { continue }

                        let minuteBucket = Int(departDate.timeIntervalSince1970 / 60)
                        let key = "\(preferredTrip.number ?? "-")|\(lineCode)|\(minuteBucket)"
                        guard seen.insert(key).inserted else { continue }

                        let prediction = mode == .train
                            ? predictedPlatform(forTripNumber: preferredTrip.number, lineCode: lineCode, departDate: departDate, selection: selection, patterns: loadPlatformPatterns())
                            : nil

                        let candidate = WidgetDepartureItem(
                            id: key,
                            tripNumber: preferredTrip.number,
                            lineCode: lineCode,
                            lineName: GOLine.find(code: lineCode)?.name ?? lineDisplayName(from: preferredTrip.display) ?? lineCode,
                            departDate: departDate,
                            status: .scheduled,
                            statusDetail: nil,
                            mode: mode,
                            platform: nil,
                            predictedPlatform: prediction?.platform,
                            fareSummary: nil,
                            isExpress: inferExpress(
                                for: preferredTrip.stops?.stop,
                                lineCode: lineCode,
                                fromCode: fromCode,
                                toCode: toCode
                            ),
                            isLastTrainToday: false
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

    private func decorateFare(trips: [WidgetDepartureItem], fare: FareQuote?, selection: WidgetRouteSelection) -> [WidgetDepartureItem] {
        trips.map { trip in
            guard selection.serviceScope.includesBuses, trip.mode == .bus else { return trip }
            return WidgetDepartureItem(
                id: trip.id,
                tripNumber: trip.tripNumber,
                lineCode: trip.lineCode,
                lineName: trip.lineName,
                departDate: trip.departDate,
                status: trip.status,
                statusDetail: trip.statusDetail,
                mode: trip.mode,
                platform: nil,
                predictedPlatform: nil,
                fareSummary: fare?.displaySummary,
                isExpress: trip.isExpress,
                isLastTrainToday: trip.isLastTrainToday
            )
        }
    }

    private func annotateLastTrainToday(_ trips: [WidgetDepartureItem]) -> [WidgetDepartureItem] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let lastTrainTodayID = trips
            .filter {
                $0.mode == .train &&
                $0.status != .cancelled &&
                $0.departDate >= today &&
                $0.departDate < endOfToday
            }
            .max(by: { $0.departDate < $1.departDate })?
            .id

        return trips.map { trip in
            return WidgetDepartureItem(
                id: trip.id,
                tripNumber: trip.tripNumber,
                lineCode: trip.lineCode,
                lineName: trip.lineName,
                departDate: trip.departDate,
                status: trip.status,
                statusDetail: trip.statusDetail,
                mode: trip.mode,
                platform: trip.platform,
                predictedPlatform: trip.predictedPlatform,
                fareSummary: trip.fareSummary,
                isExpress: trip.isExpress,
                isLastTrainToday: lastTrainTodayID == trip.id
            )
        }
    }

    private func mergeTrips(live: [WidgetDepartureItem], scheduled: [WidgetDepartureItem]) -> [WidgetDepartureItem] {
        var merged = Dictionary(uniqueKeysWithValues: live.map { ($0.id, $0) })
        for trip in scheduled {
            if let existing = merged[trip.id] {
                merged[trip.id] = existing.mergedWithScheduledMetadata(trip)
            } else {
                merged[trip.id] = trip
            }
        }
        return Array(merged.values).sorted { $0.departDate < $1.departDate }
    }

    private func loadFareSummary(from: String, to: String) async -> FareQuote? {
        do {
            // Fares API uses schedule codes (BR/BE/WE), not app display codes (BP/BR2/WN).
            let response = try await service.getFares(
                from: normalizedFareStopCode(from),
                to: normalizedFareStopCode(to)
            )
            return response.primaryFare
        } catch {
            return nil
        }
    }

    /// Maps app station codes to the codes Metrolinx `/Fares` expects.
    private func normalizedFareStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    private func parseNextService(_ response: NextServiceResponse, selection: WidgetRouteSelection) -> [WidgetDepartureItem] {
        guard let lines = response.nextService?.lines else { return [] }

        let now = Date()
        let horizonEnd = now.addingTimeInterval(8 * 60 * 60)
        let sharedLines = Set(selection.fromStation.lines).intersection(Set(selection.toStation.lines))
        var result: [WidgetDepartureItem] = []
        let patterns = loadPlatformPatterns()

        for line in lines {
            let lineCode = normalizedLineCode(line.lineCode)
            let mode: WidgetDepartureMode = GOLine.find(code: lineCode) != nil ? .train : .bus
            // Impossible OD (no shared corridor) must not invent widget rows from distance.
            if mode == .train, sharedLines.isEmpty {
                continue
            }
            if !sharedLines.isEmpty, !sharedLines.contains(lineCode) {
                continue
            }

            if !selection.serviceScope.includesBuses && mode == .bus {
                continue
            }

            for trip in line.extractedTrips {
                if !isTripCompatibleWithRoute(trip, lineCode: lineCode, directionName: line.directionName, selection: selection) {
                    continue
                }

                let scheduledDate = dateFromTransitTime(trip.scheduledDepartureTime ?? trip.scheduledTime ?? "", reference: now)
                let computedDate = dateFromTransitTime(trip.computedDepartureTime ?? trip.estimatedTime ?? "", reference: now)
                let fallbackDate = trip.departureTimeRaw.flatMap { raw in
                    raw.isEmpty ? nil : dateFromTransitTime(raw, reference: now)
                }
                guard let initialDepartDate = scheduledDate ?? computedDate ?? fallbackDate else { continue }
                let departedRetentionWindow = now.addingTimeInterval(-30 * 60)
                guard initialDepartDate >= departedRetentionWindow, initialDepartDate <= horizonEnd else { continue }

                let reportedStatus = DepartureStatus(fromString: trip.status)
                let delayMinutes: Int? = {
                    guard let scheduledDate, let computedDate else { return nil }
                    return Int(round(computedDate.timeIntervalSince(scheduledDate) / 60))
                }()

                let departDate: Date = {
                    if let delayMinutes, delayMinutes > 0, let computedDate {
                        return computedDate
                    }
                    return scheduledDate ?? computedDate ?? initialDepartDate
                }()

                let status: DepartureStatus = {
                    if let delayMinutes {
                        if delayMinutes > 0 {
                            return .delayed
                        }
                        if reportedStatus == .cancelled || reportedStatus == .boarding || reportedStatus == .departed {
                            return reportedStatus
                        }
                        return departDate < now ? .departed : .onTime
                    }
                    if reportedStatus == .onTime || reportedStatus == .scheduled {
                        return departDate < now ? .departed : reportedStatus
                    }
                    return reportedStatus
                }()

                let statusDetail: String? = {
                    guard status == .delayed, let delayMinutes else { return nil }
                    return delayMinutes > 0 ? "+\(delayMinutes)m" : nil
                }()

                let observedPlatform = mode == .train ? trip.resolvedPlatform : nil
                let prediction = observedPlatform == nil ? predictedPlatform(for: trip, departDate: departDate, lineCode: lineCode, selection: selection, patterns: patterns) : nil
                let minuteBucket = Int(departDate.timeIntervalSince1970 / 60)
                let itemID = "\(trip.tripNumber ?? "-")|\(lineCode)|\(minuteBucket)"

                result.append(
                    WidgetDepartureItem(
                        id: itemID,
                        tripNumber: trip.tripNumber,
                        lineCode: lineCode,
                        lineName: line.lineName ?? trip.destinationName ?? GOLine.find(code: lineCode)?.name ?? lineCode,
                        departDate: departDate,
                        status: status,
                        statusDetail: statusDetail,
                        mode: mode,
                        platform: observedPlatform,
                        predictedPlatform: prediction?.platform,
                        fareSummary: nil,
                        isExpress: false,
                        isLastTrainToday: false
                    )
                )
            }
        }

        return result.sorted { $0.departDate < $1.departDate }
    }

    private func loadScheduledTrips(selection: WidgetRouteSelection) async -> [WidgetDepartureItem] {
        let fromCode = normalizedScheduleStopCode(selection.fromStation.stopCode)
        let toCode = normalizedScheduleStopCode(selection.toStation.stopCode)
        let now = Date()
        let horizonEnd = now.addingTimeInterval(8 * 60 * 60)
        let calendar = Calendar.current
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HHmm"
        let patterns = loadPlatformPatterns()

        do {
            var results: [WidgetDepartureItem] = []
            var seen = Set<String>()

            for hourOffset in stride(from: 0, through: 8, by: 2) {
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
                              departDate <= horizonEnd else { continue }

                        guard departDate >= now.addingTimeInterval(-30 * 60) else { continue }
                        let serviceTrips = service.trips?.trip ?? []
                        let destinationServingTrips = serviceTrips.filter {
                            tripServesDestination($0, fromCode: fromCode, toCode: toCode)
                        }
                        let preferredTrip = destinationServingTrips.first(where: {
                            GOLine.find(code: normalizedLineCode($0.line)) != nil
                        }) ?? destinationServingTrips.first
                        guard let preferredTrip else { continue }

                        let lineCode = normalizedLineCode(preferredTrip.line ?? service.code)
                        let mode: WidgetDepartureMode = GOLine.find(code: lineCode) != nil ? .train : .bus
                        if !selection.serviceScope.includesBuses && mode == .bus {
                            continue
                        }

                        let minuteBucket = Int(departDate.timeIntervalSince1970 / 60)
                        let key = "\(preferredTrip.number ?? "-")|\(lineCode)|\(minuteBucket)"
                        guard seen.insert(key).inserted else { continue }

                        let prediction = mode == .train ? predictedPlatform(forTripNumber: preferredTrip.number, lineCode: lineCode, departDate: departDate, selection: selection, patterns: patterns) : nil
                        let status: DepartureStatus = departDate < now ? .departed : .scheduled

                        results.append(
                            WidgetDepartureItem(
                                id: key,
                                tripNumber: preferredTrip.number,
                                lineCode: lineCode,
                                lineName: GOLine.find(code: lineCode)?.name
                                    ?? lineDisplayName(from: preferredTrip.display)
                                    ?? lineCode,
                                departDate: departDate,
                                status: status,
                                statusDetail: nil,
                                mode: mode,
                                platform: nil,
                                predictedPlatform: prediction?.platform,
                                fareSummary: nil,
                                isExpress: inferExpress(
                                    for: preferredTrip.stops?.stop,
                                    lineCode: lineCode,
                                    fromCode: fromCode,
                                    toCode: toCode
                                ),
                                isLastTrainToday: false
                            )
                        )
                    }
                }

                if results.count >= maxRows { break }
            }

            return results.sorted { $0.departDate < $1.departDate }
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

    private func lineDisplayName(from raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let normalized = trimmed.replacingOccurrences(of: "GT-", with: "", options: [.caseInsensitive, .anchored])
        if normalized.localizedCaseInsensitiveContains("Union Station") {
            return normalized
                .replacingOccurrences(of: "Union Station", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: "  ", with: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: "- ").union(.whitespacesAndNewlines))
        }

        return normalized
    }

    private func loadPlatformPatterns() -> [String: PlatformPattern] {
        guard let data = defaults.data(forKey: SharedDefaults.platformPatternsKey),
              let decoded = try? JSONDecoder().decode([String: PlatformPattern].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func predictedPlatform(for trip: TripService,
                                   departDate: Date,
                                   lineCode: String?,
                                   selection: WidgetRouteSelection,
                                   patterns: [String: PlatformPattern]) -> PlatformPrediction? {
        predictedPlatform(
            forTripNumber: trip.tripNumber,
            lineCode: lineCode,
            departDate: departDate,
            selection: selection,
            patterns: patterns
        )
    }

    private func predictedPlatform(forTripNumber tripNumber: String?,
                                   lineCode: String?,
                                   departDate: Date,
                                   selection: WidgetRouteSelection,
                                   patterns: [String: PlatformPattern]) -> PlatformPrediction? {
        guard let tripNumber, let lineCode else { return nil }

        let routeKey = platformPatternKey(
            fromStop: selection.fromStation.stopCode,
            toStop: selection.toStation.stopCode,
            tripNumber: tripNumber,
            lineCode: lineCode,
            departDate: departDate
        )
        if let prediction = predictionFromPattern(patterns[routeKey]) {
            return prediction
        }

        let genericKey = platformPatternKey(
            fromStop: selection.fromStation.stopCode,
            toStop: nil,
            tripNumber: tripNumber,
            lineCode: lineCode,
            departDate: departDate
        )
        return predictionFromPattern(patterns[genericKey])
    }

    private func predictionFromPattern(_ pattern: PlatformPattern?) -> PlatformPrediction? {
        guard let pattern, pattern.total >= 2, let top = pattern.counts.max(by: { $0.value < $1.value }) else { return nil }
        let confidence = Double(top.value) / Double(pattern.total)
        guard confidence >= 0.45 else { return nil }
        return PlatformPrediction(platform: top.key, confidence: confidence, sampleSize: pattern.total)
    }

    private func platformPatternKey(fromStop: String,
                                    toStop: String?,
                                    tripNumber: String,
                                    lineCode: String,
                                    departDate: Date) -> String {
        let hour = Calendar.current.component(.hour, from: departDate)
        return [
            normalizedScheduleStopCode(fromStop),
            toStop.map(normalizedScheduleStopCode) ?? "*",
            normalizedLineCode(lineCode),
            tripNumber,
            String(hour),
        ].joined(separator: "|")
    }

    /// Same corridor rules as the app: short-turns / reverse runs must not appear for from → to.
    private func isTripCompatibleWithRoute(
        _ trip: TripService,
        lineCode: String,
        directionName: String?,
        selection: WidgetRouteSelection
    ) -> Bool {
        let destinationLabel = trip.destinationName ?? directionName ?? ""
        let destination = destinationLabel.lowercased()
        let destinationCode = normalizedScheduleStopCode(trip.destinationCode ?? "")

        if selection.toStation.stopCode == "UN", selection.fromStation.stopCode != "UN" {
            return destination.contains("union") || destinationCode == "UN"
        }

        guard let fromIndex = stationIndex(on: lineCode, station: selection.fromStation),
              let toIndex = stationIndex(on: lineCode, station: selection.toStation) else {
            return true
        }

        if let destinationStation = inferredDestinationStation(
            code: trip.destinationCode,
            name: trip.destinationName ?? directionName
        ),
           let destIndex = stationIndex(on: lineCode, station: destinationStation) {
            if fromIndex < toIndex {
                return destIndex >= toIndex
            }
            if fromIndex > toIndex {
                return destIndex <= toIndex
            }
            return false
        }

        let toName = normalizedDestinationName(selection.toStation.name)
        let label = normalizedDestinationName(destinationLabel)
        guard !label.isEmpty else { return false }
        return label.contains(toName)
            || toName.contains(label)
            || destination.contains(selection.toStation.stopCode.lowercased())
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

    private func normalizedScheduleStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    private func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    private func dateFromAPIDateTime(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: raw)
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
}
