//
//  ServiceAlert+ScopeLabel.swift
//  Go Transit-Tracker
//
//  Scope label for favourite service-alert notifications ("[Danforth] Elevator closures"),
//  so riders following several stations can tell which one an alert is about.
//  Mirrors live-activity-server/lib/alert-scope-label.ts; both run the cases in
//  Go Transit-TrackerTests/TestFixtures/alert_scope_labels.json.
//
//  The label shows what the alert covers (its stops, else its tagged line, else its
//  route). Favourites only decide which station or line is named first.
//

import Foundation

enum AlertScope: Equatable {
    case station(code: String, name: String, more: Int)
    case line(code: String, name: String)
    case route(code: String, more: Int)
}

nonisolated enum AlertScopeStationNames {
    /// Short names where the catalogue name is long or carries a suffix. Mirrors the
    /// server's `STATION_SHORT_NAMES`.
    static let shortNameOverrides: [String: String] = [
        "UN": "Union",
        "OS": "Oshawa",
        "HA": "Hamilton",
        "BR": "Brampton",
        "GL": "Guelph",
    ]

    /// Uses the bundled rail list (not the live catalogue, which can hold bus stops) so the
    /// set of "GO stations" matches the server's.
    private static let bundledNames: [String: String] = Dictionary(
        GOStation.bundled.map { ($0.stopCode.uppercased(), $0.name) },
        uniquingKeysWith: { first, _ in first }
    )

    static func catalogueName(for code: String) -> String? {
        bundledNames[code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()].map(stripSuffix)
    }

    /// Short name for a GO station code, or nil when the code is not a GO station.
    static func shortName(for code: String) -> String? {
        let key = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let override = shortNameOverrides[key] { return override }
        return catalogueName(for: key)
    }

    static func stripSuffix(_ name: String) -> String {
        var result = name.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" GO", " Station"] where result.lowercased().hasSuffix(suffix.lowercased()) {
            result = String(result.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
        }
        return result
    }
}

extension ServiceAlert {
    private static let labelLineNames: [String: String] = [
        "LW": "Lakeshore West", "LE": "Lakeshore East", "KI": "Kitchener", "MI": "Milton",
        "BR": "Barrie", "RH": "Richmond Hill", "ST": "Stouffville", "UP": "UP Express",
    ]

    private static func cleanCodes(_ codes: [String?]) -> [String] {
        var seen = Set<String>()
        return codes
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Listed stop codes in GO's order.
    var scopeStopCodes: [String] {
        (stops ?? []).compactMap { $0.code?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { !$0.isEmpty }
    }

    /// Train lines from GO's own `Lines` tags, in feed order (no text matches).
    var scopeTaggedLineCodes: [String] {
        Self.cleanCodes((lines ?? []).map { $0.code.map { $0.uppercased() == "GT" ? "KI" : $0 } })
            .filter { Self.labelLineNames[$0] != nil }
    }

    /// Bus route codes from GO's own `Lines` tags, in feed order.
    var scopeRouteCodes: [String] {
        Self.cleanCodes((lines ?? []).map(\.code))
            .filter { Self.labelLineNames[$0] == nil && $0 != "GT" && $0.range(of: #"^\d+[A-Z]?$"#, options: .regularExpression) != nil }
    }

    /// What the alert covers, independent of language. Nil when nothing usable is listed.
    func scope(favouriteStations: [String], favouriteLines: [String]) -> AlertScope? {
        let stopCodes = scopeStopCodes
        let stations = stopCodes.filter { AlertScopeStationNames.shortName(for: $0) != nil }
        if !stations.isEmpty {
            let followed = favouriteStations.map { $0.uppercased() }.first { stations.contains($0) }
            let lead = followed ?? stations[0]
            return .station(code: lead, name: AlertScopeStationNames.shortName(for: lead)!, more: stopCodes.count - 1)
        }
        let tagged = scopeTaggedLineCodes
        if !tagged.isEmpty {
            let followedLines = Set(favouriteLines.map { $0.uppercased() == "GT" ? "KI" : $0.uppercased() })
            let lead = tagged.first { followedLines.contains($0) } ?? tagged[0]
            return .line(code: lead, name: Self.labelLineNames[lead]!)
        }
        let routes = scopeRouteCodes
        if let first = routes.first { return .route(code: first, more: routes.count - 1) }
        return nil
    }

    /// Localized bracket text, e.g. "[Danforth +4]" or "[Route 41 +1]".
    static func formatScopeLabel(_ scope: AlertScope) -> String {
        let name: String
        let more: Int
        switch scope {
        case let .station(_, stationName, count): name = stationName; more = count
        case let .line(_, lineName): name = lineName; more = 0
        case let .route(code, count):
            name = String(localized: "Route \(code)", comment: "Bus route name inside a notification label, e.g. 'Route 41'. Keep the route number as-is.")
            more = count
        }
        if more > 0 {
            return String(localized: "[\(name) +\(more)]", comment: "Notification title label naming one station, line or route plus how many other stops it covers, e.g. '[Danforth +4]'. Keep the brackets short; never translate the name.")
        }
        return String(localized: "[\(name)]", comment: "Notification title label naming the station, line or route an alert is about, e.g. '[Union]'. Never translate the name.")
    }

    /// True when GO's own title already names the place the label would show.
    static func title(_ title: String, namesScope scope: AlertScope) -> Bool {
        let haystack = title.lowercased()
        var needles: [String] = []
        switch scope {
        case let .station(code, name, _):
            needles.append(name)
            if let catalogue = AlertScopeStationNames.catalogueName(for: code) { needles.append(catalogue) }
        case let .line(_, name): needles.append(name)
        case let .route(code, _): needles.append("route \(code)")
        }
        let normalize = { (value: String) in value.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let normalizedHaystack = normalize(haystack)
        return needles.contains { !$0.isEmpty && normalizedHaystack.contains(normalize($0)) }
    }

    /// Title for a single favourite alert: "[Label] GO title", or GO's title unchanged.
    func labelledPushTitle(favouriteStations: [String], favouriteLines: [String]) -> String {
        let base = pushDisplayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scope = scope(favouriteStations: favouriteStations, favouriteLines: favouriteLines),
              !Self.title(base, namesScope: scope) else { return base }
        return "\(Self.formatScopeLabel(scope)) \(base)"
    }

    /// Shared label for a batch, or nil unless every alert has the same scope.
    static func sharedBatchLabel(_ alerts: [ServiceAlert], favouriteStations: [String], favouriteLines: [String]) -> String? {
        let scopes = alerts.map { $0.scope(favouriteStations: favouriteStations, favouriteLines: favouriteLines) }
        guard let first = scopes.first, let scope = first, scopes.allSatisfy({ $0 == scope }) else { return nil }
        return formatScopeLabel(scope)
    }
}
