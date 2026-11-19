//
//  ShellUPExpressView.swift
//  Go Transit-Tracker
//
//  V2 UP Express plan tab — same light sheet chrome as Routes (`ShellSearchView`):
//  pinned header, from/to corridor menus, upcoming rows via `ShellTripScheduleRow`.
//

import SwiftUI
import Combine

struct ShellUPExpressView: View {
    @EnvironmentObject private var mapController: ShellMapController
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    /// Set in the iPhone Duo panel, where Settings lives in the vertical bar instead.
    @Environment(\.shellTabPanelWidth) private var panelWidth
    /// Side panel (iPad, open iPhone Duo) only: hides the panel, from a button beside the header controls.
    @Environment(\.shellPanelCollapseAction) private var collapsePanel
    /// The map shows its own Settings button while the sheet is below full height.
    @Environment(\.shellSettingsOnMap) private var settingsOnMap
    /// Full-height sheet on iPhone Duo's closed display: the header is level with the
    /// status column, so its controls float bottom-trailing instead (as Routes' filter does).
    @State private var headerBesideStatusColumn = false

    private var floatsSettings: Bool { panelWidth == nil && headerBesideStatusColumn }
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @StateObject private var viewModel = UPExpressViewModel.takePrewarmed()

    private var serviceDateSelection: Binding<Date> {
        Binding(
            get: { viewModel.selectedServiceDate },
            set: { viewModel.setSelectedServiceDate($0) }
        )
    }

