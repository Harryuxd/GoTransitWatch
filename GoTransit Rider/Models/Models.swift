import Foundation
import SwiftUI

// MARK: - API Configuration
struct APIConfig {
    // Direct Metrolinx Open Data API - key is appended as a query parameter (?key=...)
    static let baseURL = "https://api.openmetrolinx.com/OpenDataAPI/api/V1"
    static let apiKey  = "30027226"
}

// MARK: - Union Departures
struct UnionDeparturesResponse: Codable {
    let metrolinxAPIResult: MetrolinxResult?
    let nextService: [Departure]?

    enum CodingKeys: String, CodingKey {
        case metrolinxAPIResult = "MetrolinxAPIResult"
        case nextService        = "NextService"
    }
}

struct MetrolinxResult: Codable {
    let status: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case status  = "Status"
        case message = "Message"
    }
}

struct Departure: Codable, Identifiable {
    let id = UUID()
    let lineCode:               String?
    let lineName:               String?
    let tripNumber:             String?
    let scheduledDepartureTime: String?
    let estimatedDepartureTime: String?
    let actualDepartureTime:    String?
    let status:                 String?
    let platform:               String?
    let direction:              String?
    let destinationCode:        String?
    let destinationName:        String?

    enum CodingKeys: String, CodingKey {
        case lineCode               = "LineCode"
        case lineName               = "LineName"
        case tripNumber             = "TripNumber"
        case scheduledDepartureTime = "ScheduledDepartureTime"
        case estimatedDepartureTime = "EstimatedDepartureTime"
        case actualDepartureTime    = "ActualDepartureTime"
        case status                 = "Status"
        case platform               = "Platform"
        case direction              = "Direction"
        case destinationCode        = "DestinationCode"
        case destinationName        = "DestinationName"
    }

    var displayTime: String {
        (estimatedDepartureTime ?? scheduledDepartureTime ?? "N/A").to12Hour()
    }

    var departureStatus: DepartureStatus {
        switch status?.lowercased() {
        case "on time":  return .onTime
        case "delayed":  return .delayed
        case "cancelled":return .cancelled
        case "boarding": return .boarding
        case "departed": return .departed
        default:         return .scheduled
        }
    }
}

enum DepartureStatus {
    case onTime, delayed, cancelled, boarding, departed, scheduled

    var color: Color {
        switch self {
        case .onTime:   return Color("GOGreen")
        case .delayed:  return Color.orange
        case .cancelled:return Color.red
        case .boarding: return Color("GOGreen")
        case .departed: return Color.gray
        case .scheduled:return Color.blue
        }
    }

    var icon: String {
        switch self {
        case .onTime, .scheduled: return "checkmark.circle.fill"
        case .delayed: return "clock.badge.exclamationmark.fill"
        case .cancelled: return "xmark.circle.fill"
        case .boarding: return "figure.walk.circle.fill"
        case .departed: return "arrowshape.forward.circle.fill"
        }
    }

    var label: String {
        switch self {
        case .onTime:   return "On Time"
        case .delayed:  return "Delayed"
        case .cancelled:return "Cancelled"
        case .boarding: return "Boarding"
        case .departed: return "Departed"
        case .scheduled:return "On Time"
        }
    }

    init(fromString s: String?) {
        switch s?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "s", "on time", "on-time", "ontime", "scheduled":
            self = .onTime
        case "m", "d", "delayed", "late":
            self = .delayed
        case "c", "cancelled", "canceled":
            self = .cancelled
        case "b", "boarding":
            self = .boarding
        case "x", "departed":
            self = .departed
        default:
            self = .scheduled
        }
    }
}

// MARK: - Stop
struct StopListResponse: Codable {
    let stops: [Stop]?

    enum CodingKeys: String, CodingKey {
        case stops = "Stops"
    }
}

struct Stop: Codable, Identifiable, Hashable {
    let id = UUID()
    let stopCode:       String?
    let stopName:       String?
    let publicStopName: String?
    let latitude:       Double?
    let longitude:      Double?
    let locationCode:   String?

    enum CodingKeys: String, CodingKey {
        case stopCode       = "StopCode"
        case stopName       = "StopName"
        case publicStopName = "PublicStopName"
        case latitude       = "Latitude"
        case longitude      = "Longitude"
        case locationCode   = "LocationCode"
    }

    var displayName: String { publicStopName ?? stopName ?? stopCode ?? "Unknown Stop" }

    static func == (lhs: Stop, rhs: Stop) -> Bool { lhs.stopCode == rhs.stopCode }
    func hash(into hasher: inout Hasher) { hasher.combine(stopCode) }
}

// MARK: - Next Service at Stop
struct NextServiceResponse: Codable {
    let nextService: NextServiceData?

    enum CodingKeys: String, CodingKey {
        case nextService = "NextService"
    }
}

struct NextServiceData: Codable {
    let stopCode: String?
    let lines: [LineService]?

    enum CodingKeys: String, CodingKey {
        case stopCode = "StopCode"
        case lines    = "Lines"
    }
}

