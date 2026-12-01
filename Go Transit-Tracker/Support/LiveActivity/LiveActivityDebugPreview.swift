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

/// Category for grouping debug phases in the Settings picker.
enum LiveActivityDebugCategory: String, CaseIterable, Identifiable {
    case milestones = "Journey Milestones"
    case delays = "Delays & Disruptions"
    case routesAndSpines = "Routes & Spines (Dots)"
    case busRoutes = "Bus Routes"
    case statusVariations = "Status Variations"

    var id: String { rawValue }
}

/// Phases you can push onto the Lock Screen / Dynamic Island for visual QA.
enum LiveActivityDebugPhase: String, CaseIterable, Identifiable {
    // MARK: - Journey Milestones
    case preDeparture
    case boardingAtOrigin
    case boardingDualPlatform
    case justDepartedOrigin
    case nextStop
    case atStation
    case arriving
    case arrived

    // MARK: - Delays & Disruptions
    case preDepartureDelayed
    case enRouteDelayed
    case holdingSevereDelay
    case cancelled

    // MARK: - Routes & Spines (Dots)
    case trip9130LakeshoreEast
    case trip9130Delayed
    case threeStopTrip
    case expressTrip
    case longCorridorKitchener
    case upExpressAirport

    // MARK: - Bus Routes
    case busBoarding
    case busEnRoute
    case busSplitBanner
    case busDelayed
    case busArriving
    case busArrived
    case busEndpointsOnly
    case trainToBusTransfer
    case trainToBusSecondLeg
    case unionTransferBoarding
    case unionTransferFirstLeg
    case unionTransferChange
    case unionTransferSecondLeg

    // MARK: - Status Variations
    case earlyEnRoute

    var id: String { rawValue }

    var category: LiveActivityDebugCategory {
        switch self {
        case .preDeparture, .boardingAtOrigin, .boardingDualPlatform, .justDepartedOrigin,
             .nextStop, .atStation, .arriving, .arrived:
            return .milestones
        case .preDepartureDelayed, .enRouteDelayed, .holdingSevereDelay, .cancelled:
            return .delays
        case .trip9130LakeshoreEast, .trip9130Delayed, .threeStopTrip, .expressTrip,
             .longCorridorKitchener, .upExpressAirport:
            return .routesAndSpines
        case .busBoarding, .busEnRoute, .busSplitBanner, .busDelayed, .busArriving, .busArrived,
             .busEndpointsOnly, .trainToBusTransfer, .trainToBusSecondLeg,
             .unionTransferBoarding, .unionTransferFirstLeg, .unionTransferChange, .unionTransferSecondLeg:
            return .busRoutes
        case .earlyEnRoute:
            return .statusVariations
        }
    }

    var title: String {
        switch self {
        // Milestones
        case .preDeparture: return "Pre-departure (on time)"
        case .boardingAtOrigin: return "Boarding at origin"
        case .boardingDualPlatform: return "Boarding · Shared platform (P9 & 10)"
        case .justDepartedOrigin: return "Train departed origin"
        case .nextStop: return "Next stop en route"
        case .atStation: return "Arrived at station (stopped)"
        case .arriving: return "Arriving at destination"
        case .arrived: return "Arrived at destination"

        // Delays
        case .preDepartureDelayed: return "Pre-departure · Delayed 12m"
        case .enRouteDelayed: return "En route · Delayed 18m"
        case .holdingSevereDelay: return "Holding mid-corridor · 35m delay"
        case .cancelled: return "Train cancelled"

        // Routes & Spines
        case .trip9130LakeshoreEast: return "Trip 9130 · Lakeshore East (8 dots)"
        case .trip9130Delayed: return "Trip 9130 · Lakeshore East (Delayed 12m)"
        case .threeStopTrip: return "3-station route (Center alignment)"
        case .expressTrip: return "2-station Express (Minimum dots)"
        case .longCorridorKitchener: return "12-station Corridor (Capped dots)"
        case .upExpressAirport: return "UP Express · Airport link"

        // Bus routes
        case .busBoarding: return "Bus 40 · Boarding (Gate 4)"
        case .busEnRoute: return "Bus 40 · En route"
        case .busSplitBanner: return "Bus 40 · Split banner (train style)"
        case .busDelayed: return "Bus 40 · Delayed 9m"
        case .busArriving: return "Bus 40 · Arriving at Pearson"
        case .busArrived: return "Bus 40 · Arrived"
        case .busEndpointsOnly: return "Bus 12 · No stop list (endpoints only)"
        case .trainToBusTransfer: return "Train → Bus · Transfer at Burlington"
        case .trainToBusSecondLeg: return "Train → Bus · Riding bus leg"
        case .unionTransferBoarding: return "Union transfer · Boarding at Aurora"
        case .unionTransferFirstLeg: return "Union transfer · On the Barrie train"
        case .unionTransferChange: return "Union transfer · Changing at Union"
        case .unionTransferSecondLeg: return "Union transfer · On the Kitchener train"

        // Variations
        case .earlyEnRoute: return "En route · Early (−2m)"
        }
    }

