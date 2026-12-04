import XCTest

/// A brand-new rider should land on Routes after onboarding and see the one-time
/// tour straight away, without a second visit or tab switch.
final class RoutesSpotlightTourUITests: XCTestCase {
    func testTourAppearsRightAfterOnboarding() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestOnboarding", "-SuppressMetalHUD"]
        app.launch()

        // The welcome splash advances to favourites on its own.
        let station = app.buttons["Burlington"].firstMatch
        XCTAssertTrue(station.waitForExistence(timeout: 30), "Favourites page did not appear")
        station.tap()
        app.buttons["Continue"].tap()

        // Your buses is optional; pass it explicitly before notifications.
        XCTAssertTrue(app.staticTexts["Your buses"].waitForExistence(timeout: 8))
        app.buttons["Continue"].tap()

        // Notifications page: skip the system prompt.
        let skipForNow = app.buttons["Skip for now"]
        XCTAssertTrue(skipForNow.waitForExistence(timeout: 8), "Notifications page did not appear")
        skipForNow.tap()

        // The App Tracking Transparency prompt lands right after onboarding; the tour
        // must wait for it, then appear once it is answered.
        addUIInterruptionMonitor(withDescription: "System prompt") { alert in
            for label in ["Ask App Not to Track", "Don’t Allow", "Don't Allow"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
        let tourTitle = app.staticTexts["Change the day"]
        let paywallClose = app.buttons["Close"]
        let deadline = Date().addingTimeInterval(45)
        while Date() < deadline, !tourTitle.exists {
            if paywallClose.exists {
                paywallClose.tap()
            } else {
                // Interruption monitors only run when the test interacts with the app;
                // tap the status bar strip, which does nothing in the app itself.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
            }
            _ = tourTitle.waitForExistence(timeout: 2)
        }

        attachScreenshot(app, name: "After onboarding")
        XCTAssertTrue(tourTitle.exists, "Routes tour did not appear within 45 s of finishing onboarding")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1 of '")).firstMatch.exists)

        // Walk every step so each bubble's layout is captured.
        var step = 1
        while app.buttons["Next"].exists, step < 5 {
            app.buttons["Next"].tap()
            step += 1
            sleep(2)
            attachScreenshot(app, name: "Tour step \(step)")
        }
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
