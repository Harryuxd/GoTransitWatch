//
//  EntitlementManager.swift
//  GO transit watch
//
//  GO transit watch Pro: one-month introductory access, then StoreKit subscription or lifetime purchase.
//

import Foundation
import Combine
import StoreKit
import WidgetKit

@MainActor
final class EntitlementManager: ObservableObject {
    static let shared = EntitlementManager()

    enum MonetizationConfig {
        static let monthlyProductID = "go_transit_rider_pro_monthly"
        static let yearlyProductID = "go_train_watch_pro_yearly"
        static let lifetimeProductID = "go_train_watch_pro_lifetime"
        // Legacy ASC / StoreKit IDs kept so older builds and migrations still resolve.
        static let monthlyFallbackProductIDs = ["go_rider_pro_monthly"]
        static let yearlyFallbackProductIDs = ["go_transit_rider_pro_yearly", "go_train_watch_pro_yearly"]
        static let lifetimeFallbackProductIDs = [
            "go_transit_rider_pro_lifetime",
            "go_rider_pro_lifetime",
        ]
        static let weeklyUpsellInterval: TimeInterval = 7 * 24 * 60 * 60
        /// First calendar month after install — full Pro with no StoreKit trial signup.
        static let gracePeriod: TimeInterval = 30 * 24 * 60 * 60

        static var monthlyProductIDs: [String] {
            [monthlyProductID] + monthlyFallbackProductIDs
        }

        static var yearlyProductIDs: [String] {
            [yearlyProductID] + yearlyFallbackProductIDs
        }

        static var lifetimeProductIDs: [String] {
            [lifetimeProductID] + lifetimeFallbackProductIDs
        }

        static var allProductIDs: [String] {
            monthlyProductIDs + yearlyProductIDs + lifetimeProductIDs
        }
    }

    @Published private(set) var subscriptionState: SubscriptionState = .free
    @Published private(set) var trialState: TrialState = .inactive
    @Published private(set) var isProActive = false
    /// False until the first StoreKit entitlement check finishes; launch work that
    /// depends on Pro (the Routes board size) waits for it.
    @Published private(set) var hasResolvedEntitlements = false
    @Published private(set) var hasLifetimePurchase = false
    @Published private(set) var isInGracePeriod = false
    @Published private(set) var gracePeriodEndsAt: Date?
    @Published private(set) var availableProducts: [Product] = []
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var hasLoadedProducts = false
    @Published private(set) var productLoadMessage: String?
    @Published private(set) var isPurchasing = false
    #if DEBUG
    @Published private(set) var storeKitDebugMessage: String = "StoreKit debug: not loaded yet"
    #endif
    @Published var presentedPaywallSource: PurchaseSource?

    private let defaults: UserDefaults
    private var updatesTask: Task<Void, Never>?
    private var productsTask: Task<Void, Never>?
    private let productLoader: @Sendable ([String]) async throws -> [Product]
    private var hasPresentedPaywallThisSession = false
    private var hasDismissedUpsellThisSession = false

    private enum Keys {
        static let hasSeenEntitlement = "monetization.hasSeenEntitlement"
        static let firstLaunchDate = "monetization.firstLaunchDate"
        static let freePreviewEndedAt = "monetization.freePreviewEndedAt"
        #if DEBUG
        static let debugForceFreeTier = "monetization.debug.forceFreeTier"
        static let debugGrantPro = "monetization.debug.grantPro"
        #endif
    }

    /// Number of real departures a non-Pro rider sees before the "Subscribe to Pro"
    /// overlay. Pro and grace-period users get `nil` (unlimited).
    static let freeTripPreviewLimit = 2

    /// Ad-supported trial: free riders get full-day schedules while native ads
    /// run. Set to false to bring back the two-departure preview.
    static let freeTierIncludesFullSchedules = true

    /// Search / trip planner is free for everyone. Set to false to put it back behind Pro.
    static let freeTierIncludesTripPlanner = true

