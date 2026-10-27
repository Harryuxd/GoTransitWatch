//
//  AdsManager.swift
//  Go Transit-Tracker
//
//  Google Mobile Ads (AdMob) native ads for free-tier riders. Pro riders never
//  start the SDK. Each placement keeps its own small pool of `NativeAd`s so
//  scrolling a departure board doesn't refetch; views read the published pools
//  and collapse to nothing until an ad arrives.
//

import Foundation
import Combine
import GoogleMobileAds
import UIKit
import AppTrackingTransparency

/// Where a native ad can appear. Placements are toggled from Settings → Developer
/// while we compare them.
enum AdPlacement: String, CaseIterable, Identifiable {
    case departures
    case tripFooter
    case mapFloating

    var id: String { rawValue }

    var title: String {
        switch self {
        case .departures: return "Departure lists"
        case .tripFooter: return "Trip details footer"
        case .mapFloating: return "Floating on map"
        }
    }

    /// How many ads to keep ready for this placement.
    fileprivate var poolSize: Int {
        self == .departures ? 3 : 1
    }

    /// Reload once the pool is older than this (AdMob native ads expire after an hour).
    fileprivate var maxAge: TimeInterval {
        switch self {
        case .departures: return 30 * 60
        case .tripFooter: return 2 * 60
        case .mapFloating: return 5 * 60
        }
    }
}

enum AdsConfig {
    /// Google's public test native unit — used when the build setting is missing.
    static let testNativeAdUnitID = "ca-app-pub-3940256099942544/3986624511"

    /// The map card's media is too small for video (AdMob wants 120pt), so the
    /// map uses its own image-only Native advanced unit. Without one it falls
    /// back to the shared unit.
    static func nativeAdUnitID(for placement: AdPlacement) -> String {
        #if DEBUG
        // Never serve live ads from debug builds.
        return testNativeAdUnitID
        #else
        let shared = configuredUnitID(forKey: "GADNativeAdUnitID") ?? testNativeAdUnitID
        guard placement == .mapFloating else { return shared }
        return configuredUnitID(forKey: "GADMapNativeAdUnitID") ?? shared
        #endif
    }

    private static func configuredUnitID(forKey key: String) -> String? {
        let value = Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
        return value.hasPrefix("ca-app-pub-") ? value : nil
    }

    /// Google's public test publisher — its IDs must never serve in a release.
    private static let testPublisherID = "3940256099942544"

    /// Release builds only show ads (and ask for tracking) once real AdMob IDs
    /// are set in LocalSecrets.xcconfig; otherwise the app ships ad-free rather
    /// than showing test ads to riders. Debug always uses test ads.
    static var isServingEnabled: Bool {
        #if DEBUG
        return true
        #else
        let appID = Bundle.main.object(forInfoDictionaryKey: "GADApplicationIdentifier") as? String ?? ""
        guard let unit = configuredUnitID(forKey: "GADNativeAdUnitID") else { return false }
        return appID.hasPrefix("ca-app-pub-")
            && !appID.contains(testPublisherID)
            && !unit.contains(testPublisherID)
        #endif
    }

    /// First ad sits after this many departures, then one every `departuresInterval` rows.
    static let departuresFirstIndex = 3
    static let departuresInterval = 8

    /// Pool index for the ad that follows the row at `index`, if one belongs there.
    /// Boards shorter than `departuresFirstIndex` (the free tier shows two trains)
    /// get their one ad after the last row.
    static func departureAdSlot(afterRowAt index: Int, rowCount: Int) -> Int? {
        guard rowCount > 0 else { return nil }
        let firstIndex = min(departuresFirstIndex, rowCount)
        let position = index + 1 - firstIndex
        guard position >= 0, position % departuresInterval == 0 else { return nil }
        return position / departuresInterval
    }
}

@MainActor
final class AdsManager: ObservableObject {
    static let shared = AdsManager()

    @Published private(set) var ads: [AdPlacement: [NativeAd]] = [:]
    @Published private(set) var isActive = false
    @Published private var disabledPlacements: Set<AdPlacement>
    /// Map ad closed for this session.
    @Published var isMapAdDismissed = false

