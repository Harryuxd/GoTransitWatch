//
//  ShellSubpageHeader.swift
//  Go Transit-Tracker
//
//  Standard header for settings subpages and sheets:
//  • Top-left circular back button (matching trip details button size: 46x46).
//  • Centered bold title (matching App Icon header style: 18pt bold).
//  • Matching trailing balance spacer (or optional trailing action) so title stays centered.
//  • Pinned or aligned with crisp white/sheetBackground surface.
//

import SwiftUI

struct ShellSubpageHeader<Trailing: View>: View {
    let title: String
    var backIcon: String = "chevron.left"
    var onBack: (() -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing

    @Environment(\.dismiss) private var dismiss
    @Environment(\.shellPaneClose) private var paneClose
    /// True on a page pushed in a NavigationStack (e.g. Transit maps from Settings).
    @Environment(\.isPresented) private var isPushed

    /// The pane's close, only on a pane's first page; a pushed page goes back instead.
    private var closesPane: Bool { onBack == nil && paneClose != nil && !isPushed }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                ShellHaptics.heavyImpact()
                if let onBack {
                    onBack()
                } else if closesPane, let paneClose {
                    paneClose()
                } else {
                    dismiss()
                }
            } label: {
                // In the pane this closes rather than goes back.
                Image(systemName: closesPane ? "xmark" : backIcon)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .frame(width: 46, height: 46)
                    .background(ShellTheme.cardBackground, in: Circle())
                    .overlay {
                        Circle().stroke(ShellTheme.cardBorder, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(closesPane ? "Close" : "Back")

            Spacer(minLength: 8)

            Text(LocalizedStringKey(title))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 8)

            Group {
                if Trailing.self == EmptyView.self {
                    Color.clear
                        .frame(width: 46, height: 46)
                } else {
                    trailing()
                        .frame(minWidth: 46, minHeight: 46)
                }
            }
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        // In the pane, the same top inset as Settings, so the close button lines up
        // with the one it replaced and clears the pane's rounded corner.
        .padding(.top, paneClose == nil ? 14 : ShellTheme.sheetHeaderTopPadding)
        .padding(.bottom, 12)
        .background(ShellTheme.sheetBackground)
    }
}

extension ShellSubpageHeader where Trailing == EmptyView {
    init(title: String, backIcon: String = "chevron.left", onBack: (() -> Void)? = nil) {
        self.init(title: title, backIcon: backIcon, onBack: onBack) { EmptyView() }
    }
}
