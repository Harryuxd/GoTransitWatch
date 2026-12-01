import XCTest

final class OnboardingLayoutUITests: XCTestCase {
    func testWelcomeArtworkAtScreenEdges() {
        let app = XCUIApplication()
        app.launchArguments = ["-ForceOnboarding"]
        app.launch()
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Full-screen onboarding welcome"
        attachment.lifetime = .keepAlways
        add(attachment)
        // The welcome splash advances on its own.
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 20))
        let next = XCTAttachment(screenshot: app.screenshot())
        next.name = "Onboarding feature page"
        next.lifetime = .keepAlways
        add(next)
    }

    /// buses-in-onboarding: stations and lines → Your buses → notifications.
    func testBusesStepFollowsStationsAndPrecedesNotifications() {
        let app = XCUIApplication()
        app.launchArguments = ["-ForceOnboarding"]
        app.launch()
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 20))
        app.buttons["Continue"].tap()

        XCTAssertTrue(app.staticTexts["Your buses"].waitForExistence(timeout: 10))
        let firstRoute = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Route '")).firstMatch
        if firstRoute.waitForExistence(timeout: 15) {
            firstRoute.tap()
            XCTAssertTrue(firstRoute.isSelected, "a tapped route shows as followed")
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Onboarding buses step"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["Continue"].tap()
        XCTAssertTrue(app.buttons["Get notified"].waitForExistence(timeout: 10))
    }
}
