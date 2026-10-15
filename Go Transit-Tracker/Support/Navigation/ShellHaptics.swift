//
//  ShellHaptics.swift
//  Go Transit-Tracker
//
//  Centralized tactile feedback engine for crisp, native interactions.
//  Configured uniformly to use heavy impact as requested for prominent tactile feedback.
//

import UIKit
import SwiftUI

enum ShellHaptics {
    /// Whether haptic feedback is globally enabled by user preference.
    static var isEnabled: Bool {
        SharedDefaults.userDefaults().object(forKey: "settings.hapticsEnabled") as? Bool ?? true
    }

    // MARK: - Core Heavy Impact

    /// Solid tactile impact used uniformly across interactions.
    static func heavyImpact() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    // MARK: - Aliased Feedbacks (All Route to Heavy Impact)

    static func lightImpact() {
        heavyImpact()
    }

    static func mediumImpact() {
        heavyImpact()
    }

    static func rigidImpact() {
        heavyImpact()
    }

    static func softImpact() {
        heavyImpact()
    }

    static func selection() {
        heavyImpact()
    }

    static func success() {
        heavyImpact()
    }

    static func warning() {
        heavyImpact()
    }

    static func error() {
        heavyImpact()
    }

    // MARK: - Domain-Specific Actions

    static func swap() {
        heavyImpact()
    }

    static func trainAdded() {
        heavyImpact()
    }

    static func trainRemoved() {
        heavyImpact()
    }

    static func liveActivityStarted() {
        heavyImpact()
    }

    static func liveActivityStopped() {
        heavyImpact()
    }

    static func refreshCompleted() {
        heavyImpact()
    }

    // MARK: - Tab bar (opt-in, off by default)

    /// Every tab switch — including re-tapping the already-active tab — fired a
    /// heavy impact, which felt excessive for routine navigation. Off by default;
    /// the master Haptics toggle stays the final say for everything else.
    static var isNavBarEnabled: Bool {
        SharedDefaults.userDefaults().object(forKey: "settings.navBarHapticsEnabled") as? Bool ?? false
    }

    static func navBarSelection() {
        guard isEnabled, isNavBarEnabled else { return }
        heavyImpact()
    }
}
