//
//  ShellMainTabChrome.swift
//  Go Transit-Tracker
//
//  Find My–style chrome: this view is the *content* of the root’s native home
//  sheet. It is a native `TabView` (Routes · My Trips · Union · Buses · Search), not
//  a full-screen root. Settings opens from a gear in the Search tab. Trip detail
//  and Wrapped open as stacked `.sheet`s on this chrome.
//

import SwiftUI

struct ShellMainTabChrome: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var introductions = ShellIntroductionState.shared
    @ObservedObject private var adsManager = AdsManager.shared
    @AppStorage(UpdateReleaseFlow.busPickerKey) private var busPickerRelease = ""
    @AppStorage(WhatsNewRelease.lastSeenKey) private var whatsNewRelease = ""
    @State private var releasePresentation: UpdateReleaseFlow.Stage?
    @State private var dismissingRelease: UpdateReleaseFlow.Stage?
    @State private var previewGiftPresentation: FreePreviewGift?
    @State private var introducedUpdateThisSession = false
    @State private var releaseSettingsPresented = false
    @ObservedObject private var iconManager = AppIconManager.shared
    @StateObject private var busLocation = LocationManager()
    @StateObject private var nearbyBuses = NearbyBusProvider()
    /// Survives leaving the Buses tab, so the board is still there on the way back.
    @StateObject private var busesStore = ShellBusesView.Store()
    /// Tabs opened during this launch. A recreated tab skips its first-visit animation.
    @State private var visitedTabs: Set<ShellTab> = []

    private var selection: AppSection {
        get { appShellNavigation.resolvedSelectedSection }
        nonmutating set { appShellNavigation.resolvedSelectedSection = newValue }
    }

    /// Matches the home chrome medium peek (`TransitV2RootView`).
    private static let tripDetailMediumDetent: PresentationDetent = .fraction(0.52)
    private static let tripDetailDetents: Set<PresentationDetent> = [tripDetailMediumDetent, .large]

    @State private var tripDetailDetent: PresentationDetent = tripDetailMediumDetent
    @State private var pendingGatedTab: ShellTab?
    @State private var didPrefetchNearbyBuses = false

    var body: some View {
        Group {
            if #available(iOS 18.0, *) {
                ios18TabView
            } else {
                ios17TabView
            }
        }
        .accessibilityIdentifier("uitest.mainTabView")
        .task(id: busLocation.userLocation) {
            guard !didPrefetchNearbyBuses, let point = busLocation.userLocation,
                  busLocation.authorizationStatus == .authorizedWhenInUse
                    || busLocation.authorizationStatus == .authorizedAlways else { return }
            didPrefetchNearbyBuses = true
            await nearbyBuses.load(near: point, reuseFreshResult: true)
            if !appShellNavigation.isPresentingBusesTab { busLocation.stopUpdating() }
        }
        .modifier(ShellRiderMapReplayMask())
        .environment(\.shellSelectedTripID, openTripDetailID)
        .tint(ShellTheme.accent)
        .fontDesign(.rounded)
        .shellSheet(item: tripDetailOverlayBinding, onDismiss: ServiceAlertNotificationRouter.notifyPresenterReady) { selection in
            TripDetailSheet(selection: selection)
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(AlertsFeed.shared)
                .fontDesign(.rounded)
                .shellClosedDuoTripControls()
                .presentationDetents(appShellNavigation.expandsSecondarySheetAfterClosing ? [.large] : Self.tripDetailDetents, selection: $tripDetailDetent)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .appPreferredColorScheme()
                .shellPaywallHost()
        }
        .onChange(of: appShellNavigation.expandsSecondarySheetAfterClosing, initial: true) { _, expanded in
            if expanded { tripDetailDetent = .large }
        }
        .onChange(of: tripDetailOverlayBinding.wrappedValue?.id) { _, tripID in
            if tripID != nil {
                tripDetailDetent = appShellNavigation.expandsSecondarySheetAfterClosing ? .large : Self.tripDetailMediumDetent
            }
        }
        // Attached here (always mounted) rather than inside one tab, so the gear on
        // My Trips or Search opens Settings even before Search has loaded.
        .modifier(ShellSettingsPresenter(presentation: appShellNavigation.settingsPresentation))
        .shellSheet(item: wrappedOverlayBinding, onDismiss: ServiceAlertNotificationRouter.notifyPresenterReady) { item in
            ShellPresentedContent(signpost: "open.wrapped", rows: 5) {
                TrainWrappedView(year: item.year)
            }
                .environmentObject(settings)
                .fontDesign(.rounded)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
        .shellSheet(item: serviceAlertOverlayBinding) { alert in
            ShellAlertDetailSheet(alert: alert)
                .fontDesign(.rounded)
                .presentationDetents(appShellNavigation.expandsSecondarySheetAfterClosing ? [.large] : [.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .appPreferredColorScheme()
        }
        .shellSheet(isPresented: alertsInboxBinding, onDismiss: ServiceAlertNotificationRouter.notifyPresenterReady) {
            ShellPresentedContent(signpost: "open.alertsInbox", rows: 6) {
                ShellAlertsView()
            }
                .environmentObject(AlertsFeed.shared)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .appPreferredColorScheme()
        }
        .shellSheet(item: transitMapOverlayBinding, onDismiss: ServiceAlertNotificationRouter.notifyPresenterReady) { map in
            TransitMapPDFView(document: map)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .appPreferredColorScheme()
        }
        .shellSheet(item: stationDetailOverlayBinding, onDismiss: ServiceAlertNotificationRouter.notifyPresenterReady) { station in
            ShellPresentedContent(signpost: "open.stationDetail", rows: 6) {
                StationDetailSheet(station: station, appearance: .shellLight)
            }
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(appShellNavigation)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .appPreferredColorScheme()
                .shellPaywallHost()
        }
        .sheet(item: $releasePresentation, onDismiss: releaseSheetDismissed) { stage in
            Group {
                switch stage {
                case .buses:
                    ShellUpdateBusPicker {
                        UpdateReleaseFlow.complete(.buses)
                        releasePresentation = nil
                    }
                case .whatsNew:
                    ShellWhatsNewSheet { releasePresentation = nil }
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(ShellTheme.sheetCornerRadius)
            .appPreferredColorScheme()
            .fontDesign(.rounded)
        }
        .onReceive(appShellNavigation.settingsPresentation.$isPresented) { releaseSettingsPresented = $0 }
        .sheet(item: $previewGiftPresentation, onDismiss: previewGiftSheetDismissed) { gift in
            ShellFreePreviewGiftSheet(gift: gift) { previewGiftPresentation = nil }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .appPreferredColorScheme()
                .fontDesign(.rounded)
        }
        .task(id: releaseTrigger) { await presentReleaseIfReady() }
        .task(id: previewGiftTrigger) { await presentPreviewGiftIfReady() }
        .onAppear {
            openPendingTripDeepLinkIfNeeded()
            scheduleLaunchPaywallIfNeeded()
            // Routes and Search sit outside `selection`, which stays on its default.
            if appShellNavigation.isPresentingSearchTab {
                AppAnalytics.logScreenView(.routes)
            } else if appShellNavigation.isPresentingFindTab {
                AppAnalytics.logScreenView(.addRoute)
            } else {
                logScreen(for: selection)
            }
            Self.warmSearchCatalogs()
        }
        .onChange(of: selection) { _, newSelection in
            logScreen(for: newSelection)
        }
        .onChange(of: appShellNavigation.pendingTripDeepLink) { _, _ in
            openPendingTripDeepLinkIfNeeded()
        }
        .onChange(of: entitlementManager.isProActive) { _, isPro in
            if !isPro {
                pendingGatedTab = nil
                if Self.paywalledTab(tabSelection.wrappedValue) != nil {
                    appShellNavigation.presentFind()
                }
                return
            }
            guard let pending = pendingGatedTab else { return }
            pendingGatedTab = nil
            switch pending {
            case .section(let section):
                appShellNavigation.leavePlanTabs()
                selection = section
            case .search:
                appShellNavigation.presentSearch()
            case .buses:
                appShellNavigation.presentBuses()
            case .find:
                appShellNavigation.presentFind()
            }
        }
        .overlay(alignment: .bottom) {
            if let offlineNotice = appShellNavigation.offlineNotice {
                ShellOfflineNoticeToast(message: offlineNotice)
                    .padding(.bottom, ShellTheme.chromeInset - 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let notice = appShellNavigation.myTrainsAddedNotice {
                ShellAddedToMyTrainsToast {
                    appShellNavigation.presentTripDetail(notice.tripDetailSelection, source: .addedToast)
                    appShellNavigation.dismissMyTrainsAddedNotice()
                }
                .padding(.bottom, ShellTheme.chromeInset - 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let announcement = iconManager.seasonalChangeAnnouncement {
                ShellSeasonalIconToast(message: announcement.message) {
                    ShellHaptics.selection()
                    iconManager.confirmPendingSeasonalIcon()
                }
                .padding(.bottom, ShellTheme.chromeInset - 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.28), value: appShellNavigation.offlineNotice != nil)
        .animation(.easeInOut(duration: 0.28), value: appShellNavigation.myTrainsAddedNotice != nil)
        .animation(.easeInOut(duration: 0.28), value: iconManager.seasonalChangeAnnouncement != nil)
        .onChange(of: appShellNavigation.myTrainsAddedNotice?.id) { _, newID in
            guard let newID else { return }
            Task {
                try? await Task.sleep(for: .seconds(5))
                await MainActor.run {
                    if appShellNavigation.myTrainsAddedNotice?.id == newID {
                        appShellNavigation.dismissMyTrainsAddedNotice()
                    }
                }
            }
        }
        // `.task(id:)` (not `.onChange`) so the auto-dismiss timer also starts when
        // the announcement is already set before this view appears (it's seeded at
        // launch) — otherwise the toast lingered instead of clearing after 5s.
        .task(id: iconManager.seasonalChangeAnnouncement?.id) {
            guard let id = iconManager.seasonalChangeAnnouncement?.id else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            if iconManager.seasonalChangeAnnouncement?.id == id {
                iconManager.dismissSeasonalChangeAnnouncement()
            }
        }
    }

    /// Returning riders finish the bus picker before seeing this release’s notes.
    private var pendingReleaseStage: UpdateReleaseFlow.Stage? {
        UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: settings.hasCompletedOnboarding,
            isUITesting: ProcessInfo.processInfo.arguments.contains("-UITesting")
                && !ProcessInfo.processInfo.arguments.contains("-UITestUpdateIntroduction"))
    }

    private var releaseTrigger: String {
        [busPickerRelease, whatsNewRelease, pendingReleaseStage?.rawValue ?? "done",
         scenePhase == .active ? "active" : "inactive",
         appShellNavigation.shellOverlays.isEmpty && !appShellNavigation.isPresentingUnionBoard
            && !appShellNavigation.hasSecondaryPane ? "clear" : "covered",
         appShellNavigation.pendingTripDeepLink == nil ? "normal" : "deeplink",
         releaseSettingsPresented ? "settings" : "nosettings",
         entitlementManager.presentedPaywallSource == nil ? "nopaywall" : "paywall",
         releasePresentation?.rawValue ?? "none", dismissingRelease?.rawValue ?? "settled",
         adsManager.isTrackingPromptPending ? "att" : "noatt",
         introductions.isPresentingTour ? "tour" : "notour"].joined(separator: "|")
    }

    private var canPresentRelease: Bool {
        scenePhase == .active && appShellNavigation.shellOverlays.isEmpty
            && !appShellNavigation.isPresentingUnionBoard && !appShellNavigation.hasSecondaryPane
            && appShellNavigation.pendingTripDeepLink == nil
            && !appShellNavigation.settingsPresentation.isPresented
            && entitlementManager.presentedPaywallSource == nil
            && !introductions.isPresentingTour && releasePresentation == nil && dismissingRelease == nil
            && !adsManager.isTrackingPromptPending
    }

    private func presentReleaseIfReady() async {
        guard pendingReleaseStage != nil, canPresentRelease else { return }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled, canPresentRelease, let stage = pendingReleaseStage else { return }
        introducedUpdateThisSession = true
        introductions.isPresentingRelease = true
        appShellNavigation.isShowingWhatsNew = true // Both stages block tab-local tours.
        dismissingRelease = stage
        releasePresentation = stage
    }

    private var previewGiftTrigger: String {
        (entitlementManager.pendingPreviewGift?.id ?? "none") + "|" + releaseTrigger
            + "|" + (previewGiftPresentation == nil ? "gift-closed" : "gift-open")
    }

    /// Shown after any release introduction, never over another sheet, paywall or prompt.
    private func presentPreviewGiftIfReady() async {
        guard entitlementManager.pendingPreviewGift != nil, pendingReleaseStage == nil,
              previewGiftPresentation == nil, canPresentRelease else { return }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled, pendingReleaseStage == nil, previewGiftPresentation == nil,
              canPresentRelease, let gift = entitlementManager.pendingPreviewGift else { return }
        introductions.isPresentingRelease = true
        previewGiftPresentation = gift
    }

    private func previewGiftSheetDismissed() {
        if let gift = entitlementManager.pendingPreviewGift {
            AppAnalytics.logEvent(.freePreviewGiftSheetDismissed(grantID: gift.id))
        }
        entitlementManager.acknowledgePreviewGift()
        introductions.isPresentingRelease = false
    }

    private func releaseSheetDismissed() {
        if dismissingRelease == .whatsNew { UpdateReleaseFlow.complete(.whatsNew) }
        dismissingRelease = nil
        introductions.isPresentingRelease = false
        appShellNavigation.isShowingWhatsNew = false
    }

    private func scheduleLaunchPaywallIfNeeded() {
        // What's New takes this launch's moment; the paywall can wait.
        guard pendingReleaseStage == nil, !introducedUpdateThisSession else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            // Resolve verified purchases and preview access before showing a paywall.
            await entitlementManager.refreshEntitlements()
            guard !entitlementManager.isProActive, pendingReleaseStage == nil,
                  !introducedUpdateThisSession, !introductions.isPresentingTour,
                  !introductions.isPresentingRelease, previewGiftPresentation == nil,
                  entitlementManager.pendingPreviewGift == nil else { return }
            if Self.paywalledTab(tabSelection.wrappedValue) != nil {
                appShellNavigation.presentFind()
            }
            guard appShellNavigation.pendingTripDeepLink == nil else { return }
            guard appShellNavigation.shellOverlays.isEmpty else { return }
            entitlementManager.presentLaunchPaywallIfNeeded()
        }
    }

    private func logScreen(for section: AppSection) {
        switch section {
        case .trips:
            AppAnalytics.logScreenView(.routes)
        case .myTrains:
            AppAnalytics.logScreenView(.myTrains)
        case .tracked:
            AppAnalytics.logScreenView(.myTrains)
        case .union:
            AppAnalytics.logScreenView(.union)
        case .map:
            AppAnalytics.logScreenView(.networkMap)
        case .settings:
            AppAnalytics.logScreenView(.settings)
        }
    }

    /// Tracked-trip notification taps set `pendingTripDeepLink`; V2 presents trip detail on the chrome sheet stack.
    private func openPendingTripDeepLinkIfNeeded() {
        guard let pending = appShellNavigation.pendingTripDeepLink,
              let from = GOStation.station(forStopCode: pending.fromCode),
              let to = GOStation.station(forStopCode: pending.toCode),
              from.stopCode != to.stopCode else {
            return
        }
        _ = appShellNavigation.consumePendingTripDeepLink()
        let selection = PendingTripDeepLinkPresentation.tripDetailSelection(
            from: pending,
            fromStation: from,
            toStation: to
        )
        appShellNavigation.presentTripDetail(selection, source: .notification)
    }

    @available(iOS 18.0, *)
    private var ios18TabView: some View {
        TabView(selection: tabSelection) {
            // Regular tab (not `role: .search`) so order stays Routes → My Trips → Union → More.
            Tab("Routes", systemImage: "signpost.right.and.left.fill", value: ShellTab.search) {
                NavigationStack {
                    ShellSearchView()
                        .shellPanelNavigationContent()
                }
                .shellTabPanel(isSelected: tabSelection.wrappedValue == ShellTab.search)
            }
            .accessibilityLabel("Routes")

            Tab(AppSection.myTrains.v2TabTitle, systemImage: AppSection.myTrains.v2TabSystemImage, value: ShellTab.section(.myTrains)) {
                tabContent(for: .myTrains)
                    .shellPanelNavigationWrapper()
                    .shellTabPanel(isSelected: tabSelection.wrappedValue == ShellTab.section(.myTrains))
            }

            Tab(AppSection.union.v2TabTitle, image: "UnionTower", value: ShellTab.section(.union)) {
                ShellDeferredTabContent(tab: ShellTab.section(.union), selection: tabSelection) {
                    tabContent(for: .union)
                        .shellPanelNavigationWrapper()
                }
                .shellTabPanel(isSelected: tabSelection.wrappedValue == ShellTab.section(.union))
            }

            Tab("Buses", image: "BusTab", value: ShellTab.buses) {
                ShellDeferredTabContent(
                    tab: ShellTab.buses,
                    selection: tabSelection,
                    startsMounted: visitedTabs.contains(.buses),
                    onMounted: { visitedTabs.insert(.buses) }
                ) {
                    busesTabRoot
                } placeholder: {
                    ShellBoardTabSkeleton()
                }
                .shellTabPanel(isSelected: tabSelection.wrappedValue == ShellTab.buses)
            }
            .accessibilityLabel("Buses")

            // Rightmost search tab (`role: .search` pins it to the
            // trailing slot). Hosts the chained "Add Route" flow + a settings gear.
            Tab("Search", systemImage: "magnifyingglass", value: ShellTab.find, role: .search) {
                ShellDeferredTabContent(
                    tab: ShellTab.find,
                    selection: tabSelection,
                    startsMounted: visitedTabs.contains(.find),
                    appearance: .ease,
                    onMounted: { visitedTabs.insert(.find) }
                ) {
                    NavigationStack {
                        ShellAddRouteFlow()
                            .shellPanelNavigationContent()
                    }
                } placeholder: {
                    ShellSearchTabSkeleton()
                }
                .shellTabPanel(isSelected: tabSelection.wrappedValue == ShellTab.find)
            }
            .accessibilityLabel("Search")
        }
    }

    private var busesTabRoot: some View {
        NavigationStack {
            ShellBusesTab(store: busesStore, location: busLocation, nearby: nearbyBuses)
                .shellPanelNavigationContent()
        }
    }

    /// Classic `TabView` + `.tabItem` (iOS 17). No separate search-role tab — Home is a normal tab.
    private var ios17TabView: some View {
        TabView(selection: tabSelection) {
            NavigationStack {
                ShellSearchView()
            }
            .tabItem {
                Label("Routes", systemImage: "signpost.right.and.left.fill")
            }
            .tag(ShellTab.search)
            .accessibilityLabel("Routes")

            ForEach(AppSection.transitV2SectionsBeforeBuses) { section in
                deferredTabContent(for: section)
                    .tabItem {
                        if let customImage = section.customTabImageName {
                            Label(section.v2TabTitle, image: customImage)
                        } else {
                            Label(section.v2TabTitle, systemImage: section.v2TabSystemImage)
                                .environment(\.symbolVariants, section == .settings ? .none : .fill)
                        }
                    }
                    .tag(ShellTab.section(section))
            }

            ShellDeferredTabContent(
                tab: ShellTab.buses,
                selection: tabSelection,
                startsMounted: visitedTabs.contains(.buses),
                onMounted: { visitedTabs.insert(.buses) }
            ) {
                busesTabRoot
            } placeholder: {
                ShellBoardTabSkeleton()
            }
                .tabItem {
                    Label("Buses", image: "BusTab")
                }
                .tag(ShellTab.buses)
                .accessibilityLabel("Buses")

            ForEach(AppSection.transitV2SectionsAfterBuses) { section in
                deferredTabContent(for: section)
                    .tabItem {
                        if let customImage = section.customTabImageName {
                            Label(section.v2TabTitle, image: customImage)
                        } else {
                            Label(section.v2TabTitle, systemImage: section.v2TabSystemImage)
                                .environment(\.symbolVariants, section == .settings ? .none : .fill)
                        }
                    }
                    .tag(ShellTab.section(section))
            }

            ShellDeferredTabContent(
                tab: ShellTab.find,
                selection: tabSelection,
                startsMounted: visitedTabs.contains(.find),
                appearance: .ease,
                onMounted: { visitedTabs.insert(.find) }
            ) {
                NavigationStack {
                    ShellAddRouteFlow()
                }
            } placeholder: {
                ShellSearchTabSkeleton()
            }
            .tabItem {
                Label("Search", systemImage: "magnifyingglass")
            }
            .tag(ShellTab.find)
            .accessibilityLabel("Search")
        }
    }

    private var tabSelection: Binding<ShellTab> {
        Binding(
            get: {
                if appShellNavigation.isPresentingFindTab { return .find }
                if appShellNavigation.isPresentingSearchTab { return .search }
                if appShellNavigation.isPresentingBusesTab { return .buses }
                let resolved = AppSection.transitV2Sections.contains(selection) ? selection : .myTrains
                return .section(resolved)
            },
            set: { newValue in
                // Pro-gated tabs (trip planner / Union / My Trips) show the paywall and
                // keep the current tab for free riders past their grace window.
                if let gate = Self.paywalledTab(newValue),
                   !entitlementManager.hasAccess(to: gate.feature) {
                    ShellHaptics.navBarSelection()
                    pendingGatedTab = newValue
                    // Let TabView finish rejecting the locked selection before
                    // asking its presenter to open a full-screen modal.
                    Task { @MainActor in
                        await Task.yield()
                        entitlementManager.presentPaywall(source: gate.source, bypassSessionLimit: true)
                    }
                    return
                }
                ShellHaptics.navBarSelection()
                switch newValue {
                case .section(let section):
                    appShellNavigation.leavePlanTabs()
                    selection = section
                case .search:
                    appShellNavigation.presentSearch()
                    AppAnalytics.logScreenView(.routes)
                case .buses:
                    appShellNavigation.presentBuses()
                    AppAnalytics.logScreenView(.buses)
                case .find:
                    appShellNavigation.presentFind()
                    AppAnalytics.logScreenView(.addRoute)
                }
            }
        )
    }

    /// Maps a destination tab to the Pro feature + paywall source that gates it.
    ///
    /// The Search tab (`.find`) is intentionally *not* gated here: it also hosts
    /// the Settings gear, so blocking the whole tab would trap free riders out of
    /// Settings. Trip-planner interactions inside it are gated individually
    /// (see `ShellAddRouteFlow`).
    /// The Search tab's stop and route catalogs decode and sort their bundled
    /// and cached JSON the first time they're touched. Do that off the main
    /// thread after launch settles, so the first Search tap doesn't pay for it.
    private static func warmSearchCatalogs() {
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(2))
            _ = GOStopSearchCatalog.shared.isEmpty
            _ = ShellRouteCatalog.shared.isEmpty
        }
        // Pre-build the Search tab models once launch has settled, so the first
        // tap shows content sooner.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            ShellAddRouteFlowPrewarm.prewarm()
            // The first bus search then plans on a built network.
            GOBusGTFSSchedule.prewarmToday()
        }
    }

    private static func paywalledTab(_ tab: ShellTab) -> (feature: EntitledFeature, source: PurchaseSource)? {
        switch tab {
        case .section(.union):
            return (.unionDepartures, .unionDepartures)
        case .section(.myTrains):
            return (.savedTrips, .savedTrips)
        default:
            return nil
        }
    }

    @ViewBuilder
    private func deferredTabContent(for section: AppSection) -> some View {
        if section == .union {
            ShellDeferredTabContent(tab: ShellTab.section(section), selection: tabSelection) {
                tabContent(for: section)
            }
        } else {
            tabContent(for: section)
        }
    }

    @ViewBuilder
    private func tabContent(for section: AppSection) -> some View {
        switch section {
        case .myTrains:
            MyTrainsV2View()
        case .union:
            UnionV2View()
        case .trips:
            ShellSearchView()
        case .tracked:
            MyTrainsV2View()
        case .map:
            mapTabHint
        case .settings:
            SettingsView(sheetTitle: "Settings")
        }
    }

    private var mapTabHint: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Map")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
            Text("Drag the sheet down to explore the GO network. Use the controls on the map to recenter.")
                .font(.subheadline)
                .foregroundStyle(ShellTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Stacked sheets (trip detail / wrapped)

    private var alertsInboxBinding: Binding<Bool> {
        Binding(
            get: { !appShellNavigation.usesSecondaryPane && appShellNavigation.shellOverlays.last == .serviceAlertsInbox },
            set: {
                guard !appShellNavigation.usesSecondaryPane else { return }
                if !$0, appShellNavigation.shellOverlays.last == .serviceAlertsInbox { appShellNavigation.popOverlay() }
            }
        )
    }

    private var stationDetailOverlayBinding: Binding<MapStationPoint?> {
        Binding(
            get: {
                guard !appShellNavigation.usesSecondaryPane else { return nil }
                if case .stationDetail(let station) = appShellNavigation.shellOverlays.last {
                    return station
                }
                return nil
            },
            set: { newValue in
                guard !appShellNavigation.usesSecondaryPane else { return }
                if newValue == nil, case .stationDetail = appShellNavigation.shellOverlays.last {
                    appShellNavigation.popOverlay()
                }
            }
        )
    }

    /// The trip whose details are showing (sheet or pane), for row highlighting.
    private var openTripDetailID: String? {
        if case .tripDetail(let selection) = appShellNavigation.shellOverlays.last {
            return selection.trip.id
        }
        return nil
    }

    private var tripDetailOverlayBinding: Binding<TripDetailSelection?> {
        Binding(
            get: {
                // The wide layout shows trip detail as a pane, not a sheet.
                if !appShellNavigation.usesSecondaryPane,
                   case .tripDetail(let selection) = appShellNavigation.shellOverlays.last {
                    return selection
                }
                return nil
            },
            set: { newValue in
                // Opening iPhone Duo moves the trip from this sheet into the pane; the
                // sheet's dismissal then must not clear the trip the pane now shows.
                guard !appShellNavigation.usesSecondaryPane else { return }
                if newValue == nil, case .tripDetail = appShellNavigation.shellOverlays.last {
                    appShellNavigation.popOverlay()
                }
            }
        )
    }

    private var wrappedOverlayBinding: Binding<WrappedSheetItem?> {
        Binding(
            get: {
                guard !appShellNavigation.usesSecondaryPane else { return nil }
                if case .wrapped(let year) = appShellNavigation.shellOverlays.last {
                    return WrappedSheetItem(year: year)
                }
                return nil
            },
            set: { newValue in
                guard !appShellNavigation.usesSecondaryPane else { return }
                if newValue == nil, case .wrapped = appShellNavigation.shellOverlays.last {
                    appShellNavigation.popOverlay()
                }
            }
        )
    }

    private var serviceAlertOverlayBinding: Binding<ServiceAlert?> {
        Binding(
            get: {
                guard !appShellNavigation.usesSecondaryPane else { return nil }
                if case .serviceAlert(let alert) = appShellNavigation.shellOverlays.last {
                    return alert
                }
                return nil
            },
            set: { newValue in
                guard !appShellNavigation.usesSecondaryPane else { return }
                if newValue == nil, case .serviceAlert = appShellNavigation.shellOverlays.last {
                    appShellNavigation.popOverlay()
                }
            }
        )
    }

    private var transitMapOverlayBinding: Binding<TransitMapDocument?> {
        Binding(
            get: {
                guard !appShellNavigation.usesSecondaryPane else { return nil }
                if case .transitMap(let map) = appShellNavigation.shellOverlays.last {
                    return map
                }
                return nil
            },
            set: { newValue in
                guard !appShellNavigation.usesSecondaryPane else { return }
                if newValue == nil, case .transitMap = appShellNavigation.shellOverlays.last {
                    appShellNavigation.popOverlay()
                }
            }
        )
    }
}

private struct WrappedSheetItem: Identifiable {
    let year: Int
    var id: Int { year }
}

// MARK: - Window-wide tab bar (vertical bars)

/// Where the tab bar can run vertically (iPhone Duo), the root lets the `TabView`
/// span the window so its bar sits on the window's edge over the map. Each tab's
/// content then draws as the floating leading panel and leaves the rest to the map.
private struct ShellTabPanelWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var shellTabPanelWidth: CGFloat? {
        get { self[ShellTabPanelWidthKey.self] }
        set { self[ShellTabPanelWidthKey.self] = newValue }
    }
}

private struct ShellTabPanel: ViewModifier {
    @Environment(\.shellTabPanelWidth) private var panelWidth
    @Environment(\.shellUsesWideLayout) private var usesWideLayout
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel
    let isSelected: Bool

    func body(content: Content) -> some View {
        if let panelWidth {
            HStack(spacing: Self.gap) {
                panel(content, width: panelWidth)
                if isSelected && appShellNavigation.hasSecondaryPane {
                    ShellTripDetailPane()
                }
            }
            .padding(Self.gap)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            // One even gap on every side, matching the top. The bottom inset is the
            // home indicator, which would otherwise make that gap read much larger;
            // the panel's own content still keeps clear of it.
            .ignoresSafeArea(.container, edges: .bottom)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appShellNavigation.hasSecondaryPane)
            .background { ShellTabMapBackground() }
        } else {
            content
                // Each tab has its own hosting boundary, including deferred tabs.
                // The floating phone panel already supplies the outer top margin.
                .ignoresSafeArea(.container, edges: usesWideLayout && UIDevice.current.userInterfaceIdiom == .phone ? .top : [])
        }
    }

    /// The gap between the floating surfaces and between them and the screen edges.
    static let gap: CGFloat = 12

    private func panel(_ content: Content, width panelWidth: CGFloat) -> some View {
        content
            .environment(\.horizontalSizeClass, .compact)
            .frame(width: panelWidth)
            .frame(maxHeight: .infinity)
            .shellFloatingCard()
    }
}

/// The wide layout's secondary pane: Settings when open, else the selected trip.
/// Both stay interactive beside the panel; choosing another trip there swaps it.
private struct ShellTripDetailPane: View {
    var body: some View {
        ShellSecondaryPaneContent()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .shellFloatingCard()
            .transition(.move(edge: .trailing).combined(with: .opacity))
    }
}

/// What the secondary pane shows. Renders nothing when it's empty, so callers
/// can wrap it in their own surface only while `hasSecondaryPane` is true.
struct ShellSecondaryPaneContent: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel

    var body: some View {
        Group {
            if let stacked = appShellNavigation.paneStack.last {
                // Opened from the pane's own content; closing returns to it.
                overlayContent(stacked)
                    .id("stacked-\(stacked.id)")
                    .environment(\.shellPaneClose) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            appShellNavigation.popPane()
                        }
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                Group {
                    if appShellNavigation.showsSettingsInPane {
                        SettingsView(sheetTitle: "Settings")
                    } else if let overlay = appShellNavigation.paneOverlay {
                        overlayContent(overlay)
                            .id(overlay.id)
                    }
                }
                .environment(\.shellPaneClose) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        appShellNavigation.closeSecondaryPane()
                    }
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appShellNavigation.paneStack)
        .environment(\.horizontalSizeClass, .compact)
        .fontDesign(.rounded)
        .appPreferredColorScheme()
    }

    @ViewBuilder
    private func overlayContent(_ overlay: ShellOverlay) -> some View {
        switch overlay {
        case .tripDetail(let trip):
            TripDetailSheet(selection: trip)
                .environmentObject(AlertsFeed.shared)
                .shellPaywallHost()
        case .stationDetail(let station):
            ShellPresentedContent(signpost: "open.stationDetail", rows: 6) {
                StationDetailSheet(station: station, appearance: .shellLight)
            }
                .shellPaywallHost()
        case .wrapped(let year):
            ShellPresentedContent(signpost: "open.wrapped", rows: 5) {
                TrainWrappedView(year: year)
            }
        case .serviceAlert(let alert):
            ShellAlertDetailSheet(alert: alert)
        case .serviceAlertsInbox:
            ShellPresentedContent(signpost: "open.alertsInbox", rows: 6) {
                ShellAlertsView()
            }
                .environmentObject(AlertsFeed.shared)
        case .transitMap(let map):
            TransitMapPDFView(document: map)
        case .legalDocument(let document):
            LegalDocumentView(document: document)
        case .linesAndStations:
            ShellPresentedContent(signpost: "open.linesAndStations", rows: 8) {
                LinesAndStationsSheet()
            }
        case .busRoutes:
            ShellPresentedContent(signpost: "open.busRoutes", rows: 8) {
                BusRoutesSheet()
            }
        }
    }
}

