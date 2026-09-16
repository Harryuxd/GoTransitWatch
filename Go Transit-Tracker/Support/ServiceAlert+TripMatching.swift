//
//  ServiceAlert+TripMatching.swift
//  Go Transit-Tracker
//
//  Whether a Metrolinx alert applies to a trip, line, or from→to corridor.
//

import Foundation

extension ServiceAlert {
    func applies(to trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> Bool {
        if let tripNumber = trip.tripNumber,
           trips?.contains(where: { $0.number == tripNumber }) == true {
            return true
        }

        let line = GOLine.find(code: trip.lineCode)
        return applies(
            toLineCode: trip.lineCode,
            lineName: line?.name ?? trip.lineName,
            from: from,
            to: to
        )
    }

    func applies(toLineCode lineCode: String?, lineName: String?, from: GOStation, to: GOStation) -> Bool {
        let lineTokens = [
            lineCode,
            Self.normalizedLineCode(lineCode),
            lineName,
        ]
        .compactMap { $0?.lowercased() }
        .filter { !$0.isEmpty }

        let alertLineCodes = lines?
            .compactMap(\.code)
            .map { Self.normalizedLineCode($0).lowercased() } ?? []
        if !Set(alertLineCodes).intersection(Set(lineTokens)).isEmpty {
            return true
        }

        let affectedLinesText = affectedLines?.lowercased() ?? ""
        if lineTokens.contains(where: { affectedLinesText.contains($0) }) {
            return true
        }

        let routeCodes = Set([
            from.stopCode,
            to.stopCode,
            Self.normalizedStopCode(from.stopCode),
            Self.normalizedStopCode(to.stopCode),
        ].map { $0.lowercased() })

        let affectedStopCodes = stops?
            .compactMap(\.code)
            .flatMap { [$0, Self.normalizedStopCode($0)] }
            .map { $0.lowercased() } ?? []

        return !routeCodes.intersection(Set(affectedStopCodes)).isEmpty
    }

    private static func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    private static func normalizedStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }
}
