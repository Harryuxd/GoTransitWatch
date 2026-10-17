import Foundation

/// Uses reported stop positions, never scheduled times, to describe train location.
@MainActor
enum LiveTrainLocationText {
    static func description(atStationCode: String?, previousStopCode: String?,
                            nextStopCode: String?, nextStop: String? = nil,
                            isInMotion: Bool?) -> String? {
        let at = stationName(atStationCode)
        let previous = stationName(previousStopCode)
        let next = stationName(nextStopCode) ?? stationName(nextStop)
        if let at, isInMotion != true { return "At \(at)" }
        if let previous, let next, previous != next {
            return isInMotion == false
                ? "Between \(previous) and \(next)"
                : "Left \(previous) · Next: \(next)"
        }
        if let next { return "Next: \(next)" }
        if let at { return "Leaving \(at)" }
        if let previous { return "Last passed \(previous)" }
        return nil
    }

    private static func stationName(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        if let station = GOStation.station(forStopCode: value) {
            return station.routeHeadlineName
        }
        // Some feed variants put a station name in NextStop instead of its code.
        return GOStation.bundled.first {
            $0.name.caseInsensitiveCompare(value) == .orderedSame
                || $0.routeHeadlineName.caseInsensitiveCompare(value) == .orderedSame
        }?.routeHeadlineName
    }
}
