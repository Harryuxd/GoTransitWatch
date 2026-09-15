//
//  TransitV2RootView.swift
//  Go Transit-Tracker
//
//  Flighty-style V2 shell (iPhone) built on the native SwiftUI `TabView`. A
//  single persistent GO map sits behind the tab view; each section is a native
//  `Tab` whose content is a light draggable sheet over the (transparent) map,
//  and search is a native `Tab(role: .search)` — which renders as the separated
//  search button (Liquid Glass on iOS 26). Trip detail / Wrapped open as
//  full-screen overlays above the tab bar.
//
//  Presented from `RootTabView` (which owns the environment objects, deep links,
//  Union sheet and commute handling), so this view stays focused on layout.
//

import SwiftUI

/// Selection value for the native `TabView`: the five sections plus search.
enum ShellTab: Hashable {
    case section(AppSection)
    case search
}

struct TransitV2RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel

    @Binding var selection: AppSection

    @StateObject private var mapController = ShellMapController()
    @State private var detent: ShellDetent = .medium

    var body: some View {
        ZStack {
            // One persistent map behind the whole tab view. Tab content is
            // transparent above the sheet, so the map shows through and stays
            // interactive where the sheet isn't covering it.
            ShellMapLayer(controller: mapController) { station in
                handleStationTap(station)
            }
            .ignoresSafeArea()

            tabView
        }
        .environment(\.colorScheme, .light)
        .onChange(of: selection) { _, newValue in
            applyDetent(for: newValue)
        }
        .onAppear {
            applyDetent(for: selection)
        }
        .fullScreenCover(item: topOverlayBinding) { overlay in
            overlayView(for: overlay)
        }
    }

    // MARK: - Native TabView

    private var tabView: some View {
        TabView(selection: tabSelection) {
            ForEach(AppSection.visibleSections) { section in
                Tab(section.title, systemImage: section.systemImage, value: ShellTab.section(section)) {
                    sectionContent(for: section)
                }
            }

            Tab("Search", systemImage: "magnifyingglass", value: ShellTab.search, role: .search) {
                ShellSearchView()
                    .environmentObject(settings)
                    .environmentObject(entitlementManager)
                    .environmentObject(appShellNavigation)
            }
        }
    }

    private var tabSelection: Binding<ShellTab> {
        Binding(
            get: {
                appShellNavigation.isPresentingSearchTab ? .search : .section(selection)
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

    // MARK: - Per-section sheet content

    @ViewBuilder
    private func sectionContent(for section: AppSection) -> some View {
        GeometryReader { proxy in
            let availableHeight = proxy.size.height + proxy.safeAreaInsets.bottom

            ZStack(alignment: .bottom) {
                // Transparent backdrop lets the map show through and stay
                // interactive; map controls surface on the Map tab.
                if section == .map {
                    mapControls
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.trailing, 16)
                        .padding(.top, 12)
                }

                ShellSheetContainer(detent: $detent, availableHeight: availableHeight) {
                    sheetBody(for: section)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func sheetBody(for section: AppSection) -> some View {
        switch section {
        case .myTrains:
            MyTrainsV2View()
                .environment(\.shellBottomInset, ShellTheme.chromeInset)
        case .trips:
            GoView()
        case .tracked:
            TrackedTripsView()
        case .map:
            mapSheetContent
        case .settings:
            SettingsView()
        }
    }

    private var mapSheetContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Map")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
            Text("Explore the GO network. Pull this sheet up for stations, or tap a stop on the map.")
                .font(.subheadline)
                .foregroundStyle(ShellTheme.secondaryText)
            HStack(spacing: 12) {
                pillButton("My location", systemImage: "location.fill") { mapController.recenterOnUser() }
                pillButton("Fit network", systemImage: "arrow.up.left.and.arrow.down.right") { mapController.fitNetwork() }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func pillButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(ShellTheme.sheetSecondaryBackground, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var mapControls: some View {
        VStack(spacing: 10) {
            circleControl("location.fill") { mapController.recenterOnUser() }
            circleControl("arrow.up.left.and.arrow.down.right") { mapController.fitNetwork() }
        }
    }

    private func circleControl(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
                .overlay { Circle().stroke(ShellTheme.cardBorder, lineWidth: 1) }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Overlays

    private var topOverlayBinding: Binding<ShellOverlay?> {
        Binding(
            get: { appShellNavigation.shellOverlays.last },
            set: { newValue in
                if newValue == nil { appShellNavigation.popOverlay() }
            }
        )
    }

    @ViewBuilder
    private func overlayView(for overlay: ShellOverlay) -> some View {
        switch overlay {
        case .tripDetail(let selection):
            FlightyTripDetailSheet(selection: selection)
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(appShellNavigation)
        case .wrapped(let year):
            TrainWrappedView(year: year)
                .environmentObject(settings)
                .environmentObject(appShellNavigation)
        }
    }

    // MARK: - Helpers

    private func applyDetent(for section: AppSection) {
        withAnimation(.interactiveSpring(response: 0.34, dampingFraction: 0.86)) {
            switch section {
            case .map:
                detent = .minimized
                mapController.isMapForward = true
            default:
                detent = .medium
                mapController.isMapForward = false
            }
        }
    }

    private func handleStationTap(_ station: MapStationPoint) {
        // Phase 1: focus the Map tab on the tapped stop; station detail lands in a
        // later Map-tab polish phase.
        appShellNavigation.isPresentingSearchTab = false
        selection = .map
    }
}

// MARK: - Bottom inset environment

private struct ShellBottomInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Extra bottom padding sheet content should reserve so the floating chrome
    /// never covers the last row.
    var shellBottomInset: CGFloat {
        get { self[ShellBottomInsetKey.self] }
        set { self[ShellBottomInsetKey.self] = newValue }
    }
}
