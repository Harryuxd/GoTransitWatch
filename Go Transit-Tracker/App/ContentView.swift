//
//  ContentView.swift
//  Go Transit-Tracker
//
//  Root chrome: map-aware floating navigation. Focused work opens above it.
//

import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var appShellNavigation = AppShellNavigationModel()
    @ObservedObject private var commuteManager = CommuteRoutineManager.shared

    private var visibleSections: [AppSection] {
        AppSection.visibleSections
    }

    var body: some View {
        Group {
            if isPadRegularLayout(horizontalSizeClass) {
                NavigationSplitView {
                    List(visibleSections, selection: $appShellNavigation.selectedSection) { section in
                        Label(section.title, systemImage: section.systemImage)
                            .tag(section)
                    }
                    .navigationTitle(AppBranding.displayName)
                    .scrollContentBackground(.hidden)
                    .background(Color.ink)
                } detail: {
                    sectionView(for: appShellNavigation.selectedSection ?? .myTrains)
                }
                .navigationSplitViewStyle(.balanced)
            } else if settings.useTransitV2Shell {
                TransitV2RootView(selection: selectedSectionBinding)
            } else {
                ZStack(alignment: .bottom) {
                    sectionView(for: selectedSectionBinding.wrappedValue)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    FloatingRootTabBar(selection: selectedSectionBinding)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }
            }
        }
        .environmentObject(appShellNavigation)
        .tint(Color.lime)
        .preferredColorScheme(settings.appearance.colorScheme)
        .sheet(isPresented: $appShellNavigation.isPresentingUnionBoard) {
            UnionView()
                .environmentObject(settings)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            applyTabBarChrome()
            if settings.useTransitV2Shell {
                appShellNavigation.isPresentingSearchTab = true
                if appShellNavigation.selectedSection == nil
                    || !AppSection.transitV2Sections.contains(appShellNavigation.selectedSection!) {
                    appShellNavigation.selectedSection = .myTrains
                }
            } else if let selected = appShellNavigation.selectedSection,
                      visibleSections.contains(selected) {
                // Keep current tab.
            } else {
                appShellNavigation.selectedSection = .myTrains
            }
            consumeCommuteNavigationIfNeeded()
        }
        .onChange(of: settings.appearance) { _, _ in
            applyTabBarChrome()
        }
        .onChange(of: commuteManager.navigationTick) { _, _ in
            consumeCommuteNavigationIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: SharedDefaults.trackedTripDeepLinkNotification)) { notification in
            guard let pending = notification.userInfo?["deepLink"] as? PendingTripDeepLink else { return }
            let focus: AppSection = settings.useTransitV2Shell ? .myTrains : .trips
            appShellNavigation.openTrip(pending, focusSection: focus)
        }
        .alert("No matching train today", isPresented: $commuteManager.showNoMatchAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("We couldn't find a train for your commute today. Check Trips for the latest schedule.")
        }
        .onOpenURL { url in
            guard let deepLink = SharedDefaults.deepLink(from: url) else { return }
            switch deepLink {
            case .route(let fromCode, let toCode):
                appShellNavigation.openRoute(fromCode: fromCode, toCode: toCode, settings: settings)
            case .trip(let fromCode, let toCode, let tripNumber, let departDate, let arrivalDate, let lineCode, let lineName, let platformText):
                appShellNavigation.openTrip(
                    PendingTripDeepLink(
                        fromCode: fromCode,
                        toCode: toCode,
                        tripNumber: tripNumber,
                        departDate: departDate,
                        arrivalDate: arrivalDate,
                        lineCode: lineCode,
                        lineName: lineName,
                        platformText: platformText
                    )
                )
            case .paywall(let source):
                appShellNavigation.focusSchedule()
                entitlementManager.presentPaywall(
                    source: source,
                    bypassSessionLimit: source == .lockedWidget
                )
            }
        }
    }

    private var selectedSectionBinding: Binding<AppSection> {
        Binding(
            get: { appShellNavigation.selectedSection ?? .myTrains },
            set: { appShellNavigation.selectedSection = $0 }
        )
    }

    @ViewBuilder
    private func sectionView(for section: AppSection) -> some View {
        switch section {
        case .myTrains:
            MyTrainsView()
        case .trips:
            GoView()
        case .tracked:
            TrackedTripsView()
        case .map:
            MapView()
        case .settings:
            SettingsView()
        case .union:
            UnionView()
        case .passport:
            PassportV2View()
        }
    }

    private func consumeCommuteNavigationIfNeeded() {
        if let deepLink = commuteManager.consumePendingTripDeepLink() {
            appShellNavigation.openTrip(deepLink)
            return
        }
        if let route = commuteManager.consumePendingRouteCodes() {
            appShellNavigation.openRoute(fromCode: route.from, toCode: route.to, settings: settings)
        }
    }

    private func applyTabBarChrome() {
        UITabBar.appearance().standardAppearance = UITabBarAppearance()
        UITabBar.appearance().scrollEdgeAppearance = UITabBarAppearance()
    }
}

private struct FloatingRootTabBar: View {
    @Binding var selection: AppSection

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppSection.visibleSections) { section in
                Button { selection = section } label: {
                    VStack(spacing: 4) {
                        Image(systemName: section.systemImage)
                            .font(.system(size: 17, weight: .semibold))
                        Text(section.title)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selection == section ? Color.lime : Color.secondary)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title)
                .accessibilityAddTraits(selection == section ? .isSelected : [])
            }
        }
        .padding(8)
        .background {
            if #available(iOS 26.0, *) {
                Color.clear.glassEffect(.regular, in: .capsule)
            } else {
                Capsule().fill(.ultraThinMaterial)
            }
        }
        .overlay { Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1) }
        .shadow(color: Color.black.opacity(0.14), radius: 16, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Primary navigation")
    }
}
