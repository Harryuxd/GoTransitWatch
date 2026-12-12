import Foundation
import SwiftUI
import os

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
    case onTime, early, delayed, cancelled, boarding, departed, scheduled, trackingUnavailable

    /// Light orange for delays (Maps-style traffic), red for cancelled.
    var clockTimeColor: Color {
        switch self {
        case .delayed: return Color("StatusWarning")
        case .cancelled: return Color("StatusCancelled")
        case .trackingUnavailable: return Color.white.opacity(0.65)
        default: return Color.white.opacity(0.82)
        }
    }

    var color: Color {
        switch self {
        case .onTime, .early: return Color("TransitGreen")
        case .delayed:  return Color.orange
        case .cancelled:return Color.red
        case .boarding: return Color("TransitGreen")
        case .departed: return Color.gray
        case .scheduled:return Color.blue
        case .trackingUnavailable: return Color.gray
        }
    }

    var icon: String {
        switch self {
        case .onTime, .early, .scheduled: return "checkmark.circle.fill"
        case .delayed: return "clock.badge.exclamationmark.fill"
        case .cancelled: return "xmark.circle.fill"
        case .boarding: return "figure.walk.circle.fill"
        case .departed: return "arrowshape.forward.circle.fill"
        case .trackingUnavailable: return "antenna.radiowaves.left.and.right.slash"
        }
    }

    var label: String {
        switch self {
        case .onTime:   return String(localized: "On Time", comment: "Departure status: train is running on schedule")
        case .early:    return String(localized: "Early", comment: "Departure status: train is ahead of schedule")
        case .delayed:  return String(localized: "Delayed", comment: "Departure status: train is behind schedule")
        case .cancelled:return String(localized: "Cancelled", comment: "Departure status: trip is cancelled")
        case .boarding: return String(localized: "Boarding", comment: "Departure status: train is boarding now")
        case .departed: return String(localized: "Departed", comment: "Departure status: train has already left")
        case .scheduled:return String(localized: "On Time", comment: "Departure status: train is running on schedule")
        case .trackingUnavailable: return String(localized: "Live tracking unavailable", comment: "Departure status: real-time tracking data is not available")
        }
    }

    /// Plain status under a clock time — e.g. "Delayed · +5 min", "Early 1 min", "Scheduled".
    func statusUnderTimeLabel(detail: String?) -> String {
        if self == .trackingUnavailable {
            return String(localized: "Scheduled", comment: "Departure status shown under a clock time when live tracking is unavailable")
        }
        let base = label
        guard self == .delayed || self == .early,
              let detail = detail?.trimmingCharacters(in: .whitespacesAndNewlines),
              !detail.isEmpty else {
            return base
        }
        // Early: "Early 1 min" — no middle dot, no minus (magnitude only).
        if self == .early {
            let digits = detail.filter(\.isNumber)
            if let minutes = Int(digits), minutes > 0 {
                return String(localized: "Early \(minutes) min", comment: "Departure status with early amount, e.g. 'Early 1 min'")
            }
            return String(localized: "Early", comment: "Departure status: train is ahead of schedule")
        }
        return "\(base) · \(detail)"
    }

    init(fromString s: String?) {
        let raw = s?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        switch raw {
        case "s", "on time", "on-time", "ontime", "scheduled":
            self = .onTime
        case "e", "early":
            self = .early
        // Metrolinx NextService: "D" = Delayed. Do NOT map "M" here —
        // "M" means Modified (a live time was applied), which is often still on time.
        case "d", "delayed", "late":
            self = .delayed
        case "m", "modified":
            self = .onTime
        case "c", "cancelled", "canceled":
            self = .cancelled
        case "b", "boarding":
            self = .boarding
        case "x", "departed":
            self = .departed
        case "live tracking unavailable", "tracking unavailable", "unavailable":
            self = .trackingUnavailable
        default:
            if raw.contains("unavailable") {
                self = .trackingUnavailable
            } else if raw.contains("early") {
                self = .early
            } else if raw.contains("delay") || raw.contains("late") {
                self = .delayed
            } else {
                self = .scheduled
            }
        }
    }
}

// MARK: - Stop
struct StopListResponse: Decodable {
    let stops: [Stop]?

    enum CodingKeys: String, CodingKey {
        case stops = "Stops"
        case stations = "Stations"
    }

    enum StationCodingKeys: String, CodingKey {
        case station = "Station"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let stops = try container.decodeIfPresent([Stop].self, forKey: .stops) {
            self.stops = stops
            return
        }

        if container.contains(.stations),
           let stationsContainer = try? container.nestedContainer(keyedBy: StationCodingKeys.self, forKey: .stations) {
            self.stops = try stationsContainer.decodeIfPresent([Stop].self, forKey: .station)
        } else {
            self.stops = nil
        }
    }
}

struct Stop: Codable, Identifiable, Hashable {
    let id = UUID()
    let stopCode:       String?
    let stopName:       String?
    let publicStopName: String?
    let locationName:   String?
    let locationType:   String?
    let publicStopId:   String?
    let latitude:       Double?
    let longitude:      Double?
    let locationCode:   String?

    enum CodingKeys: String, CodingKey {
        case stopCode       = "StopCode"
        case stopName       = "StopName"
        case publicStopName = "PublicStopName"
        case locationName   = "LocationName"
        case locationType   = "LocationType"
        case publicStopId   = "PublicStopId"
        case latitude       = "Latitude"
        case longitude      = "Longitude"
        case locationCode   = "LocationCode"
    }

    init(
        stopCode: String?,
        stopName: String?,
        publicStopName: String?,
        locationName: String? = nil,
        locationType: String? = nil,
        publicStopId: String? = nil,
        latitude: Double?,
        longitude: Double?,
        locationCode: String?
    ) {
        self.stopCode = stopCode
        self.stopName = stopName
        self.publicStopName = publicStopName
        self.locationName = locationName
        self.locationType = locationType
        self.publicStopId = publicStopId
        self.latitude = latitude
        self.longitude = longitude
        self.locationCode = locationCode
    }

    var serviceCode: String? { stopCode ?? locationCode ?? publicStopId }
    var displayName: String { publicStopName ?? stopName ?? locationName ?? serviceCode ?? "Unknown Stop" }

    static func == (lhs: Stop, rhs: Stop) -> Bool { lhs.serviceCode == rhs.serviceCode }
    func hash(into hasher: inout Hasher) { hasher.combine(serviceCode) }
}

// MARK: - Stop Details
struct StopDetailsResponse: Codable {
    let stop: StopDetails?

    enum CodingKeys: String, CodingKey {
        case stop = "Stop"
    }
}

