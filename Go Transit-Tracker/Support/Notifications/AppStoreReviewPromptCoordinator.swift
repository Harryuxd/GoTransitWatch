//
//  AppStoreReviewPromptCoordinator.swift
//  Go Transit-Tracker
//
//  Native App Store review prompt coordinator across high-satisfaction moments:
//  saving or completing a trip, repeat daily commute checks, setting a reminder,
//  sharing a trip, changing routes, searching, or viewing a station — capped once per app version with a multi-week cooldown.
//

import Foundation
import StoreKit
import UIKit

enum AppStoreReviewPromptPolicy {
    static let minimumDaysBetweenPrompts: Int = 60
    static let repeatCommuterRequiredDays: Int = 3

    struct State: Equatable {
        var hasPresented: Bool
        var armedTripIdentity: String?
        var tripFinishedPending: Bool
        var lastPresentedVersion: String? = nil
        var lastPresentedAt: Date? = nil
        var currentVersion: String? = nil
        var now: Date = Date()
        var activeCommuteDayCount: Int = 0
    }

    enum Trigger: Equatable {
        case tripDetail
        case tripSaved
        case tripFinishedWhileActive
        case appActiveAfterFinish
        case repeatCommuter
        case reminderCreated
        case tripShared
        case routeChanged
        case searchCompleted
        case stationDetailViewed

        /// Stable name sent to PostHog as the `trigger` property.
        var analyticsName: String {
            switch self {
            case .tripDetail: return "trip_detail"
            case .tripSaved: return "trip_saved"
            case .tripFinishedWhileActive: return "trip_finished_while_active"
            case .appActiveAfterFinish: return "app_active_after_finish"
            case .repeatCommuter: return "repeat_commuter"
            case .reminderCreated: return "reminder_created"
            case .tripShared: return "trip_shared"
            case .routeChanged: return "route_changed"
            case .searchCompleted: return "search_completed"
            case .stationDetailViewed: return "station_detail_viewed"
            }
        }
    }

    static func matchesArmed(identity armed: String?, payloadIdentity: String) -> Bool {
        guard let armed, !armed.isEmpty else { return false }
        return armed == payloadIdentity
    }

    static func isEligibleForVersionAndCooldown(state: State) -> Bool {
        if let currentVersion = state.currentVersion, !currentVersion.isEmpty {
            if state.lastPresentedVersion == currentVersion {
                return false
            }
            if let lastPresentedAt = state.lastPresentedAt {
                let minimumInterval = TimeInterval(minimumDaysBetweenPrompts * 86_400)
                if state.now.timeIntervalSince(lastPresentedAt) < minimumInterval {
                    return false
                }
            }
            return true
        }
        return !state.hasPresented
    }

    static func shouldPresent(state: State, trigger: Trigger) -> Bool {
        guard isEligibleForVersionAndCooldown(state: state) else { return false }
        switch trigger {
        case .tripDetail, .tripSaved:
            return state.armedTripIdentity != nil
        case .tripFinishedWhileActive, .appActiveAfterFinish:
            return state.tripFinishedPending
        case .repeatCommuter:
            return state.activeCommuteDayCount >= repeatCommuterRequiredDays
        case .reminderCreated, .tripShared, .routeChanged, .searchCompleted, .stationDetailViewed:
            return true
        }
    }
}

@MainActor
final class AppStoreReviewPromptCoordinator {
    static let shared = AppStoreReviewPromptCoordinator()

    /// Direct App Store write-review deep link (never counts against the system prompt quota).
    static let appStoreWriteReviewURL = URL(string: "https://apps.apple.com/app/id6761866826?action=write-review")!

    private enum Key {
        static let hasPresented = "appStoreReview.hasPresented"
        static let lastPresentedVersion = "appStoreReview.lastPresentedVersion"
        static let lastPresentedAt = "appStoreReview.lastPresentedAt"
        static let armedTripIdentity = "appStoreReview.armedTripIdentity"
        static let tripFinishedPending = "appStoreReview.tripFinishedPending"
        static let activeCommuteDays = "appStoreReview.activeCommuteDays"
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private let defaults: UserDefaults
    private var isPresentationScheduled = false

    init(defaults: UserDefaults = SharedDefaults.userDefaults()) {
        self.defaults = defaults
    }

    func registerMyTrainsSave(payload: TripReminderPayload) {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        let identity = TrainTrackingManager.savedTripIdentity(for: payload)
        defaults.set(identity, forKey: Key.armedTripIdentity)
    }

    func registerTripSavedFromDetail(payload: TripReminderPayload) {
        registerMyTrainsSave(payload: payload)
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        schedulePresentation(trigger: .tripSaved, delayMilliseconds: 1500)
    }

    func registerTripDetailOpened(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        let identity = TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to)
        guard isArmedTrip(identity: identity) else { return }
        schedulePresentation(trigger: .tripDetail)
    }

    func registerTripFinished(payload: TripReminderPayload) {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        defaults.set(true, forKey: Key.tripFinishedPending)

        if UIApplication.shared.applicationState == .active {
            schedulePresentation(trigger: .tripFinishedWhileActive)
        }
    }

    func registerReminderScheduled() {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        schedulePresentation(trigger: .reminderCreated, delayMilliseconds: 1500)
    }

    func registerTripShared() {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        schedulePresentation(trigger: .tripShared, delayMilliseconds: 1200, waitForShareSheetDismissal: true)
    }

