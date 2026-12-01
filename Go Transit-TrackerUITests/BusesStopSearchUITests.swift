import XCTest

/// Buses tab: the stop search sits above the route circles and turns the board into a
/// search state in place (no sheet); the title menu switches Nearby / Favourite Buses.
final class BusesStopSearchUITests: GoTransitTrackerUITestCase {
    func testStopSearchTurnsBoardIntoSearchState() {
        waitForMainShell()
        dismissOverlays()
        tapTab(named: "Buses")

        let search = app.buttons["Search stops"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        let firstRoute = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'GO bus route'")).firstMatch
        if firstRoute.waitForExistence(timeout: 15) {
            XCTAssertLessThan(search.frame.maxY, firstRoute.frame.minY, "search sits above the route circles")
        }

        search.tap()
        let field = app.textFields["Search stops & terminals"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the field is typed into in place")
        XCTAssertTrue(app.buttons["Cancel"].exists)
        XCTAssertFalse(app.navigationBars["From stop"].exists, "no stop search sheet")
        field.typeText("Square One")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Buses inline stop search"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["Cancel"].tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
    }

    func testTitleMenuSwitchesToFavouriteBuses() {
        waitForMainShell()
        dismissOverlays()
        tapTab(named: "Buses")

        let title = app.buttons["Nearby Routes"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        app.buttons["Favourite Buses"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Favourite Buses"].waitForExistence(timeout: 5))
    }
}
