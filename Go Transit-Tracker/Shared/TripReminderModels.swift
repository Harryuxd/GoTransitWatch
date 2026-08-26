import Foundation
import ActivityKit

//
//  TripReminderModels.swift
//  Shared reminder + Live Activity contracts for leave reminders and in-trip tracking.
//  ContentState carries ordered stopCodes + lastPassedIndex for the horizontal stop spine.
//

struct TripReminderPayload: Codable, Hashable, Identifiable {
    let id: String
    let routeLabel: String
    let fromCode: String
    let toCode: String
    let fromName: String
    let toName: String
    let departureDate: Date
    let arrivalDate: Date
    let lineName: String
    let lineCode: String?
    let tripNumber: String?
    let platformText: String?
    let statusLabel: String
    let statusDetail: String?
    let mode: String
    /// Ordered stop codes from origin → destination when known (Live Activity spine).
    let stopCodes: [String]?

    enum CodingKeys: String, CodingKey {
        case id, routeLabel, fromCode, toCode, fromName, toName
        case departureDate, arrivalDate, lineName, lineCode, tripNumber
        case platformText, statusLabel, statusDetail, mode, stopCodes
    }

    init(
        id: String,
        routeLabel: String,
        fromCode: String,
        toCode: String,
        fromName: String,
        toName: String,
        departureDate: Date,
        arrivalDate: Date,
        lineName: String,
        lineCode: String?,
        tripNumber: String?,
        platformText: String?,
        statusLabel: String,
        statusDetail: String?,
        mode: String,
        stopCodes: [String]? = nil
    ) {
        self.id = id
        self.routeLabel = routeLabel
        self.fromCode = fromCode
        self.toCode = toCode
        self.fromName = fromName
        self.toName = toName
        self.departureDate = departureDate
        self.arrivalDate = arrivalDate
        self.lineName = lineName
        self.lineCode = lineCode
        self.tripNumber = tripNumber
        self.platformText = platformText
        self.statusLabel = statusLabel
        self.statusDetail = statusDetail
        self.mode = mode
        self.stopCodes = stopCodes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        routeLabel = try container.decode(String.self, forKey: .routeLabel)
        fromCode = try container.decode(String.self, forKey: .fromCode)
        toCode = try container.decode(String.self, forKey: .toCode)
        fromName = try container.decode(String.self, forKey: .fromName)
        toName = try container.decode(String.self, forKey: .toName)
        departureDate = try container.decode(Date.self, forKey: .departureDate)
        arrivalDate = try container.decodeIfPresent(Date.self, forKey: .arrivalDate)
            ?? departureDate.addingTimeInterval(45 * 60)
        lineName = try container.decode(String.self, forKey: .lineName)
        lineCode = try container.decodeIfPresent(String.self, forKey: .lineCode)
        tripNumber = try container.decodeIfPresent(String.self, forKey: .tripNumber)
        platformText = try container.decodeIfPresent(String.self, forKey: .platformText)
        statusLabel = try container.decode(String.self, forKey: .statusLabel)
        statusDetail = try container.decodeIfPresent(String.self, forKey: .statusDetail)
        mode = try container.decode(String.self, forKey: .mode)
        stopCodes = try container.decodeIfPresent([String].self, forKey: .stopCodes)
    }

    /// Stop list for Live Activity seeding — timeline codes, or from/to fallback.
    var resolvedStopCodes: [String] {
        if let stopCodes, stopCodes.count >= 2 {
            return stopCodes
        }
        return [fromCode, toCode]
    }

    var departureSummary: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: departureDate)
    }

    var notesText: String {
        var lines: [String] = [
            routeLabel,
            "Departure: \(departureSummary)",
            "Line: \(lineName)"
        ]

        if let tripNumber, !tripNumber.isEmpty {
            lines.append("Trip: \(tripNumber)")
        }
        if let platformText, !platformText.isEmpty {
            lines.append(platformText)
        }

        let statusText: String
        if let statusDetail, !statusDetail.isEmpty {
            statusText = "\(statusLabel) \(statusDetail)"
        } else {
            statusText = statusLabel
        }
        lines.append("Status: \(statusText)")

        return lines.joined(separator: "\n")
    }
}

enum ReminderLeadTime: Hashable, Codable, Identifiable, CaseIterable {
    case fiveMinutes
    case tenMinutes
    case fifteenMinutes
    case thirtyMinutes
    case custom(Int)

