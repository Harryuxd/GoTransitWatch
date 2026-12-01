import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class RoutesNextServiceTests: XCTestCase {
    private final class WeekdayService: GOTransitService {
        let target: Date
        var holdRefresh = false
        var hasService = true
        var holdFutureSchedule = false
        let futureStarted = AsyncStream<Void>.makeStream()
        let futureRelease = AsyncStream<Void>.makeStream()
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        init(target: Date) { self.target = target; super.init() }
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }
        override func getNextService(stopCode: String) async throws -> NextServiceResponse {
            if holdRefresh {
                started.continuation.yield(())
                var gate = release.stream.makeAsyncIterator()
                _ = await gate.next()
            }
            return try JSONDecoder().decode(NextServiceResponse.self, from: Data(#"{"NextService":{"Lines":[]}}"#.utf8))
        }
        override func getUnionDepartures() async throws -> UnionDeparturesResponse { throw APIError.noData }
        override func getFares(from: String, to: String) async throws -> FaresResponse {
            try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_minimal")
        }
        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            Data(#"{"SchJourneys":[]}"#.utf8)
        }
        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            guard hasService, Calendar.current.isDate(date, inSameDayAs: target) else {
                return try JSONDecoder().decode(ScheduleJourneyResponse.self, from: Data(#"{"SchJourneys":[]}"#.utf8))
            }
            if holdFutureSchedule {
                futureStarted.continuation.yield(())
                var gate = futureRelease.stream.makeAsyncIterator()
                _ = await gate.next()
            }
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            let day = formatter.string(from: target)
            let text = """
            {"SchJourneys":[{"Date":"\(day)","From":"UN","To":"BR","Services":[{"Type":"T","Code":"KI","StartTime":"\(day) 12:00:00","EndTime":"\(day) 12:45:00","Trips":{"Trip":[{"Number":"3539","Line":"KI","Type":"T","Stops":{"Stop":[{"Code":"UN","Order":1,"Time":"\(day) 12:00:00"},{"Code":"BR","Order":2,"Time":"\(day) 12:45:00"}]}}]}}]}]}
            """
            return try JSONDecoder().decode(ScheduleJourneyResponse.self, from: Data(text.utf8))
        }
    }

    /// Route 12 tomorrow morning. Today is empty. Rail lookups are counted so the
    /// search can't hide a week-long timetable scan behind the bus schedule.
    private final class NextDayBusService: GOTransitService {
        var railCalls = 0
        var scheduleCalls = 0
        override func getAllStops() async throws -> StopListResponse {
            try JSONDecoder().decode(StopListResponse.self, from: Data(#"{"Stops":[]}"#.utf8))
        }
        override func getNextService(stopCode: String) async throws -> NextServiceResponse {
            try JSONDecoder().decode(NextServiceResponse.self, from: Data(#"{"NextService":{"Lines":[]}}"#.utf8))
        }
        override func getUnionDepartures() async throws -> UnionDeparturesResponse { throw APIError.noData }
        override func getFares(from: String, to: String) async throws -> FaresResponse {
            try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_minimal")
        }
        override func getJourney(date: String, fromStop: String, toStop: String,
                                 startTime: String, maxJourney: Int = 3) async throws -> Data {
            Data(#"{"SchJourneys":[]}"#.utf8)
        }
        override func getRailGTFSJourneys(for date: Date, from: String, to: String) async throws -> ScheduleJourneyResponse {
            railCalls += 1
            return try JSONDecoder().decode(ScheduleJourneyResponse.self, from: Data(#"{"SchJourneys":[]}"#.utf8))
        }
        override func getScheduleByLine(date: String, lineCode: String, direction: String) async throws -> ScheduleLineResponse {
            scheduleCalls += 1
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_CA_POSIX")
            formatter.dateFormat = "yyyyMMdd"
            let tomorrow = formatter.string(from: Calendar.current.date(byAdding: .day, value: 1, to: Date())!)
            guard date == tomorrow, lineCode == "12" else {
                return try JSONDecoder().decode(ScheduleLineResponse.self, from: Data(#"{"Lines":{"Line":[]}}"#.utf8))
            }
            let body = """
            {"Lines":{"Line":[{"Code":"12","Direction":"\(direction)","Type":"B","Trip":[{"Number":"1201","Display":"12 Niagara Falls / Burlington","Stops":{"Stop":[{"Code":"T120A","Order":"1","Time":"08:10","IsMajor":true},{"Code":"T120B","Order":"2","Time":"09:05","IsMajor":true}]}}]}]}}
            """
            return try JSONDecoder().decode(ScheduleLineResponse.self, from: Data(body.utf8))
        }
    }

    /// The view model paints from the Union → Bramalea board saved on disk before
    /// it calls the fake service. Clear it so a board saved by the app or an
    /// earlier run can't decide what these tests see.
    private func clearSavedUnionBramaleaBoards() {
        let store = SharedDefaults.userDefaults()
        for key in store.dictionaryRepresentation().keys
        where key.hasPrefix("transit.cache.v1.trips.v2.UN|BR|") {
            store.removeObject(forKey: key)
        }
    }

    override func setUp() async throws { clearSavedUnionBramaleaBoards() }
    override func tearDown() async throws { clearSavedUnionBramaleaBoards() }

    func testNextServiceAfterLongWeekendSurvivesRefreshAndCanBeOpened() async throws {
        let target = Calendar.current.date(byAdding: .day, value: 4, to: Date())!
        let service = WeekdayService(target: target)
        let settings = AppSettings(defaults: UserDefaults(suiteName: "NextService-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: service, settings: settings, persistsRouteSelection: false)
        model.plansWithLocalNetwork = false
        model.fromStation = .union
        model.toStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        await model.loadTrips(forceScheduleRefresh: true)
        let suggested = try XCTUnwrap(model.nextAvailableTrip)
        XCTAssertTrue(Calendar.current.isDate(suggested.departDate, inSameDayAs: target))
        XCTAssertNotNil(model.serviceDateNotice)
        XCTAssertFalse(model.isLoading)

        service.holdRefresh = true
        let refresh = Task { await model.loadTrips(forceScheduleRefresh: true) }
        var gate = service.started.stream.makeAsyncIterator()
        _ = await gate.next()
        XCTAssertEqual(model.nextAvailableTrip?.id, suggested.id,
                       "Refresh must retain the Show weekday trains action")
        service.release.continuation.yield(())
        await refresh.value
        XCTAssertEqual(model.nextAvailableTrip?.id, suggested.id)
        model.showNextServiceDay()
        XCTAssertTrue(Calendar.current.isDate(model.selectedServiceDate, inSameDayAs: target))
        model.stopAutoRefresh()
    }

    func testSearchKeepsLoadingWhileFindingServiceBeyondRollingHorizon() async throws {
        let today = Calendar.current.startOfDay(for: Date())
        let target = Calendar.current.date(byAdding: .day, value: 4, to: today)!
        let service = WeekdayService(target: target)
        service.holdFutureSchedule = true
        let settings = AppSettings(defaults: UserDefaults(suiteName: "SearchNextService-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: service, settings: settings, persistsRouteSelection: false,
                                showsUpcomingDepartures: true, offersNextServiceDay: true)
        model.plansWithLocalNetwork = false
        model.fromStation = .union
        model.toStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        let load = Task { await model.loadTrips(forceScheduleRefresh: true) }
        var gate = service.futureStarted.stream.makeAsyncIterator()
        _ = await gate.next()
        XCTAssertTrue(model.isLoading, "Search must not show an empty/error state while looking for the next service day")
        XCTAssertTrue(model.isSearchingTrips)
        XCTAssertTrue(model.trips.isEmpty)
        XCTAssertNil(model.serviceDateNotice)
        service.futureRelease.continuation.yield(())
        await load.value
        XCTAssertFalse(model.isLoading)
        XCTAssertFalse(model.isSearchingTrips)
        XCTAssertTrue(Calendar.current.isDate(model.selectedServiceDate, inSameDayAs: today))
        XCTAssertTrue(Calendar.current.isDate(try XCTUnwrap(model.nextAvailableTrip).departDate, inSameDayAs: target))
        XCTAssertNotNil(model.serviceDateNotice)
        XCTAssertTrue(model.trips.contains { Calendar.current.isDate($0.departDate, inSameDayAs: target) },
                      "Depart now lists the next service day's trips")
        service.holdFutureSchedule = false
        model.showNextServiceDay()
        XCTAssertTrue(Calendar.current.isDate(model.selectedServiceDate, inSameDayAs: target))
        model.stopAutoRefresh()
    }

    func testSearchListsTomorrowBusTripsWithoutScanningTheWeek() async throws {
        let service = NextDayBusService()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "NextDayBus-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: service, settings: settings, persistsRouteSelection: false,
                                showsUpcomingDepartures: true, offersNextServiceDay: true)
        model.plansWithLocalNetwork = false
        model.configureInitialServiceMode(.both)
        let from = GOStation.transient(code: "T120A", name: "Niagara Falls Bus Terminal", locationType: "Bus Terminal")
        let to = GOStation.transient(code: "T120B", name: "Confederation GO", locationType: "Bus Terminal")
        model.selectRoute(from: from, to: to, lineCode: "12")
        await model.reloadTrips(forceScheduleRefresh: true)
        XCTAssertFalse(model.isLoading)
        XCTAssertEqual(service.railCalls, 0, "A bus route must not parse the rail timetable while looking for tomorrow")
        let trip = try XCTUnwrap(model.trips.first { $0.tripNumber == "1201" })
        XCTAssertTrue(Calendar.current.isDateInTomorrow(trip.departDate))
        XCTAssertLessThanOrEqual(service.scheduleCalls, 36, "Tomorrow's route is a couple of schedule lookups, not a week of them")
        model.stopAutoRefresh()
    }

    func testSuccessfulRefreshClearsRemovedFutureService() async throws {
        let service = WeekdayService(target: Calendar.current.date(byAdding: .day, value: 4, to: Date())!)
        let settings = AppSettings(defaults: UserDefaults(suiteName: "RemovedService-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(service: service, settings: settings, persistsRouteSelection: false)
        model.plansWithLocalNetwork = false
        model.fromStation = .union
        model.toStation = try XCTUnwrap(GOStation.station(forStopCode: "BR"))
        await model.loadTrips(forceScheduleRefresh: true)
        XCTAssertNotNil(model.nextAvailableTrip)
        service.hasService = false
        await model.loadTrips(forceScheduleRefresh: true)
        XCTAssertNil(model.nextAvailableTrip)
        XCTAssertNil(model.serviceDateNotice)
    }

}
