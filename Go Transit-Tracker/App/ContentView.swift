//
//  ContentView.swift
//  Go Transit-Tracker
//
//  Root chrome: charcoal tab bar, lime tint, five Flighty-style destinations
//  (Trips, Union, UP, Map, Settings). Alerts live under Settings.
//

import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var appShellNavigation = AppShellNavigationModel()

    var body: some View {
        Group {
            if isPadRegularLayout(horizontalSizeClass) {
                NavigationSplitView {
                    List(AppSection.allCases, selection: $appShellNavigation.selectedSection) { section in
                        Label(section.title, systemImage: section.systemImage)
                            .tag(section)
                    }
                    .navigationTitle("GO Tracker")
                    .scrollContentBackground(.hidden)
                    .background(Color.ink)
                } detail: {
                    sectionView(for: appShellNavigation.selectedSection ?? .trips)
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                TabView(selection: selectedSectionBinding) {
                    ForEach(AppSection.allCases) { section in
                        sectionView(for: section)
                            .tabItem {
                                Label(section.title, systemImage: section.systemImage)
                            }
                            .tag(section)
                    }
                }
            }
        }
        .environmentObject(appShellNavigation)
        .tint(Color.lime)
        .preferredColorScheme(.dark)
        .onAppear {
            applyTabBarChrome()
            if appShellNavigation.selectedSection == nil {
                appShellNavigation.selectedSection = .trips
            }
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
                    ),
                    settings: settings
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
            get: { appShellNavigation.selectedSection ?? .trips },
            set: { appShellNavigation.selectedSection = $0 }
        )
    }

    @ViewBuilder
    private func sectionView(for section: AppSection) -> some View {
        switch section {
        case .trips:
            GoView()
        case .union:
            UnionView()
        case .up:
            UPExpressView()
        case .map:
            MapView()
        case .settings:
            SettingsView()
        }
    }

    private func applyTabBarChrome() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(Color.ink)
        let muted = UIColor.white.withAlphaComponent(0.45)
        let lime = UIColor(Color.lime)
        appearance.stackedLayoutAppearance.normal.iconColor = muted
        appearance.stackedLayoutAppearance.normal.titleTextAttributes = [.foregroundColor: muted]
        appearance.stackedLayoutAppearance.selected.iconColor = lime
        appearance.stackedLayoutAppearance.selected.titleTextAttributes = [.foregroundColor: lime]
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}
