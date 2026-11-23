import XCTest
@testable import Go_Transit_Tracker

final class ExternalHistorySnapshotTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_795_000_000)

    private func snapshot(daysOld: Double) -> ExternalHistorySnapshot {
        var value = ExternalHistorySnapshot.empty
        value.available = true
        value.stale = false
        value.from = "2026-10-25"
        value.importedAt = now.addingTimeInterval(-daysOld * 86_400)
            .formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        return value
    }

    func testUnavailableResponseKeepsARecentCopyMarkedStale() {
        let kept = ExternalHistorySnapshot.resolved(fetched: .empty, saved: snapshot(daysOld: 10), now: now)
        XCTAssertTrue(kept.available)
        XCTAssertEqual(kept.stale, true)
        XCTAssertEqual(kept.from, "2026-10-25")
    }

    func testUnavailableResponseDropsACopyOlderThanThirtyDays() {
        let kept = ExternalHistorySnapshot.resolved(fetched: .empty, saved: snapshot(daysOld: 31), now: now)
        XCTAssertFalse(kept.available)
    }

    func testUnavailableResponseWithNothingSavedStaysUnavailable() {
        XCTAssertEqual(ExternalHistorySnapshot.resolved(fetched: .empty, saved: nil, now: now), .empty)
    }

    func testAvailableResponseReplacesTheSavedCopy() {
        let fresh = snapshot(daysOld: 0)
        XCTAssertEqual(ExternalHistorySnapshot.resolved(fetched: fresh, saved: snapshot(daysOld: 10), now: now), fresh)
    }

    func testStatusFieldsFromTheServerAreIgnored() throws {
        let json = #"{"available":false,"source":"x","lines":[],"trips":[],"status":"refused","lastAttemptAt":"2026-11-23T18:15:00Z"}"#
        XCTAssertFalse(try JSONDecoder().decode(ExternalHistorySnapshot.self, from: Data(json.utf8)).available)
    }
}
