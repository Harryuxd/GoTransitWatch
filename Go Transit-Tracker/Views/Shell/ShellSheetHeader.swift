//
//  ShellSheetHeader.swift
//  Go Transit-Tracker
//
//  Fixed header for V2 sheet tabs: a large bold title on the
//  left and an optional trailing control on the right (alerts button, filter
//  menu, …). Use with `.shellPinnedHeader { ShellSheetHeader(...) }` so scroll
//  content passes under the bottom fade scrim.
//

import SwiftUI

struct ShellSheetHeader<Trailing: View>: View {
    let title: String
    let topPadding: CGFloat
    let showsBottomFade: Bool
    private let trailing: Trailing
    /// In the wide layout's pane there's no swipe to dismiss, so title-only headers
    /// (Settings, an alert) show a close button there.
    @Environment(\.shellPaneClose) private var paneClose
    /// On iPhone Duo the pane meets the status column on its trailing edge, so the
    /// close button moves to the leading edge (as trip details does).
    @Environment(\.shellPaneCloseOnLeadingEdge) private var closesOnLeadingEdge

    private var leadingPaneClose: (() -> Void)? {
        Trailing.self == EmptyView.self && closesOnLeadingEdge ? paneClose : nil
    }

    init(
        title: String,
        topPadding: CGFloat = ShellTheme.sheetHeaderTopPadding,
        showsBottomFade: Bool = true,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.topPadding = topPadding
        self.showsBottomFade = showsBottomFade
        self.trailing = trailing()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                if let leadingPaneClose {
                    ShellPaneCloseButton(action: leadingPaneClose)
                }
                Text(LocalizedStringKey(title))
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                Group {
                    if Trailing.self == EmptyView.self, let paneClose, leadingPaneClose == nil {
                        ShellPaneCloseButton(action: paneClose)
                    } else {
                        trailing
                    }
                }
                .shellClearsStatusColumn()
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.top, topPadding)
            .padding(.bottom, ShellTheme.sheetHeaderBottomPadding)

            if showsBottomFade {
                Color.clear
                    .frame(height: ShellTheme.sheetHeaderFadeHeight)
            }
        }
        .background {
            if showsBottomFade {
                ShellSheetChromeFadeBackground()
                    .ignoresSafeArea(edges: .top)
            } else {
                ShellTheme.sheetBackground
                    .ignoresSafeArea(edges: .top)
            }
        }
    }
}

// MARK: - Convenience initializers

extension ShellSheetHeader where Trailing == EmptyView {
    /// Title-only header (Settings, …).
    init(title: String, showsBottomFade: Bool = true) {
        self.init(title: title, showsBottomFade: showsBottomFade) { EmptyView() }
    }
}

extension ShellSheetHeader where Trailing == ShellHeaderAlertsButton {
    /// Header with the yellow warning (⚠︎) alerts button.
    init(
        title: String,
        onAlerts: (() -> Void)?,
        alertsUnread: Bool = false,
        showsBottomFade: Bool = true
    ) {
        self.init(title: title, showsBottomFade: showsBottomFade) {
            ShellHeaderAlertsButton(onAlerts: onAlerts, alertsUnread: alertsUnread)
        }
    }
}

/// Circular yellow warning-triangle alerts button used in most V2 headers.
struct ShellHeaderAlertsButton: View {
    var onAlerts: (() -> Void)?
    var alertsUnread: Bool = false

    private static let warningYellow = Color("StatusWarningIcon")

    var body: some View {
        if let onAlerts {
            Button(action: onAlerts) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Self.warningYellow)
                    .frame(width: 38, height: 38)
                    .background(ShellTheme.cardBackground, in: Circle())
                    .overlay { Circle().stroke(ShellTheme.cardBorder, lineWidth: 1) }
                    .overlay(alignment: .topTrailing) {
                        if alertsUnread {
                            Circle()
                                .fill(ShellTheme.late)
                                .frame(width: 9, height: 9)
                                .overlay { Circle().stroke(ShellTheme.sheetBackground, lineWidth: 1.5) }
                                .offset(x: 1, y: -1)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(alertsUnread ? "Alerts, unread" : "Alerts")
        }
    }
}

/// Circular header control (icon in a bordered circle) for custom trailing
/// actions like the Union sort/filter menu. When `isActive`, it inverts to a
/// solid dark fill (no green outline) so the on-state reads clearly.
struct ShellHeaderCircleButton: View {
    let systemName: String
    var isActive: Bool = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(isActive ? ShellTheme.sheetBackground : ShellTheme.primaryText)
            .frame(width: 44, height: 44)
            .background(isActive ? ShellTheme.primaryText : ShellTheme.cardBackground, in: Circle())
            .overlay {
                if !isActive {
                    Circle().stroke(ShellTheme.cardBorder, lineWidth: 1)
                }
            }
    }
}

