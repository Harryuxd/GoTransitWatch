//
//  ShellRouteSearch.swift
//  Go Transit-Tracker
//
//  Shared route picking rules for the V2 Search tab and My Trips discover
//  empty state: valid TO stations (shared line / corridor), Metrolinx-popular
//  lines & stations, and loading the next trip for a from→to pair.
//

import Foundation
import CoreLocation

enum ShellRouteSearch {
    /// Metrolinx “most popular” GO train lines (2024 ridership story).
    static let popularLineCodes: [String] = ["LW", "LE", "KI", "BR", "MI"]

    /// Metrolinx “most popular” stations (stop codes).
    static let popularStationCodes: [String] = ["UN", "CL", "OA", "BE", "MO"]

    /// Suggested Union → station corridors for discover / frequently used.
    static var popularRouteKeys: [String] {
        [("UN", "CL"), ("UN", "OA"), ("UN", "BE"), ("UN", "MO")]
            .map { "\($0.0)|\($0.1)" }
    }

    static func sortedStations(userLocation: CLLocation? = nil, preferNearby: Bool = false) -> [GOStation] {
        if preferNearby, let userLocation {
            return GOStation.sortedByDistance(GOStation.all, from: userLocation)
        }
        return GOStation.sortedAlphabetically(GOStation.all)
    }

    /// FROM menu: all stations A–Z (or closest first), or corridor order when a line is selected.
    static func sortedFromStations(
        lineScopeCode: String?,
        userLocation: CLLocation? = nil,
        preferNearby: Bool = false
    ) -> [GOStation] {
        guard let lineScopeCode else {
            return sortedStations(userLocation: userLocation, preferNearby: preferNearby)
        }
        let list = GOStation.stationsAlongLine(lineScopeCode)
        if preferNearby, let userLocation {
            return GOStation.sortedByDistance(list, from: userLocation)
        }
        return list
    }

    /// TO stations: those sharing a corridor with `from` (same rules as Trips /
    /// commute routine), then — unless a line is selected — stations on other
    /// lines, reached by changing trains at Union.
    static func validDestinations(
        from: GOStation,
        lineScopeCode: String? = nil,
        userLocation: CLLocation? = nil,
        preferNearby: Bool = false
    ) -> [GOStation] {
        var list: [GOStation]
        if let lineScopeCode {
            list = GOStation.stationsAlongLine(lineScopeCode)
                .filter { $0.stopCode != from.stopCode }
        } else if let primaryLine = GORouteLineAlignment.primaryLine(for: from) {
            list = GOStation.stationsAlongLine(primaryLine)
                .filter { $0.stopCode != from.stopCode }
        } else {
            let filtered = GOStation.all.filter { station in
                guard station.stopCode != from.stopCode else { return false }
                return !GORouteLineAlignment.sharedLines(between: from, and: station).isEmpty
            }
            list = GOStation.sortedAlphabetically(filtered)
        }
        if lineScopeCode == nil {
            list += GOStation.sortedAlphabetically(GOStation.all.filter {
                GORouteLineAlignment.connectsViaUnion(from, $0)
            })
        }
        if preferNearby, let userLocation {
            return GOStation.sortedByDistance(list, from: userLocation)
        }
        return list
    }

    /// Keeps TO on a line FROM serves when the rider changes origin.
    static func alignedDestination(
        from: GOStation,
        currentTo: GOStation,
        lineScopeCode: String? = nil,
        preferredFallback: GOStation? = nil
    ) -> GOStation {
        if let lineScopeCode {
            let normalized = GORouteLineAlignment.normalizedToStation(currentTo, from: from, lineCode: lineScopeCode)
            if normalized.stopCode != from.stopCode {
                return normalized
            }
        }
        return alignedDestination(from: from, currentTo: currentTo, preferredFallback: preferredFallback)
    }

    /// Finds the most recent destination counterpart for `station` from recent and favorite routes.
    @MainActor
    static func fallbackStationFromUserHistory(
        for station: GOStation,
        settings: AppSettings? = nil
    ) -> GOStation? {
        let settings = settings ?? .shared
        let candidateKeys = settings.recentRouteKeys + settings.favoriteRouteKeys
        for key in candidateKeys {
            let parts = key.components(separatedBy: "|")
            guard parts.count >= 2 else { continue }
            let fromCode = parts[0]
            let toCode = parts[1]

            if fromCode == station.stopCode, toCode != station.stopCode {
                if let counterpart = GOStation.station(forStopCode: toCode),
                   !GORouteLineAlignment.sharedLines(between: station, and: counterpart).isEmpty {
                    return counterpart
                }
            } else if toCode == station.stopCode, fromCode != station.stopCode {
                if let counterpart = GOStation.station(forStopCode: fromCode),
                   !GORouteLineAlignment.sharedLines(between: station, and: counterpart).isEmpty {
                    return counterpart
                }
            }
        }
        return nil
    }

    /// Sensible fallback destination when departing from Union Station without prior history.
    static func defaultDestinationForUnion(excludingStop: String = "UN") -> GOStation {
        let hubCodes = ["BR", "OA", "CL", "BE", "AJ", "OS"]
        for code in hubCodes where code != excludingStop {
            if let station = GOStation.station(forStopCode: code) {
                return station
            }
        }
        return GOStation.bundled.first { $0.stopCode != excludingStop } ?? .union
    }

