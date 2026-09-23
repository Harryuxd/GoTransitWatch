import XCTest

final class AppLaunchUITests: GoTransitTrackerUITestCase {
    func testLaunch_showsMainTabChrome() {
        waitForMainShell()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }

    func testLaunch_doesNotShowOnboardingWelcome() {
        waitForMainShell()
        let welcome = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "welcome")
        ).firstMatch
        XCTAssertFalse(welcome.waitForExistence(timeout: 2))
    }

    func testTabBar_canOpenMyTrains() {
        waitForMainShell()
        tapTab(named: "My Trains")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "train"))
                .firstMatch
                .waitForExistence(timeout: 8)
        )
    }

    func testTabBar_canOpenMoreTab() {
        waitForMainShell()
        tapTab(named: "More")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Settings"))
                .firstMatch
                .waitForExistence(timeout: 8)
        )
    }

    func testTabBar_canOpenRoutesTab() {
        waitForMainShell()
        let routesTab = app.tabBars.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Routes")
        ).firstMatch
        if routesTab.waitForExistence(timeout: 5) {
            routesTab.tap()
        }
        XCTAssertTrue(app.otherElements["uitest.mainTabView"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.staticTexts["Routes"].waitForExistence(timeout: 5)
        )
    }
}
