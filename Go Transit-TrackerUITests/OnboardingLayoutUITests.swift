import XCTest

final class OnboardingLayoutUITests: XCTestCase {
    func testWelcomeArtworkAtScreenEdges() {
        let app = XCUIApplication()
        app.launchArguments = ["-ForceOnboarding"]
        app.launch()
        XCTAssertTrue(app.buttons["Get started"].waitForExistence(timeout: 20))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Full-screen onboarding welcome"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["Get started"].tap()
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 5))
        let next = XCTAttachment(screenshot: app.screenshot())
        next.name = "Onboarding feature page"
        next.lifetime = .keepAlways
        add(next)
    }
}
