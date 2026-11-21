//
//  ShellProPreviewTeaser.swift
//  Go Transit-Tracker
//
//  Free riders see the next couple of real departures; the rest of the board is
//  replaced by generic (non-data) blurred rows under a white "Subscribe to Pro"
//  overlay. No real schedule is rendered behind the scrim, so nothing beyond the
//  free preview leaks.
//

import SwiftUI

struct ShellProPreviewTeaser: View {
    var title: String = "Subscribe to Pro to see all trips"
    var subtitle: String = "Unlock the full day's schedule, trip planning, and more."
    /// Enough placeholder rows to reach the bottom of the screen on iPhone and iPad.
    var rowCount: Int = 6
    let onUnlock: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }
    private var ink: Color { isDark ? .white : .black }

    var body: some View {
        ZStack {
            // Generic shimmer rows — purely decorative, never real departures.
            VStack(spacing: 0) {
                ForEach(0..<rowCount, id: \.self) { _ in
                    ShellScheduleSkeletonRow()
                }
            }
            .blur(radius: 7)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            scrim
                .overlay(alignment: .top) { content }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var scrim: some View {
        if reduceTransparency {
            (isDark ? Color.black : Color.white).opacity(0.92)
        } else {
            Rectangle().fill(.ultraThinMaterial)
                .background((isDark ? Color.black : Color.white).opacity(isDark ? 0.7 : 0.55))
        }
    }

    private var content: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ink.opacity(0.85))

            Text(LocalizedStringKey(title))
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(ink.opacity(0.95))
                .multilineTextAlignment(.center)

            Text(LocalizedStringKey(subtitle))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ink.opacity(isDark ? 0.75 : 0.6))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            ShellGetProButton(action: onUnlock)
                .padding(.top, 2)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }
}
