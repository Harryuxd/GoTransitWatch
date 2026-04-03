import Foundation
import SwiftUI

// MARK: - API Configuration
struct APIConfig {
    // Direct Metrolinx Open Data API - key appended to each endpoint path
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
        estimatedDepartureTime ?? scheduledDepartureTime ?? "N/A"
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

    var label: String {
        switch self {
        case .onTime:   return "On Time"
        case .delayed:  return "Delayed"
        case .cancelled:return "Cancelled"
        case .boarding: return "Boarding"
        case .departed: return "Departed"
        case .scheduled:return "Scheduled"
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
    let lineCode: String?
    let lineName: String?
    let trips:    [TripService]?

    enum CodingKeys: String, CodingKey {
        case lineCode = "LineCode"
        case lineName = "LineName"
        case trips    = "Trips"
    }
}

struct TripService: Codable, Identifiable {
    let id = UUID()
    let tripNumber:    String?
    let scheduledTime: String?
    let estimatedTime: String?
    let status:        String?
    let destinationCode: String?
    let destinationName: String?
    let platform:      String?

    enum CodingKeys: String, CodingKey {
        case tripNumber     = "TripNumber"
        case scheduledTime  = "ScheduledTime"
        case estimatedTime  = "EstimatedTime"
        case status         = "Status"
        case destinationCode = "DestinationCode"
        case destinationName = "DestinationName"
        case platform       = "Platform"
    }

    var displayTime: String { estimatedTime ?? scheduledTime ?? "N/A" }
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
        GOLine(code: "LW", name: "Lakeshore West",  color: "#00853F", shortName: "LW"),
        GOLine(code: "LE", name: "Lakeshore East",  color: "#00853F", shortName: "LE"),
        GOLine(code: "KI", name: "Kitchener",        color: "#DA291C", shortName: "KI"),
        GOLine(code: "BR", name: "Barrie",           color: "#003DA5", shortName: "BR"),
        GOLine(code: "RH", name: "Richmond Hill",    color: "#7B2C8B", shortName: "RH"),
        GOLine(code: "ST", name: "Stouffville",      color: "#F5A623", shortName: "ST"),
        GOLine(code: "MI", name: "Milton",           color: "#E91E8C", shortName: "MI"),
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
