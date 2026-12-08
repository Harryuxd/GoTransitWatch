//
//  ShellFreePreviewGiftSheet.swift
//  Go Transit-Tracker
//
//  Bottom sheet shown once when a remote preview grant (`FreePreviewRemoteConfig`) adds
//  free Pro days for a rider from an earlier install. Styled like the What's New sheet.
//

import SwiftUI

struct ShellFreePreviewGiftSheet: View {
    let gift: FreePreviewGift
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image("FreePreviewGift")
                .resizable()
                .scaledToFit()
                .frame(width: 112, height: 112)
                .scaleEffect(revealed || reduceMotion ? 1 : 0.6)
                .rotationEffect(.degrees(revealed || reduceMotion ? 0 : -8))
                .animation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.6).delay(0.1),
                           value: revealed)
                .accessibilityHidden(true)
                .padding(.bottom, 16)

            Text(title)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(ShellTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 10)

            Text(message)
                .font(.system(size: 17))
                .foregroundStyle(ShellTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 24)

            doneButton
                .accessibilityIdentifier("previewGift.done")
        }
        .padding(.horizontal, 32)
        .padding(.top, 36)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ShellTheme.sheetBackground.ignoresSafeArea())
        .opacity(revealed ? 1 : 0)
        .offset(y: revealed || reduceMotion ? 0 : 14)
        .animation(reduceMotion ? .easeOut(duration: 0.25) : .spring(response: 0.5, dampingFraction: 0.85),
                   value: revealed)
        .onAppear { revealed = true }
    }

    private var title: String {
        String(localized: "\(gift.days) more days of Pro, on us",
               comment: "Gift sheet title when the rider receives extra free Pro days. %lld is the number of days, usually 30.")
    }

    private var message: String {
        let end = gift.endsAt.formatted(date: .long, time: .omitted)
        return String(localized: "Thanks for riding with GO transit watch. Every Pro feature is unlocked until \(end). No payment needed.",
                      comment: "Gift sheet message. %@ is the date the free Pro access ends, e.g. 'January 7, 2027'. Keep 'GO transit watch' untranslated.")
    }

    @ViewBuilder
    private var doneButton: some View {
        if #available(iOS 26.0, *) {
            Button(action: onDone) { doneLabel }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(ShellTheme.accent)
        } else {
            Button(action: onDone) {
                doneLabel
                    .frame(minHeight: 52)
                    .background(ShellTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var doneLabel: some View {
        Text("Start riding")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(ShellTheme.onAccent)
            .frame(maxWidth: .infinity)
    }
}

#Preview {
    ShellFreePreviewGiftSheet(
        gift: FreePreviewGift(id: "preview", days: 30, endsAt: Date().addingTimeInterval(50 * 86_400)),
        onDone: {}
    )
}
