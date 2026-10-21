//
//  JourneyLegAlertPlanner.swift
//  Go Transit-Tracker
//
//  "Get off next" and transfer alerts for bus and multi-leg journeys. These trips
//  have no live vehicle feed here, so each alert is anchored to the saved timetable
//  and pre-armed as a calendar notification (fires with the app closed).
//

import Foundation

@MainActor
enum JourneyLegAlertPlanner {
    struct Alert: Equatable {
        /// Unique within a trip; becomes `track-<tripID>-sched-<key>`.
        let key: String
        let type: String
        let title: String
        let body: String
        let fireDate: Date
    }

    /// Used when the stop before a leg's alighting stop has no scheduled time.
    static let getOffLead: TimeInterval = 2 * 60
    /// A long express gap shouldn't announce "next stop" a quarter of an hour early.
    static let maxGetOffLead: TimeInterval = 10 * 60

    static func alerts(
        legs: [GoViewModel.JourneyLeg],
        destinationName: String,
        formatTime: (Date) -> String
    ) -> [Alert] {
        var alerts: [Alert] = []
        for (index, leg) in legs.enumerated() {
            guard let arrival = leg.arriveDate else { continue }
            let alightName = stopName(leg.alightStopName, code: leg.alightStopCode)
                ?? (index == legs.count - 1 ? destinationName : "your stop")
            let previousStopTime = leg.intermediateStops.last?.time
            let getOffAt = min(
                max(previousStopTime ?? arrival.addingTimeInterval(-getOffLead), arrival.addingTimeInterval(-maxGetOffLead)),
                arrival.addingTimeInterval(-60)
            )

            guard index + 1 < legs.count else {
                alerts.append(Alert(
                    key: "get_off-\(index)", type: "get_off",
                    title: "Get off at \(alightName) next",
                    body: "Next stop is your destination. Arriving at \(formatTime(arrival)).",
                    fireDate: getOffAt
                ))
                continue
            }

            let next = legs[index + 1]
            let nextRoute = routeLabel(next)
            let nextBoardName = stopName(next.boardStopName, code: next.boardStopCode) ?? alightName
            let walks = !sameStop(leg.alightStopCode, next.boardStopCode)
            let nextTime = next.departDate.map(formatTime)
            let leaves = nextTime.map { " at \($0)" } ?? ""

            alerts.append(Alert(
                key: "get_off-\(index)", type: "get_off",
                title: "Get off at \(alightName) next",
                body: walks
                    ? "Then walk to \(nextBoardName) for \(nextRoute)\(leaves)."
                    : "Transfer to \(nextRoute)\(leaves).",
                fireDate: getOffAt
            ))
            alerts.append(Alert(
                key: "transfer-\(index)", type: "transfer",
                title: "Transfer to \(nextRoute)",
                body: walks
                    ? "Walk to \(nextBoardName). It leaves\(leaves)."
                    : "It leaves \(nextBoardName)\(leaves).",
                fireDate: arrival
            ))
        }
        return alerts
    }

    /// "the Lakeshore West train" / "bus 31".
    static func routeLabel(_ leg: GoViewModel.JourneyLeg) -> String {
        let code = leg.lineCode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if leg.mode == .train {
            let name = GOLine.find(code: code)?.name ?? leg.lineName ?? code
            return name.isEmpty ? "your train" : "the \(name) train"
        }
        return code.isEmpty ? "your bus" : "bus \(code)"
    }

    private static func stopName(_ supplied: String?, code: String?) -> String? {
        let text = supplied?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty, text.caseInsensitiveCompare(code ?? "") != .orderedSame { return text }
        guard let code, !code.isEmpty else { return nil }
        return GOStation.station(forStopCode: code)?.contextMenuName
            ?? GOStopSearchCatalog.shared.entry(forCode: code)?.name
    }

    private static func sameStop(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return true }
        return a.caseInsensitiveCompare(b) == .orderedSame
            || GOStation.scheduleStopCode(for: a) == GOStation.scheduleStopCode(for: b)
    }
}
