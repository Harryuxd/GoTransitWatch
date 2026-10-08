//
//  ContentView.swift
//  Go Transit-Tracker
//
//  Root chrome: map-aware floating navigation. Focused work opens above it.
//

import SwiftUI

/// Presents a single-frame splash-colored placeholder so iOS can dismiss the
/// system LaunchScreen before MapKit + the full tab chrome initialize.
struct RootLaunchGate: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @State private var showMainUI = false

    var body: some View {
        Group {
            if showMainUI {
                if settings.hasCompletedOnboarding {
                    RootTabView()
                        .environmentObject(StationCatalog.shared)
                        .environmentObject(AlertsFeed.shared)
                        .transition(.opacity)
                } else {
                    OnboardingView()
                        .environmentObject(StationCatalog.shared)
                        .transition(.opacity)
                }
            } else {
                Color("SplashBackground")
                    .ignoresSafeArea()
            }
        }
        .animation(.easeInOut(duration: 0.35), value: settings.hasCompletedOnboarding)
        .environmentObject(settings)
        .environmentObject(entitlementManager)
        .appPreferredColorScheme()
        .fontDesign(.default)
        .attachOfflineBanner()
        .onAppear {
            LaunchMetrics.markFirstFrame("RootLaunchGate.placeholder")
        }
        .task {
            await Task.yield()
            showMainUI = true
            LaunchColdStart.run(settings: settings, entitlementManager: entitlementManager)
        }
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
        .onReceive(NotificationCenter.default.publisher(for: SharedDefaults.serviceAlertDeepLinkNotification)) { notification in
            guard let alertID = notification.userInfo?["alertID"] as? String, !alertID.isEmpty else { return }
            Task { @MainActor in
                if AlertsFeed.shared.allAlerts.isEmpty {
                    await AlertsFeed.ensureLoaded(forceRefresh: false)
                }
                if let alert = AlertsFeed.shared.allAlerts.first(where: { $0.id == alertID }) {
                    appShellNavigation.presentServiceAlert(alert)
                }
            }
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
            if phase == .active { drainPendingControlDeepLink() }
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
        if url.host == TripShareLink.host || url.host == "shared-trip" {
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
