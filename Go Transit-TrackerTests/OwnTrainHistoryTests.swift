import XCTest
@testable import Go_Transit_Tracker

final class OwnTrainHistoryTests: XCTestCase {
    private func decode(_ json: String) throws -> ExternalHistorySnapshot {
        try JSONDecoder().decode(ExternalHistorySnapshot.self, from: Data(json.utf8))
    }
    /// Shape of `/api/stations/history?own=1` from our own records.
    private let own = #"""
    {"version":1,"source":"metrolinx-observations","importedAt":"2026-11-23T20:22:00.000Z","from":"2026-11-16","to":"2026-11-22","days":7,
     "available":true,"stale":false,"status":"ok","lastAttemptAt":null,
     "lines":[{"lineCode":"KI","timedTrips":10,"withinFiveMinutes":9,"averageDelayMinutes":1.7,"onTimeCount":9,"late5To15Count":1,
               "late15To30Count":0,"late30PlusCount":0,"averageOfLateMinutes":8}],
     "trips":[{"lineCode":"KI","tripNumber":"3205","variant":"","schedule":"M-F","start":"06:34","end":null,"origin":"","destination":"",
               "timedTrips":5,"withinFiveMinutes":5,"averageDelayMinutes":1.4,"onTimeCount":5,"late5To15Count":0,"late15To30Count":0,
               "late30PlusCount":0,"averageOfLateMinutes":null,"from":"2026-11-16","to":"2026-11-20","platform":null}]}
    """#
    private let publisher = #"""
    {"available":true,"source":"https://data.gotrain.cc/","lines":[{"lineCode":"LW","timedTrips":20,"cancelledTrips":2,
      "withinFiveMinutes":18,"averageDelayMinutes":2,"earlyCount":3,"onTimeCount":15,"late5To15Count":2,"late15To30Count":0,
      "late30PlusCount":0,"averageOfLateMinutes":7}],"trips":[]}
    """#

    func testOwnRecordsLeaveEarlyAndCancelledUnknown() throws {
        let value = try decode(own)
        XCTAssertEqual(value.ownRecordedDays, 7)
        XCTAssertNil(value.lines[0].metrics.earlyCount)
        XCTAssertNil(value.lines[0].metrics.cancelledTrips)
        XCTAssertEqual(value.lines[0].metrics.observedRecords, 10)
        XCTAssertEqual(value.trips[0].metrics.timedTrips, 5)
    }

    func testPublisherKeepsItsCountsAndCredit() throws {
        let value = try decode(publisher)
        XCTAssertNil(value.ownRecordedDays)
        XCTAssertEqual(value.lines[0].metrics.cancelledTrips, 2)
        XCTAssertEqual(value.lines[0].metrics.earlyCount, 3)
        XCTAssertEqual(value.lines[0].metrics.observedRecords, 22)
    }

    func testDaysOnAnyOtherSourceDoNotChangeTheCredit() throws {
        XCTAssertNil(try decode(#"{"available":true,"source":"https://data.gotrain.cc/","days":9,"lines":[],"trips":[]}"#).ownRecordedDays)
    }

    func testDiskCopyKeepsSourceDaysAndUnknownCounts() throws {
        for json in [own, publisher] {
            let value = try decode(json)
            let copy = try JSONDecoder().decode(ExternalHistorySnapshot.self, from: JSONEncoder().encode(value))
            XCTAssertEqual(copy, value)
        }
    }

    func testCopySavedByAnOlderVersionStillReadsAsThePublisher() throws {
        let old = #"{"available":true,"stale":false,"source":"https://data.gotrain.cc/","importedAt":"2026-11-14T00:00:00Z","lines":[],"trips":[]}"#
        XCTAssertNil(try decode(old).ownRecordedDays)
    }

    func testStationTotalsStayUnknownWhenAnyLineIsUnknown() throws {
        let mixed = try decode(own).lines + decode(publisher).lines
        let total = StationDetailSheet.aggregate(mixed)
        XCTAssertNil(total.cancelledTrips)
        XCTAssertNil(total.earlyCount)
        XCTAssertEqual(total.timedTrips, 30)
        let known = StationDetailSheet.aggregate(try decode(publisher).lines)
        XCTAssertEqual(known.cancelledTrips, 2)
        XCTAssertEqual(known.earlyCount, 3)
    }

    func testUnionPlatformGuessStillNeedsFiveObservationsAndSixtyPercent() throws {
        func guess(_ observations: Int, _ total: Int, origin: String = "Union Station GO") throws -> String? {
            let json = #"{"available":true,"source":"metrolinx-observations","days":9,"lines":[],"trips":[{"lineCode":"KI","tripNumber":"3205","variant":"","schedule":"M-F","start":"06:34","end":null,"origin":"\#(origin)","destination":"Bramalea GO","timedTrips":9,"platform":{"mostUsed":"9/10","observations":\#(observations),"total":\#(total)}}]}"#
            let monday = Date(timeIntervalSince1970: 1_795_436_000)
            return UnionPlatformHistory(snapshot: try decode(json)).prediction(tripNumber: "3205", lineCode: "KI", departDate: monday)?.platform
        }
        XCTAssertNotNil(try guess(5, 8))
        XCTAssertNil(try guess(4, 4))
        XCTAssertNil(try guess(5, 9))
        XCTAssertNil(try guess(9, 9, origin: ""))
    }
}
