//
//  ServiceAlertsInboxFilter.swift
//  Go Transit-Tracker
//
//  Narrows the Service alerts inbox to the rider's favourites, one GO line,
//  one station, or one saved route. Matching reuses the same helpers as
//  favourite-alert notifications and trip alerts, so a filter shows exactly
//  what those features would treat as "affecting" that place.
//

import Foundation

/// What the rider follows, resolved once per render.
struct ServiceAlertFavourites: Equatable {
    var lineCodes: Set<String> = []
    var stationCodes: Set<String> = []
    var busNumbers: Set<String> = []
    /// Saved "FROM|TO" train routes.
    var routeKeys: [String] = []

    var isEmpty: Bool { lineCodes.isEmpty && stationCodes.isEmpty && busNumbers.isEmpty && routeKeys.isEmpty }

    @MainActor
    init(settings: AppSettings) {
        lineCodes = Set(settings.favoriteLineCodes.map { $0.uppercased() })
        stationCodes = Set(settings.favoriteStationCodes.map { $0.uppercased() })
        busNumbers = Set(AppSettings.normalizedBusNumbers(settings.favoriteBusNumbers))
        routeKeys = settings.favoriteRouteKeys
    }

    init(lineCodes: Set<String> = [], stationCodes: Set<String> = [], busNumbers: Set<String> = [], routeKeys: [String] = []) {
        self.lineCodes = lineCodes
        self.stationCodes = stationCodes
        self.busNumbers = busNumbers
        self.routeKeys = routeKeys
    }
}

enum ServiceAlertsInboxFilter: Hashable {
    case all
    case favourites
    case line(String)
    case station(String)
    /// Stop codes of a saved route.
    case route(from: String, to: String)

    // MARK: Persistence ("line:LW", "station:UN", "route:UN|OA")

    var storageValue: String {
        switch self {
        case .all: return ""
        case .favourites: return "favourites"
        case .line(let code): return "line:\(code)"
        case .station(let code): return "station:\(code)"
        case .route(let from, let to): return "route:\(from)|\(to)"
        }
    }

    init(storageValue: String) {
        let parts = storageValue.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count == 2 ? parts[1] : nil) {
        case ("favourites", nil): self = .favourites
        case ("line", let code?) where !code.isEmpty: self = .line(code)
        case ("station", let code?) where !code.isEmpty: self = .station(code)
        case ("route", let key?):
            let ends = key.split(separator: "|").map(String.init)
            self = ends.count == 2 ? .route(from: ends[0], to: ends[1]) : .all
        default: self = .all
        }
    }

    // MARK: Matching

    func matches(_ alert: ServiceAlert, favourites: ServiceAlertFavourites) -> Bool {
        switch self {
        case .all:
            return true
        case .favourites:
            return FavouriteAlertNotifier.matchesFavourites(alert, lines: favourites.lineCodes,
                    stations: favourites.stationCodes, buses: favourites.busNumbers)
                || favourites.routeKeys.contains { Self.route(fromKey: $0).map { $0.matches(alert, favourites: favourites) } ?? false }
        case .line(let code):
            return Self.taggedLineCodes(alert).contains(GOLine.find(code: code)?.code ?? code.uppercased())
        case .station(let code):
            let codes = Set([code.uppercased(), GOStation.scheduleStopCode(for: code).uppercased()])
            return !alert.indexedStopCodes().isDisjoint(with: codes)
        case .route(let fromCode, let toCode):
            guard let from = GOStation.station(forStopCode: fromCode),
                  let to = GOStation.station(forStopCode: toCode) else { return false }
            let lineCode = GORouteLineAlignment.effectiveLine(from: from, to: to, selectedLineCode: nil)
            return alert.applies(toLineCode: lineCode, lineName: GOLine.find(code: lineCode)?.name, from: from, to: to)
        }
    }

    func filter(_ alerts: [ServiceAlert], favourites: ServiceAlertFavourites) -> [ServiceAlert] {
        self == .all ? alerts : alerts.filter { matches($0, favourites: favourites) }
    }

    func filter(_ sections: [AlertsSection], favourites: ServiceAlertFavourites) -> [AlertsSection] {
        guard self != .all else { return sections }
        return sections.compactMap { section in
            let alerts = filter(section.alerts, favourites: favourites)
            return alerts.isEmpty ? nil : AlertsSection(id: section.id, title: section.title, alerts: alerts)
        }
    }

    /// Planned closures are per line: keep those on a line the filter covers.
    func includesClosure(onLine lineCode: String, favourites: ServiceAlertFavourites) -> Bool {
        let code = GOLine.normalizedCode(lineCode)
        func served(_ stopCode: String) -> [String] { GOStation.station(forStopCode: stopCode)?.lines ?? [] }
        func routeLines(_ from: String, _ to: String) -> Set<String> {
            Set(served(from).map { GOLine.normalizedCode($0) }).intersection(served(to).map { GOLine.normalizedCode($0) })
        }
        switch self {
        case .all:
            return true
        case .favourites:
            let routes = favourites.routeKeys.compactMap(Self.route(fromKey:))
            let lines = favourites.lineCodes.map { GOLine.normalizedCode($0) }
                + favourites.stationCodes.flatMap { served($0).map { GOLine.normalizedCode($0) } }
                + routes.flatMap { route -> [String] in
                    if case .route(let from, let to) = route { return Array(routeLines(from, to)) }
                    return []
                }
            return lines.contains(code)
        case .line(let selected):
            return GOLine.normalizedCode(selected) == code
        case .station(let stopCode):
            return served(stopCode).map { GOLine.normalizedCode($0) }.contains(code)
        case .route(let from, let to):
            return routeLines(from, to).contains(code)
        }
    }

    /// Lines GO tagged on the alert (what its line chips show). Unlike
    /// `indexedGOLineCodes()`, a line merely named in the text doesn't count:
    /// an Oakville station notice that mentions Milton is not a Milton alert.
    static func taggedLineCodes(_ alert: ServiceAlert) -> Set<String> {
        let raw = (alert.lines?.compactMap(\.code) ?? [])
            + (alert.affectedLines?.split(separator: ",").map(String.init) ?? [])
        return Set(raw.compactMap { GOLine.find(code: $0.trimmingCharacters(in: .whitespacesAndNewlines))?.code })
    }

    static func route(fromKey key: String) -> ServiceAlertsInboxFilter? {
        let parts = key.components(separatedBy: "|")
        guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return .route(from: parts[0], to: parts[1])
    }

    // MARK: Menu options

    /// GO lines named by at least one current alert, in the app's usual line order.
    static func lineOptions(for alerts: [ServiceAlert]) -> [GOLine] {
        let codes = alerts.reduce(into: Set<String>()) { $0.formUnion(taggedLineCodes($1)) }
        return GOLine.all.filter { codes.contains($0.code) }
    }

    /// Stations named by at least one current alert: favourites first, then by name.
    static func stationOptions(for alerts: [ServiceAlert], favouriteStationCodes: Set<String>,
                               resolve: (String) -> GOStation? = { GOStation.station(forStopCode: $0) }) -> [GOStation] {
        var seen = Set<String>()
        var stations: [GOStation] = []
        for code in alerts.flatMap({ $0.stops?.compactMap(\.code) ?? [] }) {
            guard let station = resolve(code), seen.insert(station.stopCode).inserted else { continue }
            stations.append(station)
        }
        return stations.sorted {
            let lhsFavourite = favouriteStationCodes.contains($0.stopCode.uppercased())
            let rhsFavourite = favouriteStationCodes.contains($1.stopCode.uppercased())
            if lhsFavourite != rhsFavourite { return lhsFavourite }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
