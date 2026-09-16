import XCTest

/// Exercises the DEBUG Live Activity phases screen (synthetic LA preview UI — not ActivityKit on Lock Screen).
final class LiveActivityUITests: GoTransitTrackerUITestCase {
    func testLiveActivityPhases_debugScreenOpens() throws {
        waitForMainShell()
        tapTab(named: "Settings")

        let phasesRow = app.buttons["Live Activity phases"]
        if !phasesRow.waitForExistence(timeout: 6) {
            let link = app.staticTexts["Live Activity phases"]
            guard link.waitForExistence(timeout: 4) else {
                throw XCTSkip("Live Activity phases row only exists in DEBUG builds")
            }
            link.tap()
        } else {
            phasesRow.tap()
        }

        XCTAssertTrue(
            app.navigationBars["LA phases"].waitForExistence(timeout: 8),
            "Expected Live Activity debug phases navigation title"
        )
    }
}