    private var loaders: [AdPlacement: NativeAdPoolLoader] = [:]
    private var loadedAt: [AdPlacement: Date] = [:]
    private var hasStartedSDK = false
    private var cancellables: Set<AnyCancellable> = []
    private let defaults = UserDefaults.standard

    private static let disabledKey = "ads.disabledPlacements"

    private init() {
        let stored = UserDefaults.standard.stringArray(forKey: Self.disabledKey) ?? []
        disabledPlacements = Set(stored.compactMap(AdPlacement.init(rawValue:)))
    }

    /// Call once at launch. Waits for entitlements so Pro riders never load the SDK.
    func bootstrap(entitlements: EntitlementManager? = nil) {
        guard cancellables.isEmpty, AdsConfig.isServingEnabled else { return }
        let entitlements = entitlements ?? .shared
        entitlements.$hasResolvedEntitlements
            .combineLatest(entitlements.$isProActive)
            .map { resolved, isPro in resolved && !isPro }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] showsAds in
                self?.setActive(showsAds)
            }
            .store(in: &cancellables)

        // Tracking prompt right after onboarding for everyone who hasn't paid —
        // preview riders too, since they see ads once the preview ends. Asking
        // at a fixed, early point also keeps it easy for App Review to find.
        AppSettings.shared.$hasCompletedOnboarding
            .combineLatest(entitlements.$hasResolvedEntitlements)
            .filter { onboarded, resolved in onboarded && resolved }
            .first()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { await self?.requestTrackingAuthorizationIfNeeded() }
            }
            .store(in: &cancellables)
    }

    func isEnabled(_ placement: AdPlacement) -> Bool {
        isActive && !disabledPlacements.contains(placement)
    }

    func ad(for placement: AdPlacement, slot: Int = 0) -> NativeAd? {
        guard isEnabled(placement), let pool = ads[placement], pool.indices.contains(slot) else { return nil }
        // One ad per view: AdMob loses tracking if an ad moves between views.
        return pool[slot]
    }

    /// Loads (or refreshes a stale) pool for the placement. Safe to call on every appear.
    func ensureLoaded(_ placement: AdPlacement) {
        guard isEnabled(placement), hasStartedSDK else { return }
        if loaders[placement]?.isLoading == true { return }
        if let loadedAt = loadedAt[placement],
           Date().timeIntervalSince(loadedAt) < placement.maxAge,
           ads[placement]?.isEmpty == false {
            return
        }

        let loader = NativeAdPoolLoader(
            adUnitID: AdsConfig.nativeAdUnitID(for: placement),
            count: placement.poolSize,
            aspectRatio: placement == .mapFloating ? .square : .landscape
        ) { [weak self] newAds in
            guard let self else { return }
            self.loaders[placement] = nil
            // The map strip's 56pt media is below AdMob's 120pt minimum for
            // video, so a video creative never goes there.
            let usable = placement == .mapFloating
                ? newAds.filter { !$0.mediaContent.hasVideoContent }
                : newAds
            guard !usable.isEmpty else { return }
            self.ads[placement] = usable
            self.loadedAt[placement] = Date()
        }
        loaders[placement] = loader
        loader.load()
    }

    // MARK: - Placement toggles

    func binding(for placement: AdPlacement) -> Bool {
        !disabledPlacements.contains(placement)
    }

    func setPlacement(_ placement: AdPlacement, enabled: Bool) {
        if enabled {
            disabledPlacements.remove(placement)
            ensureLoaded(placement)
        } else {
            disabledPlacements.insert(placement)
        }
        defaults.set(disabledPlacements.map(\.rawValue), forKey: Self.disabledKey)
    }

    #if DEBUG
    /// Google's on-device debugger for checking fill and test-ad status.
    func presentAdInspector() {
        isMapAdDismissed = false
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController })
            .first else { return }
        var presenter = root
        while let presented = presenter.presentedViewController { presenter = presented }
        MobileAds.shared.presentAdInspector(from: presenter) { _ in }
    }
    #endif

    // MARK: - Private

    private func setActive(_ active: Bool) {
        isActive = active
        guard active else {
            ads = [:]
            loadedAt = [:]
            return
        }
        guard !hasStartedSDK else {
            AdPlacement.allCases.forEach(ensureLoaded)
            return
        }
        hasStartedSDK = true
        Task { [weak self] in
            // Ask before the first request so riders who allow tracking get
            // personalised (higher-paying) ads from the start.
            await self?.requestTrackingAuthorizationIfNeeded()
            _ = await MobileAds.shared.start()
            AdPlacement.allCases.forEach { self?.ensureLoaded($0) }
        }
    }

    /// App Tracking Transparency: once, after onboarding, only for riders who
    /// haven't bought Pro (they never see ads). The system prompt is shown
    /// directly — no custom pre-prompt screen (Guideline 5.1.1(iv)).
    private func requestTrackingAuthorizationIfNeeded() async {
        let entitlements = EntitlementManager.shared
        let hasPaid = entitlements.hasLifetimePurchase
            || entitlements.subscriptionState == .subscribed
            || entitlements.subscriptionState == .lifetime
        guard !hasPaid,
              ATTrackingManager.trackingAuthorizationStatus == .notDetermined,
              AppSettings.shared.hasCompletedOnboarding else { return }
        // Give the post-onboarding paywall a moment to appear before deciding.
        try? await Task.sleep(for: .seconds(1))
        // Don't stack the system prompt on the launch paywall; ask once it closes,
        // after a beat so it doesn't land on top of the location prompt either.
        if entitlements.presentedPaywallSource != nil {
            for await source in entitlements.$presentedPaywallSource.values where source == nil {
                break
            }
            try? await Task.sleep(for: .seconds(1.5))
        }
        // The system only shows the prompt while the app is active.
        if UIApplication.shared.applicationState != .active {
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
                break
            }
        }
        // A purchase can complete while the paywall or activation wait is
        // suspended. Read the current entitlement again before showing ATT.
        guard !entitlements.hasLifetimePurchase,
              entitlements.subscriptionState != .subscribed,
              entitlements.subscriptionState != .lifetime,
              ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { return }
        _ = await ATTrackingManager.requestTrackingAuthorization()
    }
}

