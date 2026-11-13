import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class JourneyBoardingPlatformsTests: XCTestCase {
    private func leg(_ number: String = "3900", stop: String = "UN", time: String = "2026-10-21 08:00:00") -> GoViewModel.JourneyLeg {
        let depart = TransitDateParser.parseAPIDateTime(time)!
        return .init(mode: .train, lineCode: "KI", lineName: "Kitchener", tripNumber: number,
                     boardStopCode: stop, boardStopName: stop, alightStopCode: "BR", alightStopName: "Brampton",
                     departDate: depart, arriveDate: depart.addingTimeInterval(3600))
    }

    private func next(_ json: String) throws -> [TripService] {
        try JSONDecoder().decode([TripService].self, from: Data(json.utf8))
    }

    private func board(_ json: String) throws -> [UnionDepartureTrip] {
        try JSONDecoder().decode([UnionDepartureTrip].self, from: Data(json.utf8))
    }

    func testConnectingTrainUsesItsOwnNumberAndServiceDate() throws {
        let values = try next(#"[{"TripNumber":"800","ScheduledDepartureTime":"2026-10-21 08:00:00","ActualPlatform":"1"},{"TripNumber":"3900","ScheduledDepartureTime":"2026-10-20 08:00:00","ActualPlatform":"2"}]"#)
        let departures = try board(#"[{"TripNumber":"3900","Time":"2026-10-21 08:00:00","Platform":"9 & 10"}]"#)
        XCTAssertEqual(JourneyBoardingPlatforms.resolve(leg: leg(), nextServices: values, unionDepartures: departures), "9/10")
        XCTAssertNil(JourneyBoardingPlatforms.resolve(leg: leg(), nextServices: values, unionDepartures: []))
        XCTAssertNil(JourneyBoardingPlatforms.resolve(leg: leg(stop: "KC"), nextServices: [], unionDepartures: departures))
    }

    func testActualThenPublishedBoardThenScheduledPlatformPriority() throws {
        let scheduled = try next(#"[{"TripNumber":"3900","ScheduledDepartureTime":"2026-10-21 08:00:00","ScheduledPlatform":"4","ActualPlatform":""}]"#)
        let actual = try next(#"[{"TripNumber":"3900","ScheduledDepartureTime":"2026-10-21 08:00:00","ScheduledPlatform":"4","ActualPlatform":"12"}]"#)
        let departures = try board(#"[{"TripNumber":"3900","Time":"2026-10-21 08:00:00","Platform":"9"}]"#)
        XCTAssertEqual(JourneyBoardingPlatforms.resolve(leg: leg(), nextServices: scheduled, unionDepartures: []), "4 · Scheduled")
        XCTAssertEqual(JourneyBoardingPlatforms.resolve(leg: leg(), nextServices: scheduled, unionDepartures: departures), "9")
        XCTAssertEqual(JourneyBoardingPlatforms.resolve(leg: leg(), nextServices: actual, unionDepartures: departures), "12 · was 4")
    }

    func testUnannouncedAndMalformedPlatformsStayUnknown() throws {
        let departures = try board(#"[{"TripNumber":"3900","Time":"2026-10-21 08:00:00","Platform":"-"}]"#)
        let values = try next(#"[{"TripNumber":"3900","ScheduledDepartureTime":"2026-10-21 08:00:00","ScheduledPlatform":"0800"}]"#)
        XCTAssertNil(JourneyBoardingPlatforms.resolve(leg: leg(), nextServices: values, unionDepartures: departures))
    }

    private class Service: GOTransitService {
        override func getTripSchedule(date: String, tripNumber: String) async throws -> Data { throw APIError.noData }
        var stops: [String] = []
        var unionRequests = 0
        override func getUnionDepartures() async throws -> UnionDeparturesResponse {
            unionRequests += 1
            return try JSONDecoder().decode(UnionDeparturesResponse.self, from: Data(#"{"AllDepartures":{"Trip":[{"TripNumber":"3900","Time":"2026-10-21 08:00:00","Platform":"9"}]}}"#.utf8))
        }
        override func getNextService(stopCode: String) async throws -> NextServiceResponse {
            stops.append(stopCode)
            throw APIError.noData
        }
    }

    func testLoadsEachBoardingStopOnceAndKeepsBoardWhenNextServiceFails() async {
        let service = Service()
        let legs = [leg("800", stop: "KC"), leg(), leg("3902")]
        let result = await JourneyBoardingPlatforms.load(legs: legs, service: service,
            now: TransitDateParser.parseAPIDateTime("2026-10-21 07:00:00")!)
        XCTAssertEqual(service.unionRequests, 1)
        XCTAssertEqual(service.stops.sorted(), ["KC", "UN"])
        XCTAssertEqual(result, [legs[1].id: "9"])
    }

    private final class ScheduledService: Service {
        override func getTripSchedule(date: String, tripNumber: String) async throws -> Data {
            Data(#"{"Trips":{"Stops":[{"Code":"KC","Track":{"Scheduled":"2","Actual":""}}]}}"#.utf8)
        }
    }

    func testDetailsUseScheduledPlatformWhenLiveFeedsHaveNoPlatform() async {
        let boarding = leg(UUID().uuidString, stop: "KC")
        let result = await JourneyBoardingPlatforms.load(legs: [boarding], service: ScheduledService(),
            now: boarding.departDate!.addingTimeInterval(-3600))
        XCTAssertEqual(result[boarding.id], "2 · Scheduled")
    }

    func testPastDetailsCanStillShowScheduledPlatformWithoutLiveRequests() async {
        let service = ScheduledService()
        let boarding = leg(UUID().uuidString, stop: "KC")
        let result = await JourneyBoardingPlatforms.load(legs: [boarding], service: service,
            now: boarding.arriveDate!.addingTimeInterval(3600))
        XCTAssertEqual(result[boarding.id], "2 · Scheduled")
        XCTAssertTrue(service.stops.isEmpty)
        XCTAssertEqual(service.unionRequests, 0)
    }

    func testPastTripsDoNotFetchLivePlatforms() async {
        let service = Service()
        let result = await JourneyBoardingPlatforms.load(legs: [leg()], service: service,
            now: TransitDateParser.parseAPIDateTime("2026-10-21 10:00:00")!)
        XCTAssertTrue(result.isEmpty)
        XCTAssertTrue(service.stops.isEmpty)
        XCTAssertEqual(service.unionRequests, 0)
    }

    private func nextService(_ json: String) throws -> NextServiceData? {
        try JSONDecoder().decode(NextServiceResponse.self, from: Data(json.utf8)).nextService
    }

    private func busLeg(_ number: String = "16381", stop: String = "02300") -> GoViewModel.JourneyLeg {
        let depart = TransitDateParser.parseAPIDateTime("2026-11-12 08:00:00")!
        return .init(mode: .bus, lineCode: "16", lineName: "Hamilton / Toronto", tripNumber: number,
                     boardStopCode: stop, boardStopName: "Union Bus Terminal", alightStopCode: "02055",
                     alightStopName: "Hamilton", departDate: depart, arriveDate: depart.addingTimeInterval(3600))
    }

    func testFlatBusRowsCarryTheirOwnStopCodeAndKeepTheirGate() throws {
        let data = try nextService(#"{"NextService":{"Lines":[{"StopCode":"02300","LineCode":"16","TripNumber":"16381","ScheduledDepartureTime":"2026-11-12 08:00:00","ScheduledPlatform":"9","ActualPlatform":"11"}]}}"#)
        let trips = JourneyBoardingPlatforms.boardingTrips(in: data, stopCode: "02300")
        XCTAssertEqual(trips.count, 1)
        XCTAssertEqual(JourneyBoardingPlatforms.resolve(leg: busLeg(), nextServices: trips, unionDepartures: []), "11 · was 9")
        XCTAssertEqual(JourneyBoardingPlatforms.boardingTrips(in: data, stopCode: "2300").count, 1)
    }

    func testNestedRowsRelyOnTheEnvelopeStopCode() throws {
        let data = try nextService(#"{"NextService":{"StopCode":"KC","Lines":[{"LineCode":"BR","Trips":[{"TripNumber":"800","ScheduledDepartureTime":"2026-10-21 08:00:00","ActualPlatform":"1"}]}]}}"#)
        XCTAssertEqual(JourneyBoardingPlatforms.boardingTrips(in: data, stopCode: "KC").count, 1)
        XCTAssertTrue(JourneyBoardingPlatforms.boardingTrips(in: data, stopCode: "UN").isEmpty)
    }

    func testRowsForAnotherStopOrNoStopAreNeverBorrowed() throws {
        let data = try nextService(#"{"NextService":{"StopCode":"02300","Lines":[{"StopCode":"00221","TripNumber":"16381","ScheduledDepartureTime":"2026-11-12 08:00:00","ActualPlatform":"4"}]}}"#)
        XCTAssertTrue(JourneyBoardingPlatforms.boardingTrips(in: data, stopCode: "02300").isEmpty)
        let unidentified = try nextService(#"{"NextService":{"Lines":[{"TripNumber":"16381","ScheduledDepartureTime":"2026-11-12 08:00:00","ActualPlatform":"4"}]}}"#)
        XCTAssertTrue(JourneyBoardingPlatforms.boardingTrips(in: unidentified, stopCode: "02300").isEmpty)
    }

    func testBlankAndUnknownBusGatesStayUnknown() throws {
        let data = try nextService(#"{"NextService":{"Lines":[{"StopCode":"00221","TripNumber":"16381","ScheduledDepartureTime":"2026-11-12 08:00:00","ScheduledPlatform":"*","ActualPlatform":""}]}}"#)
        let trips = JourneyBoardingPlatforms.boardingTrips(in: data, stopCode: "00221")
        XCTAssertNil(JourneyBoardingPlatforms.resolve(leg: busLeg(stop: "00221"), nextServices: trips, unionDepartures: []))
    }

    func testLocationCardOnlyAppliesToOneTrain() {
        XCTAssertTrue(TripDetailJourney.showsTrainPosition(firstLegMode: .train, legCount: 1))
        XCTAssertFalse(TripDetailJourney.showsTrainPosition(firstLegMode: .train, legCount: 2))
        XCTAssertFalse(TripDetailJourney.showsTrainPosition(firstLegMode: .bus, legCount: 1))
    }
}
