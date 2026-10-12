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
    @Published private(set) var hasLifetimePurchase = false
    @Published private(set) var isInGracePeriod = false
    @Published private(set) var gracePeriodEndsAt: Date?
    @Published private(set) var isPromoActive = false
    @Published private(set) var promoExpiresAt: Date?
    @Published private(set) var availableProducts: [Product] = []
    @Published private(set) var isPurchasing = false
    #if DEBUG
    @Published private(set) var storeKitDebugMessage: String = "StoreKit debug: not loaded yet"
    #endif
    @Published var presentedPaywallSource: PurchaseSource?

    private let defaults: UserDefaults
    private var updatesTask: Task<Void, Never>?
    private var hasPresentedPaywallThisSession = false
    private var hasDismissedUpsellThisSession = false

    private enum Keys {
        static let hasSeenEntitlement = "monetization.hasSeenEntitlement"
        static let firstLaunchDate = "monetization.firstLaunchDate"
        #if DEBUG
        static let debugForceFreeTier = "monetization.debug.forceFreeTier"
        static let debugGrantPro = "monetization.debug.grantPro"
        #endif
    }

    /// Number of real departures a non-Pro rider sees before the "Subscribe to Pro"
    /// overlay. Pro, grace-period, promo, and TestFlight users get `nil` (unlimited).
    static let freeTripPreviewLimit = 2

    /// Cap applied to schedule/departure loads. `nil` means the full board.
    var freeTripLimit: Int? {
        isProActive ? nil : Self.freeTripPreviewLimit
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

    /// Default **on** for fresh installs so TestFlight/dev builds don't spam the paywall
    /// before someone finds Settings → Developer. Explicitly turning it off is persisted.
    private static func initialDebugGrantProValue() -> Bool {
        let defaults = SharedDefaults.userDefaults()
        if defaults.object(forKey: Keys.debugGrantPro) == nil {
            defaults.set(true, forKey: Keys.debugGrantPro)
            return true
        }
        return defaults.bool(forKey: Keys.debugGrantPro)
    }
    #endif

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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
            await self.loadProducts()
            await self.refreshEntitlements()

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

    var firstLaunchDate: Date {
        SharedDefaults.userDefaults().object(forKey: Keys.firstLaunchDate) as? Date ?? Date()
    }

    var gracePeriodEndDate: Date {
        firstLaunchDate.addingTimeInterval(MonetizationConfig.gracePeriod)
    }

    var isGracePeriodActive: Bool {
        Date() < gracePeriodEndDate
    }

    var graceDaysRemaining: Int {
        guard isGracePeriodActive else { return 0 }
        let seconds = gracePeriodEndDate.timeIntervalSince(Date())
        return max(1, Int(ceil(seconds / 86_400)))
    }

    func loadProducts() async {
        do {
            let fetchedProducts = try await Product.products(for: MonetizationConfig.allProductIDs)
            let orderedIDs = MonetizationConfig.allProductIDs
            availableProducts = fetchedProducts.sorted { lhs, rhs in
                let lhsIndex = orderedIDs.firstIndex(of: lhs.id) ?? .max
                let rhsIndex = orderedIDs.firstIndex(of: rhs.id) ?? .max
                return lhsIndex < rhsIndex
            }
            #if DEBUG
            let fetchedIDs = availableProducts.map(\.id)
            storeKitDebugMessage = makeStoreKitDebugMessage(fetchedIDs: fetchedIDs, errorDescription: nil)
            #endif
        } catch {
            availableProducts = []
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
        if let product = monthlyProduct { return "Subscribe for \(product.displayPrice)/month" }
        return "Subscribe monthly"
    }

    var yearlyPurchaseButtonTitle: String {
        if let product = yearlyProduct { return "Subscribe for \(product.displayPrice)/year" }
        return "Subscribe yearly"
    }

    var lifetimePurchaseButtonTitle: String {
        if let product = lifetimeProduct {
            return "Unlock lifetime for \(product.displayPrice)"
        }
        return "Unlock lifetime"
    }

    var manageSubscriptionsURL: URL? {
        URL(string: "https://apps.apple.com/account/subscriptions")
    }

    var shouldShowManageSubscription: Bool {
        subscriptionState == .subscribed && !isInGracePeriod
    }

    /// TestFlight builds report the StoreKit `.sandbox` environment via
    /// `AppTransaction`; production App Store builds report `.production`; Xcode /
    /// simulator builds report `.xcode`. Used to auto-unlock Pro for beta testers
    /// (and App Review) without affecting the paid experience for real users once
    /// the same binary ships to the App Store.
    static var isTestFlightBuild: Bool {
        get async {
            #if DEBUG
            return false
            #else
            do {
                let result = try await AppTransaction.shared
                guard case .verified(let appTransaction) = result else { return false }
                return appTransaction.environment == .sandbox
            } catch {
                return false
            }
            #endif
        }
    }

    func hasAccess(to feature: EntitledFeature) -> Bool {
        isProActive && snapshot.unlockedFeatures.contains(feature)
    }

    func presentPaywall(source: PurchaseSource, bypassSessionLimit: Bool = false) {
        guard !isProActive else { return }
        guard !isPurchasing else { return }
        guard presentedPaywallSource == nil else { return }
        if !bypassSessionLimit {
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
    /// `presentPaywall`: never shown to Pro, grace-period, or TestFlight users.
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

        PromoCodeManager.shared.refreshState()
        let promoActive = PromoCodeManager.shared.isPromoActive
        isPromoActive = promoActive
        promoExpiresAt = PromoCodeManager.shared.promoExpiresAt

        let graceActive = isGracePeriodActive && !hasActiveSubscription && !hasLifetimeEntitlement && !promoActive
        isInGracePeriod = graceActive
        gracePeriodEndsAt = graceActive ? gracePeriodEndDate : nil

        if hasActiveSubscription || hasLifetimeEntitlement || promoActive {
            defaults.set(true, forKey: Keys.hasSeenEntitlement)
        }

        hasLifetimePurchase = hasLifetimeEntitlement
        isProActive = hasActiveSubscription || hasLifetimeEntitlement || graceActive || promoActive

        if hasLifetimeEntitlement {
            subscriptionState = .lifetime
            trialState = .inactive
        } else if hasActiveSubscription {
            subscriptionState = .subscribed
            trialState = .inactive
        } else if promoActive {
            subscriptionState = .trial
            trialState = .active
        } else if graceActive {
            subscriptionState = .trial
            trialState = .active
        } else {
            subscriptionState = defaults.bool(forKey: Keys.hasSeenEntitlement) ? .expired : .free
            trialState = subscriptionState == .expired ? .expired : .inactive
        }

        #if DEBUG
        if debugForceFreeTier {
            isProActive = false
            hasLifetimePurchase = false
            isInGracePeriod = false
            gracePeriodEndsAt = nil
            subscriptionState = defaults.bool(forKey: Keys.hasSeenEntitlement) ? .expired : .free
            trialState = .inactive
        } else if debugGrantPro {
            isProActive = true
            subscriptionState = .subscribed
            trialState = .inactive
        }
        #endif

        // TestFlight beta: unlock the full Pro experience for all testers (and App
        // Review) so they can exercise every feature without fiddling with sandbox
        // purchases — and no paywalls interrupt testing. Safe for production: once
        // this binary is released on the App Store its receipt is `receipt`, not
        // `sandboxReceipt`, so real users still have to subscribe.
        if await Self.isTestFlightBuild {
            isProActive = true
            hasLifetimePurchase = false
            isInGracePeriod = false
            gracePeriodEndsAt = nil
            subscriptionState = .subscribed
            trialState = .inactive
        }

        SharedDefaults.saveWidgetEntitlementSnapshot(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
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

enum StoreKitPurchaseError: LocalizedError {
    case productUnavailable
    case lifetimeProductUnavailable
    case cancelled
    case pending
    case unknown

    var errorDescription: String? {
        switch self {
        case .productUnavailable:
            return "GO transit watch Pro subscription is not configured for this build yet. Add the subscription in App Store Connect or attach a StoreKit configuration for local testing."
        case .lifetimeProductUnavailable:
            return "GO transit watch Pro Lifetime is not configured for this build yet. Add the non-consumable in App Store Connect or attach a StoreKit configuration for local testing."
        case .cancelled:
            return "Purchase cancelled."
        case .pending:
            return "Purchase pending approval."
        case .unknown:
            return "Purchase could not be completed."
        }
    }
}
