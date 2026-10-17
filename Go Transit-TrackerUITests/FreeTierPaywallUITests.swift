import XCTest
import UIKit

/// Exercises the native modal/tab lifecycle, beyond testing entitlement decisions.
final class FreeTierPaywallUITests: XCTestCase {
    func testRepeatedLockedTabsAndScheduleButtonsPresentPaywall() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestFreeTier", "-SuppressMetalHUD"]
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
        // The persistent header upgrade is phone-only; iPad uses the list card.
        if UIDevice.current.userInterfaceIdiom != .pad {
            for title in ["Routes", "UP Express", "Routes"] {
                app.tabBars.buttons[title].tap()
                let upgrade = app.buttons["Get GO transit watch Pro"].firstMatch
                XCTAssertTrue(upgrade.waitForExistence(timeout: 8))
                upgrade.tap()
                XCTAssertTrue(close.waitForExistence(timeout: 8), "\(title) Get Pro did not open the paywall")
                checkBottomButton(app)
                close.tap()
                waitUntilClosed(close)
            }
        }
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
