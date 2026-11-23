import XCTest
import SwiftUI
@testable import Go_Transit_Tracker

/// A stale Live Activity is rendered once and never again until the next push, so its
/// countdown text has to stay true on its own for the rest of the trip.
final class LiveActivityCountdownTests: XCTestCase {
    private let departure = Date(timeIntervalSince1970: 1_793_111_734)

    private func text(renderedMinutesBefore minutes: Double, readAt offset: TimeInterval) -> String {
        let renderedAt = departure.addingTimeInterval(-minutes * 60)
        let format = LiveActivityClockPolicy.minutesCountdown(until: departure, now: renderedAt)
        return String(format.format(departure.addingTimeInterval(offset)).characters)
    }

    func testCountsDownInMinutesBeforeDeparture() {
        XCTAssertEqual(text(renderedMinutesBefore: 13, readAt: -12 * 60), "12 minutes")
        XCTAssertEqual(text(renderedMinutesBefore: 13, readAt: -60), "1 minute")
    }

    func testRoundsUpSoItNeverReadsZeroEarly() {
        XCTAssertEqual(text(renderedMinutesBefore: 13, readAt: -90), "2 minutes")
    }

    /// Trip 3513: frozen at 10:22, read at 10:38 after a 10:35 departure.
    func testStopsAtZeroInsteadOfCountingBackUpAfterDeparture() {
        XCTAssertEqual(text(renderedMinutesBefore: 13, readAt: 3 * 60), "0 minutes")
        XCTAssertEqual(text(renderedMinutesBefore: 13, readAt: 20 * 60), "0 minutes")
    }

    func testRenderedAfterTheTargetReadsZero() {
        XCTAssertEqual(text(renderedMinutesBefore: -5, readAt: 6 * 60), "0 minutes")
    }

    func testIslandEnglishUsesTheShortMinuteSpelling() {
        XCTAssertEqual(LiveActivityClockPolicy.compactCountdownLocale(Locale(identifier: "en_CA")).identifier, "en_US")
        XCTAssertEqual(LiveActivityClockPolicy.compactCountdownLocale(Locale(identifier: "fr_CA")).identifier, "fr_CA")
    }
}
