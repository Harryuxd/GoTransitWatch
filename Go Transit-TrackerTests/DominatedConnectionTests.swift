import XCTest
@testable import Go_Transit_Tracker

/// Transfer itineraries that leave earlier only to wait for the same arrival
/// are dropped (Brampton → Guelph Central, 2026-11-26 evening).
@MainActor
final class DominatedConnectionTests: XCTestCase {
    private let day = Calendar.current.startOfDay(for: Date())

    private func time(_ hour: Int, _ minute: Int) -> Date {
        day.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
    }

    private func trip(_ number: String, _ depart: Date, _ arrive: Date, legs: [String],
                      status: DepartureStatus = .scheduled) -> GoViewModel.GoTrip {
        let journeyLegs = legs.map { line in
            GoViewModel.JourneyLeg(mode: line == "KI" ? .train : .bus, lineCode: line, lineName: line, tripNumber: number,
                                   boardStopCode: nil, boardStopName: nil, alightStopCode: nil, alightStopName: nil,
                                   departDate: depart, arriveDate: arrive)
        }
        return GoViewModel.GoTrip(
            tripNumber: number, lineCode: legs.first, lineName: legs.first, departDate: depart, arrivalDate: arrive,
            duration: "", platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: status, statusDetail: nil, mode: legs.first == "KI" ? .train : .bus, timelineStops: nil,
            journeyLegs: journeyLegs
        )
    }

    func testTransfersWaitingForTheSameBusAreDropped() {
        let board = [
            trip("KI-a", time(20, 19), time(22, 50), legs: ["KI", "33"]),
            trip("KI-b", time(20, 29), time(22, 50), legs: ["KI", "33"]),
            trip("KI-c", time(20, 59), time(22, 50), legs: ["KI", "33"]),
            trip("33-direct", time(21, 24), time(22, 50), legs: ["33"]),
            trip("KI-direct", time(22, 19), time(23, 5), legs: ["KI"]),
        ]
        XCTAssertEqual(BusConnectionPlanner.removingDominatedConnections(board).map(\.tripNumber),
                       ["33-direct", "KI-direct"], "Matches GO's planner: the direct bus and train")
    }

    func testSameTransfersLeavingLaterForTheSameArrivalWins() {
        let board = [
            trip("early", time(20, 19), time(22, 50), legs: ["KI", "33"]),
            trip("late", time(20, 59), time(22, 50), legs: ["KI", "33"]),
        ]
        XCTAssertEqual(BusConnectionPlanner.removingDominatedConnections(board).map(\.tripNumber), ["late"])
    }

    func testRealTradeoffsStay() {
        let board = [
            // Faster with a change vs slower direct that leaves later: both stay.
            trip("change", time(20, 0), time(21, 0), legs: ["KI", "33"]),
            trip("direct", time(20, 30), time(21, 30), legs: ["33"]),
            // Identical copies don't remove each other.
            trip("copy-a", time(19, 0), time(20, 30), legs: ["KI", "33"]),
            trip("copy-b", time(19, 0), time(20, 30), legs: ["KI", "33"]),
        ]
        XCTAssertEqual(BusConnectionPlanner.removingDominatedConnections(board).map(\.tripNumber),
                       ["change", "direct", "copy-a", "copy-b"])
    }

    func testCancelledTripsDontDominate() {
        let board = [
            trip("change", time(20, 19), time(22, 50), legs: ["KI", "33"]),
            trip("cancelled", time(21, 24), time(22, 50), legs: ["33"], status: .cancelled),
        ]
        XCTAssertEqual(BusConnectionPlanner.removingDominatedConnections(board).map(\.tripNumber), ["change", "cancelled"])
    }
}
