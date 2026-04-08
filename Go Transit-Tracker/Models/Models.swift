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
    let metadata: UnionDeparturesMetadata?
    let allDepartures: UnionAllDepartures?

    enum CodingKeys: String, CodingKey {
        case metadata = "Metadata"
        case allDepartures = "AllDepartures"
    }
}

struct UnionDeparturesMetadata: Codable {
    let timeStamp: String?
    let errorCode: String?
    let errorMessage: String?

    enum CodingKeys: String, CodingKey {
        case timeStamp = "TimeStamp"
        case errorCode = "ErrorCode"
        case errorMessage = "ErrorMessage"
    }
}

struct UnionAllDepartures: Codable {
    let trip: [UnionDepartureTrip]?

    enum CodingKeys: String, CodingKey {
        case trip = "Trip"
    }
}

struct UnionDepartureTrip: Codable, Identifiable {
    let id = UUID()
    let info: String?
    let tripNumber: String?
    let platform: String?
    let service: String?
    let serviceType: String?
    let time: String?
    let stops: [UnionDepartureStop]?

    enum CodingKeys: String, CodingKey {
        case info = "Info"
        case tripNumber = "TripNumber"
        case platform = "Platform"
        case service = "Service"
        case serviceType = "ServiceType"
        case time = "Time"
        case stops = "Stops"
    }

    var destinationName: String? {
        stops?.last?.name
    }

    var mode: UnionDepartureMode {
        serviceType?.uppercased() == "B" ? .bus : .train
    }

    var lineCode: String? {
        GOLine.all.first(where: { line in
            line.name.caseInsensitiveCompare(service ?? "") == .orderedSame
        })?.code
    }

    var departureStatus: DepartureStatus {
        let normalized = (info ?? "").lowercased()
        if normalized.contains("cancel") { return .cancelled }
        if normalized.contains("delay") || normalized.contains("late") { return .delayed }
        if normalized.contains("board") { return .boarding }
        return .scheduled
    }
}

struct UnionDepartureStop: Codable, Identifiable {
    let id = UUID()
    let name: String?
    let code: String?

    enum CodingKeys: String, CodingKey {
        case name = "Name"
        case code = "Code"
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

    var unionMode: UnionDepartureMode {
        if GOLine.find(code: lineCode)?.code != nil {
            return .train
        }
        return .bus
    }
}

enum UnionDepartureMode {
    case train
    case bus
}

enum DepartureStatus {
    case onTime, delayed, cancelled, boarding, departed, scheduled

    var color: Color {
        switch self {
        case .onTime:   return Color(hex: "#00853F")
        case .delayed:  return Color.orange
        case .cancelled:return Color.red
        case .boarding: return Color(hex: "#00853F")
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

struct ActiveBusesResponse: Codable {
    let serviceataGlance: BusServiceAtGlance?

    enum CodingKeys: String, CodingKey {
        case serviceataGlance = "ServiceataGlance"
    }
}

struct BusServiceAtGlance: Codable {
    let buses: [ActiveBus]?

    enum CodingKeys: String, CodingKey {
        case buses = "Buses"
    }
}

struct ActiveBus: Codable, Identifiable {
    let id = UUID()
    let tripNumber: String?
    let lineCode: String?
    let lineName: String?
    let status: String?
    let currentStop: String?
    let nextStop: String?
    let originCode: String?
    let destinationCode: String?

    enum CodingKeys: String, CodingKey {
        case tripNumber = "TripNumber"
        case lineCode = "LineCode"
        case lineName = "LineName"
        case status = "Status"
        case currentStop = "CurrentStop"
        case nextStop = "NextStop"
        case originCode = "OriginCode"
        case destinationCode = "DestinationCode"
    }
}

// MARK: - Flexible JSON
indirect enum JSONValue: Codable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value):
            try container.encode(value)
        case .number(let value):
            try container.encode(value)
        case .bool(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .null:
            try container.encodeNil()
        }
    }
}

extension JSONValue {
    var stringValue: String? {
        switch self {
        case .string(let value):
            return value
        case .number(let value):
            if value.rounded() == value {
                return String(Int(value))
            }
            return String(value)
        case .bool(let value):
            return value ? "true" : "false"
        default:
            return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .number(let value):
            return value
        case .string(let value):
            let cleaned = value
                .replacingOccurrences(of: "$", with: "")
                .replacingOccurrences(of: ",", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(cleaned)
        default:
            return nil
        }
    }

    var objectValue: [String: JSONValue]? {
        guard case .object(let value) = self else { return nil }
        return value
    }

    var arrayValue: [JSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }

    func child(forKey key: String) -> JSONValue? {
        objectValue?.first(where: { Self.normalizedKey($0.key) == Self.normalizedKey(key) })?.value
    }

    func string(forKeys keys: [String]) -> String? {
        for key in keys {
            if let value = child(forKey: key)?.stringValue, !value.isEmpty {
                return value
            }
        }
        return nil
    }

    func objectsRecursively() -> [[String: JSONValue]] {
        switch self {
        case .object(let object):
            return [object] + object.values.flatMap { $0.objectsRecursively() }
        case .array(let array):
            return array.flatMap { $0.objectsRecursively() }
        default:
            return []
        }
    }

    func descendants(forMatchingKey predicate: (String) -> Bool) -> [JSONValue] {
        switch self {
        case .object(let object):
            let directMatches = object.compactMap { key, value in
                predicate(key) ? value : nil
            }
            let nestedMatches = object.values.flatMap { $0.descendants(forMatchingKey: predicate) }
            return directMatches + nestedMatches
        case .array(let array):
            return array.flatMap { $0.descendants(forMatchingKey: predicate) }
        default:
            return []
        }
    }

    static func normalizedKey(_ key: String) -> String {
        key.lowercased().replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
    }
}

// MARK: - Additional API Responses
struct StopDestinationsResponse: Codable {
    let payload: JSONValue

