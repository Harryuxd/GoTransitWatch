//
//  TripCorridorTerminus.swift
//  Go Transit-Tracker
//
//  Scheduled short-turns: trip ends before the line’s geographic terminus.
//

import Foundation

enum TripCorridorTerminus {
    /// e.g. "Train ends at Mount Pleasant" when the train terminates before the line end on your corridor.
    static func endsAtLabel(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> String? {
        guard trip.mode == .train else { return nil }
        guard let lineCode = trip.lineCode?.trimmingCharacters(in: .whitespacesAndNewlines), !lineCode.isEmpty else {
            return nil
        }
        guard let terminusCode = resolvedTerminusStopCode(for: trip),
              let terminus = GOStation.station(forStopCode: terminusCode) else {
            return nil
        }

        if terminus.stopCode == to.stopCode { return nil }

        let lineStations = GOStation.stations(forLine: lineCode)
        guard lineStations.count >= 2,
              let fromIdx = lineStations.firstIndex(where: { $0.stopCode == from.stopCode }),
              let toIdx = lineStations.firstIndex(where: { $0.stopCode == to.stopCode }),
              let termIdx = lineStations.firstIndex(where: { $0.stopCode == terminus.stopCode }) else {
            return nil
        }

        let lineEndIdx = fromIdx <= toIdx ? lineStations.count - 1 : 0
        if termIdx == lineEndIdx { return nil }

        if fromIdx <= toIdx {
            guard termIdx > fromIdx, termIdx < lineEndIdx else { return nil }
        } else {
            guard termIdx < fromIdx, termIdx > lineEndIdx else { return nil }
        }

        return String(localized: "Train ends at \(terminus.routeHeadlineName)", comment: "Row note: this train terminates before the rider's line end. Do not translate the station name.")
    }

    static func resolvedTerminusStopCode(for trip: GoViewModel.GoTrip) -> String? {
        if let code = trip.terminusStopCode?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty {
            return GOStation.canonicalStopCode(for: code) ?? code.uppercased()
        }
        return nil
    }

    static func terminusStopCode(fromTripService trip: TripService, directionName: String?) -> String? {
        if let raw = trip.destinationCode?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return GOStation.canonicalStopCode(for: raw) ?? raw.uppercased()
        }
        if let station = inferredDestinationStation(code: nil, name: trip.destinationName ?? directionName) {
            return station.stopCode
        }
        return nil
    }

    nonisolated static func terminusStopCode(fromJourneyTrip trip: JourneyTrip, lineCode: String) -> String? {
        guard let stops = trip.stops?.stop, !stops.isEmpty else { return nil }
        let corridor = GOStation.stations(forLine: lineCode).map {
            normalizedScheduleStopCode($0.stopCode)
        }
        guard !corridor.isEmpty else { return nil }

        for stop in stops.reversed() {
            guard let raw = stop.code?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { continue }
            let code = normalizedScheduleStopCode(raw)
            if corridor.contains(code) {
                return GOStation.canonicalStopCode(for: code) ?? code
            }
        }
        return nil
    }

    // MARK: - Destination parsing (NextService DirectionName)

    private static func inferredDestinationStation(code: String?, name: String?) -> GOStation? {
        if let station = GOStation.station(forStopCode: code) {
            return station
        }

        guard let name else { return nil }
        let normalizedName = normalizedDestinationName(name)
        if normalizedName.isEmpty { return nil }

        if let exact = GOStation.all.first(where: {
            normalizedDestinationName($0.name) == normalizedName
        }) {
            return exact
        }

        return GOStation.all.first { station in
            let stationName = normalizedDestinationName(station.name)
            return !stationName.isEmpty
                && (normalizedName.contains(stationName) || stationName.contains(normalizedName))
        }
    }

    private static func normalizedDestinationName(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "^[A-Z]{2}\\s*-\\s*", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+GO$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    nonisolated private static func normalizedScheduleStopCode(_ code: String) -> String {
        GOStation.canonicalStopCode(for: code) ?? code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}
