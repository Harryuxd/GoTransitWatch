import XCTest
@testable import Go_Transit_Tracker

/// `ScheduledTripBuilder` must produce the same board as the main-actor build it
/// replaced in `GoViewModel.loadScheduledTrips`. The golden summaries in
/// `scheduled_trip_builder_golden.json` were recorded from that old code on the
/// same Journey fixtures and direct bus trips.
final class ScheduledTripBuilderTests: XCTestCase {
    private func build(_ testCase: BuilderGoldenCases.Case) throws -> ScheduledTripBuilder.Output {
        let response = try TestFixtures.decodeJSON(ScheduleJourneyResponse.self, named: testCase.fixture)
        let day = BuilderGoldenCases.date(testCase.day, "00:00")
        let end = Calendar.current.date(byAdding: DateComponents(day: 1, second: -1), to: day)!
        let from = GOStation.scheduleStopCode(for: testCase.from)
        let to = GOStation.scheduleStopCode(for: testCase.to)
        return ScheduledTripBuilder.build(.init(
            fromCode: from,
            toCode: to,
            platformFromStop: from,
            platformToStop: to,
            includesTrains: testCase.mode.includesTrains,
            includesBuses: testCase.mode.includesBuses,
            serviceDay: day,
            endOfDay: end,
            now: BuilderGoldenCases.date(testCase.day, "12:00"),
            busTripsByLine: [testCase.busTrips],
            responses: [response],
            platformPatterns: [:],
            stopNames: [:]
        ))
    }

    func testMatchesTheMainActorBuildOnRecordedJourneys() throws {
        let golden = try TestFixtures.decodeJSON([String: String].self, named: "scheduled_trip_builder_golden")
        for testCase in BuilderGoldenCases.all {
            let output = try build(testCase)
            let expected = try XCTUnwrap(golden[testCase.name], "No golden for \(testCase.name)")
            XCTAssertEqual(BuilderGoldenCases.summary(output.trips, fastest: output.fastestTrainMinutes), expected,
                           testCase.name)
        }
    }

    func testOneRowPerTripWhenBusScheduleAndJourneyOverlap() throws {
        let testCase = try XCTUnwrap(BuilderGoldenCases.all.first { $0.name == "bus-to-train" })
        let trips = try build(testCase).trips
        XCTAssertEqual(trips.filter { $0.tripNumber == "33550" }.count, 1)
        XCTAssertEqual(trips.map(\.departDate), trips.map(\.departDate).sorted(), "Rows come back in departure order")
    }

    func testTrainsOnlyDropsBusItineraries() throws {
        let testCase = try XCTUnwrap(BuilderGoldenCases.all.first { $0.name == "bus-mixed" })
        let response = try TestFixtures.decodeJSON(ScheduleJourneyResponse.self, named: testCase.fixture)
        let day = BuilderGoldenCases.date(testCase.day, "00:00")
        let output = ScheduledTripBuilder.build(.init(
            fromCode: testCase.from, toCode: testCase.to, platformFromStop: testCase.from, platformToStop: testCase.to,
            includesTrains: true, includesBuses: false, serviceDay: day,
            endOfDay: day.addingTimeInterval(86_399), now: day, busTripsByLine: [], responses: [response],
            platformPatterns: [:], stopNames: [:]
        ))
        XCTAssertTrue(output.trips.allSatisfy { ($0.journeyLegs ?? []).allSatisfy { $0.mode == .train } })
    }

    func testLikelyPlatformComesFromTheSnapshotTable() throws {
        let depart = Date().addingTimeInterval(30 * 60)
        let soon = GoViewModel.GoTrip(
            tripNumber: "1234", lineCode: "LW", lineName: "Lakeshore West", departDate: depart,
            arrivalDate: depart.addingTimeInterval(2400), duration: "40 min", platform: nil, likelyPlatform: nil,
            likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil, status: .scheduled, statusDetail: nil,
            mode: .train, timelineStops: nil
        )
        let key = ScheduledTripBuilder.platformPatternKey(fromStop: "OA", toStop: "UN", tripNumber: "1234",
                                                          lineCode: "LW", departDate: depart)
        let patterns = [key: PlatformPattern(total: 10, counts: ["3": 10], updatedAt: Date())]
        let prediction = ScheduledTripBuilder.predictedPlatform(for: soon, fromStop: "OA", toStop: "UN", patterns: patterns)
        XCTAssertEqual(prediction?.platform, "3")
        XCTAssertNil(ScheduledTripBuilder.predictedPlatform(for: soon, fromStop: "OA", toStop: "UN", patterns: [:]))
    }
}
