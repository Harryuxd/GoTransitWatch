//
//  GoTransitTrackerApp.swift
//  Go Transit-Tracker
//
//  Created by Harry Fatukasi on 2026-04-02.
//

import SwiftUI
import UserNotifications
import BackgroundTasks
import FirebaseCore

/// Supplies the UIKit delegate conformance expected by Firebase's delegate proxy.
final class GoTransitAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        FirebaseBootstrap.configureIfNeeded()
        // After launch returns: registration talks to the system push service, and
        // a slow or stuck service must not hold the first frame (watchdog kill).
        Task { @MainActor in FavouriteAlertPushManager.shared.refreshRegistration() }
        // Starts AdMob only once entitlements resolve to the free tier.
        Task { @MainActor in AdsManager.shared.bootstrap() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        FavouriteAlertPushManager.shared.receivedDeviceToken(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        FavouriteAlertPushManager.shared.failedDeviceRegistration(error)
    }
}

@main
struct GoTransitTrackerApp: App {
    @UIApplicationDelegateAdaptor(GoTransitAppDelegate.self) private var appDelegate
    @StateObject private var settings = AppSettings.shared
    @StateObject private var entitlementManager = EntitlementManager.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        LaunchMetrics.markInit()
        UNUserNotificationCenter.current().delegate = ReminderNotificationDelegate.shared
        ReminderManager.registerNotificationCategories()
        // Must register BG handlers before the app finishes launching.
        TrainTrackingManager.registerBackgroundTasks()

        let apnsEnv = APNsEnvironment.label
        DiagnosticsContext.publishPushEnvironment(
            host: LiveActivityPushConfig.isConfigured ? LiveActivityPushConfig.baseURL?.host : nil,
            apnsEnvironment: apnsEnv
        )
        let ctx = DiagnosticsContext.current()
        DiagLog.lifecycle("App launched", detail: [
            "version": "\(ctx.appVersion) (\(ctx.build))",
            "os": ctx.osVersion,
            "device": ctx.deviceModel,
            "push": ctx.pushHost
        ])
    }

    var body: some Scene {
        WindowGroup {
            RootLaunchGate()
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        Task { await NotificationBadgeCoordinator.shared.clearOnOpen() }
                        // Send data issue reports that were saved while offline.
                        DataIssueOutbox.shared.startMonitoring()
                        Task { await DataIssueOutbox.shared.flush() }
                        FavouriteAlertPushManager.shared.refreshRegistration()
                        Task {
                            await entitlementManager.refreshEntitlements()
                            await entitlementManager.refreshRemoteFreePreviewIfNeeded()
                            await StationCatalog.shared.refreshIfNeeded()
                            await AlertsFeed.ensureLoaded(forceRefresh: false)
                            await ScheduleExceptionsStore.ensureLoaded(forceRefresh: false)
                            // Fire favourite line/station alert notifications off the fresh feed.
                            await FavouriteAlertNotifier.process(
                                alerts: AlertsFeed.shared.allAlerts,
                                settings: settings
                            )
                        }
                        ReminderManager.shared.handleSceneBecameActive()
                        TrainTrackingManager.shared.handleSceneBecameActive()
                        AppIconManager.shared.refreshCurrentIcon()
                        AppIconManager.shared.checkAndApplySeasonalIconIfNeeded()
                        MetalPerformanceHUDSuppressor.reapplyIfNeeded()
                        if AppSettings.plansWithRaptor {
                            // Have today's RAPTOR network ready before the first search,
                            // so it doesn't wait on the timetable download and build.
                            Task.detached(priority: .utility) {
                                try? await Task.sleep(for: .seconds(3))
                                _ = try? await GOBusGTFSSchedule.shared.raptorNetwork(on: Date())
                            }
                        }
                    case .background:
                        TrainTrackingManager.shared.handleSceneEnteredBackground()
                        DiagLog.lifecycle("Scene → background")
                        DiagLog.flush()
                    default:
                        break
                    }
                }
        }
    }
}
