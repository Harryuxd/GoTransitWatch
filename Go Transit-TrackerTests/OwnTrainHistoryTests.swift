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

    // MARK: - Weekday and weekend runs of one train number

    private func toronto(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: text)!
    }
    private func row(_ schedule: String, timed: Int, number: String = "7626", line: String = "ST") -> String {
        #"{"lineCode":"\#(line)","tripNumber":"\#(number)","schedule":"\#(schedule)","start":"17:00","timedTrips":\#(timed)}"#
    }
    private func snapshot(_ rows: String...) throws -> ExternalHistorySnapshot {
        try decode(#"{"available":true,"source":"metrolinx-observations","days":9,"lines":[],"trips":[\#(rows.joined(separator: ","))]}"#)
    }

    func testAWeekendTrainNeverShowsWeekdayFiguresWhicheverComesFirst() throws {
        for value in [try snapshot(row("M-F", timed: 5), row("WKEND", timed: 1)), try snapshot(row("WKEND", timed: 1), row("M-F", timed: 5))] {
            func timed(_ date: String) -> Int? { value.trip(number: "07626", lineCode: "ST", departing: toronto(date))?.metrics.timedTrips }
            XCTAssertEqual(timed("2026-11-23 17:00"), 5) // Monday
            XCTAssertEqual(timed("2026-11-27 17:00"), 5) // Friday
            XCTAssertEqual(timed("2026-11-28 17:00"), 1) // Saturday
            XCTAssertEqual(timed("2026-11-29 17:00"), 1) // Sunday
        }
    }

    func testNoFiguresRatherThanTheOtherGroups() throws {
        let saturday = toronto("2026-11-28 17:00")
        XCTAssertNil(try snapshot(row("M-F", timed: 5)).trip(number: "7626", lineCode: "ST", departing: saturday))
        XCTAssertNil(try snapshot(row("HOLIDAY", timed: 5)).trip(number: "7626", lineCode: "ST", departing: saturday))
    }

    func testAfterMidnightTrainsBelongToTheDayBefore() {
        XCTAssertEqual(HistoricalScheduleGroup.forDeparture(toronto("2026-11-28 00:17")), .weekdays) // Friday night
        XCTAssertEqual(HistoricalScheduleGroup.forDeparture(toronto("2026-11-28 04:00")), .weekends)
        XCTAssertEqual(HistoricalScheduleGroup.forDeparture(toronto("2026-11-30 03:59")), .weekends) // Sunday night
        XCTAssertEqual(HistoricalScheduleGroup.forDeparture(toronto("2026-11-30 04:00")), .weekdays)
    }

    func testUnionPlatformGuessUsesTheServiceDayAfterMidnight() throws {
        func rows(_ schedule: String, _ platform: String) -> String {
            #"{"lineCode":"LW","tripNumber":"1041","schedule":"\#(schedule)","start":"00:17","origin":"Union Station GO","platform":{"mostUsed":"\#(platform)","observations":6,"total":6}}"#
        }
        let history = UnionPlatformHistory(snapshot: try snapshot(rows("M-F", "4"), rows("WKEND", "11")))
        func guess(_ date: String) -> String? {
            history.prediction(tripNumber: "1041", lineCode: "LW", departDate: toronto(date))?.platform
        }
        XCTAssertEqual(guess("2026-11-28 00:17"), "4")  // Saturday 12:17 AM: Friday's train
        XCTAssertEqual(guess("2026-11-29 00:17"), "11") // Sunday 12:17 AM: Saturday's
        XCTAssertEqual(guess("2026-11-30 00:17"), "11") // Monday 12:17 AM: Sunday's
        XCTAssertEqual(guess("2026-12-01 00:17"), "4")  // Tuesday 12:17 AM: Monday's
    }

    func testPrefersItsOwnLineThenTheVariantWithMostObservations() throws {
        let monday = toronto("2026-11-23 17:00")
        let value = try snapshot(row("M-F", timed: 9, line: "LW"), row("M-F", timed: 2, line: "KI"), row("M-F", timed: 4, line: "KI"))
        XCTAssertEqual(value.trip(number: "7626", lineCode: "GT", departing: monday)?.metrics.timedTrips, 4)
        XCTAssertEqual(value.trip(number: "7626", lineCode: nil, departing: monday)?.metrics.timedTrips, 9)
    }
}
