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
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if settings.hasCompletedOnboarding {
                    RootTabView()
                } else {
                    OnboardingView()
                }
            }
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(StationCatalog.shared)
                .preferredColorScheme(settings.appearance.colorScheme)
                .fontDesign(.default)
                .onAppear {
                    if ProcessInfo.processInfo.arguments.contains("-UITesting") {
                        settings.prepareForUITesting()
                    }
                    entitlementManager.configure()
                    ReminderManager.shared.cleanupExpiredReminders()
                    Task {
                        await StationCatalog.shared.refreshIfNeeded()
                        await TrainTrackingManager.shared.restoreIfNeeded()
                        await CommuteRoutineManager.shared.rescheduleAll()
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        Task {
                            await entitlementManager.refreshEntitlements()
                            await StationCatalog.shared.refreshIfNeeded()
                            await CommuteRoutineManager.shared.rescheduleAll()
                            await CommuteRoutineManager.shared.processDueRoutines()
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
