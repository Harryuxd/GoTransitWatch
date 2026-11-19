//
//  ShellTheme.swift
//  Go Transit-Tracker
//
//  Tokens for the Transit V2 shell (map + sheet + floating chrome).
//  Named asset colors provide light/dark pairs so the shell follows
//  Settings → Appearance. Light stays the
//  original white look; dark mirrors the ink/elevated/paper surfaces.
//

import SwiftUI

enum ShellTheme {
    // Named asset colors resolve their light/dark appearance automatically.
    static let sheetBackground = Color("ThemeSheet")
    static let sheetSecondaryBackground = Color("ThemeElevated")
    static let cardBackground = Color("ThemeCard")
    static let cardBorder = Color("ThemeCardBorder")
    static let grabber = Color("ThemeGrabber")
    static let fieldBackground = Color("ThemeField")
    static let primaryText = Color("ThemePrimaryText")
    static let secondaryText = Color("ThemeSecondaryText")
    static let tertiaryText = Color("ThemeTertiaryText")
    static let accent = Color("ThemeAccent")
    static let accentSoft = Color("ThemeAccentSoft")
    static let onAccent = Color("ThemeOnAccent")
    static let onTime = Color("StatusOnTime")
    /// Late / delay text. Lighter in Dark Mode so it reads at 4.5:1 on cards.
    static let late = Color("StatusLateText")
    /// Solid late fill behind white text (badges); keeps white text legible in both modes.
    static let lateFill = Color("StatusLate")
    static let early = Color("StatusOnTime")
    static let express = Color("ServiceExpress")

    // Layout
    /// nil keeps the system sheet radius, which follows the display's own corners
    /// (iPhone Duo's differ from other iPhones); a fixed value wouldn't match them.
    static let sheetCornerRadius: CGFloat? = nil
    static let cardRadius: CGFloat = 18
    static let horizontalPadding: CGFloat = 20
    /// Pinned tab titles (Home, My Trips, Union, …) below the sheet grabber.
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

/// White rounded card matching the light sheet look (used across V2).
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

    /// Green-tinted Liquid Glass capsule for a positive call-to-action (e.g.
    /// "Show Monday trains"), with a tinted-material fallback before iOS 26.
    @ViewBuilder
    func shellGreenGlassCapsule(tint: Color = ShellTheme.onTime) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(), in: Capsule())
        } else {
            background(tint.opacity(0.18), in: Capsule())
                .overlay { Capsule().stroke(tint.opacity(0.55), lineWidth: 1) }
        }
        #else
        background(tint.opacity(0.18), in: Capsule())
            .overlay { Capsule().stroke(tint.opacity(0.55), lineWidth: 1) }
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

// MARK: - Floating surfaces

/// Shape of the wide shell's floating panel and pane: concentric with the display's
/// corners (iOS 26+), so with an even gap to the screen edge the curves run parallel.
/// Falls back to a fixed radius where concentric shapes aren't available.
struct ShellFloatingCardShape: Shape {
    func path(in rect: CGRect) -> Path {
        if #available(iOS 26.0, *) {
            return ConcentricRectangle(corners: .concentric(minimum: 24), isUniform: true).path(in: rect)
        }
        return RoundedRectangle(cornerRadius: 24, style: .continuous).path(in: rect)
    }
}
