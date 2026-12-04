import XCTest

final class UpdateIntroductionUITests: XCTestCase {
    /// A simulator with no sandbox account may ask StoreKit to sign in on every launch.
    private func dismissStoreSignInIfNeeded() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let cancel = springboard.alerts.buttons["Cancel"]
        if cancel.waitForExistence(timeout: 5) { cancel.tap() }
    }

    private func waitForReleaseUI(_ element: XCUIElement, timeout: TimeInterval = 30) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let cancel = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Cancel"]
        while Date() < deadline {
            if cancel.exists { cancel.tap() }
            if element.waitForExistence(timeout: 1) { return true }
        }
        return false
    }

    func testReturningRiderSeesBusesThenWhatsNewAndResumesAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestUpdateIntroduction", "-UITestResetUpdateIntroduction"]
        app.launch()
        dismissStoreSignInIfNeeded()
        XCTAssertTrue(app.staticTexts["Your buses"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["whatsNew.continue"].exists)
        app.buttons["Skip for now"].tap()
        XCTAssertTrue(waitForReleaseUI(app.buttons["whatsNew.continue"]))
        XCTAssertTrue(app.staticTexts["Explore GO Buses"].exists)
        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestUpdateIntroduction"]
        app.launch()
        dismissStoreSignInIfNeeded()
        XCTAssertTrue(waitForReleaseUI(app.buttons["whatsNew.continue"]))
        XCTAssertFalse(app.staticTexts["Your buses"].exists)
        app.buttons["whatsNew.continue"].tap()
        XCTAssertTrue(app.staticTexts["Change the day"].waitForExistence(timeout: 45))
        app.buttons["Skip"].tap()
        app.terminate()
        app.launch()
        dismissStoreSignInIfNeeded()
        XCTAssertTrue(app.otherElements["uitest.mainTabView"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["Your buses"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["whatsNew.continue"].exists)
        XCTAssertFalse(app.staticTexts["Change the day"].exists)
    }

    func testBusesTourAppearsOnlyOnBusesAndCompletesOnce() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestBusesTour", "-UITestResetUpdateIntroduction"]
            + GoTransitTrackerUITestCase.skipTourArguments
        app.launch()
        dismissStoreSignInIfNeeded()
        XCTAssertTrue(app.otherElements["uitest.mainTabView"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["Choose a bus route"].exists)
        app.tabBars.buttons["Buses"].tap()
        XCTAssertTrue(app.staticTexts["Choose a bus route"].waitForExistence(timeout: 30))
        for title in ["Find a stop or route", "Choose your travel day", "Nearby and saved buses"] {
            app.buttons["Next"].tap()
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
        }
        app.buttons["Got it"].tap()
        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestBusesTour"] + GoTransitTrackerUITestCase.skipTourArguments
        app.launch()
        dismissStoreSignInIfNeeded()
        XCTAssertTrue(app.tabBars.buttons["Buses"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Buses"].tap()
        XCTAssertFalse(app.staticTexts["Choose a bus route"].waitForExistence(timeout: 5))
    }
}
