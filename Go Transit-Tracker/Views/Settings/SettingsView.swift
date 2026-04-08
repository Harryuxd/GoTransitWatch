import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var alertsViewModel = AlertsViewModel()
    @StateObject private var locationManager = LocationManager()
    @State private var presentedLegalDocument: LegalDocument?
    @State private var showAlertsSheet = false

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    var body: some View {
        NavigationStack {
            Group {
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
            .navigationTitle("Settings")
        }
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
            AlertsView()
                .presentationDetents(isPadLayout ? [.large] : [.fraction(0.95)])
                .presentationDragIndicator(.visible)
        }
        .task { await alertsViewModel.loadAlerts() }
    }

    private var settingsForm: some View {
        Form {
            Section {
                if isPadLayout {
                    Button {
                        showAlertsSheet = true
                    } label: {
                        AlertsBanner(viewModel: alertsViewModel)
                    }
                    .buttonStyle(.plain)
                } else {
                    NavigationLink {
                        AlertsView(showsNavigationContainer: false)
                    } label: {
                        AlertsBanner(viewModel: alertsViewModel)
                    }
                    .buttonStyle(.plain)
                }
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
                Text(entitlementManager.isProActive ? "Widgets and reminders are currently unlocked." : "Unlock widgets and trip reminders with a monthly plan or lifetime purchase.")
            }

            Section {
                Toggle("Auto-switch FROM station using location", isOn: autoSwitchBinding)
                Toggle("Show buses by default", isOn: $settings.showBusesByDefault)
                Toggle("Auto-refresh live departures", isOn: $settings.autoRefreshDepartures)
            } header: {
                Text("Departures")
            } footer: {
                Text("Location access is optional and is only requested when you turn on location-based station suggestions.")
            }

            Section {
                Toggle("Prefer nearby stations in pickers", isOn: nearbyStationsBinding)
            } header: {
                Text("Stations")
            } footer: {
                Text("Nearby sorting uses your current location only after you opt in.")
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
                VStack(spacing: 14) {
                    Image("Metrolinx")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 180, maxHeight: 40)
                        .frame(maxWidth: .infinity)

                    Text("Transit data provided by Metrolinx Open Data. GO Transit schedules, departures, and service information are sourced from Metrolinx APIs.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 8)
            }
        }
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
        let subject = "Go Transit-Tracker Support"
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
                        Button("Start free trial") {
                            entitlementManager.presentPaywall(source: .reminders)
                        }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color("GOGreen"))
                    }
                    .padding(.vertical, 6)
                }
            }

            if reminderManager.pendingReminders.isEmpty {
                ContentUnavailableView(
                    "No Active Reminders",
                    systemImage: "bell.slash",
                    description: Text("Long press a service card in Schedule or Union to create one.")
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
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color("GOGreen"))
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
                            .foregroundStyle(Color("GOGreen"))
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
        viewModel.allAlerts.first
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(bannerColor.opacity(0.12))
                    .frame(width: 46, height: 46)
                Image(systemName: bannerIcon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(bannerColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(bannerTitle)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.primary)
                Text(bannerSubtitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }

    private var bannerColor: Color {
        topAlert?.severity.color ?? Color("GOGreen")
    }

    private var bannerIcon: String {
        topAlert?.severity.iconName ?? "checkmark.shield.fill"
    }

    private var bannerTitle: String {
        if viewModel.isLoading {
            return "Loading service alerts"
        }

        let count = viewModel.allAlerts.count
        if count == 0 {
            return "No active service alerts"
        }
        if count == 1 {
            return "1 active service alert"
        }
        return "\(count) active service alerts"
    }

    private var bannerSubtitle: String {
        if let error = viewModel.error, viewModel.allAlerts.isEmpty {
            return error
        }
        return topAlert?.alertTitle ?? "Tap to review the latest Metrolinx updates."
    }
}