    var detail: String {
        switch self {
        // Milestones
        case .preDeparture:
            return "Lime strip · platform departure countdown · origin platform chip P5 & 6"
        case .boardingAtOrigin:
            return "Lime · Boarding at Union · Departs in 5 min · Platform 5 & 6"
        case .boardingDualPlatform:
            return "Lime · Boarding Platform 9 & 10 · tests wide dual platform badge"
        case .justDepartedOrigin:
            return "Lime · Train departed Union · transitional next-stop spine"
        case .nextStop:
            return "Lime · Next stop Bloor · 3 stops left · next platform chip"
        case .atStation:
            return "Lime · Arrived at Weston · train stopped at platform"
        case .arriving:
            return "Lime · Arriving at destination · 1 stop left · destination platform P2"
        case .arrived:
            return "Lime · Arrived at Brampton · trip completed"

        // Delays
        case .preDepartureDelayed:
            return "Dark ink strip · red delay secondary · yellow departure chip P5"
        case .enRouteDelayed:
            return "red banner · red clock times · yellow P9 & 10 chip · dark ink strip"
        case .holdingSevereDelay:
            return "Stopped at Bloor · 35 min severe delay · red styling"
        case .cancelled:
            return "Coral/red strip · Train cancelled · warning icon · plain --"

        // Routes & Spines
        case .trip9130LakeshoreEast:
            return "10 stations (UN→OS) · 4 passed, 4 ahead · Rouge Hill next · 8-dot spine"
        case .trip9130Delayed:
            return "8 dots · red delayed theme · Yellow P9 & 10 chip · Rouge Hill next"
        case .threeStopTrip:
            return "Union → Mimico (3 stations) · verifies centered train icon"
        case .expressTrip:
            return "Union → Oshawa non-stop · verifies 2+2 fallback spine"
        case .longCorridorKitchener:
            return "12 stations · tests capped 10-dot spine (5 left, 5 right)"
        case .upExpressAirport:
            return "Union → Pearson Airport · UP Express branding & airport terminal format"

        // Bus routes
        case .busBoarding:
            return "Hamilton GO Centre → Pearson · departs in 6 min · bus icon + G4 gate chip"
        case .busEnRoute:
            return "8 stops · 4 passed · Square One next · full stop names (not codes)"
        case .busSplitBanner:
            return "Dark board + lime Next stop / stops left bar — bus in train layout"
        case .busDelayed:
            return "Same corridor running 9 min late · delayed strip styling"
        case .busArriving:
            return "Renforth passed · Pearson Airport Terminal 1 next · 2 min out"
        case .busArrived:
            return "Arrived at Pearson Airport Terminal 1 · trip complete"
        case .busEndpointsOnly:
            return "Burlington → Niagara Falls · no stopping pattern · no stop count shown"
        case .trainToBusTransfer:
            return "Lakeshore West train done · waiting for Bus 12 at Burlington GO"
        case .trainToBusSecondLeg:
            return "Bus 12 leg underway · Fairview Mall next · Niagara Falls destination"
        case .unionTransferBoarding:
            return "Aurora → Brampton · Barrie train leaves in 34 min · navy card"
        case .unionTransferFirstLeg:
            return "Barrie leg underway · Downsview Park next · change at Union"
        case .unionTransferChange:
            return "At Union · Kitchener train leaves in 6 min · card turns green"
        case .unionTransferSecondLeg:
            return "Kitchener leg underway · 4 more stops until Brampton"

        // Variations
        case .earlyEnRoute:
            return "Lime strip · Running 2 minutes early · −2m chip"
        }
    }
}

/// Synthetic tracking session fixtures used by the DEBUG phase picker.
enum LiveActivityDebugFixture {
    static let sessionPrefix = "debug-la-phase-"

