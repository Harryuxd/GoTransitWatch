//
//  AlertsTripIndex.swift
//  Go Transit-Tracker
//
//  Pre-buckets Metrolinx alerts by GO line, stop, and trip number when the feed
//  loads so trip detail can plug in a banner without scanning every alert.
//

import Foundation

nonisolated struct AlertsTripIndex {
    @MainActor static var shared = AlertsTripIndex()

    private var sorted: [ServiceAlert] = []
    private var byLine: [String: Set<String>] = [:]
    private var byStop: [String: Set<String>] = [:]
    private var byTrip: [String: Set<String>] = [:]

    static func build(sortedAlerts: [ServiceAlert], keys: [(id: String, lines: Set<String>, stops: Set<String>, trips: Set<String>)]) -> AlertsTripIndex {
        var index = AlertsTripIndex()
        index.sorted = sortedAlerts

        for alert in keys {
            let alertID = alert.id
            for code in alert.lines {
                index.byLine[code, default: []].insert(alertID)
            }
            for stop in alert.stops {
                index.byStop[stop, default: []].insert(alertID)
            }
            for tripNumber in alert.trips {
                index.byTrip[tripNumber, default: []].insert(alertID)
            }
        }

        return index
    }

    /// Trip-detail banner list — union of line / stop / trip buckets, then precise `applies` on a small set.
    @MainActor func alerts(
        for trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation
    ) -> [ServiceAlert] {
        var candidateIDs = Set<String>()

        let lineCode = trip.lineCode ?? ServiceAlert.inferredCorridorLineCode(from: from, to: to)
        if let lineCode {
            candidateIDs.formUnion(byLine[lineCode.uppercased()] ?? [])
        }

        let stopKeys = [
            from.stopCode,
            to.stopCode,
            GOStation.scheduleStopCode(for: from.stopCode),
            GOStation.scheduleStopCode(for: to.stopCode),
        ].map { $0.uppercased() }

        for key in stopKeys {
            candidateIDs.formUnion(byStop[key] ?? [])
        }

        if let tripNumber = trip.tripNumber {
            let key = LiveActivityTripUpdater.normalizeTripNumber(tripNumber)
            candidateIDs.formUnion(byTrip[key] ?? [])
        }

        guard !candidateIDs.isEmpty else { return [] }

        return sorted.filter { alert in
            candidateIDs.contains(alert.id)
                && alert.applies(to: trip, from: from, to: to)
        }
    }
}
