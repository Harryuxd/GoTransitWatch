//
//  TransitV2RootView.swift
//  Go Transit-Tracker
//
//  Flighty-style V2 shell (iPhone) built on native SwiftUI components:
//  • a native `TabView` (five section `Tab`s + `Tab(role: .search)`) for the
//    floating tab bar / separated search button (Liquid Glass on iOS 26),
//  • one persistent `ShellMapLayer` behind the tab view, and
//  • a native `.sheet` with `presentationDetents` for the draggable home sheet
//    whose body swaps per section. Background interaction stays enabled so the
//    map (and tab bar) remain live behind the sheet, and the sheet is
//    non-dismissable (it's the home surface, not a modal).
//
//  Trip detail / Wrapped open as native `.fullScreenCover` overlays above the
//  tab bar. Presented from `RootTabView`, which owns the environment objects,
//  deep links, Union sheet and commute handling.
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
    @State private var selectedDetent: PresentationDetent = Self.mediumDetent

    private static let smallDetent: PresentationDetent = .height(120)
    private static let mediumDetent: PresentationDetent = .fraction(0.5)
    private static let detents: Set<PresentationDetent> = [smallDetent, mediumDetent, .large]

    var body: some View {
        ZStack {
            // One persistent map behind the whole tab view. The sheet's
            // background interaction keeps it (and the tab bar) live.
            ShellMapLayer(controller: mapController) { station in
                handleStationTap(station)
            }
            .ignoresSafeArea()

            tabView
                .sheet(isPresented: sheetPresentedBinding) {
                    homeSheet
                }
                .fullScreenCover(item: topOverlayBinding) { overlay in
                    overlayView(for: overlay)
                }
        }
        .environment(\.colorScheme, .light)
        .onChange(of: selection) { _, newValue in
            applyDetent(for: newValue)
        }
        .onAppear {
            applyDetent(for: selection)
        }
    }

    // MARK: - Native TabView

    private var tabView: some View {
        TabView(selection: tabSelection) {
            ForEach(AppSection.visibleSections) { section in
                Tab(section.title, systemImage: section.systemImage, value: ShellTab.section(section)) {
                    tabBackdrop(for: section)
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

    /// Behind the sheet each section shows the live map; the Map tab adds
    /// recenter / fit controls in the corner. Transparent so the map shows through.
    @ViewBuilder
    private func tabBackdrop(for section: AppSection) -> some View {
        if section == .map {
            mapControls
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, 16)
                .padding(.top, 12)
        } else {
            Color.clear
        }
    }

    // MARK: - Native home sheet

    private var sheetPresentedBinding: Binding<Bool> {
        Binding(
            get: { !appShellNavigation.isPresentingSearchTab },
            set: { _ in }
        )
    }

    private var homeSheet: some View {
        sheetBody(for: selection)
            .presentationDetents(Self.detents, selection: $selectedDetent)
            .presentationDragIndicator(.visible)
            .presentationBackgroundInteraction(.enabled)
            .presentationBackground(ShellTheme.sheetBackground)
            .presentationContentInteraction(.scrolls)
            .presentationCornerRadius(ShellTheme.sheetCornerRadius)
            .interactiveDismissDisabled()
            .environment(\.colorScheme, .light)
            .environmentObject(settings)
            .environmentObject(entitlementManager)
            .environmentObject(appShellNavigation)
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
        .padding(.top, 18)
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
        withAnimation(.easeInOut(duration: 0.3)) {
            switch section {
            case .map:
                selectedDetent = Self.smallDetent
                mapController.isMapForward = true
            default:
                selectedDetent = Self.mediumDetent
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
    /// Extra bottom padding sheet content should reserve so the tab bar / home
    /// indicator never covers the last row.
    var shellBottomInset: CGFloat {
        get { self[ShellBottomInsetKey.self] }
        set { self[ShellBottomInsetKey.self] = newValue }
    }
}
