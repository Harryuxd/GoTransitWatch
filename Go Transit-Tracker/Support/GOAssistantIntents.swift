//
//  GOAssistantIntents.swift
//  Go Transit-Tracker
//
//  App Intents + Shortcuts phrases for Ask GO concrete actions and commuter workflows.
//  Reuses GOAssistantTools for live facts; provides rich Siri & Shortcuts card snippets.
//

import AppIntents
import Foundation
import SwiftUI

/// Shared notifications so the app can present specific surfaces from Shortcuts / Siri.
enum GOAssistantIntentsBridge {
    static let openAskNotification = Notification.Name("goassistant.openAsk")
    static let openAlertsNotification = Notification.Name("goassistant.openAlerts")
    static let openTransitMapNotification = Notification.Name("goassistant.openTransitMap")
    static let openStationNotification = Notification.Name("goassistant.openStation")
}

// MARK: - Station Entity

struct GOStationEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "GO Station")
    static var defaultQuery = GOStationEntityQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        let lines = GOStation.station(forStopCode: id)?.lines.compactMap { GOLine.find(code: $0)?.name }.joined(separator: " • ")
        let subtitle = (lines?.isEmpty == false) ? lines! : id
        return DisplayRepresentation(title: "\(name)", subtitle: "\(subtitle)")
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(station: GOStation) {
        self.id = station.stopCode
        self.name = station.name
    }
}

struct GOStationEntityQuery: EntityQuery, EntityStringQuery {
    @MainActor
    func entities(for identifiers: [GOStationEntity.ID]) async throws -> [GOStationEntity] {
        identifiers.compactMap { code in
            guard let station = GOStation.station(forStopCode: code) else { return nil }
            return GOStationEntity(station: station)
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [GOStationEntity] {
        let codes = [
            "UN", "EX", "OA", "BU", "AL", "HA", "PO",
            "PIN", "AJ", "WH", "OS",
            "BR", "BE", "MO", "GL", "KI",
            "RU", "AU", "BA",
            "UI", "MJ", "MI", "LS"
        ]
        return codes.compactMap { code in
            GOStation.station(forStopCode: code).map(GOStationEntity.init(station:))
        }
    }

    @MainActor
    func entities(matching string: String) async throws -> [GOStationEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return try await suggestedEntities() }
        return GOStation.all
            .filter {
                $0.name.lowercased().contains(needle)
                    || $0.stopCode.lowercased().contains(needle)
            }
            .prefix(12)
            .map(GOStationEntity.init(station:))
    }
}

// MARK: - Line Entity

struct GOLineEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "GO Line")
    static var defaultQuery = GOLineEntityQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(id) Line")
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(line: GOLine) {
        self.id = line.code
        self.name = line.name
    }
}

struct GOLineEntityQuery: EntityQuery, EntityStringQuery {
    @MainActor
    func entities(for identifiers: [GOLineEntity.ID]) async throws -> [GOLineEntity] {
        identifiers.compactMap { code in
            GOLine.find(code: code).map(GOLineEntity.init(line:))
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [GOLineEntity] {
        GOLine.all.map(GOLineEntity.init(line:))
    }

    @MainActor
    func entities(matching string: String) async throws -> [GOLineEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return try await suggestedEntities() }
        return GOLine.all
            .filter {
                $0.name.lowercased().contains(needle)
                    || $0.code.lowercased().contains(needle)
                    || $0.shortName.lowercased().contains(needle)
            }
            .map(GOLineEntity.init(line:))
    }
}

// MARK: - UP Express Direction Enum

enum UPExpressDirectionParam: String, AppEnum {
    case toPearson = "toPearson"
    case toUnion = "toUnion"

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "UP Direction")

    static var caseDisplayRepresentations: [UPExpressDirectionParam: DisplayRepresentation] = [
        .toPearson: DisplayRepresentation(title: "To Pearson Airport"),
        .toUnion: DisplayRepresentation(title: "To Union Station")
    ]
}

// MARK: - Intents

