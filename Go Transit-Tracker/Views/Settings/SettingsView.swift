//
//  SettingsView.swift
//  Grouped settings on ink, with a lime GO transit watch Pro row.
//

import SwiftUI
import UIKit
import UserNotifications
import WidgetKit

struct SettingsView: View {
    var sheetTitle: String = "Settings"

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @Environment(\.shellUsesWideLayout) private var usesWideLayout
    @Environment(\.shellPaneClose) private var paneClose
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.shellBottomInset) private var bottomInset
    /// Created only when a location toggle is switched on: building a
    /// `CLLocationManager` and a nearest-station lookup on every open stalled
    /// the sheet's slide-up.
    @State private var locationManager: LocationManager?
    @State private var presentedLegalDocument: LegalDocument?
    @State private var showEndFreePreviewConfirmation = false
    @State private var isRestoring = false
    @State private var showAlertsSheet = false
    @State private var showRestoreAlert = false
    @State private var restoreAlertMessage = ""
    /// Seeded from the last open so the Push notifications row doesn't flip from
    /// "Off" to the preferences link mid slide-up on every reopen.
    @State private var pushNotificationAuthorization = SettingsView.lastKnownPushAuthorization
    private static var lastKnownPushAuthorization: UNAuthorizationStatus = .notDetermined
    @State private var isRequestingPushAuthorization = false
    @AppStorage("privacy.analyticsConsent") private var analyticsConsent = true
    @State private var supportMail: SupportMail?
    @State private var showLinesAndStations = false
    @State private var showBusRoutes = false
    #if DEBUG
    @State private var showResetForTestingConfirm = false
    #endif

    private var isPadLayout: Bool {
        usesWideShellLayout(horizontalSizeClass)
    }

    private var metrolinxLogoAssetName: String {
        colorScheme == .dark ? "Metrolinx_white" : "Metrolinx_black"
    }

    var body: some View {
        content
        // Settings is presented as its own sheet; it keeps a local paywall binding
        // so the paywall stacks on top of Settings. The chrome-level binding
        // (ShellMainTabChrome) handles launch + all other tabs.
        .shellCover(item: $entitlementManager.presentedPaywallSource,
                    onDismiss: ServiceAlertNotificationRouter.notifyPresenterReady) { source in
            ProPaywallView(source: source)
        }
        .shellSheet(item: $presentedLegalDocument) { document in
            LegalDocumentView(document: document)
                .presentationDetents(isPadLayout ? [.medium, .large] : [.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color.white)
        }
        .shellSheet(isPresented: $showLinesAndStations) {
            ShellPresentedContent(signpost: "open.linesAndStations", rows: 8) {
                LinesAndStationsSheet()
            }
                .presentationDragIndicator(.visible)
        }
        .shellSheet(isPresented: $showBusRoutes) {
            ShellPresentedContent(signpost: "open.busRoutes", rows: 8) {
                BusRoutesSheet()
            }
                .presentationDragIndicator(.visible)
        }
        .shellSheet(isPresented: $showAlertsSheet) {
            // Skeleton rows paint with the sheet; the inbox loads its own feed once mounted.
            ShellPresentedContent(signpost: "open.alertsInbox", rows: 6) {
                ShellAlertsView()
            }
                .presentationDragIndicator(.hidden)
                .presentationBackground(ShellTheme.sheetBackground)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
        .alert("Restore Purchases", isPresented: $showRestoreAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreAlertMessage)
        }
        .alert("End free preview?", isPresented: $showEndFreePreviewConfirmation) {
            Button("End free preview", role: .destructive) {
                Task {
                    await entitlementManager.endFreePreview()
                    entitlementManager.presentPaywall(source: .managePro, bypassSessionLimit: true)
                }
            }
            Button("Keep free preview", role: .cancel) {}
        } message: {
            Text("This ends your remaining free Pro access on this installation and cannot be undone. You can keep using the free features or purchase Pro through the App Store. Existing purchases are unaffected.")
        }
        .supportMailComposer(item: $supportMail)
        .task {
            await refreshPushNotificationAuthorization()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await entitlementManager.refreshEntitlements()
                await refreshPushNotificationAuthorization()
            }
        }
    }

    private var content: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if FeatureFlags.featureRequestsBoardEnabled {
                        featureRequestsSection
                    }
                    preferencesSection
                    transitSection
                    appAndDeviceSection
                    supportSection

                    #if DEBUG
                    developerSection
                    #endif

                    TimelineView(.periodic(from: .now, by: 60)) { _ in
                        subscriptionsSection
                    }

                    metrolinxFooter
                    analyticsSection
                }
                .padding(.top, 4)
                .padding(.bottom, bottomInset + 24)
            }
            // In the floating pane the list starts right under the header (close button +
            // title), with no extra status bar inset; the pane has no status bar to clear.
            .contentMargins(.top, usesFloatingPhonePane ? 118 : 0, for: .scrollContent)
            .ignoresSafeArea(.container, edges: usesFloatingPhonePane ? .top : [])
            .scrollIndicators(.hidden)
            .background(ShellTheme.sheetBackground)
            .onAppear {
                ShellOpenSignpost.endSettingsOpen()
            }
            .navigationDestination(for: SettingsDestination.self) { destination in
                destinationView(destination)
                    // Like Settings' own page in the floating pane: no status bar inset.
                    .ignoresSafeArea(.container, edges: usesFloatingPhonePane ? .top : [])
            }
            .shellPinnedHeader {
                if !usesFloatingPhonePane {
                    ShellSheetHeader(title: sheetTitle)
                }
            }
            // On the root page, not over the whole stack, so pages pushed from
            // Settings (Transit maps, App icon, …) don't show it on top of their own.
            .overlay(alignment: .top) {
                if usesFloatingPhonePane {
                    // The page sits below the status bar inset; the pane's header starts at its top.
                    floatingPaneHeader
                        .ignoresSafeArea(.container, edges: .top)
                }
            }
            .shellPaneNavigationContent()
            .toolbar(.hidden, for: .navigationBar)
        }
        .ignoresSafeArea(.container, edges: usesFloatingPhonePane ? .top : [])
        .tint(ShellTheme.accent)
    }

    private var floatingPaneHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if let paneClose {
                    ShellPaneCloseButton(action: paneClose)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 44)

            Text(LocalizedStringKey(sheetTitle))
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, ShellTheme.sheetHeaderBottomPadding)

            Color.clear.frame(height: ShellTheme.sheetHeaderFadeHeight)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, ShellTheme.sheetHeaderTopPadding)
        .background { ShellSheetChromeFadeBackground() }
    }

    private var usesFloatingPhonePane: Bool {
        usesWideLayout && UIDevice.current.userInterfaceIdiom == .phone && paneClose != nil
    }

    // MARK: - Sections (Matches reference UI)

    private var featureRequestsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Feedback & ideas", isFirst: true)
            settingsCard {
                navRow(icon: "lightbulb.fill", title: "Feature requests & ideas", destination: .featureRequests)
            }
        }
    }

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Preferences", isFirst: false)
            settingsCard {
                pushNotificationsRow
                cardDivider
                actionRow(icon: "tram", title: "Lines & stations") {
                    if !navigation.pushOntoPane(.linesAndStations) { showLinesAndStations = true }
                }
                cardDivider
                actionRow(icon: "bus", title: "Buses") {
                    if !navigation.pushOntoPane(.busRoutes) { showBusRoutes = true }
                }
                cardDivider
                SettingsObserving(AppIconManager.shared) { iconManager in
                    navRow(icon: "app.badge", title: "App icon", value: iconManager.currentIcon.displayName, destination: .appIcon)
                }
                cardDivider
                toggleRow(icon: "location", title: "Auto-select station", isOn: autoSwitchBinding)
                cardDivider
                toggleRow(icon: "mappin.and.ellipse", title: "Sort stations closest to me", isOn: nearbyStationsBinding)
            }
        }
    }

    private var proStatusText: String {
        if entitlementManager.isInGracePeriod {
            let days = entitlementManager.graceDaysRemaining
            return days == 1 ? String(localized: "1 day left") : String(localized: "\(days) days left")
        }
        if entitlementManager.hasLifetimePurchase { return String(localized: "Lifetime") }
        #if DEBUG
        if entitlementManager.debugGrantPro && entitlementManager.isProActive { return "Debug Pro" }
        #endif
        return entitlementManager.isProActive ? String(localized: "Subscribed") : String(localized: "Get Pro")
    }

    private var subscriptionsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Subscriptions & payments")
            settingsCard {
                if entitlementManager.isInGracePeriod {
                    cardRowContent(icon: "sparkles", title: "GO transit watch Pro") {
                        Text(proStatusText)
                            .font(.system(size: 15))
                            .foregroundStyle(ShellTheme.secondaryText)
                    }
                } else {
                    actionRow(
                        icon: "sparkles",
                        title: "GO transit watch Pro",
                        value: proStatusText
                    ) {
                        if entitlementManager.shouldShowManageSubscription, let url = entitlementManager.manageSubscriptionsURL {
                            openURL(url)
                        } else {
                            entitlementManager.presentPaywall(source: .managePro, bypassSessionLimit: true)
                        }
                    }
                }
                cardDivider
                actionRow(
                    icon: "arrow.uturn.backward",
                    title: "Restore purchase",
                    showChevron: false
                ) {
                    handleRestorePurchases()
                } trailingBadge: {
                    if isRestoring {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                }
                if entitlementManager.isInGracePeriod {
                    cardDivider
                    actionRow(icon: "clock", title: "End free preview", showChevron: false) {
                        showEndFreePreviewConfirmation = true
                    }
                }
            }
        }
    }

    private var transitSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Transit & travel")
            settingsCard {
                actionRow(icon: "exclamationmark.triangle", title: "Service alerts") {
                    if !navigation.pushOntoPane(.serviceAlertsInbox) { showAlertsSheet = true }
                } trailingBadge: {
                    SettingsUnreadAlertsBadge()
                }
                cardDivider
                navRow(icon: "map", title: "Transit maps", destination: .transitMaps)
            }
        }
    }

    private var appAndDeviceSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("App & device")
            settingsCard {
                appearanceRow
                cardDivider
                toggleRow(
                    icon: "photo",
                    title: "Station photo layout",
                    subtitle: "Try station photos and a continuous details page",
                    isOn: $settings.stationPhotoLayoutEnabled
                )
                cardDivider
                timeFormatRow
                cardDivider
                toggleRow(
                    icon: "iphone.radiowaves.left.and.right",
                    title: "Haptic feedback",
                    subtitle: "Tactile responses when interacting with trains and routes",
                    isOn: hapticsBinding
                )
                cardDivider
                toggleRow(
                    icon: "square.grid.2x2",
                    title: "Tab bar haptics",
                    subtitle: "Feel a tap when switching tabs",
                    isOn: navBarHapticsBinding
                )
                .disabled(!settings.hapticsEnabled)
                .opacity(settings.hapticsEnabled ? 1 : 0.4)
                cardDivider
                versionRow
            }
        }
    }

    private var supportSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Support & feedback")
            settingsCard {
                actionRow(icon: "star", title: String(localized: "Rate \(AppBranding.displayName)")) {
                    AppAnalytics.logEvent(.reviewLinkTapped(source: "settings"))
                    openURL(AppStoreReviewPromptCoordinator.appStoreWriteReviewURL)
                }
                cardDivider
                actionRow(icon: "questionmark.circle", title: "Terms & Support") {
                    openLegalDocument(.termsAndSupport)
                }
                cardDivider
                actionRow(icon: "megaphone", title: "Send us feedback") {
                    supportMail = SupportMail(
                        subject: "\(AppBranding.displayName) feedback",
                        prompt: "Hi Harry, here's my feedback or the issue I ran into:"
                    )
                }
                cardDivider
                actionRow(icon: "hand.raised", title: "Privacy policy") {
                    openLegalDocument(.privacyPolicy)
                }
                #if DEBUG
                cardDivider
                navRow(icon: "stethoscope", title: "Diagnostics", destination: .diagnostics)
                #endif
            }
        }
    }

    #if DEBUG
    private var developerSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Developer")
            settingsCard {
                navRow(icon: "rectangle.bottomthird.inset.filled", title: "Live Activity phases", destination: .liveActivityPhases)
                cardDivider
                navRow(icon: "list.bullet.rectangle", title: "Live Activity trace", destination: .liveActivityTrace)
                cardDivider
                toggleRow(
                    icon: "camera.fill",
                    title: "Hide GPU frame HUD",
                    subtitle: "For App Store screenshots (Settings → Developer HUD)",
                    isOn: $settings.debugSuppressMetalHUD
                )
                .onChange(of: settings.debugSuppressMetalHUD) { _, isOn in
                    if isOn { MetalPerformanceHUDSuppressor.reapplyIfNeeded() }
                }
                cardDivider
                toggleRow(
                    icon: "point.3.connected.trianglepath.dotted",
                    title: "Use legacy planners",
                    subtitle: "Union and bus transfer planners instead of RAPTOR",
                    isOn: $settings.debugUseLegacyPlanners
                )
                cardDivider
                toggleRow(icon: "lock", title: "Force free tier", isOn: $entitlementManager.debugForceFreeTier)
                cardDivider
                toggleRow(icon: "lock.open", title: "Grant Pro", isOn: $entitlementManager.debugGrantPro)
                cardDivider
                SettingsObserving(AdsManager.shared) { ads in
                    ForEach(AdPlacement.allCases) { placement in
                        toggleRow(
                            icon: "megaphone",
                            title: "Ads: \(placement.title)",
                            subtitle: placement == .departures ? "Free tier only — use Force free tier to preview" : nil,
                            isOn: Binding(
                                get: { ads.binding(for: placement) },
                                set: { ads.setPlacement(placement, enabled: $0) }
                            )
                        )
                        cardDivider
                    }
                }
                Button {
                    AdsManager.shared.presentAdInspector()
                } label: {
                    cardRowContent(icon: "magnifyingglass", title: "Ad Inspector", subtitle: "AdMob test-ad debugger") {
                        chevron
                    }
                }
                .buttonStyle(.plain)
                cardDivider
                SettingsObserving(NetworkMonitor.shared) { networkMonitor in
                    toggleRow(
                        icon: "wifi.slash",
                        title: "Simulate offline state",
                        subtitle: "Shows the floating red offline banner",
                        isOn: Binding(
                            get: { networkMonitor.debugSimulateOffline },
                            set: { networkMonitor.debugSimulateOffline = $0 }
                        )
                    )
                }
                cardDivider
                Button {
                    UserDefaults.standard.removeObject(forKey: AppSettings.routesSpotlightSeenKey)
                } label: {
                    cardRowContent(
                        icon: "sparkles.rectangle.stack",
                        title: "Replay Routes tour",
                        subtitle: "Shows the tour next time Routes is open"
                    ) {
                        chevron
                    }
                }
                .buttonStyle(.plain)
                cardDivider
                Button {
                    UserDefaults.standard.removeObject(forKey: UpdateReleaseFlow.busesTourKey)
                } label: {
                    cardRowContent(icon: "bus", title: "Replay Buses tour",
                                   subtitle: "Shows the tour next time Buses is open") { chevron }
                }
                .buttonStyle(.plain)
                cardDivider
                Button {
                    showResetForTestingConfirm = true
                } label: {
                    cardRowContent(
                        icon: "arrow.counterclockwise",
                        title: "Reset app for testing",
                        subtitle: "Erases all app data, then closes the app"
                    ) {
                        chevron
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .alert("Reset app for testing?", isPresented: $showResetForTestingConfirm) {
            Button("Reset", role: .destructive) { Task { await resetAppForTesting() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Ends Live Activities, clears notifications, and erases every setting, saved trip, cache and debug override, then closes the app. The next launch is a first run. App Store purchases stay with your Apple Account.\n\niOS won't let the app re-ask for Location or Notifications once you've answered. Reset those under Settings → \(AppBranding.displayName), or on Simulator run: xcrun simctl privacy <device> reset all <bundle-id>.")
        }
    }

    /// DEBUG: erase everything the app and its extensions persist, so the next launch
    /// is a true first run. The app closes afterwards because singletons still hold the
    /// old state in memory and would write it straight back. System permission prompts
    /// can only be re-armed by the user (iOS Settings) or `simctl privacy reset`.
    private func resetAppForTesting() async {
        await TrainTrackingManager.shared.stopTracking()
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
        URLCache.shared.removeAllCachedResponses()

        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        // The App Group suite holds settings, saved trips and entitlement overrides shared with the widgets.
        SharedDefaults.userDefaults().removePersistentDomain(forName: SharedDefaults.appGroupID)
        UserDefaults.standard.synchronize()
        SharedDefaults.userDefaults().synchronize()

        let fileManager = FileManager.default
        var foldersToEmpty = [URL(fileURLWithPath: NSTemporaryDirectory())]
        for directory: FileManager.SearchPathDirectory in [.cachesDirectory, .applicationSupportDirectory, .documentDirectory] {
            foldersToEmpty += fileManager.urls(for: directory, in: .userDomainMask)
        }
        if let group = fileManager.containerURL(forSecurityApplicationGroupIdentifier: SharedDefaults.appGroupID) {
            // Everything except Library/Preferences, which the defaults calls above own.
            foldersToEmpty.append(group)
            foldersToEmpty.append(group.appendingPathComponent("Library/Caches"))
            foldersToEmpty.append(group.appendingPathComponent("Library/Application Support"))
        }
        for folder in foldersToEmpty {
            for item in (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where item.lastPathComponent != "Library" {
                try? fileManager.removeItem(at: item)
            }
        }

        WidgetCenter.shared.reloadAllTimelines()
        exit(0)
    }
    #endif

    // MARK: - Card Building Blocks (Matches reference UI)

    private func sectionTitle(_ text: String, isFirst: Bool = false) -> some View {
        Text(LocalizedStringKey(text))
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(ShellTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, isFirst ? 6 : 22)
            .padding(.bottom, 8)
    }

    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var cardDivider: some View {
        Rectangle()
            .fill(ShellTheme.cardBorder)
            .frame(height: 0.5)
            .frame(maxWidth: .infinity)
            .padding(.leading, 54)
    }

    private func cardRowContent<Trailing: View>(
        icon: String,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 24, height: 24, alignment: .center)

            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(ShellTheme.primaryText)
                if let subtitle {
                    Text(LocalizedStringKey(subtitle))
                        .font(.system(size: 13))
                        .foregroundStyle(ShellTheme.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            trailing()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(ShellTheme.tertiaryText)
    }

    private var pushNotificationsAreEnabled: Bool {
        switch pushNotificationAuthorization {
        case .authorized, .provisional, .ephemeral:
            return true
        default:
            return false
        }
    }

    private var pushNotificationsStatusLabel: String {
        pushNotificationsAreEnabled ? String(localized: "On") : String(localized: "Off")
    }

    @ViewBuilder
    private var pushNotificationsRow: some View {
        if pushNotificationsAreEnabled {
            navRow(icon: "bell", title: "Push notifications", value: pushNotificationsStatusLabel, destination: .notifications)
        } else {
            Menu {
                switch pushNotificationAuthorization {
                case .notDetermined:
                    Button {
                        Task { await enablePushNotificationsFromSettings() }
                    } label: {
                        Label("Turn on notifications", systemImage: "bell.badge.fill")
                    }
                    .disabled(isRequestingPushAuthorization)
                case .denied:
                    Button {
                        openIOSNotificationSettings()
                    } label: {
                        Label("Open Settings to turn on", systemImage: "gearshape")
                    }
                default:
                    Button {
                        openIOSNotificationSettings()
                    } label: {
                        Label("Open Settings", systemImage: "gearshape")
                    }
                }
            } label: {
                cardRowContent(icon: "bell", title: "Push notifications") {
                    HStack(spacing: 6) {
                        if isRequestingPushAuthorization {
                            ProgressView()
                        } else {
                            Text(pushNotificationsStatusLabel)
                                .font(.system(size: 15))
                                .foregroundStyle(ShellTheme.secondaryText)
                        }
                        chevron
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    @MainActor
    /// In the wide layout, opens on top of Settings in the pane; elsewhere as a sheet.
    private func openLegalDocument(_ document: LegalDocument) {
        if !navigation.pushOntoPane(.legalDocument(document)) { presentedLegalDocument = document }
    }

    private func refreshPushNotificationAuthorization() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        Self.lastKnownPushAuthorization = status
        if pushNotificationAuthorization != status { pushNotificationAuthorization = status }
    }

    @MainActor
    private func enablePushNotificationsFromSettings() async {
        isRequestingPushAuthorization = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        await refreshPushNotificationAuthorization()
        FavouriteAlertPushManager.shared.refreshRegistration()
        isRequestingPushAuthorization = false
    }

    private func openIOSNotificationSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        openURL(url)
    }

    @ViewBuilder
    private func destinationView(_ destination: SettingsDestination) -> some View {
        switch destination {
        case .featureRequests: FeatureRequestsView()
        case .appIcon: AppIconSelectionView()
        case .notifications: NotificationPreferencesView()
        case .transitMaps: TransitMapsListView()
        #if DEBUG
        case .diagnostics: DiagnosticsView()
        case .liveActivityPhases: LiveActivityDebugPhasesView()
        case .liveActivityTrace: LiveActivityDebugTraceView()
        #endif
        }
    }

    /// Value-based so destination pages are only built when pushed, not on every open.
    private func navRow(
        icon: String,
        title: String,
        value: String? = nil,
        destination: SettingsDestination
    ) -> some View {
        NavigationLink(value: destination) {
            cardRowContent(icon: icon, title: title) {
                HStack(spacing: 6) {
                    if let value {
                        Text(value)
                            .font(.system(size: 15))
                            .foregroundStyle(ShellTheme.secondaryText)
                    }
                    chevron
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func actionRow<Badge: View>(
        icon: String,
        title: String,
        value: String? = nil,
        showChevron: Bool = true,
        action: @escaping () -> Void,
        @ViewBuilder trailingBadge: () -> Badge
    ) -> some View {
        Button(action: action) {
            cardRowContent(icon: icon, title: title) {
                HStack(spacing: 6) {
                    trailingBadge()
                    if let value {
                        Text(value)
                            .font(.system(size: 15))
                            .foregroundStyle(ShellTheme.secondaryText)
                    }
                    if showChevron {
                        chevron
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func actionRow(
        icon: String,
        title: String,
        value: String? = nil,
        showChevron: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        actionRow(icon: icon, title: title, value: value, showChevron: showChevron, action: action) {
            EmptyView()
        }
    }

    private func toggleRow(
        icon: String,
        title: String,
        subtitle: String? = nil,
        isOn: Binding<Bool>
    ) -> some View {
        cardRowContent(icon: icon, title: title, subtitle: subtitle) {
            Toggle("", isOn: isOn)
                .labelsHidden()
                .fixedSize()
                .tint(ShellTheme.accent)
        }
    }

    private var appearanceRow: some View {
        Menu {
            ForEach(AppSettings.AppAppearance.allCases) { option in
                Button {
                    ShellHaptics.heavyImpact()
                    settings.appearance = option
                } label: {
                    if settings.appearance == option {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            cardRowContent(icon: "sun.max", title: "Appearance") {
                HStack(spacing: 6) {
                    Text(settings.appearance.title)
                        .font(.system(size: 15))
                        .foregroundStyle(ShellTheme.secondaryText)
                    chevron
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var timeFormatRow: some View {
        Menu {
            ForEach(AppSettings.TimeFormat.allCases) { format in
                Button {
                    ShellHaptics.heavyImpact()
                    settings.timeFormat = format
                } label: {
                    if settings.timeFormat == format {
                        Label("\(format.title) (\(format.sample))", systemImage: "checkmark")
                    } else {
                        Text("\(format.title) (\(format.sample))")
                    }
                }
            }
        } label: {
            cardRowContent(icon: "clock", title: "Time format") {
                HStack(spacing: 6) {
                    Text(settings.timeFormat.title)
                        .font(.system(size: 15))
                        .foregroundStyle(ShellTheme.secondaryText)
                    chevron
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var versionRow: some View {
        Button {
            UIPasteboard.general.string = "\(AppBranding.displayName) \(AppBranding.versionAndBuild)"
            ShellHaptics.heavyImpact()
        } label: {
            cardRowContent(icon: "info.circle", title: "Version") {
                Text(AppBranding.versionAndBuild)
                    .font(.system(size: 15))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                UIPasteboard.general.string = "\(AppBranding.displayName) \(AppBranding.versionAndBuild)"
            } label: {
                Label("Copy Version", systemImage: "doc.on.doc")
            }
        }
    }

    private var metrolinxFooter: some View {
        VStack(alignment: .center, spacing: 14) {
            HStack(spacing: 20) {
                GOTransitLogoImage(height: 28)
                Image(metrolinxLogoAssetName)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 140, maxHeight: 32)
            }
            .frame(maxWidth: .infinity)

            Text("Transit data provided by Metrolinx Open Data. GO Transit schedules, departures, and service information are sourced from Metrolinx APIs.")
                .font(.footnote)
                .foregroundStyle(ShellTheme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.top, 24)
    }

    private var analyticsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Privacy")
            settingsCard {
                toggleRow(
                    icon: "chart.bar.xaxis",
                    title: "Share usage analytics",
                    subtitle: "Share anonymous screen views, feature events, and session replays to help improve the app. Never used for ads. Turn off anytime.",
                    isOn: $analyticsConsent
                )
                .onChange(of: analyticsConsent) { _, enabled in
                    AppAnalytics.setConsent(enabled)
                }
            }
        }
    }

    private var autoSwitchBinding: Binding<Bool> {
        Binding(
            get: { settings.allowAutoSwitchFromStation && entitlementManager.hasAccess(to: .autoStation) },
            set: { newValue in
                // Auto-select nearest station is a Pro feature — free riders get the paywall.
                if newValue, !entitlementManager.hasAccess(to: .autoStation) {
                    entitlementManager.presentPaywall(source: .autoStation, bypassSessionLimit: true)
                    return
                }
                settings.allowAutoSwitchFromStation = newValue
                if newValue {
                    requestLocation()
                }
            }
        )
    }

    private func requestLocation() {
        let manager = locationManager ?? LocationManager()
        locationManager = manager
        manager.requestLocationIfNeeded()
    }

    private var nearbyStationsBinding: Binding<Bool> {
        Binding(
            get: { settings.preferNearbyStations },
            set: { newValue in
                settings.preferNearbyStations = newValue
                if newValue {
                    requestLocation()
                }
            }
        )
    }

    private var hapticsBinding: Binding<Bool> {
        Binding(
            get: { settings.hapticsEnabled },
            set: { newValue in
                settings.hapticsEnabled = newValue
                if newValue {
                    ShellHaptics.mediumImpact()
                }
            }
        )
    }

    private var navBarHapticsBinding: Binding<Bool> {
        Binding(
            get: { settings.navBarHapticsEnabled },
            set: { newValue in
                settings.navBarHapticsEnabled = newValue
                if newValue {
                    ShellHaptics.heavyImpact()
                }
            }
        )
    }

    private func handleRestorePurchases() {
        guard !isRestoring else { return }
        Task {
            isRestoring = true
            let result = await entitlementManager.restorePurchases()
            isRestoring = false
            switch result {
            case .success:
                restoreAlertMessage = String(localized: "Purchases restored successfully.")
            case .failure(let error):
                restoreAlertMessage = error.localizedDescription
            }
            showRestoreAlert = true
        }
    }
}

private enum SettingsDestination: Hashable {
    case featureRequests, appIcon, notifications, transitMaps
    #if DEBUG
    case diagnostics, liveActivityPhases, liveActivityTrace
    #endif
}

/// Observes one shared object so only the rows inside redraw when it publishes,
/// instead of the whole Settings sheet.
private struct SettingsObserving<Object: ObservableObject, Content: View>: View {
    @ObservedObject private var object: Object
    private let content: (Object) -> Content

    init(_ object: Object, @ViewBuilder content: @escaping (Object) -> Content) {
        self.object = object
        self.content = content
    }

    var body: some View { content(object) }
}

/// Observes the alerts feed on its own so feed updates redraw only the badge, not Settings.
/// The count comes from the feed pulled at launch and on each return to the foreground.
private struct SettingsUnreadAlertsBadge: View {
    @EnvironmentObject private var alertsViewModel: AlertsViewModel

    var body: some View {
        let unreadCount = alertsViewModel.unreadAlertCount
        if unreadCount > 0 {
            Text(unreadCount > 99 ? "99+" : String(unreadCount))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .frame(minWidth: 20, minHeight: 20)
                .background(ShellTheme.lateFill, in: Capsule())
                .accessibilityLabel("\(unreadCount) unread service alerts")
        }
    }
}

private struct AppearanceCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