/// Metrolinx `/Stop/Details/{code}` — lat/long often arrive as strings.
struct StopDetails: Codable {
    let code: String?
    let stopName: String?
    let latitude: String?
    let longitude: String?
    let isTrain: Bool?
    let isBus: Bool?

    enum CodingKeys: String, CodingKey {
        case code = "Code"
        case stopName = "StopName"
        case latitude = "Latitude"
        case longitude = "Longitude"
        case isTrain = "IsTrain"
        case isBus = "IsBus"
    }

    var latitudeValue: Double? { Double(latitude ?? "") }
    var longitudeValue: Double? { Double(longitude ?? "") }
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

    nonisolated var extractedTrips: [TripService] {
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

    nonisolated var departureTimeRaw: String? {
        estimatedTime ?? computedDepartureTime ?? scheduledTime ?? scheduledDepartureTime
    }

    /// Parsed departure date from the raw Metrolinx timestamp (yyyy-MM-dd HH:mm:ss), if present.
    nonisolated var departureDate: Date? {
        guard let raw = departureTimeRaw else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: raw)
    }

    /// Prefer live/actual platform; when it differs from scheduled, keep both so UI can show the change.
    nonisolated var resolvedPlatform: String? {
        let actual = Self.normalizedPlatform(actualPlatform)
        let scheduled = Self.normalizedPlatform(scheduledPlatform) ?? Self.normalizedPlatform(platform)
        if let actual, let scheduled, actual != scheduled {
            return "\(actual) · was \(scheduled)"
        }
        if let actual { return actual }
        if Self.normalizedPlatform(scheduledPlatform) != nil, let scheduled {
            return "\(scheduled) · Scheduled"
        }
        return scheduled
    }