    static func make(_ phase: LiveActivityDebugPhase, now: Date = Date()) -> (
        attributes: TripReminderActivityAttributes,
        state: TripReminderActivityAttributes.ContentState
    ) {
        switch phase {
        // MARK: - Journey Milestones
        case .preDeparture:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(8 * 60),
                arrivalDate: now.addingTimeInterval(55 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "5 & 6",
                toPlatformText: "3",
                isInMotion: nil,
                atStationCode: nil,
                atStationName: nil,
                stopCodes: standardStopCodes,
                lastPassedIndex: -1,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        case .boardingAtOrigin:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(5 * 60),
                arrivalDate: now.addingTimeInterval(52 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "Boarding",
                statusDetail: nil,
                fromPlatformText: "5 & 6",
                toPlatformText: "3",
                isInMotion: false,
                atStationCode: "UN",
                atStationName: "Union Station",
                stopCodes: standardStopCodes,
                lastPassedIndex: -1,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        case .boardingDualPlatform:
            let attrs = TripReminderActivityAttributes(
                sessionID: "\(sessionPrefix)\(phase.rawValue)",
                kind: .tracking,
                routeLabel: "Union → Oshawa",
                fromCode: "UN",
                toCode: "OS",
                fromName: "Union Station",
                toName: "Oshawa GO",
                lineName: "Lakeshore East",
                lineCode: "LE",
                tripNumber: "9130",
                fireDate: now
            )
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(6 * 60),
                arrivalDate: now.addingTimeInterval(68 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "Boarding",
                statusDetail: nil,
                fromPlatformText: "9 & 10",
                toPlatformText: "1",
                isInMotion: false,
                atStationCode: "UN",
                atStationName: "Union Station",
                stopCodes: lakeshoreEastStopCodes,
                lastPassedIndex: -1,
                stopPlatforms: ["UN": "Platform 9 & 10", "OS": "Platform 1"]
            )
            return (attrs, state)

        case .justDepartedOrigin:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-90),
                arrivalDate: now.addingTimeInterval(50 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "Departed",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: "3",
                isInMotion: false,
                atStationCode: "UN",
                atStationName: "Union Station",
                stopCodes: standardStopCodes,
                lastPassedIndex: -1,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        case .nextStop:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-10 * 60),
                arrivalDate: now.addingTimeInterval(40 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: "3",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                nextStopCode: "BL",
                stopCodes: standardStopCodes,
                lastPassedIndex: 0,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        case .atStation:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-25 * 60),
                arrivalDate: now.addingTimeInterval(20 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: "3",
                isInMotion: false,
                atStationCode: "WR",
                atStationName: "Weston",
                stopCodes: standardStopCodes,
                lastPassedIndex: 1,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        case .arriving:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-45 * 60),
                arrivalDate: now.addingTimeInterval(4 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: "2",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                stopCodes: standardStopCodes,
                lastPassedIndex: standardStopCodes.count - 2,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        case .arrived:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-55 * 60),
                arrivalDate: now.addingTimeInterval(-2 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: "2",
                isInMotion: false,
                atStationCode: "BR",
                atStationName: "Brampton",
                stopCodes: standardStopCodes,
                lastPassedIndex: standardStopCodes.count - 1,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        // MARK: - Delays & Disruptions
        case .preDepartureDelayed:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(12 * 60),
                arrivalDate: now.addingTimeInterval(60 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "Delayed",
                statusDetail: "+12m delay",
                fromPlatformText: "5",
                toPlatformText: "3",
                isInMotion: nil,
                atStationCode: nil,
                atStationName: nil,
                stopCodes: standardStopCodes,
                lastPassedIndex: -1,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        case .enRouteDelayed:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-20 * 60),
                arrivalDate: now.addingTimeInterval(45 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "Delayed",
                statusDetail: "18 min delay",
                fromPlatformText: "9 & 10",
                toPlatformText: "3",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                nextStopCode: "WR",
                stopCodes: standardStopCodes,
                lastPassedIndex: 1,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        case .holdingSevereDelay:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-40 * 60),
                arrivalDate: now.addingTimeInterval(60 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "Delayed",
                statusDetail: "35 min delay",
                fromPlatformText: "5",
                toPlatformText: "3",
                isInMotion: false,
                atStationCode: "BL",
                atStationName: "Bloor",
                stopCodes: standardStopCodes,
                lastPassedIndex: 0,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        case .cancelled:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(15 * 60),
                arrivalDate: now.addingTimeInterval(70 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "Cancelled",
                statusDetail: nil,
                fromPlatformText: "5",
                toPlatformText: nil,
                isInMotion: false,
                atStationCode: "UN",
                atStationName: "Union Station",
                stopCodes: standardStopCodes,
                lastPassedIndex: -1,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)

        // MARK: - Routes & Spines (Dots)
        case .trip9130LakeshoreEast:
            let attrs = TripReminderActivityAttributes(
                sessionID: "\(sessionPrefix)\(phase.rawValue)",
                kind: .tracking,
                routeLabel: "Union → Oshawa",
                fromCode: "UN",
                toCode: "OS",
                fromName: "Union Station",
                toName: "Oshawa GO",
                lineName: "Lakeshore East",
                lineCode: "LE",
                tripNumber: "9130",
                fireDate: now
            )
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-35 * 60),
                arrivalDate: now.addingTimeInterval(28 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "9 & 10",
                toPlatformText: "1",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                nextStopCode: "RO",
                stopCodes: lakeshoreEastStopCodes,
                lastPassedIndex: 4, // Guildwood passed -> Rouge Hill is next (5 stops left)
                stopPlatforms: [
                    "UN": "Platform 9 & 10",
                    "RO": "Platform 1",
                    "OS": "Platform 1"
                ]
            )
            return (attrs, state)

        case .trip9130Delayed:
            let attrs = TripReminderActivityAttributes(
                sessionID: "\(sessionPrefix)\(phase.rawValue)",
                kind: .tracking,
                routeLabel: "Union → Oshawa",
                fromCode: "UN",
                toCode: "OS",
                fromName: "Union Station",
                toName: "Oshawa GO",
                lineName: "Lakeshore East",
                lineCode: "LE",
                tripNumber: "9130",
                fireDate: now
            )
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-35 * 60),
                arrivalDate: now.addingTimeInterval(40 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "Delayed",
                statusDetail: "12 min delay",
                fromPlatformText: "9 & 10",
                toPlatformText: "1",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                nextStopCode: "RO",
                stopCodes: lakeshoreEastStopCodes,
                lastPassedIndex: 4, // Guildwood passed
                stopPlatforms: [
                    "UN": "Platform 9 & 10",
                    "RO": "Platform 1",
                    "OS": "Platform 1"
                ]
            )
            return (attrs, state)

        case .threeStopTrip:
            let attrs = TripReminderActivityAttributes(
                sessionID: "\(sessionPrefix)\(phase.rawValue)",
                kind: .tracking,
                routeLabel: "Union → Mimico",
                fromCode: "UN",
                toCode: "MI",
                fromName: "Union Station",
                toName: "Mimico",
                lineName: "Lakeshore West",
                lineCode: "LW",
                tripNumber: "1017",
                fireDate: now
            )
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-8 * 60),
                arrivalDate: now.addingTimeInterval(12 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "4",
                toPlatformText: "2",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                nextStopCode: "EX",
                stopCodes: ["UN", "EX", "MI"],
                lastPassedIndex: 0,
                stopPlatforms: ["UN": "Platform 4", "EX": "Platform 1", "MI": "Platform 2"]
            )
            return (attrs, state)

        case .expressTrip:
            let attrs = TripReminderActivityAttributes(
                sessionID: "\(sessionPrefix)\(phase.rawValue)",
                kind: .tracking,
                routeLabel: "Union → Oshawa Express",
                fromCode: "UN",
                toCode: "OS",
                fromName: "Union Station",
                toName: "Oshawa GO",
                lineName: "Lakeshore East",
                lineCode: "LE",
                tripNumber: "9102",
                fireDate: now
            )
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-20 * 60),
                arrivalDate: now.addingTimeInterval(25 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "11",
                toPlatformText: "1",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                nextStopCode: "OS",
                stopCodes: ["UN", "OS"],
                lastPassedIndex: 0,
                stopPlatforms: ["UN": "Platform 11", "OS": "Platform 1"]
            )
            return (attrs, state)

        case .longCorridorKitchener:
            let attrs = TripReminderActivityAttributes(
                sessionID: "\(sessionPrefix)\(phase.rawValue)",
                kind: .tracking,
                routeLabel: "Union → Kitchener",
                fromCode: "UN",
                toCode: "KT",
                fromName: "Union Station",
                toName: "Kitchener GO",
                lineName: "Kitchener",
                lineCode: "KT",
                tripNumber: "3901",
                fireDate: now
            )
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-45 * 60),
                arrivalDate: now.addingTimeInterval(65 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "6",
                toPlatformText: "2",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                nextStopCode: "BR",
                stopCodes: kitchenerFullStopCodes,
                lastPassedIndex: 4, // Passed Malton, heading to Brampton
                stopPlatforms: ["UN": "Platform 6", "BR": "Platform 3", "KT": "Platform 2"]
            )
            return (attrs, state)

