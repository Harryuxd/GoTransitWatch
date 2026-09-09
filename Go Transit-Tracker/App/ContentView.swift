//
//  ContentView.swift
//  Go Transit-Tracker
//
//  Root chrome: charcoal tab bar, lime tint. Tabs are Trips, Tracked,
//  UP, Map, Settings. Union board opens as a sheet from the Trips hub card.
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
                    sectionView(for: appShellNavigation.selectedSection ?? .trips)
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                TabView(selection: selectedSectionBinding) {
                    ForEach(visibleSections) { section in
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
        .preferredColorScheme(settings.appearance.colorScheme)
        .sheet(isPresented: $appShellNavigation.isPresentingUnionBoard) {
            UnionView()
                .environmentObject(settings)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            applyTabBarChrome()
            if let selected = appShellNavigation.selectedSection,
               visibleSections.contains(selected) {
                // Keep current tab.
            } else {
                appShellNavigation.selectedSection = .trips
            }
            consumeCommuteNavigationIfNeeded()
        }
        .onChange(of: settings.appearance) { _, _ in
            applyTabBarChrome()
        }
        .onChange(of: commuteManager.navigationTick) { _, _ in
            consumeCommuteNavigationIfNeeded()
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
            get: { appShellNavigation.selectedSection ?? .trips },
            set: { appShellNavigation.selectedSection = $0 }
        )
    }

    @ViewBuilder
    private func sectionView(for section: AppSection) -> some View {
        switch section {
        case .trips:
            GoView()
        case .tracked:
            TrackedTripsView()
        case .up:
            UPExpressView()
        case .map:
            MapView()
        case .settings:
            SettingsView()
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
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = .dynamicInk
        let muted = UIColor.dynamicPaper.withAlphaComponent(0.45)
        let lime = UIColor.dynamicLime
        appearance.stackedLayoutAppearance.normal.iconColor = muted
        appearance.stackedLayoutAppearance.normal.titleTextAttributes = [.foregroundColor: muted]
        appearance.stackedLayoutAppearance.selected.iconColor = lime
        appearance.stackedLayoutAppearance.selected.titleTextAttributes = [.foregroundColor: lime]
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}
