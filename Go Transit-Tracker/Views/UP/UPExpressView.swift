//
//  UPExpressView.swift
//  Go Transit-Tracker
//
//  UP Express tab rebuilt like Trips: From/To + swap, alerts hub carousel,
//  GoTripCard list with expand / Trip details navigation.
//

import SwiftUI
import Combine

struct UPExpressView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var viewModel = UPExpressViewModel()

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                UPRouteHeader(viewModel: viewModel)
                tripResults
                    .frame(maxHeight: .infinity)
            }
            .background(Color.ink.ignoresSafeArea())
            .navigationTitle(isPadLayout ? "UP Express" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.ink, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .task { await viewModel.loadBoard() }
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
    private var tripResults: some View {
        if viewModel.sameStation {
            ScrollView {
                VStack(spacing: 16) {
                    UPHubCarousel(alerts: viewModel.alerts)
                        .padding(.horizontal, FlightyTheme.horizontalPadding)
                    SameStationPrompt()
                        .frame(minHeight: 280)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.ink)
        } else if viewModel.isLoading && viewModel.trips.isEmpty {
            ProgressView()
                .tint(Color.upBlue)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = viewModel.error, viewModel.trips.isEmpty {
            ServiceErrorView(message: error) {
                Task { await viewModel.loadBoard(forceScheduleRefresh: true) }
            }
        } else if viewModel.trips.isEmpty {
            ScrollView {
                VStack(spacing: 16) {
                    UPHubCarousel(alerts: viewModel.alerts)
                        .padding(.horizontal, FlightyTheme.horizontalPadding)
                    VStack(spacing: 12) {
                        Image(systemName: "airplane.departure")
                            .font(.system(size: 42))
                            .foregroundStyle(Color.upBlue.opacity(0.85))
                        Text("No UP Express trips right now")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text("\(viewModel.fromStation.shortName) → \(viewModel.toStation.shortName)")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 48)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.ink)
            .refreshable { await viewModel.loadBoard(forceScheduleRefresh: true) }
        } else {
            UPTripList(
                trips: viewModel.trips,
                from: viewModel.fromGOStation,
                to: viewModel.toGOStation,
                routeFare: viewModel.routeFare,
                updated: viewModel.lastUpdated,
                isShowingCachedData: viewModel.isShowingCachedData,
                alerts: viewModel.alerts,
                isPadLayout: isPadLayout,
                onRefresh: { await viewModel.loadBoard(forceScheduleRefresh: true) }
            )
        }
    }
}

// MARK: - Route header

private struct UPRouteHeader: View {
    @ObservedObject var viewModel: UPExpressViewModel
    @State private var pathFlipDegrees: Double = 0

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            // Menu uses the same native UIContextMenuPresentation as long-press cards,
            // but opens on tap — right for From/To station picking.
            stationMenuCard(
                title: "FROM",
                code: viewModel.fromStation.stopID,
                name: viewModel.fromStation.shortName,
                selectedID: viewModel.fromStation.stopID,
                excludeID: viewModel.toStation.stopID,
                alignment: .leading,
                onSelect: viewModel.selectFrom
            )
            .frame(maxWidth: .infinity)

            Button {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                    pathFlipDegrees += 180
                    viewModel.swapStations()
                }
            } label: {
                VStack(spacing: 6) {
                    InterwovenPathMark(lineColor: Color.upBlue)
                        .frame(width: 88, height: 24)
                        .rotation3DEffect(
                            .degrees(pathFlipDegrees),
                            axis: (x: 0, y: 1, z: 0),
                            perspective: 0.55
                        )
                    Text("Switch")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.paper)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Switch direction")

            stationMenuCard(
                title: "TO",
                code: viewModel.toStation.stopID,
                name: viewModel.toStation.shortName,
                selectedID: viewModel.toStation.stopID,
                excludeID: viewModel.fromStation.stopID,
                alignment: .trailing,
                onSelect: viewModel.selectTo
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, FlightyTheme.horizontalPadding)
        .padding(.bottom, 8)
        .padding(.top, 8)
    }

    private func stationMenuCard(
        title: String,
        code: String,
        name: String,
        selectedID: String,
        excludeID: String,
        alignment: HorizontalAlignment,
        onSelect: @escaping (UPStation) -> Void
    ) -> some View {
        let options = viewModel.stations.filter { $0.stopID != excludeID }

        return Menu {
            Picker("", selection: Binding(
                get: { selectedID },
                set: { newID in
                    guard let station = options.first(where: { $0.stopID == newID }) else { return }
                    onSelect(station)
                }
            )) {
                ForEach(options) { station in
                    Text("\(station.stopID) — \(station.shortName)")
                        .tag(station.stopID)
                }
            }
            .labelsHidden()
        } label: {
            VStack(alignment: alignment, spacing: 6) {
                Text(title)
                    .font(FlightyTheme.trackedLabelFont)
                    .tracking(1.2)
                    .foregroundStyle(Color.paper.opacity(0.45))
                HStack(spacing: 6) {
                    Text(code)
                        .font(FlightyTheme.stationCodeFont(hero: true))
                        .foregroundStyle(Color.paper)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.upBlue)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.paper.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) \(name)")
        .accessibilityHint("Choose a station")
    }
}

// MARK: - Hub carousel

private struct UPHubCarousel: View {
    let alerts: [UPAlertItem]

    @State private var activePage: Int? = 0
    @State private var alertsExpanded = false

    private enum HubPage: Int, Hashable {
        case brand = 0
        case alerts = 1
    }

    private var pages: [HubPage] {
        var result: [HubPage] = [.brand]
        if !alerts.isEmpty { result.append(.alerts) }
        return result
    }

    var body: some View {
        VStack(spacing: 10) {
            if pages.count == 1 {
                UPBrandHubCard()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(pages, id: \.self) { page in
                            Group {
                                switch page {
                                case .brand:
                                    UPBrandHubCard()
                                case .alerts:
                                    UPAlertsHubCard(
                                        alerts: alerts,
                                        onExpandedChange: { alertsExpanded = $0 }
                                    )
                                }
                            }
                            .containerRelativeFrame(.horizontal)
                            .id(page.rawValue)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $activePage)

                HubPageIndicatorDots(pageCount: pages.count, activePage: resolvedActiveIndex)
            }
        }
        .padding(.top, 12)
        .onChange(of: pages.count) { _, _ in
            activePage = pages.first?.rawValue ?? 0
            alertsExpanded = false
        }
        .task(id: pages.count) {
            guard pages.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !alertsExpanded else { continue }
                guard let current = pages.firstIndex(where: { $0.rawValue == (activePage ?? 0) }) else {
                    activePage = pages.first?.rawValue
                    continue
                }
                let next = pages[(current + 1) % pages.count]
                withAnimation(.easeInOut(duration: 0.35)) {
                    activePage = next.rawValue
                }
            }
        }
    }

    private var resolvedActiveIndex: Int {
        guard let activePage,
              let index = pages.firstIndex(where: { $0.rawValue == activePage }) else {
            return 0
        }
        return index
    }
}

private struct UPBrandHubCard: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "airplane.departure")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.paper)
                .frame(width: 44, height: 44)
                .background(Color.upBlue, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("UP Express")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.paper)
                Text("Union · Bloor · Mt Dennis · Weston · Pearson")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.paper.opacity(0.7))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct UPAlertsHubCard: View {
    let alerts: [UPAlertItem]
    var onExpandedChange: ((Bool) -> Void)? = nil
    @State private var isExpanded = false

    private var headline: UPAlertItem? { alerts.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                toggleExpanded()
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text("UP EXPRESS ALERTS")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.paper.opacity(0.55))
                        Spacer()
                        Text(alerts.count == 1 ? "1 update" : "\(alerts.count) updates")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.paper.opacity(0.55))
                    }
                    Text(headline?.title ?? "Service alert")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.paper)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)

            if isExpanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let detail = headline?.detail, !detail.isEmpty {
                            Text(detail)
                                .font(.system(size: 14))
                                .foregroundStyle(Color.paper.opacity(0.78))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(Array(alerts.dropFirst())) { alert in
                            VStack(alignment: .leading, spacing: 6) {
                                Divider().overlay(Color.paper.opacity(0.12))
                                Text(alert.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Color.paper)
                                if let detail = alert.detail, !detail.isEmpty {
                                    Text(detail)
                                        .font(.system(size: 13))
                                        .foregroundStyle(Color.paper.opacity(0.7))
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)
            }

            Button {
                toggleExpanded()
            } label: {
                Text(isExpanded ? "Show less" : "Show more")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.upBlue)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func toggleExpanded() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            isExpanded.toggle()
            onExpandedChange?(isExpanded)
        }
    }
}

