import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class StationAlertBriefTests: XCTestCase {
    func testStatusNeedsFreshOfficialAlertsButNoTrainHistory() throws {
        let now = Date(timeIntervalSince1970: 1_796_314_800)
        let iso = ISO8601DateFormatter()
        let snapshot = StationAlertBriefSnapshot(version: 1, stationCode: "UN", locale: "en", status: "clear", alertCount: 0,
            sourceUpdatedAt: iso.string(from: now), fingerprint: "x", brief: nil)
        XCTAssertEqual(snapshot.visibleStatus(at: now), .clear)
        XCTAssertEqual(snapshot.visibleStatus(at: now.addingTimeInterval(181)), .unavailable)
        XCTAssertEqual(snapshot.visibleStatus(at: now.addingTimeInterval(-61)), .unavailable)
        let missing = StationAlertBriefSnapshot(version: 1, stationCode: "UN", locale: "en", status: "clear", alertCount: 0, sourceUpdatedAt: nil, fingerprint: nil, brief: nil)
        XCTAssertEqual(missing.visibleStatus(at: now), .unavailable)
    }
    func testSharedBriefResponseDecodesSourceReferences() throws {
        let data = Data(#"{"version":1,"stationCode":"UN","locale":"en","status":"notices","alertCount":1,"sourceUpdatedAt":"2026-12-03T17:00:00Z","fingerprint":"digest","brief":{"text":"Service notice.","sourceIDs":["notice-1"],"source":"ai","generatedAt":"2026-12-03T17:00:00Z"}}"#.utf8)
        let value = try JSONDecoder().decode(StationAlertBriefSnapshot.self, from: data)
        XCTAssertEqual(value.brief?.sourceIDs, ["notice-1"])
        XCTAssertEqual(value.brief?.source, "ai")
    }
    func testLocaleNormalizationMatchesSharedCacheLocales() {
        XCTAssertEqual(StationAlertBriefService.supportedLocale("fr_CA"), "fr-CA")
        XCTAssertEqual(StationAlertBriefService.supportedLocale("zh-TW"), "zh-Hant")
        XCTAssertEqual(StationAlertBriefService.supportedLocale("zh-CN"), "zh-Hans")
        XCTAssertEqual(StationAlertBriefService.supportedLocale("es-ES"), "es-MX")
        XCTAssertEqual(StationAlertBriefService.supportedLocale("de-DE"), "en")
    }
    func testOtherStationFacilityNoticeIsNotAppliedThroughSharedLine() {
        let elsewhere = ServiceAlert(code: "other", lines: [AlertLine(code: "ST")], stops: [AlertStop(name: "Agincourt GO", code: "AG")], alertTitle: "Elevator unavailable")
        let line = ServiceAlert(code: "line", lines: [AlertLine(code: "ST")], alertTitle: "Stouffville service adjustment")
        XCTAssertEqual(StationDetailViewModel.filterAlerts([elsewhere, line], stopCode: "UN", stationName: "Union Station GO", servedLines: ["ST"]).map(\.code), ["line"])
    }
    func testExpiryUsesPublishedEndTimeWithoutGuessingFromNoticeTitle() {
        let expired = ServiceAlert(code: "past", endDate: "2026-01-01 12:00:00")
        XCTAssertTrue(expired.isExpired(at: Date(timeIntervalSince1970: 1_796_314_800)))
        XCTAssertFalse(ServiceAlert(code: "open").isExpired())
    }
}