    /// Cap applied to schedule/departure loads. `nil` means the full board.
    var freeTripLimit: Int? {
        #if DEBUG
        // Lets UI tests cover the capped preview without changing the product flag.
        if !isProActive, ProcessInfo.processInfo.arguments.contains("-UITestCappedSchedules") {
            return Self.freeTripPreviewLimit
        }
        #endif
        if isProActive || Self.freeTierIncludesFullSchedules { return nil }
        return Self.freeTripPreviewLimit
    }

    #if DEBUG
    /// Developer override: treat the account as free/expired regardless of any
    /// active subscription, lifetime purchase, or grace period. Lets us preview
    /// the non-Pro experience without deleting the app or clearing StoreKit.
    @Published var debugForceFreeTier: Bool = SharedDefaults.userDefaults().bool(forKey: Keys.debugForceFreeTier) {
        didSet {
            SharedDefaults.userDefaults().set(debugForceFreeTier, forKey: Keys.debugForceFreeTier)
            // Mutually exclusive with the grant override.
            if debugForceFreeTier, debugGrantPro { debugGrantPro = false }
            Task { await refreshEntitlements() }
        }
    }

    /// Developer override: unlock the full Pro experience regardless of any real
    /// entitlement. The reverse of `debugForceFreeTier` — lets us test Pro UI
    /// without an active subscription or grace period.
    @Published var debugGrantPro: Bool = EntitlementManager.initialDebugGrantProValue() {
        didSet {
            SharedDefaults.userDefaults().set(debugGrantPro, forKey: Keys.debugGrantPro)
            if debugGrantPro, debugForceFreeTier { debugForceFreeTier = false }
            Task { await refreshEntitlements() }
        }
    }

    /// Debug purchases should use the same preview and StoreKit gates as Release.
    /// Developers can explicitly enable the override in Settings.
    private static func initialDebugGrantProValue() -> Bool {
        let defaults = SharedDefaults.userDefaults()
        if defaults.object(forKey: Keys.freePreviewEndedAt) != nil {
            defaults.set(false, forKey: Keys.debugGrantPro)
            return false
        }
        if defaults.object(forKey: Keys.debugGrantPro) == nil {
            defaults.set(false, forKey: Keys.debugGrantPro)
            return false
        }
        return defaults.bool(forKey: Keys.debugGrantPro)
    }
    #endif

    init(defaults: UserDefaults = .standard,
         productLoader: @escaping @Sendable ([String]) async throws -> [Product] = { try await Product.products(for: $0) }) {
        self.defaults = defaults
        self.productLoader = productLoader
        #if DEBUG
        _ = Self.initialDebugGrantProValue()
        #endif
        recordFirstLaunchIfNeeded()
    }

    deinit {
        updatesTask?.cancel()
    }

    func configure() {
        recordFirstLaunchIfNeeded()
        guard updatesTask == nil else { return }

        updatesTask = Task { [weak self] in
            guard let self else { return }
            // Entitlements are local and fast; resolve them before network calls so
            // launch never sees a paid rider as free.
            await self.refreshEntitlements()
            await self.anchorFreePreviewToOriginalDownload()
            await self.refreshEntitlements()
            await self.loadProducts()

            for await _ in Transaction.updates {
                await self.refreshEntitlements()
            }
        }
    }

    /// Persists the install anchor used for the automatic first-month Pro access window.
    private func recordFirstLaunchIfNeeded() {
        let store = SharedDefaults.userDefaults()
        guard store.object(forKey: Keys.firstLaunchDate) == nil else { return }
        store.set(Date(), forKey: Keys.firstLaunchDate)
    }

    /// The local anchor is wiped when the app is deleted, which would restart the free
    /// preview on every reinstall. Apple's AppTransaction keeps the Apple Account's first
    /// download date across reinstalls and devices, so the earlier of the two wins.
    private func anchorFreePreviewToOriginalDownload() async {
        guard case .verified(let transaction)? = try? await AppTransaction.shared else { return }
        let store = SharedDefaults.userDefaults()
        let local = store.object(forKey: Keys.firstLaunchDate) as? Date ?? Date()
        if transaction.originalPurchaseDate < local {
            store.set(transaction.originalPurchaseDate, forKey: Keys.firstLaunchDate)
        }
    }

