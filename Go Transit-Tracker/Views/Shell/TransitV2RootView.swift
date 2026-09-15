//
//  TransitV2RootView.swift
//  Go Transit-Tracker
//
//  Flighty-style V2 shell (iPhone). A single persistent GO map sits behind a
//  light draggable sheet whose body swaps per tab. The floating tab bar + search
//  button render in front of the sheet; search / trip-detail / wrapped open as
//  full-screen overlays above the chrome.
//
//  Presented from `RootTabView` (which owns the environment objects, deep links,
//  Union sheet and commute handling), so this view stays focused on layout.
//

import SwiftUI

struct TransitV2RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel

    @Binding var selection: AppSection

    @StateObject private var mapController = ShellMapController()
    @State private var detent: ShellDetent = .medium

    var body: some View {
        GeometryReader { proxy in
            let availableHeight = proxy.size.height + proxy.safeAreaInsets.bottom

            ZStack(alignment: .bottom) {
                ShellMapLayer(controller: mapController) { station in
                    handleStationTap(station)
                }
                .ignoresSafeArea()

                // Map controls float above the map but behind the sheet, top-right.
                if selection == .map {
                    mapControls
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.trailing, 16)
                        .padding(.top, 12)
                        .transition(.opacity)
                }

                ShellSheetContainer(detent: $detent, availableHeight: availableHeight) {
                    sheetBody
                }
                .ignoresSafeArea(edges: .bottom)

                ShellTabBar(selection: $selection) {
                    appShellNavigation.presentSearch()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, max(proxy.safeAreaInsets.bottom, 10))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    // MARK: - Sheet body per tab

    @ViewBuilder
    private var sheetBody: some View {
        switch selection {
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
                Button {
                    mapController.recenterOnUser()
                } label: {
                    Label("My location", systemImage: "location.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(ShellTheme.sheetSecondaryBackground, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    mapController.fitNetwork()
                } label: {
                    Label("Fit network", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(ShellTheme.sheetSecondaryBackground, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        case .search:
            ShellSearchView()
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(appShellNavigation)
        case .tripDetail(let selection):
            FlightyTripDetailSheet(selection: selection)
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(appShellNavigation)
        case .wrapped(let year):
            TrainWrappedView(year: year)
                .environmentObject(settings)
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
        // Phase 1: focus the map on the tapped stop; station detail lands in a
        // later Map-tab polish phase.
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
