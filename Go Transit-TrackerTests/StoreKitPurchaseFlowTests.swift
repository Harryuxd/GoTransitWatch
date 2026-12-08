import XCTest
import StoreKit
import StoreKitTest
@testable import Go_Transit_Tracker

@MainActor
final class StoreKitPurchaseFlowTests: XCTestCase {
    private var session: SKTestSession!
    private let savedKeys = ["monetization.firstLaunchDate", "monetization.freePreviewEndedAt",
                             "monetization.debug.forceFreeTier", "monetization.debug.grantPro",
                             "monetization.freePreviewEligible"]
    private var savedValues: [String: Any] = [:]

    override func setUpWithError() throws {
        session = try SKTestSession(configurationFileNamed: "GoTransitTracker")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        let store = SharedDefaults.userDefaults()
        for key in savedKeys { savedValues[key] = store.object(forKey: key) }
        store.set(Date(), forKey: "monetization.freePreviewEndedAt")
        store.set(false, forKey: "monetization.debug.forceFreeTier")
        store.set(false, forKey: "monetization.debug.grantPro")
    }

    override func tearDownWithError() throws {
        session.clearTransactions()
        session = nil
        let store = SharedDefaults.userDefaults()
        for key in savedKeys {
            if let value = savedValues[key] { store.set(value, forKey: key) }
            else { store.removeObject(forKey: key) }
        }
        savedValues = [:]
    }

    func testAllConfiguredPlansLoadFromStoreKit() async {
        let manager = EntitlementManager()
        await manager.loadProducts()
        XCTAssertNotNil(manager.monthlyProduct)
        XCTAssertNotNil(manager.yearlyProduct)
        XCTAssertNotNil(manager.lifetimeProduct)
        XCTAssertEqual(manager.yearlyProduct?.price, Decimal(string: "19.99"))
        XCTAssertNil(manager.productLoadMessage)
        XCTAssertFalse(manager.isLoadingProducts)
    }

    func testMonthlyContinueCompletesVerifiedPurchase() async throws {
        let manager = EntitlementManager()
        await manager.loadProducts()
        let product = try XCTUnwrap(manager.monthlyProduct)
        switch await manager.purchaseMonthlyPro() {
        case .success: break
        case .failure(let error): XCTFail(error.localizedDescription)
        }
        let verified = await Transaction.currentEntitlement(for: product.id)
        guard case .verified(let transaction) = verified else { return XCTFail("No verified monthly entitlement") }
        XCTAssertEqual(transaction.productID, product.id)
        XCTAssertTrue(manager.isProActive, "A verified purchase must unlock Pro after the preview has ended")
    }

    func testYearlyContinueCompletesVerifiedPurchase() async throws {
        let manager = EntitlementManager()
        await manager.loadProducts()
        let product = try XCTUnwrap(manager.yearlyProduct)
        switch await manager.purchaseYearlyPro() {
        case .success: break
        case .failure(let error): XCTFail(error.localizedDescription)
        }
        guard case .verified = await Transaction.currentEntitlement(for: product.id) else {
            return XCTFail("No verified yearly entitlement")
        }
        XCTAssertTrue(manager.isProActive)
    }

    func testLifetimeContinueCompletesVerifiedPurchase() async throws {
        let manager = EntitlementManager()
        await manager.loadProducts()
        let product = try XCTUnwrap(manager.lifetimeProduct)
        switch await manager.purchaseLifetimePro() {
        case .success: break
        case .failure(let error): XCTFail(error.localizedDescription)
        }
        guard case .verified = await Transaction.currentEntitlement(for: product.id) else {
            return XCTFail("No verified lifetime entitlement")
        }
        XCTAssertTrue(manager.isProActive)
        XCTAssertTrue(manager.hasLifetimePurchase)
    }

    func testVerifiedPurchaseIsRecoveredByNewManagerAfterRelaunch() async {
        let original = EntitlementManager()
        await original.loadProducts()
        switch await original.purchaseLifetimePro() {
        case .success: break
        case .failure(let error): return XCTFail(error.localizedDescription)
        }
        let relaunched = EntitlementManager()
        await relaunched.refreshEntitlements()
        XCTAssertTrue(relaunched.isProActive)
        XCTAssertTrue(relaunched.hasLifetimePurchase)
        XCTAssertFalse(relaunched.isInGracePeriod)
    }

    func testEmptyStoreResponseHasRetryableCustomerMessage() async {
        let manager = EntitlementManager(productLoader: { _ in [] })
        await manager.loadProducts()
        XCTAssertTrue(manager.hasLoadedProducts)
        XCTAssertFalse(manager.isLoadingProducts)
        XCTAssertNotNil(manager.productLoadMessage)
        XCTAssertFalse(manager.productLoadMessage?.contains("configured") ?? true)
    }

    func testConnectionFailureFinishesLoadingAndAllowsRetry() async {
        let manager = EntitlementManager(productLoader: { _ in throw URLError(.notConnectedToInternet) })
        await manager.loadProducts()
        XCTAssertFalse(manager.isLoadingProducts)
        XCTAssertTrue(manager.hasLoadedProducts)
        XCTAssertTrue(manager.productLoadMessage?.contains("connection") ?? false)
    }
}
