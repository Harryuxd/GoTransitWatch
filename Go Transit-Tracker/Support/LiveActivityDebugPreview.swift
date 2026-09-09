//
//  LiveActivityDebugPreview.swift
//  Go Transit-Tracker
//
//  DEBUG-only helpers to force Live Activity lock-screen phases on a real device
//  without waiting for trains. Settings → Developer → Live Activity phases.
//  Builds synthetic ContentState (dates, stop progress, platforms, status) that
//  match what liveActivityJourneyPhase / the bottom status strip expect.
//

#if DEBUG
import Foundation
import ActivityKit

/// Phases you can push onto the Lock Screen / Dynamic Island for visual QA.
enum LiveActivityDebugPhase: String, CaseIterable, Identifiable {
    case preDeparture
    case preDepartureDelayed
    case boardingAtOrigin
    case justDepartedOrigin
    case nextStop
    case atStation
    case arriving
    case arrived
    case cancelled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .preDeparture: return "Pre-departure"
        case .preDepartureDelayed: return "Pre-departure (delayed)"
        case .boardingAtOrigin: return "Boarding at origin (early)"
        case .justDepartedOrigin: return "Train departed origin"
        case .nextStop: return "Next stop"
        case .atStation: return "Arrived at station"
        case .arriving: return "Arriving"
        case .arrived: return "Arrived"
        case .cancelled: return "Cancelled"
        }
    }

    var detail: String {
        switch self {
        case .preDeparture:
            return "Lime strip · platform departure countdown · origin platform chip"
        case .preDepartureDelayed:
            return "Orange strip · delay secondary · lime platform chip"
        case .boardingAtOrigin:
            return "Lime · Boarding at Union · Departs in 5 min · origin platform"
        case .justDepartedOrigin:
            return "Lime · Train departed Union (Departed + At=UN lag) — not Arrived at"
        case .nextStop:
            return "Lime · Next stop + heading-stop platform"
        case .atStation:
            return "Lime · Arrived at {station} · next-stop platform"
        case .arriving:
            return "Lime · Arriving at destination"
        case .arrived:
            return "Lime · Arrived + dest name · dashes"
        case .cancelled:
            return "Coral strip · Train has been cancelled · warning icon · plain --"
        }
    }
}

/// Synthetic UN→BR tracking session used only by the DEBUG phase picker.
enum LiveActivityDebugFixture {
    static let sessionPrefix = "debug-la-phase-"

