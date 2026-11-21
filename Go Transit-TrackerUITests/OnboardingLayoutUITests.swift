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
}
