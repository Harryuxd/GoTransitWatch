//
//  GoTransitTrackerApp.swift
//  Go Transit-Tracker
//
//  Created by Harry Fatukasi on 2026-04-02.
//

import SwiftUI
import UserNotifications

@main
struct GoTransitTrackerApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var entitlementManager = EntitlementManager.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UNUserNotificationCenter.current().delegate = ReminderNotificationDelegate.shared
        ReminderManager.registerNotificationCategories()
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
                .preferredColorScheme(.dark)
                .fontDesign(.default)
                .onAppear {
                    entitlementManager.configure()
                    ReminderManager.shared.cleanupExpiredReminders()
                    Task {
                        await StationCatalog.shared.refreshIfNeeded()
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    guard newPhase == .active else { return }
                    Task {
                        await entitlementManager.refreshEntitlements()
                        await StationCatalog.shared.refreshIfNeeded()
                    }
                    ReminderManager.shared.handleSceneBecameActive()
                    TrainTrackingManager.shared.handleSceneBecameActive()
                }
        }
    }
}
