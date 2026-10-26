import XCTest
@testable import Go_Transit_Tracker

/// Runs Search and Routes' view model end to end against the live GO API and
/// GTFS feed, for trips that combine lines or modes. Skipped offline.
@MainActor
final class LiveSearchPlanningTests: XCTestCase {
    private static let squareOne = GOStation(stopCode: "00132", name: "Square One", latitude: 43.5945549,
                                             longitude: -79.6475983, lines: [], locationType: "Bus Terminal")

    override func setUp() async throws {
        try XCTSkipUnless(NetworkMonitor.shared.isConnected, "Needs the live GO API")
    }

    // MARK: Search (today, upcoming departures)

    /// Niagara Falls has one weekday train to Union, early in the morning; the
    /// rest of the day is bus 12 to Burlington, then Lakeshore West. That one
    /// train used to stop Search planning anything else.
    func testSearchNiagaraToUnionShowsTodaysBusAndTrainOptions() async throws {
        var toronto = Calendar(identifier: .gregorian)
        toronto.timeZone = TimeZone(identifier: "America/Toronto")!
        try XCTSkipIf(toronto.component(.hour, from: Date()) >= 20, "Too late in the day to expect more trips")

        let trips = try await load("NI", "UN", mode: .both, on: Date(), upcoming: true)
        XCTAssertFalse(trips.isEmpty, "Search found nothing for Niagara Falls → Union today")
        for trip in trips {
            XCTAssertTrue(Calendar.current.isDateInToday(trip.departDate), "\(describe(trip)) is not today")
        }
        XCTAssertTrue(trips.contains { modes($0) == [.bus, .train] }, "No bus → train option")
    }

    // MARK: Routes (a whole weekday)

    func testNiagaraToUnionAllDay() async throws {
        let trips = try await load("NI", "UN", mode: .both, on: Self.nextWeekday())
        XCTAssertGreaterThanOrEqual(trips.count, 8)
        XCTAssertTrue(trips.contains { modes($0) == [.bus, .train] && $0.journeyLegs?.last?.lineCode == "LW" })
    }

    func testNiagaraToUnionTrainsOnlyKeepsTheDirectTrain() async throws {
        let trips = try await load("NI", "UN", mode: .trains, on: Self.nextWeekday())
        XCTAssertFalse(trips.isEmpty)
    }

    func testNiagaraToBramptonCombinesBusLakeshoreWestAndKitchener() async throws {
        let trips = try await load("NI", "BR", mode: .both, on: Self.nextWeekday())
        XCTAssertGreaterThanOrEqual(trips.count, 8)
        XCTAssertTrue(trips.contains { $0.journeyLegs?.last?.lineCode == "KI" && modes($0).first == .bus })
    }

    func testKingCityToBramptonTrainsChangeAtUnion() async throws {
        let trips = try await load("KC", "BR", mode: .trains, on: Self.nextWeekday())
        XCTAssertTrue(trips.contains { $0.journeyLegs?.map(\.lineCode) == ["BR", "KI"] })
    }

    func testKingCityToBramptonAllModes() async throws {
        let trips = try await load("KC", "BR", mode: .both, on: Self.nextWeekday())
        XCTAssertFalse(trips.isEmpty)
    }

    func testAldershotToSquareOneTakesTrainThenBus() async throws {
        let trips = try await load("AL", Self.squareOne, mode: .both, on: Self.nextWeekday())
        XCTAssertTrue(trips.contains { modes($0) == [.train, .bus] })
    }

    func testBramptonToOshawaAcrossUnion() async throws {
        let trips = try await load("BR", "OS", mode: .trains, on: Self.nextWeekday())
        XCTAssertTrue(trips.contains { $0.journeyLegs?.map(\.lineCode) == ["KI", "LE"] })
    }

    /// A busy direct corridor in All mode: the planner's own copy of each
    /// direct train must merge into Journey's, not show twice.
    func testOakvilleToUnionAllModesKeepsDirectTrainsOnce() async throws {
        let trips = try await load("OA", "UN", mode: .both, on: Self.nextWeekday())
        XCTAssertGreaterThanOrEqual(trips.filter { !$0.isMixedMode && $0.mode == .train }.count, 20)
    }

    // MARK: Helpers

    private func load(_ from: String, _ to: String, mode: RouteServiceMode, on date: Date,
                      upcoming: Bool = false) async throws -> [GoViewModel.GoTrip] {
        try await load(from, XCTUnwrap(GOStation.station(forStopCode: to)), mode: mode, on: date, upcoming: upcoming)
    }

    /// Loads like Search (`upcoming`) or Routes, then checks every trip is a
    /// journey a rider could actually take.
    private func load(_ from: String, _ to: GOStation, mode: RouteServiceMode, on date: Date,
                      upcoming: Bool = false) async throws -> [GoViewModel.GoTrip] {
        let vm = GoViewModel(persistsRouteSelection: false, showsUpcomingDepartures: upcoming)
        vm.configureInitialServiceMode(mode)
        vm.selectedServiceDate = Calendar.current.startOfDay(for: date)
        vm.fromStation = try XCTUnwrap(GOStation.station(forStopCode: from))
        vm.toStation = to
        await vm.loadTrips(forceScheduleRefresh: true)
        let route = "\(from) → \(to.stopCode) (\(mode))"
        XCTAssertNil(vm.error, route)

        var seen = Set<String>()
        for trip in vm.trips {
            let label = "\(route): \(describe(trip))"
            XCTAssertLessThan(trip.departDate, trip.arrivalDate, label)
            XCTAssertTrue(seen.insert(describe(trip)).inserted, "Shown twice: \(label)")
            if !upcoming {
                XCTAssertTrue(Calendar.current.isDate(trip.departDate, inSameDayAs: date), "Wrong day: \(label)")
            }
            XCTAssertTrue(ShellAddRouteModel.tripMatches(trip, mode: mode), "Wrong mode: \(label)")
            guard let legs = trip.journeyLegs, legs.count > 1 else { continue }
            if let first = legs.first?.departDate {
                XCTAssertEqual(first.timeIntervalSince(trip.departDate), 0, accuracy: 60, label)
            }
            if let last = legs.last?.arriveDate {
                XCTAssertEqual(last.timeIntervalSince(trip.arrivalDate), 0, accuracy: 60, label)
            }
            for (previous, next) in zip(legs, legs.dropFirst()) {
                guard let arrived = previous.arriveDate, let leaves = next.departDate else {
                    XCTFail("Leg without times: \(label)")
                    continue
                }
                // Every change allows at least 2 minutes (bus 3, train 5, walks 2 + walking time).
                XCTAssertGreaterThanOrEqual(leaves.timeIntervalSince(arrived), 120, "Missed connection: \(label)")
            }
        }
        return vm.trips
    }

    private func modes(_ trip: GoViewModel.GoTrip) -> [GoViewModel.ServiceMode] {
        trip.journeyLegs?.map(\.mode) ?? [trip.mode]
    }

    private func describe(_ trip: GoViewModel.GoTrip) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE HH:mm"
        let lines = trip.journeyLegs?.map { $0.lineCode ?? "?" } ?? [trip.lineCode ?? "?"]
        return "\(formatter.string(from: trip.departDate))–\(formatter.string(from: trip.arrivalDate)) \(lines.joined(separator: "→"))"
    }

    /// The next Monday–Friday after today, so Routes loads a whole service day.
    private static func nextWeekday() -> Date {
        let calendar = Calendar.current
        var day = calendar.startOfDay(for: Date())
        repeat {
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        } while calendar.isDateInWeekend(day)
        return day.addingTimeInterval(12 * 3600)
    }
}
