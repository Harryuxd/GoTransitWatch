import Foundation

nonisolated struct StationDirectionalPerformance: Codable, Sendable {
    struct Direction: Codable, Sendable, Identifiable {
        var id: String { destinationCode }
        let destinationCode: String
        let destinationName: String
        let totals: StationEventPerformance.Totals
    }
    struct Period: Codable, Sendable, Identifiable {
        let id: String
        let requestedDays: Int
        let observedDays: Int
        let unclassified: Int
        let directions: [Direction]
    }
    let version: Int
    let stationCode: String
    let updatedAt: String?
    let startedAt: String?
    let periods: [Period]
}

nonisolated struct StationEventPerformance: Codable, Sendable {
    struct Totals: Codable, Sendable {
        let count: Int
        let timed: Int
        let onTime: Int
        let late: Int
        let veryLate: Int
        let cancelled: Int
        let averageDelayMinutes: Double?
    }
    struct Recent: Codable, Sendable { let arrivals: Totals; let departures: Totals }
    struct Point: Codable, Sendable { let at: String; let kind: String; let delayMinutes: Double }
    struct Hour: Codable, Sendable { let hour: Int; let count: Double? }
    struct Period: Codable, Sendable, Identifiable {
        let id: String
        let coveredDays: Int
        let requestedDays: Int
        let arrivals: Totals
        let departures: Totals
        let hourly: [Hour]
    }
    let version: Int
    let stationCode: String
    let generatedAt: String
    let updatedAt: String?
    let startedAt: String?
    let recent: Recent
    let series: [Point]
    let periods: [Period]
    let comparisonDays: Int
    let normalHourly: [Hour]
    var directional: StationDirectionalPerformance? = nil

    var isStale: Bool {
        guard let updatedAt, let date = Self.date(updatedAt) else { return true }
        let age = Date().timeIntervalSince(date)
        return age > 180 || age < -60
    }
    static func date(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
}

actor StationEventPerformanceService {
    static let shared = StationEventPerformanceService()
    private var cache: [String: (Date, StationEventPerformance)] = [:]
    private var pending: [String: Task<StationEventPerformance?, Never>] = [:]

    func fetch(code: String) async -> StationEventPerformance? {
        let code = code.uppercased()
        if let (date, value) = cache[code], Date().timeIntervalSince(date) < 30 { return value }
        if let task = pending[code] { return await task.value }
        let task = Task { await self.load(code: code) }
        pending[code] = task
        let result = await task.value
        pending[code] = nil
        return result
    }
    private func diskURL(_ code: String) -> URL? {
        guard code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("station-events-v1-\(code).json")
    }
    private func load(code: String) async -> StationEventPerformance? {
        let disk = diskURL(code)
        do {
            guard let base = LiveActivityPushConfig.baseURL,
                  var components = URLComponents(url: base.appendingPathComponent("api/stations"), resolvingAgainstBaseURL: false) else { return fallback(code, disk) }
            components.queryItems = [.init(name: "code", value: code), .init(name: "view", value: "performance")]
            guard let url = components.url else { return fallback(code, disk) }
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return fallback(code, disk) }
            let value = try JSONDecoder().decode(StationEventPerformance.self, from: data)
            guard value.version == 1, value.stationCode == code else { return fallback(code, disk) }
            guard value.directional == nil || value.directional?.stationCode == code else { return fallback(code, disk) }
            cache[code] = (Date(), value)
            if let disk { try? data.write(to: disk, options: .atomic) }
            return value
        } catch { return fallback(code, disk) }
    }
    private func fallback(_ code: String, _ disk: URL?) -> StationEventPerformance? {
        if let (_, value) = cache[code] { return value }
        guard let disk, let data = try? Data(contentsOf: disk),
              let value = try? JSONDecoder().decode(StationEventPerformance.self, from: data),
              value.version == 1, value.stationCode == code else { return nil }
        return value
    }
}

#if DEBUG
extension StationEventPerformance {
    /// Deterministic UI-test data. Never selected by a normal or Release launch.
    static func stationPhotoFixture(code: String) -> StationEventPerformance {
        let now = Date()
        let iso = ISO8601DateFormatter()
        let totals = Totals(count: 13, timed: 13, onTime: 10, late: 2, veryLate: 1, cancelled: 0, averageDelayMinutes: 2.8)
        let recent = Totals(count: 3, timed: 3, onTime: 3, late: 0, veryLate: 0, cancelled: 0, averageDelayMinutes: 0)
        let hourly = (0..<24).map { Hour(hour: $0, count: $0 >= 5 && $0 <= 20 ? Double($0 == 7 ? 2 : 1) : 0) }
        return StationEventPerformance(version: 1, stationCode: code, generatedAt: iso.string(from: now),
            updatedAt: iso.string(from: now), startedAt: iso.string(from: now.addingTimeInterval(-86400 * 7)),
            recent: Recent(arrivals: recent, departures: recent),
            series: (0..<3).flatMap { index in ["arrival", "departure"].map { kind in
                Point(at: iso.string(from: now.addingTimeInterval(Double(index - 3) * 1800)), kind: kind, delayMinutes: 0)
            } },
            periods: ["today", "yesterday", "7days", "30days"].map { id in
                Period(id: id, coveredDays: id == "30days" ? 7 : 1, requestedDays: id == "30days" ? 30 : id == "7days" ? 7 : 1,
                       arrivals: totals, departures: totals, hourly: hourly)
            }, comparisonDays: 2, normalHourly: hourly,
            directional: StationDirectionalPerformance(version: 1, stationCode: code, updatedAt: iso.string(from: now), startedAt: iso.string(from: now),
                periods: ["today", "yesterday", "7days", "30days"].map { id in
                    .init(id: id, requestedDays: id == "30days" ? 30 : id == "7days" ? 7 : 1, observedDays: 1, unclassified: 0,
                        directions: [
                            .init(destinationCode: "UN", destinationName: "Union Station GO", totals: totals),
                            .init(destinationCode: code == "UN" ? "WR" : code, destinationName: "Outbound destination",
                                totals: Totals(count: 1, timed: 1, onTime: 1, late: 0, veryLate: 0, cancelled: 0, averageDelayMinutes: 0)),
                        ])
                }))
    }
}
#endif