    init(from decoder: Decoder) throws {
        payload = try JSONValue(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        try payload.encode(to: encoder)
    }

    var destinations: [StopDestination] {
        StopDestination.extract(from: payload)
    }
}

struct StopDestination: Codable, Identifiable, Hashable {
    let id: String
    let code: String?
    let name: String
    let time: String?
    let lineCode: String?

    static func extract(from payload: JSONValue) -> [StopDestination] {
        let objects = payload.objectsRecursively()
        var seen = Set<String>()

        return objects.compactMap { object in
            let value = JSONValue.object(object)
            let name = value.string(forKeys: ["DestinationName", "Destination", "Name", "Display", "PublicStopName"])
            guard let name, !name.isEmpty else { return nil }

            let code = value.string(forKeys: ["DestinationCode", "Code", "StopCode"])
            let time = value.string(forKeys: ["Time", "DepartureTime", "ScheduledTime"])
            let lineCode = value.string(forKeys: ["LineCode", "Line"])
            let id = [code ?? "-", name, time ?? "-", lineCode ?? "-"].joined(separator: "|")
            guard seen.insert(id).inserted else { return nil }

            return StopDestination(id: id, code: code, name: name, time: time, lineCode: lineCode)
        }
    }
}

struct ServiceExceptionsResponse: Codable {
    let payload: JSONValue

    init(from decoder: Decoder) throws {
        payload = try JSONValue(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        try payload.encode(to: encoder)
    }

    var exceptions: [ServiceException] {
        ServiceException.extract(from: payload)
    }
}

struct ServiceException: Codable, Identifiable, Hashable {
    let id: String
    let tripNumber: String?
    let lineCode: String?
    let stopCode: String?
    let status: String?
    let description: String?

    static func extract(from payload: JSONValue) -> [ServiceException] {
        let objects = payload.objectsRecursively()
        var seen = Set<String>()

        return objects.compactMap { object in
            let value = JSONValue.object(object)
            let tripNumber = value.string(forKeys: ["TripNumber", "Number"])
            let lineCode = value.string(forKeys: ["LineCode", "Line", "Code"])
            let stopCode = value.string(forKeys: ["StopCode", "Code", "LocationCode"])
            let status = value.string(forKeys: ["Status", "Type"])
            let description = value.string(forKeys: ["Description", "Message", "Reason"])

            guard tripNumber != nil || lineCode != nil || stopCode != nil || description != nil else { return nil }
            let id = [tripNumber ?? "-", lineCode ?? "-", stopCode ?? "-", status ?? "-", description ?? "-"].joined(separator: "|")
            guard seen.insert(id).inserted else { return nil }

            return ServiceException(id: id, tripNumber: tripNumber, lineCode: lineCode, stopCode: stopCode, status: status, description: description)
        }
    }
}

struct ScheduleLineResponse: Codable {
    let payload: JSONValue

    init(from decoder: Decoder) throws {
        payload = try JSONValue(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        try payload.encode(to: encoder)
    }

    var summaries: [ScheduleLineSummary] {
        ScheduleLineSummary.extract(from: payload)
    }
}

struct ScheduleLineListResponse: Codable {
    let payload: JSONValue

    init(from decoder: Decoder) throws {
        payload = try JSONValue(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        try payload.encode(to: encoder)
    }

    var summaries: [ScheduleLineSummary] {
        ScheduleLineSummary.extract(from: payload)
    }
}

struct ScheduleLineSummary: Codable, Identifiable, Hashable {
    let id: String
    let code: String?
    let name: String?
    let direction: String?
    let tripNumber: String?
    let startTime: String?
    let endTime: String?

