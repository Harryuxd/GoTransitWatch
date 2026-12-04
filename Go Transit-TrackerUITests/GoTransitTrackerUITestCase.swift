import XCTest

class GoTransitTrackerUITestCase: XCTestCase {
    var app: XCUIApplication!

    /// The one-time Routes tour covers the tab bar; `RoutesSpotlightTourUITests` tests it.
    static let skipTourArguments = ["-tips.routesSpotlightSeen.release1.3", "YES", "-tips.favoriteRouteSpotlightSeen.v1", "YES"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-UITesting"] + Self.skipTourArguments
        app.launch()
    }

    func waitForMainShell(timeout: TimeInterval = 25) {
        let tabs = app.otherElements["uitest.mainTabView"]
        XCTAssertTrue(tabs.waitForExistence(timeout: timeout), "V2 main tab chrome did not appear")
    }

    /// The launch paywall, and AdMob's test-ad overlay (debug only), both cover the tab bar.
    func dismissOverlays() {
        Self.dismissOverlays(in: app)
    }

    static func dismissOverlays(in app: XCUIApplication) {
        for label in ["paywall.close", "Dismiss"] {
            let button = app.buttons[label].firstMatch
            if button.exists { button.tap() }
        }
    }

    /// Settings opens from the gear on Search.
    func openSettings() {
        dismissOverlays()
        tapTab(named: "Search")
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
    }

    func tapTab(named title: String) {
        let button = app.tabBars.buttons[title]
        if button.waitForExistence(timeout: 5) {
            button.tap()
            return
        }
        let tab = app.buttons[title]
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "Tab “\(title)” not found")
        tab.tap()
    }
}
