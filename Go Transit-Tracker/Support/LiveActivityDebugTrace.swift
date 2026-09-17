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
}

enum LiveActivityDebugTrace {
    static func logSessionStart(sessionID: String, route: String) {
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(
                kind: .sessionStart,
                title: "Started tracking",
                detail: "\(sessionID)\n\(route)"
            )
        }
    }

    static func logSessionEnd(sessionID: String?, reason: String) {
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(
                kind: .sessionEnd,
                title: reason,
                detail: sessionID
            )
        }
    }

    static func logLocalRefresh(
        sessionID: String,
        statusLabel: String,
        statusDetail: String?,
        arrivalDate: Date,
        atStationCode: String?,
        lastPassedIndex: Int,
        isInMotion: Bool?
    ) {
        let arr = arrivalDate.formatted(date: .omitted, time: .shortened)
        let motion = isInMotion == true ? "moving" : (isInMotion == false ? "stopped" : "—")
        let detail = """
        status: \(statusLabel)\(statusDetail.map { " (\($0))" } ?? "")
        arrival: \(arr) · spine: \(lastPassedIndex)
        at: \(atStationCode ?? "—") · \(motion)
        session: \(sessionID.prefix(16))…
        """
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(
                kind: .localRefresh,
                title: "Local poll → LA update",
                detail: detail
            )
        }
    }

    static func logPushRegister(
        sessionID: String,
        success: Bool,
        httpStatus: Int?,
        skippedReason: String? = nil,
        tokenPrefix: String? = nil
    ) {
        let title: String
        let detail: String
        if let skippedReason {
            title = "Push register skipped"
            detail = skippedReason
        } else if success {
            title = "Push register OK"
            detail = "HTTP \(httpStatus ?? 0)\n\(sessionID.prefix(20))…\ntoken …\(tokenPrefix ?? "?")"
        } else {
            title = "Push register failed"
            var lines = ["HTTP \(httpStatus.map(String.init) ?? "—")", "\(sessionID.prefix(20))…"]
            if let skippedReason, !skippedReason.isEmpty {
                lines.append(skippedReason)
            }
            detail = lines.joined(separator: "\n")
        }
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(
                kind: .pushRegister,
                title: title,
                detail: detail
            )
        }
    }

    static func logPushUnregister(sessionID: String, error: String? = nil) {
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(
                kind: .pushUnregister,
                title: error == nil ? "Push unregister sent" : "Push unregister error",
                detail: error ?? sessionID
            )
        }
    }

    static func logLifecycle(_ message: String, detail: String? = nil) {
        Task { @MainActor in
            LiveActivityDebugTraceStore.shared.append(kind: .lifecycle, title: message, detail: detail)
        }
    }
}
#else
enum LiveActivityDebugTrace {
    static func logSessionStart(sessionID: String, route: String) {}
    static func logSessionEnd(sessionID: String?, reason: String) {}
    static func logLocalRefresh(
        sessionID: String,
        statusLabel: String,
        statusDetail: String?,
        arrivalDate: Date,
        atStationCode: String?,
        lastPassedIndex: Int,
        isInMotion: Bool?
    ) {}
    static func logPushRegister(
        sessionID: String,
        success: Bool,
        httpStatus: Int?,
        skippedReason: String? = nil,
        tokenPrefix: String? = nil
    ) {}
    static func logPushUnregister(sessionID: String, error: String? = nil) {}
    static func logLifecycle(_ message: String, detail: String? = nil) {}
}
#endif
