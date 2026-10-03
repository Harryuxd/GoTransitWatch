import SwiftUI

//
//  OnboardingDynamicIslandPill.swift
//  Go Transit-Tracker
//
//  Floating Dynamic Island–style pills scattered around the onboarding feature
//  pages (ref: Figma node 19:139). Each pill mimics a GO Live Activity glance:
//  a leading glyph, a compact label, and an optional trailing value. Pills gently
//  breathe in/out so onboarding feels alive without stealing focus.
//

struct OnboardingDynamicIslandPill: View {
    enum Style {
        case onTime
        case arriving
        case delay
        case track

        var tint: Color {
            switch self {
            case .onTime, .arriving, .track: return Color.lime
            case .delay: return Color(hex: "#FFB020")
            }
        }

        var systemImage: String {
            switch self {
            case .onTime: return "checkmark.circle.fill"
            case .arriving: return "tram.fill"
            case .delay: return "exclamationmark.triangle.fill"
            case .track: return "mappin.circle.fill"
            }
        }
    }

    let style: Style
    let title: String
    var trailing: String? = nil

    @State private var animate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: style.systemImage)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(style.tint)

            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white)
                .lineLimit(1)

            if let trailing {
                Text(trailing)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(style.tint)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.92))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(style.tint.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.5), radius: 14, x: 0, y: 8)
        .scaleEffect(animate ? 1.0 : 0.965)
        .opacity(animate ? 1.0 : 0.9)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                animate = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([title, trailing].compactMap { $0 }.joined(separator: ", "))
    }
}
