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
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @StateObject private var viewModel = UPExpressViewModel()

    private var serviceDateSelection: Binding<Date> {
        Binding(
            get: { viewModel.selectedServiceDate },
            set: { viewModel.setSelectedServiceDate($0) }
        )
    }

    var body: some View {
        List {
            if !viewModel.sameStation {
                if let headline = viewModel.alerts.first {
                    Section {
                        ShellUPAlertBanner(alert: headline, totalCount: viewModel.alerts.count)
                            .shellScheduleListRowChrome()
                    }
                }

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
            Color.clear.frame(height: ShellTheme.chromeInset)
        }
        .refreshable {
            await viewModel.loadBoard(forceScheduleRefresh: true)
        }
        .background(ShellTheme.sheetBackground)
        .navigationTitle("")
        .navigationBarHidden(true)
        .task {
            await viewModel.loadBoard()
        }
        .onAppear {
            if settings.autoRefreshDepartures, viewModel.viewingToday {
                viewModel.startLiveRefresh()
            }
        }
        .onDisappear {
            viewModel.stopLiveRefresh()
        }
        .onChange(of: settings.autoRefreshDepartures) { _, isEnabled in
            if isEnabled, viewModel.viewingToday {
                viewModel.startLiveRefresh()
            } else {
                viewModel.stopLiveRefresh()
            }
        }
        .onChange(of: navigation.isPresentingUPExpressTab) { _, presenting in
            if presenting {
                Task { await viewModel.loadBoard() }
                if settings.autoRefreshDepartures, viewModel.viewingToday {
                    viewModel.startLiveRefresh()
                }
            }
        }
    }

    private var pinnedChrome: some View {
        VStack(alignment: .leading, spacing: 12) {
            serviceDateMenu
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.top, ShellTheme.sheetHeaderTopPadding)

            ShellUPExpressLogo(height: 36, tint: ShellTheme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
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

    private var serviceDateMenu: some View {
        ShellCompactServiceDatePicker(selection: serviceDateSelection) {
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
            settings: settings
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

// MARK: - Alerts

private struct ShellUPAlertBanner: View {
    let alert: UPAlertItem
    let totalCount: Int

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(totalCount == 1 ? "Service alert" : "\(totalCount) UP alerts")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
                Text(alert.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 12)
        .listRowSeparator(.hidden)
    }
}

// MARK: - Upcoming trains

private struct ShellUPUpcomingTrainsSection: View {
    @ObservedObject var viewModel: UPExpressViewModel
    @ObservedObject private var tracker = TrainTrackingManager.shared

    let from: GOStation
    let to: GOStation
    let onRowTap: (GoViewModel.GoTrip) -> Void
    let onAddTrain: (GoViewModel.GoTrip) -> Void

    @State private var now = Date()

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
        Section {
            rows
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
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { tick in
            now = tick
        }
    }

    @ViewBuilder
    private var rows: some View {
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
            HStack(spacing: 10) {
                ProgressView()
                Text("Loading UP Express…")
                    .font(.system(size: 14))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 16)
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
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
            ForEach(displayedTrips, id: \.id) { trip in
                ShellTripScheduleRow(
                    trip: trip,
                    from: from,
                    to: to,
                    now: now,
                    onTap: { onRowTap(trip) }
                )
                .shellSwipeAddToMyTrains(isSaved: tracker.isSaved(tripID: trip.id)) {
                    onAddTrain(trip)
                }
                .shellScheduleListRowChrome()
            }
        }
    }
}