extension View {
    /// The wide shell's floating surface: sheet background, rounded, lifted.
    func shellFloatingCard() -> some View {
        background(ShellTheme.sheetBackground)
            .clipShape(ShellFloatingCardShape())
            .overlay(
                ShellFloatingCardShape()
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.24), radius: 22, x: 0, y: 8)
    }
}

/// The shared network map under a tab's panel. A tab's page owns its map so the
/// map can run beneath the system's vertical tab bar and still take touches.
/// Tabs are lazy, so only visited tabs build one; all follow `ShellMapController`.
private struct ShellTabMapBackground: View {
    @EnvironmentObject private var mapController: ShellMapController
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel
    /// MapKit is expensive on first init; let the panel paint first.
    @State private var isMapReady = false

    var body: some View {
        ZStack {
            if isMapReady {
                ShellMapLayer(controller: mapController) { station in
                    ShellHaptics.lightImpact()
                    appShellNavigation.presentStationDetail(station)
                }
            } else {
                Color("SplashBackground")
            }
        }
        .ignoresSafeArea()
        .task {
            await Task.yield()
            isMapReady = true
        }
    }
}

/// A `NavigationStack` in the panel is handed the tab's full trailing inset (the
/// vertical bar) even though the panel stops well short of the bar, which leaves a
/// dead band down the panel's trailing side. Drop it there, and only there.
private struct ShellPanelNavigationContent: ViewModifier {
    @Environment(\.shellTabPanelWidth) private var panelWidth
    @Environment(\.shellUsesWideLayout) private var usesWideLayout
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel

    func body(content: Content) -> some View {
        if panelWidth != nil {
            content
                .ignoresSafeArea(.container, edges: .trailing)
                .modifier(ShellSettingsToolbarItem())
                // The system lifts toolbar items into the vertical bar only from a
                // visible bar. Its empty strip sits above the content (never over it,
                // where it would swallow taps); headers trim their padding to match.
                .toolbarVisibility(.visible, for: .navigationBar)
        } else {
            content
                // The floating phone panel has its own outer margins and no top bar.
                .ignoresSafeArea(.container, edges: usesWideLayout && UIDevice.current.userInterfaceIdiom == .phone ? .top : [])
        }
    }
}

/// Settings as a real toolbar item, so on iPhone Duo the system lays it out in the
/// vertical bar under the status bar, one tap from every tab.
private struct ShellSettingsToolbarItem: ViewModifier {
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.toolbar {
                settingsItem
                    // Symbol-only: it belongs in the vertical bar, never pushed out to a
                    // horizontal one because of its title.
                    .axisBehavior(.verticalPreferred)
            }
        } else {
            content.toolbar { settingsItem }
        }
    }

    private var settingsItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Settings", systemImage: "gear") {
                ShellHaptics.selection()
                appShellNavigation.isPresentingSettings = true
            }
        }
    }
}

