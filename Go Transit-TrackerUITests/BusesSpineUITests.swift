import XCTest

final class BusesSpineUITests: XCTestCase {
    func testLegacyRowsPreferenceStillShowsTappableSpine() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-debug.busRouteStopsStyle", "rows"]
            + GoTransitTrackerUITestCase.skipTourArguments
        app.launch()
        let cancel = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Cancel"]
        if cancel.waitForExistence(timeout: 5) { cancel.tap() }
        XCTAssertTrue(app.tabBars.buttons["Buses"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Buses"].tap()
        let route = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "GO bus route ")).firstMatch
        XCTAssertTrue(route.waitForExistence(timeout: 30))
        route.tap()
        let stop = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "buses.spineStop.")).firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 30))
        stop.tap()
        XCTAssertTrue(app.descendants(matching: .any)["uitest.tripDetailHeader"].firstMatch.waitForExistence(timeout: 15))
    }
}
