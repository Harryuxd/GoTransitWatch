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
           trips?.contains(where: { LiveActivityTripUpdater.tripNumbersMatch($0.number, tripNumber) }) == true {
            return true
        }

        if let legs = trip.journeyLegs, !legs.isEmpty {
            for leg in legs {
                if let tripNum = leg.tripNumber,
                   trips?.contains(where: { LiveActivityTripUpdater.tripNumbersMatch($0.number, tripNum) }) == true {
                    return true
                }
                let line = GOLine.find(code: leg.lineCode)
                if applies(
                    toLineCode: leg.lineCode,
                    lineName: line?.name ?? leg.lineName,
                    from: from,
                    to: to
                ) {
                    return true
                }
            }
        }

        let corridorLineCode = trip.lineCode ?? Self.inferredCorridorLineCode(from: from, to: to)
        let line = GOLine.find(code: corridorLineCode)
        return applies(
            toLineCode: corridorLineCode,
            lineName: line?.name ?? trip.lineName,
            from: from,
            to: to
        )
    }

    /// When the row omits `lineCode`, use the single shared GO line for from→to (e.g. UN→BR = KI).
    static func inferredCorridorLineCode(from: GOStation, to: GOStation) -> String? {
        let trainLines = Set(from.lines).intersection(Set(to.lines))
            .filter { GOLine.find(code: $0) != nil }
        if trainLines.count == 1 {
            return trainLines.first
        }
        return trainLines.sorted().first
    }

    func applies(toLineCode lineCode: String?, lineName: String?, from: GOStation, to: GOStation) -> Bool {
        let lineTokens = lineMatchTokens(lineCode: lineCode, lineName: lineName)

        let alertLineCodes = lines?
            .compactMap(\.code)
            .map { Self.normalizedLineCode($0).lowercased() } ?? []
        if !Set(alertLineCodes).intersection(Set(lineTokens)).isEmpty {
            return true
        }

        let corpus = alertTextCorpus
        if lineTokens.contains(where: { corpus.contains($0) }) {
            return true
        }

        if let lineCode, let goLine = GOLine.find(code: lineCode) {
            let phrases = [
                goLine.name.lowercased(),
                goLine.shortName.lowercased(),
                "\(goLine.name.lowercased()) line",
            ]
            if phrases.contains(where: { corpus.contains($0) }) {
                return true
            }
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

    private func lineMatchTokens(lineCode: String?, lineName: String?) -> [String] {
        var tokens: [String] = []
        if let lineCode {
            tokens.append(lineCode.lowercased())
            tokens.append(Self.normalizedLineCode(lineCode).lowercased())
        }
        if let lineName {
            let name = lineName.lowercased()
            tokens.append(name)
            if !name.contains("line") {
                tokens.append("\(name) line")
            }
        }
        return tokens.filter { !$0.isEmpty }
    }

    private var alertTextCorpus: String {
        [
            subjectEnglish,
            bodyEnglish,
            alertTitle,
            alertDescription,
            affectedLines,
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")
        .lowercased()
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

    // MARK: - Trip-detail index keys (built once when alerts load)

    /// GO line codes (`KI`, `BR`, …) used to bucket alerts at app launch.
    func indexedGOLineCodes() -> Set<String> {
        var codes = Set<String>()
        for raw in lines?.compactMap(\.code) ?? [] {
            let normalized = Self.normalizedLineCode(raw).uppercased()
            if GOLine.find(code: normalized) != nil {
                codes.insert(normalized)
            }
        }
        let corpus = alertTextCorpus
        for goLine in GOLine.all {
            let name = goLine.name.lowercased()
            if corpus.contains(name) || corpus.contains("\(name) line") {
                codes.insert(goLine.code)
            }
        }
        return codes
    }

    func indexedStopCodes() -> Set<String> {
        var codes = Set<String>()
        for raw in stops?.compactMap(\.code) ?? [] {
            codes.insert(raw.uppercased())
            codes.insert(Self.normalizedStopCode(raw).uppercased())
        }
        return codes
    }

    func indexedTripNumbers() -> Set<String> {
        Set(
            (trips?.compactMap(\.number) ?? []).map {
                LiveActivityTripUpdater.normalizeTripNumber($0)
            }
        )
    }
}
