//
//  AppStoreReviewPromptCoordinator.swift
//  Go Transit-Tracker
//
//  Native App Store review prompt after the rider's first My Trains save completes
//  its journey — or when they open that trip's detail, whichever comes first.
//

import Foundation
import StoreKit
import UIKit

enum AppStoreReviewPromptPolicy {
    struct State: Equatable {
        var hasPresented: Bool
        var armedTripIdentity: String?
        var tripFinishedPending: Bool
    }

    enum Trigger: Equatable {
        case tripDetail
        case tripFinishedWhileActive
        case appActiveAfterFinish
    }

    static func matchesArmed(identity armed: String?, payloadIdentity: String) -> Bool {
        guard let armed, !armed.isEmpty else { return false }
        return armed == payloadIdentity
    }

    static func shouldPresent(state: State, trigger: Trigger) -> Bool {
        guard !state.hasPresented else { return false }
        guard state.armedTripIdentity != nil else { return false }
        switch trigger {
        case .tripDetail:
            return true
        case .tripFinishedWhileActive, .appActiveAfterFinish:
            return state.tripFinishedPending
        }
    }
}

@MainActor
final class AppStoreReviewPromptCoordinator {
    static let shared = AppStoreReviewPromptCoordinator()

    private enum Key {
        static let hasPresented = "appStoreReview.hasPresented"
        static let armedTripIdentity = "appStoreReview.armedTripIdentity"
        static let tripFinishedPending = "appStoreReview.tripFinishedPending"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = SharedDefaults.userDefaults()) {
        self.defaults = defaults
    }

    func registerMyTrainsSave(payload: TripReminderPayload) {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        guard !defaults.bool(forKey: Key.hasPresented) else { return }
        guard defaults.string(forKey: Key.armedTripIdentity) == nil else { return }
        let identity = TrainTrackingManager.savedTripIdentity(for: payload)
        defaults.set(identity, forKey: Key.armedTripIdentity)
    }

    func registerTripDetailOpened(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        let identity = TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to)
        guard isArmedTrip(identity: identity) else { return }
        schedulePresentation(trigger: .tripDetail)
    }

    func registerTripFinished(payload: TripReminderPayload) {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        let identity = TrainTrackingManager.savedTripIdentity(for: payload)
        guard isArmedTrip(identity: identity) else { return }
        defaults.set(true, forKey: Key.tripFinishedPending)

        if UIApplication.shared.applicationState == .active {
            schedulePresentation(trigger: .tripFinishedWhileActive)
        }
    }

    /// Call after foreground prune so a finish that happened off-device can prompt.
    func handleAppBecameActive() {
        guard AppSettings.shared.hasCompletedOnboarding else { return }
        guard defaults.bool(forKey: Key.tripFinishedPending) else { return }
        schedulePresentation(trigger: .appActiveAfterFinish)
    }

    #if DEBUG
    func resetForDebug() {
        defaults.removeObject(forKey: Key.hasPresented)
        defaults.removeObject(forKey: Key.armedTripIdentity)
        defaults.removeObject(forKey: Key.tripFinishedPending)
    }
    #endif

    private func isArmedTrip(identity: String) -> Bool {
        AppStoreReviewPromptPolicy.matchesArmed(
            identity: defaults.string(forKey: Key.armedTripIdentity),
            payloadIdentity: identity
        )
    }

    private func schedulePresentation(trigger: AppStoreReviewPromptPolicy.Trigger) {
        let state = currentState()
        guard AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: trigger) else { return }

        Task { @MainActor in
            // Let the trip sheet or tab transition settle before the system sheet.
            try? await Task.sleep(for: .milliseconds(900))
            guard AppStoreReviewPromptPolicy.shouldPresent(state: currentState(), trigger: trigger) else { return }
            presentSystemReview()
        }
    }

    private func currentState() -> AppStoreReviewPromptPolicy.State {
        AppStoreReviewPromptPolicy.State(
            hasPresented: defaults.bool(forKey: Key.hasPresented),
            armedTripIdentity: defaults.string(forKey: Key.armedTripIdentity),
            tripFinishedPending: defaults.bool(forKey: Key.tripFinishedPending)
        )
    }

    private func presentSystemReview() {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }

        defaults.set(true, forKey: Key.hasPresented)
        defaults.removeObject(forKey: Key.armedTripIdentity)
        defaults.set(false, forKey: Key.tripFinishedPending)
        AppStore.requestReview(in: scene)
    }
}
