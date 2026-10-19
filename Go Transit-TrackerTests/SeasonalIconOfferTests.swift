import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class SeasonalIconOfferTests: XCTestCase {
    private func date(_ y: Int, _ m: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: 15))!
    }

    func testWinterSpanningNewYearIsOneSeason() {
        XCTAssertEqual(AppIconManager.seasonID(for: .winter, date: date(2026, 12)),
                       AppIconManager.seasonID(for: .winter, date: date(2027, 2)))
    }

    func testEachYearsFallIsANewSeason() {
        XCTAssertNotEqual(AppIconManager.seasonID(for: .fall, date: date(2026, 10)),
                          AppIconManager.seasonID(for: .fall, date: date(2027, 10)))
    }

    func testOfferCapIsTwo() {
        XCTAssertEqual(AppIconManager.maxSeasonalOffersPerSeason, 2)
    }
}
