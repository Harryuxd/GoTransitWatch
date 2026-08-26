//
//  TrackTrainButton.swift
//  Go Transit-Tracker
//
//  Starts/stops the in-trip tracking Live Activity. Circle style sits beside
//  “Remind me”; capsule style fills that row after departure with
//  “Currently tracking” (icon kept).
//

import SwiftUI

struct TrackTrainButton: View {
    enum Style {
        /// Compact circle + caption under the icon (default beside Remind me).
        case circle
        /// Full-width lime capsule matching “Remind me to leave”.
        case capsule
    }

    @ObservedObject private var tracker = TrainTrackingManager.shared
    let payload: TripReminderPayload
    var size: CGFloat = 44
    var style: Style = .circle

    private var isActive: Bool {
        tracker.isTracking(tripID: payload.id)
    }

    var body: some View {
        Button {
            Task {
                await tracker.toggleTracking(for: payload)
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
        .accessibilityLabel(isActive ? "Stop tracking train" : "Track train")
        .accessibilityHint("Shows a Live Activity with live motion status until you arrive")
    }

    private var circleLabel: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(isActive ? Color.lime : Color.elevatedInk)
                    .overlay(
                        Circle()
                            .stroke(isActive ? Color.lime : Color.paper.opacity(0.22), lineWidth: 1.5)
                    )
                Image(systemName: isActive ? "location.fill" : "location")
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(isActive ? Color.ink : Color.lime)
            }
            .frame(width: size, height: size)

            Text(isActive ? "Tracking" : "Track")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isActive ? Color.lime : Color.paper.opacity(0.55))
                .lineLimit(1)
        }
    }

    /// Same capsule footprint as “Remind me to leave”, with the location icon kept.
    private var capsuleLabel: some View {
        HStack(spacing: 10) {
            Image(systemName: isActive ? "location.fill" : "location")
                .font(.system(size: 17, weight: .bold))
            Text(isActive ? "Currently tracking" : "Track this train")
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(isActive ? Color.ink : Color.lime)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(
            isActive ? Color.lime : Color.elevatedInk,
            in: Capsule()
        )
        .overlay(
            Capsule()
                .stroke(isActive ? Color.clear : Color.lime.opacity(0.45), lineWidth: 1.5)
        )
    }
}
