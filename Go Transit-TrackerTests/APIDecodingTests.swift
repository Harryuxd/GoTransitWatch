import XCTest
@testable import Go_Transit_Tracker

final class APIDecodingTests: XCTestCase {
    func testDecode_unionDepartures_minimal() throws {
        let response = try TestFixtures.decodeJSON(UnionDeparturesResponse.self, named: "union_departures_minimal")
        XCTAssertEqual(response.allDepartures?.trip?.count, 1)
        XCTAssertEqual(response.allDepartures?.trip?.first?.tripNumber, "7432")
        XCTAssertEqual(response.allDepartures?.trip?.first?.stops?.last?.code, "BR")
    }

    func testDecode_nextService_minimal() throws {
        let response = try TestFixtures.decodeJSON(NextServiceResponse.self, named: "next_service_minimal")
        XCTAssertEqual(response.nextService?.stopCode, "UN")
        XCTAssertEqual(response.nextService?.lines?.first?.lineCode, "KI")
        XCTAssertEqual(response.nextService?.lines?.first?.extractedTrips.first?.tripNumber, "7432")
    }

    /// Live Stop/NextService/OA on 2026-11-12: flat `Lines` rows, StopCode on each row, none on the envelope.
    func testDecode_nextService_currentFlatRows() throws {
        let response = try TestFixtures.decodeJSON(NextServiceResponse.self, named: "nextservice_flat_oakville")
        XCTAssertNil(response.nextService?.stopCode)
        let trips = JourneyBoardingPlatforms.boardingTrips(in: response.nextService, stopCode: "OA")
        XCTAssertEqual(trips.map(\.tripNumber), ["1031", "1032", "1033", "1729"])
        XCTAssertTrue(JourneyBoardingPlatforms.boardingTrips(in: response.nextService, stopCode: "BO").isEmpty)

        let trip = try XCTUnwrap(trips.first)
        XCTAssertEqual(trip.scheduledDepartureTime, "2026-11-12 20:00:00")
        XCTAssertEqual(trip.computedDepartureTime, "2026-11-12 20:00:54")
        XCTAssertEqual(trip.resolvedPlatform, "2 · was 1")
        XCTAssertEqual(trip.destinationName, "LW - Aldershot GO")
        XCTAssertEqual(trips.map { DepartureStatus(fromString: $0.status) }, [.onTime, .onTime, .onTime, .onTime])
    }

    func testNextServiceDelay_requiresAFullMinute() {
        let scheduled = Date(timeIntervalSince1970: 0)
        XCTAssertNil(LiveActivityTripUpdater.nextServiceDelayMinutes(scheduled: scheduled, computed: scheduled.addingTimeInterval(54)))
        XCTAssertEqual(LiveActivityTripUpdater.nextServiceDelayMinutes(scheduled: scheduled, computed: scheduled.addingTimeInterval(78)), 1)
        XCTAssertEqual(LiveActivityTripUpdater.nextServiceDelayMinutes(scheduled: scheduled, computed: scheduled.addingTimeInterval(240)), 4)
        XCTAssertNil(LiveActivityTripUpdater.nextServiceDelayMinutes(scheduled: scheduled, computed: scheduled.addingTimeInterval(-120)))
    }

    func testDecode_stops_list_flat() throws {
        let response = try TestFixtures.decodeJSON(StopListResponse.self, named: "stops_list_minimal")
        XCTAssertEqual(response.stops?.count, 1)
        XCTAssertEqual(response.stops?.first?.stopCode, "UN")
    }

    func testDecode_stops_stations_wrapper() throws {
        let response = try TestFixtures.decodeJSON(StopListResponse.self, named: "stops_stations_wrapper")
        XCTAssertEqual(response.stops?.first?.stopCode, "BR")
    }

    func testDecode_serviceAlerts_minimal() throws {
        let response = try TestFixtures.decodeJSON(AlertsResponse.self, named: "service_alerts_minimal")
        XCTAssertEqual(response.serviceAlerts?.count, 1)
        XCTAssertEqual(response.serviceAlerts?.first?.alertTitle, "Kitchener delays")
    }

