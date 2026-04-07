//
//  GoTransit_RiderApp.swift
//  GoTransit Rider
//
//  Created by Harry Fatukasi on 2026-04-02.
//

import SwiftUI

@main
struct GoTransit_RiderApp: App {
    @StateObject private var settings = AppSettings.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(settings)
                .preferredColorScheme(.light)
                .fontDesign(.rounded)   // SF Pro Rounded throughout the app
                .onAppear {
                    ReminderManager.shared.cleanupExpiredReminders()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    guard newPhase == .active else { return }
                    ReminderManager.shared.cleanupExpiredReminders()
                }
        }
    }
}