    var body: some View {
        List {
            if !viewModel.sameStation {
                ShellUPUpcomingTrainsSection(
                    viewModel: viewModel,
                    from: viewModel.fromGOStation,
                    to: viewModel.toGOStation,
                    onRowTap: { handleRowTap($0) },
                    onAddTrain: { addTrain($0) }
                )
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .shellPinnedHeader {
            pinnedChrome
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if floatsSettings && !navigation.isPresentingSettings {
                ShellFloatingHeaderControls { settingsButton }
            } else {
                Color.clear.frame(height: ShellTheme.chromeInset)
            }
        }
        .refreshable {
            await viewModel.loadBoard(forceScheduleRefresh: true)
        }
        .background(ShellTheme.sheetBackground)
        .navigationTitle("")
        .navigationBarHidden(true)
        .onAppear {
            viewModel.prepareInitialLoad()
            updateMapCorridor()
            if settings.autoRefreshDepartures, viewModel.viewingToday {
                viewModel.startLiveRefresh()
            }
        }
        .task {
            // Let the selected tab and its skeleton commit to the screen before
            // starting the initial schedule/feed work.
            await Task.yield()
            await viewModel.loadBoard()
        }
        .onDisappear {
            viewModel.stopLiveRefresh()
        }
        .onScheduleResume { previous, current in
            Task { await viewModel.refreshAfterResume(previouslyActiveAt: previous, now: current) }
        }
        .onChange(of: settings.autoRefreshDepartures) { _, isEnabled in
            if isEnabled, viewModel.viewingToday {
                viewModel.startLiveRefresh()
            } else {
                viewModel.stopLiveRefresh()
            }
        }
        .onChange(of: viewModel.fromStation.stopID) { _, _ in updateMapCorridor() }
        .onChange(of: viewModel.toStation.stopID) { _, _ in updateMapCorridor() }
        .onChange(of: viewModel.stations) { _, _ in updateMapCorridor() }
        .onChange(of: navigation.isPresentingUPExpressTab) { _, presenting in
            if presenting {
                updateMapCorridor()
                if settings.autoRefreshDepartures, viewModel.viewingToday {
                    viewModel.startLiveRefresh()
                }
            }
        }
        .onChange(of: entitlementManager.isProActive) { _, _ in
            // Unlocking Pro lifts the free 2-trip cap — reload the full board now.
            Task { await viewModel.loadBoard(forceScheduleRefresh: true) }
        }
    }

    private func updateMapCorridor() {
        guard navigation.isPresentingUPExpressTab else { return }
        mapController.showCorridor(from: viewModel.fromGOStation, to: viewModel.toGOStation,
                                   lineCode: UPExpressBrand.routeID,
                                   stations: viewModel.stations.map { $0.asGOStation() })
    }

    private var pinnedChrome: some View {
        VStack(alignment: .leading, spacing: 12) {
            serviceDateMenu
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .shellTabHeaderTopPadding()

            HStack(alignment: .center, spacing: 12) {
                ShellUPExpressLogo(height: 36, tint: ShellTheme.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if panelWidth == nil && !floatsSettings && !settingsOnMap && !navigation.isPresentingSettings { settingsButton }
                if let collapsePanel { ShellPanelCollapseButton(action: collapsePanel) }
            }
            .shellReportsBesideStatusColumn($headerBesideStatusColumn)
            .padding(.horizontal, ShellTheme.horizontalPadding)

            ShellUPHomeRouteSelectors(
                fromStation: viewModel.fromStation,
                toStation: viewModel.toStation,
                stations: viewModel.stations,
                onPickFrom: viewModel.selectFrom,
                onPickTo: viewModel.selectTo,
                onSwap: viewModel.swapStations
            )
            .equatable()
        }
        .background {
            ShellSheetChromeFadeBackground()
                .ignoresSafeArea(edges: .top)
        }
    }

    /// Same gear as My Trips / Search — another way into Settings.
    private var settingsButton: some View {
        Button {
            ShellHaptics.selection()
            navigation.isPresentingSettings = true
        } label: {
            Image(systemName: "gear")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .shellGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
    }

    private var serviceDateMenu: some View {
        ShellCompactServiceDatePicker(
            selection: serviceDateSelection,
            isLocked: !entitlementManager.hasAccess(to: .datePicker),
            onLocked: { entitlementManager.presentPaywall(source: .datePicker, bypassSessionLimit: true) }
        ) {
            ShellServiceDateChevronLabel(date: viewModel.selectedServiceDate)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func handleRowTap(_ trip: GoViewModel.GoTrip) {
        ShellScheduleRowActions.handleRowTap(
            trip: trip,
            from: viewModel.fromGOStation,
            to: viewModel.toGOStation,
            navigation: navigation,
            entitlementManager: entitlementManager,
            settings: settings,
            source: .upExpress
        )
    }

    private func addTrain(_ trip: GoViewModel.GoTrip) {
        ShellScheduleRowActions.addFromSwipe(
            trip: trip,
            from: viewModel.fromGOStation,
            to: viewModel.toGOStation,
            navigation: navigation,
            entitlementManager: entitlementManager,
            settings: settings
        )
    }
}

// MARK: - From / To (shared Routes chrome)

private struct ShellUPHomeRouteSelectors: View, Equatable {
    let fromStation: UPStation
    let toStation: UPStation
    let stations: [UPStation]
    let onPickFrom: (UPStation) -> Void
    let onPickTo: (UPStation) -> Void
    let onSwap: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.fromStation.stopID == rhs.fromStation.stopID
            && lhs.toStation.stopID == rhs.toStation.stopID
            && lhs.stations.map(\.stopID) == rhs.stations.map(\.stopID)
    }

    private var canSwap: Bool {
        fromStation.stopID != toStation.stopID
    }

    var body: some View {
        ShellFromToSelectorRow(
            fromLabel: "From",
            fromFieldTitle: fromStation.shortName,
            fromSelectedID: fromStation.stopID,
            fromOptions: menuOptions(excluding: toStation.stopID),
            onPickFrom: { pick($0, handler: onPickFrom) },
            toLabel: "To",
            toFieldTitle: toStation.shortName,
            toSelectedID: toStation.stopID,
            toOptions: menuOptions(excluding: fromStation.stopID),
            onPickTo: { pick($0, handler: onPickTo) },
            canSwap: canSwap,
            onSwap: onSwap,
            swapAccessibilityLabel: "Swap stations"
        )
    }

    private func menuOptions(excluding stopID: String) -> [ShellRouteStationMenuOption] {
        stations
            .filter { $0.stopID != stopID }
            .map { station in
                ShellRouteStationMenuOption(
                    id: station.stopID,
                    menuTitle: station.shortName,
                    fieldTitle: station.shortName
                )
            }
    }

    private func pick(_ option: ShellRouteStationMenuOption, handler: (UPStation) -> Void) {
        guard let station = stations.first(where: { $0.stopID == option.id }) else { return }
        handler(station)
    }
}

// MARK: - Upcoming trains

private struct ShellUPUpcomingTrainsSection: View {
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject var viewModel: UPExpressViewModel
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @ObservedObject private var ads = AdsManager.shared

    let from: GOStation
    let to: GOStation
    let onRowTap: (GoViewModel.GoTrip) -> Void
    let onAddTrain: (GoViewModel.GoTrip) -> Void

    @State private var now = Date()

    private var freePreviewLimit: Int? {
        entitlementManager.freeTripLimit
    }

    private func visibleTrips(_ displayed: [GoViewModel.GoTrip]) -> [GoViewModel.GoTrip] {
        if let limit = freePreviewLimit {
            return Array(displayed.prefix(limit))
        }
        return displayed
    }

    private var viewingToday: Bool {
        Calendar.current.isDateInToday(viewModel.selectedServiceDate)
    }

    private var displayedTrips: [GoViewModel.GoTrip] {
        viewModel.trips
            .filter { trip in
                if viewingToday {
                    guard GoTripList.isActiveTrip(trip, now: now) else { return false }
                    return trip.departDate > now
                }
                return Calendar.current.isDate(trip.departDate, inSameDayAs: viewModel.selectedServiceDate)
            }
            .sorted { $0.departDate < $1.departDate }
    }

    var body: some View {
        // Filter and sort once per body (the 1 s tick re-runs it), not once
        // per reference.
        let displayed = displayedTrips
        Section {
            rows(displayed)
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("UPCOMING TRAINS")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(ShellTheme.sectionLabelTracking)
                    .foregroundStyle(ShellTheme.tertiaryText)
                Spacer(minLength: 8)
                if let updated = viewModel.lastUpdated {
                    ShellRelativeUpdatedLabel(updated: updated)
                }
                if viewModel.isShowingCachedData {
                    Text("Cached")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
            }
            .textCase(nil)
            .padding(.top, 0)
            .padding(.bottom, 2)
        }
        .onScheduleResume { _, current in now = current }
        // Row countdowns tick on their own; this only drops departed trains.
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { tick in
            now = tick
        }
    }

    @ViewBuilder
    private func rows(_ displayedTrips: [GoViewModel.GoTrip]) -> some View {
        if viewModel.sameStation {
            VStack(alignment: .leading, spacing: 6) {
                Text("Pick different stations")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text("Choose where you're boarding and where you're going.")
                    .font(.system(size: 13))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 12)
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
        } else if viewModel.isLoading && viewModel.trips.isEmpty {
            ForEach(0..<4, id: \.self) { _ in
                ShellScheduleSkeletonRow()
                    .shellScheduleListRowChrome()
                    .listRowSeparator(.hidden)
            }
        } else if let error = viewModel.error, viewModel.trips.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Couldn't load schedule")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 12)
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
        } else if displayedTrips.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("No upcoming UP Express trips")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text("Try another destination or pull to refresh.")
                    .font(.system(size: 13))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 12)
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
        } else {
            let rows = visibleTrips(displayedTrips)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, trip in
                ShellTripScheduleRow(
                    trip: trip,
                    from: from,
                    to: to,
                    now: now,
                    onTap: { onRowTap(trip) }
                )
                .shellSwipeAddToMyTrains(trip: trip, from: from, to: to, isSaved: tracker.isSaved(tripID: trip.id)) {
                    onAddTrain(trip)
                }
                .shellScheduleListRowChrome()

                if let adSlot = ads.departureAdSlot(afterRowAt: index, rowCount: rows.count) {
                    ShellDepartureAdRow(slot: adSlot)
                }
            }
        }

        if freePreviewLimit != nil, !displayedTrips.isEmpty, !viewModel.isLoading {
            ShellProPreviewTeaser {
                entitlementManager.presentPaywall(source: .fullSchedule, bypassSessionLimit: true)
            }
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
        }
    }
}