    func testDecode_stopDetails_minimal() throws {
        let response = try TestFixtures.decodeJSON(StopDetailsResponse.self, named: "stop_details_minimal")
        XCTAssertEqual(response.stop?.code, "UN")
        XCTAssertEqual(response.stop?.latitudeValue, 43.6452)
    }

    func testDecode_activeTrains_glance() throws {
        let response = try TestFixtures.decodeJSON(ActiveTrainsResponse.self, named: "active_trains_minimal")
        XCTAssertEqual(response.activeTrains.count, 1)
        XCTAssertEqual(response.activeTrains.first?.tripNumber, "7432")
        XCTAssertEqual(response.activeTrains.first?.atStationCode, "UN")
        XCTAssertEqual(response.activeTrains.first?.isInMotion, false)
    }

    func testDecode_fares_minimal() throws {
        let response = try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_minimal")
        XCTAssertFalse(response.fares.isEmpty)
    }

    func testUnionDepartureTrip_mode_train() throws {
        let response = try TestFixtures.decodeJSON(UnionDeparturesResponse.self, named: "union_departures_minimal")
        let trip = try XCTUnwrap(response.allDepartures?.trip?.first)
        XCTAssertEqual(trip.mode, .train)
        XCTAssertEqual(trip.departureStatus, .scheduled)
    }

    func testLineService_modifiedStatus_mapsToOnTimeTrip() throws {
        let response = try TestFixtures.decodeJSON(NextServiceResponse.self, named: "next_service_minimal")
        let line = try XCTUnwrap(response.nextService?.lines?.first)
        let trip = try XCTUnwrap(line.extractedTrips.first)
        XCTAssertEqual(DepartureStatus(fromString: trip.status), .onTime)
    }

    func testStopDestination_extract_from_fares_payload() throws {
        let response = try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_minimal")
        XCTAssertNotNil(response.primaryFare)
    }

    // MARK: - Bus / mixed Journey decoding

    func testDecode_journey_busAndMixed_structure() throws {
        let response = try TestFixtures.decodeJSON(ScheduleJourneyResponse.self, named: "journey_bus_mixed")
        let journey = try XCTUnwrap(response.schJourneys?.first)
        XCTAssertEqual(journey.from, "02799")
        XCTAssertEqual(journey.to, "00100")

        let services = try XCTUnwrap(journey.services)
        XCTAssertEqual(services.count, 2)

        // Service 0: pure-bus itinerary with one transfer (two bus trips).
        let busService = services[0]
        let busTrips = try XCTUnwrap(busService.trips?.trip)
        XCTAssertEqual(busTrips.count, 2)
        XCTAssertEqual(busTrips.map { $0.line }, ["40", "41"])
        // Transfer stop chains: first alights where second boards.
        XCTAssertEqual(busTrips[0].stops?.stop?.last?.code, "02730")
        XCTAssertEqual(busTrips[1].stops?.stop?.first?.code, "02730")

        // Service 1: mixed bus + train itinerary.
        let mixedService = services[1]
        let mixedTrips = try XCTUnwrap(mixedService.trips?.trip)
        XCTAssertEqual(mixedTrips.count, 2)
        XCTAssertEqual(mixedTrips.map { $0.line }, ["40", "LW"])
    }

    /// Bus vs train is inferred from the journey `Line` code: rail lines resolve
    /// via `GOLine.find`, numeric codes (bus routes) do not.
    func testJourney_lineCode_classifiesBusVsTrain() throws {
        let response = try TestFixtures.decodeJSON(ScheduleJourneyResponse.self, named: "journey_bus_mixed")
        let journey = try XCTUnwrap(response.schJourneys?.first)
        let mixedTrips = try XCTUnwrap(journey.services?[1].trips?.trip)

        let busLeg = mixedTrips[0]
        let trainLeg = mixedTrips[1]

        XCTAssertNil(GOLine.find(code: busLeg.line), "Numeric route 40 should not resolve to a rail line")
        XCTAssertNotNil(GOLine.find(code: trainLeg.line), "LW should resolve to Lakeshore West")
        XCTAssertEqual(GOLine.find(code: trainLeg.line)?.name, "Lakeshore West")
    }

