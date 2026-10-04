import XCTest
@testable import Go_Transit_Tracker

final class ScheduleExceptionParsingTests: XCTestCase {
    func testParse_skippedStopsFromExceptionsFeed() throws {
        let response = try TestFixtures.decodeJSON(ServiceExceptionsResponse.self, named: "exceptions_train_skipped_stops")
        let trips = ScheduleExceptionParsing.tripExceptions(from: response)
        XCTAssertEqual(trips.count, 2)

        let express = try XCTUnwrap(trips.first { $0.tripNumber == "X1529" })
        XCTAssertFalse(express.isTripCancelled)
        XCTAssertEqual(express.skippedStopCodes, Set(["EX", "MI"]))
        XCTAssertTrue(express.cancelledStopCodes.isEmpty)

        let cancelledTrip = try XCTUnwrap(trips.first { $0.tripNumber == "E1965" })
        XCTAssertTrue(cancelledTrip.isTripCancelled)
    }

    func testMatcher_nonServingStopsOnCorridor() {
        let exception = TripScheduleException(
            tripNumber: "X1529",
            isTripCancelled: false,
            skippedStopCodes: ["EX", "MI"],
            cancelledStopCodes: []
        )
        let spine = ["UN", "EX", "MI", "OA", "BU"]
        let hits = ScheduleExceptionMatcher.nonServingStopsOnCorridor(
            stopCodes: spine,
            fromCode: "UN",
            toCode: "OA",
            exception: exception
        )
        XCTAssertEqual(hits, ["EX", "MI"])
    }
}
