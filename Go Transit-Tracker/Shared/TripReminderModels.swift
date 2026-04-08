import Foundation
import ActivityKit

struct TripReminderPayload: Codable, Hashable, Identifiable {
    let id: String
    let routeLabel: String
    let fromCode: String
    let toCode: String
    let fromName: String
    let toName: String
    let departureDate: Date
    let lineName: String
    let lineCode: String?
    let tripNumber: String?
    let platformText: String?
    let statusLabel: String
    let statusDetail: String?
    let mode: String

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
        case .fiveMinutes: return "5 min"
        case .tenMinutes: return "10 min"
        case .fifteenMinutes: return "15 min"
        case .thirtyMinutes: return "30 min"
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

struct TripReminderActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let routeLabel: String
        let departureDate: Date
        let lineName: String
        let lineCode: String?
        let statusLabel: String
        let statusDetail: String?
        let platformText: String?
    }

    let reminderID: String
    let routeLabel: String
    let fromName: String
    let toName: String
    let lineName: String
    let lineCode: String?
}
