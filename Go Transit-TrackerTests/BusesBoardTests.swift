import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class BusesBoardTests: XCTestCase {
    func testBusTimesSwitchToClockAfterEightHours() {
        let now = Date(timeIntervalSince1970: 0)
        let eightHours: TimeInterval = 8 * 3600
        XCTAssertTrue(ShellBusBoard.showsRelativeTime(until: now.addingTimeInterval(eightHours), now: now))
        XCTAssertFalse(ShellBusBoard.showsRelativeTime(until: now.addingTimeInterval(eightHours + 1), now: now))
    }

    private func settings(_ suite: String) -> AppSettings {
        AppSettings(defaults: UserDefaults(suiteName: suite)!)
    }

    private func trip(_ number: String, at date: Date, mode: GoViewModel.ServiceMode,
                      legs: [GoViewModel.ServiceMode] = []) -> GoViewModel.GoTrip {
        GoViewModel.GoTrip(
            tripNumber: number, lineCode: mode == .bus ? "40" : "LW", lineName: nil,
            departDate: date, arrivalDate: date.addingTimeInterval(3600), duration: "1h",
            platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .scheduled, statusDetail: nil, mode: mode, timelineStops: nil,
            journeyLegs: legs.isEmpty ? nil : legs.enumerated().map { index, legMode in
                GoViewModel.JourneyLeg(
                    mode: legMode, lineCode: nil, lineName: nil, tripNumber: "\(number)-\(index)",
                    boardStopCode: nil, boardStopName: nil, alightStopCode: nil, alightStopName: nil,
                    departDate: date, arriveDate: date
                )
            }
        )
    }

    func testBusPairSurvivesReloadAndLeavesTrainPairAlone() {
        let suite = "Buses-\(UUID())"
        let first = settings(suite)
        first.lastFromStopCode = "BR"
        first.lastToStopCode = "UN"
        first.lastBusFromStopCode = "00101"
        first.lastBusToStopCode = "02799"

        let second = settings(suite)
        XCTAssertEqual(second.lastBusFromStopCode, "00101")
        XCTAssertEqual(second.lastBusToStopCode, "02799")
        XCTAssertEqual(second.lastFromStopCode, "BR")
        XCTAssertEqual(second.lastToStopCode, "UN")

        second.lastBusToStopCode = nil
        XCTAssertNil(settings(suite).lastBusToStopCode)
    }

    func testBusesIgnoreTheFreeTripLimit() {
        let store = settings("Buses-\(UUID())")
        let trains = GoViewModel(settings: store, persistsRouteSelection: false)
        let buses = GoViewModel(settings: store, persistsRouteSelection: false, ignoresFreeTripLimit: true)
        XCTAssertEqual(trains.tripLimit(accountLimit: 2), 2)
        XCTAssertNil(trains.tripLimit(accountLimit: nil))
        XCTAssertNil(buses.tripLimit(accountLimit: 2))
    }

    func testBoardKeepsBusTripsInOrderAndDropsTrains() {
        let calendar = Calendar.current
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let later = noon.addingTimeInterval(7200)
        let soon = noon.addingTimeInterval(1800)
        let trips = [
            trip("late", at: later, mode: .bus),
            trip("train", at: soon, mode: .train),
            trip("mixed", at: soon, mode: .train, legs: [.train, .bus]),
            trip("gone", at: noon.addingTimeInterval(-1800), mode: .bus),
            trip("tomorrow", at: noon.addingTimeInterval(86_400), mode: .bus),
        ]
        XCTAssertEqual(ShellBusBoard.trips(trips, on: noon, now: noon).map(\.tripNumber), ["mixed", "late"])

        let tomorrow = noon.addingTimeInterval(86_400)
        XCTAssertEqual(ShellBusBoard.trips(trips, on: tomorrow, now: noon).map(\.tripNumber), ["tomorrow"])
    }

    func testMissingSavedStopIsEmpty() {
        XCTAssertNil(ShellBusBoard.savedStop(nil))
        XCTAssertNil(ShellBusBoard.savedStop("gone", resolve: { _ in nil }))
        XCTAssertEqual(ShellBusBoard.savedStop("UN", resolve: { _ in .union })?.stopCode, "UN")
    }

    func testBusStopConnectionsFollowEachRouteVariantFromTheChosenOrigin() {
        func pattern(_ code: String, _ stops: [String]) -> BusRouteTrip {
            BusRouteTrip(lineCode: code, direction: "E", type: "B", number: code, display: nil,
                         stops: stops.enumerated().map {
                             .init(code: $0.element, order: $0.offset, time: nil, sortingTime: nil, isMajor: false)
                         })
        }
        let trips = [pattern("11", ["00101", "00102"]),
                     pattern("11A", ["00101", "00103"]),
                     pattern("13", ["00102", "00104"])]
        let route11 = BusStopConnections(trips: trips.filter { BusRouteFilterMenu.matches($0.lineCode, filter: "11") })
        XCTAssertEqual(route11.boardingCodes, ["00101"])
        XCTAssertEqual(route11.destinations(from: "101"), ["00102", "00103"])
        XCTAssertTrue(route11.destinations(from: "00102").isEmpty)

        let allBuses = BusStopConnections(trips: trips)
        XCTAssertEqual(allBuses.destinations(from: "00102"), ["00104"])
        XCTAssertEqual(allBuses.destinations(from: "00101"), ["00102", "00103"])
    }

    func testBusStopConnectionsRespectPickupAndDropOffRestrictions() {
        let trip = BusRouteTrip(lineCode: "11", direction: "E", type: "B", number: "1", display: nil, stops: [
            .init(code: "00101", order: 0, time: nil, sortingTime: nil, isMajor: false),
            .init(code: "00102", order: 1, time: nil, sortingTime: nil, isMajor: false, pickupAllowed: false),
            .init(code: "00103", order: 2, time: nil, sortingTime: nil, isMajor: false, dropOffAllowed: false),
            .init(code: "00104", order: 3, time: nil, sortingTime: nil, isMajor: false)
        ])
        let connections = BusStopConnections(trips: [trip])
        XCTAssertEqual(connections.boardingCodes, ["00101", "00103"])
        XCTAssertEqual(connections.destinations(from: "00101"), ["00102", "00104"])
    }

    func testBusStopPatternsKeepBothDirectionsAndBranchStops() {
        let sequences = [
            ["1", "2", "3"],
            ["00001", "00002", "00003"],
            ["3", "2", "1"],
            ["1", "4", "3"],
            ["1", "3"]
        ]
        let trips = sequences.enumerated().map { index, sequence in
            BusRouteTrip(lineCode: "11", direction: "", type: "B", number: String(index), display: nil,
                         stops: sequence.enumerated().map {
                             .init(code: $0.element, order: $0.offset, time: nil, sortingTime: nil, isMajor: false)
                         })
        }

        XCTAssertEqual(RouteStopsProvider.stopPatterns(in: trips), [
            ["00001", "00002", "00003"],
            ["00001", "00004", "00003"],
            ["00003", "00002", "00001"]
        ])
    }

    func testStopArrivalsUseMatchingDirectionAndActualScheduledArrival() {
        func bus(_ number: String, direction: String, stops: [BusRouteStop]) -> BusRouteTrip {
            BusRouteTrip(lineCode: "94", direction: direction, type: "B", number: number, display: nil, stops: stops)
        }
        func stop(_ code: String, _ order: Int, departure: String, arrival: String? = nil) -> BusRouteStop {
            .init(code: code, order: order, time: "2026-11-29 \(departure)", sortingTime: nil, isMajor: false,
                  arrivalTime: arrival.map { "2026-11-29 \($0)" })
        }
        let local = bus("1", direction: "0", stops: [
            stop("1", 0, departure: "09:00:00"),
            stop("2", 1, departure: "09:12:00", arrival: "09:10:00"),
            stop("3", 2, departure: "09:20:00")
        ])
        let express = bus("2", direction: "0", stops: [
            stop("1", 0, departure: "08:55:00"), stop("3", 1, departure: "09:14:00")
        ])
        let reverse = bus("3", direction: "1", stops: [
            stop("3", 0, departure: "08:00:00"), stop("2", 1, departure: "08:10:00"),
            stop("1", 2, departure: "08:20:00")
        ])
        let shortTurn = bus("4", direction: "0", stops: [
            stop("1", 0, departure: "08:00:00"), stop("2", 1, departure: "08:10:00")
        ])
        let times = RouteStopsProvider.stopArrivals(
            in: [local, express, reverse, shortTurn], matching: ["00001", "00002", "00003"], direction: "0"
        )
        let formatter = NearbyBusPlanner.timeFormatter
        XCTAssertEqual(times.map { $0.map { formatter.string(from: $0) } }, [
            ["2026-11-29 08:55:00", "2026-11-29 09:00:00"],
            ["2026-11-29 09:10:00"],
            ["2026-11-29 09:14:00", "2026-11-29 09:20:00"]
        ])
    }

    func testStopTimeParsesAsTorontoWallClock() {
        func date(_ time: String) -> Date? {
            NearbyBusPlanner.date(of: BusRouteStop(code: "00001", order: 0, time: time, sortingTime: nil, isMajor: false))
        }
        // EST (UTC-5) and, after the March 8 2026 change, EDT (UTC-4).
        XCTAssertEqual(date("2026-01-15 08:30:00"), Date(timeIntervalSince1970: 1_768_483_800))
        XCTAssertEqual(date("2026-07-15 08:30:00"), Date(timeIntervalSince1970: 1_784_118_600))
        XCTAssertNil(date("08:30"))
        XCTAssertTrue(NearbyBusPlanner.timeFormatter === NearbyBusPlanner.timeFormatter)
    }

    func testRowTripMatchesTappedTripWithoutParsingStops() throws {
        func stop(_ code: String, _ order: Int, _ time: String) -> BusRouteStop {
            BusRouteStop(code: code, order: order, time: "2026-07-15 \(time)", sortingTime: nil, isMajor: false)
        }
        let source = BusRouteTrip(lineCode: "21", direction: "0", type: nil, number: "2101", display: nil, stops: [
            stop("90001", 0, "08:00:00"), stop("90002", 1, "08:10:00"),
            stop("90003", 2, "08:20:00"), stop("90004", 3, "08:30:00")
        ])
        let board = try XCTUnwrap(NearbyBusPlanner.date(of: source.stops[1]))
        // Three minutes late at the boarding stop.
        let departure = NearbyBusDeparture(id: "d", date: board.addingTimeInterval(180), isLive: true, gate: "4",
                                           tripNumber: "2101", trip: source, boardIndex: 1)
        let bus = NearbyBus(route: "21", destination: "Square One",
                            stop: NearbyBusStop(code: "90002", name: "B", latitude: 0, longitude: 0, distance: 0),
                            departures: [departure])

        let full = try XCTUnwrap(bus.trip(for: departure))
        let leg = try XCTUnwrap(full.trip.journeyLegs?.first)
        XCTAssertEqual(full.trip.departDate, board.addingTimeInterval(180))
        XCTAssertEqual(full.trip.arrivalDate, try XCTUnwrap(NearbyBusPlanner.date(of: source.stops[3])).addingTimeInterval(180))
        XCTAssertEqual(full.trip.duration, "20m")
        XCTAssertEqual(full.trip.status, .delayed)
        XCTAssertEqual(full.trip.platform, "4")
        XCTAssertEqual(leg.boardStopCode, "90002")
        XCTAssertEqual(leg.alightStopCode, "90004")
        XCTAssertEqual(leg.intermediateStops.map(\.code), ["90003"])
        XCTAssertEqual(leg.intermediateStops.map(\.time),
                       [try XCTUnwrap(NearbyBusPlanner.date(of: source.stops[2])).addingTimeInterval(180)])

        let row = try XCTUnwrap(bus.rowTrip(for: departure))
        XCTAssertEqual(row.trip.id, full.trip.id)
        XCTAssertEqual(row.trip.departDate, full.trip.departDate)
        XCTAssertEqual(row.trip.arrivalDate, full.trip.arrivalDate)
        XCTAssertEqual(row.trip.tripNumber, full.trip.tripNumber)
        XCTAssertEqual(row.trip.lineCode, full.trip.lineCode)
        XCTAssertEqual(row.trip.mode, full.trip.mode)
        XCTAssertEqual(row.from.stopCode, full.from.stopCode)
        XCTAssertEqual(row.to.stopCode, full.to.stopCode)
        XCTAssertEqual(row.trip.journeyLegs?.first?.intermediateStops.isEmpty, true)
    }

    func testRoutesSortNearestFirstAndKeepOrderOtherwise() {
        func option(_ code: String) -> BusRouteFilterMenu.Option { .init(code: code, name: code) }
        func bus(_ route: String, _ distance: Double) -> NearbyBus {
            NearbyBus(route: route, destination: route,
                      stop: NearbyBusStop(code: "1", name: "S", latitude: 0, longitude: 0, distance: distance),
                      departures: [])
        }
        let routes = ["12", "16", "21", "31", "33", "40", "45"].map(option)
        // "31E" counts for route 31; 21 and 45 tie at 500 m and keep catalogue order.
        let nearby = [bus("45", 500), bus("31E", 120), bus("21", 500), bus("33", 900), bus("33A", 300)]
        XCTAssertEqual(ShellBusesView.sortedByDistance(routes, nearby: nearby).map(\.code),
                       ["31", "33", "21", "45", "12", "16", "40"])
        XCTAssertEqual(ShellBusesView.sortedByDistance(routes, nearby: []).map(\.code), routes.map(\.code))

        let store = ShellBusesView.Store()
        store.routeOptions = routes
        XCTAssertEqual(store.routesByDistance.map(\.code), routes.map(\.code))
        store.nearbyBusesChanged(nearby)
        XCTAssertEqual(store.routesByDistance.map(\.code), ["31", "33", "21", "45", "12", "16", "40"])
    }

    func testPairEventHasNoAssociatedValues() {
        // An enum case with no payload can't carry a stop.
        XCTAssertTrue(Mirror(reflecting: AppAnalytics.Event.busPairChosen).children.isEmpty)
        XCTAssertEqual(AppAnalytics.Screen.buses.rawValue, "buses_screen")
        XCTAssertEqual(AppAnalytics.TripDetailSource.buses.rawValue, "buses")
    }

    func testOpeningUPExpressLandsOnRoutes() {
        let navigation = AppShellNavigationModel()
        navigation.presentBuses()
        XCTAssertTrue(navigation.isPresentingBusesTab)

        navigation.presentUPExpress()
        XCTAssertTrue(navigation.isPresentingSearchTab)
        XCTAssertFalse(navigation.isPresentingBusesTab)
        XCTAssertTrue(navigation.isShowingUPExpressInRoutes)
    }

    func testBusRouteSelectionHandsOffToSearchWithVariant() {
        let navigation = AppShellNavigationModel()
        navigation.presentBuses()
        navigation.openBusRouteInSearch(code: "33E")
        XCTAssertTrue(navigation.isPresentingFindTab)
        XCTAssertFalse(navigation.isPresentingBusesTab)
        XCTAssertEqual(navigation.pendingBusRouteCode, "33E")
    }

    func testOpeningAGORouteLeavesUPExpress() {
        let navigation = AppShellNavigationModel()
        navigation.presentUPExpress()
        navigation.openRoute(fromCode: "BR", toCode: "UN", settings: settings("Buses-\(UUID())"))
        XCTAssertTrue(navigation.isPresentingSearchTab)
        XCTAssertFalse(navigation.isShowingUPExpressInRoutes)
    }
    func testSpineStopOpensTheMatchingRunWithoutShiftingArrivalDwellTime() throws {
        let stops: [BusRouteStop] = [
            .init(code: "90001", order: 0, time: "2026-12-03 09:00:00", sortingTime: nil, isMajor: false),
            .init(code: "90002", order: 1, time: "2026-12-03 09:12:00", sortingTime: nil, isMajor: false,
                  arrivalTime: "2026-12-03 09:10:00"),
            .init(code: "90003", order: 2, time: "2026-12-03 09:20:00", sortingTime: nil, isMajor: false)
        ]
        let trip = BusRouteTrip(lineCode: "94", direction: "0", type: "B", number: "9401", display: nil, stops: stops)
        let reverse = BusRouteTrip(lineCode: "94", direction: "1", type: "B", number: "9402", display: nil, stops: stops.reversed())
        let arrivals = RouteStopsProvider.stopServices(in: [trip, reverse],
            matching: ["90001", "90002", "90003"], direction: "0")
        let arrival = try XCTUnwrap(arrivals[1].first)
        XCTAssertEqual(arrivals[1].count, 1)
        XCTAssertEqual(arrival.trip.number, "9401")
        XCTAssertEqual(arrival.stopIndex, 1)
        XCTAssertEqual(arrival.date, NearbyBusPlanner.timeFormatter.date(from: "2026-12-03 09:10:00"))
        let detail = try XCTUnwrap(arrival.tripDetail())
        XCTAssertEqual(detail.trip.tripNumber, "9401")
        XCTAssertEqual(detail.from.stopCode, "90002")
        XCTAssertEqual(detail.to.stopCode, "90003")
        XCTAssertEqual(detail.trip.departDate, NearbyBusPlanner.timeFormatter.date(from: "2026-12-03 09:12:00"))
        XCTAssertEqual(detail.trip.arrivalDate, NearbyBusPlanner.timeFormatter.date(from: "2026-12-03 09:20:00"))
        // Terminal arrivals open the actual incoming run rather than an empty onward trip.
        let terminal = try XCTUnwrap(arrivals[2].first?.tripDetail())
        XCTAssertEqual(terminal.from.stopCode, "90001")
        XCTAssertEqual(terminal.to.stopCode, "90003")
    }

}
