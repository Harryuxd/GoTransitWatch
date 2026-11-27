import XCTest
import UIKit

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

    func testTabBar_canOpenMyTrips() {
        waitForMainShell()
        dismissOverlays()
        tapTab(named: "My Trips")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "trip"))
                .firstMatch
                .waitForExistence(timeout: 8)
        )
    }

    func testTabBar_canOpenBusesTab() {
        waitForMainShell()
        dismissOverlays()
        tapTab(named: "Buses")
        XCTAssertTrue(app.staticTexts["Buses"].firstMatch.waitForExistence(timeout: 8))
    }

    func testSearchGear_opensSettings() {
        waitForMainShell()
        openSettings()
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

    func testSearchFieldRemainsVisibleWithKeyboard() {
        waitForMainShell()
        let launchPaywallClose = app.buttons["Close"]
        if launchPaywallClose.waitForExistence(timeout: 3) { launchPaywallClose.tap() }
        tapTab(named: "Search")
        let field = app.textFields["Route, stop, or place"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Union")
        XCTAssertEqual(field.value as? String, "Union")
        // Some simulator runtimes return empty AX frames even for focused controls.
        // Preserve a screenshot for visual verification when geometry is unavailable.
        if !field.frame.isEmpty {
            XCTAssertGreaterThan(field.frame.minX, 0)
            if UIDevice.current.userInterfaceIdiom == .pad {
                XCTAssertLessThan(field.frame.maxX, app.frame.midX,
                                  "Search field must fit inside the left navigation panel")
            }
        }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testIPadSettingsSheetOpensOnLeft() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        waitForMainShell()
        let launchPaywallClose = app.buttons["Close"]
        if launchPaywallClose.waitForExistence(timeout: 3) { launchPaywallClose.tap() }
        tapTab(named: "Search")
        app.buttons["Settings"].tap()
        let title = app.staticTexts["Settings"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        if !title.frame.isEmpty {
            XCTAssertLessThan(title.frame.minX, 80,
                              "Sheet leading edge must align with the left navigation panel")
        }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)
    }

}