/// My Trips and Union have no navigation stack of their own. In the iPhone Duo
/// panel they get one so the Settings toolbar item reaches the vertical bar there too.
private struct ShellPanelNavigationWrapper: ViewModifier {
    @Environment(\.shellTabPanelWidth) private var panelWidth

    func body(content: Content) -> some View {
        if panelWidth != nil {
            NavigationStack {
                content.shellPanelNavigationContent()
            }
        } else {
            content.shellPanelNavigationContent()
        }
    }
}

private struct ShellTabHeaderTopPadding: ViewModifier {
    @Environment(\.shellTabPanelWidth) private var panelWidth

    func body(content: Content) -> some View {
        // In the iPhone Duo panel the (empty) navigation bar above already spaces it.
        content.padding(.top, panelWidth == nil ? ShellTheme.sheetHeaderTopPadding : 4)
    }
}

extension View {
    /// Top padding for a tab's pinned header.
    func shellTabHeaderTopPadding() -> some View {
        modifier(ShellTabHeaderTopPadding())
    }

    fileprivate func shellPanelNavigationWrapper() -> some View {
        modifier(ShellPanelNavigationWrapper())
    }

    fileprivate func shellPanelNavigationContent() -> some View {
        modifier(ShellPanelNavigationContent())
    }

    fileprivate func shellTabPanel(isSelected: Bool) -> some View {
        modifier(ShellTabPanel(isSelected: isSelected))
    }
}

