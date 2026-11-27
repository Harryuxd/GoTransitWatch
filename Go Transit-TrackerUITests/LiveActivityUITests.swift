import XCTest

/// Exercises the DEBUG Live Activity phases screen (synthetic LA preview UI — not ActivityKit on Lock Screen).
final class LiveActivityUITests: GoTransitTrackerUITestCase {
    func testLiveActivityPhases_debugScreenOpens() throws {
        waitForMainShell()
        openSettings()

        // The Developer section is near the bottom, and its rows are built lazily.
        let phasesRow = app.buttons["Live Activity phases"]
        for _ in 0..<14 where !(phasesRow.exists && phasesRow.isHittable) { app.swipeUp() }
        if !phasesRow.waitForExistence(timeout: 6) {
            let link = app.staticTexts["Live Activity phases"]
            guard link.waitForExistence(timeout: 4) else {
                throw XCTSkip("Live Activity phases row only exists in DEBUG builds")
            }
            link.tap()
        } else {
            phasesRow.tap()
        }

        // The phases screen migrated to the V2 `ShellSubpageHeader`, which hides the
        // system navigation bar. Assert on screen-unique content instead of the old
        // "LA phases" nav-bar title.
        XCTAssertTrue(
            app.staticTexts["Platform assigned"].waitForExistence(timeout: 8),
            "Expected the Live Activity phases notification previews to appear"
        )
    }
}