private struct HubPageIndicatorDots: View {
    let pageCount: Int
    let activePage: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<pageCount, id: \.self) { index in
                Circle()
                    .fill(index == activePage ? Color.upBlue : Color.paper.opacity(0.25))
                    .frame(width: 6, height: 6)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: activePage)
    }
}

// MARK: - Trip list

private struct UPTripList: View {
    let trips: [GoViewModel.GoTrip]
    let from: GOStation
    let to: GOStation
    let routeFare: FareQuote?
    let updated: Date?
    let isShowingCachedData: Bool
    let alerts: [UPAlertItem]
    let isPadLayout: Bool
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

    private var serviceHeaderCaption: String {
        let word = activeTrips.count == 1 ? "trip" : "trips"
        return "\(word) left today"
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    UPHubCarousel(alerts: alerts)
                        .padding(.horizontal, FlightyTheme.horizontalPadding)
                        .padding(.bottom, 12)

                    if isShowingCachedData {
                        OfflineScheduleBanner()
                            .padding(.horizontal, FlightyTheme.horizontalPadding)
                            .padding(.bottom, 8)
                    }

                    ForEach(Array(displayedTrips.enumerated()), id: \.element.id) { index, trip in
                        GoTripCard(
                            trip: trip,
                            from: from,
                            to: to,
                            routeFare: routeFare,
                            allowsExpansion: true,
                            isHero: index == 0,
                            onOpenTripDetail: {
                                tripDetailSelection = TripDetailSelection(
                                    id: trip.id,
                                    trip: trip,
                                    from: from,
                                    to: to
                                )
                            }
                        )
                        .padding(.horizontal, isPadLayout ? 24 : FlightyTheme.horizontalPadding)
                        .padding(.bottom, 12)
                        .onAppear {
                            guard index >= displayedTrips.count - 2 else { return }
                            guard visibleCount < activeTrips.count else { return }
                            visibleCount = min(activeTrips.count, visibleCount + pageSize)
                        }
                    }
                } header: {
                    stickyServiceHeader
                }
            }
        }
        .navigationDestination(item: $tripDetailSelection) { selection in
            UPTripDetailView(trip: selection.trip, from: selection.from, to: selection.to)
        }
        .scrollContentBackground(.hidden)
        .background(Color.ink)
        .refreshable { await onRefresh() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
        .onChange(of: trips.map(\.id).joined(separator: "|")) { _, _ in
            visibleCount = pageSize
        }
    }

    private var stickyServiceHeader: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 10) {
                    Text("\(activeTrips.count)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .monospacedDigit()
                        .frame(width: 28, height: 28)
                        .background(Color.paper, in: Circle())

                    Text(serviceHeaderCaption)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.paper.opacity(0.78))
                }
                Spacer(minLength: 8)
                if let updated {
                    Text("Updated \(relativeUpdatedText(from: updated))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)

            Rectangle()
                .fill(Color.paper.opacity(0.06))
                .frame(height: 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.ink)
    }

    private func relativeUpdatedText(from updated: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(updated)))
        if seconds < 60 { return "\(seconds)s ago" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }
        return "\(minutes / 60)h ago"
    }
}