struct LineService: Codable, Identifiable {
    let id = UUID()
    let stopCode: String?
    let lineCode: String?
    let lineName: String?
    let directionName: String?
    let scheduledDepartureTime: String?
    let computedDepartureTime: String?
    let scheduledPlatform: String?
    let actualPlatform: String?
    let tripNumber: String?
    let status: String?
    let trips:    [TripService]?

    enum CodingKeys: String, CodingKey {
        case stopCode = "StopCode"
        case lineCode = "LineCode"
        case lineName = "LineName"
        case directionName = "DirectionName"
        case scheduledDepartureTime = "ScheduledDepartureTime"
        case computedDepartureTime = "ComputedDepartureTime"
        case scheduledPlatform = "ScheduledPlatform"
        case actualPlatform = "ActualPlatform"
        case tripNumber = "TripNumber"
        case status = "Status"
        case trips    = "Trips"
    }

    var extractedTrips: [TripService] {
        if let trips, !trips.isEmpty { return trips }
        guard tripNumber != nil || scheduledDepartureTime != nil || computedDepartureTime != nil else { return [] }
        return [
            TripService(
                tripNumber: tripNumber,
                scheduledTime: nil,
                estimatedTime: nil,
                scheduledDepartureTime: scheduledDepartureTime,
                computedDepartureTime: computedDepartureTime,
                status: status,
                destinationCode: nil,
                destinationName: directionName,
                scheduledPlatform: scheduledPlatform,
                actualPlatform: actualPlatform,
                platform: nil
            )
        ]
    }
}

struct TripService: Codable, Identifiable {
    let id = UUID()
    let tripNumber:    String?
    let scheduledTime: String?
    let estimatedTime: String?
    let scheduledDepartureTime: String?
    let computedDepartureTime: String?
    let status:        String?
    let destinationCode: String?
    let destinationName: String?
    let scheduledPlatform: String?
    let actualPlatform: String?
    let platform:      String?

    enum CodingKeys: String, CodingKey {
        case tripNumber     = "TripNumber"
        case scheduledTime  = "ScheduledTime"
        case estimatedTime  = "EstimatedTime"
        case scheduledDepartureTime = "ScheduledDepartureTime"
        case computedDepartureTime = "ComputedDepartureTime"
        case status         = "Status"
        case destinationCode = "DestinationCode"
        case destinationName = "DestinationName"
        case scheduledPlatform = "ScheduledPlatform"
        case actualPlatform = "ActualPlatform"
        case platform       = "Platform"
    }

    var departureTimeRaw: String? {
        estimatedTime ?? computedDepartureTime ?? scheduledTime ?? scheduledDepartureTime
    }

    var resolvedPlatform: String? {
        let candidates = [actualPlatform, scheduledPlatform, platform]
        return candidates
            .compactMap { value -> String? in
                guard let value else { return nil }
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || trimmed == "-" { return nil }
                return trimmed
            }
            .first
    }

    var displayTime: String {
        guard let raw = departureTimeRaw else { return "N/A" }

        let fullFormatter = DateFormatter()
        fullFormatter.locale = Locale(identifier: "en_CA_POSIX")
        fullFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let date = fullFormatter.date(from: raw) {
            return date.formattedTransitTime(using: .twelveHour)
        }

        return raw.to12Hour()
    }
}

// MARK: - Service Alerts
struct AlertsResponse: Codable {
    let serviceAlerts: [ServiceAlert]?

    enum CodingKeys: String, CodingKey {
        case serviceAlerts = "ServiceAlerts"
    }
}

struct ServiceAlert: Codable, Identifiable {
    let id = UUID()
    let alertTitle:       String?
    let alertDescription: String?
    let affectedLines:    String?
    let startDate:        String?
    let endDate:          String?
    let alertType:        String?

    enum CodingKeys: String, CodingKey {
        case alertTitle       = "AlertTitle"
        case alertDescription = "AlertDescription"
        case affectedLines    = "AffectedLines"
        case startDate        = "StartDate"
        case endDate          = "EndDate"
        case alertType        = "AlertType"
    }

    var severity: AlertSeverity {
        switch alertType?.lowercased() {
        case "service":     return .service
        case "information": return .information
        default:            return .general
        }
    }
}

enum AlertSeverity {
    case service, information, general

    var iconName: String {
        switch self {
        case .service:     return "exclamationmark.triangle.fill"
        case .information: return "info.circle.fill"
        case .general:     return "bell.fill"
        }
    }

    var color: Color {
        switch self {
        case .service:     return .red
        case .information: return .blue
        case .general:     return .orange
        }
    }
}

// MARK: - GO Lines
struct GOLine {
    let code:      String
    let name:      String
    let color:     String
    let shortName: String

    static let all: [GOLine] = [
        GOLine(code: "LW", name: "Lakeshore West",  color: "#98002E", shortName: "LW"),
        GOLine(code: "LE", name: "Lakeshore East",  color: "#EE3124", shortName: "LE"),
        GOLine(code: "KI", name: "Kitchener",        color: "#008652", shortName: "KI"),
        GOLine(code: "BR", name: "Barrie",           color: "#003768", shortName: "BR"),
        GOLine(code: "RH", name: "Richmond Hill",    color: "#0097A9", shortName: "RH"),
        GOLine(code: "ST", name: "Stouffville",      color: "#7C4D25", shortName: "ST"),
        GOLine(code: "MI", name: "Milton",           color: "#F58220", shortName: "MI"),
    ]