/// One `AdLoader` request for up to five native ads.
@MainActor
private final class NativeAdPoolLoader: NSObject, NativeAdLoaderDelegate {
    private let adUnitID: String
    private let aspectRatio: MediaAspectRatio
    private let count: Int
    private let completion: ([NativeAd]) -> Void
    private var adLoader: AdLoader?
    private var received: [NativeAd] = []
    private(set) var isLoading = false

    init(adUnitID: String, count: Int, aspectRatio: MediaAspectRatio, completion: @escaping ([NativeAd]) -> Void) {
        self.adUnitID = adUnitID
        self.count = count
        self.aspectRatio = aspectRatio
        self.completion = completion
    }

    func load() {
        isLoading = true
        let multiple = MultipleAdsAdLoaderOptions()
        multiple.numberOfAds = count
        let media = NativeAdMediaAdLoaderOptions()
        media.mediaAspectRatio = aspectRatio
        let adChoices = NativeAdViewAdOptions()
        adChoices.preferredAdChoicesPosition = .topRightCorner

        let loader = AdLoader(
            adUnitID: adUnitID,
            rootViewController: nil,
            adTypes: [.native],
            options: [multiple, media, adChoices]
        )
        loader.delegate = self
        adLoader = loader
        loader.load(Request())
    }

    nonisolated func adLoader(_ adLoader: AdLoader, didReceive nativeAd: NativeAd) {
        MainActor.assumeIsolated {
            received.append(nativeAd)
        }
    }

    nonisolated func adLoader(_ adLoader: AdLoader, didFailToReceiveAdWithError error: Error) {
        MainActor.assumeIsolated {
            #if DEBUG
            print("[Ads] Native ad failed: \(error.localizedDescription)")
            #endif
        }
    }

    nonisolated func adLoaderDidFinishLoading(_ adLoader: AdLoader) {
        MainActor.assumeIsolated {
            isLoading = false
            completion(received)
            self.adLoader = nil
        }
    }
}