    var id: String {
        switch self {
        case .fiveMinutes: return "5"
        case .tenMinutes: return "10"
        case .fifteenMinutes: return "15"
        case .thirtyMinutes: return "30"
        case .custom(let minutes): return "custom-\(minutes)"
        }
    }

    static var allCases: [ReminderLeadTime] {
        [.fiveMinutes, .tenMinutes, .fifteenMinutes, .thirtyMinutes]
    }

    var minutes: Int {
        switch self {
        case .fiveMinutes: return 5
        case .tenMinutes: return 10
        case .fifteenMinutes: return 15
        case .thirtyMinutes: return 30
        case .custom(let minutes): return minutes
        }
    }

    var label: String {
        switch self {
        case .fiveMinutes: return "5 minutes"
        case .tenMinutes: return "10 minutes"
        case .fifteenMinutes: return "15 minutes"
        case .thirtyMinutes: return "30 minutes"
        case .custom(let minutes): return "\(minutes) min"
        }
    }
}

struct PendingTripReminder: Codable, Hashable, Identifiable {
    let id: String
    let payload: TripReminderPayload
    let fireDate: Date
    let leadMinutes: Int
    let createdAt: Date
    var ownsLiveActivity: Bool
}

struct ReminderToast: Identifiable, Equatable {
    enum Style {
        case success
        case error
    }

    let id = UUID()
    let message: String
    let style: Style
}

/// Leave-soon reminder vs in-progress train tracking Live Activity.
enum TripLiveActivityKind: String, Codable, Hashable {
    case reminder
    case tracking
}

struct TripReminderActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let kind: TripLiveActivityKind
        let routeLabel: String
        let departureDate: Date
        let arrivalDate: Date
        let lineName: String
        let lineCode: String?
        let statusLabel: String
        let statusDetail: String?
        /// Departure platform at the from station.
        let fromPlatformText: String?
        /// Arrival platform at the to station when known.
        let toPlatformText: String?
        /// From ServiceataGlance — nil when unknown.
        let isInMotion: Bool?
        let atStationCode: String?
        let atStationName: String?
        /// Ordered stop codes for the horizontal Live Activity spine.
        let stopCodes: [String]
        /// Largest index in `stopCodes` that has been passed; `-1` when none.
        let lastPassedIndex: Int

        enum CodingKeys: String, CodingKey {
            case kind, routeLabel, departureDate, arrivalDate, lineName, lineCode
            case statusLabel, statusDetail, fromPlatformText, toPlatformText
            case isInMotion, atStationCode, atStationName, stopCodes, lastPassedIndex
        }

        init(
            kind: TripLiveActivityKind,
            routeLabel: String,
            departureDate: Date,
            arrivalDate: Date,
            lineName: String,
            lineCode: String?,
            statusLabel: String,
            statusDetail: String?,
            fromPlatformText: String?,
            toPlatformText: String?,
            isInMotion: Bool?,
            atStationCode: String?,
            atStationName: String?,
            stopCodes: [String] = [],
            lastPassedIndex: Int = -1
        ) {
            self.kind = kind
            self.routeLabel = routeLabel
            self.departureDate = departureDate
            self.arrivalDate = arrivalDate
            self.lineName = lineName
            self.lineCode = lineCode
            self.statusLabel = statusLabel
            self.statusDetail = statusDetail
            self.fromPlatformText = fromPlatformText
            self.toPlatformText = toPlatformText
            self.isInMotion = isInMotion
            self.atStationCode = atStationCode
            self.atStationName = atStationName
            self.stopCodes = stopCodes
            self.lastPassedIndex = lastPassedIndex
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = try container.decode(TripLiveActivityKind.self, forKey: .kind)
            routeLabel = try container.decode(String.self, forKey: .routeLabel)
            departureDate = try container.decode(Date.self, forKey: .departureDate)
            arrivalDate = try container.decode(Date.self, forKey: .arrivalDate)
            lineName = try container.decode(String.self, forKey: .lineName)
            lineCode = try container.decodeIfPresent(String.self, forKey: .lineCode)
            statusLabel = try container.decode(String.self, forKey: .statusLabel)
            statusDetail = try container.decodeIfPresent(String.self, forKey: .statusDetail)
            fromPlatformText = try container.decodeIfPresent(String.self, forKey: .fromPlatformText)
            toPlatformText = try container.decodeIfPresent(String.self, forKey: .toPlatformText)
            isInMotion = try container.decodeIfPresent(Bool.self, forKey: .isInMotion)
            atStationCode = try container.decodeIfPresent(String.self, forKey: .atStationCode)
            atStationName = try container.decodeIfPresent(String.self, forKey: .atStationName)
            stopCodes = try container.decodeIfPresent([String].self, forKey: .stopCodes) ?? []
            lastPassedIndex = try container.decodeIfPresent(Int.self, forKey: .lastPassedIndex) ?? -1
        }

        static func reminder(
            routeLabel: String,
            departureDate: Date,
            arrivalDate: Date,
            lineName: String,
            lineCode: String?,
            statusLabel: String,
            statusDetail: String?,
            fromPlatformText: String?,
            toPlatformText: String? = nil,
            stopCodes: [String] = [],
            lastPassedIndex: Int = -1
        ) -> ContentState {
            ContentState(
                kind: .reminder,
                routeLabel: routeLabel,
                departureDate: departureDate,
                arrivalDate: arrivalDate,
                lineName: lineName,
                lineCode: lineCode,
                statusLabel: statusLabel,
                statusDetail: statusDetail,
                fromPlatformText: fromPlatformText,
                toPlatformText: toPlatformText,
                isInMotion: nil,
                atStationCode: nil,
                atStationName: nil,
                stopCodes: stopCodes,
                lastPassedIndex: lastPassedIndex
            )
        }

        static func tracking(
            routeLabel: String,
            departureDate: Date,
            arrivalDate: Date,
            lineName: String,
            lineCode: String?,
            statusLabel: String,
            statusDetail: String?,
            fromPlatformText: String?,
            toPlatformText: String? = nil,
            isInMotion: Bool?,
            atStationCode: String?,
            atStationName: String?,
            stopCodes: [String] = [],
            lastPassedIndex: Int = -1
        ) -> ContentState {
            ContentState(
                kind: .tracking,
                routeLabel: routeLabel,
                departureDate: departureDate,
                arrivalDate: arrivalDate,
                lineName: lineName,
                lineCode: lineCode,
                statusLabel: statusLabel,
                statusDetail: statusDetail,
                fromPlatformText: fromPlatformText,
                toPlatformText: toPlatformText,
                isInMotion: isInMotion,
                atStationCode: atStationCode,
                atStationName: atStationName,
                stopCodes: stopCodes,
                lastPassedIndex: lastPassedIndex
            )
        }
    }

    let sessionID: String
    let kind: TripLiveActivityKind
    let routeLabel: String
    let fromCode: String
    let toCode: String
    let fromName: String
    let toName: String
    let lineName: String
    let lineCode: String?
    let tripNumber: String?
    /// Reminder: lead fire time. Tracking: when tracking started.
    let fireDate: Date
}

