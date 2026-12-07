//
//  ShellWhatsNewSheet.swift
//  Go Transit-Tracker
//
//  "What's new" sheet shown once to riders who update the app (never to fresh
//  installs). Contents stagger in on appear, like Apple's own What's New sheets.
//

import SwiftUI
import Combine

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
        WhatsNewItem(symbol: "bus.fill", title: "Explore GO Buses",
                     message: "Choose a route to see its stops, upcoming buses, and path on the map."),
        WhatsNewItem(symbol: "bell.badge", title: "Bus Route Alerts",
                     message: "Follow your GO bus routes to get service alerts that matter to you."),
        WhatsNewItem(symbol: "magnifyingglass", title: "Better Trip Search",
                     message: "Find places and plan journeys with train and bus connections."),
        WhatsNewItem(symbol: "photo", title: "Explore Your Station",
                     message: "See station photos, amenities, parking, and bus boarding information."),
        WhatsNewItem(symbol: "chart.bar.xaxis", title: "Plan Ahead",
                     message: "Check station performance and planned closures before you travel."),
        WhatsNewItem(symbol: "bolt", title: "Faster and More Reliable",
                     message: "Enjoy quicker loading and more reliable trip tracking.")
    ]

    static let footer = "UP Express is now in the Routes line menu."

    // Earlier TestFlight builds already marked version 1.3 seen. Track this
    // release's actual notes independently so those riders still receive them.
    static let contentID = "1.3.update-introduction.v1"
    static let lastSeenKey = "whatsNew.lastSeenContent"

    /// Fresh installs never see the sheet: onboarding marks the release as seen.
    static func markSeen(_ defaults: UserDefaults = .standard) {
        defaults.set(contentID, forKey: lastSeenKey)
    }

    static func shouldShow(hasCompletedOnboarding: Bool, defaults: UserDefaults = .standard) -> Bool {
        guard !ProcessInfo.processInfo.arguments.contains("-UITesting") else { return false }
        guard hasCompletedOnboarding else { return false }
        return defaults.string(forKey: lastSeenKey) != contentID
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
                Image(systemName: "tram.fill")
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

/// Release introduction state. Normal onboarding is never reset for an update.
enum UpdateReleaseFlow {
    static let busPickerKey = "onboarding.busPicker.lastSeenRelease"
    static let busPickerRelease = "1.3"
    static let busesTourKey = "tips.busesSpotlightSeen.v1"

    enum Stage: String, Identifiable {
        case buses, whatsNew
        var id: String { rawValue }
    }

    static func pendingStage(hasCompletedOnboarding: Bool, defaults: UserDefaults = .standard,
                             isUITesting: Bool = ProcessInfo.processInfo.arguments.contains("-UITesting")
                                && !ProcessInfo.processInfo.arguments.contains("-UITestUpdateIntroduction")) -> Stage? {
        guard hasCompletedOnboarding, !isUITesting else { return nil }
        if defaults.string(forKey: busPickerKey) != busPickerRelease { return .buses }
        if defaults.string(forKey: WhatsNewRelease.lastSeenKey) != WhatsNewRelease.contentID { return .whatsNew }
        return nil
    }

    static func complete(_ stage: Stage, defaults: UserDefaults = .standard) {
        switch stage {
        case .buses: defaults.set(busPickerRelease, forKey: busPickerKey)
        case .whatsNew: WhatsNewRelease.markSeen(defaults)
        }
    }

    static func markFreshInstall(defaults: UserDefaults = .standard) {
        complete(.buses, defaults: defaults)
        complete(.whatsNew, defaults: defaults)
    }
}

/// Shared exclusion for release sheets and coach marks, also consulted by system prompts.
@MainActor
final class ShellIntroductionState: ObservableObject {
    static let shared = ShellIntroductionState()
    @Published var isPresentingTour = false
    @Published var isPresentingRelease = false

    var blocksSystemPrompts: Bool {
        isPresentingRelease || isPresentingTour
            || UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: AppSettings.shared.hasCompletedOnboarding) != nil
    }
}

/// The existing onboarding picker, with a release-specific footer and completion.
struct ShellUpdateBusPicker: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var initialSelection: [String]?
    let onFinish: () -> Void

    var body: some View {
        OnboardingBusRoutesPage()
            .safeAreaInset(edge: .bottom) {
                OnboardingFooterActions(
                    primaryTitle: "Continue", primaryTrailingSystemImage: "arrow.right",
                    primaryAction: onFinish,
                    secondaryTitle: "Skip for now", secondaryShowsBorder: false,
                    secondaryAction: {
                        settings.replaceFavoriteBusNumbers(initialSelection ?? settings.favoriteBusNumbers)
                        onFinish()
                    }
                )
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(Color(uiColor: .systemBackground))
            }
            // This picker reuses the light onboarding palette. Set the actual canvas
            // as well as the content environment: the presenting app may be dark.
            .background(Color.white.ignoresSafeArea())
            .presentationBackground(Color.white)
            .preferredColorScheme(.light)
            .onAppear { if initialSelection == nil { initialSelection = settings.favoriteBusNumbers } }
            .environment(\.colorScheme, .light)
            .interactiveDismissDisabled()
            .accessibilityIdentifier("update.busPicker")
    }
}
