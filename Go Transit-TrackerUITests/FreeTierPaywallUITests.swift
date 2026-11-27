import XCTest

/// Exercises the native modal/tab lifecycle, beyond testing entitlement decisions.
final class FreeTierPaywallUITests: XCTestCase {
    func testRepeatedLockedTabsAndSettingsPresentPaywall() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestFreeTier", "-SuppressMetalHUD"]
            + GoTransitTrackerUITestCase.skipTourArguments
        app.launch()
        // A full-screen launch paywall hides the underlying chrome from AX.
        let close = app.buttons["paywall.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 60))
        checkBottomButton(app)
        close.tap()
        waitUntilClosed(close)
        for title in ["My Trips", "My Trips", "Union", "Union"] {
            app.tabBars.buttons[title].tap()
            XCTAssertTrue(close.waitForExistence(timeout: 8), "\(title) did not open the paywall")
            close.tap()
            waitUntilClosed(close)
        }
        // Routes and Buses are open to free riders (full schedules, with ads): switching
        // to them must not open the paywall or show the capped-schedule upgrade.
        for title in ["Routes", "Buses", "Routes", "Buses"] {
            GoTransitTrackerUITestCase.dismissOverlays(in: app)
            let tab = app.tabBars.buttons[title]
            tab.tap()
            XCTAssertTrue(tab.wait(for: \.isSelected, toEqual: true, timeout: 8), "\(title) did not open")
            XCTAssertFalse(close.waitForExistence(timeout: 2), "\(title) must not open the paywall")
            XCTAssertFalse(app.buttons["Get GO transit watch Pro"].firstMatch.exists, "\(title) must not cap free schedules")
        }
        GoTransitTrackerUITestCase.dismissOverlays(in: app)
        app.tabBars.buttons["Search"].tap()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let proRow = app.staticTexts["GO transit watch Pro"].firstMatch
        for _ in 0..<12 where !proRow.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(proRow.isHittable)
        for _ in 0..<2 {
            proRow.tap()
            XCTAssertTrue(close.waitForExistence(timeout: 8), "Settings paywall presenter was blocked")
            close.tap()
            waitUntilClosed(close)
        }
        app.terminate()
    }

    /// With `EntitlementManager.freeTierIncludesFullSchedules` off, Routes is capped
    /// and offers Pro; Buses stays free.
    func testCappedSchedulesOfferProOnRoutesButNotBuses() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestFreeTier", "-UITestCappedSchedules", "-SuppressMetalHUD"]
            + GoTransitTrackerUITestCase.skipTourArguments
        app.launch()
        let close = app.buttons["paywall.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 60))
        close.tap()
        waitUntilClosed(close)

        let upgrade = app.buttons["Get GO transit watch Pro"].firstMatch
        // Nothing is capped when no trains are left today, so look at another day's board.
        if !upgrade.waitForExistence(timeout: 12) {
            let tomorrow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Show '")).firstMatch
            if tomorrow.exists { tomorrow.tap() }
        }
        XCTAssertTrue(upgrade.waitForExistence(timeout: 20), "A capped Routes board must offer Pro")
        GoTransitTrackerUITestCase.dismissOverlays(in: app)
        for _ in 0..<4 where !upgrade.isHittable { app.swipeUp() }
        upgrade.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        close.tap()
        waitUntilClosed(close)

        app.tabBars.buttons["Buses"].tap()
        XCTAssertTrue(app.staticTexts["Buses"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(close.waitForExistence(timeout: 2), "Buses must not open the paywall")
        XCTAssertFalse(upgrade.isHittable, "Buses must not cap schedules")
    }

    private func waitUntilClosed(_ close: XCUIElement) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: close)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 8), .completed)
    }

    private func checkBottomButton(_ app: XCUIApplication) {
        let button = app.buttons["paywall.continue"]
        XCTAssertTrue(button.exists)
        if !button.frame.isEmpty {
            XCTAssertGreaterThan(button.frame.midY, app.frame.height * 0.75,
                                 "Purchase button floated in the middle of the screen")
        }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
