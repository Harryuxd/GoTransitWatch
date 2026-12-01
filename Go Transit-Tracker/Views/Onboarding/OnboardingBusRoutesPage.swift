//
//  OnboardingBusRoutesPage.swift
//  Go Transit-Tracker
//
//  Onboarding "Your buses" step (after stations and lines), also opened from
//  Settings › Buses. Followed routes are the Buses tab's starred numbers
//  (`AppSettings.favoriteBusNumbers`) and drive bus-route service-alert
//  notifications. OpenSpec change `buses-in-onboarding`.
//

import SwiftUI

struct OnboardingBusRoutesPage: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Side safe-area insets (iPhone Duo's status column), padded by hand like the stations page.
    var sideInsets = EdgeInsets()

    @State private var query = ""
    @State private var routes: [ShellRouteEntry] = ShellRouteCatalog.shared.busRoutes
    @State private var loadState: LoadState = .idle

    private enum LoadState { case idle, loading, failed }

    private var isPad: Bool { usesWideShellLayout(horizontalSizeClass) }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Bus routes by number (2, 12, 16A, 40, 96), each number once.
    static func sortedRoutes(_ routes: [ShellRouteEntry]) -> [ShellRouteEntry] {
        var seen = Set<String>()
        return routes
            .filter { $0.kind == .bus && seen.insert(AppSettings.normalizedBusNumber($0.code)).inserted }
            .sorted { lhs, rhs in
                let l = numberKey(lhs.code), r = numberKey(rhs.code)
                return l.number != r.number ? l.number < r.number : l.suffix < r.suffix
            }
    }

    private static func numberKey(_ code: String) -> (number: Int, suffix: String) {
        let normalized = AppSettings.normalizedBusNumber(code)
        let digits = normalized.prefix { $0.isNumber }
        return (Int(digits) ?? Int.max, String(normalized.dropFirst(digits.count)))
    }

    /// Number or name contains the query ("40", "hamilton").
    static func matches(_ route: ShellRouteEntry, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return route.code.localizedCaseInsensitiveContains(query)
            || AppSettings.normalizedBusNumber(route.code).localizedCaseInsensitiveContains(query)
            || SearchText.matches(route.name, query: query)
    }

    private var visibleRoutes: [ShellRouteEntry] {
        Self.sortedRoutes(routes).filter { Self.matches($0, query: trimmedQuery) }
    }

    /// Matching feather at the top and bottom of the scrolling list.
    static let edgeFade: CGFloat = OnboardingFavouritesPage.edgeFade

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                searchField
                content
            }
            .padding(.horizontal, 24)
            .padding(.leading, sideInsets.leading)
            .padding(.trailing, sideInsets.trailing)
            .padding(.top, Self.edgeFade + 4)
            .padding(.bottom, Self.edgeFade)
            .frame(maxWidth: isPad ? 720 : .infinity)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.edgeFade)
                Color.black
                LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.edgeFade)
            }
        }
        .ignoresSafeArea(.container, edges: .horizontal)
        .task { await load(force: false) }
        .onReceive(NotificationCenter.default.publisher(for: ShellRouteCatalog.didUpdateNotification)) { _ in
            routes = ShellRouteCatalog.shared.busRoutes
        }
    }

    // MARK: - Loading

    private func load(force: Bool) async {
        if !routes.isEmpty && !force { return }
        loadState = .loading
        await ShellRouteCatalog.shared.refreshIfNeeded(force: force)
        routes = ShellRouteCatalog.shared.busRoutes
        // The cold-start refresh may still be running (refreshIfNeeded returns at once then);
        // give it a moment before calling it a failure.
        for _ in 0..<6 where routes.isEmpty {
            try? await Task.sleep(for: .milliseconds(500))
            routes = ShellRouteCatalog.shared.busRoutes
        }
        loadState = routes.isEmpty ? .failed : .idle
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: 10) {
            Image("GO_Transit_white")
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: 34)
                .foregroundStyle(Color("TransitGreen"))
                .accessibilityHidden(true)
                .padding(.bottom, 4)

            Text("Your buses", comment: "Onboarding: title of the step where riders pick the GO bus routes they take.")
                .font(.system(size: isPad ? 36 : 28, weight: .bold, design: .rounded))
                .foregroundStyle(Color.paper)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            Text("Get notified when your GO bus routes are delayed.", comment: "Onboarding: subtitle under \"Your buses\"; the picks drive bus delay notifications. Keep \"GO\" untranslated.")
                .font(.system(size: isPad ? 18 : 15, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.7))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.6))

            TextField("", text: $query, prompt: Text("Find a bus route", comment: "Onboarding: search field placeholder for GO bus routes (number or name).").foregroundColor(Color.paper.opacity(0.7)))
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.paper.opacity(0.4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.paper.opacity(0.06))
        )
    }

    @ViewBuilder
    private var content: some View {
        if routes.isEmpty && loadState == .failed {
            failedState
        } else if routes.isEmpty {
            placeholderRows
        } else {
            let visible = visibleRoutes
            if visible.isEmpty {
                Text("No bus routes match \u{201C}\(trimmedQuery)\u{201D}", comment: "Onboarding: shown when the bus route search finds nothing. The quoted value is what the rider typed.")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    followedSummary
                    LazyVGrid(columns: gridColumns, alignment: .center, spacing: 20) {
                        ForEach(visible) { route in
                            OnboardingBusRouteCircle(
                                route: route,
                                selected: settings.isFavoriteBusNumber(route.code)
                            ) {
                                settings.toggleFavoriteBusNumber(route.code)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Same 64 pt circles as the Buses tab strip, as many per row as fit.
    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: OnboardingBusRouteCircle.cellWidth), spacing: 12, alignment: .top)]
    }

    /// "3 routes followed" once anything is picked, so the choice reads at a glance.
    @ViewBuilder
    private var followedSummary: some View {
        let count = settings.favoriteBusNumbers.count
        if count > 0 {
            Label {
                Text("\(count) routes followed", comment: "Onboarding: how many GO bus routes the rider follows, e.g. \"3 routes followed\". Plural by count.")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color("TransitGreen"))
            }
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.paper.opacity(0.8))
            .frame(maxWidth: .infinity)
            .contentTransition(.numericText())
            .animation(.snappy, value: count)
        }
    }

    private var placeholderRows: some View {
        LazyVGrid(columns: gridColumns, spacing: 20) {
            ForEach(0..<12, id: \.self) { _ in
                VStack(spacing: 8) {
                    Circle()
                        .fill(Color.paper.opacity(0.07))
                        .frame(width: OnboardingBusRouteCircle.badgeSize, height: OnboardingBusRouteCircle.badgeSize)
                    Capsule()
                        .fill(Color.paper.opacity(0.06))
                        .frame(width: 56, height: 10)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Loading bus routes", comment: "Accessibility label while the bus route list loads."))
    }

    private var failedState: some View {
        VStack(spacing: 12) {
            Text("Bus routes couldn\u{2019}t load", comment: "Onboarding: bus route list failed to load (for example offline). The rider can still continue.")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.paper)
            Text("You can add them later in Settings.", comment: "Onboarding: hint under the bus route load error.")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.7))
            Button {
                Task { await load(force: true) }
            } label: {
                Text("Try again", comment: "Button that retries loading the bus route list.")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.paper.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.paper)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }
}

