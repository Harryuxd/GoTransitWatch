import Foundation

/// One upcoming bus from GO's Union Station Bus Terminal departure board
/// (`GET /stops/02300/departures`). Zone and gate come from that board.
/// Open Data platform fields are not part of this type.
struct UnionBusDeparture: Equatable, Sendable, Identifiable {
    let lineCode: String
    let service: String
    let tripNumber: String
    let scheduledTime: String
    let zone: String?
    let gate: String?
    /// Stops from Union Station Bus Terminal through the end of the trip.
    var stops: [UnionBusBoardStop] = []

    var id: String { "\(lineCode)-\(tripNumber)-\(scheduledTime)" }

    /// Last stop on the trip, or the short service name when the timetable has not loaded.
    var destinationName: String {
        if let last = stops.last, !last.name.isEmpty, last.name != last.code {
            return last.name
        }
        return service.isEmpty ? lineCode : service
    }

    /// One chip for the train-style row. Zone and gate when both are posted,
    /// either one alone, or nil so the row omits the chip.
    var boardingChipText: String? {
        switch (zone, gate) {
        case let (zone?, gate?):
            return "Zone \(zone) · Gate \(gate)"
        case let (zone?, nil):
            return "Zone \(zone)"
        case let (nil, gate?):
            return gate
        default:
            return nil
        }
    }

    /// Clock time on the Toronto service day that contains `now`.
    /// A time more than two hours in the past rolls to the next day so late-night
    /// boards don't show yesterday's departure.
    func departDate(relativeTo now: Date, calendar: Calendar = UnionBusDeparturesClient.toronto) -> Date? {
        let parts = scheduledTime.split(separator: ":")
        guard parts.count >= 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]) else { return nil }
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = hour
        components.minute = minute
        components.second = 0
        guard var date = calendar.date(from: components) else { return nil }
        if date < now.addingTimeInterval(-2 * 60 * 60),
           let next = calendar.date(byAdding: .day, value: 1, to: date) {
            date = next
        }
        return date
    }

    func withLineCode(_ code: String) -> UnionBusDeparture {
        guard code != lineCode else { return self }
        return UnionBusDeparture(lineCode: code, service: service, tripNumber: tripNumber,
                                 scheduledTime: scheduledTime, zone: zone, gate: gate, stops: stops)
    }

    func withStops(_ stops: [UnionBusBoardStop]) -> UnionBusDeparture {
        var copy = self
        copy.stops = stops
        return copy
    }

    /// The portion of a timetable that boards at Union Station Bus Terminal.
    static func stopsFromUnion(_ stops: [BusRouteStop]) -> [BusRouteStop] {
        guard let index = stops.firstIndex(where: { isUnionBusTerminal($0.code) }) else { return stops }
        return Array(stops[index...])
    }

    /// Fills live rows with their stop list and adds later timetable departures
    /// the live board has not posted yet. A missing timetable leaves the rows unchanged.
    static func attachingTimetable(to rows: [UnionBusDeparture], on date: Date = Date()) async -> [UnionBusDeparture] {
        async let catalog: Void = GOStopSearchCatalog.shared.refreshIfNeeded()
        let trips = (try? await GOBusGTFSSchedule.shared.trips(on: date)) ?? []
        await catalog
        return supplementing(rows, with: trips, now: date)
    }

    /// Live rows keep their zone and gate. Timetable trips that are still ahead,
    /// and are not already on the live board, are appended.
    static func supplementing(_ rows: [UnionBusDeparture], with trips: [BusRouteTrip], now: Date) -> [UnionBusDeparture] {
        let patterned = rows.map { row in
            guard let trip = trips.first(where: { matches($0, row) }) else { return row }
            let named = row.withLineCode(specificLineCode(board: row.lineCode, timetable: trip.lineCode))
            guard let board = boardStops(from: trip) else { return named }
            return named.withStops(board)
        }
        let extras = trips.compactMap { trip -> UnionBusDeparture? in
            guard !patterned.contains(where: { matches(trip, $0) }) else { return nil }
            return scheduledDeparture(from: trip, now: now)
        }
        return (patterned + extras).sorted { lhs, rhs in
            (lhs.departDate(relativeTo: now) ?? .distantFuture)
                < (rhs.departDate(relativeTo: now) ?? .distantFuture)
        }
    }

    /// The departures feed often drops the branch letter that Union's signs show
    /// ("21" for 21C). The same trip in the timetable keeps it, so prefer that.
    static func specificLineCode(board: String, timetable: String) -> String {
        let timetable = timetable.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !timetable.isEmpty,
              timetable.count > board.count,
              timetable.uppercased().hasPrefix(board.uppercased()),
              timetable.dropFirst(board.count).allSatisfy(\.isLetter) else { return board }
        return timetable.uppercased()
    }

    private static func boardStops(from trip: BusRouteTrip) -> [UnionBusBoardStop]? {
        guard let index = trip.stops.firstIndex(where: { isUnionBusTerminal($0.code) }),
              index < trip.stops.count - 1 else { return nil }
        let board = trip.stops[index...].compactMap { stop -> UnionBusBoardStop? in
            guard let time = stopDate(stop.time) else { return nil }
            return UnionBusBoardStop(
                code: stop.code,
                name: RouteStopsProvider.name(forStopCode: stop.code),
                time: time
            )
        }
        return board.count >= 2 ? board : nil
    }

    private static func scheduledDeparture(from trip: BusRouteTrip, now: Date) -> UnionBusDeparture? {
        guard let board = boardStops(from: trip) else { return nil }
        let union = trip.stops.first { isUnionBusTerminal($0.code) }
        if union?.pickupAllowed == false { return nil }
        guard board[0].time >= now.addingTimeInterval(-2 * 60) else { return nil }
        let number = trip.number.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !number.isEmpty else { return nil }
        let service = trip.display?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return UnionBusDeparture(
            lineCode: trip.lineCode,
            service: service,
            tripNumber: number,
            scheduledTime: clock(board[0].time),
            zone: nil,
            gate: nil
        ).withStops(board)
    }

    private static func clock(_ date: Date) -> String {
        clockFormatter.string(from: date)
    }

    /// Shared: the board formats or parses every stop of every timetable trip, and building a
    /// formatter costs far more than using one. Never mutate them.
    private static let clockFormatter = torontoFormatter("HH:mm")
    private static let stopTimeFormatter = torontoFormatter("yyyy-MM-dd HH:mm:ss")

    private static func torontoFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = UnionBusDeparturesClient.toronto.timeZone
        formatter.dateFormat = format
        return formatter
    }

    private static func matches(_ trip: BusRouteTrip, _ row: UnionBusDeparture) -> Bool {
        let number = trip.number.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanted = row.tripNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty, number == wanted || number.hasSuffix("-\(wanted)") else { return false }
        if trip.lineCode.caseInsensitiveCompare(row.lineCode) == .orderedSame { return true }
        let tripDigits = trip.lineCode.prefix { $0.isNumber }
        let rowDigits = row.lineCode.prefix { $0.isNumber }
        return !tripDigits.isEmpty && tripDigits == rowDigits
    }

    fileprivate static func isUnionBusTerminal(_ code: String) -> Bool {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.caseInsensitiveCompare("UNIONT") == .orderedSame { return true }
        guard trimmed.allSatisfy(\.isNumber), let value = Int(trimmed) else { return false }
        return value == 2300
    }

    fileprivate static func stopDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        return stopTimeFormatter.date(from: raw)
    }
}

