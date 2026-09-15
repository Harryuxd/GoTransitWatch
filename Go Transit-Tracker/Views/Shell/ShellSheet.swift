//
//  ShellSheet.swift
//  Go Transit-Tracker
//
//  A custom bottom sheet for the V2 shell. Unlike SwiftUI's `.sheet`, this stays
//  inside the root ZStack so the persistent map shows behind it and the floating
//  tab bar can render in front of (above) it. Detents: minimized peek (Map tab),
//  medium (default), large.
//
//  The drag gesture lives on the grabber header only, so the inner ScrollView
//  keeps its own scrolling without fighting the sheet drag.
//

import SwiftUI

enum ShellDetent: CaseIterable {
    case minimized
    case medium
    case large

    /// Fraction of the available height the sheet occupies at this detent.
    var fraction: CGFloat {
        switch self {
        case .minimized: return 0.16
        case .medium:    return 0.54
        case .large:     return 0.94
        }
    }
}

struct ShellSheetContainer<Content: View>: View {
    @Binding var detent: ShellDetent
    /// Height available for the sheet (full shell height, incl. safe area).
    let availableHeight: CGFloat
    @ViewBuilder var content: () -> Content

    @GestureState private var dragTranslation: CGFloat = 0

    private var minHeight: CGFloat { max(96, availableHeight * ShellDetent.minimized.fraction) }
    private var maxHeight: CGFloat { availableHeight * ShellDetent.large.fraction }

    private var targetHeight: CGFloat {
        max(minHeight, availableHeight * detent.fraction)
    }

    private var currentHeight: CGFloat {
        // Dragging up = negative translation → taller sheet.
        min(max(targetHeight - dragTranslation, minHeight * 0.8), maxHeight + 24)
    }

    var body: some View {
        VStack(spacing: 0) {
            grabber
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
        }
        .frame(height: currentHeight, alignment: .top)
        .frame(maxWidth: .infinity, alignment: .bottom)
        .background(ShellTheme.sheetBackground)
        .clipShape(UnevenRoundedRectangle(
            topLeadingRadius: ShellTheme.sheetCornerRadius,
            topTrailingRadius: ShellTheme.sheetCornerRadius,
            style: .continuous
        ))
        .shadow(color: Color.black.opacity(0.18), radius: 22, y: -4)
        .animation(.interactiveSpring(response: 0.34, dampingFraction: 0.86), value: detent)
    }

    private var grabber: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(ShellTheme.grabber)
                .frame(width: 40, height: 5)
                .padding(.top, 10)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity)
        .background(ShellTheme.sheetBackground)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 2)
                .updating($dragTranslation) { value, state, _ in
                    state = value.translation.height
                }
                .onEnded { value in
                    // Include a little predicted momentum for a natural snap.
                    let projected = value.translation.height + value.predictedEndTranslation.height * 0.25
                    let endHeight = targetHeight - projected
                    detent = nearestDetent(to: endHeight)
                }
        )
        .accessibilityElement()
        .accessibilityLabel("Sheet handle")
        .accessibilityHint("Swipe up or down to resize")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: detent = larger(than: detent)
            case .decrement: detent = smaller(than: detent)
            @unknown default: break
            }
        }
    }

    private func nearestDetent(to height: CGFloat) -> ShellDetent {
        ShellDetent.allCases.min(by: {
            abs(availableHeight * $0.fraction - height) < abs(availableHeight * $1.fraction - height)
        }) ?? .medium
    }

    private func larger(than detent: ShellDetent) -> ShellDetent {
        switch detent {
        case .minimized: return .medium
        case .medium:    return .large
        case .large:     return .large
        }
    }

    private func smaller(than detent: ShellDetent) -> ShellDetent {
        switch detent {
        case .large:     return .medium
        case .medium:    return .minimized
        case .minimized: return .minimized
        }
    }
}
