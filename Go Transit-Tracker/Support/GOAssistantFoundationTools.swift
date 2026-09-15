//
//  GOAssistantFoundationTools.swift
//  Go Transit-Tracker
//
//  Foundation Models `Tool` wrappers around GOAssistantTools. Only compiled when
//  FoundationModels is available (Apple Intelligence SDK). Tools return String
//  (PromptRepresentable) per the iOS 26 Tool protocol.
//

import Foundation
#if canImport(FoundationModels)
import FoundationModels

/// Shared mutable context the tools read when the model calls them.
@MainActor
final class GOAssistantToolContextBox: @unchecked Sendable {
    var context: GOAssistantContext

    init(context: GOAssistantContext) {
        self.context = context
    }
}

@available(iOS 26.0, *)
struct NearestStationTool: Tool {
    let name = "nearestGOStation"
    let description = "Returns the rider’s nearest GO station from location context."
    let box: GOAssistantToolContextBox

    @Generable
    struct Arguments {
        @Guide(description: "Unused; pass an empty string")
        var unused: String
    }

    func call(arguments: Arguments) async throws -> String {
        _ = arguments
        return await MainActor.run {
            GOAssistantTools.nearestStation(context: box.context)
        }
    }
}

@available(iOS 26.0, *)
struct NextTripsTool: Tool {
    let name = "nextGOTrips"
    let description = "Live next departures from a GO origin toward a destination (codes or names)."
    let box: GOAssistantToolContextBox

    @Generable
    struct Arguments {
        @Guide(description: "Origin station name or stop code. Empty uses the Trips FROM station.")
        var fromStation: String?
        @Guide(description: "Destination station name or stop code. Empty uses the Trips TO station.")
        var toStation: String?
        @Guide(description: "Max trips to return (1-5)")
        var limit: Int?
    }

    func call(arguments: Arguments) async throws -> String {
        let fromRaw = arguments.fromStation?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let toRaw = arguments.toStation?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let (from, to, limit) = await MainActor.run { () -> (String?, String?, Int) in
            let resolvedFrom = GOAssistantTools.resolveStopCode(fromRaw.isEmpty ? (box.context.fromCode ?? "") : fromRaw)
                ?? box.context.fromCode
            let resolvedTo = GOAssistantTools.resolveStopCode(toRaw.isEmpty ? (box.context.toCode ?? "") : toRaw)
                ?? box.context.toCode
            return (resolvedFrom, resolvedTo, max(1, min(arguments.limit ?? 3, 5)))
        }
        guard let from, let to else {
            return "Need both FROM and TO stations. Ask the rider to set Trips or name two stations."
        }
        return await GOAssistantTools.nextTrips(fromCode: from, toCode: to, limit: limit)
    }
}

@available(iOS 26.0, *)
struct StationFacilitiesTool: Tool {
    let name = "stationFacilities"
    let description = "Parking and amenities for a GO station (codes or name)."

    @Generable
    struct Arguments {
        @Guide(description: "Station name or stop code")
        var station: String
    }

    func call(arguments: Arguments) async throws -> String {
        let code = await MainActor.run {
            GOAssistantTools.resolveStopCode(arguments.station)
        }
        guard let code else {
            return "Unknown station “\(arguments.station)”. Try a GO name like Union or Brampton."
        }
        return await GOAssistantTools.stationFacilities(stopCode: code)
    }
}

@available(iOS 26.0, *)
struct ServiceAlertsTool: Tool {
    let name = "serviceAlerts"
    let description = "Current GO service alerts, optionally filtered by line code or station."

    @Generable
    struct Arguments {
        @Guide(description: "Optional line code e.g. KI, LW, LE")
        var lineCode: String?
        @Guide(description: "Optional station name or code")
        var station: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let stop = await MainActor.run { () -> String? in
            guard let station = arguments.station, !station.isEmpty else { return nil }
            return GOAssistantTools.resolveStopCode(station)
        }
        return await GOAssistantTools.alertsSummary(
            lineCode: arguments.lineCode,
            stopCode: stop
        )
    }
}

@available(iOS 26.0, *)
struct LinesServingTool: Tool {
    let name = "linesServingStation"
    let description = "Which GO lines serve a station."

    @Generable
    struct Arguments {
        @Guide(description: "Station name or stop code")
        var station: String
    }

    func call(arguments: Arguments) async throws -> String {
        let code = await MainActor.run {
            GOAssistantTools.resolveStopCode(arguments.station)
        }
        guard let code else {
            return "Unknown station “\(arguments.station)”."
        }
        return await MainActor.run {
            GOAssistantTools.linesServing(stopCode: code)
        }
    }
}

@available(iOS 26.0, *)
enum GOAssistantFoundationSessionFactory {
    static let instructionsText = """
    You are Ask GO — a practical GO Transit ride helper inside Go train watch (not a chatty chatbot).
    Lead with the rider’s next step: which station to board, which train, or the closest alternate when there’s no one-seat ride.
    Reply in at most 3 short sentences. Use only FACTS / tools for times and stations.
    If FACTS include alternate stations or a Union transfer ACTION, say that clearly — never stop at “no trains.”
    Do NOT volunteer parking, amenities, washrooms, Zipcar, or elevator alerts unless asked.
    If FACTS include trains for tomorrow / a clock time, use that window — never say “right now” when they asked for later.
    The app already shows live train cards — briefly confirm; don’t paste a long schedule.
    When the user names a station (even with typos), tools resolve Bramalea, Exhibition, Brampton, Union, etc.
    NEVER say a GO station is unrecognized or swap stations when tools/FACTS already resolved them.
    Do not claim to be Metrolinx or sell tickets.
    """

    @MainActor
    static func makeSession(box: GOAssistantToolContextBox) -> LanguageModelSession {
        LanguageModelSession(
            tools: [
                NearestStationTool(box: box),
                NextTripsTool(box: box),
                StationFacilitiesTool(),
                ServiceAlertsTool(),
                LinesServingTool(),
            ],
            instructions: Instructions(instructionsText)
        )
    }
}
#endif
