import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class FreePreviewTests: XCTestCase {
    private let previewKeys = [
        "monetization.firstLaunchDate", "monetization.freePreviewEndedAt",
        "monetization.debug.forceFreeTier", "monetization.debug.grantPro",
        "promo.activeCode.v1", "promo.activatedAt.v1", "promo.expiresAt.v2",
    ]
    private var savedValues: [String: Any] = [:]

    override func setUp() async throws {
        let store = SharedDefaults.userDefaults()
        for key in previewKeys {
            savedValues[key] = store.object(forKey: key)
            store.removeObject(forKey: key)
        }
        store.set(false, forKey: "monetization.debug.grantPro")
        store.set(Date(), forKey: "monetization.firstLaunchDate")
    }

    override func tearDown() async throws {
        let store = SharedDefaults.userDefaults()
        for key in previewKeys {
            if let value = savedValues[key] { store.set(value, forKey: key) }
            else { store.removeObject(forKey: key) }
        }
        savedValues = [:]
    }

    func testFreshInstallationHasFreePreview() {
        let manager = EntitlementManager()
        XCTAssertTrue(manager.isGracePeriodActive)
        XCTAssertEqual(manager.graceDaysRemaining, 30)
    }

    func testPreviewDoesNotOpenPaywallFromSettingsOrAutomaticUpsell() async {
        let manager = EntitlementManager()
        await manager.refreshEntitlements()
        XCTAssertTrue(manager.isInGracePeriod)
        manager.presentPaywall(source: .launch)
        XCTAssertNil(manager.presentedPaywallSource)
        manager.presentPaywall(source: .managePro, bypassSessionLimit: true)
        XCTAssertNil(manager.presentedPaywallSource)
    }

    func testEveryExplicitFeatureCanReopenPaywallWithoutRestarting() async {
        let manager = EntitlementManager()
        await manager.endFreePreview()
        manager.presentLaunchPaywallIfNeeded()
        XCTAssertEqual(manager.presentedPaywallSource, .launch)
        manager.dismissPaywall()
        for source: PurchaseSource in [.savedTrips, .unionDepartures, .fullSchedule,
                                       .tripPlanner, .datePicker, .reminders,
                                       .tracking, .platformNumbers, .managePro] {
            for _ in 0..<2 {
                manager.presentPaywall(source: source)
                XCTAssertEqual(manager.presentedPaywallSource, source)
                manager.dismissPaywall()
            }
        }
        manager.presentLaunchPaywallIfNeeded()
        XCTAssertNil(manager.presentedPaywallSource, "Automatic prompts remain capped")
    }

    func testFinalPartialDayShowsOneDayRemaining() {
        SharedDefaults.userDefaults().set(Date().addingTimeInterval(-29.5 * 86_400),
                                         forKey: "monetization.firstLaunchDate")
        XCTAssertEqual(EntitlementManager().graceDaysRemaining, 1)
    }

    #if DEBUG
    func testEndingPreviewClearsGrantProOverride() async {
        let manager = EntitlementManager()
        manager.debugGrantPro = true
        await manager.refreshEntitlements()
        XCTAssertTrue(manager.isProActive)
        await manager.endFreePreview()
        XCTAssertFalse(manager.debugGrantPro)
        XCTAssertFalse(manager.isProActive)
        XCTAssertEqual(manager.graceDaysRemaining, 0)
        let relaunched = EntitlementManager()
        await relaunched.refreshEntitlements()
        XCTAssertFalse(relaunched.isProActive)
    }

    func testPreviouslyEndedPreviewIgnoresSavedDebugGrant() async {
        let store = SharedDefaults.userDefaults()
        store.set(Date(), forKey: "monetization.freePreviewEndedAt")
        store.set(true, forKey: "monetization.debug.grantPro")
        let manager = EntitlementManager()
        await manager.refreshEntitlements()
        XCTAssertFalse(manager.debugGrantPro)
        XCTAssertFalse(manager.isProActive)
    }
    #endif

    func testThirtyDayPreviewExpiresNaturally() {
        SharedDefaults.userDefaults().set(Date().addingTimeInterval(-31 * 86_400),
                                         forKey: "monetization.firstLaunchDate")
        XCTAssertFalse(EntitlementManager().isGracePeriodActive)
    }

    func testLegacyPromoDoesNotUnlockEndedPreview() async {
        let store = SharedDefaults.userDefaults()
        store.set("UNION", forKey: "promo.activeCode.v1")
        store.set(Date(), forKey: "promo.activatedAt.v1")
        store.set(Date().addingTimeInterval(180 * 86_400), forKey: "promo.expiresAt.v2")
        let manager = EntitlementManager()
        await manager.endFreePreview()
        XCTAssertFalse(manager.isProActive,
                       "A saved custom promo must not grant access outside StoreKit")
    }

    func testEndingPreviewPersistsAndLeavesFreeFeaturesAvailable() async {
        let manager = EntitlementManager()
        await manager.endFreePreview()
        XCTAssertFalse(manager.isGracePeriodActive)
        XCTAssertFalse(manager.isInGracePeriod)
        XCTAssertFalse(manager.isProActive)
        // Ad-supported free tier keeps full schedules; the 2-trip cap only applies when it's off.
        XCTAssertEqual(manager.freeTripLimit,
                       EntitlementManager.freeTierIncludesFullSchedules ? nil : EntitlementManager.freeTripPreviewLimit)
        XCTAssertFalse(EntitlementManager().isGracePeriodActive,
                       "Restarting must not restore an intentionally ended preview")
    }
}
