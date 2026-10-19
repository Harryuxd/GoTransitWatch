import SwiftUI
import ActivityKit
import UserNotifications

struct TripNotificationPreferences: Codable {
    var platforms: Bool
    var delays: Bool
    var milestones: Bool
    var stopAnnouncements: Bool = true
    var serviceAlerts: Bool = true
    var leaveSoon: Bool = true
    var serviceAlertDelivery: ServiceAlertPushDeliveryMode = .individual

    static var current: Self {
        let defaults = SharedDefaults.userDefaults()
        let deliveryRaw = defaults.string(forKey: "notifications.serviceAlertDelivery")
        let delivery = deliveryRaw.flatMap(ServiceAlertPushDeliveryMode.init(rawValue:)) ?? .individual
        return Self(
            platforms: defaults.object(forKey: "notifications.platforms") as? Bool ?? true,
            delays: defaults.object(forKey: "notifications.delays") as? Bool ?? true,
            milestones: defaults.object(forKey: "notifications.milestones") as? Bool ?? true,
            stopAnnouncements: defaults.object(forKey: "notifications.stopAnnouncements") as? Bool ?? true,
            serviceAlerts: defaults.object(forKey: "notifications.serviceAlerts") as? Bool ?? true,
            leaveSoon: defaults.object(forKey: "notifications.leaveSoon") as? Bool ?? true,
            serviceAlertDelivery: delivery
        )
    }

    func allows(_ type: String) -> Bool {
        switch type {
        case "platform_assigned", "platform_changed": return platforms
        case "delay_update": return delays
        case "approaching_stop", "reached_stop": return stopAnnouncements
        case "service_alert", "stop_skip": return serviceAlerts
        case "leave_soon": return leaveSoon
        default: return milestones
        }
    }
}

