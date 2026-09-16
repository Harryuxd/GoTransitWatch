import XCTest

class GoTransitTrackerUITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments.append("-UITesting")
        app.launch()
    }

    func waitForMainShell(timeout: TimeInterval = 25) {
        let tabs = app.otherElements["uitest.mainTabView"]
        XCTAssertTrue(tabs.waitForExistence(timeout: timeout), "V2 main tab chrome did not appear")
    }

    func tapTab(named title: String) {
        let button = app.tabBars.buttons[title]
        if button.waitForExistence(timeout: 5) {
            button.tap()
            return
        }
        let tab = app.buttons[title]
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "Tab “\(title)” not found")
        tab.tap()
    }
}
