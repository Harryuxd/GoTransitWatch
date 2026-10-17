import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class LiveTrainLocationTextTests: XCTestCase {
    func testMovingTrainNamesPreviousAndNextStations() {
        XCTAssertEqual(LiveTrainLocationText.description(atStationCode: nil, previousStopCode: "OA",
                                                       nextStopCode: "CL", isInMotion: true),
                       "Left Oakville · Next: Clarkson")
    }

    func testStationReportTakesPriorityWhenStopped() {
        XCTAssertEqual(LiveTrainLocationText.description(atStationCode: "UN", previousStopCode: "EX",
                                                       nextStopCode: "DA", isInMotion: false), "At Union")
    }

    func testStoppedBetweenStationsDoesNotClaimItJustDeparted() {
        XCTAssertEqual(LiveTrainLocationText.description(atStationCode: nil, previousStopCode: "OA",
                                                       nextStopCode: "CL", isInMotion: false),
                       "Between Oakville and Clarkson")
    }

    func testNextStationCanBeShownWithoutPreviousStation() {
        XCTAssertEqual(LiveTrainLocationText.description(atStationCode: nil, previousStopCode: nil,
                                                       nextStopCode: "UN", isInMotion: true), "Next: Union")
    }

    func testMissingOrUnknownStopsDoNotInventLocation() {
        XCTAssertNil(LiveTrainLocationText.description(atStationCode: "UNKNOWN", previousStopCode: " ",
                                                     nextStopCode: nil, isInMotion: nil))
    }

    func testNamedNextStopFallback() {
        XCTAssertEqual(LiveTrainLocationText.description(atStationCode: nil, previousStopCode: nil,
                                                       nextStopCode: "UNKNOWN", nextStop: "Union", isInMotion: true),
                       "Next: Union")
    }
}
