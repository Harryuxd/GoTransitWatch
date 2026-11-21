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
                ?? (index == legs.count - 1 ? destinationName : String(localized: "your stop", comment: "Fallback name for the stop where a rider should get off"))
            let previousStopTime = leg.intermediateStops.last?.time
            let getOffAt = min(
                max(previousStopTime ?? arrival.addingTimeInterval(-getOffLead), arrival.addingTimeInterval(-maxGetOffLead)),
                arrival.addingTimeInterval(-60)
            )

            guard index + 1 < legs.count else {
                alerts.append(Alert(
                    key: "get_off-\(index)", type: "get_off",
                    title: String(localized: "Get off at \(alightName) next", comment: "Notification title telling the rider to get off at the named stop next. Do not translate the stop name."),
                    body: String(localized: "Next stop is your destination. Arriving at \(formatTime(arrival)).", comment: "Notification body when the next stop is the final destination, with arrival time"),
                    fireDate: getOffAt
                ))
                continue
            }

            let next = legs[index + 1]
            let nextRoute = routeLabel(next)
            let nextBoardName = stopName(next.boardStopName, code: next.boardStopCode) ?? alightName
            let walks = !sameStop(leg.alightStopCode, next.boardStopCode)
            let nextTime = next.departDate.map(formatTime)

            let getOffBody: String
            if walks {
                getOffBody = nextTime.map {
                    String(localized: "Then walk to \(nextBoardName) for \(nextRoute) at \($0).", comment: "Notification body telling the rider to walk to the next boarding stop for the next route at a time. Do not translate stop or route names.")
                } ?? String(localized: "Then walk to \(nextBoardName) for \(nextRoute).", comment: "Notification body telling the rider to walk to the next boarding stop for the next route. Do not translate stop or route names.")
            } else {
                getOffBody = nextTime.map {
                    String(localized: "Transfer to \(nextRoute) at \($0).", comment: "Notification body telling the rider to transfer to the next route at a time. Do not translate the route name.")
                } ?? String(localized: "Transfer to \(nextRoute).", comment: "Notification body telling the rider to transfer to the next route. Do not translate the route name.")
            }

            let transferBody: String
            if walks {
                transferBody = nextTime.map {
                    String(localized: "Walk to \(nextBoardName). It leaves at \($0).", comment: "Notification body telling the rider to walk to the boarding stop with a departure time. Do not translate the stop name.")
                } ?? String(localized: "Walk to \(nextBoardName). It leaves soon.", comment: "Notification body telling the rider to walk to the boarding stop, departure time unknown. Do not translate the stop name.")
            } else {
                transferBody = nextTime.map {
                    String(localized: "It leaves \(nextBoardName) at \($0).", comment: "Notification body telling the rider the next leg leaves a stop at a time. Do not translate the stop name.")
                } ?? String(localized: "It leaves \(nextBoardName) soon.", comment: "Notification body telling the rider the next leg leaves a stop, time unknown. Do not translate the stop name.")
            }

            alerts.append(Alert(
                key: "get_off-\(index)", type: "get_off",
                title: String(localized: "Get off at \(alightName) next", comment: "Notification title telling the rider to get off at the named stop next. Do not translate the stop name."),
                body: getOffBody,
                fireDate: getOffAt
            ))
            alerts.append(Alert(
                key: "transfer-\(index)", type: "transfer",
                title: String(localized: "Transfer to \(nextRoute)", comment: "Notification title telling the rider to transfer to the next route. Do not translate the route name."),
                body: transferBody,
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
            return name.isEmpty
                ? String(localized: "your train", comment: "Fallback name for a train route when the line name is unknown")
                : String(localized: "the \(name) train", comment: "Named train route, e.g. 'the Lakeshore West train'. Do not translate the line name.")
        }
        return code.isEmpty
            ? String(localized: "your bus", comment: "Fallback name for a bus route when the route code is unknown")
            : String(localized: "bus \(code)", comment: "Named bus route, e.g. 'bus 31'. Do not translate the route code.")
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
