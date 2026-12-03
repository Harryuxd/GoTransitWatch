import XCTest
import UIKit
@testable import Go_Transit_Tracker

@MainActor
final class StationPhotoPerformanceTests: XCTestCase {
    func testExperimentDefaultsOnAndPersistsOff() {
        let suite = "StationPhotoPerformanceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertTrue(AppSettings(defaults: defaults).stationPhotoLayoutEnabled)
        let settings = AppSettings(defaults: defaults)
        settings.stationPhotoLayoutEnabled = false
        XCTAssertFalse(AppSettings(defaults: defaults).stationPhotoLayoutEnabled)
        settings.stationPhotoLayoutEnabled = true
        XCTAssertTrue(AppSettings(defaults: defaults).stationPhotoLayoutEnabled)
    }
    func testPhotosResolvePassengerCodesIncludingLegacyAliases() {
        XCTAssertEqual(StationPhoto.photo(for: "UN")?.asset, "StationPhotoUN")
        XCTAssertEqual(StationPhoto.photo(for: "br")?.asset, "StationPhotoBR")
        XCTAssertEqual(StationPhoto.photo(for: "BE")?.asset, "StationPhotoBE")
        XCTAssertEqual(StationPhoto.photo(for: "KI")?.asset, "StationPhotoKI")
        XCTAssertEqual(StationPhoto.photo(for: "AJ")?.asset, "StationPhotoAJ")
        XCTAssertEqual(StationPhoto.photo(for: "MI")?.asset, "StationPhotoMI")
        XCTAssertEqual(StationPhoto.photo(for: "UV")?.asset, "StationPhotoUI")
        XCTAssertNil(StationPhoto.photo(for: "RH"))
        XCTAssertNil(StationPhoto.photo(for: "unknown"))
    }
    func testEveryBundledStationAndUPStopHasAnAttributedImageInTheApp() throws {
        let codes = Set(GOStation.bundled.map(\.stopCode) + UPStation.corridorOrder)
        for code in codes.sorted() {
            let photo = try XCTUnwrap(StationPhoto.photo(for: code), "Missing photo for \(code)")
            XCTAssertNotNil(UIImage(named: photo.asset), "Missing asset for \(code)")
            XCTAssertFalse(photo.creator.isEmpty)
            XCTAssertFalse(photo.licence.isEmpty)
            XCTAssertEqual(photo.source.host, "commons.wikimedia.org")
            XCTAssertEqual(photo.licenceURL.scheme, "https")
        }
    }
    func testUnavailableSnapshotDecodesWithoutInventingAverageOrFreshness() throws {
        let totals = #"{"count":0,"timed":0,"onTime":0,"late":0,"veryLate":0,"cancelled":0,"averageDelayMinutes":null}"#
        let data = Data("""
        {"version":1,"stationCode":"BR","generatedAt":"2026-12-02T17:00:00Z","updatedAt":null,"startedAt":null,
        "recent":{"arrivals":\(totals),"departures":\(totals)},"series":[],"periods":[],"comparisonDays":0,"normalHourly":[],"futureField":true}
        """.utf8)
        let value = try JSONDecoder().decode(StationEventPerformance.self, from: data)
        XCTAssertTrue(value.isStale)
        XCTAssertNil(value.recent.arrivals.averageDelayMinutes)
        XCTAssertTrue(value.periods.isEmpty)
        XCTAssertNotNil(StationEventPerformance.date("2026-12-02T17:00:00.000Z"))
        XCTAssertNotNil(StationEventPerformance.date("2026-12-02T17:00:00Z"))
    }
}
