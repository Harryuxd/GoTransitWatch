//
//  ScheduledPlatformGradient.swift
//  Go Transit-Tracker
//
//  Animated amber→purple gradient for scheduled/predicted platform chips (text +
//  capsule border). Shared by the app (`ShellPlatformChip`) and Home Screen widgets.
//

import SwiftUI

enum ScheduledPlatformGradientPalette {
    /// Brighter amber, coral, pink and lavender keep small platform text legible
    /// against dark cards throughout every phase of the animation.
    static let darkColors: [Color] = [
        Color(hex: "#FFD46B"),
        Color(hex: "#FFAD91"),
        Color(hex: "#FF9EB5"),
        Color(hex: "#DBAEFA"),
        Color(hex: "#FF9EB5"),
        Color(hex: "#FFAD91"),
        Color(hex: "#FFD46B"),
    ]

    static let darkStaticGradient = LinearGradient(
        colors: Array(darkColors.prefix(4)),
        startPoint: .leading,
        endPoint: .trailing
    )

    static let colors: [Color] = [
        Color(hex: "#FFB300"),
        Color(hex: "#FF5E3A"),
        Color(hex: "#FF2D55"),
        Color(hex: "#AF52DE"),
        Color(hex: "#FF2D55"),
        Color(hex: "#FF5E3A"),
        Color(hex: "#FFB300"),
    ]

    static let staticGradient = LinearGradient(
        colors: [
            Color(hex: "#FFB300"),
            Color(hex: "#FF3B30"),
            Color(hex: "#FF2D55"),
            Color(hex: "#AF52DE"),
        ],
        startPoint: .leading,
        endPoint: .trailing
    )
}

// MARK: - Animated gradient slab (text mask + border mask share motion)

private struct ScheduledPlatformGradientSlab: View {
    let phase: CGFloat
    let reduceMotion: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let gradientWidth = max(width * 2.5, 140)
            let maxOffset = (gradientWidth - width) * 0.45

            Group {
                if reduceMotion {
                    if colorScheme == .dark {
                        ScheduledPlatformGradientPalette.darkStaticGradient
                    } else {
                        ScheduledPlatformGradientPalette.staticGradient
                    }
                } else {
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? ScheduledPlatformGradientPalette.darkColors
                            : ScheduledPlatformGradientPalette.colors,
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: gradientWidth, height: height)
                    .position(x: width / 2, y: height / 2)
                    .offset(x: (phase * 2 - 1) * maxOffset, y: 0)
                }
            }
            .frame(width: width, height: height)
        }
    }
}

// MARK: - Text

private struct ScheduledPlatformTextGradientModifier: ViewModifier {
    let active: Bool
    let phase: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            content
                .opacity(0)
                .overlay {
                    ScheduledPlatformGradientSlab(phase: phase, reduceMotion: reduceMotion)
                        .allowsHitTesting(false)
                }
                .mask(content)
        } else {
            content
        }
    }
}

// MARK: - Border

struct ScheduledPlatformGradientCapsuleBorder: View {
    var lineWidth: CGFloat = 1.2
    let phase: CGFloat
    var cornerRadius: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScheduledPlatformGradientSlab(phase: phase, reduceMotion: reduceMotion)
            .mask {
                if let cornerRadius {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(lineWidth: lineWidth)
                } else {
                    Capsule().strokeBorder(lineWidth: lineWidth)
                }
            }
            .allowsHitTesting(false)
    }
}

// MARK: - Combined appearance (synced phase)

private struct ScheduledPlatformAppearanceModifier: ViewModifier {
    let active: Bool
    var borderLineWidth: CGFloat = 1.2
    var cornerRadius: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .modifier(ScheduledPlatformTextGradientModifier(active: active, phase: phase))
            .background {
                if active {
                    ScheduledPlatformGradientCapsuleBorder(lineWidth: borderLineWidth, phase: phase, cornerRadius: cornerRadius)
                        .padding(1)
                }
            }
            .onAppear {
                guard active, !reduceMotion, phase == 0 else { return }
                withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                    phase = 1
                }
            }
            .onChange(of: active) { _, isActive in
                guard isActive, !reduceMotion else { return }
                if isActive, phase == 0 {
                    withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                        phase = 1
                    }
                }
            }
    }
}

extension View {
    /// Moving rainbow gradient on labels (scheduled / predicted platform tokens).
    func scheduledPlatformTextGradient(active: Bool, phase: CGFloat) -> some View {
        modifier(ScheduledPlatformTextGradientModifier(active: active, phase: phase))
    }

    /// Text gradient + matching animated capsule border (platform chips).
    func scheduledPlatformAppearance(active: Bool, borderLineWidth: CGFloat = 1.2, cornerRadius: CGFloat? = nil) -> some View {
        modifier(ScheduledPlatformAppearanceModifier(active: active, borderLineWidth: borderLineWidth, cornerRadius: cornerRadius))
    }

    /// Legacy alias used in a few call sites.
    func scheduledTextGradient(active: Bool) -> some View {
        scheduledPlatformAppearance(active: active)
    }
}
