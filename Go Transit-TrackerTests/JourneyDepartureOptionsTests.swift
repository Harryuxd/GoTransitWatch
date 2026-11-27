import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class JourneyDepartureOptionsTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)
    private func date(_ minutes: Int) -> Date { day.addingTimeInterval(Double(minutes * 60)) }
    private func vehicle(_ number: String, _ mode: RaptorPlanner.Mode, _ from: String, _ to: String,
                         _ departure: Int, _ arrival: Int) -> RaptorPlanner.TripInput {
        .init(routeCode: mode == .bus ? "21" : "LW", routeName: "Route", mode: mode,
              number: number, headsign: nil, stopTimes: [
                .init(stopID: from, arrival: Int32(departure * 60), departure: Int32(departure * 60)),
                .init(stopID: to, arrival: Int32(arrival * 60), departure: Int32(arrival * 60))])
    }

    func testLaterBusChangesConnectingTrainAndArrival() async throws {
        let network = RaptorPlanner.Network(trips: [
            vehicle("bus1", .bus, "A", "B", 480, 490),
            vehicle("bus2", .bus, "A", "B", 500, 510),
            vehicle("bus3", .bus, "A", "B", 550, 560),
            vehicle("train1", .train, "B", "C", 495, 540),
            vehicle("train2", .train, "B", "C", 515, 570)
        ], stops: [], serviceDayStart: day)
        let original = try XCTUnwrap(RaptorPlanner.plan(in: network, from: "A", to: "C",
            earliest: date(480), latest: date(480), now: day).first)
        let options = await JourneyDepartureOptions.options(in: network, legs: original.legs, index: 0, now: day)
        let later = try XCTUnwrap(options.first { $0.leg.tripNumber == "bus2" }?.trip)
        XCTAssertEqual(later.legs.map(\.tripNumber), ["bus2", "train2"])
        XCTAssertEqual(later.arrivalDate, date(570))
        let unavailable = try XCTUnwrap(options.first { $0.leg.tripNumber == "bus3" })
        XCTAssertNil(unavailable.trip)
    }

    func testChangingLaterLegKeepsPrefixAndRejectsMissedTransfers() async throws {
        let network = RaptorPlanner.Network(trips: [
            vehicle("bus1", .bus, "A", "B", 480, 490),
            vehicle("missed", .train, "B", "C", 491, 530),
            vehicle("train1", .train, "B", "C", 495, 540),
            vehicle("train2", .train, "B", "C", 515, 570)
        ], stops: [], serviceDayStart: day)
        let original = try XCTUnwrap(RaptorPlanner.plan(in: network, from: "A", to: "C",
            earliest: date(480), latest: date(480), now: day).first)
        let options = await JourneyDepartureOptions.options(in: network, legs: original.legs, index: 1, now: day)
        XCTAssertFalse(options.contains { $0.leg.tripNumber == "missed" })
        let later = try XCTUnwrap(options.first { $0.leg.tripNumber == "train2" }?.trip)
        XCTAssertEqual(later.legs.first, original.legs.first)
        XCTAssertEqual(later.departDate, original.departDate)
        XCTAssertEqual(later.arrivalDate, date(570))
    }

    func testSuffixRequiresWalkToBusBay() async throws {
        let network = RaptorPlanner.Network(trips: [
            vehicle("train", .train, "A", "UN", 480, 490),
            vehicle("tooSoon", .bus, "bay", "C", 492, 520),
            vehicle("catchable", .bus, "bay", "C", 496, 530)
        ], stops: [], footpaths: [.init(from: "UN", to: "bay", seconds: 300)], serviceDayStart: day)
        let original = try XCTUnwrap(RaptorPlanner.plan(in: network, from: "A", to: "C",
            earliest: date(480), latest: date(480), now: day).first)
        let options = await JourneyDepartureOptions.options(in: network, legs: original.legs, index: 0, now: day)
        XCTAssertEqual(options.first?.trip?.legs.map(\.tripNumber), ["train", "catchable"])
    }
}
