//
//  ShellCorridorAlternatesSection.swift
//  Go Transit-Tracker
//
//  Later trips on the same from→to corridor (trip detail, etc.).
//

import SwiftUI
import Combine

struct ShellCorridorAlternatesSection: View {
    let from: GOStation
    let to: GOStation
    let currentTrip: GoViewModel.GoTrip
    let refreshTrigger: UUID
    /// When false, skips network until primary trip detail content is ready.
    var loadWhenReady: Bool = true
    let onTripTap: (GoViewModel.GoTrip) -> Void

    @ObservedObject private var tracker = TrainTrackingManager.shared

    @StateObject private var routeViewModel = GoViewModel(persistsRouteSelection: false, showsUpcomingDepartures: true)
    @State private var now = Date()
    @State private var didLoadOnce = false

    private var alternatesTaskID: String {
        "\(refreshTrigger.uuidString)-\(loadWhenReady)"
    }

    private var alternates: [GoViewModel.GoTrip] {
        routeViewModel.trips
            .filter { trip in
                guard trip.id != currentTrip.id else { return false }
                guard GoTripList.isActiveTrip(trip, now: now) else { return false }
                return trip.departDate > max(now, currentTrip.departDate)
            }
            .sorted { $0.departDate < $1.departDate }
            .prefix(6)
            .map { $0 }
    }

    var body: some View {
        Group {
            if from.stopCode == to.stopCode {
                EmptyView()
            } else if !didLoadOnce || (routeViewModel.isLoading && routeViewModel.trips.isEmpty) {
                loadingBlock
            } else if !alternates.isEmpty {
                content
            }
        }
        .task(id: alternatesTaskID) {
            guard loadWhenReady else { return }
            await loadCorridor()
            didLoadOnce = true
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { tick in
            now = tick
        }
    }

    private var loadingBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader
            TripDetailLoadingSkeleton(label: String(localized: "Loading next trips"))
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader

            VStack(spacing: 0) {
                ForEach(alternates, id: \.id) { trip in
                    ShellTripScheduleRow(
                        trip: trip,
                        from: from,
                        to: to,
                        now: now,
                        onTap: { onTripTap(trip) }
                    )
                    .shellScheduleListRowChrome()
                    if trip.id != alternates.last?.id {
                        Divider()
                            .padding(.leading, ShellTripListLayout.separatorLeadingInset)
                    }
                }
            }
            .background(ShellTheme.sheetSecondaryBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(ShellTheme.cardBorder, lineWidth: 1)
            }
        }
    }

    private var sectionHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("NEXT TRIPS")
                .font(.system(size: 12, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(ShellTheme.tertiaryText)
            Text("Other options to \(to.routeHeadlineName)")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @MainActor
    private func loadCorridor() async {
        routeViewModel.configureInitialServiceMode(currentTrip.mode == .bus || currentTrip.isMixedMode ? .both : .trains)
        routeViewModel.fromStation = from
        routeViewModel.toStation = to
        await routeViewModel.loadCorridorAlternates(serviceDate: currentTrip.departDate)
    }
}