enum ReminderNotificationCategory {
    static let leaveSoon = "GO_LEAVE_SOON"
}

/// Maps ServiceataGlance station codes onto an ordered stop list for spine fill.
/// Opt out of default MainActor isolation so widgets/Live Activities can call this off-main.
nonisolated enum LiveActivityStopProgress {
    /// Returns the largest index that should render as **passed** (left behind), or `-1` if none.
    ///
    /// Important: `At` means the train is **currently at** that stop — that stop is not passed yet.
    /// Otherwise a pre-departure train sitting at Union (`At=UN`) would look “Departed”.
    static func lastPassedIndex(
        stopCodes: [String],
        atStationCode: String?,
        prevStopCode: String?,
        nextStopCode: String?
    ) -> Int {
        guard !stopCodes.isEmpty else { return -1 }
        let normalized = stopCodes.map { normalize($0) }

        // At stop N → stops 0..<N are behind the train.
        if let index = index(of: atStationCode, in: normalized) {
            return index - 1
        }
        // Prev is the stop just left — that index (and earlier) are passed.
        if let index = index(of: prevStopCode, in: normalized) {
            return index
        }
        // Approaching nextStop implies everything before it has been passed.
        if let next = index(of: nextStopCode, in: normalized), next > 0 {
            return next - 1
        }
        return -1
    }

    private static func normalize(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private static func index(of raw: String?, in normalized: [String]) -> Int? {
        guard let raw else { return nil }
        let code = normalize(raw)
        guard !code.isEmpty else { return nil }
        return normalized.firstIndex { stop in
            stop == code || code.hasPrefix(stop) || stop.hasPrefix(code)
        }
    }
}
