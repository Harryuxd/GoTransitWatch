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
    @MainActor func testPullingPhotoDownDismissesStationSheet() {
        let app = launch("KI")
        let close = app.buttons["Close station details"]
        XCTAssertTrue(close.waitForExistence(timeout: 30))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(close.waitForNonExistence(timeout: 10), "Pulling the photo down should dismiss the sheet instead of refreshing its list.")
        capture(app, "Station-photo-pull-dismissed")
    }
    @MainActor func testStationSectionsAndSharedBusBoardingRows() {
        continueAfterFailure = false
        let app = launch("KI", extra: ["-UITestStationDetails", "-UITestStationSections"])
        XCTAssertTrue(app.buttons["Close station details"].waitForExistence(timeout: 30))
        func heading(_ text: String) -> XCUIElement {
            if ["About", "Amenities", "Parking", "Transit connections"].contains(text) {
                return app.staticTexts["station.section.\(text)"]
            }
            return app.staticTexts.matching(NSPredicate(format: "label MATCHES[c] %@", text)).firstMatch
        }
        let about = heading("About")
        let amenities = heading("Amenities")
        XCTAssertTrue(about.exists)
        XCTAssertTrue(amenities.exists)
        XCTAssertLessThan(about.frame.minY, amenities.frame.minY)
        let parking = heading("Parking")
        for _ in 0..<6 { if parking.isHittable { break }; app.swipeUp() }
        let connections = heading("Transit connections")
        XCTAssertTrue(parking.isHittable)
        XCTAssertTrue(connections.exists)
        XCTAssertLessThan(parking.frame.minY, connections.frame.minY)
        capture(app, "Station-parking-and-transit-connections")
        let trains = heading("Train departures")
        for _ in 0..<12 { if trains.isHittable { break }; app.swipeUp() }
        let buses = heading("Bus boarding")
        XCTAssertTrue(trains.isHittable)
        XCTAssertTrue(buses.exists)
        XCTAssertLessThan(trains.frame.minY, buses.frame.minY)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Towards Bramalea GO")).firstMatch.exists)
        capture(app, "Station-train-departures-and-bus-boarding")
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
