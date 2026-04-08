//
//  GoTransitTrackerApp.swift
//  Go Transit-Tracker
//
//  Created by Harry Fatukasi on 2026-04-02.
//

import SwiftUI

@main
struct GoTransitTrackerApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var entitlementManager = EntitlementManager.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .preferredColorScheme(.light)
                .fontDesign(.rounded)   // SF Pro Rounded throughout the app
                .onAppear {
                    entitlementManager.configure()
                    AdService.shared.startIfNeeded()
                    ReminderManager.shared.cleanupExpiredReminders()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    guard newPhase == .active else { return }
                    Task {
                        await entitlementManager.refreshEntitlements()
                    }
                    ReminderManager.shared.cleanupExpiredReminders()
                }
        }
    }
}