        case .upExpressAirport:
            let attrs = TripReminderActivityAttributes(
                sessionID: "\(sessionPrefix)\(phase.rawValue)",
                kind: .tracking,
                routeLabel: "Union → Pearson Airport",
                fromCode: "UN",
                toCode: "PA",
                fromName: "Union Station",
                toName: "Pearson Airport",
                lineName: "UP Express",
                lineCode: "UP",
                tripNumber: "UP01",
                fireDate: now
            )
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-12 * 60),
                arrivalDate: now.addingTimeInterval(13 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "On Time",
                statusDetail: nil,
                fromPlatformText: "UP Track",
                toPlatformText: "T1",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                nextStopCode: "WE",
                stopCodes: ["UN", "BL", "WE", "PA"],
                lastPassedIndex: 1, // Passed Bloor, heading to Weston
                stopPlatforms: ["UN": "UP Track", "PA": "Terminal 1"]
            )
            return (attrs, state)

        // MARK: - Bus Routes
        case .busBoarding:
            return route40(phase: phase, now: now, startOffset: 6, statusLabel: "On Time", statusDetail: nil)
        case .busEnRoute:
            return route40(phase: phase, now: now, startOffset: -40, statusLabel: "On Time", statusDetail: nil)
        case .busSplitBanner:
            // Same en-route Bus 40 data as .busEnRoute, but rendered in the train split
            // layout (dark board + lime Next stop / N stops left bar). Platforms populated
            // so the lime bar shows a real transitway bay chip.
            return route40(phase: phase, now: now, startOffset: -40, statusLabel: "On Time", statusDetail: nil,
                           stopPlatforms: route40SplitPlatforms, preferSplitBanner: true)
        case .busDelayed:
            return route40(phase: phase, now: now, startOffset: -31, statusLabel: "Delayed", statusDetail: "+9m delay")
        case .busArriving:
            return route40(phase: phase, now: now, startOffset: -73, statusLabel: "On Time", statusDetail: nil)
        case .busArrived:
            return route40(phase: phase, now: now, startOffset: -78, statusLabel: "On Time", statusDetail: nil)

        case .busEndpointsOnly:
            let leg = TripLiveActivityJourneyLeg(
                route: "12", mode: "bus", colorHex: GOBusRouteColor.fillHex(for: "12"),
                stopCodes: ["00177", "02408"],
                stopNames: ["Burlington GO", "Niagara Falls Bus Terminal"],
                stopTimes: [now.addingTimeInterval(-20 * 60), now.addingTimeInterval(62 * 60)],
                hasKnownStoppingPattern: false
            )
            return busFixture(phase: phase, now: now, routeLabel: "Burlington → Niagara Falls",
                              lineName: "Niagara Falls / Toronto", lineCode: "12", legs: [leg],
                              fromPlatformText: nil, toPlatformText: nil,
                              statusLabel: "On Time", statusDetail: nil)

        case .trainToBusTransfer, .trainToBusSecondLeg:
            let base: Double = phase == .trainToBusTransfer ? -40 : -62
            let train = leg(route: "LW", mode: "train",
                            colorHex: GOLine.find(code: "LW")?.color ?? "98002E", now: now, stops: [
                ("UN", "Union Station", base),
                ("EX", "Exhibition GO", base + 4),
                ("PO", "Port Credit GO", base + 18),
                ("OA", "Oakville GO", base + 27),
                ("BU", "Burlington GO", base + 36)
            ])
            let bus = leg(route: "12", mode: "bus", colorHex: GOBusRouteColor.fillHex(for: "12"), now: now, stops: [
                ("00177", "Burlington GO", base + 45),
                ("00820", "Fairview St. @ Maple Ave.", base + 54),
                ("02730", "Confederation GO", base + 63),
                ("02406", "Casablanca Blvd. @ QEW Park & Ride", base + 77),
                ("02402", "St. Catharines Fairview Mall", base + 102),
                ("02408", "Niagara Falls Bus Terminal", base + 127)
            ])
            return busFixture(phase: phase, now: now, routeLabel: "Union → Niagara Falls",
                              lineName: "Lakeshore West + Bus 12", lineCode: "12", legs: [train, bus],
                              fromPlatformText: "4", toPlatformText: nil,
                              statusLabel: "On Time", statusDetail: nil)

        case .unionTransferBoarding, .unionTransferFirstLeg, .unionTransferChange, .unionTransferSecondLeg:
            let base: Double = [.unionTransferBoarding: 34, .unionTransferFirstLeg: -25,
                                .unionTransferChange: -58, .unionTransferSecondLeg: -80][phase] ?? 0
            let barrie = leg(route: "BR", mode: "train", colorHex: GOLine.find(code: "BR")?.color ?? "003767", now: now, stops: [
                ("AU", "Aurora GO", base),
                ("KC", "King City GO", base + 8),
                ("MP", "Maple GO", base + 17),
                ("RU", "Rutherford GO", base + 22),
                ("DW", "Downsview Park GO", base + 35),
                ("UN", "Union Station GO", base + 54)
            ])
            let kitchener = leg(route: "KI", mode: "train", colorHex: GOLine.find(code: "KI")?.color ?? "00853E", now: now, stops: [
                ("UN", "Union Station GO", base + 64),
                ("BL", "Bloor GO", base + 71),
                ("WE", "Weston GO", base + 77),
                ("ET", "Etobicoke North GO", base + 84),
                ("MA", "Malton GO", base + 89),
                ("BE", "Bramalea GO", base + 95),
                ("BR", "Brampton Innovation District GO", base + 101)
            ])
            let (attrs, state) = busFixture(phase: phase, now: now, routeLabel: "Aurora → Brampton",
                                            lineName: "Barrie + Kitchener", lineCode: "BR", legs: [barrie, kitchener],
                                            fromPlatformText: "1", toPlatformText: nil,
                                            statusLabel: "Scheduled", statusDetail: nil)
            return (TripReminderActivityAttributes(
                sessionID: attrs.sessionID, kind: attrs.kind, routeLabel: attrs.routeLabel,
                fromCode: attrs.fromCode, toCode: attrs.toCode, fromName: attrs.fromName, toName: attrs.toName,
                lineName: attrs.lineName, lineCode: attrs.lineCode, tripNumber: "6806", fireDate: attrs.fireDate,
                mode: "train", journeyLegs: attrs.journeyLegs), state)

        // MARK: - Status Variations
        case .earlyEnRoute:
            let (attrs, _) = standardKitchener(phase: phase, now: now)
            let state = TripReminderActivityAttributes.ContentState.tracking(
                routeLabel: attrs.routeLabel,
                departureDate: now.addingTimeInterval(-18 * 60),
                arrivalDate: now.addingTimeInterval(25 * 60),
                lineName: attrs.lineName,
                lineCode: attrs.lineCode,
                statusLabel: "Early",
                statusDetail: "−2m",
                fromPlatformText: "5",
                toPlatformText: "3",
                isInMotion: true,
                atStationCode: nil,
                atStationName: nil,
                nextStopCode: "WR",
                stopCodes: standardStopCodes,
                lastPassedIndex: 1,
                stopPlatforms: standardStopPlatforms
            )
            return (attrs, state)
        }
    }

    // MARK: - Fixture Shared Constants
    private static let standardStopCodes = ["UN", "BL", "WR", "BR"]
    private static let standardStopPlatforms = [
        "UN": "Platform 5",
        "BL": "Platform 2",
        "WR": "Platform 4",
        "BR": "Platform 3"
    ]

    private static let lakeshoreEastStopCodes = [
        "UN", "DA", "SC", "EG", "GU", "RO", "PI", "AJ", "WH", "OS"
    ]

    private static let kitchenerFullStopCodes = [
        "UN", "BL", "WR", "ET", "MA", "BR", "MO", "GE", "AC", "GL", "RO", "KT"
    ]

    /// Synthetic trip used by Settings → Live Activity phases notification previews.
    static func debugTripPayload(now: Date = Date()) -> TripReminderPayload {
        TripReminderPayload(
            id: "debug-notification-trip",
            routeLabel: "Union → Brampton",
            fromCode: "UN",
            toCode: "BR",
            fromName: "Union Station",
            toName: "Brampton",
            departureDate: now.addingTimeInterval(-25 * 60),
            arrivalDate: now.addingTimeInterval(30 * 60),
            lineName: "Kitchener",
            lineCode: "KT",
            tripNumber: "9999",
            platformText: "Platform 8",
            statusLabel: "On Time",
            statusDetail: nil,
            mode: "train",
            stopCodes: standardStopCodes,
            isExpress: false
        )
    }

    /// Real route 40 eastbound pattern (Hamilton GO Centre → Pearson Airport), minutes
    /// relative to the first departure.
    /// Transitway bay chips for the Bus 40 split-banner variant so the lime bar shows a
    /// real "Next stop" platform chip (Square One is next in the en-route fixture).
    private static let route40SplitPlatforms: [String: String] = [
        "00132": "Bay 3",
        "02659": "Bay 1",
        "02661": "Bay 2"
    ]

    private static func route40(
        phase: LiveActivityDebugPhase,
        now: Date,
        startOffset: Double,
        statusLabel: String,
        statusDetail: String?,
        stopPlatforms: [String: String] = [:],
        preferSplitBanner: Bool = false
    ) -> (attributes: TripReminderActivityAttributes, state: TripReminderActivityAttributes.ContentState) {
        let pattern: [(code: String, name: String, minutes: Double)] = [
            ("00141", "Hamilton GO Centre", 0),
            ("00178", "King St. W. @ Dundurn St. N.", 8),
            ("00139", "Dundas St. @ Hwy. 407 Park & Ride", 26),
            ("02163", "Trafalgar Rd. @ Hwy. 407 Park & Ride", 38),
            ("00132", "Square One", 53),
            ("02659", "Dixie Transitway Station", 58),
            ("02661", "Renforth Transitway Station", 65),
            ("PA", "Pearson Airport Terminal 1", 75)
        ]
        let stops = pattern.map { (code: $0.code, name: $0.name, minutes: $0.minutes + startOffset) }
        let busLeg = leg(route: "40", mode: "bus", colorHex: GOBusRouteColor.fillHex(for: "40"), now: now, stops: stops)
        return busFixture(phase: phase, now: now, routeLabel: "Hamilton GO Centre → Pearson Airport",
                          lineName: "Hamilton / Richmond Hill", lineCode: "40", legs: [busLeg],
                          fromPlatformText: "4", toPlatformText: nil,
                          statusLabel: statusLabel, statusDetail: statusDetail,
                          stopPlatforms: stopPlatforms, preferSplitBanner: preferSplitBanner)
    }

    private static func leg(
        route: String,
        mode: String,
        colorHex: String,
        now: Date,
        stops: [(code: String, name: String, minutes: Double)]
    ) -> TripLiveActivityJourneyLeg {
        TripLiveActivityJourneyLeg(
            route: route, mode: mode, colorHex: colorHex,
            stopCodes: stops.map(\.code),
            stopNames: stops.map(\.name),
            stopTimes: stops.map { now.addingTimeInterval($0.minutes * 60) }
        )
    }

    private static func busFixture(
        phase: LiveActivityDebugPhase,
        now: Date,
        routeLabel: String,
        lineName: String,
        lineCode: String,
        legs: [TripLiveActivityJourneyLeg],
        fromPlatformText: String?,
        toPlatformText: String?,
        statusLabel: String,
        statusDetail: String?,
        stopPlatforms: [String: String] = [:],
        preferSplitBanner: Bool = false
    ) -> (attributes: TripReminderActivityAttributes, state: TripReminderActivityAttributes.ContentState) {
        let first = legs[0]
        let last = legs[legs.count - 1]
        let departure = first.departure ?? now
        let arrival = last.arrival ?? now.addingTimeInterval(60 * 60)
        let attrs = TripReminderActivityAttributes(
            sessionID: "\(sessionPrefix)\(phase.rawValue)",
            kind: .tracking,
            routeLabel: routeLabel,
            fromCode: first.stopCodes.first ?? "",
            toCode: last.stopCodes.last ?? "",
            fromName: first.boardingName,
            toName: last.alightingName,
            lineName: lineName,
            lineCode: lineCode,
            tripNumber: nil,
            fireDate: now,
            mode: "bus",
            journeyLegs: legs
        )
        let stopCodes = legs.flatMap(\.stopCodes)
        let stopTimes = legs.flatMap(\.stopTimes)
        let passed = stopTimes.indices.last { index in
            guard let time = stopTimes[index] else { return false }
            return time <= now
        } ?? -1
        var state = TripReminderActivityAttributes.ContentState.tracking(
            routeLabel: routeLabel,
            departureDate: departure,
            arrivalDate: arrival,
            lineName: lineName,
            lineCode: lineCode,
            statusLabel: now >= arrival ? "Arrived" : statusLabel,
            statusDetail: statusDetail,
            fromPlatformText: fromPlatformText,
            toPlatformText: toPlatformText,
            isInMotion: now >= departure && now < arrival,
            atStationCode: nil,
            atStationName: nil,
            stopCodes: stopCodes,
            lastPassedIndex: passed,
            stopPlatforms: stopPlatforms
        )
        if preferSplitBanner { state.preferSplitBanner = true }
        return (attrs, state)
    }

    private static func standardKitchener(
        phase: LiveActivityDebugPhase,
        now: Date
    ) -> (TripReminderActivityAttributes, [String]) {
        let attrs = TripReminderActivityAttributes(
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
        return (attrs, standardStopCodes)
    }
}

