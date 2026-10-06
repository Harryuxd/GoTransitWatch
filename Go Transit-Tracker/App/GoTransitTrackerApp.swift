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

@main
struct GoTransitTrackerApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var entitlementManager = EntitlementManager.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        LaunchMetrics.markInit()
        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
        UNUserNotificationCenter.current().delegate = ReminderNotificationDelegate.shared
        ReminderManager.registerNotificationCategories()
        // Must register BG handlers before the app finishes launching.
        TrainTrackingManager.registerBackgroundTasks()

        #if DEBUG
        let apnsEnv = "sandbox"
        #else
        let apnsEnv = "production"
        #endif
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
                        Task {
                            await entitlementManager.refreshEntitlements()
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