    /// Rider picked a different From/To, swapped, or opened a favourite route.
    func registerRouteChanged() {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        schedulePresentation(trigger: .routeChanged, delayMilliseconds: 2000)
    }

    /// A search in the Add Route flow landed on a result.
    func registerSearchCompleted() {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        schedulePresentation(trigger: .searchCompleted, delayMilliseconds: 2000)
    }

    func registerStationDetailViewed() {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        schedulePresentation(trigger: .stationDetailViewed, delayMilliseconds: 2000)
    }

    func registerActiveCommuteDay(now: Date = Date()) {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        let dayKey = Self.dayFormatter.string(from: now)
        var days = defaults.stringArray(forKey: Key.activeCommuteDays) ?? []
        if !days.contains(dayKey) {
            days.append(dayKey)
            if days.count > 30 {
                days = Array(days.suffix(30))
            }
            defaults.set(days, forKey: Key.activeCommuteDays)
        }

        // Wait until the one-time spotlight tour has been seen so we never collide with it.
        guard UserDefaults.standard.bool(forKey: AppSettings.routesSpotlightSeenKey) else { return }
        if days.count >= AppStoreReviewPromptPolicy.repeatCommuterRequiredDays {
            schedulePresentation(trigger: .repeatCommuter, delayMilliseconds: 2500)
        }
    }

    /// Call after foreground prune so a finish that happened off-device or repeat commute day can prompt.
    func handleAppBecameActive() {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        if defaults.bool(forKey: Key.tripFinishedPending) {
            schedulePresentation(trigger: .appActiveAfterFinish)
        } else {
            registerActiveCommuteDay()
        }
    }

    #if DEBUG
    func resetForDebug() {
        defaults.removeObject(forKey: Key.hasPresented)
        defaults.removeObject(forKey: Key.lastPresentedVersion)
        defaults.removeObject(forKey: Key.lastPresentedAt)
        defaults.removeObject(forKey: Key.armedTripIdentity)
        defaults.removeObject(forKey: Key.tripFinishedPending)
        defaults.removeObject(forKey: Key.activeCommuteDays)
    }
    #endif

    private func isArmedTrip(identity: String) -> Bool {
        AppStoreReviewPromptPolicy.matchesArmed(
            identity: defaults.string(forKey: Key.armedTripIdentity),
            payloadIdentity: identity
        )
    }

    private func schedulePresentation(
        trigger: AppStoreReviewPromptPolicy.Trigger,
        delayMilliseconds: Int = 900,
        waitForShareSheetDismissal: Bool = false
    ) {
        let state = currentState()
        guard AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: trigger) else { return }
        guard !isPresentationScheduled else { return }
        isPresentationScheduled = true

        Task { @MainActor in
            defer { isPresentationScheduled = false }
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))

            if waitForShareSheetDismissal {
                var attempts = 0
                while isShareSheetPresented(), attempts < 60 {
                    try? await Task.sleep(for: .milliseconds(500))
                    attempts += 1
                }
                try? await Task.sleep(for: .milliseconds(600))
            }

            guard !ShellIntroductionState.shared.blocksSystemPrompts,
                  !AdsManager.shared.isTrackingPromptPending else { return }
            guard EntitlementManager.shared.presentedPaywallSource == nil else { return }
            guard !isShareSheetPresented() else { return }
            guard AppStoreReviewPromptPolicy.shouldPresent(state: currentState(), trigger: trigger) else { return }
            presentSystemReview(trigger: trigger)
        }
    }

    private func currentState(now: Date = Date()) -> AppStoreReviewPromptPolicy.State {
        let currentVersion = Self.appVersion
        let lastVersion = defaults.string(forKey: Key.lastPresentedVersion)
        let lastPresentedTimestamp = defaults.object(forKey: Key.lastPresentedAt) as? TimeInterval
        let lastPresentedDate = lastPresentedTimestamp.map { Date(timeIntervalSince1970: $0) }
        let commuteDays = defaults.stringArray(forKey: Key.activeCommuteDays) ?? []

        return AppStoreReviewPromptPolicy.State(
            hasPresented: defaults.bool(forKey: Key.hasPresented),
            armedTripIdentity: defaults.string(forKey: Key.armedTripIdentity),
            tripFinishedPending: defaults.bool(forKey: Key.tripFinishedPending),
            lastPresentedVersion: lastVersion,
            lastPresentedAt: lastPresentedDate,
            currentVersion: currentVersion,
            now: now,
            activeCommuteDayCount: commuteDays.count
        )
    }

    private static var appVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    private func isShareSheetPresented() -> Bool {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return false }

        for window in scene.windows {
            var current = window.rootViewController?.presentedViewController
            while let presented = current {
                if presented is UIActivityViewController {
                    return true
                }
                current = presented.presentedViewController
            }
        }
        return false
    }

    private func presentSystemReview(trigger: AppStoreReviewPromptPolicy.Trigger) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }

        defaults.set(true, forKey: Key.hasPresented)
        if let version = Self.appVersion {
            defaults.set(version, forKey: Key.lastPresentedVersion)
        }
        defaults.set(Date().timeIntervalSince1970, forKey: Key.lastPresentedAt)
        defaults.removeObject(forKey: Key.armedTripIdentity)
        defaults.set(false, forKey: Key.tripFinishedPending)
        AppAnalytics.logEvent(.reviewPromptRequested(trigger: trigger.analyticsName, appVersion: Self.appVersion))
        AppStore.requestReview(in: scene)
    }
}
