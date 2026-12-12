import Foundation
import Combine
import os

enum APIError: Error, LocalizedError {
    case invalidURL
    case noData
    case decodingError(Error)
    case networkError(Error)
    case serverError(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL:          return "Invalid URL"
        case .noData:              return "No data received"
        case .decodingError(let e):return "Decoding error: \(e.localizedDescription)"
        case .networkError(let e): return "Network error: \(e.localizedDescription)"
        case .serverError(let c):  return "Server error: \(c)"
        }
    }
}

class GOTransitService: ObservableObject {
    static let shared = GOTransitService()
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? AppBranding.loggerSubsystem,
        category: "GOTransitService"
    )
    /// Coordinates in-flight requests and caches responses with endpoint-appropriate TTLs.
    private static let requestCoordinator = RequestCoordinator()

    /// GO's Open Data API only speaks HTTP/1.1, and `URLSession.shared` opens at most
    /// 6 connections per host. A day search sends 12 Journey windows at once, and GO
    /// answers some of them in 4–8 s, so fast calls queued behind them: the line
    /// timetable, which answers in under a second alone, took 4–8 s inside a search
    /// (St. Catharines → Union, Dec 2026). Allow the whole sweep in flight at once.
    nonisolated static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpMaximumConnectionsPerHost = 16
        return URLSession(configuration: configuration)
    }()

    func invalidateCache() async {
        await Self.requestCoordinator.invalidateAll()
    }

    private let baseURL: String
    private let apiKey:  String

    init(baseURL: String = APIConfig.baseURL, apiKey: String = APIConfig.apiKey) {
        self.baseURL = baseURL
        self.apiKey  = apiKey
    }

    private actor RequestCoordinator {
        struct CachedResponse {
            let data: Data
            let statusCode: Int
            let timestamp: Date
        }

        private var inFlightRequests: [String: Task<(Data, Int), Error>] = [:]
        private var cachedResponses: [String: CachedResponse] = [:]

        let defaultTTL: TimeInterval

        init(defaultTTL: TimeInterval = 15) {
            self.defaultTTL = defaultTTL
        }

        /// Endpoint-aware TTL:
        /// - Fares & Static stops: 24 hours
        /// - Line day schedules: 1 hour
        /// - Corridor journey schedules: 15 minutes
        /// - Stop destinations: 30 minutes
        /// - Service Alerts: 1 minute
        /// - Real-time tracking / NextService / Union: 15 seconds
        private func ttl(for key: String) -> TimeInterval {
            let lower = key.lowercased()
            if lower.contains("/fares/") || lower.contains("/stop/all") || lower.contains("/stop/details/") {
                return 24 * 3600
            }
            if lower.contains("/schedule/line/") || lower.contains("/schedule/line/all/") {
                return 60 * 60
            }
            if lower.contains("/schedule/journey/") {
                return 15 * 60
            }
            if lower.contains("/stop/destinations/") {
                return 30 * 60
            }
            if lower.contains("/serviceupdate/servicealert/") || lower.contains("/serviceupdate/informationalert/") {
                return 60
            }
            return defaultTTL
        }

        func execute(request: URLRequest, context: String) async throws -> (Data, Int, Bool) {
            let cacheKey = request.url?.absoluteString ?? context
            let itemTTL = ttl(for: cacheKey)

            if let cached = cachedResponses[cacheKey], Date().timeIntervalSince(cached.timestamp) < itemTTL {
                return (cached.data, cached.statusCode, true)
            }

            if let inFlight = inFlightRequests[cacheKey] {
                let result = try await inFlight.value
                return (result.0, result.1, true)
            }

            let task = Task { () throws -> (Data, Int) in
                let (data, response) = try await GOTransitService.urlSession.data(for: request)

                guard let http = response as? HTTPURLResponse else {
                    throw APIError.noData
                }

                return (data, http.statusCode)
            }

            inFlightRequests[cacheKey] = task
            defer { inFlightRequests[cacheKey] = nil }

            let result = try await task.value
            if (200...299).contains(result.1) {
                cachedResponses[cacheKey] = CachedResponse(data: result.0, statusCode: result.1, timestamp: Date())
            }

            return (result.0, result.1, false)
        }

        func invalidateAll() {
            cachedResponses.removeAll()
        }
    }

    private func makeURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        guard var components = URLComponents(string: baseURL + path) else {
            throw APIError.invalidURL
        }

        var items = queryItems
        items.append(URLQueryItem(name: "key", value: apiKey))
        components.queryItems = items

        guard let url = components.url else {
            throw APIError.invalidURL
        }

        return url
    }

    private func request(for path: String, queryItems: [URLQueryItem] = []) throws -> URLRequest {
        let url = try makeURL(path: path, queryItems: queryItems)
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func performRequest(_ request: URLRequest, context: String) async throws -> (Data, Int) {
        let started = Date()
        func ms() -> String { "\(Int(Date().timeIntervalSince(started) * 1000))" }
        // Only the endpoint path (no key/query) is logged, keeping exports clean.
        let endpoint = request.url?.path ?? context

        do {
            let (data, statusCode, usedCache) = try await Self.requestCoordinator.execute(request: request, context: context)

            guard (200...299).contains(statusCode) else {
                Self.logger.error("\(context, privacy: .public) failed with status \(statusCode)")
                DiagLog.api(
                    "\(endpoint) → HTTP \(statusCode)",
                    level: .error,
                    detail: ["ms": ms(), "bytes": "\(data.count)", "cache": usedCache ? "1" : "0"]
                )
                throw APIError.serverError(statusCode)
            }

            // Metrolinx returns HTTP 200 with an in-body ErrorCode (e.g. 204 "No
            // Content") for empty results — surface that so a paste shows whether
            // the API had data at all.
            let errorCode = Self.peekMetrolinxErrorCode(in: data)
            var detail: [String: String] = ["ms": ms(), "bytes": "\(data.count)", "cache": usedCache ? "1" : "0"]
            if let errorCode { detail["errorCode"] = errorCode }
            DiagLog.api(
                "\(endpoint) → \(statusCode)\(errorCode.map { " (ErrorCode \($0))" } ?? "")",
                level: errorCode != nil && errorCode != "200" && errorCode != "204" ? .warn : .info,
                detail: detail
            )

            return (data, statusCode)
        } catch let error as APIError {
            Self.logger.error("\(context, privacy: .public) API error: \(String(describing: error), privacy: .public)")
            throw error
        } catch let error as URLError {
            Self.logger.error("\(context, privacy: .public) network error: \(error.localizedDescription, privacy: .public)")
            DiagLog.api("\(endpoint) → network error", level: .error, detail: ["ms": ms(), "err": error.localizedDescription])
            throw APIError.networkError(error)
        } catch {
            Self.logger.error("\(context, privacy: .public) unexpected error: \(error.localizedDescription, privacy: .public)")
            DiagLog.api("\(endpoint) → error", level: .error, detail: ["ms": ms(), "err": error.localizedDescription])
            throw APIError.networkError(error)
        }
    }

    /// Cheap scan for Metrolinx's in-body `"ErrorCode":"204"` without full decode.
    private static func peekMetrolinxErrorCode(in data: Data) -> String? {
        guard data.count < 4096,
              let text = String(data: data, encoding: .utf8),
              let range = text.range(of: "\"ErrorCode\"") else { return nil }
        let tail = text[range.upperBound...].prefix(24)
        let digits = tail.drop { $0 != ":" }.dropFirst().filter { $0.isNumber }
        return digits.isEmpty ? nil : String(digits.prefix(4))
    }

    // MARK: - Generic Fetch
    // Metrolinx API format: GET /OpenDataAPI/api/V1/<path>?key=<apiKey>
    private func fetch<T: Decodable>(_ path: String) async throws -> T {
        let request = try request(for: path)

        do {
            let (data, _) = try await performRequest(request, context: path)
            // Decode off the main actor so trip detail + Glance don't freeze sheet gestures.
            return try await Task.detached(priority: .utility) {
                try JSONDecoder().decode(T.self, from: data)
            }.value
        } catch let error as APIError {
            Self.logger.error("Decoding/fetch failure for \(path, privacy: .public): \(String(describing: error), privacy: .public)")
            throw error
        } catch let error as DecodingError {
            Self.logger.error("Decoding failure for \(path, privacy: .public): \(String(describing: error), privacy: .public)")
            throw APIError.decodingError(error)
        } catch {
            Self.logger.error("Unexpected fetch failure for \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw APIError.networkError(error)
        }
    }

    // MARK: - Union Departures
    /// GET /ServiceUpdate/UnionDepartures/All
    /// Displays the nearest departures for buses and trains from Union Station
    func getUnionDepartures() async throws -> UnionDeparturesResponse {
        try await fetch("/ServiceUpdate/UnionDepartures/All")
    }

    // MARK: - Stops
    /// GET /Stop/All
    func getAllStops() async throws -> StopListResponse {
        try await fetch("/Stop/All")
    }

    /// GET /Stop/Details/{StopCode}
    func getStopDetails(stopCode: String) async throws -> StopDetailsResponse {
        try await fetch("/Stop/Details/\(stopCode)")
    }

    /// GET /Stop/NextService/{StopCode}
    /// Displays predictions for all lines that feed a certain bus or train stop
    func getNextService(stopCode: String) async throws -> NextServiceResponse {
        try await fetch("/Stop/NextService/\(stopCode)")
    }

    /// GET /Stop/Destinations/{StopCode}/{FromTime}/{ToTime}
    /// Displays destinations of a stop (time format: HHmm e.g. "0800")
    func getStopDestinations(stopCode: String, from: String, to: String) async throws -> StopDestinationsResponse {
        try await fetch("/Stop/Destinations/\(stopCode)/\(from)/\(to)")
    }

    // MARK: - Alerts
    /// GET /ServiceUpdate/ServiceAlert/All
    func getServiceAlerts() async throws -> AlertsResponse {
        try await fetch("/ServiceUpdate/ServiceAlert/All")
    }

    /// GET /ServiceUpdate/InformationAlert/All
    func getInfoAlerts() async throws -> AlertsResponse {
        try await fetch("/ServiceUpdate/InformationAlert/All")
    }

    /// GET /ServiceUpdate/Exceptions/All  (also /Train or /Bus)
    /// Returns schedule exceptions — cancelled trips/stops
    func getExceptions(mode: String = "All") async throws -> ServiceExceptionsResponse {
        try await fetch("/ServiceUpdate/Exceptions/\(mode)")
    }

    /// Official static timetable fallback when OpenData omits a service day.
    func getBusGTFSFallback(for date: Date) async throws -> [BusRouteTrip] {
        #if GO_WIDGET_EXTENSION
        throw APIError.noData
        #else
        return try await GOBusGTFSSchedule.shared.trips(on: date)
        #endif
    }

    // MARK: - Schedule
    /// Complete direct-train timetable, independent of the Journey endpoint's five-result cap.
    /// First queries `/Schedule/Line/{Date}/{LineCode}/{Direction}` (~80 KB, <300ms) for any shared
    /// rail lines between `from` and `to`, falling back to the full GTFS zip only when no shared line matches.
    func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
        #if GO_WIDGET_EXTENSION
        throw APIError.noData
        #else
        if let fastLineJourneys = await fetchRailLineJourneys(for: date, from: from, to: to),
           let services = fastLineJourneys.schJourneys?.first?.services,
           !services.isEmpty {
            return fastLineJourneys
        }
        let trips = try await GOBusGTFSSchedule.shared.trips(on: date, rail: true)
        return GOBusGTFSSchedule.railJourneys(trips, from: from, to: to)
        #endif
    }

    #if !GO_WIDGET_EXTENSION
    /// Queries `/Schedule/Line/{Date}/{LineCode}/{Direction}` for shared rail corridor lines
    /// and converts matching direct trains into `ScheduleJourneyResponse` (with full stop patterns).
    private func fetchRailLineJourneys(for date: Date, from: String, to: String) async -> ScheduleJourneyResponse? {
        let canonicalFrom = GOStation.scheduleStopCode(for: from)
        let canonicalTo = GOStation.scheduleStopCode(for: to)
        guard canonicalFrom != canonicalTo else { return nil }

        let fromLines = Set(GOStation.station(forStopCode: canonicalFrom)?.lines ?? [])
        let toLines = Set(GOStation.station(forStopCode: canonicalTo)?.lines ?? [])
        let sharedLines = fromLines.intersection(toLines)
        guard !sharedLines.isEmpty else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let dateString = formatter.string(from: date)

        var requests: [(apiLineCode: String, appLineCode: String, direction: String)] = []
        for appLine in sharedLines.sorted() {
            let apiLine = (appLine.uppercased() == "KI") ? "GT" : appLine.uppercased()
            let directions: [String]
            switch appLine.uppercased() {
            case "BR", "RH", "ST":
                directions = ["N", "S"]
            default:
                directions = ["E", "W"]
            }
            for dir in directions {
                requests.append((apiLine, appLine.uppercased(), dir))
            }
        }

        let collectedTrips: [BusRouteTrip] = await withTaskGroup(of: [BusRouteTrip].self, returning: [BusRouteTrip].self) { group in
            for req in requests {
                group.addTask { @MainActor in
                    guard let response = try? await self.getScheduleByLine(
                        date: dateString,
                        lineCode: req.apiLineCode,
                        direction: req.direction
                    ) else {
                        return []
                    }
                    return response.busTrips.map { trip in
                        BusRouteTrip(
                            lineCode: req.appLineCode,
                            direction: trip.direction.isEmpty ? req.direction : trip.direction,
                            type: "T",
                            number: trip.number,
                            display: trip.display,
                            stops: trip.stops
                        )
                    }
                }
            }
            var all: [BusRouteTrip] = []
            for await batch in group {
                all.append(contentsOf: batch)
            }
            return all
        }

        guard !collectedTrips.isEmpty else { return nil }
        return GOBusGTFSSchedule.railJourneys(collectedTrips, from: canonicalFrom, to: canonicalTo)
    }
    #endif

    /// GET /Schedule/Line/{Date}/{LineCode}/{LineDirection}
    /// e.g. date = "20260402", lineCode = "LW", direction = "Inbound"
    func getScheduleByLine(date: String, lineCode: String, direction: String) async throws -> ScheduleLineResponse {
        try await fetch("/Schedule/Line/\(date)/\(lineCode)/\(direction)")
    }

    /// GET /Schedule/Line/All/{Date}
    /// Displays the lines in effect for the date provided
    func getAllLinesForDate(date: String) async throws -> ScheduleLineListResponse {
        try await fetch("/Schedule/Line/All/\(date)")
    }

    /// GET /Schedule/Trip/{Date}/{TripNumber}
    /// Displays trip stops in effect for the given trip number and date
    func getTripSchedule(date: String, tripNumber: String) async throws -> Data {
        let request = try request(for: "/Schedule/Trip/\(date)/\(tripNumber)")
        let (data, _) = try await performRequest(request, context: "/Schedule/Trip/\(date)/\(tripNumber)")
        return data
    }

    /// GET /Schedule/Journey/{Date}/{FromStopCode}/{ToStopCode}/{StartTime}/{MaxJourney}
    /// Displays a journey's lines, trips, stops and transfers. MaxJourney 1–5.
    func getJourney(date: String, fromStop: String, toStop: String,
                    startTime: String, maxJourney: Int = 3) async throws -> Data {
        let clampedMaxJourney = min(max(maxJourney, 1), 5)
        let request = try request(for: "/Schedule/Journey/\(date)/\(fromStop)/\(toStop)/\(startTime)/\(clampedMaxJourney)")
        let (data, _) = try await performRequest(request, context: "/Schedule/Journey/\(date)/\(fromStop)/\(toStop)/\(startTime)/\(clampedMaxJourney)")
        return data
    }

    // MARK: - Fares
    /// GET /Fares/{FromStopCode}/{ToStopCode}
    func getFares(from: String, to: String) async throws -> FaresResponse {
        try await fetch("/Fares/\(from)/\(to)")
    }

    /// GET /Fares/{FromStopCode}/{ToStopCode}/{OperationalDay}
    func getFares(from: String, to: String, operationalDay: String) async throws -> FaresResponse {
        try await fetch("/Fares/\(from)/\(to)/\(operationalDay)")
    }

    // MARK: - Service at a Glance
    /// GET /ServiceataGlance/Trains/All
    func getActiveTrains() async throws -> ActiveTrainsResponse {
        try await fetch("/ServiceataGlance/Trains/All")
    }

    /// GET /ServiceataGlance/Buses/All
    func busFleetIndex() async throws -> BusFleetIndex {
        let feed: BusFleetFeed = try await fetch("/Gtfs/Feed/VehiclePosition")
        return feed.index(now: Date().timeIntervalSince1970)
    }

    func getActiveBuses() async throws -> ActiveBusesResponse {
        try await fetch("/ServiceataGlance/Buses/All")
    }
}