    static func extract(from payload: JSONValue) -> [ScheduleLineSummary] {
        let objects = payload.objectsRecursively()
        var seen = Set<String>()

        return objects.compactMap { object in
            let value = JSONValue.object(object)
            let code = value.string(forKeys: ["LineCode", "Code", "Line"])
            let name = value.string(forKeys: ["LineName", "Display", "Name"])
            let direction = value.string(forKeys: ["Direction", "LineDirection"])
            let tripNumber = value.string(forKeys: ["TripNumber", "Number"])
            let startTime = value.string(forKeys: ["StartTime", "ScheduledDepartureTime", "Time"])
            let endTime = value.string(forKeys: ["EndTime", "ScheduledArrivalTime"])

            guard code != nil || name != nil || tripNumber != nil else { return nil }
            let id = [code ?? "-", name ?? "-", direction ?? "-", tripNumber ?? "-", startTime ?? "-"].joined(separator: "|")
            guard seen.insert(id).inserted else { return nil }

            return ScheduleLineSummary(
                id: id,
                code: code,
                name: name,
                direction: direction,
                tripNumber: tripNumber,
                startTime: startTime,
                endTime: endTime
            )
        }
    }
}

struct FaresResponse: Codable {
    let payload: JSONValue

    init(from decoder: Decoder) throws {
        payload = try JSONValue(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        try payload.encode(to: encoder)
    }

    var fares: [FareQuote] {
        FareQuote.extract(from: payload)
    }

    var primaryFare: FareQuote? {
        fares.sorted { lhs, rhs in
            FareQuote.prioritySort(lhs: lhs, rhs: rhs)
        }.first
    }
}

struct FareQuote: Codable, Identifiable, Hashable {
    let id: String
    let label: String
    let amount: Double?
    let amountText: String?
    let detail: String?

    var formattedAmount: String? {
        if let amount {
            let formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.currencyCode = "CAD"
            formatter.locale = Locale(identifier: "en_CA")
            return formatter.string(from: NSNumber(value: amount))
        }

        guard let amountText else { return nil }
        if amountText.contains("$") {
            return amountText
        }
        return amountText.isEmpty ? nil : "$\(amountText)"
    }

    var displaySummary: String {
        if let formattedAmount {
            return "\(label) \(formattedAmount)"
        }
        return label
    }

    nonisolated fileprivate static func prioritySort(lhs: FareQuote, rhs: FareQuote) -> Bool {
        func score(_ quote: FareQuote) -> Int {
            let normalized = quote.label.lowercased()
            if normalized.contains("adult") { return 0 }
            if normalized.contains("presto") { return 1 }
            if normalized.contains("cash") { return 2 }
            return 3
        }

        let leftScore = score(lhs)
        let rightScore = score(rhs)
        if leftScore != rightScore { return leftScore < rightScore }
        return lhs.label < rhs.label
    }

    static func extract(from payload: JSONValue) -> [FareQuote] {
        let objects = payload.objectsRecursively()
        var quotes: [FareQuote] = []
        var seen = Set<String>()

        func appendQuote(label: String, amountValue: JSONValue, detail: String?) {
            let amount = amountValue.doubleValue
            let amountText = amountValue.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard amount != nil || (amountText?.isEmpty == false) else { return }

            let quote = FareQuote(
                id: [label, amountText ?? "-", detail ?? "-"].joined(separator: "|"),
                label: label,
                amount: amount,
                amountText: amountText,
                detail: detail
            )
            guard seen.insert(quote.id).inserted else { return }
            quotes.append(quote)
        }

        for object in objects {
            let value = JSONValue.object(object)
            let label = value.string(forKeys: ["FareType", "PassengerType", "Category", "Label", "Name", "Description", "Title", "Type"])
            let detail = value.string(forKeys: ["Detail", "Description", "Product", "Media"])

            for key in ["Fare", "Amount", "Price", "Value", "AdultFare", "CashFare", "PrestoFare"] {
                if let amountValue = value.child(forKey: key) {
                    appendQuote(label: label ?? key.replacingOccurrences(of: "Fare", with: "").ifEmpty("Fare"), amountValue: amountValue, detail: detail)
                }
            }

            for (key, nestedValue) in object {
                let normalized = JSONValue.normalizedKey(key)
                if normalized.contains("fare") || normalized.contains("price") || normalized.contains("amount") {
                    appendQuote(label: label ?? key.replacingOccurrences(of: "Fare", with: "").ifEmpty("Fare"), amountValue: nestedValue, detail: detail)
                } else if ["adult", "senior", "student", "child", "presto", "cash"].contains(normalized),
                          nestedValue.doubleValue != nil || nestedValue.stringValue != nil {
                    appendQuote(label: key.capitalized, amountValue: nestedValue, detail: detail)
                }
            }
        }

        return quotes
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

    func ifEmpty(_ fallback: String) -> String {
        isEmpty ? fallback : self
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
