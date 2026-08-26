import SwiftUI
import UIKit

//
//  SettingsView.swift
//  Grouped settings on ink, with a lime GO Rider Pro row.
//

struct SettingsView: View {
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
            .navigationDestination(isPresented: $showAlertsDestination) {
                AlertsView(showsNavigationContainer: false)
            }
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
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }

            Section {
                Toggle("Auto-switch FROM station using location", isOn: autoSwitchBinding)
                Toggle("Auto-refresh live departures", isOn: $settings.autoRefreshDepartures)
                Toggle("Show GO buses", isOn: $settings.includeGOBuses)
            } header: {
                Text("Departures")
            } footer: {
                Text("Location access is optional and is only requested when you turn on location-based station suggestions. When Show GO buses is on, buses appear in the Trips list with trains, sorted by departure — useful after the last train.")
            }

            Section {
                Toggle("Prefer nearby stations in pickers", isOn: nearbyStationsBinding)
            } header: {
                Text("Stations")
            } footer: {
                Text("Nearby sorting uses your current location only after you opt in.")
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
            } header: {
                Text("Reminders")
            } footer: {
                Text("Leave-soon alerts are time-sensitive and stay in Notification Center until you clear them or cancel the reminder.")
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
                }
                .padding(.vertical, 8)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.ink)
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
                                    .foregroundStyle(Color.ink)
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
        VStack(alignment: .leading, spacing: 12) {
            alertHeaderRow

            if viewModel.isLoading {
                Text("Loading alerts…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.paper.opacity(0.55))
            } else if let alert = topAlert {
                Text(alert.alertTitle ?? "Service alert")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.paper)
                    .fixedSize(horizontal: false, vertical: true)

                if !alertBody(for: alert).isEmpty {
                    Text(alertBody(for: alert))
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(Color.paper.opacity(0.55))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("All clear")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.paper)

                Text("No active service alerts")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Color.paper.opacity(0.55))
            }

            HStack {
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
        .accessibilityHint("Opens all alerts")
    }

    private var alertHeaderRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.orange)

            Text("Alert")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.55))

            if isUnread {
                Circle()
                    .fill(Color.lime)
                    .frame(width: 7, height: 7)
                    .accessibilityLabel("Unread")
            }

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
}
