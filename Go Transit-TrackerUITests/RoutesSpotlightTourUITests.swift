import XCTest

/// A brand-new rider should land on Routes after onboarding and see the one-time
/// 3-step tour straight away, without a second visit or tab switch.
final class RoutesSpotlightTourUITests: XCTestCase {
    func testTourAppearsRightAfterOnboarding() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestOnboarding", "-SuppressMetalHUD"]
        app.launch()

        let getStarted = app.buttons["Get started"]
        XCTAssertTrue(getStarted.waitForExistence(timeout: 30), "Onboarding welcome did not appear")
        getStarted.tap()

        // Favourites: Continue stays disabled until a station or line is picked.
        let station = app.buttons["Burlington"].firstMatch
        XCTAssertTrue(station.waitForExistence(timeout: 8), "Favourites page did not appear")
        station.tap()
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
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, !tourTitle.exists {
            // Interruption monitors only run when the test interacts with the app;
            // tap the status bar strip, which does nothing in the app itself.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
            _ = tourTitle.waitForExistence(timeout: 2)
        }

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "After onboarding"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(tourTitle.exists, "Routes tour did not appear within 30 s of finishing onboarding")
        XCTAssertTrue(app.staticTexts["1 of 3"].exists || app.staticTexts["1 of 2"].exists)
    }
}
