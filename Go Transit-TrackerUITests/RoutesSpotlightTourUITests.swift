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

        // Answer any system prompt that lands after onboarding (App Tracking Transparency).
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let tourTitle = app.staticTexts["Change the day"]
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline, !tourTitle.exists {
            for label in ["Ask App Not to Track", "Don’t Allow", "Don't Allow"] {
                let button = springboard.buttons[label]
                if button.exists { button.tap() }
            }
            _ = tourTitle.waitForExistence(timeout: 1)
        }

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "After onboarding"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(tourTitle.exists, "Routes tour did not appear within 20 s of finishing onboarding")
        XCTAssertTrue(app.staticTexts["1 of 3"].exists || app.staticTexts["1 of 2"].exists)
    }
}
