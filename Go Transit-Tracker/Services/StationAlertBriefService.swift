import Foundation

nonisolated enum StationAlertStatus: String, Sendable {
    case clear, notices, unavailable
    var title: String {
        switch self {
        case .clear: return String(localized: "No disruptions reported", comment: "Fresh official alerts contain no notices relevant to this station; not a guarantee of normal train service")
        case .notices: return String(localized: "Service notices", comment: "Official alerts contain notices relevant to the station")
        case .unavailable: return String(localized: "Live status data unavailable", comment: "Official station alert data is missing or out of date")
        }
    }
}

nonisolated struct StationAlertBriefSnapshot: Codable, Sendable {
    struct Brief: Codable, Sendable {
        let text: String
        let sourceIDs: [String]
        let source: String
        let generatedAt: String
    }
    let version: Int
    let stationCode: String
    let locale: String
    let status: String
    let alertCount: Int
    let sourceUpdatedAt: String?
    let fingerprint: String?
    let brief: Brief?

    func isFresh(at now: Date = Date()) -> Bool {
        guard let sourceUpdatedAt, let date = StationEventPerformance.date(sourceUpdatedAt) else { return false }
        let age = now.timeIntervalSince(date)
        return age >= -60 && age <= 180
    }
    func visibleStatus(at now: Date = Date()) -> StationAlertStatus {
        guard isFresh(at: now) else { return .unavailable }
        return StationAlertStatus(rawValue: status) ?? .unavailable
    }
}

actor StationAlertBriefService {
    static let shared = StationAlertBriefService()
    private var cache: [String: (Date, StationAlertBriefSnapshot)] = [:]
    private var pending: [String: Task<StationAlertBriefSnapshot?, Never>] = [:]

    nonisolated static func supportedLocale(_ identifier: String) -> String {
        let lower = identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        if lower.hasPrefix("fr") { return "fr-CA" }
        if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") { return "zh-Hant" }
        if lower.hasPrefix("zh") { return "zh-Hans" }
        if lower.hasPrefix("pa") { return "pa" }
        if lower.hasPrefix("es") { return "es-MX" }
        if lower.hasPrefix("hi") { return "hi" }
        return "en"
    }

    func fetch(code: String, locale: String) async -> StationAlertBriefSnapshot? {
        let code = code.uppercased(), locale = Self.supportedLocale(locale), key = "\(code)|\(locale)"
        if let (date, value) = cache[key], Date().timeIntervalSince(date) < 30, value.isFresh() { return value }
        if let existing = pending[key] { return await existing.value }
        let task = Task { await self.load(code: code, locale: locale, key: key) }
        pending[key] = task
        let value = await task.value
        pending[key] = nil
        return value
    }
    private func load(code: String, locale: String, key: String) async -> StationAlertBriefSnapshot? {
        do {
            guard let base = LiveActivityPushConfig.baseURL,
                  var components = URLComponents(url: base.appendingPathComponent("api/stations"), resolvingAgainstBaseURL: false) else { return nil }
            components.queryItems = [.init(name: "view", value: "brief"), .init(name: "code", value: code), .init(name: "locale", value: locale)]
            guard let url = components.url else { return nil }
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return cache[key]?.1 }
            let value = try JSONDecoder().decode(StationAlertBriefSnapshot.self, from: data)
            guard value.version == 1, value.stationCode == code, value.locale == locale else { return nil }
            if cache.count >= 128 { cache.removeAll(keepingCapacity: true) }
            cache[key] = (Date(), value)
            return value
        } catch { return cache[key]?.1 }
    }
}