    var firstLaunchDate: Date {
        SharedDefaults.userDefaults().object(forKey: Keys.firstLaunchDate) as? Date ?? Date()
    }

    var gracePeriodEndDate: Date {
        firstLaunchDate.addingTimeInterval(MonetizationConfig.gracePeriod)
    }

    var isGracePeriodActive: Bool {
        SharedDefaults.userDefaults().object(forKey: Keys.freePreviewEndedAt) == nil
            && Date() < gracePeriodEndDate
    }

    /// Available to every rider, including App Review. Ends only the free preview;
    /// verified StoreKit purchases continue to grant access normally.
    func endFreePreview() async {
        SharedDefaults.userDefaults().set(Date(), forKey: Keys.freePreviewEndedAt)
        #if DEBUG
        debugGrantPro = false
        debugForceFreeTier = false
        #endif
        await refreshEntitlements()
    }

    var graceDaysRemaining: Int {
        guard isGracePeriodActive else { return 0 }
        let seconds = gracePeriodEndDate.timeIntervalSince(Date())
        return max(1, Int(ceil(seconds / 86_400)))
    }

    func loadProducts() async {
        if let productsTask { await productsTask.value; return }
        isLoadingProducts = true
        productLoadMessage = nil
        let task = Task { await self.fetchProducts() }
        productsTask = task
        await task.value
        productsTask = nil
    }

    private func fetchProducts() async {
        defer { isLoadingProducts = false; hasLoadedProducts = true }
        do {
            let fetchedProducts = try await productLoader(Array(Set(MonetizationConfig.allProductIDs)))
            let orderedIDs = MonetizationConfig.allProductIDs
            availableProducts = fetchedProducts.sorted { lhs, rhs in
                let lhsIndex = orderedIDs.firstIndex(of: lhs.id) ?? .max
                let rhsIndex = orderedIDs.firstIndex(of: rhs.id) ?? .max
                return lhsIndex < rhsIndex
            }
            if availableProducts.isEmpty {
                productLoadMessage = String(localized: "Purchases are temporarily unavailable. Please try again.")
            }
            #if DEBUG
            let fetchedIDs = availableProducts.map(\.id)
            storeKitDebugMessage = makeStoreKitDebugMessage(fetchedIDs: fetchedIDs, errorDescription: nil)
            #endif
        } catch {
            productLoadMessage = String(localized: "Couldn’t connect to the App Store. Check your connection and try again.")
            #if DEBUG
            storeKitDebugMessage = makeStoreKitDebugMessage(fetchedIDs: [], errorDescription: error.localizedDescription)
            #endif
        }
    }

    #if DEBUG
    private func makeStoreKitDebugMessage(fetchedIDs: [String], errorDescription: String?) -> String {
        let expected = MonetizationConfig.allProductIDs.joined(separator: ", ")
        let fetched = fetchedIDs.isEmpty ? "none" : fetchedIDs.joined(separator: ", ")
        var lines: [String] = [
            "StoreKit debug:",
            "expected=[\(expected)]",
            "fetched=[\(fetched)]",
            "graceEnds=[\(gracePeriodEndDate.formatted())]",
        ]
        if let errorDescription {
            lines.append("error=[\(errorDescription)]")
        }
        return lines.joined(separator: "\n")
    }
    #endif

    var monthlyProduct: Product? {
        availableProducts.first(where: { MonetizationConfig.monthlyProductIDs.contains($0.id) })
    }

    var yearlyProduct: Product? {
        availableProducts.first(where: { MonetizationConfig.yearlyProductIDs.contains($0.id) })
    }

    var lifetimeProduct: Product? {
        availableProducts.first(where: { MonetizationConfig.lifetimeProductIDs.contains($0.id) })
    }

    var monthlyPurchaseButtonTitle: String {
        if let product = monthlyProduct { return String(localized: "Subscribe for \(product.displayPrice)/month") }
        return String(localized: "Subscribe monthly")
    }

    var yearlyPurchaseButtonTitle: String {
        if let product = yearlyProduct { return String(localized: "Subscribe for \(product.displayPrice)/year") }
        return String(localized: "Subscribe yearly")
    }

