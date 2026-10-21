import Foundation

/// On-device journey planner over GO Transit's own GTFS: RAPTOR (Delling,
/// Pajor & Werneck, "Round-Based Public Transit Routing", 2012), run as a range
/// query (rRAPTOR) so one call returns every useful departure in a window.
///
/// Plans train↔train, train↔bus and bus↔bus itineraries through any transfer
/// point, where `RailTransferPlanner` only knows Union and `BusConnectionPlanner`
/// only a fixed hub list. Not wired into search yet; see docs/raptor-journey-planner.md.
nonisolated enum RaptorPlanner {
    enum Mode: Sendable { case train, bus }

    /// One GTFS trip for one service day. Times are seconds after the start of
    /// the network's service day and may pass 24:00 (or be negative for the
    /// previous day's after-midnight trips).
    struct TripInput: Sendable {
        struct StopTime: Sendable {
            let stopID: String
            let arrival: Int32
            let departure: Int32
            var canBoard = true
            var canAlight = true
        }

        let routeCode: String
        let routeName: String
        let mode: Mode
        let number: String
        let headsign: String?
        let stopTimes: [StopTime]
    }

    struct StopInput: Sendable {
        let id: String
        let name: String
        var latitude: Double?
        var longitude: Double?
    }

    struct Footpath: Sendable {
        let from: String
        let to: String
        let seconds: Int32
        /// Same place for the rider (a station and its bus bays, or direction-specific
        /// codes of one terminal): an origin or destination code also stands for these.
        var colocated = false
    }

    struct Rules: Sendable {
        /// Same-stop change between two buses (BusConnectionPlanner's 3 minutes).
        var busChange: Int32 = 3 * 60
        /// Same-platform change between two trains away from Union.
        var railChange: Int32 = 5 * 60
        /// Union rail change: platform change plus the concourse walk. Matches
        /// RailTransferPlanner.minimumTransferBuffer (on feat/rail-union-transfer).
        var unionRailChange: Int32 = 10 * 60
        var unionStopID = "UN"
        /// Station platform → GO bus bay at the same station (GTFS gives 300 s at Union).
        var stationToBusBay: Int32 = 5 * 60
        var busBayRadiusMetres = 150.0
        /// Direction-specific stops of one terminal (Square One 00132 / 00133).
        var sameNameRadiusMetres = 150.0
        /// Up to three vehicles: at most two transfers.
        var maximumRounds = 3
    }

    // MARK: - Network

    /// Read-only timetable for one service day, in the flat layout RAPTOR scans.
    struct Network: Sendable {
        struct Pattern: Sendable {
            let routeCode: String
            let routeName: String
            let mode: Mode
            /// Stop indices in travel order.
            let stops: [Int32]
            let tripCount: Int
            /// Index of this pattern's first trip in `trips` and, times stop count,
            /// in the flat time arrays.
            let firstTrip: Int
            let firstTime: Int
        }

        struct Trip: Sendable {
            let number: String
            let headsign: String?
        }

        let serviceDayStart: Date
        let stopIDs: [String]
        let stopNames: [String]
        let stopIndex: [String: Int32]
        let patterns: [Pattern]
        let trips: [Trip]
        let arrivals: [Int32]
        let departures: [Int32]
        /// Bit 0: boarding allowed, bit 1: alighting allowed.
        let access: [UInt8]
        /// (pattern, position) pairs serving each stop.
        let patternsAtStop: [[(pattern: Int32, position: Int32)]]
        let footpaths: [[(to: Int32, seconds: Int32)]]
        let colocated: [[Int32]]
        let changeTime: [Int32]
        let rules: Rules

        init(trips input: [TripInput], stops: [StopInput], footpaths extraFootpaths: [Footpath] = [],
             serviceDayStart: Date, rules: Rules = Rules()) {
            var ids: [String] = []
            var names: [String] = []
            var index: [String: Int32] = [:]
            var stopModes: [Set<Mode>] = []
            let stopInfo = Dictionary(stops.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            func intern(_ id: String) -> Int32 {
                if let existing = index[id] { return existing }
                let value = Int32(ids.count)
                index[id] = value
                ids.append(id)
                names.append(stopInfo[id]?.name ?? id)
                stopModes.append([])
                return value
            }

            // Group trips into patterns: same route, mode and stop sequence, and no
            // trip overtaking another (RAPTOR's earliest-trip search needs FIFO).
            struct Key: Hashable { let route: String; let mode: Mode; let stops: [Int32] }
            var groups: [Key: [(trip: TripInput, stops: [Int32])]] = [:]
            var groupOrder: [Key] = []
            for trip in input {
                let times = trip.stopTimes
                guard times.count >= 2 else { continue }
                let sequence = times.map { intern($0.stopID) }
                for stop in sequence { stopModes[Int(stop)].insert(trip.mode) }
                let key = Key(route: trip.routeCode, mode: trip.mode, stops: sequence)
                if groups[key] == nil { groupOrder.append(key) }
                groups[key, default: []].append((trip, sequence))
            }

            var patterns: [Pattern] = []
            var trips: [Trip] = []
            var arrivals: [Int32] = []
            var departures: [Int32] = []
            var access: [UInt8] = []
            for key in groupOrder {
                let members = groups[key]!.sorted { $0.trip.stopTimes[0].departure < $1.trip.stopTimes[0].departure }
                var lanes: [[TripInput]] = []
                for member in members {
                    let times = member.trip.stopTimes
                    if let lane = lanes.firstIndex(where: { lane in
                        let last = lane[lane.count - 1].stopTimes
                        return zip(last, times).allSatisfy { $0.arrival <= $1.arrival && $0.departure <= $1.departure }
                    }) {
                        lanes[lane].append(member.trip)
                    } else {
                        lanes.append([member.trip])
                    }
                }
                for lane in lanes {
                    patterns.append(Pattern(routeCode: key.route, routeName: lane[0].routeName, mode: key.mode,
                        stops: key.stops, tripCount: lane.count, firstTrip: trips.count, firstTime: arrivals.count))
                    for trip in lane {
                        trips.append(Trip(number: trip.number, headsign: trip.headsign))
                        for time in trip.stopTimes {
                            arrivals.append(time.arrival)
                            departures.append(time.departure)
                            access.append((time.canBoard ? 1 : 0) | (time.canAlight ? 2 : 0))
                        }
                    }
                }
            }

            var atStop = Array(repeating: [(pattern: Int32, position: Int32)](), count: ids.count)
            for (number, pattern) in patterns.enumerated() {
                for (position, stop) in pattern.stops.enumerated() {
                    atStop[Int(stop)].append((Int32(number), Int32(position)))
                }
            }

            // Footpaths: explicit ones, a station's own bus bays, and same-named stops.
            var walks = Array(repeating: [Int32: Int32](), count: ids.count)
            var together = Array(repeating: Set<Int32>(), count: ids.count)
            func addWalk(_ from: Int32, _ to: Int32, _ seconds: Int32, colocated: Bool) {
                guard from != to else { return }
                walks[Int(from)][to] = max(walks[Int(from)][to] ?? 0, seconds)
                if colocated {
                    together[Int(from)].insert(to)
                    together[Int(to)].insert(from)
                }
            }
            for path in extraFootpaths {
                guard let from = index[path.from], let to = index[path.to] else { continue }
                addWalk(from, to, path.seconds, colocated: path.colocated)
            }
            let located = ids.indices.compactMap { stop -> (Int32, Double, Double)? in
                guard let info = stopInfo[ids[stop]], let lat = info.latitude, let lon = info.longitude else { return nil }
                return (Int32(stop), lat, lon)
            }
            for (offset, first) in located.enumerated() {
                for second in located[(offset + 1)...] {
                    let metres = Self.distance(first.1, first.2, second.1, second.2)
                    let a = first.0, b = second.0
                    let railA = stopModes[Int(a)].contains(.train), railB = stopModes[Int(b)].contains(.train)
                    if railA != railB, metres <= rules.busBayRadiusMetres {
                        addWalk(a, b, rules.stationToBusBay, colocated: true)
                        addWalk(b, a, rules.stationToBusBay, colocated: true)
                    } else if !railA, !railB, metres <= rules.sameNameRadiusMetres, names[Int(a)] == names[Int(b)] {
                        addWalk(a, b, rules.busChange, colocated: true)
                        addWalk(b, a, rules.busChange, colocated: true)
                    }
                }
            }

            self.serviceDayStart = serviceDayStart
            self.stopIDs = ids
            self.stopNames = names
            self.stopIndex = index
            self.patterns = patterns
            self.trips = trips
            self.arrivals = arrivals
            self.departures = departures
            self.access = access
            self.patternsAtStop = atStop
            self.footpaths = walks.map { $0.map { (to: $0.key, seconds: $0.value) }.sorted { $0.to < $1.to } }
            self.colocated = together.map { $0.sorted() }
            self.changeTime = ids.indices.map { stop in
                guard stopModes[stop].contains(.train) else { return rules.busChange }
                return ids[stop] == rules.unionStopID ? rules.unionRailChange : rules.railChange
            }
            self.rules = rules
        }

        /// The code plus the stops a rider at that place can board or leave from
        /// (a station's bus bays, a terminal's direction-specific codes).
        func stopGroup(for code: String) -> Set<String> {
            guard let stop = stopIndex[code] else { return [code] }
            return Set([code] + colocated[Int(stop)].map { stopIDs[Int($0)] })
        }

        static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
            let radians = Double.pi / 180
            let x = (lon2 - lon1) * radians * cos((lat1 + lat2) / 2 * radians)
            let y = (lat2 - lat1) * radians
            return 6_371_000 * (x * x + y * y).squareRoot()
        }

        @inline(__always) func timeIndex(_ pattern: Pattern, trip: Int, position: Int) -> Int {
            pattern.firstTime + trip * pattern.stops.count + position
        }
    }

    // MARK: - Journeys

    struct Leg: Equatable, Sendable {
        let pattern: Int
        /// Trip offset within the pattern.
        let trip: Int
        let boardPosition: Int
        let alightPosition: Int
    }

    struct Journey: Equatable, Sendable {
        let legs: [Leg]
        let departure: Int32
        let arrival: Int32
        var transfers: Int { legs.count - 1 }
    }

    private struct Label {
        var pattern: Int32 = -1
        var trip: Int32 = -1
        var board: Int32 = -1
        var alight: Int32 = -1
    }

    private static let unreached = Int32.max

    /// Pareto-optimal journeys (later departure, earlier arrival, fewer transfers)
    /// whose first vehicle leaves `from` between `earliest` and `latest`.
    static func journeys(in network: Network, from: Set<String>, to: Set<String>,
                         earliest: Int32, latest: Int32) -> [Journey] {
        let origins = from.compactMap { network.stopIndex[$0] }
        let targets = Set(to.compactMap { network.stopIndex[$0] })
        guard !origins.isEmpty, !targets.isEmpty, origins.allSatisfy({ !targets.contains($0) }) else { return [] }
        let stopCount = network.stopIDs.count
        let rounds = network.rules.maximumRounds

        // Departure times to iterate, latest first. Labels persist between
        // iterations: an arrival reachable after a later departure is still
        // reachable after an earlier one (rRAPTOR).
        var departureTimes = Set<Int32>()
        var reachable = origins.map { (stop: $0, walk: Int32(0)) }
        for origin in origins { reachable += network.footpaths[Int(origin)].map { ($0.to, $0.seconds) } }
        for (stop, walk) in reachable {
            for (patternIndex, position) in network.patternsAtStop[Int(stop)] {
                let pattern = network.patterns[Int(patternIndex)]
                for trip in 0..<pattern.tripCount {
                    let at = network.timeIndex(pattern, trip: trip, position: Int(position))
                    let time = network.departures[at]
                    if time >= earliest, time <= latest, network.access[at] & 1 != 0 { departureTimes.insert(time - walk) }
                }
            }
        }

        // arrive[k]: best arrival at each stop with k vehicles (after walking).
        // ride[k]: arrival by vehicle only, with the leg that achieved it.
        var arrive = Array(repeating: Array(repeating: unreached, count: stopCount), count: rounds + 1)
        var ride = arrive
        var walkedFrom = Array(repeating: Array(repeating: Int32(-1), count: stopCount), count: rounds + 1)
        var labels = Array(repeating: Array(repeating: Label(), count: stopCount), count: rounds + 1)
        var found: [Journey] = []
        var marked = Array(repeating: false, count: stopCount)
        var markedList: [Int32] = []

        for departure in departureTimes.sorted(by: >) {
            for stop in markedList { marked[Int(stop)] = false }
            markedList.removeAll(keepingCapacity: true)
            func mark(_ stop: Int32) {
                if !marked[Int(stop)] { marked[Int(stop)] = true; markedList.append(stop) }
            }
            for origin in origins where departure < arrive[0][Int(origin)] {
                arrive[0][Int(origin)] = departure
                ride[0][Int(origin)] = departure
                walkedFrom[0][Int(origin)] = -1
                mark(origin)
            }
            for origin in origins {
                for (to, seconds) in network.footpaths[Int(origin)] where departure + seconds < arrive[0][Int(to)] {
                    arrive[0][Int(to)] = departure + seconds
                    walkedFrom[0][Int(to)] = origin
                    mark(to)
                }
            }

            for round in 1...rounds {
                // Earliest marked position on each pattern.
                var queue: [Int32: Int32] = [:]
                for stop in markedList {
                    for (pattern, position) in network.patternsAtStop[Int(stop)] {
                        if let existing = queue[pattern], existing <= position { continue }
                        queue[pattern] = position
                    }
                }
                for stop in markedList { marked[Int(stop)] = false }
                markedList.removeAll(keepingCapacity: true)
                func bound(_ stop: Int) -> Int32 {
                    var best = arrive[round][stop]
                    for earlier in 0..<round { best = min(best, arrive[earlier][stop]) }
                    return best
                }
                var targetBound = unreached
                for target in targets { targetBound = min(targetBound, bound(Int(target))) }
                var improved: [Int32] = []

                // Sorted so equal-arrival ties resolve the same way every run.
                for (patternIndex, start) in queue.sorted(by: { $0.key < $1.key }) {
                    let pattern = network.patterns[Int(patternIndex)]
                    var trip = -1
                    var boardPosition = -1
                    for position in Int(start)..<pattern.stops.count {
                        let stop = Int(pattern.stops[position])
                        if trip >= 0 {
                            let at = network.timeIndex(pattern, trip: trip, position: position)
                            let time = network.arrivals[at]
                            if network.access[at] & 2 != 0, time < min(bound(stop), targetBound) {
                                arrive[round][stop] = time
                                ride[round][stop] = time
                                walkedFrom[round][stop] = -1
                                labels[round][stop] = Label(pattern: patternIndex, trip: Int32(trip),
                                                            board: Int32(boardPosition), alight: Int32(position))
                                improved.append(Int32(stop))
                                if targets.contains(Int32(stop)) { targetBound = time }
                            }
                        }
                        let previous = arrive[round - 1][stop]
                        guard previous != unreached else { continue }
                        // Walking already covers the change; so does starting out.
                        let ready = previous + (round == 1 || walkedFrom[round - 1][stop] >= 0 ? 0 : network.changeTime[stop])
                        if trip >= 0, ready > network.departures[network.timeIndex(pattern, trip: trip, position: position)] { continue }
                        if let earlier = earliestTrip(network, pattern, position: position, ready: ready, before: trip) {
                            trip = earlier
                            boardPosition = position
                        }
                    }
                }

                for stop in improved { mark(stop) }
                for stop in improved {
                    let time = ride[round][Int(stop)]
                    for (to, seconds) in network.footpaths[Int(stop)] where time + seconds < min(bound(Int(to)), targetBound) {
                        arrive[round][Int(to)] = time + seconds
                        walkedFrom[round][Int(to)] = stop
                        mark(to)
                        if targets.contains(to) { targetBound = time + seconds }
                    }
                }

                if let target = targets.filter({ marked[Int($0)] && arrive[round][Int($0)] == targetBound }).min(),
                   let journey = reconstruct(network, round: round, target: target, ride: ride,
                                             walkedFrom: walkedFrom, labels: labels) {
                    found.append(journey)
                }
                if markedList.isEmpty { break }
            }
        }
        return pareto(found.filter { $0.departure >= earliest && $0.departure <= latest })
    }

    /// First trip on `pattern` leaving `position` at or after `ready` that allows
    /// boarding there, and that is earlier than `before` (when set).
    private static func earliestTrip(_ network: Network, _ pattern: Network.Pattern, position: Int,
                                     ready: Int32, before: Int) -> Int? {
        let limit = before >= 0 ? before : pattern.tripCount
        var low = 0, high = limit
        while low < high {
            let middle = (low + high) / 2
            if network.departures[network.timeIndex(pattern, trip: middle, position: position)] < ready { low = middle + 1 }
            else { high = middle }
        }
        for trip in low..<limit where network.access[network.timeIndex(pattern, trip: trip, position: position)] & 1 != 0 {
            return trip
        }
        return nil
    }

    private static func reconstruct(_ network: Network, round: Int, target: Int32, ride: [[Int32]],
                                    walkedFrom: [[Int32]], labels: [[Label]]) -> Journey? {
        var legs: [Leg] = []
        var stop = target
        var round = round
        while round > 0 {
            let from = walkedFrom[round][Int(stop)]
            if from >= 0 { stop = from }
            let label = labels[round][Int(stop)]
            guard label.pattern >= 0 else { return nil }
            legs.append(Leg(pattern: Int(label.pattern), trip: Int(label.trip),
                            boardPosition: Int(label.board), alightPosition: Int(label.alight)))
            stop = network.patterns[Int(label.pattern)].stops[Int(label.board)]
            round -= 1
        }
        legs.reverse()
        guard let first = legs.first, let last = legs.last else { return nil }
        // Labels reused from a later departure can join legs that no longer
        // connect; drop those rather than show an impossible change.
        for (previous, next) in zip(legs, legs.dropFirst()) {
            let alightStop = network.patterns[previous.pattern].stops[previous.alightPosition]
            let boardStop = network.patterns[next.pattern].stops[next.boardPosition]
            let needed: Int32
            if alightStop == boardStop {
                needed = network.changeTime[Int(alightStop)]
            } else if let walk = network.footpaths[Int(alightStop)].first(where: { $0.to == boardStop }) {
                needed = walk.seconds
            } else {
                return nil
            }
            let arrival = network.arrivals[index(network, previous, alight: true)]
            let departure = network.departures[index(network, next, alight: false)]
            if departure < arrival + needed { return nil }
        }
        return Journey(legs: legs,
                       departure: network.departures[index(network, first, alight: false)],
                       arrival: network.arrivals[index(network, last, alight: true)])
    }

    private static func index(_ network: Network, _ leg: Leg, alight: Bool) -> Int {
        network.timeIndex(network.patterns[leg.pattern], trip: leg.trip,
                          position: alight ? leg.alightPosition : leg.boardPosition)
    }

    /// Drops journeys another one beats on departure, arrival and transfers, and
    /// exact duplicates (same departure, arrival and transfer count).
    static func pareto(_ journeys: [Journey]) -> [Journey] {
        var unique: [Journey] = []
        for journey in journeys where !unique.contains(where: {
            $0.departure == journey.departure && $0.arrival == journey.arrival && $0.transfers == journey.transfers
        }) {
            unique.append(journey)
        }
        return unique.filter { journey in
            !unique.contains { other in
                other.departure >= journey.departure && other.arrival <= journey.arrival
                    && other.transfers <= journey.transfers
                    && (other.departure, other.arrival, other.transfers) != (journey.departure, journey.arrival, journey.transfers)
            }
        }
        .sorted { ($0.departure, $0.transfers) < ($1.departure, $1.transfers) }
    }

    // MARK: - App models

    /// Same shape the existing planners produce: one `JourneyLeg` per vehicle.
    static func trips(_ journeys: [Journey], in network: Network, now: Date = Date()) -> [GoViewModel.GoTrip] {
        journeys.map { journey in
            let parts = journey.legs.map { leg -> (leg: GoViewModel.JourneyLeg, stops: [(code: String, name: String, time: Date)]) in
                let pattern = network.patterns[leg.pattern]
                let trip = network.trips[pattern.firstTrip + leg.trip]
                let stops = (leg.boardPosition...leg.alightPosition).map { position -> (code: String, name: String, time: Date) in
                    let stop = Int(pattern.stops[position])
                    let at = network.timeIndex(pattern, trip: leg.trip, position: position)
                    let seconds = position == leg.boardPosition ? network.departures[at] : network.arrivals[at]
                    return (network.stopIDs[stop], network.stopNames[stop], network.serviceDayStart.addingTimeInterval(Double(seconds)))
                }
                let first = stops[0], last = stops[stops.count - 1]
                let journeyLeg = GoViewModel.JourneyLeg(
                    mode: pattern.mode == .train ? .train : .bus,
                    lineCode: pattern.routeCode,
                    lineName: pattern.mode == .train ? pattern.routeName : pattern.routeCode,
                    tripNumber: trip.number,
                    boardStopCode: first.code, boardStopName: first.name,
                    alightStopCode: last.code, alightStopName: last.name,
                    departDate: first.time, arriveDate: last.time,
                    intermediateStops: stops.dropFirst().dropLast().map {
                        .init(code: $0.code, name: $0.name, time: $0.time, isMajor: false)
                    }
                )
                return (journeyLeg, stops)
            }
            let legs = parts.map(\.leg)
            var timeline: [GoViewModel.TimelineStop] = []
            for part in parts {
                for stop in part.stops {
                    // A same-stop change shows the stop once, at the arrival.
                    if timeline.last?.code == stop.code { continue }
                    timeline.append(.init(code: stop.code, name: stop.name, time: stop.time, isMajor: false, isPassed: stop.time < now))
                }
            }
            let departDate = network.serviceDayStart.addingTimeInterval(Double(journey.departure))
            let arrivalDate = network.serviceDayStart.addingTimeInterval(Double(journey.arrival))
            let first = legs[0]
            let lastPattern = network.patterns[journey.legs[journey.legs.count - 1].pattern]
            return GoViewModel.GoTrip(
                tripNumber: first.tripNumber,
                lineCode: first.lineCode,
                lineName: legs.count == 1 ? first.lineName : legs.compactMap(\.lineCode).joined(separator: " → "),
                departDate: departDate,
                arrivalDate: arrivalDate,
                duration: AppTheme.durationLabel(minutes: max(1, Int(arrivalDate.timeIntervalSince(departDate) / 60))),
                platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
                status: departDate < now ? .departed : .scheduled,
                statusDetail: nil,
                mode: first.mode,
                timelineStops: timeline,
                terminusStopCode: network.stopIDs[Int(lastPattern.stops[lastPattern.stops.count - 1])],
                journeyLegs: legs
            )
        }
    }

    /// Plans `from` → `to` (stop or station codes) for departures in the window.
    static func plan(in network: Network, from: String, to: String, earliest: Date, latest: Date,
                     now: Date = Date()) -> [GoViewModel.GoTrip] {
        let start = network.serviceDayStart
        let found = journeys(in: network, from: network.stopGroup(for: from), to: network.stopGroup(for: to),
                             earliest: Int32(clamping: Int(earliest.timeIntervalSince(start))),
                             latest: Int32(clamping: Int(latest.timeIntervalSince(start))))
        return trips(found, in: network, now: now)
    }
}

