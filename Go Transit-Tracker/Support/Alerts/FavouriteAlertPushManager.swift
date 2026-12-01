import Combine
import CryptoKit
import UIKit
import UserNotifications

/// Registers ordinary APNs tokens; ActivityKit tokens cannot deliver line alerts.
@MainActor
final class FavouriteAlertPushManager {
    static let shared = FavouriteAlertPushManager()
    private let defaults = SharedDefaults.userDefaults()
    private var observers = Set<AnyCancellable>()
    private var syncTask: Task<Void, Never>?
    private var registrationWatchdog: Task<Void, Never>?
    private nonisolated static let deviceTokenKey = "favouriteAlerts.deviceToken"
    private nonisolated static let deviceTokenEnvironmentKey = "favouriteAlerts.deviceTokenEnvironment"
    /// A token saved by a build with the other push environment (TestFlight vs Xcode) is
    /// never valid here, so it reads as missing.
    private var deviceToken: String? {
        get {
            guard let token = defaults.string(forKey: Self.deviceTokenKey) else { return nil }
            let environment = defaults.string(forKey: Self.deviceTokenEnvironmentKey)
            return environment == nil || environment == APNsEnvironment.label ? token : nil
        }
        set {
            defaults.set(newValue, forKey: Self.deviceTokenKey)
            defaults.set(newValue == nil ? nil : APNsEnvironment.label, forKey: Self.deviceTokenEnvironmentKey)
        }
    }
    /// iOS returned a token during this launch. Until then the saved one may be stale: on
    /// 2026-11-29 a phone kept re-sending a token APNs had unregistered.
    private var hasFreshToken = false
    /// The registration callback didn't arrive in time; fall back to the saved token.
    private var allowsSavedToken = false
    /// Asked iOS for a replacement after the server reported a rejected token (once per launch).
    private var requestedReplacementToken = false

    /// Ordinary APNs device token from the last successful registration.
    nonisolated static var storedDeviceToken: String? {
        SharedDefaults.userDefaults().string(forKey: deviceTokenKey)
    }
    private var acceptedSnapshot: Data?
    private var started = false
    private var syncFailures = 0
    private var observedServiceAlerts = TripNotificationPreferences.current.serviceAlerts
    private var observedAnnouncements = TripNotificationPreferences.current.appAnnouncements

    struct Subscription: Encodable {
        let installationID: String
        let pushToken: String
        let environment: String
        let lineCodes: [String]
        let stationCodes: [String]
        /// Followed GO bus route numbers (normalized). Older servers ignore it.
        var busRouteCodes: [String] = []
        let enabled: Bool
        var announcementsEnabled: Bool = false
        let deliveredFingerprints: [String]
        var revision: Int64 = 0
        var locale: String = AppLocaleResolver.current
    }

    /// Once the server takes ownership, app-open refreshes must not replay its pushes.
    var usesRemoteDelivery: Bool { defaults.bool(forKey: "favouriteAlerts.remoteOwned") }