struct CheckCommuteIntent: AppIntent {
    static var title: LocalizedStringResource = "Check My Commute"
    static var description = IntentDescription("Check the next departure on your saved commute route.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        let settings = AppSettings.shared
        let fromCode = settings.lastFromStopCode ?? "OA"
        let toCode = settings.lastToStopCode ?? "UN"

        let fromName = GOStation.station(forStopCode: fromCode)?.contextMenuName ?? fromCode
        let toName = GOStation.station(forStopCode: toCode)?.contextMenuName ?? toCode

        let (dialog, items) = await GOAssistantTools.nextTripsDetailed(fromCode: fromCode, toCode: toCode, limit: 3)

        return .result(
            value: dialog,
            dialog: IntentDialog(stringLiteral: dialog),
            view: TripDepartureSnippetView(fromName: fromName, toName: toName, items: items)
        )
    }
}

struct NextGOTrainsIntent: AppIntent {
    static var title: LocalizedStringResource = "Next GO Trains"
    static var description = IntentDescription("Next trains from a GO station toward your destination (or Union).")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "From station")
    var fromStation: GOStationEntity

    @Parameter(title: "To station")
    var toStation: GOStationEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        let settings = AppSettings.shared
        let toCode = toStation?.id
            ?? GOAssistantTools.resolveStopCode(settings.lastToStopCode ?? "")
            ?? settings.lastToStopCode
            ?? "UN"

        let fromName = fromStation.name
        let toName = toStation?.name ?? GOStation.station(forStopCode: toCode)?.contextMenuName ?? "Union"

        let (dialog, items) = await GOAssistantTools.nextTripsDetailed(
            fromCode: fromStation.id,
            toCode: toCode,
            limit: 3
        )
        return .result(
            value: dialog,
            dialog: IntentDialog(stringLiteral: dialog),
            view: TripDepartureSnippetView(fromName: fromName, toName: toName, items: items)
        )
    }
}

struct CheckLineAlertsIntent: AppIntent {
    static var title: LocalizedStringResource = "Check Line Alerts"
    static var description = IntentDescription("Check active service alerts or delays for a GO Line.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Line")
    var line: GOLineEntity?

    @Parameter(title: "Station")
    var station: GOStationEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        let (dialog, titles) = await GOAssistantTools.alertsDetailed(
            lineCode: line?.id,
            stopCode: station?.id
        )
        let lineName = line?.name ?? station?.name ?? "GO Transit"
        return .result(
            value: dialog,
            dialog: IntentDialog(stringLiteral: dialog),
            view: LineAlertSnippetView(lineName: lineName, lineCode: line?.id, alerts: titles)
        )
    }
}

struct FindTrainPlatformIntent: AppIntent {
    static var title: LocalizedStringResource = "Find Train Platform"
    static var description = IntentDescription("Find the departure platform for an upcoming GO train.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Destination")
    var destination: GOStationEntity

    @Parameter(title: "At station")
    var atStation: GOStationEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        let originCode = atStation?.id ?? "UN"
        let originName = atStation?.name ?? "Union Station"
        let (dialog, platform, time, lineName) = await GOAssistantTools.platformLookup(
            destinationCode: destination.id,
            atStationCode: originCode
        )

        return .result(
            value: dialog,
            dialog: IntentDialog(stringLiteral: dialog),
            view: PlatformSnippetView(
                destinationName: destination.name,
                atStationName: originName,
                platform: platform,
                departureTime: time,
                lineName: lineName
            )
        )
    }
}

struct NextUPExpressIntent: AppIntent {
    static var title: LocalizedStringResource = "Next UP Express"
    static var description = IntentDescription("Check next UP Express airport departures between Union and Pearson.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Direction", default: .toPearson)
    var direction: UPExpressDirectionParam

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let (dialog, _, _) = await GOAssistantTools.nextUPExpress(toPearson: direction == .toPearson)
        return .result(value: dialog, dialog: IntentDialog(stringLiteral: dialog))
    }
}