// MARK: - GTFS

extension RaptorPlanner {
    /// Builds the network for one Toronto service day from the GO GTFS zip
    /// (rail and bus together), including the previous day's trips that run
    /// past midnight into it.
    static func network(gtfsZip data: Data, serviceDate: Date, rules: Rules = Rules(),
                        extraFootpaths: [Footpath] = knownWalkingTransfers) throws -> Network {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let zipURL = directory.appendingPathComponent("feed.zip")
        try data.write(to: zipURL)
        guard let archive = UPZipArchive(url: zipURL) else { throw APIError.noData }
        let wanted: Set<String> = ["routes.txt", "trips.txt", "stop_times.txt", "calendar.txt",
                                   "calendar_dates.txt", "stops.txt", "transfers.txt"]
        for entry in archive.entries {
            let name = URL(fileURLWithPath: entry.path).lastPathComponent
            if wanted.contains(name) { try archive.extract(entry, to: directory.appendingPathComponent(name)) }
        }
        return try network(gtfsDirectory: directory, serviceDate: serviceDate, rules: rules, extraFootpaths: extraFootpaths)
    }

    /// GO's verified pedestrian transfers (BusConnectionPlanner.walkingTransfers).
    static var knownWalkingTransfers: [Footpath] {
        BusConnectionPlanner.walkingTransfers.map {
            Footpath(from: $0.key, to: $0.value.to, seconds: Int32($0.value.minimumSeconds))
        }
    }

