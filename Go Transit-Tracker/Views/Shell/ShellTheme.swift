//
//  ShellTheme.swift
//  Go Transit-Tracker
//
//  Flighty-style tokens for the Transit V2 shell (map + sheet + floating chrome).
//  Each color is a *dynamic* light/dark pair (same pattern as `FlightyTheme`'s
//  dynamic UIColors) so the shell follows Settings → Appearance. Light stays the
//  original white Flighty look; dark mirrors the ink/elevated/paper surfaces.
//

import SwiftUI

enum ShellTheme {
    // MARK: Dynamic color helpers

    /// A color that resolves to `light` or `dark` based on the trait style.
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    private static func hex(_ value: String) -> UIColor { UIColor(Color(hex: value)) }

    // Dark surface set (mirrors FlightyTheme's dark ink / elevated).
    private static let darkInk = UIColor(red: 0x23 / 255.0, green: 0x1F / 255.0, blue: 0x20 / 255.0, alpha: 1.0)
    private static let darkElevated = UIColor(red: 0x2C / 255.0, green: 0x28 / 255.0, blue: 0x29 / 255.0, alpha: 1.0)

    // Surfaces — white in light; ink/elevated in dark. Separation via hairline borders.
    static let sheetBackground = adaptive(light: .white, dark: darkInk)
    static let sheetSecondaryBackground = adaptive(light: .white, dark: darkElevated)
    static let cardBackground = adaptive(light: .white, dark: darkElevated)
    static let cardBorder = adaptive(light: hex("#E9E9EE"), dark: UIColor(white: 1.0, alpha: 0.10))
    static let grabber = adaptive(light: hex("#C7C7CC"), dark: UIColor(white: 1.0, alpha: 0.30))
    /// Grey field / chip pill (From/To menus, date chip, popular-station chips).
    static let fieldBackground = adaptive(light: hex("#F1F1F4"), dark: UIColor(white: 1.0, alpha: 0.10))

    // Text
    static let primaryText = adaptive(light: hex("#111114"), dark: .white)
    static let secondaryText = adaptive(light: hex("#6C6C70"), dark: UIColor(white: 1.0, alpha: 0.60))
    static let tertiaryText = adaptive(light: hex("#8E8E93"), dark: UIColor(white: 1.0, alpha: 0.42))

    // Accent — dark green on white (light), lime on ink (dark) to match dynamicLime.
    static let accent = adaptive(light: hex("#3E8314"), dark: hex("#B6DC79"))
    static let accentSoft = adaptive(
        light: hex("#3E8314").withAlphaComponent(0.12),
        dark: hex("#B6DC79").withAlphaComponent(0.20)
    )
    /// Foreground on a filled accent surface (selected chips, primary buttons).
    static let onAccent = adaptive(light: .white, dark: darkInk)

    // Status (readable on both surfaces)
    static let onTime = Color(hex: "#1E9E4A")
    static let late = Color(hex: "#D2453A")
    static let early = Color(hex: "#1E9E4A")
    /// Limited-stop / express trains in schedule lists.
    static let express = Color(hex: "#C9A227")

    // Layout
    static let sheetCornerRadius: CGFloat = 44
    static let cardRadius: CGFloat = 18
    static let horizontalPadding: CGFloat = 20
    /// Pinned tab titles (Home, My Trains, Union, …) below the sheet grabber.
    static let sheetHeaderTopPadding: CGFloat = 28
    static let sheetHeaderBottomPadding: CGFloat = 12
    /// Extra space below the title row where the header scrim fades to clear.
    static let sheetHeaderFadeHeight: CGFloat = 28
    /// Station sheet: taller fade under section pills so list rows don't read through tabs.
    static let stationSheetHeaderFadeHeight: CGFloat = 8
    /// Scroll top inset for a standard `ShellSheetHeader` (title + fade).
    static var sheetHeaderScrollInset: CGFloat {
        sheetHeaderTopPadding + 38 + sheetHeaderBottomPadding + sheetHeaderFadeHeight
    }
    /// Small uppercase section labels (Duration, Stops, Route…) — keep tight; large tracking reads loose on rounded body.
    static let sectionLabelTracking: CGFloat = 0.15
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

/// Pinned chrome scrim: fully opaque sheet color except the bottom `fadeHeight`, where
/// it fades to clear so scroll content dissolves under the header (tabs stay solid).
struct ShellSheetChromeFadeBackground: View {
    var fadeHeight: CGFloat = ShellTheme.sheetHeaderFadeHeight

    var body: some View {
        GeometryReader { geo in
            let h = max(geo.size.height, 1)
            let fadeStart = min(1, max(0, 1 - fadeHeight / h))
            LinearGradient(
                stops: [
                    .init(color: ShellTheme.sheetBackground, location: 0),
                    .init(color: ShellTheme.sheetBackground, location: fadeStart),
                    .init(color: ShellTheme.sheetBackground.opacity(0), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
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

// MARK: - Native Liquid Glass with material fallback

extension View {
    /// Circular control surface matching floating map / trip-detail chrome.
    @ViewBuilder
    func shellGlassCircle(interactive: Bool = true) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: Circle())
        } else {
            background(.regularMaterial, in: Circle())
                .overlay { Circle().stroke(ShellTheme.cardBorder, lineWidth: 1) }
        }
        #else
        background(.regularMaterial, in: Circle())
            .overlay { Circle().stroke(ShellTheme.cardBorder, lineWidth: 1) }
        #endif
    }

    @ViewBuilder
    func shellGlassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: Capsule())
        } else {
            background(.regularMaterial, in: Capsule())
                .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1) }
        }
        #else
        background(.regularMaterial, in: Capsule())
            .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1) }
        #endif
    }

    /// Trip detail / station sheet close and icon actions (matches `ShellTripDetailView`).
    @ViewBuilder
    func shellDetailGlassCircle(disabled: Bool = false) -> some View {
        if disabled {
            self
        } else {
            shellGlassCircle(interactive: true)
        }
    }

    /// Pins `header` above scroll content; list/scroll views scroll underneath the fade scrim.
    func shellPinnedHeader<Header: View>(
        @ViewBuilder header: () -> Header
    ) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            header()
        }
    }
}