    static func make(_ phase: LiveActivityDebugPhase, now: Date = Date()) -> (
        attributes: TripReminderActivityAttributes,
        state: TripReminderActivityAttributes.ContentState
    ) {
        let stopCodes = ["UN", "BL", "WR", "BR"]
        let stopPlatforms = [
            "UN": "Platform 5",
            "BL": "Platform 2",
            "WR": "Platform 4",
            "BR": "Platform 3"
        ]
        let attributes = TripReminderActivityAttributes(
            sessionID: "\(sessionPrefix)\(phase.rawValue)",
            kind: .tracking,
            routeLabel: "Union → Brampton",
            fromCode: "UN",
            toCode: "BR",
            fromName: "Union Station",
            toName: "Brampton",
            lineName: "Kitchener",
            lineCode: "KT",
            tripNumber: "9999",
            fireDate: now
        )

        // `.tracking` requires lastPassedIndex before stopPlatforms (factory label order).
        let state: TripReminderActivityAttributes.ContentState
        switch phase {
        case .preDeparture:
            // Train not at platform yet — countdown only (no At=UN).
            state = .tracking(
                routeLabel: attributes.routeLabel,
                departureDate: now.addingTimeInterval(8 * 60),
                arrivalDate: now.addingTimeInterval(55 * 60),
                lineName: attributes.lineName,
                lineCode: attributes.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "5 & 6",
                toPlatformText: "3",
                isInMotion: nil,
                atStationCode: nil,
                atStationName: nil,
                stopCodes: stopCodes,
                lastPassedIndex: -1,
                stopPlatforms: stopPlatforms
            )

        case .preDepartureDelayed:
            state = .tracking(
                routeLabel: attributes.routeLabel,
                departureDate: now.addingTimeInterval(12 * 60),
                arrivalDate: now.addingTimeInterval(60 * 60),
                lineName: attributes.lineName,
                lineCode: attributes.lineCode,
                statusLabel: "Delayed",
                statusDetail: "+2m",
                fromPlatformText: "5",
                toPlatformText: "3",
                isInMotion: nil,
                atStationCode: nil,
                atStationName: nil,
                stopCodes: stopCodes,
                lastPassedIndex: -1,
                stopPlatforms: stopPlatforms
            )

        case .boardingAtOrigin:
            // Early at Union — boarding copy, not “Platform departure…”.
            state = .tracking(
                routeLabel: attributes.routeLabel,
                departureDate: now.addingTimeInterval(5 * 60),
                arrivalDate: now.addingTimeInterval(52 * 60),
                lineName: attributes.lineName,
                lineCode: attributes.lineCode,
                statusLabel: "Boarding",
                statusDetail: nil,
                fromPlatformText: "5 & 6",
                toPlatformText: "3",
                isInMotion: false,
                atStationCode: "UN",
                atStationName: "Union Station",
                stopCodes: stopCodes,
                lastPassedIndex: -1,
                stopPlatforms: stopPlatforms
            )

        case .justDepartedOrigin:
            // Reproduces the post-boarding flap: Departed + glance still At=UN stopped.
            state = .tracking(
                routeLabel: attributes.routeLabel,
                departureDate: now.addingTimeInterval(-90),
                arrivalDate: now.addingTimeInterval(50 * 60),
                lineName: attributes.lineName,
                lineCode: attributes.lineCode,
                statusLabel: "Departed",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: "3",
                isInMotion: false,
                atStationCode: "UN",
                atStationName: "Union Station",
                stopCodes: stopCodes,
                lastPassedIndex: -1,
                stopPlatforms: stopPlatforms
            )

        case .nextStop:
            // Left origin; next is Bloor; still several stops to Brampton.
            state = .tracking(
                routeLabel: attributes.routeLabel,
                departureDate: now.addingTimeInterval(-10 * 60),
                arrivalDate: now.addingTimeInterval(40 * 60),
                lineName: attributes.lineName,
                lineCode: attributes.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: "3",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                stopCodes: stopCodes,
                lastPassedIndex: 0,
                stopPlatforms: stopPlatforms
            )

        case .atStation:
            // Stopped at Weston (index 2) — lastPassed = 1 so “Arrived at Weston”.
            state = .tracking(
                routeLabel: attributes.routeLabel,
                departureDate: now.addingTimeInterval(-25 * 60),
                arrivalDate: now.addingTimeInterval(20 * 60),
                lineName: attributes.lineName,
                lineCode: attributes.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: "3",
                isInMotion: false,
                atStationCode: "WR",
                atStationName: "Weston",
                stopCodes: stopCodes,
                lastPassedIndex: 1,
                stopPlatforms: stopPlatforms
            )

        case .arriving:
            // Next spine stop is destination (lastPassed = count - 2).
            state = .tracking(
                routeLabel: attributes.routeLabel,
                departureDate: now.addingTimeInterval(-45 * 60),
                arrivalDate: now.addingTimeInterval(4 * 60),
                lineName: attributes.lineName,
                lineCode: attributes.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: "2",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                stopCodes: stopCodes,
                lastPassedIndex: stopCodes.count - 2,
                stopPlatforms: stopPlatforms
            )

        case .arrived:
            state = .tracking(
                routeLabel: attributes.routeLabel,
                departureDate: now.addingTimeInterval(-55 * 60),
                arrivalDate: now.addingTimeInterval(-2 * 60),
                lineName: attributes.lineName,
                lineCode: attributes.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: "2",
                isInMotion: false,
                atStationCode: "BR",
                atStationName: "Brampton",
                stopCodes: stopCodes,
                lastPassedIndex: stopCodes.count - 1,
                stopPlatforms: stopPlatforms
            )

        case .cancelled:
            state = .tracking(
                routeLabel: attributes.routeLabel,
                departureDate: now.addingTimeInterval(15 * 60),
                arrivalDate: now.addingTimeInterval(70 * 60),
                lineName: attributes.lineName,
                lineCode: attributes.lineCode,
                statusLabel: "Cancelled",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: nil,
                isInMotion: false,
                atStationCode: "UN",
                atStationName: "Union Station",
                stopCodes: stopCodes,
                lastPassedIndex: -1,
                stopPlatforms: stopPlatforms
            )
        }

        return (attributes, state)
    }
}
#endif
