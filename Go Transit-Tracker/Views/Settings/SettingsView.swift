//
//  SettingsView.swift
//  Grouped settings on ink, with a lime GO Train Watch Pro row.
//  Alerts card: latest alert preview (2-line body), posted time + View all,
//  unread indicated by count — no header dot.
//

import SwiftUI
import UIKit
import UserNotifications

struct SettingsView: View {
    var sheetTitle: String = "Settings"

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var alertsViewModel: AlertsViewModel
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.shellBottomInset) private var bottomInset
    @StateObject private var locationManager = LocationManager()
    @ObservedObject private var iconManager = AppIconManager.shared
    @ObservedObject private var networkMonitor = NetworkMonitor.shared
    @State private var presentedLegalDocument: LegalDocument?
    @State private var showAlertsSheet = false
    @State private var isRestoring = false
    @State private var showRestoreAlert = false
    @State private var restoreAlertMessage = ""
    #if DEBUG
    @State private var showResetForTestingConfirm = false
    #endif

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    private var metrolinxLogoAssetName: String {
        colorScheme == .dark ? "Metrolinx_white" : "Metrolinx_black"
    }

    var body: some View {
        content
        // Settings is presented as its own sheet; it keeps a local paywall binding
        // so the paywall stacks on top of Settings. The chrome-level binding
        // (ShellMainTabChrome) handles launch + all other tabs.
        .sheet(item: $entitlementManager.presentedPaywallSource) { source in
            ProPaywallView(source: source)
                .presentationDetents(isPadLayout ? [.large] : [.fraction(0.95)])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $presentedLegalDocument) { document in
            LegalDocumentView(document: document)
                .presentationDetents(isPadLayout ? [.medium, .large] : [.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color.white)
        }
        .sheet(isPresented: $showAlertsSheet) {
            ShellAlertsView()
                .presentationDragIndicator(.hidden)
                .presentationBackground(ShellTheme.sheetBackground)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
        .alert("Restore Purchases", isPresented: $showRestoreAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreAlertMessage)
        }
        .task { await AlertsFeed.ensureLoaded() }
    }

    private var content: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    featureRequestsSection
                    preferencesSection
                    transitSection
                    appAndDeviceSection
                    supportSection

                    #if DEBUG
                    developerSection
                    #endif

                    subscriptionsSection

                    metrolinxFooter
                    versionFooter
                }
                .padding(.top, 4)
                .padding(.bottom, bottomInset + 24)
            }
            .scrollIndicators(.hidden)
            .background(ShellTheme.sheetBackground)
            .shellPinnedHeader {
                ShellSheetHeader(title: sheetTitle)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(ShellTheme.accent)
    }

    // MARK: - Sections (Matches reference UI)

    private var featureRequestsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Feedback & ideas", isFirst: true)
            settingsCard {
                navRow(icon: "lightbulb.fill", title: "Feature requests & ideas") {
                    FeatureRequestsView()
                }
            }
        }
    }

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Preferences", isFirst: false)
            settingsCard {
                navRow(icon: "bell", title: "Push notifications", value: "On") {
                    NotificationPreferencesView()
                }
                cardDivider
                navRow(icon: "app.badge", title: "App icon", value: iconManager.currentIcon.displayName) {
                    AppIconSelectionView()
                }
                cardDivider
                toggleRow(icon: "location", title: "Auto-select station", isOn: autoSwitchBinding)
                cardDivider
                toggleRow(icon: "mappin.and.ellipse", title: "Sort stations closest to me", isOn: nearbyStationsBinding)
            }
        }
    }

    private var subscriptionsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Subscriptions & payments")
            settingsCard {
                actionRow(
                    icon: "sparkles",
                    title: "GO Train Watch Pro",
                    value: entitlementManager.isProActive ? "Active" : "Get Pro"
                ) {
                    if entitlementManager.isProActive, let url = entitlementManager.manageSubscriptionsURL {
                        openURL(url)
                    } else {
                        entitlementManager.presentPaywall(source: .managePro, bypassSessionLimit: true)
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
            }
        }
    }

    private var transitSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Transit & travel")
            settingsCard {
                actionRow(icon: "exclamationmark.triangle", title: "Service alerts") {
                    showAlertsSheet = true
                } trailingBadge: {
                    if alertsUnread {
                        Circle()
                            .fill(ShellTheme.late)
                            .frame(width: 8, height: 8)
                    }
                }
                cardDivider
                navRow(icon: "map", title: "Transit maps") {
                    TransitMapsListView()
                }
                cardDivider
                navRow(icon: "wallet.pass", title: "Passport") {
                    PassportV2View(showsBackButton: true)
                }
                cardDivider
                navRow(icon: "clock.badge.checkmark", title: "Trip reminders") {
                    SavedRemindersView(reminderManager: ReminderManager.shared)
                }
            }
        }
    }

    private var appAndDeviceSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("App & device")
            settingsCard {
                appearanceRow
                cardDivider
                timeFormatRow
                cardDivider
                toggleRow(
                    icon: "iphone.radiowaves.left.and.right",
                    title: "Haptic feedback",
                    subtitle: "Tactile responses when interacting with trains, tabs, and routes",
                    isOn: hapticsBinding
                )
                cardDivider
                versionRow
            }
        }
    }

    private var supportSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Support & feedback")
            settingsCard {
                actionRow(icon: "questionmark.circle", title: "Terms & Support") {
                    presentedLegalDocument = .termsAndSupport
                }
                cardDivider
                actionRow(icon: "megaphone", title: "Send us feedback") {
                    openContactEmail()
                }
                cardDivider
                actionRow(icon: "hand.raised", title: "Privacy policy") {
                    presentedLegalDocument = .privacyPolicy
                }
                cardDivider
                navRow(icon: "stethoscope", title: "Diagnostics") {
                    DiagnosticsView()
                }
            }
        }
    }

    #if DEBUG
    private var developerSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Developer")
            settingsCard {
                navRow(icon: "rectangle.bottomthird.inset.filled", title: "Live Activity phases") {
                    LiveActivityDebugPhasesView()
                }
                cardDivider
                navRow(icon: "list.bullet.rectangle", title: "Live Activity trace") {
                    LiveActivityDebugTraceView()
                }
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
                toggleRow(icon: "lock", title: "Force free tier", isOn: $entitlementManager.debugForceFreeTier)
                cardDivider
                toggleRow(icon: "lock.open", title: "Grant Pro", isOn: $entitlementManager.debugGrantPro)
                cardDivider
                toggleRow(
                    icon: "wifi.slash",
                    title: "Simulate offline state",
                    subtitle: "Shows the floating red offline banner",
                    isOn: $networkMonitor.debugSimulateOffline
                )
                cardDivider
                Button {
                    showResetForTestingConfirm = true
                } label: {
                    cardRowContent(
                        icon: "arrow.counterclockwise",
                        title: "Reset app for testing",
                        subtitle: "Re-runs onboarding and clears favourites & caches"
                    ) {
                        chevron
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .alert("Reset app for testing?", isPresented: $showResetForTestingConfirm) {
            Button("Reset", role: .destructive) { resetAppForTesting() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Restarts onboarding and clears favourites, the saved route, and cached catalogs/alerts.\n\niOS won't let the app re-ask for Location or Notifications once you've answered — reset those under Settings → \(AppBranding.displayName), or on Simulator run: xcrun simctl privacy <device> reset all <bundle-id>.")
        }
    }

    /// DEBUG: wipe onboarding-owned state + data caches so the whole first-run flow
    /// can be re-tested. System permission prompts can only be re-armed by the user
    /// (iOS Settings) or via `simctl privacy reset` on Simulator.
    private func resetAppForTesting() {
        settings.resetOnboardingForDebug()
        AppStoreReviewPromptCoordinator.shared.resetForDebug()
        let defaults = SharedDefaults.userDefaults()
        defaults.removeObject(forKey: "station.catalog.cache.v1")
        defaults.removeObject(forKey: SharedDefaults.stopSearchCatalogCacheKey)
        defaults.removeObject(forKey: "alerts.pushAcknowledged.v1")
        defaults.removeObject(forKey: "alerts.feedFingerprints.v1")
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
    #endif

    // MARK: - Card Building Blocks (Matches reference UI)

    private func sectionTitle(_ text: String, isFirst: Bool = false) -> some View {
        Text(text)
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
                Text(title)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(ShellTheme.primaryText)
                if let subtitle {
                    Text(subtitle)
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

    private func navRow<Destination: View>(
        icon: String,
        title: String,
        value: String? = nil,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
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

    private var versionFooter: some View {
        Text("\(AppBranding.displayName) \(AppBranding.versionAndBuild)")
            .font(.footnote)
            .foregroundStyle(ShellTheme.tertiaryText)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 16)
    }

    private var alertsUnread: Bool {
        guard let top = alertsViewModel.sortedAlerts.first else { return false }
        return alertsViewModel.isUnread(top, since: SharedDefaults.lastAlertsOpenedAt)
    }

    private var autoSwitchBinding: Binding<Bool> {
        Binding(
            get: { settings.allowAutoSwitchFromStation },
            set: { newValue in
                settings.allowAutoSwitchFromStation = newValue
                if newValue {
                    locationManager.requestLocationIfNeeded()
                }
            }
        )
    }

    private var nearbyStationsBinding: Binding<Bool> {
        Binding(
            get: { settings.preferNearbyStations },
            set: { newValue in
                settings.preferNearbyStations = newValue
                if newValue {
                    locationManager.requestLocationIfNeeded()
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

    private func handleRestorePurchases() {
        guard !isRestoring else { return }
        Task {
            isRestoring = true
            let result = await entitlementManager.restorePurchases()
            isRestoring = false
            switch result {
            case .success:
                restoreAlertMessage = "Purchases restored successfully."
            case .failure(let error):
                restoreAlertMessage = error.localizedDescription
            }
            showRestoreAlert = true
        }
    }

    private func openContactEmail() {
        let info = supportEmailContext()
        let subject = "\(AppBranding.displayName) Support"
        let body = """
        Hi Harry,

        I need help with:


        ---
        App Version: \(info.appVersion)
        Build: \(info.buildNumber)
        Bundle ID: \(info.bundleIdentifier)
        Device: \(info.deviceModel)
        iOS: \(info.systemVersion)
        """

        let subjectEncoded = subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? subject
        let bodyEncoded = body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? body

        guard let url = URL(string: "mailto:harryux@outlook.com?subject=\(subjectEncoded)&body=\(bodyEncoded)") else {
            return
        }

        openURL(url)
    }

    private func supportEmailContext() -> SupportEmailContext {
        let bundle = Bundle.main
        let bundleID = bundle.bundleIdentifier ?? "Unknown"
        let device = UIDevice.current

        return SupportEmailContext(
            appVersion: AppBranding.appVersion,
            buildNumber: AppBranding.buildNumber,
            bundleIdentifier: bundleID,
            deviceModel: device.model,
            systemVersion: device.systemVersion
        )
    }
}

struct SavedRemindersView: View {
    @ObservedObject var reminderManager: ReminderManager
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: "Trip reminders")

            List {
                if !entitlementManager.hasAccess(to: .reminders) {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("GO Train Watch Pro unlocks new trip reminders.")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(ShellTheme.primaryText)
                            Text("Your existing reminders stay visible, but creating new ones now requires Pro.")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(ShellTheme.secondaryText)
                            Button("Unlock GO Train Watch Pro") {
                                entitlementManager.presentPaywall(source: .reminders)
                            }
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(ShellTheme.accent)
                        }
                        .padding(.vertical, 6)
                        .listRowBackground(ShellTheme.cardBackground)
                    }
                }

                if reminderManager.pendingReminders.isEmpty {
                    ContentUnavailableView(
                        "No Active Reminders",
                        systemImage: "bell.slash",
                        description: Text("Use the bell action, swipe a trip card, or long press a service in Schedule or Union to create one.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(reminderManager.pendingReminders) { reminder in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(reminder.payload.routeLabel)
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(ShellTheme.primaryText)
                                    Text("Departs \(reminder.payload.departureDate.formattedTransitTime(using: settings.timeFormat))")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(ShellTheme.secondaryText)
                                }
                                Spacer()
                                if reminder.ownsLiveActivity {
                                    Text("Live")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(ShellTheme.accent)
                                        .clipShape(Capsule())
                                }
                            }

                            HStack(spacing: 8) {
                                Text("Reminder: \(reminder.leadMinutes) min before")
                                if let raw = reminder.payload.platformText,
                                   let platform = ShellPlatformChip.displayLabel(raw) {
                                    Text(platform)
                                }
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ShellTheme.secondaryText)

                            Text("Fires \(relativeFireText(reminder.fireDate))")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(ShellTheme.accent)
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(ShellTheme.cardBackground)
                        .swipeActions {
                            Button(role: .destructive) {
                                Task {
                                    await reminderManager.cancelReminder(id: reminder.id)
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .background(ShellTheme.sheetBackground)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            reminderManager.cleanupExpiredReminders()
        }
    }

    private func relativeFireText(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

private struct SupportEmailContext {
    let appVersion: String
    let buildNumber: String
    let bundleIdentifier: String
    let deviceModel: String
    let systemVersion: String
}

private struct AlertsBanner: View {
    @ObservedObject var viewModel: AlertsViewModel

    private var topAlert: ServiceAlert? {
        viewModel.sortedAlerts.first
    }

    private var lastOpenedAt: Date? {
        SharedDefaults.lastAlertsOpenedAt
    }

    private var isUnread: Bool {
        guard let topAlert else { return false }
        return viewModel.isUnread(topAlert, since: lastOpenedAt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            alertHeaderRow

            if viewModel.isLoading {
                Text("Loading alerts…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.paper.opacity(0.55))
            } else if let alert = topAlert {
                Text(alert.alertTitle ?? "Service alert")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.paper)
                    .lineLimit(2)

                if !alertBody(for: alert).isEmpty {
                    Text(alertBody(for: alert))
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(Color.paper.opacity(0.55))
                        .lineLimit(2)
                }
            } else {
                Text("All clear")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.paper)

                Text("No active service alerts")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Color.paper.opacity(0.55))
                    .lineLimit(2)
            }

            HStack(alignment: .center, spacing: 8) {
                if let alert = topAlert, !alert.relativeTimestamp.isEmpty {
                    Text(alert.relativeTimestamp)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.paper.opacity(0.38))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Text("View all")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.lime)
            }
            .accessibilityHidden(true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.paper.opacity(0.06), lineWidth: 1)
        }
        .accessibilityHint(accessibilityCardHint)
        .accessibilityLabel(accessibilityCardLabel)
    }

    private var alertHeaderRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.orange)

            Text("Alert")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.55))

            Spacer(minLength: 8)

            if viewModel.isLoading {
                ProgressView()
                    .tint(Color.lime)
                    .scaleEffect(0.85)
            } else if viewModel.allAlerts.count > 1 {
                Text("\(viewModel.allAlerts.count) updates")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.paper.opacity(0.55))
            }
        }
    }

    private func alertBody(for alert: ServiceAlert) -> String {
        let preview = alert.previewBody.trimmingCharacters(in: .whitespacesAndNewlines)
        if !preview.isEmpty { return preview }
        return alert.alertDescription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var accessibilityCardLabel: String {
        if viewModel.isLoading {
            return "Alerts, loading"
        }
        guard let alert = topAlert else {
            return "Alerts, all clear"
        }
        var parts = ["Alerts", alert.alertTitle ?? "Service alert"]
        let body = alertBody(for: alert)
        if !body.isEmpty { parts.append(body) }
        if !alert.relativeTimestamp.isEmpty { parts.append(alert.relativeTimestamp) }
        if isUnread { parts.append("Unread") }
        return parts.joined(separator: ", ")
    }

    private var accessibilityCardHint: String {
        "Opens all alerts"
    }
}

private struct AppearanceCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

