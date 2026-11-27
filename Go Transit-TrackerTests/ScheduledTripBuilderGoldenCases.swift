import XCTest
@testable import Go_Transit_Tracker

/// Shared fixtures for the scheduled-trip build: the recorded Journey responses,
/// one direct bus trip that duplicates a Journey service, and a summary line per trip.
enum BuilderGoldenCases {
    struct Case {
        let name: String
        let fixture: String
        let from: String
        let to: String
        let mode: RouteServiceMode
        let day: String // yyyy-MM-dd
        let busTrips: [GoViewModel.GoTrip]
    }

    static func date(_ day: String, _ time: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: "\(day) \(time)")!
    }

    static func busTrip(_ number: String, line: String, day: String, depart: String, minutes: Int) -> GoViewModel.GoTrip {
        let departDate = date(day, depart)
        return GoViewModel.GoTrip(
            tripNumber: number, lineCode: line, lineName: line,
            departDate: departDate, arrivalDate: departDate.addingTimeInterval(TimeInterval(minutes * 60)),
            duration: "\(minutes) min", platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil, status: .scheduled, statusDetail: nil, mode: .bus, timelineStops: nil
        )
    }

    static let all: [Case] = [
        Case(name: "bus-to-train", fixture: "journey_verified_00201_UN", from: "00201", to: "UN", mode: .both,
             day: "2026-10-08", busTrips: [busTrip("33550", line: "33", day: "2026-10-08", depart: "14:06", minutes: 58)]),
        Case(name: "rail-rush-hour", fixture: "journey_ajax_rush_hour_capped", from: "UN", to: "AJ", mode: .trains,
             day: "2026-10-13", busTrips: []),
        Case(name: "brampton-buses", fixture: "journey_brampton_union_buses", from: "BR", to: "UN", mode: .buses,
             day: "2026-10-03", busTrips: [busTrip("9999", line: "31", day: "2026-10-03", depart: "05:10", minutes: 70)]),
        Case(name: "bus-mixed", fixture: "journey_bus_mixed", from: "02799", to: "00100", mode: .both,
             day: "2026-09-29", busTrips: []),
    ]

    static func summary(_ trips: [GoViewModel.GoTrip], fastest: Int?) -> String {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_CA_POSIX")
        clock.timeZone = .current
        clock.dateFormat = "HH:mm"
        let rows = trips.map { trip -> String in
            let legs = (trip.journeyLegs ?? []).map { leg in
                "\(leg.mode == .bus ? "B" : "T")\(leg.lineCode ?? "-")#\(leg.tripNumber ?? "-")"
                    + "@\(leg.boardStopCode ?? "-")\(leg.departDate.map(clock.string) ?? "-")"
                    + ">\(leg.alightStopCode ?? "-")\(leg.arriveDate.map(clock.string) ?? "-")"
                    + "+\(leg.intermediateStops.count)"
            }.joined(separator: ",")
            return [
                trip.tripNumber ?? "-", trip.lineCode ?? "-", trip.lineName ?? "-",
                trip.mode == .bus ? "bus" : "train",
                clock.string(from: trip.departDate), clock.string(from: trip.arrivalDate), trip.duration,
                trip.platform ?? "-", trip.likelyPlatform ?? "-", "\(trip.status)",
                "stops=\(trip.timelineStops?.map(\.code).joined(separator: ">") ?? "-")",
                "express=\(trip.isExpress)", "terminus=\(trip.terminusStopCode ?? "-")",
                "accessible=\(trip.isAccessible)", "legs=[\(legs)]"
            ].joined(separator: "|")
        }
        return (["fastest=\(fastest.map(String.init) ?? "-")"] + rows).joined(separator: "\n")
    }
}