    // MARK: - Dual fare (e-ticket + PRESTO)

    func testDecode_fares_dual_adultETicketAndPresto() throws {
        let response = try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_dual")
        let dual = try XCTUnwrap(response.adultDualFare)
        XCTAssertEqual(try XCTUnwrap(dual.eTicketAdult), 13.60, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(dual.prestoAdult), 11.44, accuracy: 0.001)
        XCTAssertTrue(dual.hasAny)

        let summary = try XCTUnwrap(dual.summaryLine)
        XCTAssertTrue(summary.contains("e-ticket"), "Expected e-ticket segment in \(summary)")
        XCTAssertTrue(summary.contains("PRESTO"), "Expected PRESTO segment in \(summary)")
        XCTAssertTrue(summary.contains("·"), "Expected both fares joined in \(summary)")
    }

    func testFaresDual_studentTicketsExcludedFromAdult() throws {
        let response = try TestFixtures.decodeJSON(FaresResponse.self, named: "fares_dual")
        let dual = try XCTUnwrap(response.adultDualFare)
        // Student PRESTO ($9.15) must not undercut the adult PRESTO amount.
        XCTAssertEqual(try XCTUnwrap(dual.prestoAdult), 11.44, accuracy: 0.001)
    }

    // MARK: - JourneyLeg intermediate stops

    func testDecode_journey_intermediateStops_present() throws {
        let response = try TestFixtures.decodeJSON(ScheduleJourneyResponse.self, named: "journey_bus_intermediate")
        let journey = try XCTUnwrap(response.schJourneys?.first)
        let trip = try XCTUnwrap(journey.services?.first?.trips?.trip?.first)
        let stops = try XCTUnwrap(trip.stops?.stop)

        XCTAssertEqual(stops.count, 4)
        // Board + alight are the endpoints; two stops sit in between.
        XCTAssertEqual(stops.first?.code, "02799")
        XCTAssertEqual(stops.last?.code, "00100")
        XCTAssertEqual(stops[1].code, "02730")
        XCTAssertEqual(stops[2].code, "02740")
        XCTAssertEqual(stops[1].isMajor, true)
        XCTAssertEqual(stops[2].isMajor, false)
    }

    func testJourneyLeg_intermediateStopCount() throws {
        let leg = GoViewModel.JourneyLeg(
            mode: .bus,
            lineCode: "40",
            lineName: "Route 40",
            tripNumber: "40123",
            boardStopCode: "02799",
            boardStopName: "Hamilton GO Centre",
            alightStopCode: "00100",
            alightStopName: "Union Station",
            departDate: nil,
            arriveDate: nil,
            intermediateStops: [
                .init(code: "02730", name: "Aldershot GO", time: nil, isMajor: true),
                .init(code: "02740", name: "Burlington GO", time: nil, isMajor: false)
            ]
        )
        XCTAssertEqual(leg.intermediateStopCount, 2)
        XCTAssertEqual(leg.passengerStopCount, 3)
        XCTAssertEqual(leg.intermediateStops.first?.id, "02730")
    }

    // MARK: - Route catalog (Add Route flow)

    /// `Schedule/Line/All` → bus routes only (IsBus == true), with direction variants.
    func testDecode_scheduleLinesAll_busRoutesFilterIsBus() throws {
        let response = try TestFixtures.decodeJSON(ScheduleLineListResponse.self, named: "schedule_lines_all")
        let routes = response.busRoutes
        // The train line (LW) is filtered out; only the two bus routes remain.
        XCTAssertEqual(routes.count, 2)
        XCTAssertEqual(routes.map { $0.code }, ["40", "88"])

        let express = try XCTUnwrap(routes.first)
        XCTAssertEqual(express.name, "Hamilton / Toronto Express")
        XCTAssertEqual(express.variants.count, 2)
        XCTAssertEqual(Set(express.variants.map { $0.direction }), ["E", "W"])
    }