/// Sample tracked-train notifications for Settings → Developer → Live Activity phases.
enum TrackedTripDebugNotificationCategory: String, CaseIterable, Identifiable {
    case platforms = "Platforms"
    case delays = "Delays"
    case milestones = "Boarding, departure & arrival"
    case stops = "Stop announcements"
    case service = "Service alerts & skips"

    var id: String { rawValue }
}

enum TrackedTripDebugNotification: String, CaseIterable, Identifiable {
    case platformAssigned
    case platformChanged
    case delayPreDeparture
    case delayEnRoute
    case trainArrivedAtOrigin
    case trainDeparted
    case approachingStop
    case reachedStop
    case approachingDestination
    case arrivalWelcome
    case serviceAlert
    case stopSkip
    case unverifiedTrip

    var id: String { rawValue }

    var category: TrackedTripDebugNotificationCategory {
        switch self {
        case .platformAssigned, .platformChanged:
            return .platforms
        case .delayPreDeparture, .delayEnRoute:
            return .delays
        case .trainArrivedAtOrigin, .trainDeparted, .approachingDestination, .arrivalWelcome:
            return .milestones
        case .approachingStop, .reachedStop:
            return .stops
        case .serviceAlert, .stopSkip, .unverifiedTrip:
            return .service
        }
    }