struct SwapCommuteRouteIntent: AppIntent {
    static var title: LocalizedStringResource = "Swap Commute Direction"
    static var description = IntentDescription("Reverse your commute route origin and destination.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let settings = AppSettings.shared
        let oldFrom = settings.lastFromStopCode ?? "OA"
        let oldTo = settings.lastToStopCode ?? "UN"

        settings.lastFromStopCode = oldTo
        settings.lastToStopCode = oldFrom

        let fromName = GOStation.station(forStopCode: oldTo)?.contextMenuName ?? oldTo
        let toName = GOStation.station(forStopCode: oldFrom)?.contextMenuName ?? oldFrom
        let message = "Swapped commute direction. Your route is now \(fromName) to \(toName)."
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct StartCommuteTrackingIntent: AppIntent {
    static var title: LocalizedStringResource = "Track My Commute"
    static var description = IntentDescription("Start Live Activity tracking for the next train on your commute.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let settings = AppSettings.shared
        let fromCode = settings.lastFromStopCode ?? "OA"
        let toCode = settings.lastToStopCode ?? "UN"

        guard let fromStation = GOStation.station(forStopCode: fromCode),
              let toStation = GOStation.station(forStopCode: toCode) else {
            return .result(dialog: IntentDialog("Could not determine your commute stations. Open Go Transit to set your route."))
        }

        guard EntitlementManager.shared.hasAccess(to: .tracking) else {
            return .result(dialog: IntentDialog("Live train tracking requires GO Rider Pro. Open Go Transit to start your trial."))
        }

        do {
            let response = try await GOTransitService.shared.getNextService(stopCode: fromCode)
            let items = GOAssistantTools.flattenNextService(response.nextService, destinationHint: toCode)
            guard let first = items.first else {
                return .result(dialog: IntentDialog("No upcoming trains found from \(fromStation.contextMenuName) toward \(toStation.contextMenuName)."))
            }

            let now = Date()
            let payload = TripReminderPayload(
                id: "intent-\(first.id)-\(Int(now.timeIntervalSince1970))",
                routeLabel: "\(fromStation.contextMenuName) → \(toStation.contextMenuName)",
                fromCode: fromStation.stopCode,
                toCode: toStation.stopCode,
                fromName: fromStation.displayName,
                toName: toStation.displayName,
                departureDate: now.addingTimeInterval(300),
                arrivalDate: now.addingTimeInterval(2700),
                lineName: first.lineName,
                lineCode: first.lineCode,
                tripNumber: nil,
                platformText: first.platform,
                statusLabel: first.status.isEmpty ? "On time" : first.status,
                statusDetail: nil,
                mode: "train",
                stopCodes: [fromStation.stopCode, toStation.stopCode],
                isExpress: false
            )

            try await TrainTrackingManager.shared.startTracking(for: payload)
            return .result(dialog: IntentDialog("Started tracking the \(first.time) train from \(fromStation.contextMenuName) to \(toStation.contextMenuName). Check your Dynamic Island or Lock Screen."))
        } catch {
            return .result(dialog: IntentDialog("Could not start tracking: \(error.localizedDescription)"))
        }
    }
}

struct NearestGOStationIntent: AppIntent {
    static var title: LocalizedStringResource = "Nearest GO Station"
    static var description = IntentDescription("Find the closest GO Transit station to you.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let context = GOAssistantIntentContext.make()
        let text = GOAssistantTools.nearestStation(context: context)
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

struct GOStationAmenitiesIntent: AppIntent {
    static var title: LocalizedStringResource = "GO Station Amenities"
    static var description = IntentDescription("Parking and amenities at a GO station.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Station")
    var station: GOStationEntity

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = await GOAssistantTools.stationFacilities(stopCode: station.id)
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

struct OpenAskGOIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask GO"
    static var description = IntentDescription("Open Ask GO in Go train watch.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        NotificationCenter.default.post(name: GOAssistantIntentsBridge.openAskNotification, object: nil)
        return .result(dialog: IntentDialog("Opening Ask GO."))
    }
}

struct OpenStationDeparturesIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Station Departures"
    static var description = IntentDescription("Open the app to departures at a specific GO Station.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Station")
    var station: GOStationEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        NotificationCenter.default.post(
            name: GOAssistantIntentsBridge.openStationNotification,
            object: nil,
            userInfo: ["stopCode": station.id]
        )
        return .result(dialog: IntentDialog("Opening \(station.name) departures."))
    }
}

struct OpenAlertsIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Service Alerts"
    static var description = IntentDescription("Open active service alerts in Go Transit.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        NotificationCenter.default.post(name: GOAssistantIntentsBridge.openAlertsNotification, object: nil)
        return .result(dialog: IntentDialog("Opening GO Transit service alerts."))
    }
}

struct OpenTransitMapIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Transit Map"
    static var description = IntentDescription("Open the GO Transit rail network map.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        NotificationCenter.default.post(name: GOAssistantIntentsBridge.openTransitMapNotification, object: nil)
        return .result(dialog: IntentDialog("Opening GO Transit network map."))
    }
}