    static func digest(_ fingerprint: String) -> String {
        SHA256.hash(data: Data(fingerprint.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private var installationID: String {
        if let id = defaults.string(forKey: "favouriteAlerts.installationID") { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: "favouriteAlerts.installationID")
        return id
    }

    func refreshRegistration() {
        // Test-host launches must never register subscriptions on a live backend.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              !ProcessInfo.processInfo.arguments.contains("-UITesting"),
              !ProcessInfo.processInfo.arguments.contains("-ui_testing") else { return }
        if !started {
            started = true
            AppSettings.shared.$favoriteLineCodes.combineLatest(AppSettings.shared.$favoriteStationCodes)
                .dropFirst().sink { [weak self] _ in self?.scheduleSync() }.store(in: &observers)
            AppSettings.shared.$favoriteBusNumbers.removeDuplicates()
                .dropFirst().sink { [weak self] _ in self?.scheduleSync() }.store(in: &observers)
            NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)
                .sink { [weak self] _ in self?.scheduleSync(force: true) }.store(in: &observers)
            NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
                .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
                .sink { [weak self] _ in
                    guard let self else { return }
                    let enabled = TripNotificationPreferences.current.serviceAlerts
                    let announcements = TripNotificationPreferences.current.appAnnouncements
                    guard enabled != self.observedServiceAlerts || announcements != self.observedAnnouncements else { return }
                    self.observedAnnouncements = announcements
                    self.observedServiceAlerts = enabled
                    self.scheduleSync()
                }.store(in: &observers)
        }
        // Token registration is separate from permission to display alerts. Request it
        // on every refresh; synchronize() still respects permission and opt-ins.
        requestDeviceRegistration()
        scheduleSync(force: true)
    }

    func receivedDeviceToken(_ data: Data) {
        registrationWatchdog?.cancel()
        registrationWatchdog = nil
        deviceToken = data.map { String(format: "%02x", $0) }.joined()
        hasFreshToken = true
        DiagLog.push("Favourite alert APNs device registration succeeded")
        scheduleSync(force: true)
    }

    func failedDeviceRegistration(_ error: Error) {
        registrationWatchdog?.cancel()
        registrationWatchdog = nil
        DiagLog.push("Favourite alert APNs registration failed", level: .error,
                    detail: ["reason": error.localizedDescription])
        retrySync()
    }

    private func requestDeviceRegistration() {
        let application = UIApplication.shared
        // Not `isRegisteredForRemoteNotifications`: it waits synchronously on the
        // system push service, which froze launch when that service was stuck.
        DiagLog.push("Favourite alert APNs device registration requested", detail: [
            "cachedToken": deviceToken == nil ? "0" : "1",
            "delegate": application.delegate.map { String(describing: type(of: $0)) } ?? "none"
        ])
        application.registerForRemoteNotifications()
        guard registrationWatchdog == nil else { return }
        registrationWatchdog = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            guard let self else { return }
            self.registrationWatchdog = nil
            DiagLog.push("Favourite alert APNs registration has not returned a callback", level: .error,
                         detail: ["cachedToken": self.deviceToken == nil ? "0" : "1"])
            if !self.hasFreshToken, self.deviceToken != nil {
                self.allowsSavedToken = true
                self.scheduleSync(force: true)
            }
        }
    }

    private static func authorized(_ status: UNAuthorizationStatus) -> Bool {
        status == .authorized || status == .provisional || status == .ephemeral
    }

    private func scheduleSync(force: Bool = false) {
        syncTask?.cancel()
        syncFailures = 0
        syncTask = Task { [weak self] in
            // Let a preference/token upload finish if the rider immediately closes the app.
            let backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Favourite alert subscription")
            defer {
                if backgroundTask != .invalid { UIApplication.shared.endBackgroundTask(backgroundTask) }
            }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard let self else { return }
            await self.synchronize(force: force)
        }
    }

    private func retrySync() {
        guard !Task.isCancelled else { return }
        syncFailures += 1
        let seconds = min(300.0, 30.0 * pow(2.0, Double(min(syncFailures - 1, 4))))
        syncTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            await self?.synchronize(force: true)
        }
    }

    /// Service-alert pushes are on when allowed, opted in, and the rider follows a line,
    /// station or bus route.
    nonisolated static func subscriptionEnabled(
        authorized: Bool, serviceAlerts: Bool, lines: [String], stations: [String], buses: [String]
    ) -> Bool {
        authorized && serviceAlerts && (!lines.isEmpty || !stations.isEmpty || !buses.isEmpty)
    }

    /// The server refuses a token APNs has already rejected (`tokenRejected: true`).
    nonisolated static func serverRejectedToken(_ data: Data) -> Bool {
        struct Reply: Decodable { let tokenRejected: Bool? }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.tokenRejected == true
    }

