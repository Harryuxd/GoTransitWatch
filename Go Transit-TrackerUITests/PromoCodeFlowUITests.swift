import XCTest

final class PromoCodeFlowUITests: GoTransitTrackerUITestCase {
    // Run on a fresh simulator install: this exercises persistent, one-time redemption.
    func testInvalidValidAndAlreadyUsedCodeFlow() {
        openPromoEntry()
        let field = app.textFields["promoCodeInput"]
        let apply = app.buttons["promoCodeApply"]
        XCTAssertFalse(apply.isEnabled, "Empty codes cannot be applied")

        field.tap()
        field.typeText("NOT-A-REAL-CODE")
        XCTAssertTrue(apply.isEnabled)
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        if !apply.frame.isEmpty && !keyboard.frame.isEmpty {
            XCTAssertLessThanOrEqual(apply.frame.maxY, keyboard.frame.minY,
                                     "Apply must remain above the keyboard")
        }
        capture("Promo entry with keyboard")
        apply.tap()
        XCTAssertTrue(app.staticTexts["That code isn't valid. Check it and try again."].waitForExistence(timeout: 5))
        capture("Invalid promo code")

        app.buttons["Clear promo code"].tap()
        XCTAssertFalse(apply.isEnabled)
        field.typeText("UNION")
        apply.tap()
        XCTAssertTrue(app.staticTexts["Applied! 6 Months Free GO Train Watch Pro"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Pro promo active"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Valid until ")).firstMatch.exists)
        let keyboardDismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: keyboard)
        XCTAssertEqual(XCTWaiter.wait(for: [keyboardDismissed], timeout: 5), .completed)
        XCTAssertEqual(apply.label, "Done")
        capture("Promo code applied")

        apply.tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Redeemed"].waitForExistence(timeout: 5))

        // Relaunch verifies that the granted access and redemption history persist.
        app.terminate()
        app.launch()
        openPromoEntry()
        XCTAssertTrue(app.staticTexts["Pro promo active"].exists)
        field.tap()
        field.typeText("UNION")
        apply.tap()
        XCTAssertTrue(app.staticTexts["This promo code has already been used on this device."].waitForExistence(timeout: 5))
        capture("Previously used promo code")
        app.buttons["Back"].tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5))
    }

    private func openPromoEntry() {
        waitForMainShell()
        let close = app.buttons["Close"]
        if close.waitForExistence(timeout: 2) { close.tap() }
        tapTab(named: "Search")
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let redeem = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Redeem promo code")).firstMatch
        for _ in 0..<8 {
            if redeem.exists && redeem.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(redeem.waitForExistence(timeout: 5))
        redeem.tap()
        XCTAssertTrue(app.textFields["promoCodeInput"].waitForExistence(timeout: 5))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
