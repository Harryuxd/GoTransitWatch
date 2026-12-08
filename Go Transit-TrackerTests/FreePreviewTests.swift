import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class FreePreviewTests: XCTestCase {
    private let previewKeys = [
        "monetization.firstLaunchDate", "monetization.freePreviewEndedAt",
        "monetization.debug.forceFreeTier", "monetization.debug.grantPro",
        "promo.activeCode.v1", "promo.activatedAt.v1", "promo.expiresAt.v2",
        "monetization.freePreviewEligible",
        "monetization.remoteFreePreviewGrant", "monetization.remoteFreePreviewFetchedAt",
        "monetization.freePreviewBonusEnd", "monetization.appliedPreviewGrants",
        "monetization.pendingPreviewGift",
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
        store.set(true, forKey: "monetization.freePreviewEligible")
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

    // MARK: - Free trial build: preview only for earlier installs

    func testNewInstallGetsNoFreePreview() async {
        let store = SharedDefaults.userDefaults()
        store.removeObject(forKey: "monetization.firstLaunchDate")
        store.removeObject(forKey: "monetization.freePreviewEligible")
        let manager = EntitlementManager()
        XCTAssertFalse(manager.isFreePreviewEligible)
        XCTAssertFalse(manager.isGracePeriodActive)
        await manager.refreshEntitlements()
        XCTAssertFalse(manager.isProActive)
        manager.presentLaunchPaywallIfNeeded()
        XCTAssertEqual(manager.presentedPaywallSource, .launch, "New riders see the trial paywall")
    }

    func testEarlierInstallKeepsItsPreviewAfterUpdating() {
        let store = SharedDefaults.userDefaults()
        store.removeObject(forKey: "monetization.freePreviewEligible")
        store.set(Date().addingTimeInterval(-10 * 86_400), forKey: "monetization.firstLaunchDate")
        let manager = EntitlementManager()
        XCTAssertTrue(manager.isFreePreviewEligible)
        XCTAssertTrue(manager.isGracePeriodActive)
        XCTAssertEqual(manager.graceDaysRemaining, 20)
    }

    func testEligibilityIsDecidedOnce() {
        let store = SharedDefaults.userDefaults()
        store.removeObject(forKey: "monetization.firstLaunchDate")
        store.removeObject(forKey: "monetization.freePreviewEligible")
        _ = EntitlementManager()   // first launch of a new install records its install date
        XCTAssertFalse(EntitlementManager().isFreePreviewEligible,
                       "A new install's own install date must not make it eligible on the next launch")
    }

    // MARK: - Remote preview grant (+N days on top of what's left)

    private let grant = FreePreviewRemoteConfig.Grant(id: "test-extra-30", days: 30)

    func testGrantAddsDaysOnTopOfWhatIsLeft() async {
        SharedDefaults.userDefaults().set(Date().addingTimeInterval(-10 * 86_400),
                                         forKey: "monetization.firstLaunchDate")   // 20 days left
        FreePreviewRemoteConfig.setCachedGrant(grant)
        let manager = EntitlementManager()
        await manager.applyPreviewGrantIfNeeded()
        XCTAssertEqual(manager.graceDaysRemaining, 50)
        XCTAssertEqual(manager.pendingPreviewGift?.id, grant.id)
        XCTAssertEqual(manager.pendingPreviewGift?.days, 30)
        XCTAssertTrue(manager.isProActive)
    }

    func testGrantGivesExpiredRidersThirtyDaysFromNow() async {
        SharedDefaults.userDefaults().set(Date().addingTimeInterval(-45 * 86_400),
                                         forKey: "monetization.firstLaunchDate")
        FreePreviewRemoteConfig.setCachedGrant(grant)
        let manager = EntitlementManager()
        XCTAssertFalse(manager.isGracePeriodActive)
        await manager.applyPreviewGrantIfNeeded()
        XCTAssertTrue(manager.isGracePeriodActive)
        XCTAssertEqual(manager.graceDaysRemaining, 30)
    }

    func testGrantReopensPreviewTheRiderEnded() async {
        let manager = EntitlementManager()
        await manager.endFreePreview()
        XCTAssertFalse(manager.isProActive)
        FreePreviewRemoteConfig.setCachedGrant(grant)
        await manager.applyPreviewGrantIfNeeded()
        XCTAssertTrue(manager.isGracePeriodActive)
        XCTAssertEqual(manager.graceDaysRemaining, 30)
    }

    func testGrantAppliesOnlyOnceAndSheetClearsWhenSeen() async {
        FreePreviewRemoteConfig.setCachedGrant(grant)
        let manager = EntitlementManager()
        await manager.applyPreviewGrantIfNeeded()
        XCTAssertEqual(manager.graceDaysRemaining, 60)
        XCTAssertNotNil(EntitlementManager().pendingPreviewGift, "Gift survives a relaunch until seen")
        manager.acknowledgePreviewGift()
        await manager.applyPreviewGrantIfNeeded()
        XCTAssertEqual(manager.graceDaysRemaining, 60, "Same grant id never stacks")
        XCTAssertNil(manager.pendingPreviewGift)
        XCTAssertNil(EntitlementManager().pendingPreviewGift)
    }

    func testGrantNeverReachesNewInstalls() async {
        let store = SharedDefaults.userDefaults()
        store.removeObject(forKey: "monetization.firstLaunchDate")
        store.removeObject(forKey: "monetization.freePreviewEligible")
        FreePreviewRemoteConfig.setCachedGrant(grant)
        let manager = EntitlementManager()
        await manager.applyPreviewGrantIfNeeded()
        XCTAssertFalse(manager.isGracePeriodActive)
        XCTAssertNil(manager.pendingPreviewGift)
    }

    func testPreviewEndAfterGrantMath() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        XCTAssertEqual(EntitlementManager.previewEndAfterGrant(currentEnd: now + 20 * day, previewActive: true, days: 30, now: now),
                       now + 50 * day)
        XCTAssertEqual(EntitlementManager.previewEndAfterGrant(currentEnd: now - 5 * day, previewActive: false, days: 30, now: now),
                       now + 30 * day)
        XCTAssertEqual(EntitlementManager.previewEndAfterGrant(currentEnd: now + 20 * day, previewActive: false, days: 30, now: now),
                       now + 30 * day, "An ended preview restarts from today")
        XCTAssertEqual(EntitlementManager.freePreviewEndDate(firstLaunch: now, bonusEnd: now + day), now + 30 * day,
                       "A bonus never shortens the standard preview")
    }

    func testRemoteConfigParsing() throws {
        let valid = Data(#"{"freePreviewGrant":{"id":"2026-12-extra-30","days":30}}"#.utf8)
        XCTAssertEqual(try XCTUnwrap(FreePreviewRemoteConfig.parse(valid)),
                       FreePreviewRemoteConfig.Grant(id: "2026-12-extra-30", days: 30))
        XCTAssertNil(try XCTUnwrap(FreePreviewRemoteConfig.parse(Data(#"{"freePreviewGrant":null}"#.utf8))))
        XCTAssertNil(try XCTUnwrap(FreePreviewRemoteConfig.parse(Data("{}".utf8))))
        XCTAssertNil(try XCTUnwrap(FreePreviewRemoteConfig.parse(Data(#"{"freePreviewGrant":{"id":"x","days":3000}}"#.utf8))),
                     "Typos past 90 days are ignored")
        XCTAssertNil(try XCTUnwrap(FreePreviewRemoteConfig.parse(Data(#"{"freePreviewGrant":{"id":" ","days":30}}"#.utf8))))
        XCTAssertNil(FreePreviewRemoteConfig.parse(Data("not json".utf8)), "Malformed files keep the cached value")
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