    var menuTitle: String {
        switch self {
        case .platformAssigned: return "Platform assigned"
        case .platformChanged: return "Platform changed"
        case .delayPreDeparture: return "Delayed · before departure"
        case .delayEnRoute: return "Delayed · en route"
        case .trainArrivedAtOrigin: return "Train arrived at origin"
        case .trainDeparted: return "Train departed"
        case .approachingStop: return "Approaching intermediate stop"
        case .reachedStop: return "Arrived at intermediate stop"
        case .approachingDestination: return "Approaching destination"
        case .arrivalWelcome: return "Welcome & tap-off (arrived)"
        case .serviceAlert: return "Service alert on trip"
        case .stopSkip: return "Stop not served"
        case .unverifiedTrip: return "Can't confirm train"
        }
    }

    var menuSubtitle: String {
        switch self {
        case .platformAssigned: return "Platform 8 Assigned · Kitchener to Brampton"
        case .platformChanged: return "Platform Changed: Platform 9 · was Platform 8"
        case .delayPreDeparture: return "Delayed 12m · new departure & arrival times"
        case .delayEnRoute: return "Delayed 3m · new arrival at destination"
        case .trainArrivedAtOrigin: return "Train Arrived at Union · boarding in 5m"
        case .trainDeparted: return "En route to Brampton · ETA 7:36 PM"
        case .approachingStop: return "Approaching Bloor · next on Kitchener"
        case .reachedStop: return "Arrived at Weston · train stopped"
        case .approachingDestination: return "Approaching Brampton · your stop is next"
        case .arrivalWelcome: return "Welcome to Union · weather badge · PRESTO tap-off"
        case .serviceAlert: return "Time-sensitive corridor alert while tracking"
        case .stopSkip: return "Bloor not served on this trip"
        case .unverifiedTrip: return "GO isn't reporting this train right now"
        }
    }

