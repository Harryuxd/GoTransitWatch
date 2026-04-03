import Foundation
import Combine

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

    private let baseURL: String
    private let apiKey:  String

    init(baseURL: String = APIConfig.baseURL, apiKey: String = APIConfig.apiKey) {
        self.baseURL = baseURL
        self.apiKey  = apiKey
    }

    // MARK: - Generic Fetch
    // Metrolinx API format: GET /OpenDataAPI/api/V1/<path>/<apiKey>
    private func fetch<T: Decodable>(_ path: String) async throws -> T {
        let urlString = "\(baseURL)\(path)/\(apiKey)"
        guard let url = URL(string: urlString) else {
            throw APIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let http = response as? HTTPURLResponse else {
                throw APIError.noData
            }
            guard (200...299).contains(http.statusCode) else {
                throw APIError.serverError(http.statusCode)
            }

            let decoder = JSONDecoder()
            return try decoder.decode(T.self, from: data)
        } catch let error as APIError {
            throw error
        } catch let error as DecodingError {
            throw APIError.decodingError(error)
        } catch {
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

    /// GET /Stop/NextService/{StopCode}
    /// Displays predictions for all lines that feed a certain bus or train stop
    func getNextService(stopCode: String) async throws -> NextServiceResponse {
        try await fetch("/Stop/NextService/\(stopCode)")
    }

    /// GET /Stop/Destinations/{StopCode}/{FromTime}/{ToTime}
    /// Displays destinations of a stop (time format: HHmm e.g. "0800")
    func getStopDestinations(stopCode: String, from: String, to: String) async throws -> Data {
        let url = URL(string: "\(baseURL)/Stop/Destinations/\(stopCode)/\(from)/\(to)/\(apiKey)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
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
    func getExceptions(mode: String = "All") async throws -> Data {
        let url = URL(string: "\(baseURL)/ServiceUpdate/Exceptions/\(mode)/\(apiKey)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
    }

    // MARK: - Schedule
    /// GET /Schedule/Line/{Date}/{LineCode}/{LineDirection}
    /// e.g. date = "20260402", lineCode = "LW", direction = "Inbound"
    func getScheduleByLine(date: String, lineCode: String, direction: String) async throws -> Data {
        let url = URL(string: "\(baseURL)/Schedule/Line/\(date)/\(lineCode)/\(direction)/\(apiKey)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
    }

    /// GET /Schedule/Line/All/{Date}
    /// Displays the lines in effect for the date provided
    func getAllLinesForDate(date: String) async throws -> Data {
        let url = URL(string: "\(baseURL)/Schedule/Line/All/\(date)/\(apiKey)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
    }

    /// GET /Schedule/Trip/{Date}/{TripNumber}
    /// Displays trip stops in effect for the given trip number and date
    func getTripSchedule(date: String, tripNumber: String) async throws -> Data {
        let url = URL(string: "\(baseURL)/Schedule/Trip/\(date)/\(tripNumber)/\(apiKey)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
    }

    /// GET /Schedule/Journey/{Date}/{FromStopCode}/{ToStopCode}/{StartTime}/{MaxJourney}
    /// Displays a journey's lines, trips, stops and transfers. MaxJourney 1–5.
    func getJourney(date: String, fromStop: String, toStop: String,
                    startTime: String, maxJourney: Int = 3) async throws -> Data {
        let url = URL(string: "\(baseURL)/Schedule/Journey/\(date)/\(fromStop)/\(toStop)/\(startTime)/\(maxJourney)/\(apiKey)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
    }

    // MARK: - Fares
    /// GET /Fares/{FromStopCode}/{ToStopCode}
    func getFares(from: String, to: String) async throws -> Data {
        let url = URL(string: "\(baseURL)/Fares/\(from)/\(to)/\(apiKey)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
    }

    /// GET /Fares/{FromStopCode}/{ToStopCode}/{OperationalDay}
    func getFares(from: String, to: String, operationalDay: String) async throws -> Data {
        let url = URL(string: "\(baseURL)/Fares/\(from)/\(to)/\(operationalDay)/\(apiKey)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
    }

    // MARK: - Service at a Glance
    /// GET /ServiceataGlance/Trains/All
    func getActiveTrains() async throws -> ActiveTrainsResponse {
        try await fetch("/ServiceataGlance/Trains/All")
    }

    /// GET /ServiceataGlance/Buses/All
    func getActiveBuses() async throws -> Data {
        let url = URL(string: "\(baseURL)/ServiceataGlance/Buses/All/\(apiKey)")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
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
                  direction: "North", destinationCode: "LI", destinationName: "Lincolnville"),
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
        Stop(stopCode: "PC", stopName: "Port Credit",     publicStopName: "Port Credit GO",
             latitude: 43.5520, longitude: -79.5833, locationCode: "PC"),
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
