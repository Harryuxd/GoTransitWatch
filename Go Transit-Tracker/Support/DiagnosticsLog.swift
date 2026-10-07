//
//  DiagnosticsLog.swift
//  Go Transit-Tracker
//
//  Production-safe, layer-tagged diagnostics log. Unlike `LiveActivityDebugTrace`
//  (DEBUG-only, in-memory), this runs in Release/TestFlight, persists to the App
//  Group container so it survives relaunches, and tags every entry with the layer
//  it came from (API / APP / PUSH / …) so a pasted export shows whether an issue
//  is Metrolinx, our app logic, or the Vercel push path.
//
//  Design: append to an in-memory ring buffer under a lock (callable from any
//  actor/thread), mirror to Apple's unified log, and debounce-flush to disk.
//

import Foundation
import os

/// Where a diagnostic event originated. Rendered as the leading tag on each line.
enum DiagnosticCategory: String, Codable, CaseIterable, Sendable {
    case api = "API"          // Metrolinx Open Data API
    case app = "APP"          // App logic / decisions (e.g. Live Activity next-stop)
    case push = "PUSH"        // Vercel push server + APNs registration
    case liveActivity = "LA"  // Local Live Activity poll / lifecycle
    case location = "LOC"     // Location / geofencing
    case lifecycle = "LIFE"   // App / scene lifecycle

    var displayName: String {
        switch self {
        case .api: return "Metrolinx API"
        case .app: return "App logic"
        case .push: return "Vercel push"
        case .liveActivity: return "Live Activity"
        case .location: return "Location"
        case .lifecycle: return "Lifecycle"
        }
    }
}

enum DiagnosticLevel: String, Codable, Sendable {
    case info = "INFO"
    case warn = "WARN"
    case error = "ERR"
}

struct DiagnosticEntry: Codable, Identifiable, Sendable {
    let id: UUID
    let date: Date
    let category: DiagnosticCategory
    let level: DiagnosticLevel
    /// Optional trip number so a whole train can be filtered (e.g. "3818").
    let trip: String?
    let message: String
    /// Small ordered key/value context. Kept compact — no full payload bodies.
    let detail: [String: String]?

    init(
        date: Date,
        category: DiagnosticCategory,
        level: DiagnosticLevel,
        trip: String?,
        message: String,
        detail: [String: String]?
    ) {
        self.id = UUID()
        self.date = date
        self.category = category
        self.level = level
        self.trip = trip
        self.message = message
        self.detail = detail
    }
}

/// Thread-safe, persisted diagnostics store. `nonisolated` throughout so it can be
/// written from the API layer, Live Activity updater, push client, etc.
final class DiagnosticsStore: @unchecked Sendable {
    static let shared = DiagnosticsStore()

    private struct State {
        var entries: [DiagnosticEntry] = []
        var dirty = false
    }

    private let lock = OSAllocatedUnfairLock(initialState: State())
    private let maxEntries = 600
    private let ioQueue = DispatchQueue(label: "com.harryuxd.gotransittracker.diagnostics", qos: .utility)
    private let logger = Logger(subsystem: "com.harryuxd.gotransittracker", category: "diagnostics")

