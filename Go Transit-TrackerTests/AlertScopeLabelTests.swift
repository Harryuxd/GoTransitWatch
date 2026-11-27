import XCTest
@testable import Go_Transit_Tracker

/// Runs the shared scope-label cases (also run by live-activity-server/tests/alert-scope-label.test.ts)
/// so the app's fallback notifications read the same as the server push.
@MainActor
final class AlertScopeLabelTests: XCTestCase {
    private struct Favourites: Decodable { let lines: [String]; let stations: [String] }
    private struct SingleCase: Decodable { let id: String; let favourites: Favourites; let alert: ServiceAlert; let expectedTitle: String }
    private struct BatchCase: Decodable { let id: String; let favourites: Favourites; let alerts: [ServiceAlert]; let expectedTitle: String }
    private struct Fixture: Decodable { let shortNames: [String: String]; let single: [SingleCase]; let batches: [BatchCase] }

    private func fixture() throws -> Fixture {
        try TestFixtures.decodeJSON(Fixture.self, named: "alert_scope_labels")
    }

    func testShortStationNamesMatchServer() throws {
        for (code, name) in try fixture().shortNames {
            XCTAssertEqual(AlertScopeStationNames.shortName(for: code), name, code)
        }
        XCTAssertNil(AlertScopeStationNames.shortName(for: "00726"), "bus stops are not GO stations")
    }

    func testSingleAlertTitlesMatchSharedFixture() throws {
        for c in try fixture().single {
            let title = FavouriteAlertNotifier.singleTitle(
                for: c.alert, favouriteStations: c.favourites.stations, favouriteLines: c.favourites.lines)
            XCTAssertEqual(title, c.expectedTitle, c.id)
        }
    }

    func testBatchTitlesMatchSharedFixture() throws {
        for c in try fixture().batches {
            let title = FavouriteAlertNotifier.batchTitle(
                for: c.alerts, favouriteStations: c.favourites.stations, favouriteLines: c.favourites.lines)
            XCTAssertEqual(title, c.expectedTitle, c.id)
        }
    }

    func testLabelsDoNotChangeDedupFingerprints() throws {
        let c = try XCTUnwrap(try fixture().single.first { $0.id == "single-station-followed" })
        let before = c.alert.pushStableKey + "\u{1e}" + c.alert.pushContentFingerprint
        _ = FavouriteAlertNotifier.singleTitle(for: c.alert, favouriteStations: c.favourites.stations, favouriteLines: c.favourites.lines)
        XCTAssertEqual(c.alert.pushStableKey + "\u{1e}" + c.alert.pushContentFingerprint, before)
        XCTAssertFalse(c.alert.pushDisplayTitle.hasPrefix("["), "alert detail keeps GO's own title")
    }

    func testSubscriptionKeepsRiderStationOrder() {
        let codes = FavouriteAlertPushManager.subscriptionStationCodes(["UN", "DA", "OS", "UN"])
        XCTAssertEqual(codes.filter { ["UN", "DA", "OS"].contains($0) }, ["UN", "DA", "OS"])
        XCTAssertEqual(Set(codes).count, codes.count, "no duplicates")
    }
}
