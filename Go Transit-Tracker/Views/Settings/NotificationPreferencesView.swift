import SwiftUI
import ActivityKit
import UserNotifications

struct TripNotificationPreferences: Codable {
    var platforms: Bool
    var delays: Bool
    var milestones: Bool
    var stopAnnouncements: Bool = true
    var serviceAlerts: Bool = true
    var serviceAlertDelivery: ServiceAlertPushDeliveryMode = .summary

    static var current: Self {
        let defaults = SharedDefaults.userDefaults()
        let deliveryRaw = defaults.string(forKey: "notifications.serviceAlertDelivery")
        let delivery = deliveryRaw.flatMap(ServiceAlertPushDeliveryMode.init(rawValue:)) ?? .summary
        return Self(
            platforms: defaults.object(forKey: "notifications.platforms") as? Bool ?? true,
            delays: defaults.object(forKey: "notifications.delays") as? Bool ?? true,
            milestones: defaults.object(forKey: "notifications.milestones") as? Bool ?? true,
            stopAnnouncements: defaults.object(forKey: "notifications.stopAnnouncements") as? Bool ?? true,
            serviceAlerts: defaults.object(forKey: "notifications.serviceAlerts") as? Bool ?? true,
            serviceAlertDelivery: delivery
        )
    }

    func allows(_ type: String) -> Bool {
        switch type {
        case "platform_assigned", "platform_changed": return platforms
        case "delay_update": return delays
        case "approaching_stop", "reached_stop": return stopAnnouncements
        case "service_alert", "stop_skip": return serviceAlerts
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
    @AppStorage("notifications.serviceAlertDelivery", store: SharedDefaults.userDefaults()) private var serviceAlertDeliveryRaw = ServiceAlertPushDeliveryMode.summary.rawValue
    @Environment(\.openURL) private var openURL
    @State private var syncFailed = false

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: "Notifications")

            Form {
                Section {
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
                    Text("Service alerts notify you when Metrolinx updates something on your route — not when you start tracking. Summary mode groups multiple alerts into one notification. Live train information continues updating silently. Reminders you schedule separately are unchanged.")
                }
                Section {
                    Button("Open iOS notification settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                } footer: {
                    Text("Manage notification sounds, banners and delivery in iOS Settings.")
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