struct NotificationPreferencesView: View {
    @AppStorage("notifications.platforms", store: SharedDefaults.userDefaults()) private var platforms = true
    @AppStorage("notifications.delays", store: SharedDefaults.userDefaults()) private var delays = true
    @AppStorage("notifications.milestones", store: SharedDefaults.userDefaults()) private var milestones = true
    @AppStorage("notifications.stopAnnouncements", store: SharedDefaults.userDefaults()) private var stopAnnouncements = true
    @AppStorage("notifications.serviceAlerts", store: SharedDefaults.userDefaults()) private var serviceAlerts = true
    @AppStorage("notifications.leaveSoon", store: SharedDefaults.userDefaults()) private var leaveSoon = true
    @AppStorage("notifications.serviceAlertDelivery", store: SharedDefaults.userDefaults()) private var serviceAlertDeliveryRaw = ServiceAlertPushDeliveryMode.individual.rawValue
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var syncFailed = false
    @State private var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @State private var isRequestingAuthorization = false
    @State private var showLinesAndStations = false

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: "Notifications")

            Form {
                Section {
                    systemNotificationPermissionRow
                } header: {
                    Text("iOS notifications")
                } footer: {
                    Text(systemNotificationPermissionFooter)
                }

                Section {
                    Toggle("15 minutes before departure", isOn: $leaveSoon)
                    Toggle("Platform assignments and changes", isOn: $platforms)
                    Toggle("Delay updates", isOn: $delays)
                    Toggle("Boarding, departure and arrival", isOn: $milestones)
                    Toggle("Stop-by-stop announcements", isOn: $stopAnnouncements)
                    Toggle("Line & station service alerts", isOn: $serviceAlerts)
                    if serviceAlerts {
                        Picker("Service alert delivery", selection: $serviceAlertDeliveryRaw) {
                            ForEach(ServiceAlertPushDeliveryMode.allCases, id: \.rawValue) { mode in
                                Text(mode.settingsLabel).tag(mode.rawValue)
                            }
                        }
                    }
                } header: {
                    Text("Tracked trains")
                } footer: {
                    Text("Alerts when Metrolinx posts an update on a trip you've saved or are tracking.")
                }

                if serviceAlerts {
                    Section {
                        Button {
                            showLinesAndStations = true
                        } label: {
                            LabeledContent("Lines & stations", value: LinesAndStationsSheet.summary(
                                lines: settings.favoriteLineCodes.count,
                                stations: settings.favoriteStationCodes.count
                            ))
                        }
                        .foregroundStyle(.primary)
                    } header: {
                        Text("Lines & stations you follow")
                    } footer: {
                        Text("You'll get service alerts for these anytime, even without a saved trip.")
                    }
                }

                if syncFailed {
                    Section {
                        Text("Your choices are saved on this device. Live Activity alert settings could not sync yet.")
                        Button("Retry sync") { Task { await syncPreferences() } }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ShellTheme.sheetBackground)
        }
        .background(ShellTheme.sheetBackground)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: "\(platforms)-\(delays)-\(milestones)") { await syncPreferences() }
        .onChange(of: serviceAlerts) { _, enabled in
            // Turning these alerts off unfollows every line and station, which also
            // removes the server-side alert subscription.
            guard !enabled else { return }
            settings.favoriteLineCodes = []
            settings.favoriteStationCodes = []
        }
        .sheet(isPresented: $showLinesAndStations) {
            LinesAndStationsSheet()
                .presentationDragIndicator(.visible)
        }
        .task { await refreshNotificationAuthorizationStatus() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await refreshNotificationAuthorizationStatus() }
        }
    }

    @ViewBuilder
    private var systemNotificationPermissionRow: some View {
        switch authorizationStatus {
        case .notDetermined:
            Button {
                Task { await requestNotificationAuthorization() }
            } label: {
                if isRequestingAuthorization {
                    HStack {
                        Text("Enabling notifications…")
                        Spacer()
                        ProgressView()
                    }
                } else {
                    Label("Enable notifications", systemImage: "bell.badge.fill")
                }
            }
            .disabled(isRequestingAuthorization)

        case .denied:
            Button {
                openSystemNotificationSettings()
            } label: {
                Label("Notifications are off. Open Settings", systemImage: "bell.slash.fill")
            }

        case .authorized, .provisional, .ephemeral:
            Button {
                openSystemNotificationSettings()
            } label: {
                Label("Open iOS notification settings", systemImage: "gearshape")
            }

        @unknown default:
            Button("Open iOS notification settings") {
                openSystemNotificationSettings()
            }
        }
    }

    private var systemNotificationPermissionFooter: String {
        switch authorizationStatus {
        case .notDetermined:
            return "Enable alerts for delays, platform changes, and saved-trip reminders."
        case .denied:
            return "Turn on Allow Notifications in iOS Settings to receive alerts from GO transit watch."
        case .authorized, .provisional, .ephemeral:
            return "Manage notification sounds, banners, and delivery in iOS Settings."
        @unknown default:
            return "Manage notification permission and delivery in iOS Settings."
        }
    }

    @MainActor
    private func refreshNotificationAuthorizationStatus() async {
        authorizationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    @MainActor
    private func requestNotificationAuthorization() async {
        isRequestingAuthorization = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        await refreshNotificationAuthorizationStatus()
        FavouriteAlertPushManager.shared.refreshRegistration()
        isRequestingAuthorization = false
    }

    private func openSystemNotificationSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        openURL(url)
    }

    @MainActor
    private func syncPreferences() async {
        guard let payload = TrainTrackingManager.shared.activeTrackingPayload else { return }
        for activity in Activity<TripReminderActivityAttributes>.activities where activity.attributes.kind == .tracking {
            guard let token = activity.pushToken else { continue }
            let success = await LiveActivityPushSessionClient.register(
                sessionID: activity.attributes.sessionID,
                pushToken: LiveActivityPushJSON.hexString(from: token), kind: .tracking,
                payload: payload, attributes: activity.attributes, contentState: activity.content.state
            )
            if !Task.isCancelled { syncFailed = !success }
        }
    }
}

/// Remove repeating notifications left by earlier app versions without deleting user data.
enum RetiredCommuteCleanup {
    static func run() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.filter {
            $0.identifier.hasPrefix("commute.") || $0.content.categoryIdentifier == "GO_COMMUTE_DAILY"
        }.map(\.identifier))
        let delivered = await center.deliveredNotifications()
        center.removeDeliveredNotifications(withIdentifiers: delivered.filter {
            $0.request.content.categoryIdentifier == "GO_COMMUTE_DAILY"
        }.map { $0.request.identifier })
    }
}
