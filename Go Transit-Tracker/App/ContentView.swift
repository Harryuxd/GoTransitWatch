//
//  ContentView.swift
//  Go Transit-Tracker
//
//  Root chrome: map-aware floating navigation. Focused work opens above it.
//

import SwiftUI

/// Plays the branded animation once while the initial Routes board loads.
struct RootLaunchGate: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @State private var animationFinished = false

    /// Riders who finished onboarding see the brand animation on every launch, so keep it short.
    private static let returningSplashDuration: TimeInterval = 2.8

    private var showsSplash: Bool {
        // Keep the brand animation to its own duration. The route board warms in
        // the background and can take several seconds on a cold/slow connection;
        // holding the launch screen for that request made startup feel stalled.
        settings.hasCompletedOnboarding && !animationFinished
    }

    var body: some View {
        Group {
            if showsSplash {
                GOSplashAnimationView(playsOnce: true, maxDuration: Self.returningSplashDuration) { finished in
                    if finished { animationFinished = true }
                }
                .task {
                    try? await Task.sleep(for: .seconds(Self.returningSplashDuration + 0.2))
                    animationFinished = true
                }
            } else if settings.hasCompletedOnboarding {
                RootTabView()
                    .environmentObject(StationCatalog.shared)
                    .environmentObject(AlertsFeed.shared)
            } else {
                // The welcome page already plays this animation for new riders.
                OnboardingView()
                    .environmentObject(StationCatalog.shared)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: showsSplash)
        .environmentObject(settings)
        .environmentObject(entitlementManager)
        .appPreferredColorScheme()
        .fontDesign(.default)
        .attachOfflineBanner()
        .onAppear {
            LaunchMetrics.markFirstFrame("RootLaunchGate.animation")
        }
        .task {
            #if DEBUG
            // `-debugLiveActivityPhase unionTransferChange` opens a phase preview at launch.
            if let raw = UserDefaults.standard.string(forKey: "debugLiveActivityPhase"),
               let phase = LiveActivityDebugPhase(rawValue: raw) {
                do {
                    try await TrainTrackingManager.shared.presentDebugPhasePreview(phase)
                    NSLog("[DebugLA] presented %@", raw)
                } catch {
                    NSLog("[DebugLA] failed %@: %@", raw, String(describing: error))
                }
            }
            #endif
            LaunchColdStart.run(settings: settings, entitlementManager: entitlementManager)
            guard settings.hasCompletedOnboarding else { return }
            await LaunchRoutesPreparation.shared.prepare(settings: settings)
        }
        .onChange(of: settings.hasCompletedOnboarding) { _, completed in
            if completed {
                // Onboarding was the animated welcome; do not play a second splash.
                animationFinished = true
            }
        }
    }
}

/// The Routes sheet adopts this model so launch loading is not repeated on reveal.
@MainActor
final class LaunchRoutesPreparation {
    static let shared = LaunchRoutesPreparation()
    let viewModel = GoViewModel()
    private var preparedRoute: (from: String, to: String)?
    /// Free riders get a capped board; if Pro resolves differently after launch prep,
    /// the prepared board is stale and Routes must reload.
    private var preparedFreeTripLimit: Int?

    func prepare(settings: AppSettings) async {
        await EntitlementManager.shared.waitForResolvedEntitlements()
        let saved = ShellRouteSearch.savedTrainRoute(fromCode: settings.lastFromStopCode,
            toCode: settings.lastToStopCode, recentKeys: settings.recentRouteKeys)
        let from = saved?.0 ?? .union
        let to = saved?.1 ?? GOStation.station(forStopCode: "KI") ?? .union
        await viewModel.prepareLaunchRoute(from: from, to: to)
        guard !Task.isCancelled else { return }
        preparedRoute = (from.stopCode, to.stopCode)
        preparedFreeTripLimit = EntitlementManager.shared.freeTripLimit
    }

    func consumePreparedRoute(from: GOStation, to: GOStation) -> Bool {
        guard let preparedRoute else { return false }
        self.preparedRoute = nil
        return preparedRoute.from == from.stopCode && preparedRoute.to == to.stopCode
            && preparedFreeTripLimit == EntitlementManager.shared.freeTripLimit
    }
}

