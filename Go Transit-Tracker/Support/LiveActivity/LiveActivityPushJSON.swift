//
//  LiveActivityPushJSON.swift
//  Go Transit-Tracker
//
//  JSON encoding helpers for ActivityKit push `content-state` payloads.
//  Uses Swift's default JSONEncoder (reference-date doubles for Date) so APNs
//  decoding matches the widget extension ContentState Codable contract.
//

import Foundation

enum LiveActivityPushJSON {
    /// Encodes ContentState for POST /sessions and golden-fixture tests.
    static func encodeContentState(_ state: TripReminderActivityAttributes.ContentState) throws -> Data {
        try JSONEncoder().encode(state)
    }

    /// Hex string for ActivityKit push token bytes.
    static func hexString(from data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// Sample tracking state used by server fixture tests (see live-activity-server/fixtures).
    /// Golden JSON: live-activity-server/fixtures/content-state-tracking.json
    static var sampleTrackingState: TripReminderActivityAttributes.ContentState {
        .tracking(
            routeLabel: "Union Station GO → Brampton GO",
            departureDate: Date(timeIntervalSince1970: 1_726_800_000),
            arrivalDate: Date(timeIntervalSince1970: 1_726_802_220),
            lineName: "Kitchener",
            lineCode: "KI",
            statusLabel: "On Time",
            statusDetail: nil,
            fromPlatformText: "Platform 13",
            toPlatformText: "Platform 2",
            isInMotion: false,
            atStationCode: "UN",
            atStationName: "Union Station GO",
            stopCodes: ["UN", "ET", "BR"],
            lastPassedIndex: -1,
            stopPlatforms: [
                "UN": "Platform 13",
                "ET": "Platform 4",
                "BR": "Platform 2"
            ]
        )
    }
}