    static func network(gtfsDirectory directory: URL, serviceDate: Date, rules: Rules = Rules(),
                        extraFootpaths: [Footpath] = []) throws -> Network {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        let day = calendar.startOfDay(for: serviceDate)
        let previousDay = calendar.date(byAdding: .day, value: -1, to: day)!
        // Previous-day times count from that day's start; on a DST night that
        // start is 23 or 25 hours earlier, not 24.
        let previousShift = Int32(previousDay.timeIntervalSince(day))
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyyMMdd"
        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

        func rows(_ name: String, visit: ([String: String]) -> Void) throws {
            let url = directory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            var headers: [String] = []
            for line in try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline) {
                let values = UPExpressService.parseCSVLine(String(line))
                if headers.isEmpty { headers = values.map { $0.replacingOccurrences(of: "\u{FEFF}", with: "") } }
                else { visit(Dictionary(zip(headers, values), uniquingKeysWith: { first, _ in first })) }
            }
        }

        func activeServices(on date: Date) throws -> Set<String> {
            let key = formatter.string(from: date)
            let weekday = weekdays[calendar.component(.weekday, from: date) - 1]
            var active = Set<String>()
            try rows("calendar.txt") { row in
                if let service = row["service_id"], row[weekday] == "1",
                   (row["start_date"] ?? "") <= key, (row["end_date"] ?? "") >= key { active.insert(service) }
            }
            try rows("calendar_dates.txt") { row in
                guard row["date"] == key, let service = row["service_id"] else { return }
                if row["exception_type"] == "1" { active.insert(service) } else if row["exception_type"] == "2" { active.remove(service) }
            }
            return active
        }
        let today = try activeServices(on: day)
        let yesterday = try activeServices(on: previousDay)

