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
    @State private var isShowingSplash = true

    init() {
        UNUserNotificationCenter.current().delegate = ReminderNotificationDelegate.shared
        ReminderManager.registerNotificationCategories()
        // Must register BG handlers before the app finishes launching.
        TrainTrackingManager.registerBackgroundTasks()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootTabView()
                    .environmentObject(settings)
                    .environmentObject(entitlementManager)
                    .environmentObject(StationCatalog.shared)
                    .environmentObject(AlertsFeed.shared)
                    .appPreferredColorScheme()
                    .fontDesign(.default)

                if isShowingSplash {
                    SplashView()
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
                .onAppear {
                    let isUITest = ProcessInfo.processInfo.arguments.contains("-UITesting")
                    if isUITest {
                        settings.prepareForUITesting()
                        isShowingSplash = false
                    } else {
                        settings.completeOnboarding()
                        Task {
                            try? await Task.sleep(for: .seconds(1.35))
                            await MainActor.run {
                                withAnimation(.easeOut(duration: 0.35)) {
                                    isShowingSplash = false
                                }
                            }
                        }
                    }
                    entitlementManager.configure()
                    AlertsFeed.warmOnLaunch()
                    ReminderManager.shared.cleanupExpiredReminders()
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
                    case .background:
                        TrainTrackingManager.shared.handleSceneEnteredBackground()
                    default:
                        break
                    }
                }
        }
    }
}
