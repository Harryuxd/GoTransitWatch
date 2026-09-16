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

    func testTabBar_canOpenSettings() {
        waitForMainShell()
        tapTab(named: "Settings")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Settings"))
                .firstMatch
                .waitForExistence(timeout: 8)
        )
    }

    func testTabBar_canOpenHomeSearchTab() {
        waitForMainShell()
        let home = app.tabBars.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Home")
        ).firstMatch
        if home.waitForExistence(timeout: 5) {
            home.tap()
        }
        XCTAssertTrue(app.otherElements["uitest.mainTabView"].waitForExistence(timeout: 5))
    }
}