    var notificationType: String {
        switch self {
        case .platformAssigned: return "platform_assigned"
        case .platformChanged: return "platform_changed"
        case .delayPreDeparture, .delayEnRoute: return "delay_update"
        case .trainArrivedAtOrigin: return "arrived_origin"
        case .trainDeparted: return "departed"
        case .approachingStop: return "approaching_stop"
        case .reachedStop: return "reached_stop"
        case .approachingDestination: return "approaching_dest"
        case .arrivalWelcome: return "arrived_dest"
        case .serviceAlert: return "service_alert"
        case .stopSkip: return "stop_skip"
        case .unverifiedTrip: return "unverified"
        }
    }

    func notificationCopy(payload: TripReminderPayload) -> (title: String, body: String) {
        switch self {
        case .platformAssigned:
            return (
                "Platform 8 Assigned",
                "\(payload.lineName) to \(payload.toName)\nDeparts from \(payload.fromName) at 5:12 PM."
            )
        case .platformChanged:
            return (
                "Platform Changed: Platform 9",
                "Changed from Platform 8 at \(payload.fromName).\nDeparts at 5:15 PM to \(payload.toName)."
            )
        case .delayPreDeparture:
            return (
                "Delayed 12m",
                "New Departure: UN 5:24 PM (12m late)\nNew Arrival: BR 6:08 PM (12m late)"
            )
        case .delayEnRoute:
            return (
                "Delayed 3m",
                "New Arrival: BR 7:36 PM (3m late)"
            )
        case .trainArrivedAtOrigin:
            return (
                "Train Arrived at Union Station",
                "Preparing for boarding at Union Station.\nExpected departure in 5m."
            )
        case .trainDeparted:
            return (
                "Train Departed",
                "En route to Brampton.\nEstimated arrival at 7:36 PM."
            )
        case .approachingStop:
            return ("Approaching Bloor", "Next stop on the \(payload.lineName).")
        case .reachedStop:
            return ("Arrived at Weston", "\(payload.lineName) train is now stopped at Weston.")
        case .approachingDestination:
            return ("Approaching Brampton", "Your stop is coming up next.")
        case .arrivalWelcome:
            return ("", "") // built async with weather in manager
        case .serviceAlert:
            return (
                "Kitchener line delay",
                "Delays between Union and Brampton due to track work. Allow extra time."
            )
        case .stopSkip:
            return (
                "Bloor not served",
                "Metrolinx marked Bloor as not stopping on your Kitchener trip."
            )
        case .unverifiedTrip:
            return (
                "Can't confirm your train",
                "GO isn't reporting the \(payload.lineName) 5:12 PM from \(payload.fromName) to \(payload.toName) right now. It may be cancelled or running off-schedule. Check GO Transit before you head out."
            )
        }
    }
}
#endif