/// Presents Settings (and the chrome's paywall, which yields to it) from a modifier
/// that alone observes `SettingsPresentationState`, so opening Settings redraws this
/// modifier instead of the whole tab view underneath.
private struct ShellSettingsPresenter: ViewModifier {
    @ObservedObject var presentation: SettingsPresentationState
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel

    func body(content: Content) -> some View {
        content
            .shellSheet(isPresented: settingsSheetBinding,
                        onDismiss: ServiceAlertNotificationRouter.notifyPresenterReady) {
                // Settings is a static form; it opens instantly without a skeleton.
                SettingsView(sheetTitle: "Settings")
                    .environmentObject(settings)
                    .environmentObject(entitlementManager)
                    .environmentObject(appShellNavigation)
                    .fontDesign(.rounded)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                    .appPreferredColorScheme()
            }
            .shellCover(item: chromePaywallBinding, onDismiss: ServiceAlertNotificationRouter.notifyPresenterReady) { source in
                ProPaywallView(source: source)
                    .fontDesign(.rounded)
                    .environmentObject(entitlementManager)
            }
    }

    /// The wide layout shows Settings in the pane, not a sheet. As with trips, a
    /// sheet dismissed because the device opened mustn't close Settings.
    private var settingsSheetBinding: Binding<Bool> {
        Binding(
            get: { presentation.isPresented && !appShellNavigation.usesSecondaryPane },
            set: { newValue in
                guard !appShellNavigation.usesSecondaryPane else { return }
                appShellNavigation.isPresentingSettings = newValue
            }
        )
    }