    /// `Schedule/Line/{date}/{code}/{dir}` → ordered stops per trip pattern.
    func testDecode_scheduleLine_busTrips_orderedStops() throws {
        let response = try TestFixtures.decodeJSON(ScheduleLineResponse.self, named: "schedule_line_bus_stops")
        let trips = response.busTrips
        XCTAssertEqual(trips.count, 2)

        // The most complete pattern (local, all stops) is the canonical corridor.
        let pattern = try XCTUnwrap(trips.max(by: { $0.stops.count < $1.stops.count }))
        XCTAssertEqual(pattern.number, "40123")
        XCTAssertEqual(pattern.stops.map { $0.code }, ["02799", "02730", "02740", "00100"])
        XCTAssertEqual(pattern.stops.map { $0.order }, [1, 2, 3, 4])
        XCTAssertEqual(pattern.stops[1].isMajor, true)
        XCTAssertEqual(pattern.stops[2].isMajor, false)
    }

    /// Real Metrolinx API returns `"Stops"` as a direct array of stop objects with integer `"Order"`.
    func testDecode_scheduleLine_busTrips_directArrayFormat() throws {
        let json = """
        {
          "Lines": {
            "Line": [
              {
                "Code": "11",
                "Direction": "E",
                "Type": "B",
                "Trip": [
                  {
                    "Number": "11001",
                    "Display": "11 - East",
                    "Stops": [
                      { "Code": "02780", "Order": 1, "Time": "2026-09-29 09:01:00", "sortingTime": null, "IsMajor": false },
                      { "Code": "02781", "Order": 2, "Time": "2026-09-29 09:15:00", "sortingTime": null, "IsMajor": true }
                    ]
                  }
                ]
              }
            ]
          }
        }
        """
        let response = try JSONDecoder().decode(ScheduleLineResponse.self, from: Data(json.utf8))
        let trips = response.busTrips
        XCTAssertEqual(trips.count, 1)
        let trip = try XCTUnwrap(trips.first)
        XCTAssertEqual(trip.number, "11001")
        XCTAssertEqual(trip.stops.count, 2)
        XCTAssertEqual(trip.stops[0].code, "02780")
        XCTAssertEqual(trip.stops[0].order, 1)
        XCTAssertEqual(trip.stops[0].isMajor, false)
        XCTAssertEqual(trip.stops[1].code, "02781")
        XCTAssertEqual(trip.stops[1].order, 2)
        XCTAssertEqual(trip.stops[1].isMajor, true)
    }

    /// After choosing a boarding stop, only downstream stops are offered for "To".
    func testRouteStopsProvider_downstreamFiltersAfterBoarding() {
        let stops = [
            RouteStop(code: "02799", name: "Hamilton GO Centre", order: 1, isMajor: true),
            RouteStop(code: "02730", name: "Aldershot GO", order: 2, isMajor: true),
            RouteStop(code: "02740", name: "Burlington GO", order: 3, isMajor: false),
            RouteStop(code: "00100", name: "Union Station GO", order: 4, isMajor: true)
        ]
        let downstream = RouteStopsProvider.downstream(of: "02730", in: stops)
        XCTAssertEqual(downstream.map { $0.code }, ["02740", "00100"])

        // Boarding at the last stop leaves no downstream options.
        XCTAssertTrue(RouteStopsProvider.downstream(of: "00100", in: stops).isEmpty)
    }

    /// Route entries render a rider-friendly title/subtitle by kind.
    func testShellRouteEntry_displayTitleByKind() {
        let bus = ShellRouteEntry(code: "40", name: "Hamilton / Toronto Express", kind: .bus, directions: [])
        let train = ShellRouteEntry(code: "LW", name: "Lakeshore West", kind: .train, directions: [])
        XCTAssertEqual(bus.displayTitle, "40 · Hamilton / Toronto Express")
        XCTAssertEqual(bus.subtitle, "Bus route")
        XCTAssertEqual(train.displayTitle, "Lakeshore West")
        XCTAssertEqual(train.subtitle, "Train line")
    }

    func testMetrolinxResult_roundTrip() throws {
        let json = #"{"Status":"OK","Message":"Success"}"#
        let decoded = try JSONDecoder().decode(MetrolinxResult.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.status, "OK")
        XCTAssertEqual(decoded.message, "Success")
    }
}
