//
//  ShellMainTabChrome.swift
//  Go Transit-Tracker
//
//  Find My–style chrome: this view is the *content* of the root’s native home
//  sheet. It is a native `TabView` (five sections + `Tab(role: .search)`), not
//  a full-screen root. Trip detail and Wrapped open as additional native
//  `.sheet`s stacked on this chrome so they cover the tab bar (Flighty Image 11).
//

import SwiftUI

struct ShellMainTabChrome: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel

    @Binding var selection: AppSection
    /// Drives the map line-picker sheet. Presented from *inside* this chrome so
    /// it stacks above the main app sheet instead of replacing it.
    @Binding var showLineSheet: Bool
    @ObservedObject var mapController: ShellMapController
    var body: some View {
        TabView(selection: tabSelection) {
            Tab("Home", systemImage: "house.fill", value: ShellTab.search, role: .search) {
                NavigationStack {
                    ShellSearchView()
                }
            }
            .accessibilityLabel("Home, plan a trip")

            ForEach(AppSection.transitV2Sections) { section in
                if let customImage = section.customTabImageName {
                    Tab(section.title, image: customImage, value: ShellTab.section(section)) {
                        tabContent(for: section)
                    }
                } else {
                    Tab(section.title, systemImage: section.systemImage, value: ShellTab.section(section)) {
                        tabContent(for: section)
                    }
                }
            }
        }
        .tint(ShellTheme.accent)
        .fontDesign(.rounded)
        .sheet(item: tripDetailOverlayBinding) { selection in
            FlightyTripDetailSheet(selection: selection)
                .fontDesign(.rounded)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .preferredColorScheme(settings.appearance.colorScheme)
        }
        .sheet(item: wrappedOverlayBinding) { item in
            TrainWrappedView(year: item.year)
                .fontDesign(.rounded)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
        .sheet(isPresented: $showLineSheet) {
            ShellMapLinesSheet(controller: mapController)
                .fontDesign(.rounded)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
                .presentationBackground(ShellTheme.sheetBackground)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .preferredColorScheme(settings.appearance.colorScheme)
        }
        .onAppear {
            openPendingTripDeepLinkIfNeeded()
        }
        .onChange(of: appShellNavigation.pendingTripDeepLink) { _, _ in
            openPendingTripDeepLinkIfNeeded()
        }
    }

    /// Tracked-trip notification taps set `pendingTripDeepLink`; V2 presents trip detail on the chrome sheet stack.
    private func openPendingTripDeepLinkIfNeeded() {
        guard let pending = appShellNavigation.pendingTripDeepLink,
              let from = GOStation.station(forStopCode: pending.fromCode),
              let to = GOStation.station(forStopCode: pending.toCode),
              from.stopCode != to.stopCode else {
            return
        }
        _ = appShellNavigation.consumePendingTripDeepLink()
        let selection = PendingTripDeepLinkPresentation.tripDetailSelection(
            from: pending,
            fromStation: from,
            toStation: to
        )
        appShellNavigation.presentTripDetail(selection)
    }

    private var tabSelection: Binding<ShellTab> {
        Binding(
            get: {
                if appShellNavigation.isPresentingSearchTab { return .search }
                // Coerce legacy/deep-link sections that aren't V2 tabs to My Trains
                // so the native TabView always has a valid selection.
                let resolved = AppSection.transitV2Sections.contains(selection) ? selection : .myTrains
                return .section(resolved)
            },
            set: { newValue in
                switch newValue {
                case .section(let section):
                    appShellNavigation.isPresentingSearchTab = false
                    selection = section
                case .search:
                    appShellNavigation.isPresentingSearchTab = true
                }
            }
        )
    }

    @ViewBuilder
    private func tabContent(for section: AppSection) -> some View {
        switch section {
        case .myTrains:
            MyTrainsV2View()
        case .union:
            UnionV2View()
        case .passport:
            PassportV2View()
        case .trips:
            GoView()
        case .tracked:
            TrackedTripsView()
        case .map:
            mapTabHint
        case .settings:
            SettingsView(embedded: true)
        }
    }

    private var mapTabHint: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Map")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
            Text("Drag the sheet down to explore the GO network. Use the controls on the map to recenter.")
                .font(.subheadline)
                .foregroundStyle(ShellTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Stacked sheets (trip detail / wrapped)

    private var tripDetailOverlayBinding: Binding<TripDetailSelection?> {
        Binding(
            get: {
                if case .tripDetail(let selection) = appShellNavigation.shellOverlays.last {
                    return selection
                }
                return nil
            },
            set: { newValue in
                if newValue == nil, case .tripDetail = appShellNavigation.shellOverlays.last {
                    appShellNavigation.popOverlay()
                }
            }
        )
    }

    private var wrappedOverlayBinding: Binding<WrappedSheetItem?> {
        Binding(
            get: {
                if case .wrapped(let year) = appShellNavigation.shellOverlays.last {
                    return WrappedSheetItem(year: year)
                }
                return nil
            },
            set: { newValue in
                if newValue == nil, case .wrapped = appShellNavigation.shellOverlays.last {
                    appShellNavigation.popOverlay()
                }
            }
        )
    }
}

private struct WrappedSheetItem: Identifiable {
    let year: Int
    var id: Int { year }
}
