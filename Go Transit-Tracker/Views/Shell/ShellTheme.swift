//
//  ShellTheme.swift
//  Go Transit-Tracker
//
//  Light Flighty-style tokens used only by the Transit V2 shell (map + sheet +
//  floating chrome). Kept separate from the global dark `FlightyTheme` tokens so
//  the rest of the app is untouched. The V2 shell forces a light color scheme so
//  the map + sheet read like Flighty's home.
//

import SwiftUI

enum ShellTheme {
    // Surfaces
    static let sheetBackground = Color.white
    static let sheetSecondaryBackground = Color(hex: "#F2F2F7")
    static let cardBackground = Color.white
    static let cardBorder = Color(hex: "#E5E5EA")
    static let grabber = Color(hex: "#C7C7CC")

    // Text
    static let primaryText = Color(hex: "#111114")
    static let secondaryText = Color(hex: "#6C6C70")
    static let tertiaryText = Color(hex: "#8E8E93")

    // Accent — darker lime so it reads on white (matches dynamicLime light value).
    static let accent = Color(hex: "#3E8314")
    static let accentSoft = Color(hex: "#3E8314").opacity(0.12)

    // Status
    static let onTime = Color(hex: "#1E9E4A")
    static let late = Color(hex: "#D2453A")
    static let early = Color(hex: "#1E9E4A")

    // Layout
    static let sheetCornerRadius: CGFloat = 28
    static let cardRadius: CGFloat = 18
    static let horizontalPadding: CGFloat = 20
    /// Vertical room reserved at the bottom of sheet content so the floating
    /// tab bar + search FAB never cover the last row.
    static let chromeInset: CGFloat = 96

    static func statusColor(for status: DepartureStatus) -> Color {
        switch status {
        case .delayed:   return late
        case .cancelled: return late
        case .departed:  return tertiaryText
        default:         return onTime
        }
    }
}

/// White rounded card matching the Flighty light sheet look (used across V2).
struct ShellCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                    .stroke(ShellTheme.cardBorder, lineWidth: 1)
            }
    }
}