    private var chromePaywallBinding: Binding<PurchaseSource?> {
        Binding(
            get: {
                guard appShellNavigation.shellOverlays.isEmpty,
                      !presentation.isPresented else { return nil }
                return entitlementManager.presentedPaywallSource
            },
            set: { entitlementManager.presentedPaywallSource = $0 }
        )
    }
}

/// Hides a gear button while Settings is open, redrawing only itself when Settings
/// opens or closes rather than the screen around it.
struct ShellHiddenWhileSettingsOpen<Content: View, Hidden: View>: View {
    @EnvironmentObject private var navigation: AppShellNavigationModel
    private let content: Content
    private let hidden: Hidden

    init(@ViewBuilder content: () -> Content, @ViewBuilder hidden: () -> Hidden) {
        self.content = content()
        self.hidden = hidden()
    }

    var body: some View {
        Observed(presentation: navigation.settingsPresentation, content: content, hidden: hidden)
    }

    private struct Observed: View {
        @ObservedObject var presentation: SettingsPresentationState
        let content: Content
        let hidden: Hidden

        var body: some View {
            if presentation.isPresented { hidden } else { content }
        }
    }
}

extension ShellHiddenWhileSettingsOpen where Hidden == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(content: content, hidden: { EmptyView() })
    }
}
