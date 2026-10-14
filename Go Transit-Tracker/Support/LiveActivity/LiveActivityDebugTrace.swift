//
//  LiveActivityDebugTrace.swift
//  Go Transit-Tracker
//
//  Ring buffer of Live Activity / push events for the DEBUG trace screen.
//

import Combine
import Foundation

#if DEBUG
@MainActor
final class LiveActivityDebugTraceStore: ObservableObject {
    static let shared = LiveActivityDebugTraceStore()

    struct Entry: Identifiable {
        let id = UUID()
        let date: Date
        let kind: Kind
        let title: String
        let detail: String?

        enum Kind: String {
            case sessionStart
            case sessionEnd
            case localRefresh
            case pushRegister
            case pushUnregister
            case lifecycle
        }
    }

    @Published private(set) var entries: [Entry] = []

    private let maxEntries = 100

    func append(kind: Entry.Kind, title: String, detail: String? = nil) {
        let entry = Entry(date: Date(), kind: kind, title: title, detail: detail)
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }

    /// Plain-text export for paste into bug reports / chat.
    func exportPlainText() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss z"

        var lines: [String] = [
            "GO transit watch — Live Activity trace",
            "Exported: \(formatter.string(from: Date()))",
            "Entries: \(entries.count)",
            "",
        ]

        if LiveActivityPushConfig.isConfigured, let host = LiveActivityPushConfig.baseURL?.host {
            lines.append("Push host: \(host)")
        } else {
            lines.append("Push host: (not configured)")
        }
        lines.append("")

        if entries.isEmpty {
            lines.append("(empty)")
            return lines.joined(separator: "\n")
        }

        for entry in entries {
            lines.append("[\(formatter.string(from: entry.date))] \(entry.kind.rawValue) — \(entry.title)")
            if let detail = entry.detail, !detail.isEmpty {
                for detailLine in detail.split(separator: "\n", omittingEmptySubsequences: false) {
                    lines.append("  \(detailLine)")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

#endif

/// Always-on instrumentation. Every call forwards to the production `DiagnosticsLog`
/// (Release + TestFlight, persisted, layer-tagged); in DEBUG it *also* feeds the
/// in-memory `LiveActivityDebugTraceStore` used by the on-device trace screen.
enum LiveActivityDebugTrace {
    static func logSessionStart(sessionID: String, route: String) {
        DiagLog.liveActivity("Started tracking — \(route)", detail: ["session": String(sessionID.prefix(16))])
        #if DEBUG
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(kind: .sessionStart, title: "Started tracking", detail: "\(sessionID)\n\(route)")
        }
        #endif
    }

    static func logSessionEnd(sessionID: String?, reason: String) {
        DiagLog.liveActivity("Ended tracking — \(reason)", detail: sessionID.map { ["session": String($0.prefix(16))] })
        #if DEBUG
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(kind: .sessionEnd, title: reason, detail: sessionID)
        }
        #endif
    }

    static func logLocalRefresh(
        sessionID: String,
        statusLabel: String,
        statusDetail: String?,
        departureDate: Date,
        arrivalDate: Date,
        atStationCode: String?,
        lastPassedIndex: Int,
        isInMotion: Bool?
    ) {
        let motion = isInMotion == true ? "moving" : (isInMotion == false ? "stopped" : "--")
        DiagLog.liveActivity(
            "Local poll → LA update",
            detail: [
                "status": statusLabel + (statusDetail.map { " (\($0))" } ?? ""),
                "at": atStationCode ?? "--",
                "spineIdx": "\(lastPassedIndex)",
                "motion": motion
            ]
        )
        #if DEBUG
        let dep = departureDate.formatted(date: .omitted, time: .shortened)
        let arr = arrivalDate.formatted(date: .omitted, time: .shortened)
        let detail = """
        status: \(statusLabel)\(statusDetail.map { " (\($0))" } ?? "")
        depart: \(dep) · arrival: \(arr) · spine: \(lastPassedIndex)
        at: \(atStationCode ?? "--") · \(motion)
        session: \(sessionID.prefix(16))…
        """
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(kind: .localRefresh, title: "Local poll → LA update", detail: detail)
        }
        #endif
    }

    static func logPushRegister(
        sessionID: String,
        success: Bool,
        httpStatus: Int?,
        skippedReason: String? = nil,
        tokenPrefix: String? = nil
    ) {
        if let skippedReason {
            DiagLog.push("Push register skipped — \(skippedReason)", level: .warn)
        } else if success {
            DiagLog.push("Push register OK", detail: ["http": "\(httpStatus ?? 0)", "token": "…\(tokenPrefix ?? "?")"])
        } else {
            var detail: [String: String] = ["http": httpStatus.map(String.init) ?? "--"]
            if let skippedReason, !skippedReason.isEmpty { detail["reason"] = skippedReason }
            DiagLog.push("Push register FAILED", level: .error, detail: detail)
        }
        #if DEBUG
        let title: String
        let detail: String
        if let skippedReason {
            title = "Push register skipped"; detail = skippedReason
        } else if success {
            title = "Push register OK"; detail = "HTTP \(httpStatus ?? 0)\n\(sessionID.prefix(20))…\ntoken …\(tokenPrefix ?? "?")"
        } else {
            title = "Push register failed"
            var lines = ["HTTP \(httpStatus.map(String.init) ?? "--")", "\(sessionID.prefix(20))…"]
            if let skippedReason, !skippedReason.isEmpty { lines.append(skippedReason) }
            detail = lines.joined(separator: "\n")
        }
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(kind: .pushRegister, title: title, detail: detail)
        }
        #endif
    }

    static func logPushUnregister(sessionID: String, error: String? = nil) {
        DiagLog.push(error == nil ? "Push unregister sent" : "Push unregister error", level: error == nil ? .info : .error, detail: error.map { ["err": $0] })
        #if DEBUG
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(kind: .pushUnregister, title: error == nil ? "Push unregister sent" : "Push unregister error", detail: error ?? sessionID)
        }
        #endif
    }

    static func logLifecycle(_ message: String, detail: String? = nil) {
        DiagLog.liveActivity(message, detail: detail.map { ["detail": $0] })
        #if DEBUG
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(kind: .lifecycle, title: message, detail: detail)
        }
        #endif
    }
}