// MARK: - App Shortcuts Provider

struct GOAssistantShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CheckCommuteIntent(),
            phrases: [
                "Check my commute in \(.applicationName)",
                "Next train home in \(.applicationName)",
                "When is my train in \(.applicationName)",
                "My commute in \(.applicationName)",
            ],
            shortTitle: "Check Commute",
            systemImageName: "tram.fill"
        )
        AppShortcut(
            intent: StartCommuteTrackingIntent(),
            phrases: [
                "Track my commute in \(.applicationName)",
                "Track my train in \(.applicationName)",
                "Start tracking my train in \(.applicationName)",
            ],
            shortTitle: "Track Train",
            systemImageName: "location.fill.viewfinder"
        )
        AppShortcut(
            intent: NextGOTrainsIntent(),
            phrases: [
                "Next GO trains from \(\.$fromStation) in \(.applicationName)",
                "When is the next train from \(\.$fromStation) in \(.applicationName)",
            ],
            shortTitle: "Next trains",
            systemImageName: "clock.arrow.circlepath"
        )
        AppShortcut(
            intent: CheckLineAlertsIntent(),
            phrases: [
                "Check \(\.$line) alerts in \(.applicationName)",
                "Any delays on \(\.$line) in \(.applicationName)",
                "Service alerts on \(\.$line) with \(.applicationName)",
            ],
            shortTitle: "Line alerts",
            systemImageName: "exclamationmark.triangle.fill"
        )
        AppShortcut(
            intent: FindTrainPlatformIntent(),
            phrases: [
                "Find platform to \(\.$destination) in \(.applicationName)",
                "What platform for \(\.$destination) in \(.applicationName)",
                "Platform at Union for \(\.$destination) in \(.applicationName)",
            ],
            shortTitle: "Find Platform",
            systemImageName: "number.circle.fill"
        )
        AppShortcut(
            intent: SwapCommuteRouteIntent(),
            phrases: [
                "Swap commute in \(.applicationName)",
                "Reverse my commute in \(.applicationName)",
            ],
            shortTitle: "Swap Commute",
            systemImageName: "arrow.left.arrow.right"
        )
        AppShortcut(
            intent: NearestGOStationIntent(),
            phrases: [
                "Nearest GO station in \(.applicationName)",
                "Where is the nearest GO station in \(.applicationName)",
            ],
            shortTitle: "Nearest station",
            systemImageName: "location.fill"
        )
        AppShortcut(
            intent: GOStationAmenitiesIntent(),
            phrases: [
                "Parking at \(\.$station) with \(.applicationName)",
                "Amenities at \(\.$station) in \(.applicationName)",
            ],
            shortTitle: "Station amenities",
            systemImageName: "parkingsign"
        )
        AppShortcut(
            intent: OpenAskGOIntent(),
            phrases: [
                "Ask GO in \(.applicationName)",
                "Open Ask GO in \(.applicationName)",
            ],
            shortTitle: "Ask GO",
            systemImageName: "bubble.left.and.text.bubble.right.fill"
        )
        AppShortcut(
            intent: OpenAlertsIntent(),
            phrases: [
                "Open alerts in \(.applicationName)",
                "Show GO alerts in \(.applicationName)",
            ],
            shortTitle: "Show Alerts",
            systemImageName: "bell.badge.fill"
        )
    }
}

enum GOAssistantIntentContext {
    @MainActor
    static func make() -> GOAssistantContext {
        let settings = AppSettings.shared
        return GOAssistantContext(
            fromCode: settings.lastFromStopCode,
            toCode: settings.lastToStopCode,
            nearestCode: settings.lastFromStopCode
        )
    }
}
