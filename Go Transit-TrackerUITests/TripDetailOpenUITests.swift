import XCTest

/// Trip Details must present as soon as a Search result is tapped, before its
/// heavier sections (map, itinerary, departure pickers) finish loading.
///
/// Uses live GO data, so it skips rather than fails when no trips come back.
/// Run it on one simulator (`-parallel-testing-enabled NO`): location and
/// tracking prompts are answered in the test.
final class TripDetailOpenUITests: GoTransitTrackerUITestCase {
    /// Debug simulator builds through XCUITest (which waits for idle and snapshots the
    /// tree) measured 1.5 s for an open that is ~250 ms on device in Release. The
    /// device budget is checked with the `open.tripDetail` signpost (task 3.3).
    private static let openBudget: TimeInterval = 2

    func testSearchResultTripOpensQuickly() throws {
        waitForMainShell()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        answerSystemPrompts(in: springboard)
        dismissOverlays()

        // Brantford Bus Terminal → Union Station.
        tapTab(named: "Search")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Search field not found")
        field.tap()
        app.typeText("Brantford Bus Terminal")
        pick("Brantford Bus Terminal")

        let toField = app.textFields.firstMatch
        if toField.waitForExistence(timeout: 5) { toField.tap() }
        app.typeText("Union Station")
        pick("Union Station")
        answerSystemPrompts(in: springboard)

        let row = app.descendants(matching: .any)["uitest.searchTripRow"].firstMatch
        guard row.waitForExistence(timeout: 45) else {
            attachScreenshot("noResults")
            throw XCTSkip("No search results for Brantford → Union (network or no service).")
        }
        row.tap()

        let header = app.descendants(matching: .any)["uitest.tripDetailHeader"].firstMatch
        let tapped = Date()
        let appeared = header.waitForExistence(timeout: 10)
        let seconds = Date().timeIntervalSince(tapped)
        attachScreenshot("tripDetail")
        XCTAssertTrue(appeared, "Trip Details header never appeared")
        XCTAssertLessThanOrEqual(seconds, Self.openBudget, "Trip Details header took \(seconds) s")
    }

    /// Closing Trip Details returns to the same board: rows are there at once,
    /// with no skeleton or reload.
    func testReturningFromTripDetailsKeepsTheBoard() throws {
        try testSearchResultTripOpensQuickly()
        let close = app.buttons["Close trip details"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "No close button on Trip Details")
        close.tap()

        let row = app.descendants(matching: .any)["uitest.searchTripRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 1), "Search rows weren't there on return")
        attachScreenshot("backOnSearch")
        XCTAssertFalse(app.staticTexts["Finding more trips…"].exists, "The finished board started loading again")
    }

    private func pick(_ name: String) {
        let suggestion = app.staticTexts[name].firstMatch
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10), "\(name) suggestion not found")
        suggestion.tap()
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Allows location (Search can start from it) and declines tracking.
    private func answerSystemPrompts(in springboard: XCUIApplication) {
        let answers = ["Allow While Using App", "Ask App Not to Track"]
        for _ in 0..<4 {
            let alert = springboard.alerts.firstMatch
            guard alert.waitForExistence(timeout: 3) else { return }
            guard let label = answers.first(where: { alert.buttons[$0].exists }) else { return }
            alert.buttons[label].tap()
        }
    }
}
