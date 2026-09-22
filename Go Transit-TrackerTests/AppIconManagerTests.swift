import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class AppIconManagerTests: XCTestCase {
    func testSeasonalIconResolutionFor2026() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!

        func makeDate(month: Int, year: Int = 2026) -> Date {
            var components = DateComponents()
            components.year = year
            components.month = month
            components.day = 15
            components.hour = 12
            return calendar.date(from: components)!
        }

        // Winter is till March: Dec (12), Jan (1), Feb (2), Mar (3)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 12), calendar: calendar), .winter)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 1), calendar: calendar), .winter)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 2), calendar: calendar), .winter)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 3), calendar: calendar), .winter)

        // Spring starts April to May: Apr (4), May (5)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 4), calendar: calendar), .spring)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 5), calendar: calendar), .spring)

        // Summer: Jun (6), Jul (7), Aug (8)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 6), calendar: calendar), .primary)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 7), calendar: calendar), .primary)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 8), calendar: calendar), .primary)

        // For 2026 only, Fall starts in October so September remains Default/Summer
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 9, year: 2026), calendar: calendar), .primary)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 10, year: 2026), calendar: calendar), .fall)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 11, year: 2026), calendar: calendar), .fall)
    }

    func testSeasonalIconResolutionFor2027AndBeyond() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!

        func makeDate(month: Int, year: Int = 2027) -> Date {
            var components = DateComponents()
            components.year = year
            components.month = month
            components.day = 15
            components.hour = 12
            return calendar.date(from: components)!
        }

        // Winter till March
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 1), calendar: calendar), .winter)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 2), calendar: calendar), .winter)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 3), calendar: calendar), .winter)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 12), calendar: calendar), .winter)

        // Spring April to May
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 4), calendar: calendar), .spring)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 5), calendar: calendar), .spring)

        // Summer June to August
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 6), calendar: calendar), .primary)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 7), calendar: calendar), .primary)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 8), calendar: calendar), .primary)

        // In 2027+, Fall starts back in September: Sep (9), Oct (10), Nov (11)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 9, year: 2027), calendar: calendar), .fall)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 10, year: 2027), calendar: calendar), .fall)
        XCTAssertEqual(AppIconManager.seasonalIcon(for: makeDate(month: 11, year: 2027), calendar: calendar), .fall)
    }

    func testAppIconOptionProperties() {
        XCTAssertEqual(AppIconManager.AppIconOption.primary.displayName, "Default")
        XCTAssertNil(AppIconManager.AppIconOption.primary.alternateIconName)
        XCTAssertEqual(AppIconManager.AppIconOption.primary.previewAssetName, "AppIconPreview-Default")

        XCTAssertEqual(AppIconManager.AppIconOption.fall.displayName, "Fall")
        XCTAssertEqual(AppIconManager.AppIconOption.fall.alternateIconName, "AppIcon-Fall")
        XCTAssertEqual(AppIconManager.AppIconOption.fall.previewAssetName, "AppIconPreview-Fall")

        XCTAssertEqual(AppIconManager.AppIconOption.winter.displayName, "Winter")
        XCTAssertEqual(AppIconManager.AppIconOption.winter.alternateIconName, "AppIcon-Winter")
        XCTAssertEqual(AppIconManager.AppIconOption.winter.previewAssetName, "AppIconPreview-Winter")

        XCTAssertEqual(AppIconManager.AppIconOption.spring.displayName, "Spring")
        XCTAssertEqual(AppIconManager.AppIconOption.spring.alternateIconName, "AppIcon-Spring")
        XCTAssertEqual(AppIconManager.AppIconOption.spring.previewAssetName, "AppIconPreview-Spring")
        XCTAssertEqual(AppIconManager.AppIconOption.spring.seasonMonthsDescription, "Apr – May (Spring)")
        XCTAssertEqual(AppIconManager.AppIconOption.winter.seasonMonthsDescription, "Dec – Mar (Winter)")
    }

    func testAutoSeasonalTogglePersistence() {
        let manager = AppIconManager.shared
        let original = manager.isAutoSeasonalEnabled

        manager.setAutoSeasonalEnabled(false)
        XCTAssertFalse(manager.isAutoSeasonalEnabled)

        manager.setAutoSeasonalEnabled(true)
        XCTAssertTrue(manager.isAutoSeasonalEnabled)

        // Restore original
        manager.setAutoSeasonalEnabled(original)
    }
}