/// Bottom fade for a multi-row pinned chrome block (e.g. Home search controls).
struct ShellPinnedChromeFadeFooter: View {
    var body: some View {
        ShellSheetChromeFadeBackground()
            .frame(height: ShellTheme.sheetHeaderFadeHeight)
    }
}

/// Close button for views shown in the wide layout's secondary pane.
struct ShellPaneCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Close", systemImage: "xmark")
                .labelStyle(.iconOnly)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .shellGlassCircle()
        }
        .buttonStyle(.plain)
    }
}

/// Root content of a `NavigationStack` shown in the wide layout's pane. The stack
/// inherits the window's trailing inset (iPhone Duo's vertical bar) even though the
/// pane stops short of the bar, leaving a dead band; drop it there, and only there.
private struct ShellPaneNavigationContent: ViewModifier {
    @Environment(\.shellPaneClose) private var paneClose

    func body(content: Content) -> some View {
        content.ignoresSafeArea(.container, edges: paneClose == nil ? [] : .trailing)
    }
}

extension View {
    func shellPaneNavigationContent() -> some View {
        modifier(ShellPaneNavigationContent())
    }
}

// MARK: - iPhone Duo status column

/// Width of iPhone Duo's vertical status column on the closed display (0 elsewhere).
/// Measured from the root map's trailing safe area, because the home sheet's own
/// safe area doesn't include it.
private struct ShellStatusColumnInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var shellStatusColumnInset: CGFloat {
        get { self[ShellStatusColumnInsetKey.self] }
        set { self[ShellStatusColumnInsetKey.self] = newValue }
    }
}

/// True while the iPhone map shows its own floating Settings button (sheet below
/// full height), so tab headers drop their duplicate gear.
private struct ShellSettingsOnMapKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var shellSettingsOnMap: Bool {
        get { self[ShellSettingsOnMapKey.self] }
        set { self[ShellSettingsOnMapKey.self] = newValue }
    }
}

/// Moves a header's trailing control out from under the status column, but only
/// while it's level with it. A lower sheet keeps the control top-right, as on iPhone.
private struct ShellClearsStatusColumn: ViewModifier {
    @Environment(\.shellStatusColumnInset) private var inset
    @State private var minY: CGFloat = 0

    func body(content: Content) -> some View {
        let isBesideColumn = inset > 0 && minY < ShellStatusColumn.bottom
        content
            .padding(.trailing, isBesideColumn ? max(0, inset + 8 - ShellTheme.horizontalPadding) : 0)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { minY = $0 }
    }
}

/// Reports whether this view sits level with the status column — on iPhone Duo's closed
/// display, that's a header in a full-height sheet.
private struct ShellReportsBesideStatusColumn: ViewModifier {
    @Environment(\.shellStatusColumnInset) private var inset
    @Binding var isBeside: Bool
    @State private var minY: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { minY = $0 }
            .onChange(of: inset > 0 && minY < ShellStatusColumn.bottom, initial: true) { _, beside in
                if isBeside != beside { isBeside = beside }
            }
    }
}

enum ShellStatusColumn {
    /// The column (camera, time, status icons) ends about 150pt down the closed display.
    static let bottom: CGFloat = 160
}

/// Header controls floating in the sheet's bottom-trailing corner, used while the
/// header is level with the status column (as the Routes line filter does).
struct ShellFloatingHeaderControls<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            content
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }
}

extension View {
    func shellClearsStatusColumn() -> some View {
        modifier(ShellClearsStatusColumn())
    }

    func shellReportsBesideStatusColumn(_ isBeside: Binding<Bool>) -> some View {
        modifier(ShellReportsBesideStatusColumn(isBeside: isBeside))
    }
}

// MARK: - Full-width trip controls on the closed Duo display

private struct ShellUsesClosedDuoTripControlsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var shellUsesClosedDuoTripControls: Bool {
        get { self[ShellUsesClosedDuoTripControlsKey.self] }
        set { self[ShellUsesClosedDuoTripControlsKey.self] = newValue }
    }
}

private struct ShellClosedDuoTripControls: ViewModifier {
    @Environment(\.shellUsesWideLayout) private var usesWideLayout

    func body(content: Content) -> some View {
        ShellToolbarVerticalEdgeReader { edge in
            if #available(iOS 27.1, *), edge != nil, !usesWideLayout {
                content
                    .environment(\.shellUsesClosedDuoTripControls, true)
                    .toolbarVerticalBehavior(.disabled)
                    .ignoresSafeArea(.container, edges: .trailing)
            } else {
                content
            }
        }
    }
}

extension View {
    func shellClosedDuoTripControls() -> some View {
        modifier(ShellClosedDuoTripControls())
    }
}

private struct ShellPanelCollapseActionKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var shellPanelCollapseAction: (() -> Void)? {
        get { self[ShellPanelCollapseActionKey.self] }
        set { self[ShellPanelCollapseActionKey.self] = newValue }
    }
}

struct ShellPanelCollapseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sidebar.leading")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ShellTheme.secondaryText)
                .frame(width: 44, height: 44)
                .shellGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hide routes panel")
    }
}