// MARK: - Mock Data
extension GOTransitService {
    static var mockDepartures: [Departure] = [
        Departure(lineCode: "LW", lineName: "Lakeshore West", tripNumber: "107",
                  scheduledDepartureTime: "08:05", estimatedDepartureTime: "08:05",
                  actualDepartureTime: nil, status: "On Time", platform: "7",
                  direction: "West", destinationCode: "AL", destinationName: "Aldershot"),
        Departure(lineCode: "BR", lineName: "Barrie", tripNumber: "204",
                  scheduledDepartureTime: "08:12", estimatedDepartureTime: "08:17",
                  actualDepartureTime: nil, status: "Delayed", platform: "12",
                  direction: "North", destinationCode: "BA", destinationName: "Barrie South"),
        Departure(lineCode: "KI", lineName: "Kitchener", tripNumber: "331",
                  scheduledDepartureTime: "08:20", estimatedDepartureTime: "08:20",
                  actualDepartureTime: nil, status: "Boarding", platform: "4",
                  direction: "West", destinationCode: "KI", destinationName: "Kitchener"),
        Departure(lineCode: "LE", lineName: "Lakeshore East", tripNumber: "412",
                  scheduledDepartureTime: "08:30", estimatedDepartureTime: nil,
                  actualDepartureTime: nil, status: "On Time", platform: "9",
                  direction: "East", destinationCode: "OS", destinationName: "Oshawa"),
        Departure(lineCode: "ST", lineName: "Stouffville", tripNumber: "522",
                  scheduledDepartureTime: "08:45", estimatedDepartureTime: nil,
                  actualDepartureTime: nil, status: "Cancelled", platform: nil,
                  direction: "North", destinationCode: "LI", destinationName: "Old Elm"),
        Departure(lineCode: "MI", lineName: "Milton", tripNumber: "611",
                  scheduledDepartureTime: "09:00", estimatedDepartureTime: "09:00",
                  actualDepartureTime: nil, status: "On Time", platform: "3",
                  direction: "West", destinationCode: "ML", destinationName: "Milton"),
        Departure(lineCode: "RH", lineName: "Richmond Hill", tripNumber: "703",
                  scheduledDepartureTime: "09:15", estimatedDepartureTime: "09:15",
                  actualDepartureTime: nil, status: "On Time", platform: "6",
                  direction: "North", destinationCode: "GO", destinationName: "Gormley"),
    ]