    /// Drop the dead token and ask iOS for a new one; the callback syncs again.
    private func replaceRejectedToken() {
        DiagLog.push("Favourite alert push token was rejected by APNs", level: .error,
                     detail: ["retrying": requestedReplacementToken ? "0" : "1"])
        deviceToken = nil
        hasFreshToken = false
        allowsSavedToken = false
        guard !requestedReplacementToken else { return }
        requestedReplacementToken = true
        UIApplication.shared.unregisterForRemoteNotifications()
        requestDeviceRegistration()
    }

    /// Favourite stations plus their schedule aliases, in the rider's own order (not sorted):
    /// the server names the first followed station in alert labels.
    static func subscriptionStationCodes(_ favourites: [String]) -> [String] {
        var seen = Set<String>()
        return favourites
            .flatMap { [$0.uppercased(), GOStation.scheduleStopCode(for: $0).uppercased()] }
            .filter { seen.insert($0).inserted }
    }

    private func synchronize(force: Bool) async {
        guard LiveActivityPushConfig.isConfigured,
              let baseURL = LiveActivityPushConfig.baseURL,
              let secret = LiveActivityPushConfig.sharedSecret else {
            DiagLog.push("Favourite alert subscription is not configured", level: .error)
            return
        }
        let auth = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        guard !Task.isCancelled else { return }
        let settings = AppSettings.shared
        let lines = Array(Set(settings.favoriteLineCodes.map { $0.uppercased() })).sorted()
        let stations = Self.subscriptionStationCodes(settings.favoriteStationCodes)
        let buses = AppSettings.normalizedBusNumbers(settings.favoriteBusNumbers).sorted()
        let enabled = Self.subscriptionEnabled(
            authorized: Self.authorized(auth), serviceAlerts: TripNotificationPreferences.current.serviceAlerts,
            lines: lines, stations: stations, buses: buses
        )
        let announcementsEnabled = Self.authorized(auth) && TripNotificationPreferences.current.appAnnouncements
        if enabled || announcementsEnabled, deviceToken == nil || !(hasFreshToken || allowsSavedToken) {
            DiagLog.push("Favourite alert subscription waiting for APNs device token")
            requestDeviceRegistration()
            return
        }
        let environment = APNsEnvironment.label
        var body = Subscription(
            installationID: installationID, pushToken: deviceToken ?? "", environment: environment,
            lineCodes: lines, stationCodes: stations, busRouteCodes: buses, enabled: enabled, announcementsEnabled: announcementsEnabled,
            deliveredFingerprints: Array(settings.notifiedFavouriteAlertIDs.suffix(500)).map(Self.digest)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        do {
            let snapshot = try encoder.encode(body)
            if !force, snapshot == acceptedSnapshot { return }
            let lastRevision = Int64(defaults.double(forKey: "favouriteAlerts.revision"))
            body.revision = max(lastRevision + 1, Int64(Date().timeIntervalSince1970 * 1000))
            defaults.set(Double(body.revision), forKey: "favouriteAlerts.revision")
            var request = URLRequest(url: baseURL.appendingPathComponent("api/alert-subscriptions"))
            request.httpMethod = "POST"
            request.timeoutInterval = 15
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
            request.httpBody = try encoder.encode(body)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard !Task.isCancelled else { return }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                DiagLog.push("Favourite alert subscription failed", level: .error, detail: ["HTTP": "\(code)"])
                retrySync()
                return
            }
            guard !Task.isCancelled else { return }
            syncFailures = 0
            if Self.serverRejectedToken(data) {
                replaceRejectedToken()
                return
            }
            acceptedSnapshot = snapshot
            if enabled { defaults.set(true, forKey: "favouriteAlerts.remoteOwned") }
            DiagLog.push("Favourite alert subscription synced", detail: [
                "enabled": enabled ? "1" : "0", "lines": lines.joined(separator: ","),
                "stations": stations.joined(separator: ","), "buses": buses.joined(separator: ","), "environment": environment
            ])
        } catch {
            if !Task.isCancelled {
                DiagLog.push("Favourite alert subscription failed", level: .error, detail: ["reason": error.localizedDescription])
                retrySync()
            }
        }
    }
}
