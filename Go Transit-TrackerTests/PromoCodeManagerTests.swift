import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class PromoCodeManagerTests: XCTestCase {
    private func store() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "PromoTests-\(UUID())")!
        return defaults
    }

    func testStationAddsSixMonthsAfterRemainingIntroductoryAccess() {
        let defaults = store()
        let now = Date()
        let introEnd = now.addingTimeInterval(20 * 86_400)
        let manager = PromoCodeManager(defaults: defaults)
        guard case .success(days: 180, _) = manager.redeem(code: " UNION ", now: now, gracePeriodEnd: introEnd) else {
            return XCTFail("Station promo should redeem")
        }
        XCTAssertEqual(manager.promoExpiresAt, Calendar.current.date(byAdding: .month, value: 6, to: introEnd))
        XCTAssertTrue(manager.isPromoActive)
        let restored = PromoCodeManager(defaults: defaults)
        XCTAssertEqual(restored.promoExpiresAt, manager.promoExpiresAt)
        guard case .alreadyUsed = restored.redeem(code: "union", now: now, gracePeriodEnd: introEnd) else {
            return XCTFail("Redemption must remain used after relaunch")
        }
    }

    func testFriendCodeGrantsTwoYearsAndNormalizesInput() {
        let now = Date()
        let manager = PromoCodeManager(defaults: store())
        guard case .success(days: 730, _) = manager.redeem(code: " 67inthehouse ", now: now, gracePeriodEnd: now.addingTimeInterval(-1)) else {
            return XCTFail("Friends code should grant two years")
        }
        XCTAssertEqual(manager.promoExpiresAt, Calendar.current.date(byAdding: .year, value: 2, to: now))
    }

    func testAnotherPromoPreservesExistingUnexpiredAccess() {
        let now = Date()
        let manager = PromoCodeManager(defaults: store())
        _ = manager.redeem(code: "UNION", now: now, gracePeriodEnd: now)
        let firstExpiry = manager.promoExpiresAt!
        _ = manager.redeem(code: "67INTHEHOUSE", now: now.addingTimeInterval(10), gracePeriodEnd: now)
        XCTAssertEqual(manager.promoExpiresAt, Calendar.current.date(byAdding: .year, value: 2, to: firstExpiry))
    }

    func testLegacyPromoSurvivesAndExpiresAtItsStoredBoundary() {
        let defaults = store()
        let activated = Date().addingTimeInterval(-86_400)
        defaults.set("UNION", forKey: "promo.activeCode.v1")
        defaults.set(activated, forKey: "promo.activatedAt.v1")
        defaults.set(180, forKey: "promo.grantedDays.v1")
        let manager = PromoCodeManager(defaults: defaults)
        XCTAssertEqual(manager.promoExpiresAt, activated.addingTimeInterval(180 * 86_400))
        manager.refreshState(now: activated.addingTimeInterval(180 * 86_400))
        XCTAssertFalse(manager.isPromoActive)
    }

    func testInvalidAndEmptyCodesDoNotGrantAccess() {
        let manager = PromoCodeManager(defaults: store())
        for code in ["", "   ", "NOT-A-REAL-CODE"] {
            guard case .invalidCode = manager.redeem(code: code) else {
                return XCTFail("Invalid input must be rejected")
            }
        }
        XCTAssertFalse(manager.isPromoActive)
        XCTAssertNil(manager.activeCode)
        XCTAssertNil(manager.promoExpiresAt)
    }

    func testLineCodeGrantsOneYearAndReuseDoesNotExtendExpiry() {
        let now = Date()
        let manager = PromoCodeManager(defaults: store())
        guard case .success(days: 365, _) = manager.redeem(code: "lakeshore west", now: now, gracePeriodEnd: now) else {
            return XCTFail("Line code should grant one year")
        }
        let expiry = Calendar.current.date(byAdding: .year, value: 1, to: now)
        XCTAssertEqual(manager.promoExpiresAt, expiry)
        guard case .alreadyUsed = manager.redeem(code: " LAKESHORE WEST ", now: now, gracePeriodEnd: now) else {
            return XCTFail("Reusing a code must be rejected")
        }
        XCTAssertEqual(manager.promoExpiresAt, expiry)
    }
}
