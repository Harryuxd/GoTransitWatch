import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class AppAnalyticsLineTests: XCTestCase {
    func testLineAndBusCodesPass() {
        XCTAssertEqual(AppAnalytics.lineProperty("lw"), "LW")
        XCTAssertEqual(AppAnalytics.lineProperty("GT"), "KI")
        XCTAssertEqual(AppAnalytics.lineProperty("40A"), "40A")
    }

    func testAnythingElseIsDropped() {
        XCTAssertNil(AppAnalytics.lineProperty(nil))
        XCTAssertNil(AppAnalytics.lineProperty(""))
        XCTAssertNil(AppAnalytics.lineProperty("Union Station"))
        XCTAssertNil(AppAnalytics.lineProperty("UN|BR"))
    }
}