    static func find(code: String?) -> GOLine? {
        all.first { $0.code == code }
    }
}

// MARK: - Active Trains
struct ActiveTrainsResponse: Codable {
    let serviceataGlance: ServiceAtGlance?

    enum CodingKeys: String, CodingKey {
        case serviceataGlance = "ServiceataGlance"
    }
}

struct ServiceAtGlance: Codable {
    let trains: [ActiveTrain]?

    enum CodingKeys: String, CodingKey {
        case trains = "Trains"
    }
}

struct ActiveTrain: Codable, Identifiable {
    let id = UUID()
    let tripNumber:      String?
    let lineCode:        String?
    let lineName:        String?
    let status:          String?
    let currentStop:     String?
    let nextStop:        String?
    let originCode:      String?
    let destinationCode: String?

    enum CodingKeys: String, CodingKey {
        case tripNumber      = "TripNumber"
        case lineCode        = "LineCode"
        case lineName        = "LineName"
        case status          = "Status"
        case currentStop     = "CurrentStop"
        case nextStop        = "NextStop"
        case originCode      = "OriginCode"
        case destinationCode = "DestinationCode"
    }
}

// MARK: - Schedule Journey
struct ScheduleJourneyResponse: Codable {
    let schJourneys: [SchJourney]?

    enum CodingKeys: String, CodingKey {
        case schJourneys = "SchJourneys"
    }
}

struct SchJourney: Codable {
    let date: String?
    let time: String?
    let to: String?
    let from: String?
    let services: [JourneyService]?

    enum CodingKeys: String, CodingKey {
        case date = "Date"
        case time = "Time"
        case to = "To"
        case from = "From"
        case services = "Services"
    }
}

struct JourneyService: Codable {
    let colour: String?
    let type: String?
    let direction: String?
    let code: String?
    let startTime: String?
    let endTime: String?
    let duration: String?
    let accessible: String?
    let trips: JourneyTripsContainer?

    enum CodingKeys: String, CodingKey {
        case colour = "Colour"
        case type = "Type"
        case direction = "Direction"
        case code = "Code"
        case startTime = "StartTime"
        case endTime = "EndTime"
        case duration = "Duration"
        case accessible = "Accessible"
        case trips = "Trips"
    }
}

struct JourneyTripsContainer: Codable {
    let trip: [JourneyTrip]?

    enum CodingKeys: String, CodingKey {
        case trip = "Trip"
    }
}

struct JourneyTrip: Codable {
    let number: String?
    let display: String?
    let line: String?
    let direction: String?
    let lineVariant: String?
    let type: String?
    let stops: JourneyStopsContainer?

    enum CodingKeys: String, CodingKey {
        case number = "Number"
        case display = "Display"
        case line = "Line"
        case direction = "Direction"
        case lineVariant = "LineVariant"
        case type = "Type"
        case stops = "Stops"
    }
}

struct JourneyStopsContainer: Codable {
    let stop: [JourneyStop]?

    enum CodingKeys: String, CodingKey {
        case stop = "Stop"
    }
}

struct JourneyStop: Codable {
    let code: String?
    let stopName: String?
    let publicStopName: String?
    let order: Int?
    let time: String?
    let sortingTime: String?
    let isMajor: Bool?

    enum CodingKeys: String, CodingKey {
        case code = "Code"
        case stopName = "StopName"
        case publicStopName = "PublicStopName"
        case order = "Order"
        case time = "Time"
        case sortingTime = "sortingTime"
        case isMajor = "IsMajor"
    }
}

// MARK: - Color extension
extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:(a, r, g, b) = (1, 1, 1, 0)
        }
        self.init(.sRGB, red: Double(r)/255, green: Double(g)/255,
                  blue: Double(b)/255, opacity: Double(a)/255)
    }
}

// MARK: - Time Formatting
extension String {
    func to12Hour() -> String {
        formattedTransitTime(using: .twelveHour)
    }

    func transitDate() -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        // Try HH:mm first
        formatter.dateFormat = "HH:mm"
        if let date = formatter.date(from: self) {
            return date
        }
        // Try HH:mm:ss
        formatter.dateFormat = "HH:mm:ss"
        if let date = formatter.date(from: self) {
            return date
        }
        return nil
    }

    func formattedTransitTime(using format: AppSettings.TimeFormat) -> String {
        guard let date = transitDate() else { return self }
        return date.formattedTransitTime(using: format)
    }

    /// Returns the string truncated to `limit` characters, appending "…" if needed.
    func truncated(to limit: Int) -> String {
        guard self.count > limit else { return self }
        return String(self.prefix(limit)) + "…"
    }
}

extension Date {
    func formattedTransitTime(using format: AppSettings.TimeFormat) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = format.dateFormat
        return formatter.string(from: self)
    }
}
