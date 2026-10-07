//
//  AppIconNotificationPreviewBanner.swift
//  Go Transit-Tracker
//
//  In-app mock of a lock-screen style notification banner. Uses AppIconPreview-*
//  assets tied to AppIconManager.currentIcon (not the system notification glyph).
//

import SwiftUI

struct AppIconNotificationPreviewBanner: View {
    enum Style {
        case settings
        case onboardingDark
    }

    @ObservedObject private var iconManager = AppIconManager.shared

    var width: CGFloat = 320
    var subtitle: String = "Lakeshore West delayed ~6 min"
    var style: Style = .settings

    var body: some View {
        HStack(spacing: 12) {
            Image(iconManager.currentIcon.previewAssetName)
                .resizable()
                .scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("GO transit watch")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(titleColor)
                Text(subtitle)
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundStyle(bodyColor)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Text("now")
                .font(.system(size: 13, weight: .regular, design: .rounded))
                .foregroundStyle(timestampColor)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: width)
        .background(background)
        .overlay(border)
        .shadow(color: shadowColor, radius: shadowRadius, x: 0, y: shadowY)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example notification: \(subtitle)")
    }

    private var titleColor: Color {
        switch style {
        case .settings: return ShellTheme.primaryText
        case .onboardingDark: return .white
        }
    }

    private var bodyColor: Color {
        switch style {
        case .settings: return ShellTheme.secondaryText
        case .onboardingDark: return .white.opacity(0.85)
        }
    }

    private var timestampColor: Color {
        switch style {
        case .settings: return ShellTheme.secondaryText.opacity(0.8)
        case .onboardingDark: return .white.opacity(0.5)
        }
    }

    @ViewBuilder
    private var background: some View {
        switch style {
        case .settings:
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(ShellTheme.cardBackground)
        case .onboardingDark:
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
        }
    }

    @ViewBuilder
    private var border: some View {
        switch style {
        case .settings:
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        case .onboardingDark:
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        }
    }

    private var shadowColor: Color {
        style == .onboardingDark ? Color.black.opacity(0.5) : .clear
    }

    private var shadowRadius: CGFloat { style == .onboardingDark ? 20 : 0 }
    private var shadowY: CGFloat { style == .onboardingDark ? 12 : 0 }
}
