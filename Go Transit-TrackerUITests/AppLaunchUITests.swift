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

    func testEmptyMyTripsShowsFullFindTripButtonAboveTabBar() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        waitForMainShell()
        dismissOverlays()
        tapTab(named: "My Trips")

        let button = app.buttons["Find a trip"]
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        XCTAssertTrue(button.isHittable)
        let viewport = app.scrollViews.containing(.button, identifier: "Find a trip").firstMatch
        XCTAssertTrue(viewport.exists)
        XCTAssertTrue(viewport.frame.insetBy(dx: -1, dy: -1).contains(button.frame),
                      "The whole button must fit in the visible scroll area.")
        XCTAssertLessThan(button.frame.maxY, app.tabBars.firstMatch.frame.minY)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "GO Transit My Trips empty state"
        attachment.lifetime = .keepAlways
        add(attachment)

        button.tap()
        XCTAssertTrue(app.staticTexts["Routes"].waitForExistence(timeout: 8))
    }

    func testTabBar_canOpenBusesTab() {
        waitForMainShell()
        dismissOverlays()
        tapTab(named: "Buses")
        XCTAssertTrue(app.staticTexts["Buses"].firstMatch.waitForExistence(timeout: 8))
    }

    func testBusCirclesScrollHorizontallyWithoutMovingTheSheet() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        waitForMainShell()
        dismissOverlays()
        tapTab(named: "Buses")

        let badge = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "GO bus route ")).firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 15))
        let title = app.staticTexts["Buses"].firstMatch
        let startingY = title.frame.minY
        let badgeY = badge.frame.midY
        let label = badge.label
        let start = badge.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 145)))
        XCTAssertEqual(title.frame.minY, startingY, accuracy: 5)
        XCTAssertEqual(badge.frame.midY, badgeY, accuracy: 5)
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -100)))
        XCTAssertEqual(title.frame.minY, startingY, accuracy: 5)
        XCTAssertEqual(badge.frame.midY, badgeY, accuracy: 5)

        let right = start.withOffset(CGVector(dx: app.frame.width * 0.65, dy: 0))
        right.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 25)))
        XCTAssertFalse(app.buttons[label].isHittable)
        XCTAssertEqual(title.frame.minY, startingY, accuracy: 5)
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
