import Foundation
import Combine
import StoreKit
import WidgetKit

@MainActor
final class EntitlementManager: ObservableObject {
    static let shared = EntitlementManager()

    enum MonetizationConfig {
        static let monthlyProductID = "go_transit_rider_pro_monthly"
        static let lifetimeProductID = "go_transit_rider_pro_lifetime"
        // Keep legacy IDs as a fallback so older App Store Connect setups still resolve.
        static let monthlyFallbackProductID = "go_rider_pro_monthly"
        static let lifetimeFallbackProductID = "go_rider_pro_lifetime"
        static let weeklyUpsellInterval: TimeInterval = 7 * 24 * 60 * 60

        static var monthlyProductIDs: [String] {
            [monthlyProductID, monthlyFallbackProductID]
        }

        static var lifetimeProductIDs: [String] {
            [lifetimeProductID, lifetimeFallbackProductID]
        }

        static var allProductIDs: [String] {
            monthlyProductIDs + lifetimeProductIDs
        }
    }

    @Published private(set) var subscriptionState: SubscriptionState = .free
    @Published private(set) var trialState: TrialState = .inactive
    @Published private(set) var isProActive = false
    @Published private(set) var hasLifetimePurchase = false
    @Published private(set) var availableProducts: [Product] = []
    @Published private(set) var isPurchasing = false
    @Published private(set) var storeKitDebugMessage: String = "StoreKit debug: not loaded yet"
    @Published var presentedPaywallSource: PurchaseSource?

    private let defaults: UserDefaults
    private var updatesTask: Task<Void, Never>?
    private var hasPresentedPaywallThisSession = false
    private var hasDismissedUpsellThisSession = false

    private enum Keys {
        static let hasSeenEntitlement = "monetization.hasSeenEntitlement"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    deinit {
        updatesTask?.cancel()
    }

    func configure() {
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

    func loadProducts() async {
        do {
            let fetchedProducts = try await Product.products(for: MonetizationConfig.allProductIDs)
            let orderedIDs = MonetizationConfig.allProductIDs
            availableProducts = fetchedProducts.sorted { lhs, rhs in
                let lhsIndex = orderedIDs.firstIndex(of: lhs.id) ?? .max
                let rhsIndex = orderedIDs.firstIndex(of: rhs.id) ?? .max
                return lhsIndex < rhsIndex
            }
            let fetchedIDs = availableProducts.map(\.id)
            storeKitDebugMessage = makeStoreKitDebugMessage(fetchedIDs: fetchedIDs, errorDescription: nil)
        } catch {
            availableProducts = []
            storeKitDebugMessage = makeStoreKitDebugMessage(fetchedIDs: [], errorDescription: error.localizedDescription)
        }
    }

    private func makeStoreKitDebugMessage(fetchedIDs: [String], errorDescription: String?) -> String {
        let expected = MonetizationConfig.allProductIDs.joined(separator: ", ")
        let fetched = fetchedIDs.isEmpty ? "none" : fetchedIDs.joined(separator: ", ")
        let receiptName = Bundle.main.appStoreReceiptURL?.lastPathComponent ?? "none"
        let receiptPath = Bundle.main.appStoreReceiptURL?.path ?? "none"
        let bundleID = Bundle.main.bundleIdentifier ?? "unknown"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
        let storeKitConfigPath = ProcessInfo.processInfo.environment["STOREKIT_CONFIG_PATH"] ?? "unset"
#if targetEnvironment(simulator)
        let runtime = "simulator"
#else
        let runtime = "device"
#endif

        var lines: [String] = [
            "StoreKit debug:",
            "expected=[\(expected)]",
            "fetched=[\(fetched)]",
            "bundle=[\(bundleID)] version=[\(version)] build=[\(build)] runtime=[\(runtime)]",
            "receiptName=[\(receiptName)]",
            "receiptPath=[\(receiptPath)]",
            "storeKitConfigPath=[\(storeKitConfigPath)]"
        ]

        if let errorDescription {
            lines.append("error=[\(errorDescription)]")
        }

        return lines.joined(separator: "\n")
    }

    var monthlyProduct: Product? {
        availableProducts.first(where: { MonetizationConfig.monthlyProductIDs.contains($0.id) })
    }

    var lifetimeProduct: Product? {
        availableProducts.first(where: { MonetizationConfig.lifetimeProductIDs.contains($0.id) })
    }

    var monthlyPurchaseButtonTitle: String {
        if let product = monthlyProduct {
            return "Start 1-month free trial, then \(product.displayPrice)/month"
        }
        return "Start 1-month free trial"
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
        subscriptionState == .trial || subscriptionState == .subscribed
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
        var hasActiveSubscription = false
        var hasLifetimeEntitlement = false
        var detectedTrial = false

        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard transaction.revocationDate == nil else { continue }

            if MonetizationConfig.monthlyProductIDs.contains(transaction.productID) {
                if let expirationDate = transaction.expirationDate, expirationDate > Date() {
                    hasActiveSubscription = true
                    if #available(iOS 17.2, *) {
                        detectedTrial = transaction.offer?.type == .introductory
                    }
                }
            } else if MonetizationConfig.lifetimeProductIDs.contains(transaction.productID) {
                hasLifetimeEntitlement = true
            }
        }

        if hasActiveSubscription || hasLifetimeEntitlement {
            defaults.set(true, forKey: Keys.hasSeenEntitlement)
        }

        hasLifetimePurchase = hasLifetimeEntitlement
        isProActive = hasActiveSubscription || hasLifetimeEntitlement

        if hasLifetimeEntitlement {
            subscriptionState = .lifetime
            trialState = .inactive
        } else if hasActiveSubscription {
            subscriptionState = detectedTrial ? .trial : .subscribed
            trialState = detectedTrial ? .active : .inactive
        } else {
            subscriptionState = defaults.bool(forKey: Keys.hasSeenEntitlement) ? .expired : .free
            trialState = subscriptionState == .expired ? .expired : .inactive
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
            return "GO Rider Pro is not configured for this build yet. Add the subscription in App Store Connect or attach a StoreKit configuration for local testing."
        case .lifetimeProductUnavailable:
            return "GO Rider Pro Lifetime is not configured for this build yet. Add the non-consumable in App Store Connect or attach a StoreKit configuration for local testing."
        case .cancelled:
            return "Purchase cancelled."
        case .pending:
            return "Purchase pending approval."
        case .unknown:
            return "Purchase could not be completed."
        }
    }
}
