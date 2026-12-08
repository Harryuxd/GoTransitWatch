//
//  EntitlementManager.swift
//  GO transit watch
//
//  GO transit watch Pro: StoreKit subscription (yearly starts with Apple's free trial) or lifetime purchase.
//  Riders who installed before the trial build keep their app-managed 30-day free preview,
//  which a grant in gotransitwatch.ca/app-config.json can extend remotely (`FreePreviewRemoteConfig`).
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
        /// Only riders who installed before the free-trial build get it (`isFreePreviewEligible`).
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
    /// The yearly plan's App Store free trial, when this Apple Account can still use it.
    @Published private(set) var yearlyFreeTrialPeriod: Product.SubscriptionPeriod?
    /// A remote preview grant the rider hasn't seen yet; drives the gift bottom sheet.
    @Published private(set) var pendingPreviewGift: FreePreviewGift? = EntitlementManager.storedPendingPreviewGift()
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
        /// Decided once, on the first launch of the free-trial build: true only for riders
        /// who already had a stored install date (i.e. installed an earlier version).
        static let freePreviewEligible = "monetization.freePreviewEligible"
        /// Preview end set by remote grants (each adds days on top of what was left).
        static let freePreviewBonusEnd = "monetization.freePreviewBonusEnd"
        static let appliedPreviewGrants = "monetization.appliedPreviewGrants"
        /// The gift sheet waits here until the rider dismisses it, even across launches.
        static let pendingPreviewGift = "monetization.pendingPreviewGift"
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
        Self.decideFreePreviewEligibilityIfNeeded()
        recordFirstLaunchIfNeeded()
    }

    /// Must run before `recordFirstLaunchIfNeeded`: an install date already on disk means the
    /// rider started on a build that promised the 30-day preview, so they keep it. New installs
    /// get the yearly plan's App Store free trial instead.
    private static func decideFreePreviewEligibilityIfNeeded() {
        let store = SharedDefaults.userDefaults()
        guard store.object(forKey: Keys.freePreviewEligible) == nil else { return }
        store.set(store.object(forKey: Keys.firstLaunchDate) != nil, forKey: Keys.freePreviewEligible)
    }

    var isFreePreviewEligible: Bool {
        SharedDefaults.userDefaults().bool(forKey: Keys.freePreviewEligible)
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
            await FreePreviewRemoteConfig.refresh()
            await self.applyPreviewGrantIfNeeded()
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
        Self.freePreviewEndDate(firstLaunch: firstLaunchDate,
                                bonusEnd: SharedDefaults.userDefaults().object(forKey: Keys.freePreviewBonusEnd) as? Date)
    }

    var isGracePeriodActive: Bool {
        Self.isFreePreviewActive(
            eligible: isFreePreviewEligible,
            endedByRider: SharedDefaults.userDefaults().object(forKey: Keys.freePreviewEndedAt) != nil,
            endDate: gracePeriodEndDate
        )
    }

    /// 30 days from first download, or the end set by remote grants when that's later.
    static func freePreviewEndDate(firstLaunch: Date, bonusEnd: Date?) -> Date {
        let standard = firstLaunch.addingTimeInterval(MonetizationConfig.gracePeriod)
        guard let bonusEnd else { return standard }
        return max(standard, bonusEnd)
    }

    static func isFreePreviewActive(eligible: Bool, endedByRider: Bool, endDate: Date, now: Date = Date()) -> Bool {
        eligible && !endedByRider && now < endDate
    }

    /// A grant adds its days to whatever is left: 20 days left + 30 → 50; ended → 30 from now.
    static func previewEndAfterGrant(currentEnd: Date, previewActive: Bool, days: Int, now: Date = Date()) -> Date {
        let base = previewActive ? max(currentEnd, now) : now
        return base.addingTimeInterval(TimeInterval(days) * 86_400)
    }

    /// Re-reads the remote config (throttled) when the app comes forward.
    func refreshRemoteFreePreviewIfNeeded() async {
        guard isFreePreviewEligible else { return }
        await FreePreviewRemoteConfig.refresh(minimumInterval: FreePreviewRemoteConfig.foregroundRefreshInterval)
        await applyPreviewGrantIfNeeded()
    }

    /// Applies the cached remote grant once per install. Riders on a paid plan or lifetime
    /// don't need it (it's recorded so it can't surface later); everyone else from an earlier
    /// install gets the days, including riders whose preview ran out or who ended it.
    func applyPreviewGrantIfNeeded(now: Date = Date()) async {
        guard isFreePreviewEligible, let grant = FreePreviewRemoteConfig.cachedGrant else { return }
        let store = SharedDefaults.userDefaults()
        var applied = store.stringArray(forKey: Keys.appliedPreviewGrants) ?? []
        guard !applied.contains(grant.id) else { return }
        if !hasResolvedEntitlements { await refreshEntitlements() }
        applied.append(grant.id)
        store.set(applied, forKey: Keys.appliedPreviewGrants)
        guard subscriptionState != .subscribed, subscriptionState != .lifetime else { return }

        let newEnd = Self.previewEndAfterGrant(currentEnd: gracePeriodEndDate,
                                               previewActive: isGracePeriodActive,
                                               days: grant.days, now: now)
        store.set(newEnd, forKey: Keys.freePreviewBonusEnd)
        store.removeObject(forKey: Keys.freePreviewEndedAt)
        let gift = FreePreviewGift(id: grant.id, days: grant.days, endsAt: newEnd)
        if let data = try? JSONEncoder().encode(gift) { store.set(data, forKey: Keys.pendingPreviewGift) }
        pendingPreviewGift = gift
        AppAnalytics.logEvent(.freePreviewGrantApplied(grantID: grant.id, days: grant.days))
        await refreshEntitlements()
        // The grant can land after the launch paywall opened; the gift sheet replaces it.
        if presentedPaywallSource == .launch || presentedPaywallSource == .homeUpsell {
            presentedPaywallSource = nil
        }
    }

    #if DEBUG
    func debugShowPreviewGift(days: Int, endsAt: Date) {
        pendingPreviewGift = FreePreviewGift(id: "debug-preview-gift", days: days, endsAt: endsAt)
    }
    #endif

    func acknowledgePreviewGift() {
        SharedDefaults.userDefaults().removeObject(forKey: Keys.pendingPreviewGift)
        pendingPreviewGift = nil
    }

    private static func storedPendingPreviewGift() -> FreePreviewGift? {
        guard let data = SharedDefaults.userDefaults().data(forKey: Keys.pendingPreviewGift) else { return nil }
        return try? JSONDecoder().decode(FreePreviewGift.self, from: data)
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
            await refreshYearlyFreeTrial()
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

    /// Apple only grants an introductory offer once per subscription group per Apple Account,
    /// so the paywall asks StoreKit rather than assuming every rider gets the trial.
    func refreshYearlyFreeTrial() async {
        guard let subscription = yearlyProduct?.subscription,
              let offer = subscription.introductoryOffer,
              offer.paymentMode == .freeTrial else {
            yearlyFreeTrialPeriod = nil
            return
        }
        let eligible = await subscription.isEligibleForIntroOffer
        yearlyFreeTrialPeriod = eligible ? offer.period : nil
    }

    /// "1 month", "7 days", "1 mois"… in the rider's language.
    static func freeTrialDurationText(_ period: Product.SubscriptionPeriod, locale: Locale = .current) -> String {
        var components = DateComponents()
        switch period.unit {
        case .day: components.day = period.value
        case .week: components.weekOfMonth = period.value
        case .month: components.month = period.value
        case .year: components.year = period.value
        @unknown default: components.day = period.value
        }
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 1
        formatter.allowedUnits = [.day, .weekOfMonth, .month, .year]
        return formatter.string(from: components) ?? ""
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
                await refreshYearlyFreeTrial()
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

struct FreePreviewGift: Codable, Equatable, Identifiable {
    let id: String
    let days: Int
    let endsAt: Date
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
