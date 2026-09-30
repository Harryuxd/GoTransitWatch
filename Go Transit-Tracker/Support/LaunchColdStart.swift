//
//  LaunchColdStart.swift
//  Go Transit-Tracker
//
//  Heavy launch work (catalog refresh, tracking restore, StoreKit) is scheduled
//  *after* the first interactive frame so cold launch does not sit on the system
//  LaunchScreen while MapKit, TabView children, and Metrolinx I/O pile up.
//

import SwiftUI

@MainActor
enum LaunchColdStart {
    private static var didRun = false

    /// Call once the lightweight launch gate has presented the real shell.
    static func run(settings: AppSettings, entitlementManager: EntitlementManager) {
        guard !didRun else { return }
        didRun = true

        let isUITest = ProcessInfo.processInfo.arguments.contains("-UITesting")
        if isUITest {
            settings.prepareForUITesting()
        } else {
            settings.completeOnboarding()
        }

        MetalPerformanceHUDSuppressor.reapplyIfNeeded()

        Task(priority: .utility) {
            // Let the tab chrome + Routes board paint before network/catalog work.
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(350))

            entitlementManager.configure()
            AlertsFeed.warmOnLaunch()
            ReminderManager.shared.cleanupExpiredReminders()
            AppIconManager.shared.checkAndApplySeasonalIconIfNeeded()

            async let cleanup: Void = RetiredCommuteCleanup.run()
            async let stations: Void = StationCatalog.shared.refreshIfNeeded()
            async let stops: Void = GOStopSearchCatalog.shared.refreshIfNeeded()
            async let routes: Void = ShellRouteCatalog.shared.refreshIfNeeded()
            _ = await (cleanup, stations, stops, routes)

            // Live Activity restore can fan out into several API polls — run last.
            await TrainTrackingManager.shared.restoreIfNeeded()
        }
    }
}
