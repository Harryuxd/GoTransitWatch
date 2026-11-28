//
//  TripCancellationTests.swift
//  Go Transit-TrackerTests
//
//  Trip 3230 (Bramalea 18:58 → Union, 2026-11-27): GO listed it cancelled, but the app
//  showed On Time and trusted a frozen glance row at Bloor.
//

import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class TripCancellationTests: XCTestCase {
    private let toronto = TimeZone(identifier: "America/Toronto")!

    private func date(_ raw: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = toronto
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: raw)!
    }

    private func train(_ fields: [String: Any]) throws -> ActiveTrain {
        var row: [String: Any] = [
            "TripNumber": "3230", "LineCode": "GT", "FirstStopCode": "BE", "LastStopCode": "UN",
            "AtStationCode": "BL", "PrevStopCode": "BL", "IsInMotion": true,
            "DelaySeconds": -3508, "ModifiedDate": "2026-11-27 18:25:33",
        ]
        fields.forEach { row[$0.key] = $0.value }
        return try JSONDecoder().decode(ActiveTrain.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private let cancelled3230 = TripScheduleException(
        tripNumber: "3230", isTripCancelled: true, skippedStopCodes: [], cancelledStopCodes: []
    )

    private func trip(number: String = "3230", depart: Date, status: DepartureStatus = .onTime) -> GoViewModel.GoTrip {
        GoViewModel.GoTrip(
            tripNumber: number, lineCode: "KI", lineName: "Kitchener",
            departDate: depart, arrivalDate: depart.addingTimeInterval(37 * 60), duration: "37 min",
            platform: "4", likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: status, statusDetail: "On time", mode: .train, timelineStops: nil
        )
    }

    // MARK: Cancellations

    func testCancelledTripInExceptionsFeedIsCancelled() {
        let now = date("2026-11-27 18:35:32")
        XCTAssertTrue(ScheduleExceptionMatcher.isCancelled(
            tripNumber: "3230", departure: date("2026-11-27 18:58:00"), in: [cancelled3230], now: now))
        XCTAssertFalse(ScheduleExceptionMatcher.isCancelled(
            tripNumber: "3232", departure: date("2026-11-27 19:28:00"), in: [cancelled3230], now: now))
    }

    func testSameTripNumberOnAnotherDayIsNotCancelled() {
        // Trip numbers repeat daily; today's feed must not cancel tomorrow's 3230.
        XCTAssertFalse(ScheduleExceptionMatcher.isCancelled(
            tripNumber: "3230", departure: date("2026-11-28 18:58:00"), in: [cancelled3230],
            now: date("2026-11-27 18:35:32")))
    }

    func testStopSkipIsNotATripCancellation() {
        let skip = TripScheduleException(tripNumber: "3230", isTripCancelled: false,
                                         skippedStopCodes: ["MA"], cancelledStopCodes: [])
        XCTAssertFalse(ScheduleExceptionMatcher.isCancelled(
            tripNumber: "3230", departure: date("2026-11-27 18:58:00"), in: [skip],
            now: date("2026-11-27 18:35:32")))
    }

    func testBoardRowsAreMarkedCancelled() throws {
        let now = date("2026-11-27 18:35:32")
        let rows = [trip(depart: date("2026-11-27 18:58:00")), trip(number: "3232", depart: date("2026-11-27 19:28:00"))]
        let marked = try XCTUnwrap(GoViewModel.GoTrip.applyingCancellations(rows) {
            ScheduleExceptionMatcher.isCancelled(tripNumber: $0, departure: $1, in: [self.cancelled3230], now: now)
        })
        XCTAssertEqual(marked.map(\.status), [.cancelled, .onTime])
        XCTAssertNil(marked[0].statusDetail)
        XCTAssertNil(GoViewModel.GoTrip.applyingCancellations([marked[1]]) { _, _ in false },
                     "No reassignment when nothing changes")
    }

    // MARK: Live positions

    func testFrozenEarlyGlanceRowIsIgnored() throws {
        XCTAssertFalse(LiveTrainPlausibility.isUsable(try train([:]), now: date("2026-11-27 18:35:32")))
    }

    func testTrainFarEarlyAwayFromOriginIsIgnoredEvenWhenFresh() throws {
        let row = try train(["ModifiedDate": "2026-11-27 18:35:20"])
        XCTAssertFalse(LiveTrainPlausibility.isUsable(row, now: date("2026-11-27 18:35:32")))
    }

    func testMovingTrainThatStoppedReportingIsIgnored() throws {
        let row = try train(["DelaySeconds": 0, "ModifiedDate": "2026-11-27 18:20:00"])
        XCTAssertFalse(LiveTrainPlausibility.isUsable(row, now: date("2026-11-27 18:35:32")))
    }

    func testTrainStagedEarlyAtOriginIsKept() throws {
        let row = try train(["AtStationCode": "BE", "PrevStopCode": "BE", "IsInMotion": false,
                             "DelaySeconds": -1800, "ModifiedDate": "2026-11-27 18:10:00"])
        XCTAssertTrue(LiveTrainPlausibility.isUsable(row, now: date("2026-11-27 18:35:32")))
    }

    func testNormalRunningTrainIsKept() throws {
        let row = try train(["DelaySeconds": 120, "ModifiedDate": "2026-11-27 19:20:10"])
        XCTAssertTrue(LiveTrainPlausibility.isUsable(row, now: date("2026-11-27 19:20:30")))
    }
}
