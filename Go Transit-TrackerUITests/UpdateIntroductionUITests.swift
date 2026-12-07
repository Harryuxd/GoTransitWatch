import XCTest
import UIKit

final class UpdateIntroductionUITests: XCTestCase {
    /// A simulator with no sandbox account may ask StoreKit to sign in on every launch.
    private func dismissStoreSignInIfNeeded() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let cancel = springboard.alerts.buttons["Cancel"]
        if cancel.waitForExistence(timeout: 5) { cancel.tap() }
    }

    private func waitForReleaseUI(_ element: XCUIElement, timeout: TimeInterval = 30) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let cancel = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Cancel"]
        while Date() < deadline {
            if cancel.exists { cancel.tap() }
            if element.waitForExistence(timeout: 1) { return true }
        }
        return false
    }

    func testUpdateBusPickerHasLightCanvasWhenAppIsDark() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestUpdateIntroduction", "-UITestResetUpdateIntroduction",
                               "-settings.appearance", "dark"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowLocation = springboard.alerts.buttons["Allow While Using App"]
        if allowLocation.waitForExistence(timeout: 5) { allowLocation.tap() }
        dismissStoreSignInIfNeeded()
        let title = app.staticTexts["Your buses"]
        XCTAssertTrue(waitForReleaseUI(title))
        let screenshot = app.screenshot()
        add(XCTAttachment(screenshot: screenshot))
        let image = try XCTUnwrap(screenshot.image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        // Blank canvas beside the title: dark text requires the light onboarding surface.
        let pixel = try XCTUnwrap(image.cropping(to: CGRect(x: 8 * scale, y: title.frame.midY * scale, width: 1, height: 1)))
        var rgba = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8,
                                             bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertTrue(rgba.prefix(3).allSatisfy { $0 > 230 }, "Your buses must not render light-mode content on a dark sheet: \(rgba)")
    }

    func testReturningRiderSeesBusesThenWhatsNewAndResumesAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestUpdateIntroduction", "-UITestResetUpdateIntroduction"]
        app.launch()
        dismissStoreSignInIfNeeded()
        XCTAssertTrue(app.staticTexts["Your buses"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["whatsNew.continue"].exists)
        app.buttons["Skip for now"].tap()
        XCTAssertTrue(waitForReleaseUI(app.buttons["whatsNew.continue"]))
        XCTAssertTrue(app.staticTexts["Explore GO Buses"].exists)
        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestUpdateIntroduction"]
        app.launch()
        dismissStoreSignInIfNeeded()
        XCTAssertTrue(waitForReleaseUI(app.buttons["whatsNew.continue"]))
        XCTAssertFalse(app.staticTexts["Your buses"].exists)
        app.buttons["whatsNew.continue"].tap()
        XCTAssertTrue(app.staticTexts["Change the day"].waitForExistence(timeout: 45))
        XCTAssertFalse(app.buttons["Skip"].exists)
        let next = app.buttons["Next"]
        let done = app.buttons["Got it"]
        for _ in 0..<3 {
            if done.exists { break }
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            next.tap()
            _ = done.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        dismissStoreSignInIfNeeded()
        XCTAssertTrue(app.otherElements["uitest.mainTabView"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["Your buses"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["whatsNew.continue"].exists)
        XCTAssertFalse(app.staticTexts["Change the day"].exists)
    }

    func testBusesTourAppearsOnlyOnBusesAndCompletesOnce() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestBusesTour", "-UITestResetUpdateIntroduction"]
            + GoTransitTrackerUITestCase.skipTourArguments
        app.launch()
        dismissStoreSignInIfNeeded()
        XCTAssertTrue(app.otherElements["uitest.mainTabView"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["Choose a bus route"].exists)
        app.tabBars.buttons["Buses"].tap()
        XCTAssertTrue(app.staticTexts["Choose a bus route"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["Skip"].exists)
        for title in ["Find a stop or route", "Choose your travel day", "Nearby and saved buses"] {
            app.buttons["Next"].tap()
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
        }
        app.buttons["Got it"].tap()
        app.terminate()
        app.launchArguments = ["-UITesting", "-UITestBusesTour"] + GoTransitTrackerUITestCase.skipTourArguments
        app.launch()
        dismissStoreSignInIfNeeded()
        XCTAssertTrue(app.tabBars.buttons["Buses"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Buses"].tap()
        XCTAssertFalse(app.staticTexts["Choose a bus route"].waitForExistence(timeout: 5))
    }
}
