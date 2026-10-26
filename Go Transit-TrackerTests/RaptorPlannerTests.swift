import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class RaptorPlannerTests: XCTestCase {
    private typealias Planner = RaptorPlanner

    private var dayStart: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar.date(from: DateComponents(year: 2026, month: 10, day: 21))!
    }

    private func seconds(_ clock: String) -> Int32 {
        let parts = clock.split(separator: ":").map { Int32($0)! }
        return parts[0] * 3600 + parts[1] * 60
    }

    private func date(_ clock: String) -> Date { dayStart.addingTimeInterval(Double(seconds(clock))) }

    private func trip(_ route: String, _ mode: Planner.Mode, _ number: String, _ stops: [(String, String)],
                      name: String? = nil) -> Planner.TripInput {
        Planner.TripInput(routeCode: route, routeName: name ?? route, mode: mode, number: number, headsign: nil,
            stopTimes: stops.map { .init(stopID: $0.0, arrival: seconds($0.1), departure: seconds($0.1)) })
    }

    private func plan(_ network: Planner.Network, _ from: String, _ to: String,
                      _ earliest: String = "00:00", _ latest: String = "23:59") -> [GoViewModel.GoTrip] {
        Planner.plan(in: network, from: from, to: to, earliest: date(earliest), latest: date(latest), now: dayStart)
    }

    // MARK: - Rail via Union

    func testKingCityToBramptonAllowsFiveMinutesAtUnionButNotFour() {
        let network = Planner.Network(trips: [
            trip("BR", .train, "800", [("KC", "07:00"), ("MP", "07:15"), ("UN", "07:50")], name: "Barrie"),
            trip("BR", .train, "802", [("KC", "07:10"), ("MP", "07:25"), ("UN", "08:00")], name: "Barrie"),
            // Four minutes is excluded; the next train at exactly five minutes is allowed.
            trip("GT", .train, "3899", [("UN", "07:54"), ("BL", "08:04"), ("BR", "08:39")], name: "Kitchener"),
            trip("GT", .train, "3900", [("UN", "07:55"), ("BL", "08:05"), ("BR", "08:40")], name: "Kitchener"),
            trip("GT", .train, "3902", [("UN", "08:05"), ("BL", "08:15"), ("BR", "08:50")], name: "Kitchener"),
            trip("GT", .train, "3904", [("UN", "08:35"), ("BL", "08:45"), ("BR", "09:20")], name: "Kitchener"),
        ], stops: [], serviceDayStart: dayStart)

        let options = plan(network, "KC", "BR")

        XCTAssertEqual(options.map(\.departDate), [date("07:00"), date("07:10")])
        XCTAssertEqual(options.map(\.arrivalDate), [date("08:40"), date("08:50")])
        let first = options[0]
        XCTAssertEqual(first.journeyLegs?.map(\.tripNumber), ["800", "3900"])
        XCTAssertEqual(first.journeyLegs?.map(\.lineCode), ["BR", "GT"])
        XCTAssertEqual(first.journeyLegs?.map(\.mode), [.train, .train])
        XCTAssertEqual(first.journeyLegs?[0].alightStopCode, "UN")
        XCTAssertEqual(first.journeyLegs?[1].boardStopCode, "UN")
        XCTAssertEqual(first.journeyLegs?[1].departDate, date("07:55"))
        XCTAssertEqual(first.journeyLegs?[0].intermediateStops.map(\.code), ["MP"])
        XCTAssertEqual(first.transferCount, 1)
        // Union appears once in the combined timeline.
        XCTAssertEqual(first.timelineStops?.map(\.code), ["KC", "MP", "UN", "BL", "BR"])
        XCTAssertEqual(first.mode, .train)
    }

    // MARK: - Train + bus

    /// Aldershot → Square One, which /Schedule/Journey cannot plan: a Lakeshore
    /// West train to Oakville, then a bus from Oakville GO's bus loop.
    func testAldershotToSquareOneTakesTrainThenBusFromTheStationBusLoop() {
        let stops = [
            Planner.StopInput(id: "AL", name: "Aldershot GO", latitude: 43.313385, longitude: -79.855659),
            Planner.StopInput(id: "00180", name: "Aldershot GO Bus", latitude: 43.313663, longitude: -79.855279),
            Planner.StopInput(id: "OA", name: "Oakville GO", latitude: 43.455399, longitude: -79.682617),
            Planner.StopInput(id: "00137", name: "Oakville GO Bus", latitude: 43.455833, longitude: -79.682143),
            Planner.StopInput(id: "00132", name: "Square One", latitude: 43.5945549, longitude: -79.6475983),
            Planner.StopInput(id: "00133", name: "Square One", latitude: 43.5946693, longitude: -79.6474915),
        ]
        let network = Planner.Network(trips: [
            trip("LW", .train, "1900", [("AL", "07:00"), ("BU", "07:06"), ("OA", "07:22")], name: "Lakeshore West"),
            // Arrives 07:22; the bus loop walk needs 5 minutes, so 07:25 is missed.
            trip("21", .bus, "2101", [("00137", "07:25"), ("00133", "08:00")]),
            trip("21", .bus, "2103", [("00137", "07:30"), ("00133", "08:05")]),
            // Slower direct bus from Aldershot's bus loop to the other Square One bay.
            trip("18", .bus, "1801", [("00180", "06:50"), ("00132", "08:30")]),
        ], stops: stops, serviceDayStart: dayStart)

        XCTAssertEqual(network.stopGroup(for: "AL"), ["AL", "00180"])
        XCTAssertEqual(network.stopGroup(for: "00132"), ["00132", "00133"])

        let options = plan(network, "AL", "00132")

        // Both are Pareto-optimal: the bus leaves earlier, the train + bus arrives earlier.
        XCTAssertEqual(options.count, 2)
        let direct = options[0], mixed = options[1]
        XCTAssertEqual(direct.journeyLegs?.map(\.lineCode), ["18"])
        XCTAssertEqual(direct.departDate, date("06:50"))
        XCTAssertEqual(mixed.journeyLegs?.map(\.mode), [.train, .bus])
        XCTAssertEqual(mixed.journeyLegs?.map(\.tripNumber), ["1900", "2103"])
        XCTAssertEqual(mixed.journeyLegs?[0].alightStopCode, "OA")
        XCTAssertEqual(mixed.journeyLegs?[1].boardStopCode, "00137")
        XCTAssertEqual(mixed.journeyLegs?[1].alightStopCode, "00133")
        XCTAssertEqual(mixed.arrivalDate, date("08:05"))
        XCTAssertTrue(mixed.isMixedMode)
    }

    // MARK: - Overnight (through the GTFS parser)

    func testAfterMidnightTripsFromBothServiceDays() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = [
            "routes.txt": "route_id,route_short_name,route_long_name,route_type\nR40,40,Hamilton - Richmond Hill,3\n",
            "calendar_dates.txt": "service_id,date,exception_type\n20261020,20261020,1\n20261021,20261021,1\n",
            "trips.txt": """
                route_id,service_id,trip_id,trip_headsign,direction_id,route_variant
                R40,20261020,20261020-40-4001,40 East,0,40
                R40,20261021,20261021-40-4011,40 East,0,40
                R40,20261021,20261021-40-4013,40 East,0,40C
                R40,20261021,20261021-40-4015,40 East,0,40
                """,
            "stop_times.txt": """
                trip_id,arrival_time,departure_time,stop_id,stop_sequence,pickup_type,drop_off_type,stop_headsign
                20261020-40-4001,24:20:00,24:20:00,S2,2,0,0,"Headsign, with comma"
                20261020-40-4001,23:50:00,23:50:00,S1,1,0,0,
                20261020-40-4001,24:50:00,24:50:00,S3,3,0,0,
                20261021-40-4011,23:40:00,23:40:00,S1,1,0,0,
                20261021-40-4011,24:10:00,24:10:00,S2,2,0,0,
                20261021-40-4013,24:15:00,24:15:00,S2,1,0,0,
                20261021-40-4013,24:45:00,24:45:00,S4,2,0,0,
                20261021-40-4015,06:00:00,06:00:00,S2,1,0,0,
                20261021-40-4015,06:05:00,06:05:00,X9,2,1,1,
                20261021-40-4015,06:30:00,06:30:00,S3,3,0,0,
                """,
        ]
        for (name, text) in files { try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8) }

        let network = try Planner.network(gtfsDirectory: directory, serviceDate: dayStart.addingTimeInterval(13 * 3600))
        XCTAssertEqual(network.serviceDayStart, dayStart)
        XCTAssertNil(network.stopIndex["X9"], "Timing points that forbid pickup and drop-off are skipped")

        // Yesterday's 4001 is still running at 00:20 today.
        let early = plan(network, "S2", "S3", "00:00", "05:00")
        XCTAssertEqual(early.first?.departDate, date("00:20"))
        XCTAssertEqual(early.first?.arrivalDate, date("00:50"))
        XCTAssertEqual(early.first?.journeyLegs?.first?.tripNumber, "4001")

        // Tonight's 23:40 connects after midnight (24:10 + 3 min ≤ 24:15).
        let late = plan(network, "S1", "S4", "23:00", "23:59")
        XCTAssertEqual(late.count, 1)
        XCTAssertEqual(late.first?.departDate, date("23:40"))
        XCTAssertEqual(late.first?.arrivalDate, date("24:45"))
        XCTAssertEqual(late.first?.journeyLegs?.map(\.lineCode), ["40", "40C"])
    }

    // MARK: - Station with no trains today

    /// Niagara Falls GO has no weekday trains, but bus 12 leaves its bus terminal
    /// for Burlington GO and the Lakeshore West train (GO's own 12:58 option).
    /// The station must still be a search origin, linked to the terminal.
    func testStationWithoutTrainsTodayStillPlansFromItsBusTerminal() {
        let stops = [
            Planner.StopInput(id: "NI", name: "Niagara Falls GO", latitude: 43.108879, longitude: -79.063263),
            Planner.StopInput(id: "02408", name: "Niagara Falls Bus Terminal", latitude: 43.109189, longitude: -79.062989),
            Planner.StopInput(id: "BU", name: "Burlington GO", latitude: 43.340917, longitude: -79.809319),
            Planner.StopInput(id: "00177", name: "Burlington GO Bus", latitude: 43.341503, longitude: -79.808435),
            Planner.StopInput(id: "UN", name: "Union Station GO", latitude: 43.645195, longitude: -79.3806),
        ]
        let network = Planner.Network(trips: [
            trip("12", .bus, "12442", [("02408", "12:58"), ("00177", "13:58")]),
            trip("LW", .train, "1622", [("BU", "14:10"), ("UN", "15:15")], name: "Lakeshore West"),
        ], stops: stops, serviceDayStart: dayStart)

        XCTAssertNotNil(network.stopIndex["NI"], "Stations stay in the network on days without trains")
        XCTAssertEqual(network.stopGroup(for: "NI"), ["NI", "02408"])

        let options = plan(network, "NI", "UN", "12:00", "23:59")
        XCTAssertEqual(options.map(\.departDate), [date("12:58")])
        XCTAssertEqual(options.first?.journeyLegs?.map(\.lineCode), ["12", "LW"])
        XCTAssertEqual(options.first?.journeyLegs?.first?.boardStopCode, "02408")
        XCTAssertEqual(options.first?.arrivalDate, date("15:15"))
    }

    // MARK: - Dominance

    func testTransferOptionBeatenByLaterDirectTripIsRemoved() {
        let network = Planner.Network(trips: [
            trip("A", .bus, "1", [("O", "08:10"), ("D", "09:00")]),
            // 08:00 → 09:05 with a change: the 08:10 direct leaves later and arrives earlier.
            trip("B", .bus, "2", [("O", "08:00"), ("H", "08:20")]),
            trip("C", .bus, "3", [("H", "08:30"), ("D", "09:05")]),
            // 08:15 → 08:50 with a change: faster than any direct trip, so it stays.
            trip("B", .bus, "4", [("O", "08:15"), ("H", "08:30")]),
            trip("C", .bus, "5", [("H", "08:35"), ("D", "08:50")]),
        ], stops: [], serviceDayStart: dayStart)

        let options = plan(network, "O", "D")

        XCTAssertEqual(options.map(\.departDate), [date("08:10"), date("08:15")])
        XCTAssertEqual(options.map(\.transferCount), [0, 1])
        XCTAssertEqual(options[1].journeyLegs?.map(\.tripNumber), ["4", "5"])
    }

    func testParetoKeepsTradeOffsAndDropsWaitingCopies() {
        func journey(_ departure: String, _ arrival: String, legs: Int) -> Planner.Journey {
            Planner.Journey(legs: Array(repeating: .init(pattern: 0, trip: 0, boardPosition: 0, alightPosition: 1), count: legs),
                            departure: seconds(departure), arrival: seconds(arrival))
        }
        let kept = Planner.pareto([
            journey("08:00", "09:00", legs: 1),
            journey("07:50", "09:00", legs: 1), // same trip, just leaving earlier
            journey("08:00", "08:40", legs: 2), // faster with a change
            journey("08:00", "08:45", legs: 3), // slower than the 2-leg option, more changes
            journey("08:00", "09:00", legs: 1), // duplicate
        ])
        XCTAssertEqual(kept.map(\.arrival), [seconds("09:00"), seconds("08:40")])
        XCTAssertEqual(kept.map(\.transfers), [0, 1])
    }

    func testExtraTransferMustSaveFiveMinutesPerChange() {
        func journey(_ arrival: String, legs: Int) -> Planner.Journey {
            Planner.Journey(legs: Array(repeating: .init(pattern: 0, trip: 0, boardPosition: 0, alightPosition: 1), count: legs),
                            departure: seconds("08:00"), arrival: seconds(arrival))
        }
        let kept = Planner.pareto([
            journey("09:00", legs: 1),
            journey("08:56", legs: 2), // one change to save 4 min: hidden
            journey("08:55", legs: 2), // one change to save 5 min: shown
            journey("08:51", legs: 3), // two changes to save 9 min: hidden
            journey("08:44", legs: 3), // two changes, 11 min sooner than any 1-change option (08:55): shown
        ], slack: 5 * 60)
        XCTAssertEqual(kept.map(\.arrival), [seconds("09:00"), seconds("08:55"), seconds("08:44")])
        // Leaving earlier with a change only pays off if it arrives 5+ min sooner
        // than the later direct trip.
        func earlier(_ arrival: String) -> Planner.Journey {
            Planner.Journey(legs: Array(repeating: .init(pattern: 0, trip: 0, boardPosition: 0, alightPosition: 1), count: 2),
                            departure: seconds("07:55"), arrival: seconds(arrival))
        }
        XCTAssertEqual(Planner.pareto([journey("09:00", legs: 1), earlier("08:58")], slack: 5 * 60).count, 1)
        XCTAssertEqual(Planner.pareto([journey("09:00", legs: 1), earlier("08:50")], slack: 5 * 60).count, 2)
    }

    func testStationLinksItsBusBaysAndStopsNamedAfterIt() {
        // Streetsville GO: own bay at 43 m, parking-lot stop named after it at ~400 m,
        // and an unrelated street stop at ~300 m that is too far without the name.
        let stops = [
            Planner.StopInput(id: "SR", name: "Streetsville GO", latitude: 43.5800, longitude: -79.7100),
            Planner.StopInput(id: "00148", name: "Streetsville GO Bus", latitude: 43.5804, longitude: -79.7100),
            Planner.StopInput(id: "01436", name: "Streetsville GO Station Parking Lot", latitude: 43.5836, longitude: -79.7100),
            Planner.StopInput(id: "09999", name: "Queen St. S. @ Main St.", latitude: 43.5773, longitude: -79.7100),
        ]
        let network = Planner.Network(trips: [
            trip("MI", .train, "1", [("SR", "08:00"), ("UN", "08:40")]),
            trip("1", .bus, "2", [("00148", "08:00"), ("X1", "08:30")]),
            trip("2", .bus, "3", [("01436", "08:00"), ("X2", "08:30")]),
            trip("3", .bus, "4", [("09999", "08:00"), ("X3", "08:30")]),
        ], stops: stops, serviceDayStart: dayStart)

        XCTAssertEqual(network.stopGroup(for: "SR"), ["SR", "00148", "01436"])
        let station = network.stopIndex["SR"]!
        let walks = Dictionary(uniqueKeysWithValues: network.footpaths[Int(station)].map { (network.stopIDs[Int($0.to)], $0.seconds) })
        XCTAssertEqual(walks["00148"], 5 * 60, "Short walks keep the 5-minute platform-to-bay minimum")
        XCTAssertEqual(walks["01436"].map { $0 > 7 * 60 && $0 < 8 * 60 }, true, "400 m takes longer")
        XCTAssertNil(walks["09999"])
        XCTAssertTrue(Planner.Network.namePlacesStop("Union Station Bus Terminal", atStation: "Union Station GO"))
        XCTAssertTrue(Planner.Network.namePlacesStop("MacDonell St. @ Carden St. (Guelph Central GO)", atStation: "Guelph Central GO"))
        XCTAssertFalse(Planner.Network.namePlacesStop("Liverpool Rd. @ Pickering Pkwy.", atStation: "Pickering GO"))
    }

    func testRoundLimitAllowsAtMostThreeTransfers() {
        let chain = ["S0", "S1", "S2", "S3", "S4", "S5"]
        let trips = (0..<5).map { leg in
            trip("L\(leg)", .bus, "\(leg)", [(chain[leg], "08:\(leg)0"), (chain[leg + 1], "08:\(leg)5")])
        }
        let network = Planner.Network(trips: trips, stops: [], serviceDayStart: dayStart)
        XCTAssertEqual(plan(network, "S0", "S3").first?.transferCount, 2)
        XCTAssertEqual(plan(network, "S0", "S4").first?.transferCount, 3)
        XCTAssertTrue(plan(network, "S0", "S5").isEmpty)
    }

    func testKingCityToBramptonTrainAndThreeBuses() {
        let network = Planner.Network(trips: [
            trip("BR", .train, "first", [("KC", "20:05"), ("UN", "20:46")]),
            trip("21A", .bus, "second", [("02300", "21:05"), ("01246", "21:35")]),
            trip("48", .bus, "third", [("01439", "21:43"), ("00354", "21:56")]),
            trip("33E", .bus, "fourth", [("00354", "22:05"), ("00221", "22:24")]),
        ], stops: [], footpaths: [
            .init(from: "UN", to: "02300", seconds: 300),
            .init(from: "01246", to: "01439", seconds: 240),
        ], serviceDayStart: dayStart)
        let option = plan(network, "KC", "00221", "17:00").first
        XCTAssertEqual(option?.arrivalDate, date("22:24"))
        XCTAssertEqual(option?.journeyLegs?.map(\.lineCode), ["BR", "21A", "48", "33E"])
    }

    // MARK: - Merging into search results

    func testMergeKeepsJourneyTripsAndDropsBeatenTransfers() {
        func goTrip(_ number: String, _ depart: String, _ arrive: String, legs: Int, platform: String? = nil) -> GoViewModel.GoTrip {
            let legList = (0..<legs).map { index in
                GoViewModel.JourneyLeg(mode: .train, lineCode: "L\(index)", lineName: nil, tripNumber: index == 0 ? number : "\(number)-\(index)",
                    boardStopCode: nil, boardStopName: nil, alightStopCode: nil, alightStopName: nil,
                    departDate: date(depart), arriveDate: date(arrive))
            }
            return GoViewModel.GoTrip(tripNumber: number, lineCode: "L0", lineName: nil, departDate: date(depart), arrivalDate: date(arrive),
                duration: "", platform: platform, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
                status: .scheduled, statusDetail: nil, mode: .train, timelineStops: nil, journeyLegs: legs > 1 ? legList : nil)
        }
        let journey = [goTrip("100", "08:00", "09:00", legs: 1, platform: "4")]
        let merged = GoViewModel.merging([
            goTrip("100", "08:00", "09:00", legs: 1),          // same train: Journey's copy (with platform) stays
            goTrip("200", "07:50", "08:40", legs: 2),          // earlier and faster with a change: added
            goTrip("300", "07:58", "09:05", legs: 2),          // the 08:00 direct leaves later and arrives sooner: dropped
        ], into: journey)
        XCTAssertEqual(merged.map(\.tripNumber), ["200", "100"])
        XCTAssertEqual(merged.last?.platform, "4")
    }

    /// Niagara Falls → Union: Journey has one direct train (06:36), which must
    /// not stop All or Buses from planning the rest of the day.
    func testOneDirectTrainStillPlansConnectionsUnlessTrainsOnly() {
        let direct = GoViewModel.GoTrip(tripNumber: "1234", lineCode: "LW", lineName: nil, departDate: date("06:36"),
            arrivalDate: date("08:30"), duration: "", platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil, status: .scheduled, statusDetail: nil, mode: .train, timelineStops: nil)
        XCTAssertTrue(GoViewModel.plansConnections(around: [direct], mode: .both))
        XCTAssertTrue(GoViewModel.plansConnections(around: [direct], mode: .buses))
        XCTAssertFalse(GoViewModel.plansConnections(around: [direct], mode: .trains))
        XCTAssertTrue(GoViewModel.plansConnections(around: [], mode: .trains))
    }

    // MARK: - Parity with BusConnectionPlanner

    func testHolidayFixtureMatchesGOWebsiteThreeBusItinerary() throws {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "go_holiday_bus_gtfs", withExtension: "zip", subdirectory: "TestFixtures")
            ?? bundle.url(forResource: "go_holiday_bus_gtfs", withExtension: "zip"))
        let day = try XCTUnwrap(TransitDateParser.parseAPIDateTime("2026-10-12 00:00:00"))
        let network = try Planner.network(gtfsZip: Data(contentsOf: url), serviceDate: day)
        let start = try XCTUnwrap(TransitDateParser.parseAPIDateTime("2026-10-12 17:00:00"))

        let options = Planner.plan(in: network, from: "02617", to: "00132", earliest: start,
                                   latest: start.addingTimeInterval(8 * 3600), now: start)

        let departure = TransitDateParser.parseAPIDateTime("2026-10-12 17:26:00")
        let leaving = options.filter { $0.departDate == departure }
        // GO's website offers both: two changes arriving 19:10, or one arriving 19:15.
        XCTAssertEqual(leaving.map(\.transferCount).sorted(), [1, 2])
        XCTAssertEqual(leaving.first { $0.transferCount == 1 }?.journeyLegs?.map(\.lineCode), ["15", "47"])
        XCTAssertEqual(leaving.first { $0.transferCount == 1 }?.arrivalDate, TransitDateParser.parseAPIDateTime("2026-10-12 19:15:00"))
        let website = try XCTUnwrap(leaving.first { $0.transferCount == 2 })
        XCTAssertEqual(website.arrivalDate, TransitDateParser.parseAPIDateTime("2026-10-12 19:10:00"))
        XCTAssertEqual(website.journeyLegs?.map(\.lineCode), ["15", "16", "40C"])
        // Both walking transfers keep their distinct boarding stops.
        XCTAssertEqual(website.journeyLegs?.map(\.boardStopCode), ["02617", "00732", "01004"])
    }

    func testCurrentFeedKingCityEveningConnections() throws {
        let cached = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("go-bus-gtfs.zip")
        guard FileManager.default.fileExists(atPath: cached.path) else { throw XCTSkip("No cached GO feed") }
        let network = try Planner.network(gtfsZip: Data(contentsOf: cached), serviceDate: dayStart)
        guard !network.trips.isEmpty else { throw XCTSkip("Cached feed does not cover October 21, 2026") }
        let options = plan(network, "KC", "BR", "17:00")
        let departure = options.filter { $0.departDate == date("20:05") }
        XCTAssertFalse(departure.isEmpty)
        XCTAssertTrue(departure.contains { $0.arrivalDate <= date("22:24") })
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let report = departure.map { option in
            "\(formatter.string(from: option.departDate))–\(formatter.string(from: option.arrivalDate)): "
                + (option.journeyLegs ?? []).map { "\($0.lineCode ?? "?") \($0.boardStopCode ?? "?")→\($0.alightStopCode ?? "?")" }.joined(separator: " | ")
        }.joined(separator: "\n")
        let attachment = XCTAttachment(string: report)
        attachment.name = "King City evening connections"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testCurrentFeedBusOnlyKingCityToBramptonMatchesGO() throws {
        let cached = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("go-bus-gtfs.zip")
        guard FileManager.default.fileExists(atPath: cached.path) else { throw XCTSkip("No cached GO feed") }
        let network = try Planner.network(gtfsZip: Data(contentsOf: cached), serviceDate: dayStart)
        guard !network.trips.isEmpty else { throw XCTSkip("Feed does not cover October 21") }
        let model = ShellAddRouteModel()
        model.commitRoute(fromCode: "KC", fromName: "King City", toCode: "BR", toName: "Brampton", mode: .both, routeLabel: nil)
        model.setServiceMode(.buses)
        let options = model.filteredTrips(plan(network, "KC", "BR", "17:30", "28:00"))
        let first = try XCTUnwrap(options.first)
        XCTAssertEqual(first.departDate, date("22:55"))
        XCTAssertEqual(first.arrivalDate, date("25:06"))
        XCTAssertEqual(first.journeyLegs?.map(\.lineCode), ["65E", "31K"])
        XCTAssertEqual(first.journeyLegs?.first?.boardStopCode, "00027")
        XCTAssertTrue(options.allSatisfy { $0.legs.allSatisfy { $0.mode == .bus } })
    }

    // MARK: - Full GO feed (opt-in benchmark)

    /// Set TEST_RUNNER_RAPTOR_GTFS_ZIP to a GO-GTFS.zip path, or run once the
    /// app has cached the feed, to time a real parse and queries.
    func testFullFeedTimingsAndMemory() throws {
        let cached = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("go-bus-gtfs.zip")
        let path = ProcessInfo.processInfo.environment["RAPTOR_GTFS_ZIP"] ?? cached.path
        guard FileManager.default.fileExists(atPath: path) else { throw XCTSkip("No GO GTFS zip at \(path)") }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let serviceDate = ProcessInfo.processInfo.environment["RAPTOR_SERVICE_DATE"]
            .flatMap { TransitDateParser.parseAPIDateTime("\($0) 12:00:00") } ?? Date()

        let before = Self.footprint()
        let clock = ContinuousClock()
        var network: Planner.Network!
        let parse = try clock.measure { network = try Planner.network(gtfsZip: data, serviceDate: serviceDate) }
        let after = Self.footprint()
        XCTAssertGreaterThan(network.patterns.count, 50)

        var report = [
            "RAPTOR parse \(Self.ms(parse)) ms; stops \(network.stopIDs.count), patterns \(network.patterns.count), "
                + "trips \(network.trips.count), stop events \(network.arrivals.count); "
                + "footprint +\(Self.megabytes(after - before)) MB (now \(Self.megabytes(after)) MB)",
        ]
        let start = network.serviceDayStart
        for (from, to) in [("KC", "BR"), ("AL", "00132"), ("02617", "00132"), ("OS", "KI"), ("UN", "NI")] {
            var options: [GoViewModel.GoTrip] = []
            let elapsed = clock.measure {
                options = Planner.plan(in: network, from: from, to: to, earliest: start,
                                       latest: start.addingTimeInterval(28 * 3600))
            }
            let transfers = Dictionary(grouping: options, by: \.transferCount).mapValues(\.count)
                .sorted { $0.key < $1.key }.map { "\($0.key)x\($0.value)" }.joined(separator: " ")
            let repaired = Planner.search(in: network, from: network.stopGroup(for: from), to: network.stopGroup(for: to),
                                          earliest: 0, latest: 28 * 3600).repairedDepartures
            report.append("RAPTOR \(from)→\(to) whole day: \(Self.ms(elapsed)) ms, \(options.count) options [transfers \(transfers)], re-planned \(repaired)"
                + (options.first.map { " first \($0.journeyLegs?.compactMap(\.lineCode).joined(separator: ">") ?? "")" } ?? ""))
        }
        let peak = clock.measure {
            _ = Planner.plan(in: network, from: "KC", to: "BR", earliest: start.addingTimeInterval(7 * 3600),
                             latest: start.addingTimeInterval(9 * 3600))
        }
        report.append("RAPTOR KC→BR 07:00–09:00: \(Self.ms(peak)) ms")
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        for (from, to) in [("KC", "BR"), ("AL", "00132")] {
            for option in Planner.plan(in: network, from: from, to: to, earliest: start.addingTimeInterval(6 * 3600),
                                       latest: start.addingTimeInterval(10 * 3600)) {
                let legs = (option.journeyLegs ?? []).map {
                    "\($0.lineCode ?? "?")#\($0.tripNumber ?? "?") \($0.boardStopCode ?? "?")→\($0.alightStopCode ?? "?")"
                }
                report.append("  \(from)→\(to) \(formatter.string(from: option.departDate))–\(formatter.string(from: option.arrivalDate)) "
                    + legs.joined(separator: " | "))
            }
        }
        let text = report.joined(separator: "\n")
        print(text)
        if let reportPath = ProcessInfo.processInfo.environment["RAPTOR_REPORT"] {
            try text.write(toFile: reportPath, atomically: true, encoding: .utf8)
        }
        let attachment = XCTAttachment(string: text)
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private static func ms(_ duration: Duration) -> String {
        String(format: "%.1f", Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15)
    }

    private static func megabytes(_ bytes: Int64) -> String { String(format: "%.1f", Double(bytes) / 1_048_576) }

    private static func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }
}
