//
//  GoTransitTrackerApp.swift
//  Go Transit-Tracker
//
//  Created by Harry Fatukasi on 2026-04-02.
//

import SwiftUI
import UserNotifications
import BackgroundTasks

@main
struct GoTransitTrackerApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var entitlementManager = EntitlementManager.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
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
            RootTabView()
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(StationCatalog.shared)
                .environmentObject(AlertsFeed.shared)
                .appPreferredColorScheme()
                .fontDesign(.default)
                .onAppear {
                    let isUITest = ProcessInfo.processInfo.arguments.contains("-UITesting")
                    if isUITest {
                        settings.prepareForUITesting()
                    } else {
                        settings.completeOnboarding()
                    }
                    entitlementManager.configure()
                    AlertsFeed.warmOnLaunch()
                    ReminderManager.shared.cleanupExpiredReminders()
                    AppIconManager.shared.checkAndApplySeasonalIconIfNeeded()
                    Task {
                        await RetiredCommuteCleanup.run()
                        await StationCatalog.shared.refreshIfNeeded()
                        await TrainTrackingManager.shared.restoreIfNeeded()
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        Task {
                            await entitlementManager.refreshEntitlements()
                            await StationCatalog.shared.refreshIfNeeded()
                            await AlertsFeed.ensureLoaded(forceRefresh: false)
                        }
                        ReminderManager.shared.handleSceneBecameActive()
                        TrainTrackingManager.shared.handleSceneBecameActive()
                        AppIconManager.shared.checkAndApplySeasonalIconIfNeeded()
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
