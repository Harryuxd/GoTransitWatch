//
//  ScheduledTripBuilder.swift
//  Go Transit-Tracker
//
//  Turns a search's decoded schedule sources (direct bus schedules and Journey
//  windows) into board rows: candidate building, dedupe, transfer pruning and
//  platform prediction. Nonisolated and fed a Sendable snapshot, so
//  `GoViewModel.loadScheduledTrips` runs it in a detached task instead of on
//  the main actor.
//

import Foundation

nonisolated struct ScheduledTripBuilder: Sendable {
    typealias GoTrip = GoViewModel.GoTrip
    typealias JourneyLeg = GoViewModel.JourneyLeg
    typealias TimelineStop = GoViewModel.TimelineStop

    /// Boarding + alighting legs for a journey that gets the rider from → to.
    struct ResolvedJourney: Sendable {
        let boardingTrip: JourneyTrip
        let alightingTrip: JourneyTrip
        let chain: [JourneyTrip]

        var isMultiLeg: Bool {
            (boardingTrip.number ?? "") != (alightingTrip.number ?? "")
                || chain.count > 1
        }
    }

    typealias Candidate = (trip: GoTrip, resolved: ResolvedJourney)

    /// Everything the build needs, captured on the main actor before it starts.
    struct Input: Sendable {
        /// Schedule-normalized stop codes the search was made with.
        var fromCode: String
        var toCode: String
        /// The stations' own stop codes, which key the platform prediction table.
        var platformFromStop: String
        var platformToStop: String
        var includesTrains: Bool
        var includesBuses: Bool
        var serviceDay: Date
        var endOfDay: Date
        var now: Date
        /// Direct bus schedule trips, one array per line in preference order.
        var busTripsByLine: [[GoTrip]]
        /// Journey windows, then the rail GTFS timetable when it loaded.
        var responses: [ScheduleJourneyResponse]
        var platformPatterns: [String: PlatformPattern]
        /// Stop directory names (code → name), loaded before the build.
        var stopNames: [String: String]
    }

    struct Output: Sendable {
        /// Deduped and sorted by departure, with likely platforms filled in.
        var trips: [GoTrip]
        /// Fastest pure-train ride on the corridor, for the "train is faster" hint.
        var fastestTrainMinutes: Int?
    }

    struct JourneyCandidates {
        var candidates: [Candidate] = []
        /// Services Journey returned, before any filtering.
        var rawServiceCount = 0
        var fastestTrainMinutes: Int?
    }

    let includesTrains: Bool
    let includesBuses: Bool
    let stopNames: [String: String]

    init(includesTrains: Bool, includesBuses: Bool, stopNames: [String: String]) {
        self.includesTrains = includesTrains
        self.includesBuses = includesBuses
        self.stopNames = stopNames
    }

    // MARK: - Build

    static func build(_ input: Input) -> Output {
        let builder = ScheduledTripBuilder(
            includesTrains: input.includesTrains,
            includesBuses: input.includesBuses,
            stopNames: input.stopNames
        )
        var seenKeys = Set<String>()
        var candidates: [Candidate] = []

        // Bus candidates go in first, so dedupe keeps the bus copy.
        for directBusTrips in input.busTripsByLine {
            for trip in directBusTrips {
                let minuteBucket = Int(trip.departDate.timeIntervalSince1970 / 60)
                let key = "\(trip.tripNumber ?? "-")|\(trip.lineCode ?? "-")|\(minuteBucket)"
                guard seenKeys.insert(key).inserted else { continue }
                let journeyTrip = JourneyTrip(
                    number: trip.tripNumber,
                    display: trip.lineName,
                    line: trip.lineCode,
                    type: "B",
                    stops: nil
                )
                candidates.append((trip, ResolvedJourney(
                    boardingTrip: journeyTrip,
                    alightingTrip: journeyTrip,
                    chain: [journeyTrip]
                )))
            }
        }

        let journey = builder.journeyCandidates(
            in: input.responses,
            fromCode: input.fromCode,
            toCode: input.toCode,
            serviceDay: input.serviceDay,
            endOfDay: input.endOfDay,
            now: input.now,
            seenKeys: &seenKeys,
            dedupesByKey: true,
            tracksFastestTrain: input.includesBuses
        )
        candidates += journey.candidates

        let trips = builder.finalize(candidates)
            .sorted { $0.departDate < $1.departDate }
            .map { trip -> GoTrip in
                guard let prediction = predictedPlatform(
                    for: trip,
                    fromStop: input.platformFromStop,
                    toStop: input.platformToStop,
                    patterns: input.platformPatterns
                ) else { return trip }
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
                    terminusStopCode: trip.terminusStopCode,
                    journeyLegs: trip.journeyLegs,
                    isAccessible: trip.isAccessible
                )
            }
        return Output(trips: trips, fastestTrainMinutes: journey.fastestTrainMinutes)
    }

    /// Journey services → board candidates.
    /// - Parameters:
    ///   - dedupesByKey: drop a service whose trip number, line and departure minute were already seen.
    ///   - tracksFastestTrain: record the fastest pure-train ride as a benchmark.
    func journeyCandidates(
        in responses: [ScheduleJourneyResponse],
        fromCode: String,
        toCode: String,
        serviceDay: Date,
        endOfDay: Date,
        now: Date,
        seenKeys: inout Set<String>,
        dedupesByKey: Bool,
        tracksFastestTrain: Bool
    ) -> JourneyCandidates {
        var result = JourneyCandidates()
        for response in responses {
            for journey in response.schJourneys ?? [] {
                for service in journey.services ?? [] {
                    result.rawServiceCount += 1
                    guard let departDate = TransitDateParser.parseAPIDateTime(service.startTime),
                          let arriveDate = TransitDateParser.parseAPIDateTime(service.endTime),
                          departDate >= serviceDay,
                          departDate <= endOfDay else {
                        continue
                    }

                    let serviceTrips = service.trips?.trip ?? []
                    let endpoints = journeyBoardingEndpoints(
                        journey: journey,
                        trips: serviceTrips,
                        fromCode: fromCode,
                        toCode: toCode,
                        serviceCode: service.code,
                        serviceType: service.type
                    )
                    let boardingCode = endpoints.from
                    let alightingCode = endpoints.to

                    if tracksFastestTrain,
                       let trainResolved = resolveJourneyService(
                           serviceTrips: serviceTrips,
                           fromCode: boardingCode,
                           toCode: alightingCode,
                           allowBus: false,
                           serviceCode: service.code,
                           serviceType: service.type
                       ),
                       !trainResolved.chain.contains(where: { !isRailJourneyTrip($0, serviceCode: service.code, serviceType: service.type) }) {
                        let tDepart = boardDate(on: trainResolved.boardingTrip, stopCode: boardingCode, reference: departDate) ?? departDate
                        let tArrive = boardDate(on: trainResolved.alightingTrip, stopCode: alightingCode, reference: arriveDate, preferArrival: true) ?? arriveDate
                        let tMin = max(1, Int(tArrive.timeIntervalSince(tDepart) / 60))
                        result.fastestTrainMinutes = min(result.fastestTrainMinutes ?? Int.max, tMin)
                    }

                    // Prefer a single through trip. Fall back to a transfer chain
                    // (rail Niagara pattern, or bus/mixed when Buses/Both is active).
                    guard let resolved = resolveJourneyService(
                        serviceTrips: serviceTrips,
                        fromCode: boardingCode,
                        toCode: alightingCode,
                        allowBus: includesBuses,
                        serviceCode: service.code,
                        serviceType: service.type
                    ) else { continue }

                    guard journeyMatchesServiceMode(resolved.chain, serviceCode: service.code, serviceType: service.type) else { continue }

                    let preferredTrip = resolved.boardingTrip
                    let rawLineCode = GOLine.normalizedCode(preferredTrip.line ?? service.code)
                    let lineCode = resolveBusLineCode(baseLine: rawLineCode, lineVariant: preferredTrip.lineVariant, display: preferredTrip.display)
                    let mode = primaryMode(for: resolved.chain, serviceCode: service.code, serviceType: service.type)
                    let express = !resolved.isMultiLeg && inferExpress(
                        for: preferredTrip.stops?.stop,
                        lineCode: rawLineCode,
                        fromCode: boardingCode,
                        toCode: alightingCode
                    )
                    // Prefer board time at the FROM stop over journey-level start
                    // (journey start can be an earlier bus/transfer leg).
                    let boardDepartDate = boardDate(on: preferredTrip, stopCode: boardingCode, reference: departDate) ?? departDate
                    let boardArriveDate = boardDate(
                        on: resolved.alightingTrip,
                        stopCode: alightingCode,
                        reference: arriveDate,
                        preferArrival: true
                    ) ?? arriveDate
                    if dedupesByKey {
                        let minuteBucket = Int(boardDepartDate.timeIntervalSince1970 / 60)
                        let key = "\(preferredTrip.number ?? "-")|\(lineCode)|\(minuteBucket)"
                        guard seenKeys.insert(key).inserted else { continue }
                    }

                    let travelMinutes = max(1, Int(boardArriveDate.timeIntervalSince(boardDepartDate) / 60))
                    let defaultPlatform = StationDefaultPlatforms.defaultPlatform(
                        fromStop: boardingCode,
                        toStop: alightingCode,
                        lineCode: rawLineCode,
                        destination: alightingCode
                    )
                    let legs = buildJourneyLegs(
                        chain: resolved.chain,
                        referenceDate: boardDepartDate,
                        fromCode: boardingCode,
                        toCode: alightingCode,
                        serviceCode: service.code,
                        serviceType: service.type
                    )
                    result.candidates.append((
                        GoTrip(
                            tripNumber: preferredTrip.number,
                            lineCode: lineCode,
                            lineName: GOLine.find(code: rawLineCode)?.name ?? Self.nonEmpty(preferredTrip.display) ?? lineCode,
                            departDate: boardDepartDate,
                            arrivalDate: boardArriveDate,
                            duration: AppTheme.durationLabel(minutes: travelMinutes),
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
                                fromCode: boardingCode,
                                toCode: alightingCode
                            ),
                            isExpress: express,
                            terminusStopCode: TripCorridorTerminus.terminusStopCode(
                                fromJourneyTrip: preferredTrip,
                                lineCode: lineCode
                            ),
                            journeyLegs: legs,
                            isAccessible: Self.journeyAccessible(service.accessible)
                        ),
                        resolved
                    ))
                }
            }
        }
        return result
    }

    /// Dedupe, then keep the through train over a rail transfer that rides the same trip.
    func finalize(_ candidates: [Candidate]) -> [GoTrip] {
        dropTransferItinerariesWhenDirectTrainExists(deduplicateScheduledTrips(candidates))
    }

    // MARK: - Dedupe

    /// Eliminates duplicate trip representations across direct bus schedule and Journey API
    /// (e.g. Bus 36 vs 36B for the same departure/arrival time and vehicle).
    func deduplicateScheduledTrips(_ candidates: [Candidate]) -> [Candidate] {
        var unique: [Candidate] = []

        for candidate in candidates {
            let trip = candidate.trip
            let tripNum = Self.normalizedJourneyTripNumber(trip.tripNumber)
            let departMinute = Int(trip.departDate.timeIntervalSince1970 / 60)
            let arriveMinute = Int(trip.arrivalDate.timeIntervalSince1970 / 60)
            let baseDigits = String((trip.lineCode ?? "").prefix(while: { $0.isNumber }))

            if let existingIndex = unique.firstIndex(where: { other in
                let otherTrip = other.trip
                let otherNum = Self.normalizedJourneyTripNumber(otherTrip.tripNumber)

                // 1. Same trip number (when known and valid)
                if let tripNum, let otherNum, !tripNum.isEmpty, !otherNum.isEmpty, tripNum != "-", otherNum != "-" {
                    if tripNum == otherNum { return true }
                }

                // 2. Same departure minute (±1 min) + same arrival minute (±1 min)
                let otherDepartMinute = Int(otherTrip.departDate.timeIntervalSince1970 / 60)
                let otherArriveMinute = Int(otherTrip.arrivalDate.timeIntervalSince1970 / 60)
                if abs(departMinute - otherDepartMinute) <= 1 && abs(arriveMinute - otherArriveMinute) <= 1 {
                    let otherBase = String((otherTrip.lineCode ?? "").prefix(while: { $0.isNumber }))
                    if (!baseDigits.isEmpty && baseDigits == otherBase) || trip.lineCode == otherTrip.lineCode {
                        return true
                    }
                }
                return false
            }) {
                if Self.tripQualityScore(candidate) > Self.tripQualityScore(unique[existingIndex]) {
                    unique[existingIndex] = candidate
                }
            } else {
                unique.append(candidate)
            }
        }

        return unique
    }

    private static func tripQualityScore(_ candidate: Candidate) -> Int {
        var score = 0
        // Prefer more specific line codes (e.g. "36B" over "36")
        score += (candidate.trip.lineCode?.count ?? 0) * 10
        // Prefer trips with rich journey leg details
        if let legs = candidate.trip.journeyLegs, !legs.isEmpty { score += 50 }
        // Prefer trips with intermediate timeline stops
        if let stops = candidate.trip.timelineStops { score += min(stops.count, 20) }
        // Prefer trips with known trip numbers
        if let num = candidate.trip.tripNumber, !num.isEmpty, num != "-" { score += 30 }
        return score
    }

    /// Journey can return a transfer (e.g. Hamilton leg + Niagara leg) and a direct train
    /// that includes the same trip number — keep the through train only.
    func dropTransferItinerariesWhenDirectTrainExists(_ candidates: [Candidate]) -> [GoTrip] {
        let throughNumbers = Set(
            candidates
                .filter { !$0.resolved.isMultiLeg }
                .compactMap { Self.normalizedJourneyTripNumber($0.trip.tripNumber) }
        )

        return candidates.compactMap { pair -> GoTrip? in
            guard pair.resolved.isMultiLeg else { return pair.trip }
            // Only de-dupe rail-only transfer chains against direct trains; bus and
            // bus↔train itineraries are distinct products and always survive.
            let hasBusLeg = pair.resolved.chain.contains { !isRailJourneyTrip($0) }
            if hasBusLeg { return pair.trip }
            let chainNumbers = Set(pair.resolved.chain.compactMap { Self.normalizedJourneyTripNumber($0.number) })
            if !chainNumbers.isDisjoint(with: throughNumbers) {
                return nil
            }
            return pair.trip
        }
    }

    private static func normalizedJourneyTripNumber(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return LiveActivityTripUpdater.normalizeTripNumber(trimmed).uppercased()
    }

    // MARK: - Resolving Journey services

    /// Resolves either a through trip or a transfer chain that gets the rider from → to.
    /// When `allowBus` is false, only rail legs are considered (classic trains-only
    /// behavior, incl. the Niagara rail transfer). When true, bus and bus↔train
    /// itineraries are kept so the Buses / Both modes can surface them.
    func resolveJourneyService(
        serviceTrips: [JourneyTrip],
        fromCode: String,
        toCode: String,
        allowBus: Bool,
        serviceCode: String? = nil,
        serviceType: String? = nil
    ) -> ResolvedJourney? {
        let throughTrips = serviceTrips.filter {
            tripServesDestination($0, fromCode: fromCode, toCode: toCode)
                && (allowBus || isRailJourneyTrip($0, serviceCode: serviceCode, serviceType: serviceType))
        }
        if let through = preferredServingTrip(from: throughTrips) {
            return ResolvedJourney(boardingTrip: through, alightingTrip: through, chain: [through])
        }

        let legTrips = allowBus ? serviceTrips : serviceTrips.filter { isRailJourneyTrip($0, serviceCode: serviceCode, serviceType: serviceType) }
        guard legTrips.count >= 2 else { return nil }

        guard let boardIndex = legTrips.firstIndex(where: { tripContainsStop($0, stopCode: fromCode) }),
              let alightIndex = legTrips.lastIndex(where: { tripContainsStop($0, stopCode: toCode) }),
              boardIndex <= alightIndex else {
            return nil
        }

        let chain = Array(legTrips[boardIndex...alightIndex])
        guard let boarding = chain.first, let alighting = chain.last else { return nil }
        return ResolvedJourney(boardingTrip: boarding, alightingTrip: alighting, chain: chain)
    }

    private func preferredServingTrip(from trips: [JourneyTrip]) -> JourneyTrip? {
        trips.first(where: {
            GOLine.find(code: GOLine.normalizedCode($0.line)) != nil
        }) ?? trips.first
    }

    /// Rail-station searches can board a bus at a nearby terminal. Only use
    /// these alternative codes when the planner confirms the requested corridor;
    /// keep the actual terminal codes in times, legs, and the stop timeline.
    private func journeyBoardingEndpoints(
        journey: SchJourney,
        trips: [JourneyTrip],
        fromCode: String,
        toCode: String,
        serviceCode: String?,
        serviceType: String?
    ) -> (from: String, to: String) {
        guard Self.scheduleCode(journey.from ?? "") == fromCode,
              Self.scheduleCode(journey.to ?? "") == toCode else {
            return (fromCode, toCode)
        }
        var boardingCode = fromCode
        var alightingCode = toCode
        if !trips.contains(where: { tripContainsStop($0, stopCode: fromCode) }),
           let first = trips.first,
           !isRailJourneyTrip(first, serviceCode: serviceCode, serviceType: serviceType),
           let actual = first.departFromCode ?? first.stops?.stop?.first?.code {
            boardingCode = Self.scheduleCode(actual)
        }
        if !trips.contains(where: { tripContainsStop($0, stopCode: toCode) }),
           let last = trips.last,
           !isRailJourneyTrip(last, serviceCode: serviceCode, serviceType: serviceType),
           let actual = last.destinationStopCode ?? last.stops?.stop?.last?.code {
            alightingCode = Self.scheduleCode(actual)
        }
        return (boardingCode, alightingCode)
    }

    /// Whether a resolved journey's leg composition should be shown for the active mode.
    /// - Trains only: pure train (no bus legs).
    /// - Buses only: any itinerary involving a bus (pure bus or bus↔train).
    /// - Both: everything.
    private func journeyMatchesServiceMode(
        _ chain: [JourneyTrip],
        serviceCode: String? = nil,
        serviceType: String? = nil
    ) -> Bool {
        if includesTrains && includesBuses { return true }
        let hasBus = chain.contains { !isRailJourneyTrip($0, serviceCode: serviceCode, serviceType: serviceType) }
        if includesBuses { return hasBus }
        let hasTrain = chain.contains { isRailJourneyTrip($0, serviceCode: serviceCode, serviceType: serviceType) }
        return hasTrain && !hasBus
    }

    /// The primary (boarding) mode for a resolved chain.
    private func primaryMode(
        for chain: [JourneyTrip],
        serviceCode: String? = nil,
        serviceType: String? = nil
    ) -> GoViewModel.ServiceMode {
        guard let first = chain.first else { return .train }
        return isRailJourneyTrip(first, serviceCode: serviceCode, serviceType: serviceType) ? .train : .bus
    }

    func isRailJourneyTrip(_ trip: JourneyTrip, serviceCode: String? = nil, serviceType: String? = nil) -> Bool {
        let type = (trip.type ?? serviceType ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if type == "B" || type == "BUS" || type == "RB" { return false }
        if type == "T" || type == "TRAIN" || type == "RAIL" { return true }
        return GOLine.find(code: GOLine.normalizedCode(trip.line ?? serviceCode)) != nil
    }

    private func tripContainsStop(_ trip: JourneyTrip, stopCode: String) -> Bool {
        let normalized = Self.scheduleCode(stopCode)
        return trip.stops?.stop?.contains {
            Self.scheduleCode($0.code ?? "") == normalized
        } ?? false
    }

    private func tripServesDestination(_ trip: JourneyTrip, fromCode: String, toCode: String) -> Bool {
        let normalizedFrom = Self.scheduleCode(fromCode)
        let normalizedTo = Self.scheduleCode(toCode)
        guard let stops = trip.stops?.stop, !stops.isEmpty else { return false }

        let normalizedStops = stops.compactMap { stop in
            stop.code.map(Self.scheduleCode)
        }

        guard let fromIndex = normalizedStops.firstIndex(of: normalizedFrom),
              let toIndex = normalizedStops.lastIndex(of: normalizedTo) else {
            return false
        }

        return fromIndex < toIndex
    }

    // MARK: - Legs and timeline

    /// Builds per-vehicle legs (bus/train) for a resolved itinerary. Direct trips
    /// return a single leg; transfers return one leg per vehicle.
    func buildJourneyLegs(
        chain: [JourneyTrip],
        referenceDate: Date,
        fromCode: String,
        toCode: String,
        serviceCode: String? = nil,
        serviceType: String? = nil
    ) -> [JourneyLeg] {
        chain.enumerated().map { index, trip in
            let isFirst = index == 0
            let isLast = index == chain.count - 1
            let boardCode = isFirst ? fromCode : (trip.stops?.stop?.first?.code ?? fromCode)
            let alightCode = isLast ? toCode : (trip.stops?.stop?.last?.code ?? toCode)
            let rawLineCode = GOLine.normalizedCode(trip.line ?? (chain.count == 1 ? serviceCode : nil))
            let legLineCode = resolveBusLineCode(baseLine: rawLineCode, lineVariant: trip.lineVariant, display: trip.display)
            let legMode: GoViewModel.ServiceMode = isRailJourneyTrip(trip, serviceCode: serviceCode, serviceType: serviceType) ? .train : .bus
            return JourneyLeg(
                mode: legMode,
                lineCode: legLineCode,
                lineName: GOLine.find(code: rawLineCode)?.name
                    ?? Self.nonEmpty(trip.display)
                    ?? legLineCode,
                tripNumber: trip.number,
                boardStopCode: boardCode,
                boardStopName: stopDisplayName(boardCode),
                alightStopCode: alightCode,
                alightStopName: stopDisplayName(alightCode),
                departDate: boardDate(on: trip, stopCode: boardCode, reference: referenceDate),
                arriveDate: boardDate(on: trip, stopCode: alightCode, reference: referenceDate, preferArrival: true),
                intermediateStops: intermediateLegStops(
                    on: trip,
                    boardCode: boardCode,
                    alightCode: alightCode,
                    referenceDate: referenceDate
                )
            )
        }
    }

    /// Stops passed through between a leg's board and alight points (exclusive),
    /// in service order, for the planner-parity "Show N stops in between" spine.
    private func intermediateLegStops(
        on trip: JourneyTrip,
        boardCode: String,
        alightCode: String,
        referenceDate: Date
    ) -> [JourneyLeg.LegStop] {
        let stops = trip.stops?.stop ?? []
        guard !stops.isEmpty else { return [] }
        let normalizedBoard = Self.scheduleCode(boardCode)
        let normalizedAlight = Self.scheduleCode(alightCode)
        guard let boardIndex = stops.firstIndex(where: {
                  Self.scheduleCode($0.code ?? "") == normalizedBoard
              }),
              let alightIndex = stops.lastIndex(where: {
                  Self.scheduleCode($0.code ?? "") == normalizedAlight
              }),
              boardIndex + 1 < alightIndex else {
            return []
        }
        return stops[(boardIndex + 1)..<alightIndex].compactMap { stop in
            guard let code = stop.code, !code.isEmpty else { return nil }
            return JourneyLeg.LegStop(
                code: code,
                name: stopDisplayName(code),
                time: boardDate(on: trip, stopCode: code, reference: referenceDate),
                isMajor: stop.isMajor ?? false
            )
        }
    }

    /// Human-readable stop name for cards/detail (rail station name, else stop directory).
    func stopDisplayName(_ code: String) -> String {
        let normalized = Self.scheduleCode(code)
        return GOStation.station(forStopCode: normalized)?.contextMenuName
            ?? stopName(for: code)
            ?? stopName(for: normalized)
            ?? code
    }

    private func stopName(for code: String?) -> String? {
        guard let code, !code.isEmpty else { return nil }
        return stopNames[code] ?? stopNames[Self.trimmingLeadingZeros(code)]
    }

    private func buildTimelineStops(
        for resolved: ResolvedJourney,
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
            for stop in segment where seenCodes.insert(Self.scheduleCode(stop.code)).inserted {
                combined.append(stop)
            }
        }
        return combined.isEmpty ? nil : combined
    }

    private func buildTimelineStops(
        from stops: [JourneyStop]?,
        referenceDate: Date,
        fromCode: String,
        toCode: String
    ) -> [TimelineStop]? {
        guard let stops else { return nil }

        let mapped = stops
            .sorted {
                if let lhs = $0.order, let rhs = $1.order, lhs != rhs { return lhs < rhs }
                return ($0.sortingTime ?? $0.time ?? "") < ($1.sortingTime ?? $1.time ?? "")
            }
            .compactMap { stop -> TimelineStop? in
                guard let code = stop.code else { return nil }
                let date = TransitDateParser.parseAPIDateTime(stop.sortingTime)
                    ?? Self.dateFromScheduleTime(stop.time ?? "", reference: referenceDate)
                guard let date else { return nil }
                return TimelineStop(
                    code: code,
                    name: stop.publicStopName
                        ?? stop.stopName
                        ?? stop.name
                        ?? stop.locationName
                        ?? stopName(for: code)
                        ?? GOStation.displayName(forStopCode: GOStation.canonicalStopCode(for: code) ?? code.uppercased()),
                    time: date,
                    isMajor: stop.isMajor ?? false,
                    isPassed: timelineStopHasPassed(status: stop.status)
                )
            }

        guard !mapped.isEmpty else { return nil }

        let normalizedFrom = Self.scheduleCode(fromCode)
        let normalizedTo = Self.scheduleCode(toCode)

        guard let startIndex = mapped.firstIndex(where: { Self.scheduleCode($0.code) == normalizedFrom }),
              let endIndex = mapped.lastIndex(where: { Self.scheduleCode($0.code) == normalizedTo }),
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
        let normalized = Self.scheduleCode(stopCode)
        guard let stop = trip.stops?.stop?.first(where: {
            Self.scheduleCode($0.code ?? "") == normalized
        }) else {
            return nil
        }
        return TransitDateParser.parseAPIDateTime(stop.sortingTime)
            ?? Self.dateFromScheduleTime(stop.time ?? "", reference: reference)
    }

    // MARK: - Line and express inference

    private func inferExpress(
        for stops: [JourneyStop]?,
        lineCode: String?,
        fromCode: String,
        toCode: String
    ) -> Bool {
        let normalizedLine = GOLine.normalizedCode(lineCode)
        guard GOLine.find(code: normalizedLine) != nil else { return false }
        guard let stops, !stops.isEmpty else { return false }

        let corridor = GOStation.stations(forLine: normalizedLine).map { Self.scheduleCode($0.stopCode) }
        let normalizedFrom = Self.scheduleCode(fromCode)
        let normalizedTo = Self.scheduleCode(toCode)

        guard let corridorFromIndex = corridor.firstIndex(of: normalizedFrom),
              let corridorToIndex = corridor.lastIndex(of: normalizedTo),
              corridorFromIndex < corridorToIndex else {
            return false
        }

        let tripStopCodes = stops.compactMap { stop in
            stop.code.map(Self.scheduleCode)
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

        let servedSet = Set(tripStopCodes[tripFromIndex...tripToIndex])
        let skippedIntermediateStops = intermediateCorridorStops.filter { !servedSet.contains($0) }

        return skippedIntermediateStops.count >= 2
    }

    /// Resolves a bus line code with its branch variant letter (e.g. `"41B"` from
    /// `line: "41"`, `lineVariant: "41B"` or `display: "41B McMaster University"`).
    ///
    /// Priority:
    /// 1. `lineVariant` if it starts with digits matching `baseLine` and has a letter suffix
    /// 2. First token of `display` if it matches the pattern (e.g. "41B" from "41B McMaster University")
    /// 3. Falls back to `baseLine` (the plain numeric code)
    func resolveBusLineCode(baseLine: String, lineVariant: String? = nil, display: String? = nil) -> String {
        let base = baseLine.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        // If it's a train line, don't try to resolve variants
        if GOLine.find(code: base) != nil { return base }

        let baseDigits = String(base.prefix(while: { $0.isNumber }))
        guard !baseDigits.isEmpty else { return base }

        // 1. Check lineVariant — e.g. "41B", "B", "47D"
        if let variant = lineVariant?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), !variant.isEmpty {
            let variantDigits = String(variant.prefix(while: { $0.isNumber }))
            if variantDigits == baseDigits && variant.count > variantDigits.count {
                let suffix = variant.dropFirst(variantDigits.count)
                if suffix.allSatisfy({ $0.isLetter }) {
                    return "\(baseDigits)\(suffix)"
                }
            }
            // If variant is just the letter: "B", "D"
            if variant.allSatisfy({ $0.isLetter }) && variant.count <= 2 {
                return "\(baseDigits)\(variant)"
            }
        }

        // 2. Check display — first token e.g. "41B" from "41B McMaster University"
        if let display = display?.trimmingCharacters(in: .whitespacesAndNewlines),
           let firstToken = display.split(separator: " ").first {
            let token = String(firstToken).uppercased()
            let tokenDigits = String(token.prefix(while: { $0.isNumber }))
            if tokenDigits == baseDigits && token.count > tokenDigits.count {
                let suffix = token.dropFirst(tokenDigits.count)
                if suffix.allSatisfy({ $0.isLetter }) {
                    return "\(baseDigits)\(suffix)"
                }
            }
            // Handle "41B-" style with trailing dash
            let tokenClean = token.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            let cleanDigits = String(tokenClean.prefix(while: { $0.isNumber }))
            if cleanDigits == baseDigits && tokenClean.count > cleanDigits.count {
                let suffix = tokenClean.dropFirst(cleanDigits.count)
                if suffix.allSatisfy({ $0.isLetter }) {
                    return "\(baseDigits)\(suffix)"
                }
            }
        }

        // 3. Fallback to base
        return base
    }

    // MARK: - Platform prediction

    /// Likely platform from the rider's observed history, within 3 hours of departure.
    static func predictedPlatform(
        for trip: GoTrip,
        fromStop: String,
        toStop: String,
        patterns: [String: PlatformPattern]
    ) -> PlatformPrediction? {
        let minutesToDeparture = trip.departDate.timeIntervalSinceNow / 60
        guard minutesToDeparture <= 180 else { return nil }

        let routeKey = platformPatternKey(fromStop: fromStop, toStop: toStop,
                                          tripNumber: trip.tripNumber, lineCode: trip.lineCode,
                                          departDate: trip.departDate)
        if let routePrediction = prediction(from: patterns[routeKey]) {
            return routePrediction
        }

        let genericKey = platformPatternKey(fromStop: fromStop, toStop: nil,
                                            tripNumber: trip.tripNumber, lineCode: trip.lineCode,
                                            departDate: trip.departDate)
        return prediction(from: patterns[genericKey])
    }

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
            scheduleCode(fromStop),
            toStop.map(scheduleCode) ?? "*",
            GOLine.normalizedCode(lineCode),
            tripNumber ?? "-",
            String(weekday),
            String(minuteOfDay)
        ].joined(separator: "|")
    }

    static func prediction(from pattern: PlatformPattern?) -> PlatformPrediction? {
        guard let pattern, pattern.total >= 8 else { return nil }
        guard let top = pattern.counts.max(by: { $0.value < $1.value }) else { return nil }

        let confidence = Double(top.value) / Double(pattern.total)
        guard confidence >= 0.92 else { return nil }

        return PlatformPrediction(platform: top.key, confidence: confidence, sampleSize: pattern.total)
    }

    // MARK: - Small helpers

    static func scheduleCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }

    static func journeyAccessible(_ raw: String?) -> Bool {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !value.isEmpty else { return false }
        return value == "true" || value == "1" || value == "yes" || value == "y"
    }

    static func dateFromScheduleTime(_ rawTime: String, reference: Date) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = rawTime.count > 5 ? "HH:mm:ss" : "HH:mm"
        guard let time = formatter.date(from: rawTime) else { return nil }

        let calendar = Calendar.current
        let day = calendar.startOfDay(for: reference)
        let components = calendar.dateComponents([.hour, .minute, .second], from: time)
        return calendar.date(byAdding: components, to: day)
    }

    /// Nil when the trimmed string is empty (Metrolinx often returns "" for bus displays).
    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func trimmingLeadingZeros(_ value: String) -> String {
        let trimmed = value.drop { $0 == "0" }
        return trimmed.isEmpty ? "0" : String(trimmed)
    }
}
