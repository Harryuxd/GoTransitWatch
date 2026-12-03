import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class StationNoticeScopeTests: XCTestCase {
    func testStationInboxIncludesStationAndLineButExcludesOtherStationFacilitiesAndExpiredNotices() {
        let scope = StationServiceAlertScope(stopCode: "WR", stationName: "West Harbour GO", servedLines: ["LW"])
        let station = ServiceAlert(code: "station", stops: [AlertStop(name: "West Harbour GO", code: "WR")], alertTitle: "Station notice")
        let line = ServiceAlert(code: "line", lines: [AlertLine(code: "LW")], alertTitle: "Line notice")
        let elsewhere = ServiceAlert(code: "elsewhere", lines: [AlertLine(code: "LW")], stops: [AlertStop(name: "Burlington GO", code: "BU")], alertTitle: "Other station facility")
        let otherLine = ServiceAlert(code: "other-line", lines: [AlertLine(code: "KI")], alertTitle: "Other line notice")
        let expired = ServiceAlert(code: "expired", lines: [AlertLine(code: "LW")], alertTitle: "Old notice", endDate: "2020-01-01 00:00:00")
        XCTAssertEqual(scope.filter([station, line, elsewhere, otherLine, expired]).map(\.id), ["station", "line"])
        XCTAssertTrue(scope.includes(lineCode: "LW"))
        XCTAssertFalse(scope.includes(lineCode: "LE"))
        XCTAssertTrue(StationServiceAlertScope(stopCode: "BR", stationName: "Brampton GO", servedLines: ["KI"]).includes(lineCode: "GT"))
    }

    func testObservedTrainCountUsesSingularForOne() {
        let english = Locale(identifier: "en")
        XCTAssertEqual(StationPhotoTrainCount.text(1, locale: english), "1 train")
        XCTAssertEqual(StationPhotoTrainCount.text(2, locale: english), "2 trains")
        XCTAssertEqual(StationPhotoTrainCount.text(0, locale: english), "0 trains")
    }

    func testLegacySnapshotDoesNotInventDirectionsFromArrivalDepartureTotals() throws {
        let empty = #"{"count":1,"timed":1,"onTime":1,"late":0,"veryLate":0,"cancelled":0,"averageDelayMinutes":0}"#
        let data = Data("""
        {"version":1,"stationCode":"WR","generatedAt":"2026-12-03T15:00:00Z","updatedAt":null,"startedAt":null,
        "recent":{"arrivals":\(empty),"departures":\(empty)},"series":[],"periods":[],"comparisonDays":0,"normalHourly":[]}
        """.utf8)
        XCTAssertNil(try JSONDecoder().decode(StationEventPerformance.self, from: data).directional)
    }
}
