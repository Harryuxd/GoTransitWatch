//
//  ShellHaptics.swift
//  Go Transit-Tracker
//
//  Centralized tactile feedback engine for crisp, native interactions.
//

import UIKit
import SwiftUI

enum ShellHaptics {
    /// Whether haptic feedback is globally enabled by user preference.
    static var isEnabled: Bool {
        SharedDefaults.userDefaults().object(forKey: "settings.hapticsEnabled") as? Bool ?? true
    }

    // MARK: - Core Impacts

    /// Subtle physical tap for small buttons, quick taps, and info pills.
    static func lightImpact() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Crisp tactile feedback for station swap, primary actions, and sheet detent snaps.
    static func mediumImpact() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// Solid tactile thud for significant state changes (e.g. tracking train, starting Live Activity).
    static func heavyImpact() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    /// Sharp, precise click for picker wheels, line filters, and segmented buttons.
    static func rigidImpact() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    /// Soft cushioned feel for dragging, dismissals, or gentle sheet actions.
    static func softImpact() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    // MARK: - Selection

    /// Light discrete click for tab switching and list selection changes.
    static func selection() {
        guard isEnabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    // MARK: - Notifications

    /// Rewarding success feedback for saving a train, completing refresh, or setting a reminder.
    static func success() {
        guard isEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Warning feedback (e.g. train delayed, service alert).
    static func warning() {
        guard isEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    /// Error feedback (e.g. route not found, network failure).
    static func error() {
        guard isEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    // MARK: - Domain-Specific Haptics

    /// Turnaround sensation when swapping From and To stations.
    static func swap() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// Celebratory sensation when bookmarking/adding a train to My Trains.
    static func trainAdded() {
        guard isEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Clean removal sensation when untracking/deleting a train.
    static func trainRemoved() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// Live Activity started sensation.
    static func liveActivityStarted() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    /// Live Activity stopped sensation.
    static func liveActivityStopped() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// Gratifying completion sensation when pull-to-refresh completes.
    static func refreshCompleted() {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