        var routes: [String: (code: String, name: String, mode: Mode)] = [:]
        try rows("routes.txt") { row in
            guard let id = row["route_id"], let code = row["route_short_name"] else { return }
            switch row["route_type"] {
            case "2": routes[id] = (code, row["route_long_name"] ?? code, .train)
            case "3": routes[id] = (code, row["route_long_name"] ?? code, .bus)
            default: break
            }
        }

        struct PendingTrip {
            let route: (code: String, name: String, mode: Mode)
            let variant: String
            let number: String
            let headsign: String?
            let shift: Int32
            let previousDay: Bool
            var stops: [(sequence: Int, time: TripInput.StopTime)] = []
        }
        var pending: [String: Int] = [:]
        var tripList: [PendingTrip] = []
        try rows("trips.txt") { row in
            guard let id = row["trip_id"], let route = routes[row["route_id"] ?? ""] else { return }
            let service = row["service_id"] ?? ""
            let isToday = today.contains(service)
            guard isToday || yesterday.contains(service) else { return }
            // The same trip_id cannot be both; today's copy wins.
            let variant = row["route_variant"].flatMap { $0.isEmpty ? nil : $0 } ?? route.code
            pending[id] = tripList.count
            tripList.append(PendingTrip(route: route, variant: variant,
                number: String(id.split(separator: "-").last ?? Substring(id)),
                headsign: row["trip_headsign"], shift: isToday ? 0 : previousShift, previousDay: !isToday))
        }

