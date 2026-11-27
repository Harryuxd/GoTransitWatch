//
//  ShellWhatsNewSheet.swift
//  Go Transit-Tracker
//
//  "What's new" sheet shown once to riders who update the app (never to fresh
//  installs). Contents stagger in on appear, like Apple's own What's New sheets.
//

import SwiftUI

struct WhatsNewItem: Identifiable {
    let id = UUID()
    let symbol: String
    let title: String
    let message: String
}

enum WhatsNewRelease {
    /// Bump with each release that has notes worth showing; the sheet keys off it.
    static let version = "1.3"

    static let items: [WhatsNewItem] = [
        WhatsNewItem(
            symbol: "chart.bar.xaxis",
            title: "Station Performance",
            message: "See how often trains leave each station on time."
        ),
        WhatsNewItem(
            symbol: "calendar.badge.exclamationmark",
            title: "Planned Closures",
            message: "See upcoming closures on your line before you travel."
        ),
        WhatsNewItem(
            symbol: "star",
            title: "Favourite Routes",
            message: "Star a route on Routes and jump back to it from the line menu."
        ),
        WhatsNewItem(
            symbol: "bus.fill",
            title: "New Buses Tab",
            message: "Pick two stops to see every bus between them. UP Express is now in the Routes line menu."
        ),
        WhatsNewItem(
            symbol: "bus",
            title: "Buses at Every Station",
            message: "Station details now have a Buses tab. Tap a bus to see its route."
        ),
        WhatsNewItem(
            symbol: "bolt",
            title: "Faster and More Reliable",
            message: "Quicker search, steadier Live Activities, and easier-to-read text."
        ),
    ]

    static let footer = "Free riders now see the platform for the next train. Pro shows platforms for every train."

    private static let lastSeenKey = "whatsNew.lastSeenVersion"

    /// Fresh installs never see the sheet: onboarding marks the release as seen.
    static func markSeen(_ defaults: UserDefaults = .standard) {
        defaults.set(version, forKey: lastSeenKey)
    }

    static func shouldShow(hasCompletedOnboarding: Bool, defaults: UserDefaults = .standard) -> Bool {
        guard !ProcessInfo.processInfo.arguments.contains("-UITesting") else { return false }
        guard hasCompletedOnboarding else { return false }
        return defaults.string(forKey: lastSeenKey) != version
    }
}

struct ShellWhatsNewSheet: View {
    let onContinue: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                        .reveal(revealed, step: 0, reduceMotion: reduceMotion)
                        .padding(.bottom, 28)

                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(Array(WhatsNewRelease.items.enumerated()), id: \.element.id) { index, item in
                            row(item)
                                .reveal(revealed, step: index + 1, reduceMotion: reduceMotion)
                        }
                    }
                }
                .padding(.horizontal, 36)
                .padding(.top, 40)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)

            footer
                .reveal(revealed, step: WhatsNewRelease.items.count + 1, reduceMotion: reduceMotion)
        }
        .background(ShellTheme.sheetBackground.ignoresSafeArea())
        .onAppear { revealed = true }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("What’s new in")
                .foregroundStyle(ShellTheme.accent)
            Text("GO transit watch")
                .foregroundStyle(ShellTheme.primaryText)
        }
        .font(.system(size: 34, weight: .bold, design: .rounded))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ item: WhatsNewItem) -> some View {
        HStack(alignment: .top, spacing: 18) {
            Image(systemName: item.symbol)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(ShellTheme.accent)
                .frame(width: 44, alignment: .center)
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(item.title))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text(LocalizedStringKey(item.message))
                    .font(.system(size: 17))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "figure.walk")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.accent)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(WhatsNewRelease.footer))
                    .font(.system(size: 13))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onContinue) {
                Text("Continue")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ShellTheme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(ShellTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("whatsNew.continue")
        }
        .padding(.horizontal, 32)
        .padding(.top, 12)
        .padding(.bottom, 20)
    }
}

private extension View {
    /// Fades and lifts each block in turn; with Reduce Motion, a plain fade.
    func reveal(_ revealed: Bool, step: Int, reduceMotion: Bool) -> some View {
        self
            .opacity(revealed ? 1 : 0)
            .offset(y: revealed || reduceMotion ? 0 : 18)
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.25)
                    : .spring(response: 0.55, dampingFraction: 0.85).delay(0.15 + Double(step) * 0.08),
                value: revealed
            )
    }
}

#Preview {
    ShellWhatsNewSheet(onContinue: {})
}
