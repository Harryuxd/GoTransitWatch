import SwiftUI
import Combine

//
//  UnionView.swift
//  Union live board as a root tab (and still reachable from the Trips hub).
//  Lists only active departures so the board opens on the next train.
//

struct UnionView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var viewModel = UnionViewModel()

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    var body: some View {
        NavigationStack {
            unionContent
                .background(Color.ink.ignoresSafeArea())
                .navigationTitle("Union")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Color.ink, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .task { await viewModel.loadDepartures() }
        .onAppear {
            if settings.autoRefreshDepartures {
                viewModel.startLiveRefresh()
            }
        }
        .onDisappear {
            viewModel.stopLiveRefresh()
        }
        .onChange(of: settings.autoRefreshDepartures) { _, isEnabled in
            if isEnabled {
                viewModel.startLiveRefresh()
            } else {
                viewModel.stopLiveRefresh()
            }
        }
    }

    @ViewBuilder
    private var unionContent: some View {
        if viewModel.isLoading && viewModel.trips.isEmpty {
            List {
                HStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(UIColor.secondarySystemBackground))
                        .frame(width: 108, height: 12)
                    Spacer()
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(UIColor.secondarySystemBackground))
                        .frame(width: 92, height: 12)
                }
                .redacted(reason: .placeholder)
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                ForEach(0..<4, id: \.self) { _ in
                    UnionTripSkeletonRow()
                        .listRowInsets(EdgeInsets(top: 8, leading: isPadLayout ? 24 : 16, bottom: 8, trailing: isPadLayout ? 24 : 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.ink)
        } else if let error = viewModel.error, viewModel.trips.isEmpty {
            ServiceErrorView(message: error)
        } else if viewModel.trips.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "building.2.crop.circle")
                    .font(.system(size: 42))
                    .foregroundColor(.secondary)
                Text("No Union departures right now")
                    .font(.headline)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            UnionDeparturesList(
                trips: viewModel.filteredTrips,
                lastUpdated: viewModel.lastUpdated,
                isShowingCachedData: viewModel.isShowingCachedData,
                isPadLayout: isPadLayout,
                destinationStation: { viewModel.destinationStation(for: $0) },
                onRefresh: { await viewModel.loadDepartures() }
            )
        }
    }
}

/// Union board list with hybrid paging — first ~10 active rows, then more as you scroll.
private struct UnionDeparturesList: View {
    let trips: [GoViewModel.GoTrip]
    let lastUpdated: Date?
    let isShowingCachedData: Bool
    let isPadLayout: Bool
    let destinationStation: (GoViewModel.GoTrip) -> GOStation
    let onRefresh: () async -> Void

    @State private var now = Date()
    @State private var visibleCount = 10
    @State private var tripDetailSelection: TripDetailSelection?
    private let pageSize = 10

    private var activeTrips: [GoViewModel.GoTrip] {
        trips.filter { GoTripList.isActiveTrip($0, now: now) }
    }

    private var displayedTrips: [GoViewModel.GoTrip] {
        Array(activeTrips.prefix(visibleCount))
    }

    var body: some View {
        List {
            if isShowingCachedData {
                OfflineScheduleBanner()
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if let lastUpdated {
                HStack {
                    Text("UNION STATION")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("Updated \(relativeUpdatedText(from: lastUpdated))")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            ForEach(Array(displayedTrips.enumerated()), id: \.element.id) { index, trip in
                let destination = destinationStation(trip)
                GoTripCard(
                    trip: trip,
                    from: .union,
                    to: destination,
                    routeFare: nil,
                    allowsExpansion: true,
                    isHero: index == 0,
                    onOpenTripDetail: {
                        tripDetailSelection = TripDetailSelection(
                            id: trip.id,
                            trip: trip,
                            from: .union,
                            to: destination
                        )
                    }
                )
                .listRowInsets(EdgeInsets(top: 8, leading: isPadLayout ? 24 : 16, bottom: 8, trailing: isPadLayout ? 24 : 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .frame(maxWidth: isPadLayout ? 920 : .infinity, alignment: .center)
                .onAppear {
                    guard index >= displayedTrips.count - 2 else { return }
                    guard visibleCount < activeTrips.count else { return }
                    visibleCount = min(activeTrips.count, visibleCount + pageSize)
                }
            }
        }
        .navigationDestination(item: $tripDetailSelection) { selection in
            TripDetailView(trip: selection.trip, from: selection.from, to: selection.to)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.ink)
        .refreshable {
            await onRefresh()
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
        .onChange(of: trips.map(\.id).joined(separator: "|")) { _, _ in
            visibleCount = pageSize
        }
    }

    private func relativeUpdatedText(from updated: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(updated)))
        if seconds < 60 { return "\(seconds)s ago" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }
        return "\(minutes / 60)h ago"
    }
}

private struct UnionTripSkeletonRow: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(width: 4)

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 8) {
                            skeletonBlock(width: 88, height: 22)
                            skeletonBlock(width: 74, height: 11)
                        }

                        VStack(spacing: 8) {
                            skeletonCapsule(width: 102, height: 20)
                            HStack(spacing: 6) {
                                skeletonLine(width: 48)
                                skeletonLine(width: 48)
                            }
                            skeletonBlock(width: 70, height: 10)
                        }
                        .frame(maxWidth: .infinity)

                        VStack(alignment: .trailing, spacing: 8) {
                            skeletonBlock(width: 88, height: 22)
                            skeletonBlock(width: 96, height: 11)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
            }
        }
        .background(Color.elevatedInk)
        .clipShape(RoundedRectangle(cornerRadius: FlightyTheme.cardRadius, style: .continuous))
        .shadow(color: Color.black.opacity(0.03), radius: 6, y: 2)
        .redacted(reason: .placeholder)
    }

    private func skeletonBlock(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color(UIColor.secondarySystemBackground))
            .frame(width: width, height: height)
    }

    private func skeletonCapsule(width: CGFloat, height: CGFloat) -> some View {
        Capsule(style: .continuous)
            .fill(Color(UIColor.secondarySystemBackground))
            .frame(width: width, height: height)
    }

    private func skeletonLine(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 999, style: .continuous)
            .fill(Color(UIColor.secondarySystemBackground))
            .frame(width: width, height: 2)
    }
}