/// One bus route as the app's GO bus circle (GO logo over the number, in the route's
/// colour), with its name underneath. Followed routes get the Buses strip's ring and a check.
private struct OnboardingBusRouteCircle: View {
    static let badgeSize: CGFloat = 64
    static let cellWidth: CGFloat = 84
    private static let ringInset: CGFloat = 4

    let route: ShellRouteEntry
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            ShellHaptics.selection()
            withAnimation(.snappy(duration: 0.22)) { action() }
        } label: {
            VStack(spacing: 8) {
                JourneyBusRouteBadge(number: route.code, size: Self.badgeSize)
                    .padding(Self.ringInset)
                    .overlay {
                        Circle()
                            .strokeBorder(Color.paper, lineWidth: 2.5)
                            .opacity(selected ? 1 : 0)
                    }
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 22, weight: .bold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(Color.white, Color("TransitGreen"))
                                .background(Circle().fill(Color(uiColor: .systemBackground)).padding(1))
                                .offset(x: 2, y: -2)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .scaleEffect(selected ? 1.04 : 1)
                    .shadow(color: .black.opacity(selected ? 0.16 : 0.08), radius: selected ? 8 : 4, y: 2)

                Text(route.menuTitle)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(selected ? 0.95 : 0.65))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(width: Self.cellWidth)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: Self.cellWidth)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Route \(route.code), \(route.menuTitle)", comment: "VoiceOver label for a bus route row: number, then name. Never translate the number or name."))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