    private var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: SharedDefaults.appGroupID)?
            .appendingPathComponent("diagnostics.v1.json")
    }

    private init() {
        loadFromDisk()
    }

    // MARK: - Write

    func append(
        category: DiagnosticCategory,
        level: DiagnosticLevel,
        message: String,
        trip: String? = nil,
        detail: [String: String]? = nil
    ) {
        let entry = DiagnosticEntry(
            date: Date(),
            category: category,
            level: level,
            trip: trip,
            message: message,
            detail: detail
        )

        // Mirror to Apple's unified log (visible in Console.app / `log collect`).
        let tripTag = trip.map { " #\($0)" } ?? ""
        let line = "[\(category.rawValue)]\(tripTag) \(message)"
        switch level {
        case .info: logger.info("\(line, privacy: .public)")
        case .warn: logger.warning("\(line, privacy: .public)")
        case .error: logger.error("\(line, privacy: .public)")
        }

        let shouldFlush = lock.withLock { state -> Bool in
            state.entries.append(entry)
            if state.entries.count > maxEntries {
                state.entries.removeFirst(state.entries.count - maxEntries)
            }
            state.dirty = true
            // Flush periodically so a crash keeps most of the trail without
            // hammering disk on every API call.
            return state.entries.count % 12 == 0
        }
        if shouldFlush { flush() }
    }

    // MARK: - Read

    /// Newest first, for the viewer + export.
    func snapshot() -> [DiagnosticEntry] {
        lock.withLock { $0.entries.reversed() }
    }

    func clear() {
        lock.withLock { state in
            state.entries.removeAll()
            state.dirty = true
        }
        flush()
    }

    /// Force-persist the current buffer. Call on scenePhase background + before export.
    func flush() {
        guard let fileURL else { return }
        let (entries, wasDirty): ([DiagnosticEntry], Bool) = lock.withLock { state in
            defer { state.dirty = false }
            return (state.entries, state.dirty)
        }
        guard wasDirty else { return }
        ioQueue.async { [entries] in
            do {
                let data = try JSONEncoder().encode(entries)
                try data.write(to: fileURL, options: .atomic)
            } catch {
                self.logger.error("Diagnostics flush failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func loadFromDisk() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        if let decoded = try? JSONDecoder().decode([DiagnosticEntry].self, from: data) {
            lock.withLock { $0.entries = decoded }
        }
    }

    // MARK: - Export

    /// Self-contained plain-text export for pasting into a bug report / chat.
    func exportText(context: DiagnosticsContext = .current()) -> String {
        flush()
        let entries = snapshot()
        let stamp = DiagnosticsStore.exportFormatter.string(from: Date())

        var lines: [String] = [
            "GO transit watch — Diagnostics",
            "Exported: \(stamp)",
            "App: \(context.appVersion) (\(context.build)) · iOS \(context.osVersion) · \(context.deviceModel)",
            "Push: \(context.pushHost) · APNs \(context.apnsEnvironment)",
            "Entries: \(entries.count)",
            "Legend: API=Metrolinx · APP=app logic · PUSH=Vercel/APNs · LA=Live Activity",
            String(repeating: "-", count: 40),
            "",
        ]

        if entries.isEmpty {
            lines.append("(no events captured yet)")
            return lines.joined(separator: "\n")
        }

        for entry in entries {
            let time = DiagnosticsStore.exportFormatter.string(from: entry.date)
            let tripTag = entry.trip.map { " #\($0)" } ?? ""
            let level = entry.level == .info ? "" : " \(entry.level.rawValue)"
            lines.append("[\(time)] [\(entry.category.rawValue)]\(level)\(tripTag) \(entry.message)")
            if let detail = entry.detail, !detail.isEmpty {
                let rendered = detail
                    .sorted { $0.key < $1.key }
                    .map { "\($0.key)=\($0.value)" }
                    .joined(separator: " · ")
                lines.append("    \(rendered)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static let exportFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_CA_POSIX")
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()
}

/// Static, ergonomic entry points used across the codebase.
enum DiagLog {
    static func api(_ message: String, level: DiagnosticLevel = .info, trip: String? = nil, detail: [String: String]? = nil) {
        DiagnosticsStore.shared.append(category: .api, level: level, message: message, trip: trip, detail: detail)
    }

    static func app(_ message: String, level: DiagnosticLevel = .info, trip: String? = nil, detail: [String: String]? = nil) {
        DiagnosticsStore.shared.append(category: .app, level: level, message: message, trip: trip, detail: detail)
    }

    static func push(_ message: String, level: DiagnosticLevel = .info, trip: String? = nil, detail: [String: String]? = nil) {
        DiagnosticsStore.shared.append(category: .push, level: level, message: message, trip: trip, detail: detail)
    }

    static func liveActivity(_ message: String, level: DiagnosticLevel = .info, trip: String? = nil, detail: [String: String]? = nil) {
        DiagnosticsStore.shared.append(category: .liveActivity, level: level, message: message, trip: trip, detail: detail)
    }

    static func lifecycle(_ message: String, detail: [String: String]? = nil) {
        DiagnosticsStore.shared.append(category: .lifecycle, level: .info, message: message, detail: detail)
    }

    static func flush() { DiagnosticsStore.shared.flush() }
}

/// Environment context stamped into exports so a paste is self-contained.
struct DiagnosticsContext {
    let appVersion: String
    let build: String
    let osVersion: String
    let deviceModel: String
    let pushHost: String
    let apnsEnvironment: String

    /// App Group keys the app writes (via `publishPushEnvironment`) so this file
    /// stays free of app-only push types and can compile in the widget target.
    static let pushHostDefaultsKey = "diagnostics.pushHost.v1"
    static let apnsEnvDefaultsKey = "diagnostics.apnsEnv.v1"

    static func current() -> DiagnosticsContext {
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? "?"
        let build = (info?["CFBundleVersion"] as? String) ?? "?"

        #if DEBUG
        let apnsDefault = "sandbox"
        #else
        let apnsDefault = "production"
        #endif

        let defaults = SharedDefaults.userDefaults()
        let host = defaults.string(forKey: pushHostDefaultsKey) ?? "(not configured)"
        let apns = defaults.string(forKey: apnsEnvDefaultsKey) ?? apnsDefault

        return DiagnosticsContext(
            appVersion: version,
            build: build,
            osVersion: DiagnosticsContext.systemVersion(),
            deviceModel: DiagnosticsContext.model(),
            pushHost: host,
            apnsEnvironment: apns
        )
    }

    /// Called from the app (where `LiveActivityPushConfig` lives) so the export
    /// header and the widget-visible context can show the push host + APNs env.
    static func publishPushEnvironment(host: String?, apnsEnvironment: String) {
        let defaults = SharedDefaults.userDefaults()
        defaults.set(host ?? "(not configured)", forKey: pushHostDefaultsKey)
        defaults.set(apnsEnvironment, forKey: apnsEnvDefaultsKey)
    }

    private static func systemVersion() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    private static func model() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        let identifier = mirror.children.reduce(into: "") { partial, element in
            guard let value = element.value as? Int8, value != 0 else { return }
            partial.append(Character(UnicodeScalar(UInt8(value))))
        }
        return identifier.isEmpty ? "iOS device" : identifier
    }
}
