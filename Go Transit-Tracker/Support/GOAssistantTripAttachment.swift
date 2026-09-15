//
//  GOAssistantTripAttachment.swift
//  Go Transit-Tracker
//
//  Codable trip payloads for Ask GO chat — render as GoTripCard and reopen
//  from on-device history without inventing schedules.
//

import Foundation

/// Lightweight trip snapshot attached to an assistant message.
struct GOAssistantTripAttachment: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let tripNumber: String?
    let lineCode: String?
    let lineName: String?
    let fromCode: String
    let toCode: String
    let departDate: Date
    let arrivalDate: Date
    let duration: String
    let platform: String?
    let statusRaw: String
    let statusDetail: String?
    let isExpress: Bool

    init(trip: GoViewModel.GoTrip, fromCode: String, toCode: String) {
        self.id = trip.id
        self.tripNumber = trip.tripNumber
        self.lineCode = trip.lineCode
        self.lineName = trip.lineName
        self.fromCode = fromCode
        self.toCode = toCode
        self.departDate = trip.departDate
        self.arrivalDate = trip.arrivalDate
        self.duration = trip.duration
        self.platform = trip.platform
        self.statusRaw = String(describing: trip.status)
        self.statusDetail = trip.statusDetail
        self.isExpress = trip.isExpress
    }

    func asGoTrip() -> GoViewModel.GoTrip {
        GoViewModel.GoTrip(
            tripNumber: tripNumber,
            lineCode: lineCode,
            lineName: lineName,
            departDate: departDate,
            arrivalDate: arrivalDate,
            duration: duration,
            platform: platform,
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: Self.decodeStatus(statusRaw),
            statusDetail: statusDetail,
            mode: .train,
            timelineStops: nil,
            isExpress: isExpress,
            isLastTrainToday: false
        )
    }

    private static func decodeStatus(_ raw: String) -> DepartureStatus {
        switch raw.lowercased() {
        case "ontime", "on time": return .onTime
        case "delayed": return .delayed
        case "early": return .early
        case "cancelled", "canceled": return .cancelled
        case "boarding": return .boarding
        case "departed": return .departed
        case "scheduled": return .scheduled
        default:
            // Mirror enum case names from String(describing:).
            if raw == "onTime" { return .onTime }
            if raw == "delayed" { return .delayed }
            if raw == "early" { return .early }
            if raw == "cancelled" { return .cancelled }
            if raw == "boarding" { return .boarding }
            if raw == "departed" { return .departed }
            return .scheduled
        }
    }
}

/// Result of gathering tools for one Ask GO question.
struct GOAssistantGatheredContext: Sendable {
    /// Compact FACTS string for the LLM (no parking/amenities unless asked).
    var facts: String
    /// Live schedule cards to show in the chat UI.
    var trips: [GOAssistantTripAttachment]
    var fromCode: String?
    var toCode: String?
    /// Human label for the service day / window (e.g. “Tomorrow around 5:00 PM”).
    var whenLabel: String?
}
