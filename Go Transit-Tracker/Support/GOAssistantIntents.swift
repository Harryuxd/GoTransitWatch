//
//  GOAssistantIntents.swift
//  Go Transit-Tracker
//
//  App Intents + Shortcuts phrases for Ask GO concrete actions (not free-form LLM).
//  Reuses GOAssistantTools for live facts; opens Trips Ask sheet when requested.
//  Shortcut phrases only reference AppEntity / no-parameter intents (App Intents rules).
//

import AppIntents
import Foundation

/// Shared notification so the app can present Ask GO from Shortcuts / Siri.
enum GOAssistantIntentsBridge {
    static let openAskNotification = Notification.Name("goassistant.openAsk")
}

// MARK: - Station entity (required for Siri phrase parameters)

struct GOStationEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "GO Station")
    static var defaultQuery = GOStationEntityQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(id)")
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

struct GOStationEntityQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [GOStationEntity.ID]) async throws -> [GOStationEntity] {
        identifiers.compactMap { code in
            guard let station = GOStation.station(forStopCode: code) else { return nil }
            return GOStationEntity(station: station)
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [GOStationEntity] {
        // Keep suggestions light for Siri — common hubs + recent route ends.
        let codes = ["UN", "BR", "MI", "OA", "AL", "OS", "KI", "LS"]
        return codes.compactMap { code in
            GOStation.station(forStopCode: code).map(GOStationEntity.init(station:))
        }
    }
}

extension GOStationEntityQuery: EntityStringQuery {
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

// MARK: - Intents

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

struct NextGOTrainsIntent: AppIntent {
    static var title: LocalizedStringResource = "Next GO Trains"
    static var description = IntentDescription("Next trains from a GO station toward your saved Trips destination (or Union).")
    static var openAppWhenRun: Bool = false

    /// Single phrase parameter (App Shortcuts allow only one parameter per phrase).
    @Parameter(title: "From station")
    var fromStation: GOStationEntity

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let settings = AppSettings.shared
        let toCode = GOAssistantTools.resolveStopCode(settings.lastToStopCode ?? "")
            ?? settings.lastToStopCode
            ?? "UN"
        let text = await GOAssistantTools.nextTrips(
            fromCode: fromStation.id,
            toCode: toCode,
            limit: 3
        )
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

struct GOAssistantShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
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
            intent: NextGOTrainsIntent(),
            phrases: [
                "Next GO trains from \(\.$fromStation) in \(.applicationName)",
                "When is the next train from \(\.$fromStation) in \(.applicationName)",
            ],
            shortTitle: "Next trains",
            systemImageName: "tram.fill"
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
