import XCTest

final class ServiceAlertNotificationUITests: XCTestCase {
    func testColdLaunchNotificationOpensFullAlertSheetWithoutPaywallOrNetwork() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestFreeTier", "-UITestServiceAlert", "-SuppressMetalHUD"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Service alert notification test"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["Full Metrolinx service alert. Replacement buses run between the affected stations."].exists)
        XCTAssertFalse(app.buttons["paywall.close"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }
}
