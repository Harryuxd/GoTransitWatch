//
//  PlannedClosuresStore.swift
//  Go Transit-Tracker
//
//  Upcoming GO train line closures parsed (server-side, a few times a day) from
//  GO's per-line construction-notice pages. These arrive weeks before the
//  schedule, GTFS or Metrolinx alerts carry them, so they're shown apart from
//  service alerts and labelled as notice-derived: details may still change.
//

import Combine
import Foundation

struct PlannedClosure: Codable, Identifiable, Hashable {
    struct Station: Codable, Hashable {
        let code: String?
        let name: String
    }
    struct Segment: Codable, Hashable {
        let from: Station
        let to: Station
        let stationCodes: [String]
    }

    let id: String
    let lineCode: String
    let lineName: String
    /// closure · partial · reduced · evening · adjustment (unknown values decode as adjustment).
    let kind: String
    /// Toronto civil dates, YYYY-MM-DD, inclusive.
    let startDate: String
    let endDate: String
    let heading: String
    let summary: String
    let segments: [Segment]
    let direction: String
    let noticeURL: String
    let stationsSource: String

    // MARK: Display

    var title: String {
        let stretch = segments.map { String(localized: "\($0.from.name) and \($0.to.name)", comment: "Two ends of a closed stretch. Do not translate station names.") }.joined(separator: String(localized: ", and ", comment: "Joins two closed stretches of a line. Keep the spaces."))
        switch kind {
        case "closure":
            return segments.isEmpty ? String(localized: "No \(lineName) trains", comment: "Planned closure text. Do not translate line or station names.") : String(localized: "No trains between \(stretch)", comment: "Planned closure text. Do not translate line or station names.")
        case "partial":
            return segments.isEmpty ? String(localized: "\(lineName) trains on part of the line only", comment: "Planned closure text. Do not translate line or station names.") : String(localized: "Trains only between \(stretch)", comment: "Planned closure text. Do not translate line or station names.")
        case "reduced":
            return segments.isEmpty ? String(localized: "Reduced \(lineName) service", comment: "Planned closure text. Do not translate line or station names.") : String(localized: "Reduced service between \(stretch)", comment: "Planned closure text. Do not translate line or station names.")
        case "evening":
            return String(localized: "Late-evening trains cancelled", comment: "Planned closure text. Do not translate line or station names.")
        default:
            return String(localized: "\(lineName) service changes planned", comment: "Planned closure text. Do not translate line or station names.")
        }
    }

    var directionLabel: String {
        direction == "both" ? String(localized: "both directions", comment: "Planned closure text. Do not translate line or station names.") : direction
    }

    var dateRangeLabel: String {
        guard let start = Self.civil(startDate), let end = Self.civil(endDate) else { return heading }
        let day = Self.dayFormatter
        if startDate == endDate { return day.string(from: start) }
        return "\(day.string(from: start)) – \(day.string(from: end))"
    }

    /// "Sat Dec 12 – Sun Dec 13 · both directions"
    var whenLabel: String {
        kind == "evening" ? dateRangeLabel : "\(dateRangeLabel) · \(directionLabel)"
    }

    var noticeLink: URL? { URL(string: noticeURL) }

    func isUpcoming(now: Date = Date()) -> Bool {
        guard let end = Self.civil(endDate) else { return false }
        return Self.calendar.compare(end, to: now, toGranularity: .day) != .orderedAscending
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        return calendar
    }()

    private static func civil(_ value: String) -> Date? {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("EEE MMM d")
        return formatter
    }()
}

private struct PlannedClosuresResponse: Codable {
    let available: Bool?
    let updatedAt: String?
    let closures: [PlannedClosure]
}

@MainActor
final class PlannedClosuresStore: ObservableObject {
    static let shared = PlannedClosuresStore()

    @Published private(set) var closures: [PlannedClosure] = []

    /// The server refreshes from gotransit.com ~3×/day; checking hourly is plenty.
    private static let freshTTL: TimeInterval = 3600
    private static let diskName = "planned-closures-v1.json"
    private var loadedAt: Date?
    private var inFlight: Task<Void, Never>?

    private init() {
        if let cached = Self.readDisk() {
            closures = cached.closures.filter { $0.isUpcoming() }
            loadedAt = cached.savedAt
        }
    }

    func closures(forLine code: String) -> [PlannedClosure] {
        closures.filter { $0.lineCode == code }
    }

    /// Fails soft: on any error the last good list stays on screen.
    func load(forceRefresh: Bool = false) async {
        if !forceRefresh, let loadedAt, Date().timeIntervalSince(loadedAt) < Self.freshTTL { return }
        if let inFlight { await inFlight.value; return }
        let task = Task { [weak self] in
            guard let self else { return }
            guard let url = LiveActivityPushConfig.baseURL?.appendingPathComponent("api/closures") else { return }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
                let decoded = try JSONDecoder().decode(PlannedClosuresResponse.self, from: data)
                // `available: false` means the server has no snapshot yet; keep what we have.
                guard decoded.available != false else { return }
                let upcoming = decoded.closures.filter { $0.isUpcoming() }
                self.closures = upcoming
                self.loadedAt = Date()
                Self.writeDisk(CachedClosures(closures: upcoming, savedAt: Date()))
            } catch {
                // Keep the cached list; the notice pages change slowly.
            }
        }
        inFlight = task
        await task.value
        inFlight = nil
    }

    // MARK: Disk cache

    private struct CachedClosures: Codable {
        let closures: [PlannedClosure]
        let savedAt: Date
    }

    private static var diskURL: URL? {
        try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent(diskName)
    }

    private static func readDisk() -> CachedClosures? {
        guard let url = diskURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CachedClosures.self, from: data)
    }

    private static func writeDisk(_ value: CachedClosures) {
        guard let url = diskURL, let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
