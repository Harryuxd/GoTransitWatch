//
//  SettingsView.swift
//  Grouped settings on ink, with a lime GO Rider Pro row.
//  Alerts card: latest alert preview (2-line body), posted time + View all,
//  unread indicated by count — no header dot.
//

import SwiftUI
import UIKit

struct SettingsView: View {
    /// When true, render inside the V2 shell with a `ShellSheetHeader` + white
    /// background instead of the standard large navigation title.
    var embedded: Bool = false

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var alertsViewModel = AlertsViewModel()
    @StateObject private var locationManager = LocationManager()
    @State private var presentedLegalDocument: LegalDocument?
    @State private var showAlertsSheet = false
    @State private var showAlertsDestination = false

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    private var metrolinxLogoAssetName: String {
        colorScheme == .dark ? "Metrolinx_white" : "Metrolinx_black"
    }

    var body: some View {
        content
        .sheet(item: $entitlementManager.presentedPaywallSource) { source in
            ProPaywallView(source: source)
                .presentationDetents(isPadLayout ? [.large] : [.fraction(0.95)])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $presentedLegalDocument) { document in
            LegalDocumentView(document: document)
                .presentationDetents(isPadLayout ? [.medium, .large] : [.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showAlertsSheet) {
            if embedded {
                ShellAlertsView()
                    .presentationDragIndicator(.hidden)
                    .presentationBackground(ShellTheme.sheetBackground)
                    .presentationCornerRadius(ShellTheme.sheetCornerRadius)
            } else {
                AlertsView()
                    .presentationDetents(isPadLayout ? [.large] : [.fraction(0.95)])
                    .presentationDragIndicator(.visible)
            }
        }
        .task { await alertsViewModel.loadAlerts() }
    }

    @ViewBuilder
    private var content: some View {
        if embedded {
            NavigationStack {
                ScrollView {
                    embeddedSettings
                        .padding(.bottom, ShellTheme.chromeInset)
                }
                .scrollIndicators(.hidden)
                .background(ShellTheme.sheetBackground)
                .shellPinnedHeader {
                    ShellSheetHeader(title: "Settings")
                }
                .navigationDestination(isPresented: $showAlertsDestination) {
                    AlertsView(showsNavigationContainer: false)
                }
                .toolbar(.hidden, for: .navigationBar)
                .background(ShellTheme.sheetBackground)
            }
            .tint(ShellTheme.accent)
        } else {
            NavigationStack {
                formContainer
                    .navigationTitle("Settings")
                    .navigationDestination(isPresented: $showAlertsDestination) {
                        AlertsView(showsNavigationContainer: false)
                    }
            }
        }
    }

    @ViewBuilder
    private var formContainer: some View {
        if isPadLayout {
            HStack {
                Spacer(minLength: 0)
                settingsForm
                    .frame(maxWidth: 640, maxHeight: .infinity, alignment: .top)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
        } else {
            settingsForm
        }
    }

    /// Flighty-style Pro entry pinned to the top of the embedded settings list.
    private var proHeaderRow: some View {
        Button {
            if entitlementManager.isProActive, let url = entitlementManager.manageSubscriptionsURL {
                openURL(url)
            } else {
                entitlementManager.presentPaywall(source: .managePro, bypassSessionLimit: true)
            }
        } label: {
            HStack(spacing: 12) {
                Text("PRO")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(ShellTheme.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(ShellTheme.accentSoft, in: Capsule())
                VStack(alignment: .leading, spacing: 2) {
                    Text("GO Rider Pro")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ShellTheme.accent)
                    Text(entitlementManager.isProActive ? "Manage your subscription" : "Plans for every rider")
                        .font(.system(size: 13))
                        .foregroundStyle(ShellTheme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Embedded (V2, Flighty-style) settings

    private var embeddedSettings: some View {
        VStack(spacing: 0) {
            // Pro promo pinned to the top, framed by hairlines.
            fullDivider
            proHeaderRow
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.vertical, 16)
            fullDivider

            // Appearance — bare cards, black ring on selection.
            settingsSectionHeader("Appearance")
            appearancePickerLight

            settingsGroup("Alerts") {
                alertsRow
            }

            settingsGroup("Departures") {
                toggleRow(icon: "location.fill", title: "Set FROM to nearest station", isOn: autoSwitchBinding)
                insetDivider
                toggleRow(icon: "arrow.clockwise", title: "Keep live departures updating", isOn: $settings.autoRefreshDepartures)
            }

            settingsGroup("Stations") {
                toggleRow(icon: "mappin.and.ellipse", title: "Show nearby stations first", isOn: nearbyStationsBinding)
            }

            settingsGroup("Time") {
                timeFormatRow
            }

            settingsGroup("Reminders") {
                navRow(icon: "bell.badge", title: "Trip Reminders") {
                    SavedRemindersView(reminderManager: ReminderManager.shared)
                }
                insetDivider
                navRow(icon: "calendar.badge.clock", title: "Commute routine") {
                    CommuteRoutineSettingsView()
                }
            }

            settingsGroup("Privacy & Legal") {
                actionRow(icon: "hand.raised", title: "Privacy Policy") {
                    presentedLegalDocument = .privacyPolicy
                }
                insetDivider
                actionRow(icon: "doc.text", title: "Terms & Support") {
                    presentedLegalDocument = .termsAndSupport
                }
                insetDivider
                actionRow(icon: "envelope", title: "Contact Us") {
                    openContactEmail()
                }
            }

            #if DEBUG
            settingsGroup("Developer") {
                navRow(icon: "rectangle.bottomthird.inset.filled", title: "Live Activity phases") {
                    LiveActivityDebugPhasesView()
                }
                insetDivider
                actionRow(icon: "arrow.counterclockwise", title: "Replay onboarding") {
                    settings.resetOnboardingForDebug()
                }
                insetDivider
                toggleRow(icon: "map", title: "Transit V2 shell", isOn: $settings.useTransitV2Shell)
            }
            #endif

            metrolinxFooter
        }
    }

    // MARK: Embedded building blocks

    private var fullDivider: some View {
        Rectangle()
            .fill(ShellTheme.cardBorder)
            .frame(height: 0.5)
            .frame(maxWidth: .infinity)
    }

    /// Divider inset so it starts after the icon column, aligning with the title.
    private var insetDivider: some View {
        Rectangle()
            .fill(ShellTheme.cardBorder)
            .frame(height: 0.5)
            .frame(maxWidth: .infinity)
            .padding(.leading, ShellTheme.horizontalPadding + 40)
    }

    private func settingsSectionHeader(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 13, weight: .semibold))
            .tracking(0.4)
            .foregroundStyle(ShellTheme.tertiaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.top, 26)
            .padding(.bottom, 8)
    }

    /// A titled group: uppercase header + full-width hairlines top and bottom.
    private func settingsGroup<Content: View>(_ title: String, @ViewBuilder _ rows: () -> Content) -> some View {
        VStack(spacing: 0) {
            settingsSectionHeader(title)
            fullDivider
            rows()
            fullDivider
        }
    }

    private func rowContent<Trailing: View>(
        icon: String,
        title: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 26, height: 26, alignment: .center)
            Text(title)
                .font(.system(size: 17))
                .foregroundStyle(ShellTheme.primaryText)
                .lineLimit(1)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(ShellTheme.tertiaryText)
    }

    private func actionRow(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            rowContent(icon: icon, title: title) { chevron }
        }
        .buttonStyle(.plain)
    }

    private func navRow<Destination: View>(
        icon: String,
        title: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            rowContent(icon: icon, title: title) { chevron }
        }
        .buttonStyle(.plain)
    }

    private func toggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        rowContent(icon: icon, title: title) {
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(ShellTheme.accent)
        }
    }

    private var alertsRow: some View {
        Button {
            // Embedded (V2) always presents the white ShellAlertsView sheet.
            showAlertsSheet = true
        } label: {
            rowContent(icon: "bell.badge", title: "Service Alerts") {
                HStack(spacing: 8) {
                    if alertsUnread {
                        Circle()
                            .fill(ShellTheme.late)
                            .frame(width: 8, height: 8)
                    }
                    chevron
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var timeFormatRow: some View {
        Menu {
            Picker("", selection: $settings.timeFormat) {
                ForEach(AppSettings.TimeFormat.allCases) { format in
                    Text("\(format.title) (\(format.sample))").tag(format)
                }
            }
        } label: {
            rowContent(icon: "clock", title: "Time Format") {
                HStack(spacing: 6) {
                    Text(settings.timeFormat.title)
                        .font(.system(size: 16))
                        .foregroundStyle(ShellTheme.secondaryText)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var appearancePickerLight: some View {
        HStack(spacing: 12) {
            ForEach(AppSettings.AppAppearance.allCases) { option in
                let isSelected = settings.appearance == option
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        settings.appearance = option
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Image(systemName: option.iconName)
                            .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? ShellTheme.primaryText : ShellTheme.tertiaryText)
                            .frame(width: 24, height: 24, alignment: .leading)

                        Spacer(minLength: 22)

                        Text(option.title)
                            .font(.system(size: 15, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? ShellTheme.primaryText : ShellTheme.tertiaryText)
                            .lineLimit(1)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 92)
                    // No fill, no border — only the selected card gets a black ring.
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                isSelected ? ShellTheme.primaryText : Color.clear,
                                lineWidth: 2
                            )
                    }
                }
                .buttonStyle(AppearanceCardButtonStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityLabel("\(option.title) appearance")
            }
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 4)
    }

    private var metrolinxFooter: some View {
        VStack(alignment: .center, spacing: 14) {
            HStack(spacing: 20) {
                GOTransitLogoImage(height: 28)
                Image("Metrolinx_black")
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
        .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 28)
    }

    private var alertsUnread: Bool {
        guard let top = alertsViewModel.sortedAlerts.first else { return false }
        return alertsViewModel.isUnread(top, since: SharedDefaults.lastAlertsOpenedAt)
    }

    private var settingsForm: some View {
        Form {
            if embedded {
                Section {
                    proHeaderRow
                }
            }

            Section {
                appearanceCardPicker
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
            } header: {
                Text("Appearance")
            }

            Section {
                Button {
                    if isPadLayout {
                        showAlertsSheet = true
                    } else {
                        showAlertsDestination = true
                    }
                } label: {
                    AlertsBanner(viewModel: alertsViewModel)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            }

            Section {
                Toggle("Set FROM to nearest station", isOn: autoSwitchBinding)
                Toggle("Keep live departures updating", isOn: $settings.autoRefreshDepartures)
            } header: {
                Text("Departures")
            } footer: {
                Text("Nearest station uses your location only when you turn it on. Live updates refresh the Trips board while you’re looking at it.")
            }

            Section {
                Toggle("Show nearby stations first", isOn: nearbyStationsBinding)
            } header: {
                Text("Stations")
            } footer: {
                Text("Station pickers list closer stops first. Location is only requested when this is on.")
            }

            Section("Time Format") {
                Picker("", selection: $settings.timeFormat) {
                    ForEach(AppSettings.TimeFormat.allCases) { format in
                        Text("\(format.title) (\(format.sample))")
                            .tag(format)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            Section {
                NavigationLink {
                    SavedRemindersView(reminderManager: ReminderManager.shared)
                } label: {
                    Label("Trip Reminders", systemImage: "bell.badge")
                }
                NavigationLink {
                    CommuteRoutineSettingsView()
                } label: {
                    Label("Commute routine", systemImage: "calendar.badge.clock")
                }
            } header: {
                Text("Reminders")
            }

            #if DEBUG
            Section {
                NavigationLink {
                    LiveActivityDebugPhasesView()
                } label: {
                    Label("Live Activity phases", systemImage: "rectangle.bottomthird.inset.filled")
                }
                Button {
                    settings.resetOnboardingForDebug()
                } label: {
                    Label("Replay onboarding", systemImage: "arrow.counterclockwise")
                }
                Toggle(isOn: $settings.useTransitV2Shell) {
                    Label("Transit V2 shell", systemImage: "map")
                }
            } header: {
                Text("Developer")
            } footer: {
                Text("DEBUG builds only. Transit V2 shell swaps the classic tabs for the map + light sheet + floating chrome experience on iPhone. Live Activity phases force Lock Screen strip states. Replay onboarding returns to the first-launch flow without deleting the app.")
            }
            #endif

            Section {
                Button {
                    if entitlementManager.isProActive, let url = entitlementManager.manageSubscriptionsURL {
                        openURL(url)
                    } else {
                        entitlementManager.presentPaywall(source: .managePro, bypassSessionLimit: true)
                    }
                } label: {
                    Label(entitlementManager.isProActive ? "Manage GO Rider Pro" : "Subscribe to GO Rider Pro", systemImage: "sparkles")
                }
            } header: {
                Text("GO Rider Pro")
            } footer: {
                Text(proFooterCopy)
            }

            Section {
                Button {
                    presentedLegalDocument = .privacyPolicy
                } label: {
                    Label("Privacy Policy", systemImage: "hand.raised")
                }

                Button {
                    presentedLegalDocument = .termsAndSupport
                } label: {
                    Label("Terms & Support", systemImage: "doc.text")
                }

                Button {
                    openContactEmail()
                } label: {
                    Label("Contact Us", systemImage: "envelope")
                }
            } header: {
                Text("Privacy & Legal")
            } footer: {
                Text("GO Rider Pro billing is handled by Apple. Privacy, support, and subscription terms are available here before you subscribe.")
            }

            Section {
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
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 8)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.ink)
    }

    private var appearanceCardPicker: some View {
        HStack(spacing: 12) {
            ForEach(AppSettings.AppAppearance.allCases) { option in
                let isSelected = settings.appearance == option
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        settings.appearance = option
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Image(systemName: option.iconName)
                            .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.paper : Color.paper.opacity(0.45))
                            .frame(width: 24, height: 24, alignment: .leading)

                        Spacer(minLength: 22)

                        Text(option.title)
                            .font(.system(size: 15, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? Color.paper : Color.paper.opacity(0.55))
                            .lineLimit(1)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 98)
                    .background {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.elevatedInk)
                    }
                    // Inset stroke so the selected ring isn’t clipped by the Form row.
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                isSelected ? Color.paper : Color.paper.opacity(0.08),
                                lineWidth: isSelected ? 2 : 1
                            )
                    }
                }
                .buttonStyle(AppearanceCardButtonStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityLabel("\(option.title) appearance")
            }
        }
    }

    private var proFooterCopy: String {
        if entitlementManager.isInGracePeriod {
            let days = entitlementManager.graceDaysRemaining
            return "Full Pro access for \(days) more day\(days == 1 ? "" : "s"). After your first month, subscribe yearly or buy lifetime to keep widgets, platform numbers, reminders, and tracking."
        }
        if entitlementManager.isProActive {
            return "Widgets, platform numbers, reminders, and tracking are unlocked."
        }
        return "Unlock widgets, platform numbers, trip reminders, and train tracking with a yearly subscription or lifetime purchase."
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
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
        let bundleID = bundle.bundleIdentifier ?? "Unknown"
        let device = UIDevice.current

        return SupportEmailContext(
            appVersion: version,
            buildNumber: build,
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
        List {
            if !entitlementManager.hasAccess(to: .reminders) {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("GO Rider Pro unlocks new trip reminders.")
                            .font(.system(size: 15, weight: .bold))
                        Text("Your existing reminders stay visible, but creating new ones now requires Pro.")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                        Button("Unlock GO Rider Pro") {
                            entitlementManager.presentPaywall(source: .reminders)
                        }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.lime)
                    }
                    .padding(.vertical, 6)
                }
            }

            if reminderManager.pendingReminders.isEmpty {
                ContentUnavailableView(
                    "No Active Reminders",
                    systemImage: "bell.slash",
                    description: Text("Use the bell action, swipe a trip card, or long press a service in Schedule or Union to create one.")
                )
            } else {
                ForEach(reminderManager.pendingReminders) { reminder in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(reminder.payload.routeLabel)
                                    .font(.system(size: 16, weight: .bold))
                                Text("Departs \(reminder.payload.departureDate.formattedTransitTime(using: settings.timeFormat))")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if reminder.ownsLiveActivity {
                                Text("Live")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color.contrastTextOnLime)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.lime)
                                    .clipShape(Capsule())
                            }
                        }

                        HStack(spacing: 8) {
                            Text("Reminder: \(reminder.leadMinutes) min before")
                            if let platform = reminder.payload.platformText {
                                Text(platform)
                            }
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                        Text("Fires \(relativeFireText(reminder.fireDate))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.lime)
                    }
                    .padding(.vertical, 4)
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
        .navigationTitle("Trip Reminders")
        .scrollContentBackground(.hidden)
        .background(Color.ink)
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

