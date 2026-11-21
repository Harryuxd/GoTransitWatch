//
//  TrackTrainButton.swift
//  Go Transit-Tracker
//
//  Stars a train onto the Tracked tab (persists until untracked) and starts /
//  stops the in-trip Live Activity when Activities are allowed. Circle style
//  sits beside “Remind me”; capsule style fills that row after departure.
//  New tracking requires GO transit watch Pro; untrack stays available for saved trips.
//

import SwiftUI

struct TrackTrainButton: View {
    enum Style {
        /// Compact circle + caption under the icon (default beside Remind me).
        case circle
        /// Full-width lime capsule matching “Remind me to leave”.
        case capsule
    }

    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @State private var showOfflineAlert = false
    let payload: TripReminderPayload
    var size: CGFloat = 44
    var style: Style = .circle

    /// Filled star = on the Tracked list (may or may not have a live Island).
    private var isSaved: Bool {
        tracker.isSaved(tripID: payload.id)
    }

    var body: some View {
        Button {
            Task {
                do {
                    try await tracker.toggleTracking(for: payload)
                } catch {
                    if let trackingError = error as? TrackingError {
                        switch trackingError {
                        case .premiumRequired:
                            entitlementManager.presentPaywall(source: .tracking, bypassSessionLimit: true)
                        case .offline:
                            ShellHaptics.error()
                            showOfflineAlert = true
                        }
                    }
                }
            }
        } label: {
            switch style {
            case .circle:
                circleLabel
            case .capsule:
                capsuleLabel
            }
        }
        .buttonStyle(.plain)
        .alert("Cannot Track While Offline", isPresented: $showOfflineAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("You’re currently offline. Connect to the internet to track trains.")
        }
        .accessibilityLabel(isSaved ? String(localized: "Untrack train") : String(localized: "Track train"))
        .accessibilityHint(
            isSaved
                ? String(localized: "Removes this train from Tracked and ends any Live Activity")
                : String(localized: "Saves this train on Tracked and shows a Live Activity until you arrive")
        )
    }

    private var circleLabel: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(isSaved ? Color.lime : Color.elevatedInk)
                    .overlay(
                        Circle()
                            .stroke(isSaved ? Color.lime : Color.paper.opacity(0.22), lineWidth: 1.5)
                    )
                Image(systemName: isSaved ? "checkmark" : "plus")
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(isSaved ? Color.contrastTextOnLime : Color.lime)
            }
            .frame(width: size, height: size)

            Text(isSaved ? String(localized: "Tracked") : String(localized: "Track"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSaved ? Color.lime : Color.paper.opacity(0.55))
                .lineLimit(1)
        }
    }

    /// Same capsule footprint as “Remind me to leave”, with the star icon kept.
    private var capsuleLabel: some View {
        HStack(spacing: 10) {
            Image(systemName: isSaved ? "checkmark" : "plus")
                .font(.system(size: 17, weight: .bold))
            Text(isSaved ? String(localized: "Tracked") : String(localized: "Track this train"))
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(isSaved ? Color.contrastTextOnLime : Color.lime)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(
            isSaved ? Color.lime : Color.elevatedInk,
            in: Capsule()
        )
        .overlay(
            Capsule()
                .stroke(isSaved ? Color.clear : Color.lime.opacity(0.45), lineWidth: 1.5)
        )
    }
}
