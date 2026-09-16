//
//  UnionV2View.swift
//  Go Transit-Tracker
//
//  V2 Union departures board that matches the My Trains / Passport shell style:
//  a fixed `ShellSheetHeader`, white background, and Flighty-style rows. Reuses
//  `UnionViewModel`; tapping a row opens the shared trip-detail sheet (same as
//  My Trains) rather than a pushed dark screen.
//

import SwiftUI
import Combine

struct UnionV2View: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @Environment(\.shellBottomInset) private var bottomInset
    @StateObject private var viewModel = UnionViewModel()

    @State private var now = Date()
    /// Selected GO line code to filter the board by; nil = all lines.
    @State private var lineFilter: String?

    private var activeTrips: [GoViewModel.GoTrip] {
        viewModel.trips.filter { GoTripList.isActiveTrip($0, now: now) }
    }

    /// Board after applying the line filter.
    private var displayTrips: [GoViewModel.GoTrip] {
        guard let lineFilter else { return activeTrips }
        return activeTrips.filter { $0.lineCode == lineFilter }
    }

    /// Distinct GO lines present in the current board (for the filter menu).
    private var availableLines: [GOLine] {
        let codes = Set(activeTrips.compactMap { $0.lineCode })
        return GOLine.all.filter { codes.contains($0.code) }
    }

    var body: some View {
        content
            .background(ShellTheme.sheetBackground)
            .shellPinnedHeader {
                ShellSheetHeader(title: "Union departures") { lineFilterMenu }
            }
        .task { await viewModel.loadDepartures() }
        .onAppear {
            if settings.autoRefreshDepartures { viewModel.startLiveRefresh() }
        }
        .onDisappear { viewModel.stopLiveRefresh() }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
    }

    /// Trailing filter/sort control — lets the rider narrow the board to one line.
    private var lineFilterMenu: some View {
        Menu {
            Picker("Filter by line", selection: $lineFilter) {
                Text("All Lines").tag(String?.none)
                ForEach(availableLines, id: \.code) { line in
                    Text(line.name).tag(Optional(line.code))
                }
            }
        } label: {
            ShellHeaderCircleButton(
                systemName: "line.3.horizontal.decrease",
                isActive: lineFilter != nil
            )
        }
        .accessibilityLabel("Filter departures by line")
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading && viewModel.trips.isEmpty {
            loadingState
        } else if displayTrips.isEmpty {
            emptyState
        } else {
            List {
                ForEach(displayTrips, id: \.id) { trip in
                    ShellTripScheduleRow(
                        trip: trip,
                        from: GOStation.union,
                        to: viewModel.destinationStation(for: trip),
                        titleStyle: .destinationOnly,
                        now: now,
                        onTap: { openDetail(trip) }
                    )
                    .shellScheduleListRowChrome()
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(ShellTheme.sheetBackground)
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.loadDepartures(forceRefresh: true) }
        }
    }

    // MARK: - Empty / loading

    private var loadingState: some View {
        VStack {
            Spacer()
            ProgressView()
                .tint(ShellTheme.accent)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            ShellUnionTowerIcon(height: 36, tint: ShellTheme.accent)
            Text("No Union departures right now")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
            Text("Check back closer to service hours for live boards.")
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
    }

    // MARK: - Helpers

    private func openDetail(_ trip: GoViewModel.GoTrip) {
        let destination = viewModel.destinationStation(for: trip)
        navigation.presentTripDetail(
            TripDetailSelection(id: trip.id, trip: trip, from: .union, to: destination)
        )
    }

}