    var lifetimePurchaseButtonTitle: String {
        if let product = lifetimeProduct {
            return String(localized: "Unlock lifetime for \(product.displayPrice)")
        }
        return String(localized: "Unlock lifetime")
    }

    var manageSubscriptionsURL: URL? {
        URL(string: "https://apps.apple.com/account/subscriptions")
    }

    var shouldShowManageSubscription: Bool {
        subscriptionState == .subscribed && !isInGracePeriod
    }

    func hasAccess(to feature: EntitledFeature) -> Bool {
        if feature == .tripPlanner, Self.freeTierIncludesTripPlanner { return true }
        return isProActive && snapshot.unlockedFeatures.contains(feature)
    }

    func presentPaywall(source: PurchaseSource, bypassSessionLimit: Bool = false) {
        guard !isInGracePeriod else { return }
        guard !isProActive || source == .managePro else { return }
        guard !isPurchasing else { return }
        guard presentedPaywallSource == nil else { return }
        // Only unsolicited launch/home prompts are capped per session. Every
        // explicit locked-feature tap must remain actionable after dismissal.
        if !bypassSessionLimit && (source == .launch || source == .homeUpsell) {
            guard !hasPresentedPaywallThisSession else { return }
        }
        defaults.set(source.rawValue, forKey: SharedDefaults.purchaseSourceKey)
        hasPresentedPaywallThisSession = true
        presentedPaywallSource = source
    }

    func dismissPaywall() {
        presentedPaywallSource = nil
    }

    /// Auto-presents the subscribe sheet once per cold launch for free users.
    /// `hasPresentedPaywallThisSession` (an instance flag on the process-lifetime
    /// singleton) caps this to a single appearance per launch. Guards mirror
    /// `presentPaywall`: never shown to Pro or grace-period users.
    func presentLaunchPaywallIfNeeded() {
        presentPaywall(source: .launch)
    }

    func presentHomeUpsellIfNeeded() {
        guard !isProActive else { return }
        guard !isPurchasing else { return }
        guard !hasDismissedUpsellThisSession else { return }
        guard presentedPaywallSource == nil else { return }
        guard !hasPresentedPaywallThisSession else { return }

        defaults.set(Date(), forKey: SharedDefaults.lastUpsellPresentedAtKey)
        defaults.set(PurchaseSource.homeUpsell.rawValue, forKey: SharedDefaults.purchaseSourceKey)
        hasPresentedPaywallThisSession = true
        presentedPaywallSource = .homeUpsell
    }

    func markUpsellDismissedForSession() {
        hasDismissedUpsellThisSession = true
    }

    func purchaseMonthlyPro() async -> Result<Void, Error> {
        guard let product = monthlyProduct else {
            await loadProducts()
            guard let product = monthlyProduct else {
                return .failure(StoreKitPurchaseError.productUnavailable)
            }
            return await purchase(product: product)
        }
        return await purchase(product: product)
    }

    func purchaseYearlyPro() async -> Result<Void, Error> {
        guard let product = yearlyProduct else {
            await loadProducts()
            guard let product = yearlyProduct else {
                return .failure(StoreKitPurchaseError.productUnavailable)
            }
            return await purchase(product: product)
        }
        return await purchase(product: product)
    }

    func purchaseLifetimePro() async -> Result<Void, Error> {
        guard let product = lifetimeProduct else {
            await loadProducts()
            guard let product = lifetimeProduct else {
                return .failure(StoreKitPurchaseError.lifetimeProductUnavailable)
            }
            return await purchase(product: product)
        }
        return await purchase(product: product)
    }

