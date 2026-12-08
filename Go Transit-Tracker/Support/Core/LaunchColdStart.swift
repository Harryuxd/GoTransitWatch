//
//  LaunchColdStart.swift
//  Go Transit-Tracker
//
//  Heavy launch work (catalog refresh, tracking restore, StoreKit) is scheduled
//  after the app's first frame, while the Lottie launch gate warms Routes.
//  This keeps network work off the system's static launch screen.
//

import SwiftUI

@MainActor
enum LaunchColdStart {
    private static var didRun = false

    /// Call once the lightweight launch gate has presented its first frame.
    static func run(settings: AppSettings, entitlementManager: EntitlementManager) {
        guard !didRun else { return }
        didRun = true

        let isUITest = ProcessInfo.processInfo.arguments.contains("-UITesting")
        // `-ForceOnboarding` resets the flag for design/QA on an install that already finished onboarding.
        let forceOnboarding = ProcessInfo.processInfo.arguments.contains("-ForceOnboarding")
        if isUITest {
            if ProcessInfo.processInfo.arguments.contains("-UITestOnboarding") {
                // Walk a brand-new rider through onboarding (and the one-time Routes tour)
                // while keeping the rest of the UI-test setup, such as no analytics.
                settings.resetOnboardingForDebug()
            } else {
                settings.prepareForUITesting()
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITestResetUpdateIntroduction") {
                for key in [UpdateReleaseFlow.busPickerKey, WhatsNewRelease.lastSeenKey,
                            AppSettings.routesSpotlightSeenKey, UpdateReleaseFlow.busesTourKey] {
                    UserDefaults.standard.removeObject(forKey: key)
                }
                // Reproduce an earlier TestFlight build that already showed notes for 1.3.
                UserDefaults.standard.set("1.3", forKey: "whatsNew.lastSeenVersion")
                // Simulate an established rider who completed the old Routes tour.
                UserDefaults.standard.set(true, forKey: "tips.routesSpotlightSeen.v1")
            }
            if ProcessInfo.processInfo.arguments.contains("-UITestPreviewGift") {
                // Show the +30 days gift sheet without a remote grant.
                entitlementManager.debugShowPreviewGift(days: 30, endsAt: Date().addingTimeInterval(50 * 86_400))
            }
            if ProcessInfo.processInfo.arguments.contains("-UITestServiceAlert") {
                NetworkMonitor.shared.debugSimulateOffline = true
                ServiceAlertNotificationRouter.enqueue(
                    userInfo: ["alertID": "uitest-service-alert", "alertDetail": "Full Metrolinx service alert. Replacement buses run between the affected stations."],
                    title: "Service alert notification test", body: "Short notification preview")
            }
            #endif
        } else if forceOnboarding {
            settings.hasCompletedOnboarding = false
        }

        MetalPerformanceHUDSuppressor.reapplyIfNeeded()

        Task(priority: .utility) {
            // Let Lottie begin before starting background catalog and restore work.
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(350))

            // PostHog setup opens local storage and initializes reachability.
            // Keep that work out of UIApplicationDelegate launch so SwiftUI can
            // present its first frame before analytics initialization begins.
            // UI test / demo-capture runs shouldn't send analytics, and session replay's
            // screenshot capture visibly stutters scrolling in recordings.
            if !isUITest {
                AppAnalytics.configureIfNeeded()
            }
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