struct RootTabView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsInvalidTripLink = false
    @StateObject private var appShellNavigation = AppShellNavigationModel()

    var body: some View {
        TransitV2RootView(selection: selectedSectionBinding)
        .environmentObject(appShellNavigation)
        .tint(Color.lime)
        .appPreferredColorScheme()
        .shellSheet(isPresented: $appShellNavigation.isPresentingUnionBoard) {
            UnionV2View()
                .environmentObject(settings)
                .appPreferredColorScheme()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            applyTabBarChrome()
            appShellNavigation.isPresentingSearchTab = true
            if appShellNavigation.selectedSection == nil
                || !AppSection.transitV2Sections.contains(appShellNavigation.selectedSection!) {
                appShellNavigation.selectedSection = .myTrains
            }
            drainPendingControlDeepLink()
            drainPendingServiceAlert()
        }
        .onChange(of: settings.appearance) { _, _ in
            applyTabBarChrome()
        }
        .onReceive(NotificationCenter.default.publisher(for: .shellOpenUPExpress)) { _ in
            appShellNavigation.presentUPExpress()
        }
        .onReceive(NotificationCenter.default.publisher(for: SharedDefaults.trackedTripDeepLinkNotification)) { notification in
            guard let pending = notification.userInfo?["deepLink"] as? PendingTripDeepLink else { return }
            let focus: AppSection = .myTrains
            appShellNavigation.openTrip(pending, focusSection: focus)
        }
        .onReceive(NotificationCenter.default.publisher(for: SharedDefaults.serviceAlertDeepLinkNotification)) { _ in
            drainPendingServiceAlert()
        }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            guard let url = activity.webpageURL else { return }
            if let pending = TripShareLink.pendingTrip(from: url) {
                appShellNavigation.openTrip(pending)
            } else {
                showsInvalidTripLink = true
            }
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                drainPendingControlDeepLink()
                drainPendingServiceAlert()
                Task { await entitlementManager.refreshEntitlements() }
            }
        }
        .alert("This trip link isn’t valid", isPresented: $showsInvalidTripLink) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Ask the sender to share the trip again.")
        }
        .alert("This trip has ended", isPresented: $appShellNavigation.expiredTripNotice) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Refresh the schedule and choose an upcoming trip to add to My Trips.")
        }
    }

    private func drainPendingServiceAlert() {
        guard let pending = ServiceAlertNotificationRouter.peek() else { return }
        // Wait for the current modal's real dismissal before presenting its alert.
        if entitlementManager.presentedPaywallSource != nil {
            entitlementManager.dismissPaywall()
            return
        }
        if appShellNavigation.isPresentingSettings {
            appShellNavigation.isPresentingSettings = false
            return
        }
        if let overlay = appShellNavigation.shellOverlays.last,
           case .serviceAlert = overlay {} else if !appShellNavigation.shellOverlays.isEmpty {
            appShellNavigation.clearOverlays()
            return
        }
        _ = ServiceAlertNotificationRouter.consume()
        AlertsFeed.hydrateFromDisk()
        if pending.alertIDs.count == 1,
           let alert = pending.alert(in: AlertsFeed.shared.allAlerts) ?? pending.fallbackAlert {
            appShellNavigation.presentServiceAlert(alert)
        } else {
            appShellNavigation.presentServiceAlertsInbox()
        }
        Task { @MainActor in
            guard NetworkMonitor.shared.isConnected else { return }
            await AlertsFeed.ensureLoaded(forceRefresh: true)
            guard let alert = pending.alert(in: AlertsFeed.shared.allAlerts) else { return }
            ServiceAlertPushAckStore.acknowledge(ids: pending.alertIDs, in: AlertsFeed.shared.allAlerts)
            // Refresh the open detail without reopening it if the rider closed it.
            if case .serviceAlert(let current) = appShellNavigation.shellOverlays.last,
               pending.alertIDs.contains(current.id) {
                appShellNavigation.shellOverlays[appShellNavigation.shellOverlays.count - 1] = .serviceAlert(alert)
            }
        }
    }

    private var selectedSectionBinding: Binding<AppSection> {
        Binding(
            get: { appShellNavigation.selectedSection ?? .myTrains },
            set: { appShellNavigation.selectedSection = $0 }
        )
    }

    private func applyTabBarChrome() {
        UITabBar.appearance().standardAppearance = UITabBarAppearance()
        UITabBar.appearance().scrollEdgeAppearance = UITabBarAppearance()
    }

    /// Opens any deep link stashed by a Control Center control before it launched us.
    private func drainPendingControlDeepLink() {
        guard let url = SharedDefaults.consumePendingControlDeepLink() else { return }
        handleIncomingURL(url)
    }

    private func handleIncomingURL(_ url: URL) {
        if let pending = TripShareLink.pendingTrip(from: url) {
            appShellNavigation.openTrip(pending)
            return
        }
        if TripShareLink.supportedHosts.contains(url.host ?? "") || url.host == "shared-trip" {
            showsInvalidTripLink = true
            return
        }
        guard let deepLink = SharedDefaults.deepLink(from: url) else { return }
        switch deepLink {
        case .route(let fromCode, let toCode):
            appShellNavigation.openRoute(fromCode: fromCode, toCode: toCode, settings: settings)
        case .trip(let fromCode, let toCode, let tripNumber, let departDate, let arrivalDate, let lineCode, let lineName, let platformText):
            appShellNavigation.openTrip(
                PendingTripDeepLink(
                    fromCode: fromCode,
                    toCode: toCode,
                    tripNumber: tripNumber,
                    departDate: departDate,
                    arrivalDate: arrivalDate,
                    lineCode: lineCode,
                    lineName: lineName,
                    platformText: platformText
                )
            )
        case .paywall(let source):
            appShellNavigation.focusSchedule()
            entitlementManager.presentPaywall(
                source: source,
                bypassSessionLimit: source == .lockedWidget
            )
        }
    }
}