    func restorePurchases() async -> Result<Void, Error> {
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    func refreshEntitlements() async {
        recordFirstLaunchIfNeeded()

        var hasActiveSubscription = false
        var hasLifetimeEntitlement = false

        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard transaction.revocationDate == nil else { continue }

            if MonetizationConfig.monthlyProductIDs.contains(transaction.productID) || MonetizationConfig.yearlyProductIDs.contains(transaction.productID) {
                if let expirationDate = transaction.expirationDate, expirationDate > Date() {
                    hasActiveSubscription = true
                } else if transaction.expirationDate == nil {
                    hasActiveSubscription = true
                }
            } else if MonetizationConfig.lifetimeProductIDs.contains(transaction.productID) {
                hasLifetimeEntitlement = true
            }
        }

        let graceActive = isGracePeriodActive && !hasActiveSubscription && !hasLifetimeEntitlement
        isInGracePeriod = graceActive
        gracePeriodEndsAt = graceActive ? gracePeriodEndDate : nil

        if hasActiveSubscription || hasLifetimeEntitlement {
            defaults.set(true, forKey: Keys.hasSeenEntitlement)
        }

        hasLifetimePurchase = hasLifetimeEntitlement
        isProActive = hasActiveSubscription || hasLifetimeEntitlement || graceActive

        if hasLifetimeEntitlement {
            subscriptionState = .lifetime
            trialState = .inactive
        } else if hasActiveSubscription {
            subscriptionState = .subscribed
            trialState = .inactive
        } else if graceActive {
            subscriptionState = .trial
            trialState = .active
        } else {
            subscriptionState = defaults.bool(forKey: Keys.hasSeenEntitlement) ? .expired : .free
            trialState = subscriptionState == .expired ? .expired : .inactive
        }

        #if DEBUG
        let isFreeTierUITest = ProcessInfo.processInfo.arguments.contains("-UITesting")
            && ProcessInfo.processInfo.arguments.contains("-UITestFreeTier")
        if debugForceFreeTier || isFreeTierUITest {
            isProActive = false
            hasLifetimePurchase = false
            isInGracePeriod = false
            gracePeriodEndsAt = nil
            subscriptionState = defaults.bool(forKey: Keys.hasSeenEntitlement) ? .expired : .free
            trialState = .inactive
        } else if debugGrantPro,
                  SharedDefaults.userDefaults().object(forKey: Keys.freePreviewEndedAt) == nil {
            isProActive = true
            subscriptionState = .subscribed
            trialState = .inactive
        }
        #endif

        hasResolvedEntitlements = true
        SharedDefaults.saveWidgetEntitlementSnapshot(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Waits for the first entitlement check, giving up after `timeout` so a slow
    /// StoreKit never blocks launch.
    func waitForResolvedEntitlements(timeout: Duration = .seconds(3)) async {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !hasResolvedEntitlements, ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private var snapshot: WidgetEntitlementSnapshot {
        WidgetEntitlementSnapshot(
            isProActive: isProActive,
            subscriptionState: subscriptionState,
            trialState: trialState,
            unlockedFeatures: isProActive ? Set(EntitledFeature.allCases) : [],
            updatedAt: Date()
        )
    }

    private func purchase(product: Product) async -> Result<Void, Error> {
        isPurchasing = true
        defer { isPurchasing = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try verifiedTransaction(from: verification)
                await transaction.finish()
                await refreshEntitlements()
                presentedPaywallSource = nil
                return .success(())
            case .userCancelled:
                return .failure(StoreKitPurchaseError.cancelled)
            case .pending:
                return .failure(StoreKitPurchaseError.pending)
            @unknown default:
                return .failure(StoreKitPurchaseError.unknown)
            }
        } catch {
            return .failure(error)
        }
    }

    private func verifiedTransaction(from result: VerificationResult<Transaction>) throws -> Transaction {
        switch result {
        case .verified(let transaction):
            return transaction
        case .unverified(_, let error):
            throw error
        }
    }
}

enum StoreKitPurchaseError: LocalizedError, Equatable {
    case productUnavailable
    case lifetimeProductUnavailable
    case cancelled
    case pending
    case unknown

    var errorDescription: String? {
        switch self {
        case .productUnavailable:
            return String(localized: "This subscription is temporarily unavailable. Please reload the prices and try again.")
        case .lifetimeProductUnavailable:
            return String(localized: "Lifetime access is temporarily unavailable. Please reload the prices and try again.")
        case .cancelled:
            return String(localized: "Purchase cancelled.")
        case .pending:
            return String(localized: "Purchase pending approval.")
        case .unknown:
            return String(localized: "Purchase could not be completed.")
        }
    }
}
