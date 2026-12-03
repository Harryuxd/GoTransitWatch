import XCTest

final class StationPhotoLayoutUITests: XCTestCase {
    @MainActor private func launch(_ code: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-UITestStation", code, "-UITestStationStats", "-SuppressMetalHUD"] + GoTransitTrackerUITestCase.skipTourArguments + extra
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Ask App Not to Track", "Don’t Allow", "Don't Allow"] {
            let deny = springboard.buttons[label]
            if deny.waitForExistence(timeout: 3) { deny.tap() }
        }
        return app
    }
    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testPhotoHeroScrollAndFavourite() {
        let app = launch("BR")
        XCTAssertTrue(app.buttons["Close station details"].waitForExistence(timeout: 30))
        let close = app.buttons["Close station details"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        capture(app, "Brampton-photo-light")
        let favourite = app.buttons["Favourite station"]
        let remove = app.buttons["Remove favourite station"]
        if favourite.exists { favourite.tap(); XCTAssertTrue(remove.exists); remove.tap() }
        else { remove.tap(); XCTAssertTrue(favourite.exists); favourite.tap() }
        app.swipeUp()
        capture(app, "Brampton-scrolled")
        XCTAssertTrue(close.exists)
        let aiLabel = app.staticTexts["AI brief"].firstMatch
        for _ in 0..<5 {
            if aiLabel.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(aiLabel.waitForExistence(timeout: 5))
        capture(app, "Station-AI-brief-fixture")
    }
    @MainActor func testUnionDarkPhoto() {
        let app = launch("UN", extra: ["-UITestStationDark"])
        XCTAssertTrue(app.buttons["Close station details"].waitForExistence(timeout: 30))
        capture(app, "Union-photo-dark")
    }
    @MainActor func testWestHarbourLightControlsAndDirectionalPerformance() {
        continueAfterFailure = false
        let app = launch("WR")
        XCTAssertTrue(app.buttons["Close station details"].waitForExistence(timeout: 30))
        capture(app, "West-Harbour-contrasting-controls-light")
        let today = app.buttons["Today"]
        for _ in 0..<7 {
            if today.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(today.isHittable)
        app.swipeUp()
        XCTAssertFalse(app.staticTexts["Status now"].exists)
        XCTAssertFalse(app.staticTexts["Trains per hour"].exists)
        XCTAssertFalse(app.staticTexts["Departure delays"].exists)
        XCTAssertFalse(app.staticTexts["Arrival delays"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Towards Union")).firstMatch.exists)
        capture(app, "West-Harbour-directional-performance")
    }
    @MainActor func testFiveAmenitiesExpandCollapseAndAlertOpensDetail() {
        continueAfterFailure = false
        let app = launch("KI", extra: ["-UITestStationDark", "-UITestStationDetails"])
        XCTAssertTrue(app.buttons["Close station details"].waitForExistence(timeout: 30))
        let expand = app.buttons["station.amenities.expand"]
        for _ in 0..<5 {
            if expand.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(expand.isHittable)
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "station.amenity.fixture."))
        XCTAssertEqual(rows.count, 5)
        expand.tap()
        XCTAssertEqual(rows.count, 8)
        capture(app, "Kitchener-expanded-amenities-dark")
        for _ in 0..<3 {
            if expand.isHittable { break }
            app.swipeUp()
        }
        expand.tap()
        XCTAssertEqual(rows.count, 5)
        let notice = app.buttons["station.alert.station-detail-ui-notice"]
        for _ in 0..<6 {
            if notice.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(notice.isHittable)
        notice.tap()
        XCTAssertTrue(app.staticTexts["Full official notice text for the station alert interaction test."].waitForExistence(timeout: 10))
        capture(app, "Station-alert-detail-sheet")
        app.buttons["Close"].firstMatch.tap()
        let more = app.buttons["station.moreServiceNotices"]
        for _ in 0..<5 {
            if more.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(more.isHittable)
        more.tap()
        let second = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Second station notice")).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Other station facility notice")).firstMatch.exists)
        let subtitle = app.staticTexts["Kitchener GO"].firstMatch
        XCTAssertTrue(subtitle.exists)
        XCTAssertEqual(subtitle.frame.midX, app.frame.midX, accuracy: 3)
        capture(app, "Station-filtered-service-alerts")
    }
    @MainActor func testBramaleaPhotoAndClassicFallback() {
        let app = launch("BE")
        XCTAssertTrue(app.buttons["Close station details"].waitForExistence(timeout: 30))
        capture(app, "Bramalea-photo-light")
        app.terminate()
        let classic = launch("BE", extra: ["-UITestClassicStation"])
        XCTAssertTrue(classic.buttons["Details"].waitForExistence(timeout: 20))
        capture(classic, "Bramalea-classic")
    }
}