        try readStopTimes(directory.appendingPathComponent("stop_times.txt")) { tripID, stopID, sequence, arrival, departure, pickup, dropOff in
            guard let index = pending[tripID] else { return }
            // Stops forbidding both are operational timing points.
            guard pickup != 1 || dropOff != 1 else { return }
            let shift = tripList[index].shift
            tripList[index].stops.append((sequence, .init(stopID: stopID, arrival: arrival + shift, departure: departure + shift,
                                                         canBoard: pickup != 1, canAlight: dropOff != 1)))
        }

        let inputs = tripList.compactMap { trip -> TripInput? in
            let ordered = trip.stops.sorted { $0.sequence < $1.sequence }.map(\.time)
            guard ordered.count >= 2 else { return nil }
            // Yesterday's trips only matter once they pass midnight into today.
            if trip.previousDay, (ordered.last?.arrival ?? -1) < 0 { return nil }
            return TripInput(routeCode: trip.variant, routeName: trip.route.name, mode: trip.route.mode,
                             number: trip.number, headsign: trip.headsign, stopTimes: ordered)
        }

        var stops: [StopInput] = []
        try rows("stops.txt") { row in
            guard let id = row["stop_id"] else { return }
            stops.append(StopInput(id: id, name: row["stop_name"] ?? id,
                                   latitude: row["stop_lat"].flatMap(Double.init), longitude: row["stop_lon"].flatMap(Double.init)))
        }
        var footpaths = extraFootpaths
        try rows("transfers.txt") { row in
            guard row["transfer_type"] == "2", let from = row["from_stop_id"], let to = row["to_stop_id"], from != to,
                  let seconds = row["min_transfer_time"].flatMap(Int32.init) else { return }
            footpaths.append(Footpath(from: from, to: to, seconds: seconds, colocated: true))
        }
        return Network(trips: inputs, stops: stops, footpaths: footpaths, serviceDayStart: day, rules: rules)
    }

    /// Byte-level stop_times.txt reader: the file is ~60 MB and String CSV
    /// parsing dominated the parse time. Fields used here contain no quotes or
    /// commas (stop_headsign, which may, is never read).
    private static func readStopTimes(_ url: URL,
        visit: (_ trip: String, _ stop: String, _ sequence: Int, _ arrival: Int32, _ departure: Int32,
                _ pickup: Int, _ dropOff: Int) -> Void) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            let count = bytes.count
            var start = 0
            if count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { start = 3 }
            var columns: [String: Int] = [:]
            var fields: [(Int, Int)] = []
            fields.reserveCapacity(12)
            var lineStart = start
            func text(_ field: (Int, Int)) -> String {
                var (from, to) = field
                if to > from, bytes[from] == 0x22 { from += 1 }
                if to > from, bytes[to - 1] == 0x22 { to -= 1 }
                return String(decoding: UnsafeBufferPointer(rebasing: bytes[from..<to]), as: UTF8.self)
            }
            func integer(_ field: (Int, Int)) -> Int? {
                var value = 0
                var digits = 0
                for at in field.0..<field.1 {
                    let byte = bytes[at]
                    if byte == 0x22 || byte == 0x20 { continue }
                    guard byte >= 0x30, byte <= 0x39 else { return nil }
                    value = value * 10 + Int(byte - 0x30)
                    digits += 1
                }
                return digits > 0 ? value : nil
            }
            func seconds(_ field: (Int, Int)) -> Int32? {
                var parts = [0, 0, 0]
                var part = 0
                var digits = 0
                for at in field.0..<field.1 {
                    let byte = bytes[at]
                    if byte == 0x3A {
                        part += 1
                        guard part < 3 else { return nil }
                    } else if byte >= 0x30, byte <= 0x39 {
                        parts[part] = parts[part] * 10 + Int(byte - 0x30)
                        digits += 1
                    } else if byte != 0x22, byte != 0x20 {
                        return nil
                    }
                }
                guard part == 2, digits > 0, parts[1] < 60, parts[2] < 60 else { return nil }
                return Int32(parts[0] * 3600 + parts[1] * 60 + parts[2])
            }
            var trip = -1, stop = -1, sequence = -1, arrival = -1, departure = -1, pickup = -1, dropOff = -1
            while lineStart < count {
                var end = lineStart
                while end < count, bytes[end] != 0x0A { end += 1 }
                var lineEnd = end
                if lineEnd > lineStart, bytes[lineEnd - 1] == 0x0D { lineEnd -= 1 }
                fields.removeAll(keepingCapacity: true)
                var fieldStart = lineStart
                for at in lineStart..<lineEnd where bytes[at] == 0x2C {
                    fields.append((fieldStart, at))
                    fieldStart = at + 1
                }
                fields.append((fieldStart, lineEnd))
                defer { lineStart = end + 1 }
                if lineEnd == lineStart { continue }
                if columns.isEmpty {
                    for (offset, field) in fields.enumerated() { columns[text(field)] = offset }
                    trip = columns["trip_id"] ?? -1
                    stop = columns["stop_id"] ?? -1
                    sequence = columns["stop_sequence"] ?? -1
                    arrival = columns["arrival_time"] ?? -1
                    departure = columns["departure_time"] ?? -1
                    pickup = columns["pickup_type"] ?? -1
                    dropOff = columns["drop_off_type"] ?? -1
                    continue
                }
                guard trip >= 0, stop >= 0, sequence >= 0, departure >= 0,
                      max(trip, stop, sequence, departure, arrival) < fields.count,
                      let order = integer(fields[sequence]),
                      let leave = seconds(fields[departure]) else { continue }
                let reach = arrival >= 0 ? (seconds(fields[arrival]) ?? leave) : leave
                let board = pickup >= 0 && pickup < fields.count ? (integer(fields[pickup]) ?? 0) : 0
                let alight = dropOff >= 0 && dropOff < fields.count ? (integer(fields[dropOff]) ?? 0) : 0
                visit(text(fields[trip]), text(fields[stop]), order, reach, leave, board, alight)
            }
        }
    }
}