/// Zone and gate posted together on a bus, split so the detail stat can stack them.
struct BusBoardingPlace: Equatable {
    var zone: String?
    var gate: String?

    /// "Zone D · Gate 13", "Zone D", "Gate 13", or a bare gate number.
    static func parse(_ raw: String?) -> BusBoardingPlace? {
        guard let raw else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != "--", text != "—" else { return nil }
        var zone: String?
        var gate: String?
        for part in text.split(whereSeparator: { $0 == "·" || $0 == "|" || $0 == "," }) {
            let piece = part.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = piece.lowercased()
            if lower.hasPrefix("zone ") {
                zone = String(piece.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            } else if lower.hasPrefix("gate ") {
                gate = String(piece.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            } else if lower.hasPrefix("bay ") {
                gate = String(piece.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            } else if piece.allSatisfy(\.isNumber) {
                gate = piece
            } else if zone == nil, piece.count == 1, piece.first?.isLetter == true {
                zone = piece
            }
        }
        guard zone?.isEmpty == false || gate?.isEmpty == false else { return nil }
        return BusBoardingPlace(zone: zone?.nilIfEmpty, gate: gate?.nilIfEmpty)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// One bus trip's stops from the boarding stop through the end, from the GTFS timetable.
enum BusTripPattern {
    static func timeline(tripNumber: String, lineCode: String?, boardingCode: String, on date: Date) async -> [GoViewModel.TimelineStop] {
        let trips = (try? await GOBusGTFSSchedule.shared.trips(on: date)) ?? []
        guard let trip = trips.first(where: { matches($0, number: tripNumber, lineCode: lineCode) }) else { return [] }
        return timeline(from: trip, boardingCode: boardingCode)
    }

    static func timeline(from trip: BusRouteTrip, boardingCode: String) -> [GoViewModel.TimelineStop] {
        let board = slice(trip.stops, boardingCode: boardingCode)
        return board.compactMap { stop in
            guard let raw = stop.time, let time = UnionBusDeparture.stopDate(raw) else { return nil }
            return GoViewModel.TimelineStop(
                code: stop.code,
                name: RouteStopsProvider.name(forStopCode: stop.code),
                time: time,
                isMajor: stop.isMajor,
                isPassed: false
            )
        }
    }

    static func slice(_ stops: [BusRouteStop], boardingCode: String) -> [BusRouteStop] {
        guard let index = stops.firstIndex(where: { codesMatch($0.code, boardingCode) }) else { return stops }
        let rest = Array(stops[index...])
        return rest.count >= 2 ? rest : stops
    }

    private static func matches(_ trip: BusRouteTrip, number: String, lineCode: String?) -> Bool {
        let wanted = number.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = trip.number.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty, candidate == wanted || candidate.hasSuffix("-\(wanted)") else { return false }
        guard let lineCode, !lineCode.isEmpty else { return true }
        if trip.lineCode.caseInsensitiveCompare(lineCode) == .orderedSame { return true }
        let tripDigits = trip.lineCode.prefix { $0.isNumber }
        let lineDigits = lineCode.prefix { $0.isNumber }
        return !tripDigits.isEmpty && tripDigits == lineDigits
    }

    private static func codesMatch(_ stop: String, _ boarding: String) -> Bool {
        if stop.caseInsensitiveCompare(boarding) == .orderedSame { return true }
        if UnionBusDeparture.isUnionBusTerminal(stop), UnionBusDeparture.isUnionBusTerminal(boarding) { return true }
        if let left = Int(stop.filter(\.isNumber)), let right = Int(boarding.filter(\.isNumber)),
           !stop.isEmpty, !boarding.isEmpty, left == right { return true }
        return false
    }
}

struct UnionBusBoardStop: Equatable, Sendable {
    let code: String
    let name: String
    let time: Date
}

protocol UnionBusDeparturesTransport: Sendable {
    func response(for request: URLRequest) async throws -> (Data, Int)
}

struct URLSessionUnionBusTransport: UnionBusDeparturesTransport {
    func response(for request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        return (data, status)
    }
}

struct UnionBusDeparturesError: LocalizedError, Equatable {
    let statusCode: Int?

    var errorDescription: String? {
        String(localized: "Couldn't load Union buses. Pull to try again.", comment: "Union bus board load failure. Pull means pull-to-refresh.")
    }
}

/// Loads the live Union Station Bus Terminal board from GO's website departures API.
/// Not the Open Data client, and not proxied through the live-activity server.
struct UnionBusDeparturesClient: Sendable {
    static let stopCode = "02300"
    static let pageLimit = 50
    static let browserUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    static var requestURL: URL {
        URL(string: "https://api.metrolinx.com/external/go/departures/stops/\(stopCode)/departures?page=1&transitTypeName=B&pageLimit=\(pageLimit)")!
    }

    static var toronto: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        return calendar
    }

    var transport: any UnionBusDeparturesTransport = URLSessionUnionBusTransport()

    func load() async throws -> [UnionBusDeparture] {
        let first = try await send(userAgent: nil)
        if first.1 == 403 {
            let second = try await send(userAgent: Self.browserUserAgent)
            return try Self.finish(second)
        }
        return try Self.finish(first)
    }

    private func send(userAgent: String?) async throws -> (Data, Int) {
        var request = URLRequest(url: Self.requestURL)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let userAgent {
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        return try await transport.response(for: request)
    }

    private static func finish(_ result: (Data, Int)) throws -> [UnionBusDeparture] {
        let (data, status) = result
        guard (200..<300).contains(status) else {
            throw UnionBusDeparturesError(statusCode: status)
        }
        return try decode(data)
    }

    static func decode(_ data: Data) throws -> [UnionBusDeparture] {
        let decoded = try JSONDecoder().decode(Payload.self, from: data)
        return (decoded.busDepartures?.items ?? []).compactMap { item in
            let line = present(item.lineCode)
            let time = present(item.scheduledTime)
            guard let line, let time else { return nil }
            return UnionBusDeparture(
                lineCode: line,
                service: present(item.service) ?? "",
                tripNumber: present(item.tripNumber) ?? "",
                scheduledTime: time,
                zone: present(item.zone),
                gate: present(item.gate)
            )
        }
    }

    private static func present(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

private extension UnionBusDeparturesClient {
    struct Payload: Decodable {
        let busDepartures: Page?
    }

    struct Page: Decodable {
        let items: [Item]?
    }

    struct Item: Decodable {
        let lineCode: String?
        let service: String?
        let tripNumber: String?
        let scheduledTime: String?
        let zone: String?
        let gate: String?
    }
}
