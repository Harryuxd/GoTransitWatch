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
    enum Icon {
        case symbol(String)
        /// The map's own next-bus badge over a GO stop pin.
        case mapBusStop
    }

    let id = UUID()
    let icon: Icon
    let title: String
    let message: String

    init(symbol: String, title: String, message: String) {
        self.init(icon: .symbol(symbol), title: title, message: message)
    }

    init(icon: Icon, title: String, message: String) {
        self.icon = icon
        self.title = title
        self.message = message
    }
}

enum WhatsNewRelease {
    /// Bump with each release that has notes worth showing; the sheet keys off it.
    static let version = "1.3.2"

    static let items: [WhatsNewItem] = [
        WhatsNewItem(icon: .mapBusStop, title: "Bus Stops on the Map",
                     message: "See nearby stops and the next bus on the map."),
        WhatsNewItem(symbol: "location.north.line", title: "See Which Way It’s Going",
                     message: "Arrows show which way trains and buses go."),
        WhatsNewItem(symbol: "line.3.horizontal.decrease.circle", title: "Filter Service Alerts",
                     message: "Filter by favourites, line, station, or route."),
        WhatsNewItem(symbol: "timer", title: "Easier-to-Read Dynamic Island",
                     message: "Your countdown stays big and centred."),
        WhatsNewItem(symbol: "bolt", title: "Faster Train Times",
                     message: "Quieter lines and future dates load in a second.")
    ]

    /// A one-line note under the list; nil hides it.
    static let footer: String? = nil

    /// Bump with each release's notes so riders who saw the last sheet get this one.
    static let contentID = "1.3.2.update-introduction"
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
            icon(item.icon)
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

    @ViewBuilder
    private func icon(_ icon: WhatsNewItem.Icon) -> some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(ShellTheme.accent)
        case .mapBusStop:
            WhatsNewMapBusStopIcon()
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let note = WhatsNewRelease.footer {
                Text(LocalizedStringKey(note))
                    .font(.system(size: 13))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            continueButton
            .accessibilityIdentifier("whatsNew.continue")
        }
        .padding(.horizontal, 32)
        .padding(.top, 12)
        .padding(.bottom, 20)
    }

    @ViewBuilder
    private var continueButton: some View {
        if #available(iOS 26.0, *) {
            Button(action: onContinue) { continueLabel }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(ShellTheme.accent)
        } else {
            Button(action: onContinue) {
                continueLabel
                    .frame(minHeight: 52)
                    .background(ShellTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var continueLabel: some View {
        Text("Continue")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(ShellTheme.onAccent)
            .frame(maxWidth: .infinity)
    }

}

/// The badge and pin exactly as drawn on the map, shrunk to the icon column.
private struct WhatsNewMapBusStopIcon: View {
    private static let now = Date(timeIntervalSinceReferenceDate: 0)
    private static let stop = MapBusStop(id: "whatsNew", name: "", coordinate: .init(latitude: 0, longitude: 0),
                                         lineCode: "21", isProminent: true)

    var body: some View {
        VStack(spacing: 3) {
            MapArrivalBadge(arrival: MapBusArrival(route: "21", date: Self.now.addingTimeInterval(4 * 60)),
                            now: Self.now)
            MapBusStopPin(stop: Self.stop)
        }
        .fixedSize()
        .scaleEffect(0.78, anchor: .top)
        .frame(width: 44, height: 44, alignment: .top)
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
                VStack(spacing: 4) {
                    continueButton
                    Button {
                        ShellHaptics.lightImpact()
                        settings.replaceFavoriteBusNumbers(initialSelection ?? settings.favoriteBusNumbers)
                        onFinish()
                    } label: {
                        Text("Skip for now")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(ShellTheme.primaryText)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .background(ShellTheme.sheetBackground)
            }
            // Same canvas and lime button as the What's New and gift sheets, in light or dark.
            .background(ShellTheme.sheetBackground.ignoresSafeArea())
            .presentationBackground(ShellTheme.sheetBackground)
            .onAppear { if initialSelection == nil { initialSelection = settings.favoriteBusNumbers } }
            .interactiveDismissDisabled()
            .accessibilityIdentifier("update.busPicker")
    }

    @ViewBuilder
    private var continueButton: some View {
        if #available(iOS 26.0, *) {
            Button(action: onFinish) { continueLabel }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(ShellTheme.accent)
        } else {
            Button(action: onFinish) {
                continueLabel
                    .frame(minHeight: 52)
                    .background(ShellTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var continueLabel: some View {
        HStack(spacing: 8) {
            Text("Continue")
            Image(systemName: "arrow.right")
        }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(ShellTheme.onAccent)
            .frame(maxWidth: .infinity)
    }
}