    /// When FROM is chosen on “All lines”, adopt the station’s line (or the sole shared line with TO).
    static func inferredLineScopeAfterPickingFrom(
        station: GOStation,
        currentTo: GOStation,
        currentLineScope: String?
    ) -> String? {
        guard currentLineScope == nil else { return currentLineScope }
        return GORouteLineAlignment.effectiveLine(
            from: station,
            to: currentTo,
            selectedLineCode: nil
        )
    }

    /// Realigns a from/to pair when the rider picks a GO line filter (Home / Trips).
    static func routeAfterApplyingLineScope(
        lineCode: String,
        from: GOStation,
        to: GOStation
    ) -> (from: GOStation, to: GOStation) {
        let stations = GOStation.stations(forLine: lineCode)
        let nonUnionStations = stations.filter { $0.stopCode != GOStation.union.stopCode }
        guard !stations.isEmpty else { return (from, to) }

        var fromStation = from
        var toStation = to

        let fromIsValid = fromStation.lines.contains(lineCode)
        let toIsValid = toStation.lines.contains(lineCode)

        if fromIsValid, toIsValid, fromStation.stopCode != toStation.stopCode {
            return (fromStation, toStation)
        }

        if fromStation.stopCode == GOStation.union.stopCode {
            toStation = (toIsValid && toStation.stopCode != GOStation.union.stopCode)
                ? toStation
                : (nonUnionStations.last ?? stations.last ?? GOStation.union)
        } else if toStation.stopCode == GOStation.union.stopCode {
            fromStation = (fromIsValid && fromStation.stopCode != GOStation.union.stopCode)
                ? fromStation
                : (nonUnionStations.first ?? stations.first ?? GOStation.union)
        } else {
            fromStation = fromIsValid ? fromStation : GOStation.union
            toStation = (toIsValid && toStation.stopCode != fromStation.stopCode)
                ? toStation
                : (fromStation.stopCode == GOStation.union.stopCode
                    ? (nonUnionStations.last ?? stations.last ?? GOStation.union)
                    : GOStation.union)
        }

        if fromStation.stopCode == toStation.stopCode {
            if fromStation.stopCode == GOStation.union.stopCode {
                toStation = nonUnionStations.last ?? stations.last ?? toStation
            } else {
                toStation = GOStation.union
            }
        }

        return (fromStation, toStation)
    }

    private static func alignedDestination(
        from: GOStation,
        currentTo: GOStation,
        preferredFallback: GOStation? = nil
    ) -> GOStation {
        if GORouteLineAlignment.connectsViaUnion(from, currentTo) {
            return currentTo
        }
        if from.stopCode == currentTo.stopCode || GORouteLineAlignment.sharedLines(between: from, and: currentTo).isEmpty {
            if let fallback = preferredFallback,
               fallback.stopCode != from.stopCode,
               !GORouteLineAlignment.sharedLines(between: from, and: fallback).isEmpty {
                return fallback
            }

            if let historyMatch = fallbackStationFromUserHistory(for: from) {
                return historyMatch
            }

            if from.stopCode != GOStation.union.stopCode {
                return .union
            }

            return defaultDestinationForUnion(excludingStop: from.stopCode)
        }

        if let primaryLine = GORouteLineAlignment.primaryLine(for: from) {
            return GORouteLineAlignment.normalizedToStation(currentTo, from: from, lineCode: primaryLine)
        }

        return currentTo
    }

    /// First and last station on the line (for the popular line chips).
    static func routeForPopularLine(_ lineCode: String) -> (from: GOStation, to: GOStation) {
        let stations = GOStation.stations(forLine: lineCode)
        guard let first = stations.first, let last = stations.last, first.stopCode != last.stopCode else {
            return (.union, .union)
        }
        return (first, last)
    }

    /// List row title for a corridor (e.g. "Bramalea – Mount Pleasant").
    static func corridorTitle(from: GOStation, to: GOStation) -> String {
        "\(from.routeHeadlineName) – \(to.routeHeadlineName)"
    }

    static func route(from key: String) -> (GOStation, GOStation)? {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2,
              let from = GOStation.station(forStopCode: parts[0]),
              let to = GOStation.station(forStopCode: parts[1]),
              GORouteLineAlignment.isPlannable(from: from, to: to) else {
            return nil
        }
        return (from, to)
    }

    /// Recover the Routes board's rail corridor if older Search builds persisted
    /// bus-terminal endpoints into the same settings.
    static func savedTrainRoute(fromCode: String?, toCode: String?, recentKeys: [String]) -> (GOStation, GOStation)? {
        route(from: "\(fromCode ?? "")|\(toCode ?? "")")
            ?? recentKeys.lazy.compactMap { route(from: $0) }.first
    }

    /// Merged discover list: recent routes first, then popular corridors (deduped).
    static func discoverRouteKeys(recent: [String]) -> [String] {
        var seen = Set<String>()
        var keys: [String] = []
        for key in recent + popularRouteKeys {
            guard ShellRouteSearch.route(from: key) != nil, !seen.contains(key) else { continue }
            seen.insert(key)
            keys.append(key)
        }
        return keys
    }

    /// Next upcoming train on a corridor (for discover row previews).
    @MainActor
    static func nextTrip(from: GOStation, to: GOStation, now: Date = Date()) async -> GoViewModel.GoTrip? {
        guard GORouteLineAlignment.isPlannable(from: from, to: to) else {
            return nil
        }
        let viewModel = GoViewModel()
        viewModel.fromStation = from
        viewModel.toStation = to
        await viewModel.loadTrips()
        let active = viewModel.trips.filter { GoTripList.isActiveTrip($0, now: now) }
        return active.first ?? viewModel.trips.first
    }
}