    /// True platform token — rejects Metrolinx HHmm times (e.g. `0910`) mis-filed as platforms.
    nonisolated static func normalizedPlatform(_ value: String?) -> String? {
        guard let value else { return nil }
        var trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "-" { return nil }
        if trimmed.lowercased().hasPrefix("zone ") {
            let zone = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !zone.isEmpty, zone != "--", zone != "—",
                  zone.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
            return "Zone \(zone)"
        }

        for prefix in [
            "Gate ", "Gate:", "Bay ", "Bay:",
            "Scheduled platform:",
            "Scheduled platform ",
            "Predicted platform:",
            "Predicted platform ",
            "Platform:",
            "Platform ",
            "Plat ",
            "Track ",
        ] {
            if trimmed.lowercased().hasPrefix(prefix.lowercased()) {
                trimmed = String(trimmed.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // If a dual label leaked in, keep the live/current side only here.
        if let wasRange = trimmed.lowercased().range(of: " · was ") {
            trimmed = String(trimmed[..<wasRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Format dual platforms cleanly: "7 & 8" or "7&8" -> "7/8"
        if trimmed.contains("&") {
            trimmed = trimmed.replacingOccurrences(of: " & ", with: "/")
                .replacingOccurrences(of: " / ", with: "/")
                .replacingOccurrences(of: "&", with: "/")
        }

        guard isPlausiblePlatform(trimmed) else { return nil }
        return trimmed
    }

    nonisolated private static func isPlausiblePlatform(_ token: String) -> Bool {
        if token.contains(":") { return false }

        // Four-digit HHmm departure times often land in ScheduledPlatform — not a platform.
        if token.count == 4, token.allSatisfy(\.isNumber),
           let hours = Int(token.prefix(2)),
           let minutes = Int(token.suffix(2)),
           (0...23).contains(hours), (0...59).contains(minutes) {
            return false
        }

        // Allow marked tokens like "2 · Scheduled" or "2 · Likely"
        if PlatformCertainty(token: token) != .confirmed {
            let base = PlatformCertainty.stripMarkers(token).trimmingCharacters(in: .whitespaces)
            return base != token && isPlausiblePlatform(base)
        }

        // Real platforms are short: digits, optional letters, or dual `5&6` style.
        if token.count > 8 { return false }
        // Lone letters like "S" are noise from mangled " · was S" tails — not platforms.
        if token.count == 1, token.first?.isLetter == true { return false }
        return token.contains(where: \.isNumber)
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
    let metadata: UnionDeparturesMetadata?
    let messages: AlertMessages?

    var serviceAlerts: [ServiceAlert]? {
        messages?.message
    }

    enum CodingKeys: String, CodingKey {
        case metadata = "Metadata"
        case messages = "Messages"
    }
}

struct ServiceAlert: Codable, Identifiable, Hashable {
    let code:             String?
    let parentCode:       String?
    let status:           String?
    let postedDateTime:   String?
    let subjectEnglish:   String?
    let bodyEnglish:      String?
    let category:         String?
    let subCategory:      String?
    let lines:            [AlertLine]?
    let stops:            [AlertStop]?
    let trips:            [AlertTrip]?
    let alertTitle:       String?
    let alertDescription: String?
    let affectedLines:    String?
    let startDate:        String?
    let endDate:          String?
    let alertType:        String?

    var id: String {
        code ?? [alertTitle, alertDescription, startDate].compactMap { $0 }.joined(separator: "|")
    }

    enum CodingKeys: String, CodingKey {
        case code             = "Code"
        case parentCode       = "ParentCode"
        case status           = "Status"
        case postedDateTime   = "PostedDateTime"
        case subjectEnglish   = "SubjectEnglish"
        case bodyEnglish      = "BodyEnglish"
        case category         = "Category"
        case subCategory      = "SubCategory"
        case lines            = "Lines"
        case stops            = "Stops"
        case trips            = "Trips"
        case alertTitle       = "AlertTitle"
        case alertDescription = "AlertDescription"
        case affectedLines    = "AffectedLines"
        case startDate        = "StartDate"
        case endDate          = "EndDate"
        case alertType        = "AlertType"
    }

    init(
        code: String? = nil,
        parentCode: String? = nil,
        status: String? = nil,
        postedDateTime: String? = nil,
        subjectEnglish: String? = nil,
        bodyEnglish: String? = nil,
        category: String? = nil,
        subCategory: String? = nil,
        lines: [AlertLine]? = nil,
        stops: [AlertStop]? = nil,
        trips: [AlertTrip]? = nil,
        alertTitle: String? = nil,
        alertDescription: String? = nil,
        affectedLines: String? = nil,
        startDate: String? = nil,
        endDate: String? = nil,
        alertType: String? = nil
    ) {
        self.code = code
        self.parentCode = parentCode
        self.status = status
        self.postedDateTime = postedDateTime
        self.subjectEnglish = subjectEnglish
        self.bodyEnglish = bodyEnglish
        self.category = category
        self.subCategory = subCategory
        self.lines = lines
        self.stops = stops
        self.trips = trips
        self.alertTitle = alertTitle
        self.alertDescription = alertDescription
        self.affectedLines = affectedLines
        self.startDate = startDate
        self.endDate = endDate
        self.alertType = alertType
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try container.decodeIfPresent(String.self, forKey: .code)
        parentCode = try container.decodeIfPresent(String.self, forKey: .parentCode)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        postedDateTime = try container.decodeIfPresent(String.self, forKey: .postedDateTime)
        subjectEnglish = try container.decodeIfPresent(String.self, forKey: .subjectEnglish)
        bodyEnglish = try container.decodeIfPresent(String.self, forKey: .bodyEnglish)
        category = try container.decodeIfPresent(String.self, forKey: .category)
        subCategory = try container.decodeIfPresent(String.self, forKey: .subCategory)
        lines = try container.decodeIfPresent([AlertLine].self, forKey: .lines)
        stops = try container.decodeIfPresent([AlertStop].self, forKey: .stops)
        trips = try container.decodeIfPresent([AlertTrip].self, forKey: .trips)
        alertTitle = try container.decodeIfPresent(String.self, forKey: .alertTitle) ?? subjectEnglish
        alertDescription = try container.decodeIfPresent(String.self, forKey: .alertDescription) ?? bodyEnglish
        affectedLines = try container.decodeIfPresent(String.self, forKey: .affectedLines) ?? ServiceAlert.formatLineCodes(lines)
        startDate = try container.decodeIfPresent(String.self, forKey: .startDate) ?? postedDateTime
        endDate = try container.decodeIfPresent(String.self, forKey: .endDate)
        alertType = try container.decodeIfPresent(String.self, forKey: .alertType) ?? category
    }

    func tagged(as type: String) -> ServiceAlert {
        ServiceAlert(
            code: code,
            parentCode: parentCode,
            status: status,
            postedDateTime: postedDateTime,
            subjectEnglish: subjectEnglish,
            bodyEnglish: bodyEnglish,
            category: category,
            subCategory: subCategory,
            lines: lines,
            stops: stops,
            trips: trips,
            alertTitle: alertTitle,
            alertDescription: alertDescription,
            affectedLines: affectedLines,
            startDate: startDate,
            endDate: endDate,
            alertType: type
        )
    }

    private static func formatLineCodes(_ lines: [AlertLine]?) -> String? {
        let codes = lines?.compactMap(\.code).filter { !$0.isEmpty }.map { code in
            code.uppercased() == "GT" ? "KI" : code
        } ?? []
        return codes.isEmpty ? nil : codes.joined(separator: ", ")
    }

    var severity: AlertSeverity {
        switch alertType?.lowercased() {
        case "service":     return .service
        case "information": return .information
        default:            return .general
        }
    }

    nonisolated func isExpired(at now: Date = Date()) -> Bool {
        guard let end = Self.parseAlertDate(endDate) else { return false }
        return end <= now
    }

    /// Best-effort parse of Metrolinx posted/start timestamps.
    nonisolated var postedDate: Date? {
        Self.parseAlertDate(postedDateTime)
            ?? Self.parseAlertDate(startDate)
    }

    /// Truncated body copy for list rows (~140 characters).
    var previewBody: String {
        let raw = alertDescription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !raw.isEmpty else { return "" }
        if raw.count <= 140 { return raw }
        let index = raw.index(raw.startIndex, offsetBy: 137)
        return String(raw[..<index]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    func isUnread(since lastOpened: Date?) -> Bool {
        guard let postedDate else { return lastOpened == nil }
        guard let lastOpened else { return true }
        return postedDate > lastOpened
    }

    var relativeTimestamp: String {
        AlertRelativeTimestampFormatter.string(for: postedDate)
    }

    var primaryLine: GOLine? {
        if let code = lines?.compactMap(\.code).first(where: { !$0.isEmpty }) {
            return GOLine.find(code: code)
        }
        if let affectedLines {
            return GOLine.match(text: affectedLines) ?? GOLine.all.first { line in
                affectedLines.localizedCaseInsensitiveContains(line.name)
                    || affectedLines.localizedCaseInsensitiveContains(line.code)
                    || (line.code == "KI" && (affectedLines.localizedCaseInsensitiveContains("GT") || affectedLines.localizedCaseInsensitiveContains("Georgetown")))
            }
        }
        return nil
    }

    /// Station and line labels for alert list chips.
    var affectedChipLabels: [String] {
        var labels: [String] = []

        if let lines {
            for line in lines {
                guard let code = line.code?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !code.isEmpty else { continue }
                if let goLine = GOLine.find(code: code) {
                    labels.append(goLine.name)
                } else {
                    labels.append(code)
                }
            }
        }

        // A station named after a tagged line ("Kitchener GO" beside the Kitchener line chip)
        // reads as a duplicate; the line chip wins and the stop stays in "Affected stops".
        let lineNames = Set(labels.map { $0.lowercased() })
        for name in affectedStopNames {
            let place = name.hasSuffix(" GO") ? String(name.dropLast(3)) : name
            if !lineNames.contains(place.lowercased()) {
                labels.append(name)
            }
        }

        if labels.isEmpty, let affectedLines {
            labels = affectedLines
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { raw in
                    if let goLine = GOLine.find(code: raw) ?? GOLine.match(text: raw) {
                        return goLine.name
                    }
                    return raw
                }
        }

        return labels
    }

    /// Readable stop names for the alert: GO often sends only a code ("KI", "SF", "AC")
    /// or echoes the code as the name, so resolve it to "Kitchener GO" etc.
    var affectedStopNames: [String] {
        var seen = Set<String>()
        return (stops ?? []).compactMap { stop -> String? in
            let code = stop.code?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let given = stop.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name: String
            if !given.isEmpty, given.caseInsensitiveCompare(code) != .orderedSame {
                name = given
            } else if let station = GOStation.station(forStopCode: code) {
                name = station.displayName
            } else if let entry = Self.busStopEntryName(code) {
                name = entry
            } else if !code.isEmpty {
                name = code
            } else {
                return nil
            }
            return seen.insert(name.lowercased()).inserted ? name : nil
        }
    }

    /// The bus stop catalogue is app-only; widgets fall back to the code.
    private static func busStopEntryName(_ code: String) -> String? {
        #if GO_WIDGET_EXTENSION
        return nil
        #else
        guard let entry = GOStopSearchCatalog.shared.entry(forCode: code), !entry.name.isEmpty else { return nil }
        return entry.name
        #endif
    }

    // Formatters are expensive to create and these run for every alert row on
    // every body pass, so they're built once. Configured formatters are only
    // read after creation, which Foundation documents as thread-safe.
    nonisolated(unsafe) private static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    nonisolated(unsafe) private static let isoPlain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
    nonisolated private static let fallbackParsers: [DateFormatter] = [
        "yyyy-MM-dd'T'HH:mm:ss",
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd",
        "MM/dd/yyyy HH:mm:ss",
        "MM/dd/yyyy",
    ].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }
    nonisolated private static let displayDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE, MMM d"
        return formatter
    }()
    nonisolated private static let displayTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mma"
        return formatter
    }()
    /// Raw feed strings repeat across alerts and body passes; remember results.
    nonisolated private static let parsedDates = OSAllocatedUnfairLock(initialState: [String: Date?]())

    nonisolated private static func parseAlertDate(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let cached = parsedDates.withLock({ $0[raw] }) { return cached }

        var parsed: Date? = isoFractional.date(from: raw) ?? isoPlain.date(from: raw)
        if parsed == nil {
            for formatter in fallbackParsers {
                if let date = formatter.date(from: raw) { parsed = date; break }
            }
        }
        let result = parsed
        parsedDates.withLock { cache in
            if cache.count > 2_000 { cache.removeAll(keepingCapacity: true) }
            cache[raw] = result
        }
        return result
    }

    /// Formatted display string for alert start/end/posted dates in "Monday, Sep 10 7:30am" style.
    nonisolated static func formatAlertDisplayDate(_ date: Date?) -> String? {
        guard let date else { return nil }
        let dayPart = displayDayFormatter.string(from: date)
        let timePart = displayTimeFormatter.string(from: date).lowercased()
        return "\(dayPart) \(timePart)"
    }

    nonisolated static func formatAlertDateString(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let date = parseAlertDate(raw) {
            if !raw.contains(":") {
                return displayDayFormatter.string(from: date)
            }
            return formatAlertDisplayDate(date)
        }
        return raw
    }
}

enum AlertRelativeTimestampFormatter {
    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = format
        return formatter
    }
    private static let timeFormatter = formatter("h:mma")
    private static let weekdayFormatter = formatter("EEE")
    private static let monthDayFormatter = formatter("MMM d")

    static func string(for date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }

        let calendar = Calendar.current
        let time = timeFormatter.string(from: date).lowercased()

        if calendar.isDateInToday(date) {
            return time
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday \(time)"
        }
        if calendar.dateComponents([.day], from: date, to: now).day ?? 0 < 7 {
            return "\(weekdayFormatter.string(from: date)) \(time)"
        }

        return "\(monthDayFormatter.string(from: date)) \(time)"
    }
}

struct AlertMessages: Codable {
    let message: [ServiceAlert]?

    enum CodingKeys: String, CodingKey {
        case message = "Message"
    }
}

struct AlertLine: Codable, Hashable {
    let rawCode: String?

    var code: String? {
        guard let rawCode else { return nil }
        let trimmed = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.uppercased() == "GT" ? "KI" : trimmed
    }

    init(code: String?) {
        self.rawCode = code
    }

    enum CodingKeys: String, CodingKey {
        case rawCode = "Code"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rawCode = try container.decodeIfPresent(String.self, forKey: .rawCode)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(rawCode, forKey: .rawCode)
    }
}

struct AlertStop: Codable, Hashable {
    let name: String?
    let code: String?

    enum CodingKeys: String, CodingKey {
        case name = "Name"
        case code = "Code"
    }
}

struct AlertTrip: Codable, Hashable {
    let number: String?

    enum CodingKeys: String, CodingKey {
        case number = "Number"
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
struct GOLine: Sendable {
    let code:      String
    let name:      String
    let color:     String
    let shortName: String

    nonisolated static let all: [GOLine] = [
        GOLine(code: "LW", name: "Lakeshore West",  color: "#98002E", shortName: "LW"),
        GOLine(code: "LE", name: "Lakeshore East",  color: "#EE3124", shortName: "LE"),
        GOLine(code: "KI", name: "Kitchener",        color: "#008652", shortName: "KI"),
        GOLine(code: "BR", name: "Barrie",           color: "#003768", shortName: "BR"),
        GOLine(code: "RH", name: "Richmond Hill",    color: "#0097A9", shortName: "RH"),
        GOLine(code: "ST", name: "Stouffville",      color: "#7C4D25", shortName: "ST"),
        GOLine(code: "MI", name: "Milton",           color: "#F58220", shortName: "MI"),
    ]

    /// Adaptive line colours keep the official palette in light mode and legible badges on dark surfaces.
    var displayColor: Color {
        switch code {
        case "UP": return Color(hex: "#0075D2")
        case "LW": return Color("LakeshoreWestLine")
        case "LE": return Color("LakeshoreEastLine")
        case "KI": return Color("KitchenerLine")
        case "BR": return Color("BarrieLine")
        case "RH": return Color("RichmondHillLine")
        case "ST": return Color("StouffvilleLine")
        case "MI": return Color("MiltonLine")
        default: return Color(hex: color)
        }
    }

    // Numeric codes identify GO bus routes. Corridor buses (31, 21, 65, etc.)
    // must not be rewritten into rail line codes.
    nonisolated static func normalizedCode(_ code: String?) -> String {
        guard let code else { return "" }
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch trimmed {
        case "LW", "LAKESHORE WEST": return "LW"
        case "LE", "LAKESHORE EAST": return "LE"
        case "MI", "MILTON": return "MI"
        case "GT", "KI", "KITCHENER", "GEORGETOWN": return "KI"
        case "BR", "BARRIE": return "BR"
        case "RH", "RICHMOND HILL": return "RH"
        case "ST", "STOUFFVILLE": return "ST"
        case "UP", "UP EXPRESS": return "UP"
        default: return trimmed
        }
    }

    nonisolated static func find(code: String?) -> GOLine? {
        guard let code else { return nil }
        let norm = normalizedCode(code)
        if norm == "UP" {
            return GOLine(code: "UP", name: "UP Express", color: "#0075D2", shortName: "UP")
        }
        return all.first { $0.code == norm }
    }

    static func match(text: String) -> GOLine? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return nil }
        if cleaned.caseInsensitiveCompare("UP") == .orderedSame ||
           cleaned.caseInsensitiveCompare("UP Express") == .orderedSame ||
           cleaned.caseInsensitiveCompare("UP Express Line") == .orderedSame {
            return GOLine(code: "UP", name: "UP Express", color: "#0075D2", shortName: "UP")
        }
        if cleaned.caseInsensitiveCompare("GT") == .orderedSame ||
           cleaned.caseInsensitiveCompare("Georgetown") == .orderedSame ||
           cleaned.caseInsensitiveCompare("Georgetown Line") == .orderedSame {
            return all.first { $0.code == "KI" }
        }
        if let direct = all.first(where: {
            $0.code.caseInsensitiveCompare(cleaned) == .orderedSame ||
            $0.shortName.caseInsensitiveCompare(cleaned) == .orderedSame ||
            $0.name.caseInsensitiveCompare(cleaned) == .orderedSame ||
            "\($0.name) Line".caseInsensitiveCompare(cleaned) == .orderedSame
        }) {
            return direct
        }
        if GOStation.bundled.contains(where: {
            $0.name.caseInsensitiveCompare(cleaned) == .orderedSame ||
            $0.displayName.caseInsensitiveCompare(cleaned) == .orderedSame ||
            $0.stopCode.caseInsensitiveCompare(cleaned) == .orderedSame
        }) {
            return nil
        }
        return all.first {
            cleaned.localizedCaseInsensitiveContains($0.name)
        }
    }
}

// MARK: - Active Trains
struct ActiveTrainsResponse: Codable {
    let serviceataGlance: ServiceAtGlance?
    let trips: ActiveTrainTrips?

    enum CodingKeys: String, CodingKey {
        case serviceataGlance = "ServiceataGlance"
        case trips = "Trips"
    }

    var activeTrains: [ActiveTrain] {
        serviceataGlance?.trains ?? trips?.trip ?? []
    }
}

struct ServiceAtGlance: Codable {
    let trains: [ActiveTrain]?

    enum CodingKeys: String, CodingKey {
        case trains = "Trains"
    }
}

struct ActiveTrainTrips: Codable {
    let trip: [ActiveTrain]?

    enum CodingKeys: String, CodingKey {
        case trip = "Trip"
    }
}

/// Live train from ServiceataGlance — includes motion and station presence.
struct ActiveTrain: Codable, Identifiable {
    let id = UUID()
    let cars: String?
    let tripNumber: String?
    let startTime: String?
    let endTime: String?
    let lineCode: String?
    let lineName: String?
    let routeNumber: String?
    let variantDir: String?
    let display: String?
    let status: String?
    let currentStop: String?
    let nextStop: String?
    let originCode: String?
    let destinationCode: String?
    let latitude: Double?
    let longitude: Double?
    let isInMotion: Bool?
    let delaySeconds: Int?
    let course: Double?
    let firstStopCode: String?
    let lastStopCode: String?
    let prevStopCode: String?
    let nextStopCode: String?
    let atStationCode: String?
    let modifiedDate: String?
    let occupancyPercentage: Int?

    enum CodingKeys: String, CodingKey {
        case cars = "Cars"
        case tripNumber = "TripNumber"
        case startTime = "StartTime"
        case endTime = "EndTime"
        case lineCode = "LineCode"
        case lineName = "LineName"
        case routeNumber = "RouteNumber"
        case variantDir = "VariantDir"
        case display = "Display"
        case status = "Status"
        case currentStop = "CurrentStop"
        case nextStop = "NextStop"
        case originCode = "OriginCode"
        case destinationCode = "DestinationCode"
        case latitude = "Latitude"
        case longitude = "Longitude"
        case isInMotion = "IsInMotion"
        case delaySeconds = "DelaySeconds"
        case course = "Course"
        case firstStopCode = "FirstStopCode"
        case lastStopCode = "LastStopCode"
        case prevStopCode = "PrevStopCode"
        case nextStopCode = "NextStopCode"
        case atStationCode = "AtStationCode"
        case modifiedDate = "ModifiedDate"
        case occupancyPercentage = "OccupancyPercentage"
    }

    var motionLabel: String {
        if let isInMotion {
            if isInMotion { return "Moving" }
            if let code = atStationCode, !code.isEmpty {
                let name = GOStation.station(forStopCode: code)?.displayName ?? code
                return "At \(compactStationName(name))"
            }
            return "Stopped"
        }
        return status?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "In service"
    }

    private func compactStationName(_ name: String) -> String {
        name
            .replacingOccurrences(of: " Station", with: "")
            .replacingOccurrences(of: " Innovation District", with: "")
            .replacingOccurrences(of: " GO", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension String {
    var nilIfEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// Service at a Glance calls both decks "Coach". GTFS-RT carries the physical
// vehicle number in vehicle.vehicle.id and the service date, line and trip in trip_id.
struct BusFleetFeed: Decodable {
    struct Entity: Decodable {
        let vehicle: Position?
    }
    struct Position: Decodable {
        let trip: Trip?
        let vehicle: Vehicle?
        let timestamp: Double?
    }
    struct Trip: Decodable {
        let trip_id: String?
    }
    struct Vehicle: Decodable {
        let id: String?
    }
    let entity: [Entity]

    func index(now: Double) -> BusFleetIndex {
        var types: [String: String] = [:]
        for row in entity {
            guard let fix = row.vehicle, let stamp = fix.timestamp,
                  now - stamp >= -60, now - stamp < 600,
                  let tripID = fix.trip?.trip_id, let number = fix.vehicle?.id else { continue }
            let parts = tripID.components(separatedBy: "-")
            guard parts.count == 3, parts[0].count == 8, Int(parts[0]) != nil,
                  Int(parts[1]) != nil, !parts[2].isEmpty else { continue }
            let key = parts[1] + "-" + parts[2]
            let type = BusFleetIndex.body(number: number)
            // Never resolve conflicting assignments by feed order.
            if let previous = types[key], previous != type {
                types[key] = "unknown"
            } else {
                types[key] = type
            }
        }
        return BusFleetIndex(types: types)
    }
}

struct BusFleetIndex {
    let types: [String: String]

    static func body(number: String) -> String {
        guard number.count == 4, let n = Int(number) else { return "unknown" }
        if n >= 8000 && n <= 8999 { return "double" }
        if (n >= 2000 && n <= 2999) || (n >= 5000 && n <= 5999) { return "coach" }
        return "unknown"
    }

    func lookup(line: String?, trip: String?) -> String {
        guard let line, let trip else { return "unknown" }
        let key = line.trimmingCharacters(in: .whitespacesAndNewlines) + "-" + trip.trimmingCharacters(in: .whitespacesAndNewlines)
        return types[key] ?? "unknown"
    }
}

struct ActiveBusesResponse: Codable {
    let serviceataGlance: BusServiceAtGlance?
    let trips: ActiveBusTrips?

    enum CodingKeys: String, CodingKey {
        case serviceataGlance = "ServiceataGlance"
        case trips = "Trips"
    }

    var activeBuses: [ActiveBus] {
        serviceataGlance?.buses ?? trips?.trip ?? []
    }
}

struct BusServiceAtGlance: Codable {
    let buses: [ActiveBus]?

    enum CodingKeys: String, CodingKey {
        case buses = "Buses"
    }
}

struct ActiveBusTrips: Codable {
    let trip: [ActiveBus]?

    enum CodingKeys: String, CodingKey {
        case trip = "Trip"
    }
}

struct ActiveBus: Codable, Identifiable {
    let id = UUID()
    let tripNumber: String?
    let lineCode: String?
    let lineName: String?
    let routeNumber: String?
    let display: String?
    let status: String?
    let currentStop: String?
    let nextStop: String?
    let originCode: String?
    let destinationCode: String?
    let latitude: Double?
    let longitude: Double?
    let isInMotion: Bool?
    let delaySeconds: Int?
    let firstStopCode: String?
    let lastStopCode: String?
    let prevStopCode: String?
    let nextStopCode: String?
    let atStationCode: String?
    /// Feed direction of travel, degrees from north.
    let course: Double?
    /// When the bus last reported its position (Toronto local time, `yyyy-MM-dd HH:mm:ss`).
    let modifiedDate: String?

    enum CodingKeys: String, CodingKey {
        case tripNumber = "TripNumber"
        case lineCode = "LineCode"
        case lineName = "LineName"
        case routeNumber = "RouteNumber"
        case display = "Display"
        case status = "Status"
        case currentStop = "CurrentStop"
        case nextStop = "NextStop"
        case originCode = "OriginCode"
        case destinationCode = "DestinationCode"
        case latitude = "Latitude"
        case longitude = "Longitude"
        case isInMotion = "IsInMotion"
        case delaySeconds = "DelaySeconds"
        case firstStopCode = "FirstStopCode"
        case lastStopCode = "LastStopCode"
        case prevStopCode = "PrevStopCode"
        case nextStopCode = "NextStopCode"
        case atStationCode = "AtStationCode"
        case course = "Course"
        case modifiedDate = "ModifiedDate"
    }

    var displayRouteNumber: String {
        let candidates = [routeNumber, lineCode, lineName]
        return candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? "GO"
    }

    var displayDestination: String {
        let candidates = [display, lineName, destinationCode]
        return candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? "GO bus"
    }

    var bestStopCode: String? {
        atStationCode ?? nextStopCode ?? nextStop ?? currentStop ?? prevStopCode ?? firstStopCode ?? lastStopCode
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
    // These are pure, synchronous data-extraction helpers over an immutable
    // enum payload — no reason for them to inherit the project's default
    // MainActor isolation. Marked `nonisolated` so parsing code (e.g.
    // `ScheduleExceptionParsing`, background decode tasks, unit tests) can
    // call them from a non-MainActor context without hopping actors.
    nonisolated var stringValue: String? {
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

    nonisolated var doubleValue: Double? {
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

    nonisolated var boolValue: Bool? {
        switch self {
        case .bool(let value):
            return value
        case .string(let value):
            let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if ["true", "y", "yes", "1"].contains(normalized) { return true }
            if ["false", "n", "no", "0"].contains(normalized) { return false }
            return nil
        case .number(let value):
            return value != 0
        default:
            return nil
        }
    }

    nonisolated var objectValue: [String: JSONValue]? {
        guard case .object(let value) = self else { return nil }
        return value
    }

    nonisolated var arrayValue: [JSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }

    nonisolated func child(forKey key: String) -> JSONValue? {
        objectValue?.first(where: { Self.normalizedKey($0.key) == Self.normalizedKey(key) })?.value
    }

    nonisolated func string(forKeys keys: [String]) -> String? {
        for key in keys {
            if let value = child(forKey: key)?.stringValue, !value.isEmpty {
                return value
            }
        }
        return nil
    }

    nonisolated func bool(forKeys keys: [String]) -> Bool? {
        for key in keys {
            if let value = child(forKey: key)?.boolValue {
                return value
            }
        }
        return nil
    }

    nonisolated func values(forKey key: String) -> [JSONValue] {
        guard let child = child(forKey: key) else { return [] }
        if let array = child.arrayValue {
            return array
        }
        return [child]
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

    nonisolated static func normalizedKey(_ key: String) -> String {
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

    var destinationLines: [StopDestinationLine] {
        StopDestinationLine.extract(from: payload)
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

struct StopDestinationLine: Codable, Identifiable, Hashable {
    let lineCode: String
    let display: String?
    let direction: String
    let destinationStop: String

    var id: String { "\(lineCode)|\(direction)|\(destinationStop)|\(display ?? "")" }

    static func extract(from payload: JSONValue) -> [StopDestinationLine] {
        let objects = payload.objectsRecursively()
        var seen = Set<String>()

        return objects.compactMap { object in
            let value = JSONValue.object(object)
            guard let destinationStop = value.string(forKeys: ["DestinationStop"]),
                  let lineCode = value.string(forKeys: ["Code", "LineCode", "Line"]),
                  let direction = value.string(forKeys: ["Direction"]),
                  !destinationStop.isEmpty,
                  !lineCode.isEmpty,
                  !direction.isEmpty else {
                return nil
            }

            let display = value.string(forKeys: ["Display", "Name"])
            let id = "\(lineCode)|\(direction)|\(destinationStop)"
            guard seen.insert(id).inserted else { return nil }
            return StopDestinationLine(
                lineCode: lineCode,
                display: display,
                direction: direction,
                destinationStop: destinationStop
            )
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

    var busTrips: [BusRouteTrip] {
        BusRouteTrip.extract(from: payload)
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

    var busRoutes: [BusRouteSummary] {
        BusRouteSummary.extract(from: payload)
    }
}

struct BusRouteSummary: Codable, Identifiable, Hashable {
    let code: String
    let name: String
    let variants: [BusRouteVariant]

    var id: String { code }

    var displayTitle: String {
        "\(code) \(name)"
    }

    static func extract(from payload: JSONValue) -> [BusRouteSummary] {
        let lines = payload
            .child(forKey: "AllLines")?
            .values(forKey: "Line") ?? []

        return lines.compactMap { lineValue in
            guard let object = lineValue.objectValue else { return nil }
            let value = JSONValue.object(object)
            guard value.bool(forKeys: ["IsBus"]) == true,
                  let code = value.string(forKeys: ["Code", "LineCode"]),
                  let name = value.string(forKeys: ["Name", "LineName", "Display"]) else {
                return nil
            }

            let variants = value.values(forKey: "Variant").compactMap { variantValue -> BusRouteVariant? in
                guard let variantObject = variantValue.objectValue else { return nil }
                return BusRouteVariant.extract(from: JSONValue.object(variantObject))
            }

            return BusRouteSummary(code: code, name: name, variants: variants)
        }
        .sorted { lhs, rhs in
            lhs.code.localizedStandardCompare(rhs.code) == .orderedAscending
        }
    }
}

struct BusRouteVariant: Codable, Identifiable, Hashable {
    let code: String
    let display: String
    let direction: String

    var id: String { "\(code)|\(direction)|\(display)" }

    var directionName: String {
        switch direction.uppercased() {
        case "E": return "Eastbound"
        case "W": return "Westbound"
        case "N": return "Northbound"
        case "S": return "Southbound"
        default: return direction
        }
    }

    static func extract(from value: JSONValue) -> BusRouteVariant? {
        guard let code = value.string(forKeys: ["Code", "LineCode"]),
              let direction = value.string(forKeys: ["Direction", "LineDirection"]) else {
            return nil
        }
        let display = value.string(forKeys: ["Display", "Name"])
            ?? value.child(forKey: "Display")?.stringValue
            ?? ""

        return BusRouteVariant(code: code, display: display, direction: direction)
    }
}

nonisolated struct BusRouteTrip: Codable, Identifiable, Hashable, Sendable {
    let lineCode: String
    let direction: String
    let type: String?
    let number: String
    let display: String?
    let stops: [BusRouteStop]

    var id: String { number }

    static func extract(from payload: JSONValue) -> [BusRouteTrip] {
        let lines = payload
            .child(forKey: "Lines")?
            .values(forKey: "Line") ?? []

        return lines.flatMap { lineValue -> [BusRouteTrip] in
            guard let lineObject = lineValue.objectValue else { return [] }
            let line = JSONValue.object(lineObject)
            let lineCode = line.string(forKeys: ["Code", "LineCode"]) ?? ""
            let direction = line.string(forKeys: ["Direction", "LineDirection"]) ?? ""
            let type = line.string(forKeys: ["Type"])

            return line.values(forKey: "Trip").compactMap { tripValue in
                guard let tripObject = tripValue.objectValue else { return nil }
                let trip = JSONValue.object(tripObject)
                guard let number = trip.string(forKeys: ["Number", "TripNumber"]) else { return nil }
                let rawStops: [JSONValue] = {
                    guard let stopsValue = trip.child(forKey: "Stops") else { return [] }
                    // Nested wrapper case: "Stops": { "Stop": [ ... ] }
                    let nested = stopsValue.values(forKey: "Stop")
                    if !nested.isEmpty { return nested }
                    // Array of wrappers: "Stops": [ { "Stop": ... } ]
                    let flattenedNested = stopsValue.arrayValue?.flatMap { $0.values(forKey: "Stop") } ?? []
                    if !flattenedNested.isEmpty { return flattenedNested }
                    // Direct array of stops: "Stops": [ { "Code": ... }, ... ]
                    if let array = stopsValue.arrayValue { return array }
                    // Single stop object
                    return [stopsValue]
                }()

                let stops = rawStops
                    .compactMap { BusRouteStop.extract(from: $0) }
                    .sorted { $0.order < $1.order }

                guard !stops.isEmpty else { return nil }
                return BusRouteTrip(
                    lineCode: lineCode,
                    direction: direction,
                    type: type,
                    number: number,
                    display: trip.string(forKeys: ["Display", "Name"]),
                    stops: stops
                )
            }
        }
    }
}

nonisolated struct BusRouteStop: Codable, Identifiable, Hashable, Sendable {
    let code: String
    let order: Int
    let time: String?
    let sortingTime: String?
    let isMajor: Bool
    var pickupAllowed: Bool? = nil
    var dropOffAllowed: Bool? = nil
    var arrivalTime: String? = nil

    var id: String { "\(code)|\(order)|\(time ?? sortingTime ?? "")" }

    static func extract(from value: JSONValue) -> BusRouteStop? {
        guard let object = value.objectValue else { return nil }
        let stop = JSONValue.object(object)
        guard let code = stop.string(forKeys: ["Code", "StopCode", "LocationCode"]) else { return nil }
        let order = Int(stop.string(forKeys: ["Order"]) ?? "")
            ?? stop.child(forKey: "Order")?.doubleValue.map(Int.init)
            ?? 0
        return BusRouteStop(
            code: code,
            order: order,
            time: stop.string(forKeys: ["Time"]),
            sortingTime: stop.string(forKeys: ["sortingTime", "SortingTime"]),
            isMajor: stop.bool(forKeys: ["IsMajor"]) ?? false
        )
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

    /// Adult e-ticket (Paper "Single Ride Adult") + PRESTO (stored-value adult) fares
    /// for the dual "$13.60 e-ticket · $11.44 PRESTO" display GO Transit shows.
    var adultDualFare: RouteFareDual? {
        RouteFareDual.extract(from: payload)
    }
}

/// Typed pair of the two adult fares GO surfaces: e-ticket (paper single ride) and
/// PRESTO stored-value. Either side may be nil if the payload omits it.
struct RouteFareDual: Codable, Hashable {
    let eTicketAdult: Double?
    let prestoAdult: Double?

    var hasAny: Bool { eTicketAdult != nil || prestoAdult != nil }

    func money(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "CAD"
        formatter.locale = Locale(identifier: "en_CA")
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "$%.2f", value)
    }

    /// One-line summary, e.g. "$13.60 e-ticket · $11.44 PRESTO" (drops missing sides).
    var summaryLine: String? {
        var parts: [String] = []
        if let eTicketAdult { parts.append("\(money(eTicketAdult)) e-ticket") }
        if let prestoAdult { parts.append("\(money(prestoAdult)) PRESTO") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func extract(from payload: JSONValue) -> RouteFareDual? {
        var eTicket: Double?
        var presto: Double?

        func consider(amount: Double, media: String, name: String) {
            guard amount > 0 else { return }
            let m = media.lowercased()
            let n = name.lowercased()
            let isPresto = m.contains("presto") || n.contains("presto")
            let isPaper = m.contains("paper") || n.contains("single ride")
                || n.contains("e-ticket") || n.contains("eticket") || n.contains("single")
            if isPresto {
                presto = min(presto ?? .greatestFiniteMagnitude, amount)
            } else if isPaper {
                eTicket = min(eTicket ?? .greatestFiniteMagnitude, amount)
            }
        }

        // Current Open Data schema keeps media on Tickets and fare names on
        // nested Fares. Select the ordinary single ride, not day passes or
        // PRESTO's discounted trips 36–40 / free trips 41+.
        for category in payload.child(forKey: "AllFares")?.values(forKey: "FareCategory") ?? [] {
            guard category.string(forKeys: ["Type"])?.lowercased() == "adult" else { continue }
            for ticket in category.values(forKey: "Tickets") {
                let media = ticket.string(forKeys: ["Type"])?.lowercased() ?? ""
                for fare in ticket.values(forKey: "Fares") {
                    let name = fare.string(forKeys: ["Type"])?.lowercased() ?? ""
                    guard let amount = fare.child(forKey: "Amount")?.doubleValue, amount > 0 else { continue }
                    if media == "paper", name.contains("single ride") {
                        eTicket = amount
                    } else if media == "presto", name.hasPrefix("prestotrips1-") {
                        presto = amount
                    }
                }
            }
        }
        if eTicket != nil || presto != nil {
            return RouteFareDual(eTicketAdult: eTicket, prestoAdult: presto)
        }

        // Prefer scanning within an Adult passenger category so we don't mix in
        // Senior/Student tickets; fall back to any adult-labelled ticket object.
        for object in payload.objectsRecursively() {
            let value = JSONValue.object(object)
            let type = (value.string(forKeys: ["Type", "PassengerType", "Category", "FareType"]) ?? "").lowercased()
            guard type.contains("adult") else { continue }

            for ticket in value.objectsRecursively() {
                let tv = JSONValue.object(ticket)
                let amount = tv.child(forKey: "Amount")?.doubleValue
                    ?? tv.child(forKey: "Fare")?.doubleValue
                    ?? tv.child(forKey: "Price")?.doubleValue
                    ?? tv.child(forKey: "Value")?.doubleValue
                guard let amount else { continue }
                let media = tv.string(forKeys: ["Media", "MediaType"]) ?? ""
                let name = tv.string(forKeys: ["Name", "Label", "Description", "Title", "Product"]) ?? ""
                consider(amount: amount, media: media, name: name)
            }
        }

        let dual = RouteFareDual(eTicketAdult: eTicket, prestoAdult: presto)
        return dual.hasAny ? dual : nil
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
            // Prefer a true one-way product; day/group passes are easy to misread as the trip fare.
            if normalized.contains("day pass") || normalized.contains("daypass") { return 80 }
            if normalized.contains("group") { return 90 }
            if normalized.contains("single") || normalized.contains("one way") || normalized.contains("one-way") {
                if normalized.contains("adult") { return 0 }
                if normalized.contains("student") { return 2 }
                if normalized.contains("senior") { return 3 }
                return 1
            }
            // PRESTO tier 1 is the typical stored-value one-way adult fare.
            if normalized.contains("prestotrips1") || normalized == "presto" {
                return 4
            }
            if normalized.contains("adult") { return 10 }
            if normalized.contains("presto") { return 11 }
            if normalized.contains("cash") { return 12 }
            return 50
        }

        let leftScore = score(lhs)
        let rightScore = score(rhs)
        if leftScore != rightScore { return leftScore < rightScore }
        // Prefer the lower amount among equal-priority quotes (avoids day-pass ties).
        switch (lhs.amount, rhs.amount) {
        case let (l?, r?) where l != r:
            return l < r
        default:
            return lhs.label < rhs.label
        }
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
            let label = value.string(forKeys: ["FareType", "PassengerType", "Type", "Label", "Name", "Description", "Title", "Category"])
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
nonisolated struct ScheduleJourneyResponse: Codable, Sendable {
    let schJourneys: [SchJourney]?

    enum CodingKeys: String, CodingKey {
        case schJourneys = "SchJourneys"
    }
}

nonisolated struct SchJourney: Codable, Sendable {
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

nonisolated struct JourneyService: Codable, Sendable {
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

nonisolated struct JourneyTripsContainer: Codable, Sendable {
    let trip: [JourneyTrip]?

    enum CodingKeys: String, CodingKey {
        case trip = "Trip"
    }
}

nonisolated struct JourneyTrip: Codable, Sendable {
    let number: String?
    let display: String?
    let line: String?
    let direction: String?
    let lineVariant: String?
    let type: String?
    let stops: JourneyStopsContainer?
    let departFromCode: String?
    let destinationStopCode: String?

    init(
        number: String? = nil,
        display: String? = nil,
        line: String? = nil,
        direction: String? = nil,
        lineVariant: String? = nil,
        type: String? = nil,
        stops: JourneyStopsContainer? = nil,
        departFromCode: String? = nil,
        destinationStopCode: String? = nil
    ) {
        self.number = number
        self.display = display
        self.line = line
        self.direction = direction
        self.lineVariant = lineVariant
        self.type = type
        self.stops = stops
        self.departFromCode = departFromCode
        self.destinationStopCode = destinationStopCode
    }

    enum CodingKeys: String, CodingKey {
        case number = "Number"
        case display = "Display"
        case line = "Line"
        case direction = "Direction"
        case lineVariant = "LineVariant"
        case type = "Type"
        case stops = "Stops"
        case departFromCode
        case destinationStopCode
    }
}

nonisolated struct JourneyStopsContainer: Codable, Sendable {
    let stop: [JourneyStop]?

    enum CodingKeys: String, CodingKey {
        case stop = "Stop"
    }
}

nonisolated struct JourneyStop: Codable, Sendable {
    let code: String?
    let stopName: String?
    let publicStopName: String?
    let name: String?
    let locationName: String?
    let status: String?
    let order: Int?
    let time: String?
    let sortingTime: String?
    let isMajor: Bool?

    enum CodingKeys: String, CodingKey {
        case code = "Code"
        case stopName = "StopName"
        case publicStopName = "PublicStopName"
        case name = "Name"
        case locationName = "LocationName"
        case status = "Status"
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

extension UIColor {
    convenience init(hex: String) {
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
        self.init(red: CGFloat(r)/255.0, green: CGFloat(g)/255.0, blue: CGFloat(b)/255.0, alpha: CGFloat(a)/255.0)
    }
}

// MARK: - Time Formatting
extension String {
    func to12Hour() -> String {
        formattedTransitTime(using: .twelveHour)
    }

    func transitDate() -> Date? {
        TransitDateParser.parseTransitTime(self)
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

// MARK: - Platform Patterns & Predictions

public struct PlatformPattern: Codable, Sendable {
    public var total: Int
    public var counts: [String: Int]
    public var updatedAt: Date

    public init(total: Int = 0, counts: [String: Int] = [:], updatedAt: Date = Date()) {
        self.total = total
        self.counts = counts
        self.updatedAt = updatedAt
    }
}

nonisolated public struct PlatformPrediction: Sendable {
    public let platform: String
    public let confidence: Double
    public let sampleSize: Int

    public init(platform: String, confidence: Double, sampleSize: Int) {
        self.platform = platform
        self.confidence = confidence
        self.sampleSize = sampleSize
    }
}
