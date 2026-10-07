//
//  ShellLastRouteUpcomingSection.swift
//  Go Transit-Tracker
//
//  Shows upcoming trains for the rider’s last from→to corridor (persisted in
//  AppSettings). Used on My Trains so opening the app surfaces the last search
//  without visiting the Search tab.
//

import SwiftUI
import Combine

struct ShellLastRouteUpcomingSection: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject private var tracker = TrainTrackingManager.shared

    var onOpenTrip: (GoViewModel.GoTrip, GOStation, GOStation) -> Void
    var onAddTrip: (GoViewModel.GoTrip, GOStation, GOStation) -> Void
    var onChangeRoute: () -> Void

    @State private var trips: [GoViewModel.GoTrip] = []
    @State private var isLoading = false
    @State private var savedScheduleUpdatedAt: Date?
    @State private var scheduleError: String?
    @State private var now = Date()

    private var corridor: (from: GOStation, to: GOStation)? {
        guard let from = GOStation.station(forStopCode: settings.lastFromStopCode),
              let to = GOStation.station(forStopCode: settings.lastToStopCode),
              from.stopCode != to.stopCode,
              !GORouteLineAlignment.sharedLines(between: from, and: to).isEmpty else {
            return nil
        }
        return (from, to)
    }

    private var activeTrips: [GoViewModel.GoTrip] {
        trips.filter { GoTripList.isActiveTrip($0, now: now) }.prefix(3).map { $0 }
    }

    var body: some View {
        if let corridor {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("YOUR ROUTE")
                            .font(.system(size: 12, weight: .semibold))
                            .tracking(ShellTheme.sectionLabelTracking)
                            .foregroundStyle(ShellTheme.tertiaryText)
                        Text("\(corridor.from.contextMenuName) → \(corridor.to.contextMenuName)")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(ShellTheme.primaryText)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 8)
                    Button("Change", action: onChangeRoute)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ShellTheme.accent)
                }
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.top, 12)
                .padding(.bottom, 8)

                if let updated = savedScheduleUpdatedAt {
                    Text("Saved schedule · Last updated \(updated.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 12))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .padding(.horizontal, ShellTheme.horizontalPadding)
                        .padding(.bottom, 8)
                }
                if isLoading && trips.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(0..<2, id: \.self) { _ in
                            ShellScheduleSkeletonRow()
                        }
                    }
                } else if activeTrips.isEmpty {
                    Text(scheduleError ?? "No upcoming trains on this corridor right now.")
                        .font(.system(size: 13))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .padding(.horizontal, ShellTheme.horizontalPadding)
                        .padding(.vertical, 12)
                } else {
                    List {
                        ForEach(activeTrips, id: \.id) { trip in
                            ShellTripScheduleRow(
                                trip: trip,
                                from: corridor.from,
                                to: corridor.to,
                                now: now,
                                onTap: { onOpenTrip(trip, corridor.from, corridor.to) }
                            )
                            .shellSwipeAddToMyTrains(isSaved: tracker.isSaved(trip: trip, from: corridor.from, to: corridor.to)) {
                                onAddTrip(trip, corridor.from, corridor.to)
                            }
                            .shellScheduleListRowChrome()
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .scrollDisabled(true)
                    .frame(height: CGFloat(activeTrips.count) * 100)
                }
            }
            .task(id: routeTaskID) {
                await reloadSchedule()
            }
            .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { tick in
                now = tick
            }
        }
    }

    private var routeTaskID: String {
        "\(settings.lastFromStopCode ?? "")|\(settings.lastToStopCode ?? "")"
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(ShellTheme.cardBorder)
            .frame(height: 1)
            .padding(.leading, ShellTripListLayout.separatorLeadingInset)
    }

    @MainActor
    private func reloadSchedule() async {
        guard let corridor else {
            trips = []
            return
        }
        isLoading = true
        defer { isLoading = false }

        let viewModel = GoViewModel()
        viewModel.fromStation = corridor.from
        viewModel.toStation = corridor.to
        await viewModel.loadTrips()
        trips = viewModel.trips
        savedScheduleUpdatedAt = viewModel.offlineScheduleUpdatedAt
        scheduleError = viewModel.error
        now = Date()
    }
}