    static var mockAlerts: [ServiceAlert] = [
        ServiceAlert(alertTitle: "Lakeshore West Service Disruption",
                     alertDescription: "Delays of up to 20 minutes on Lakeshore West due to track maintenance between Port Credit and Clarkson.",
                     affectedLines: "Lakeshore West",
                     startDate: "2026-04-02", endDate: "2026-04-02",
                     alertType: "Service"),
        ServiceAlert(alertTitle: "Station Construction at Oakville",
                     alertDescription: "Platform 2 at Oakville GO Station is temporarily closed for expansion work.",
                     affectedLines: "Lakeshore West",
                     startDate: "2026-04-01", endDate: "2026-04-30",
                     alertType: "Information"),
    ]

    static var mockStops: [Stop] = [
        Stop(stopCode: "UN", stopName: "Union Station",   publicStopName: "Union Station GO",
             latitude: 43.6452, longitude: -79.3806, locationCode: "UN"),
        Stop(stopCode: "EX", stopName: "Exhibition",      publicStopName: "Exhibition GO",
             latitude: 43.6357, longitude: -79.4193, locationCode: "EX"),
        Stop(stopCode: "MI", stopName: "Mimico",          publicStopName: "Mimico GO",
             latitude: 43.6124, longitude: -79.5051, locationCode: "MI"),
        Stop(stopCode: "LO", stopName: "Long Branch",     publicStopName: "Long Branch GO",
             latitude: 43.5951, longitude: -79.5420, locationCode: "LO"),
        Stop(stopCode: "PO", stopName: "Port Credit",     publicStopName: "Port Credit GO",
             latitude: 43.5520, longitude: -79.5833, locationCode: "PO"),
        Stop(stopCode: "OA", stopName: "Oakville",        publicStopName: "Oakville GO",
             latitude: 43.4499, longitude: -79.6789, locationCode: "OA"),
        Stop(stopCode: "AL", stopName: "Aldershot",       publicStopName: "Aldershot GO",
             latitude: 43.3280, longitude: -79.8608, locationCode: "AL"),
        Stop(stopCode: "BR", stopName: "Brampton",        publicStopName: "Brampton GO",
             latitude: 43.6834, longitude: -79.7651, locationCode: "BR"),
        Stop(stopCode: "MS", stopName: "Mississauga",     publicStopName: "Mississauga GO",
             latitude: 43.5968, longitude: -79.6394, locationCode: "MS"),
        Stop(stopCode: "MA", stopName: "Malton",          publicStopName: "Malton GO",
             latitude: 43.7234, longitude: -79.6475, locationCode: "MA"),
    ]
}
