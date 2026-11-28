//
//  ShellBusesView.swift
//  Go Transit-Tracker
//
//  V2 Buses plan tab: pick two bus stops, see the trips between them. Schedules are
//  free for everyone; free riders see ads between rows.
//

import Combine
import CoreLocation
import PostHog
import SwiftUI

enum ShellBusBoard {
    /// Upcoming trips that include a bus, in departure order.
    static func trips(
        _ trips: [GoViewModel.GoTrip],
        on serviceDate: Date,
        now: Date,
        calendar: Calendar = .current
    ) -> [GoViewModel.GoTrip] {
        let isToday = calendar.isDate(serviceDate, inSameDayAs: now)
        return trips
            .filter { trip in
                guard trip.legs.contains(where: { $0.mode == .bus }) else { return false }
                guard calendar.isDate(trip.departDate, inSameDayAs: serviceDate) else { return false }
                return !isToday || (GoTripList.isActiveTrip(trip, now: now) && trip.departDate > now)
            }
            .sorted { $0.departDate < $1.departDate }
    }

    /// A remembered stop, or nil when it is no longer in the stop list.
    static func savedStop(
        _ code: String?,
        resolve: (String) -> GOStation? = { GOStopSearchCatalog.shared.resolveStation(forCode: $0) }
    ) -> GOStation? {
        guard let code, !code.isEmpty else { return nil }
        return resolve(code)
    }
}

struct ShellBusesView: View {
    @Environment(\.shellPanelCollapseAction) private var collapsePanel
    @EnvironmentObject private var mapController: ShellMapController
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @ObservedObject private var ads = AdsManager.shared
    @StateObject private var viewModel = GoViewModel(
        persistsRouteSelection: false,
        showsUpcomingDepartures: true,
        offersNextServiceDay: true,
        ignoresFreeTripLimit: true
    )

    private enum Endpoint: String, Identifiable {
        case from, to
        var id: String { rawValue }
    }

    private static let pageSize = 6

    @StateObject private var location = LocationManager()
    @StateObject private var nearby = NearbyBusProvider()
    @StateObject private var stopSchedule = NearbyBusProvider()
    @State private var loggedNearby = false
    @State private var isEditingFavorites = false
    /// From follows the rider's closest stop until they choose one themselves.
    @State private var fromIsClosest = false

    @State private var routeFilter: String?
    @State private var routeOptions: [BusRouteFilterMenu.Option] = []
    @State private var from: GOStation?
    @State private var to: GOStation?
    @State private var didRestore = false
    @State private var picking: Endpoint?
    @State private var now = Date()
    @State private var displayedTripCount = 6
    @State private var busMapPaths: [String: [CLLocationCoordinate2D]] = [:]

    private var isActive: Bool { navigation.isPresentingBusesTab }

    private var pair: (from: GOStation, to: GOStation)? {
        guard let from, let to, from.stopCode != to.stopCode else { return nil }
        return (from, to)
    }

    private var stopScheduleRequest: NearbyBusProvider.StopScheduleRequest? {
        guard let from, to == nil, !fromIsClosest || routeFilter != nil || !viewingToday else { return nil }
        return .init(stopCode: from.stopCode, route: routeFilter, day: viewModel.selectedServiceDate)
    }

    private var showsNearby: Bool { pair == nil && !sameStop && stopScheduleRequest == nil }

    private var usesLocation: Bool { isActive && navigation.shellOverlays.isEmpty }

    private var hasLocationAccess: Bool {
        location.authorizationStatus == .authorizedWhenInUse || location.authorizationStatus == .authorizedAlways
    }

    private var sameStop: Bool { from != nil && from?.stopCode == to?.stopCode }

    private var viewingToday: Bool { Calendar.current.isDateInToday(viewModel.selectedServiceDate) }

    private var refreshes: Bool {
        isActive && pair != nil && viewingToday && settings.autoRefreshDepartures
            && navigation.shellOverlays.isEmpty
    }

    /// Chosen stops are the rider's trip and nearby ones give away where they are, so replays hide them, the rows and the map.
    private var hidesInReplay: Bool { isActive && (from != nil || to != nil || showsNearby) }

    private var displayedTrips: [GoViewModel.GoTrip] {
        ShellBusBoard.trips(viewModel.trips, on: viewModel.selectedServiceDate, now: now)
            .filter { trip in
                routeFilter == nil || trip.legs.contains { $0.mode == .bus && BusRouteFilterMenu.matches($0.lineCode ?? trip.lineCode, filter: routeFilter) }
            }
    }

    private var serviceDateSelection: Binding<Date> {
        Binding(
            get: { viewModel.selectedServiceDate },
            set: { newDate in
                if !Calendar.current.isDate(viewModel.selectedServiceDate, inSameDayAs: newDate) {
                    ShellHaptics.selection()
                }
                if pair == nil {
                    viewModel.selectedServiceDate = Calendar.current.startOfDay(for: newDate)
                } else {
                    viewModel.setSelectedServiceDate(newDate)
                }
            }
        )
    }

    var body: some View {
        List {
            content
                .postHogMask(hidesInReplay)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .shellPinnedHeader { pinnedChrome }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: ShellTheme.chromeInset)
        }
        .refreshable {
            if let from, let request = stopScheduleRequest {
                ShellHaptics.lightImpact()
                now = Date()
                await stopSchedule.loadDepartures(from: from, request: request, now: now)
                ShellHaptics.refreshCompleted()
                return
            }
            if showsNearby {
                ShellHaptics.lightImpact()
                now = Date()
                if let point = location.userLocation { await nearby.load(near: point, route: routeFilter, now: now) }
                ShellHaptics.refreshCompleted()
                return
            }
            guard pair != nil else { return }
            ShellHaptics.lightImpact()
            now = Date()
            await viewModel.loadTrips(forceScheduleRefresh: true)
            ShellHaptics.refreshCompleted()
        }
        .overlay(alignment: .bottomTrailing) {
            favoriteButton
                .padding(.trailing, ShellTheme.horizontalPadding)
                .padding(.bottom, 12)
        }
        .background(ShellTheme.sheetBackground)
        .navigationTitle("")
        .navigationBarHidden(true)
        .modifier(ShellSearchMapReplayMask(isEnabled: hidesInReplay))
        .onAppear(perform: activate)
        .onDisappear {
            viewModel.stopAutoRefresh()
            location.stopUpdating()
        }
        .onChange(of: usesLocation) { _, uses in
            if uses {
                if hasLocationAccess { location.requestLocationIfNeeded() }
            } else {
                location.stopUpdating()
                nearby.cancel()
            }
        }
        .task(id: NearbyTaskID(isOn: usesLocation, listsBuses: showsNearby,
                               point: location.userLocation.map { [$0.coordinate.latitude, $0.coordinate.longitude] },
                               route: routeFilter)) {
            await refreshNearby()
        }
        .task(id: usesLocation ? stopScheduleRequest : nil) {
            guard usesLocation, let from, let request = stopScheduleRequest else { return }
            repeat {
                now = Date()
                await stopSchedule.loadDepartures(from: from, request: request, now: now)
                guard viewingToday, settings.autoRefreshDepartures else { return }
                try? await Task.sleep(for: .seconds(60))
            } while !Task.isCancelled
        }
        .onChange(of: nearby.closestStop) { _, _ in fillFromClosestStop() }
        .onChange(of: isActive) { _, active in
            if active { activate() } else { viewModel.stopAutoRefresh() }
        }
        .onChange(of: refreshes) { _, shouldRefresh in
            if shouldRefresh {
                viewModel.startAutoRefresh()
            } else if !isActive || !navigation.shellOverlays.isEmpty {
                // Hidden or covered. A date change must not land here: stopping also
                // cancels the load it just started.
                viewModel.stopAutoRefresh()
            }
        }
        .onChange(of: navigation.shellOverlays.isEmpty) { _, uncovered in
            // Opening a sheet cancelled any load in progress.
            if uncovered, isActive { load() }
        }
        .onChange(of: displayedTrips.count) { oldCount, newCount in
            if oldCount == 0 || newCount < displayedTripCount { displayedTripCount = Self.pageSize }
        }
        .onChange(of: entitlementManager.isProActive) { _, _ in now = Date() }
        .onScheduleResume { previous, current in
            now = current
            guard isActive else { return }
            if pair == nil {
                if viewModel.needsServiceDayRollover(now: current) {
                    viewModel.selectedServiceDate = Calendar.current.startOfDay(for: current)
                }
                return
            }
            Task { await viewModel.refreshAfterResume(previouslyActiveAt: previous, now: current) }
        }
        // Row countdowns tick on their own; this drops departed buses.
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { tick in
            let previous = now
            now = tick
            guard isActive, viewModel.needsServiceDayRollover(now: tick) else { return }
            if pair == nil {
                viewModel.selectedServiceDate = Calendar.current.startOfDay(for: tick)
            } else {
                Task { await viewModel.refreshAfterResume(previouslyActiveAt: previous, now: tick) }
            }
        }
        .task {
            routeOptions = BusRouteFilterMenu.options(from: ShellRouteCatalog.shared.busRoutes)
            await ShellRouteCatalog.shared.refreshIfNeeded()
            routeOptions = BusRouteFilterMenu.options(from: ShellRouteCatalog.shared.busRoutes)
        }
        .task(id: mapTaskID) { await loadMap() }
        .sheet(isPresented: $isEditingFavorites) {
            ShellFavoriteRoutesEditor(editsBuses: true)
                .environmentObject(settings)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $picking) { endpoint in
            ShellStopSearchSheet(
                title: endpoint == .from ? String(localized: "From") : String(localized: "To"),
                mode: .buses,
                onSelect: { pick($0, for: endpoint) }
            )
            .environmentObject(settings)
            .appPreferredColorScheme()
        }
    }

    // MARK: - Header

    private var pinnedChrome: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                // Free on Buses: other dates are not behind Pro here.
                ShellCompactServiceDatePicker(
                    selection: serviceDateSelection,
                    isLocked: false,
                    onLocked: {}
                ) {
                    ShellServiceDateChevronLabel(date: viewModel.selectedServiceDate)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let collapsePanel { ShellPanelCollapseButton(action: collapsePanel) }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .shellTabHeaderTopPadding()
            .padding(.bottom, 4)

            HStack(alignment: .center, spacing: 12) {
                Text("Buses")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                BusRouteFilterMenu(
                    options: routeOptions, selected: routeFilter,
                    showsNearby: showsNearby, favoriteNumbers: settings.favoriteBusNumbers,
                    favorites: ShellFavoriteRouteItem.busItems(from: settings.favoriteBusRouteKeys),
                    currentFavoriteID: pair.map { "\($0.from.stopCode)|\($0.to.stopCode)" },
                    favoritesLocked: !hasFavoritesAccess,
                    onSelect: selectRoute,
                    onShowNearby: showNearby,
                    onToggleFavoriteNumber: { number in
                        ShellHaptics.selection()
                        settings.toggleFavoriteBusNumber(number)
                    },
                    onSelectFavorite: selectFavorite,
                    onEditFavorites: { hasFavoritesAccess ? isEditingFavorites = true : presentFavoritesPaywall() }
                )
                    .equatable()
                    .shellClearsStatusColumn()
            }
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.bottom, 6)

            HStack(spacing: 8) {
                stopField(.from, station: from)
                Button(action: swap) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(pair == nil ? ShellTheme.tertiaryText : ShellTheme.primaryText)
                        .frame(width: 32, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(pair == nil)
                .accessibilityLabel("Swap stops")
                stopField(.to, station: to)
                if to != nil {
                    Button(action: clearTo) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(ShellTheme.tertiaryText)
                            .frame(width: 32, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear stops")
                }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.bottom, 6)
            .postHogMask(hidesInReplay)

            if let request = stopScheduleRequest {
                departureHeader("UPCOMING BUSES", updated: stopSchedule.stopScheduleRequest == request ? stopSchedule.lastUpdated : nil)
            } else if showsNearby, hasLocationAccess, !nearbyRows.isEmpty {
                departureHeader("NEARBY BUSES", updated: nearby.lastUpdated)
            }
        }
        .background {
            ShellTheme.sheetBackground
                .ignoresSafeArea(edges: .top)
        }
    }

    private func stopField(_ endpoint: Endpoint, station: GOStation?) -> some View {
        Button {
            picking = endpoint
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(endpoint == .from ? "From" : "To")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
                Text(station?.contextMenuName ?? String(localized: "Choose stop"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(station == nil ? ShellTheme.tertiaryText : ShellTheme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ShellTheme.fieldBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(endpoint == .from ? "From" : "To")
        .accessibilityValue(station?.displayName ?? String(localized: "Choose stop"))
    }

    // MARK: - Board

    @ViewBuilder
    private var content: some View {
        if sameStop {
            message(title: String(localized: "Pick different stops"),
                    detail: String(localized: "Choose where you're boarding and where you're going."))
        } else if let pair {
            closestStopRow
            Section {
                rows(from: pair.from, to: pair.to)
            } header: {
                boardHeader
            }
        } else if let from, let request = stopScheduleRequest {
            stopDepartures(from: from, request: request)
        } else {
            nearbyContent
        }
    }

    // MARK: - Nearby

    private var nearbyRows: [(bus: NearbyBus, departures: [NearbyBusDeparture])] {
        nearby.buses.compactMap { bus in
            let departures = bus.departures.filter { $0.date > now }
            return departures.isEmpty ? nil : (bus, departures)
        }
    }

    private func departureHeader(_ title: LocalizedStringKey, updated: Date?) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(ShellTheme.tertiaryText)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let updated { ShellRelativeUpdatedLabel(updated: updated) }
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func stopDepartures(from: GOStation, request: NearbyBusProvider.StopScheduleRequest) -> some View {
        let calendar = NearbyBusProvider.serviceCalendar
        let isToday = calendar.isDate(request.day, inSameDayAs: now)
        let departures = stopSchedule.buses.flatMap { bus in
            bus.departures.filter { !isToday || $0.date > now }.map { (bus: bus, departure: $0) }
        }.sorted { $0.departure.date < $1.departure.date }
        if stopSchedule.stopScheduleRequest != request || (departures.isEmpty && stopSchedule.isLoading) {
            skeletons(4)
        } else if departures.isEmpty, stopSchedule.failed {
            nearbyMessage("wifi.exclamationmark", String(localized: "Schedule unavailable"),
                          String(localized: "Check your connection and try again."),
                          action: String(localized: "Try again")) {
                Task { await stopSchedule.loadDepartures(from: from, request: request, now: .now) }
            }
        } else if let first = departures.first {
            let day = stopSchedule.stopScheduleDay ?? request.day
            if stopSchedule.showsOtherRoutes, let route = request.route {
                message(title: String(localized: "No departures for bus \(route)", comment: "Empty departure board for a bus route. The placeholder is the route code."),
                        detail: String(localized: "Showing other routes from this stop."))
            }
            if !calendar.isDate(day, inSameDayAs: request.day) {
                let time = first.departure.date.formattedTransitTime(using: settings.timeFormat)
                let title = calendar.isDateInTomorrow(day)
                    ? String(localized: "Next bus tomorrow at \(time)", comment: "First departure when there is no more service on the selected day. The placeholder is a clock time.")
                    : String(localized: "Next bus at \(time)", comment: "First departure on the next service date. The date is shown below.")
                let detail = day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
                message(title: title, detail: detail)
            }
            ForEach(Array(departures.enumerated()), id: \.element.departure.id) { index, row in
                busRow(row.bus, departures: [row.departure], index: index, count: departures.count,
                       showsProximity: false, showsCountdown: isToday && calendar.isDate(row.departure.date, inSameDayAs: now))
            }
        } else {
            nearbyMessage("bus", String(localized: "No departures at this stop"),
                          String(localized: "No buses are scheduled for the selected day or the following day."),
                          action: String(localized: "Choose stop")) { picking = .from }
        }
    }

    @ViewBuilder
    private func busRow(_ bus: NearbyBus, departures: [NearbyBusDeparture], index: Int, count: Int,
                        showsProximity: Bool = true, showsCountdown: Bool = true) -> some View {
        NearbyBusRow(bus: bus, departures: departures, now: now, timeFormat: settings.timeFormat,
                     showsTopDivider: index > 0, showsProximity: showsProximity, showsCountdown: showsCountdown) {
            if let departure = departures.first { open(bus, departure) }
        }
        .contextMenu {
            if let departure = departures.first, let made = bus.trip(for: departure),
               !tracker.isSaved(trip: made.trip, from: made.from, to: made.to) {
                Button("Add to My Trips", systemImage: "plus") {
                    add(made.trip, from: made.from, to: made.to)
                }
            }
        }
        .shellScheduleListRowChrome()
        .listRowSeparator(.hidden)
        if isActive, let slot = ads.departureAdSlot(afterRowAt: index, rowCount: count) {
            ShellDepartureAdRow(slot: slot)
        }
    }

    @ViewBuilder
    private var nearbyContent: some View {
        let rows = nearbyRows
        if !rows.isEmpty, hasLocationAccess {
            ForEach(Array(rows.enumerated()), id: \.element.bus.id) { index, row in
                busRow(row.bus, departures: row.departures, index: index, count: rows.count)
            }
        } else {
            switch location.authorizationStatus {
            case .notDetermined:
                nearbyMessage("location", String(localized: "See buses near you"),
                              String(localized: "Allow location to list the closest GO buses."),
                              action: String(localized: "Allow location")) { location.requestLocationIfNeeded() }
            case .denied, .restricted:
                nearbyMessage("location.slash", String(localized: "Location is off"),
                              String(localized: "Turn it on to see buses near you, or choose your stops above."),
                              action: String(localized: "Open Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            default:
                if nearby.failed {
                    nearbyMessage("wifi.exclamationmark", String(localized: "Schedule unavailable"),
                                  String(localized: "Check your connection and try again."),
                                  action: String(localized: "Try again")) {
                        Task { if let point = location.userLocation { await nearby.load(near: point, route: routeFilter) } }
                    }
                } else if nearby.isLoading || nearby.lastUpdated == nil {
                    skeletons(4)
                } else if let routeFilter {
                    nearbyMessage("bus", String(localized: "Bus \(routeFilter) isn't nearby", comment: "Empty state when the picked bus has no departures nearby. Do not translate the route code."),
                                  String(localized: "It doesn't leave near you soon."),
                                  action: String(localized: "Choose stop")) { picking = .from }
                } else {
                    nearbyMessage("bus", String(localized: "No buses nearby"),
                                  String(localized: "No GO buses leave near you soon. Choose stops to plan a trip."),
                                  action: String(localized: "Choose stop")) { picking = .to }
                }
            }
        }
    }

    private func nearbyMessage(_ symbol: String, _ title: String, _ detail: String,
                               action: String, perform: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .foregroundStyle(ShellTheme.primaryText)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(ShellTheme.secondaryText)
                .multilineTextAlignment(.center)
            Button(action: perform) {
                Text(action)
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .modifier(ShellRoutesNextServiceDayButtonChrome())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .shellScheduleListRowChrome()
        .listRowSeparator(.hidden)
    }

    /// With a trip on screen: the closest stop, one tap from being From.
    @ViewBuilder
    private var closestStopRow: some View {
        if let stop = nearby.closestStop, hasLocationAccess, let station = station(for: stop),
           station.stopCode != from?.stopCode, station.stopCode != to?.stopCode {
            Button {
                ShellHaptics.selection()
                from = station
                fromIsClosest = false
                pairChanged()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "location.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color("TransitGreen"))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Closest stop: \(stop.name)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ShellTheme.primaryText)
                            .multilineTextAlignment(.leading)
                        Text(verbatim: stop.proximityText)
                            .font(.caption)
                            .foregroundStyle(ShellTheme.secondaryText)
                    }
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(ShellTheme.fieldBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Uses it as your From stop")
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
        }
    }

    private func station(for stop: NearbyBusStop) -> GOStation? {
        GOStopSearchCatalog.shared.resolveStation(forCode: stop.code)
    }

    private func fillFromClosestStop() {
        guard from == nil || fromIsClosest, to == nil, let stop = nearby.closestStop, let station = station(for: stop),
              station.stopCode != from?.stopCode else { return }
        from = station
        fromIsClosest = true
    }

    private struct NearbyTaskID: Hashable {
        let isOn: Bool
        let listsBuses: Bool
        let point: [Double]?
        let route: String?
    }

    private func refreshNearby() async {
        guard usesLocation, hasLocationAccess, let point = location.userLocation else { return }
        guard showsNearby else {
            if pair != nil { await nearby.findClosestStop(near: point) }
            return
        }
        if routeFilter != nil, from == nil {
            await nearby.findClosestStop(near: point)
            guard !Task.isCancelled else { return }
            fillFromClosestStop()
            if stopScheduleRequest != nil { return }
        }
        while !Task.isCancelled {
            now = Date()
            await nearby.load(near: point, route: routeFilter, now: now)
            fillFromClosestStop()
            if !nearby.buses.isEmpty, !loggedNearby, !Task.isCancelled {
                loggedNearby = true
                AppAnalytics.logEvent(.busNearbyShown)
            }
            try? await Task.sleep(for: .seconds(60))
        }
    }

    private func open(_ bus: NearbyBus, _ departure: NearbyBusDeparture) {
        if let made = bus.trip(for: departure) {
            open(made.trip, from: made.from, to: made.to)
        } else {
            navigation.openBusRouteInSearch(code: bus.route)
        }
    }

    // MARK: - Favourites

    private var hasFavoritesAccess: Bool { entitlementManager.hasAccess(to: .favoriteRoutes) }

    private func presentFavoritesPaywall() {
        entitlementManager.presentPaywall(source: .favoriteRoutes, bypassSessionLimit: true)
    }

    /// Floating star, as on Routes: saves the chosen stops to the bus menu.
    @ViewBuilder
    private var favoriteButton: some View {
        if let pair {
            let isFavorite = settings.isFavoriteBusRoute(from: pair.from.stopCode, to: pair.to.stopCode)
            Button(action: toggleFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isFavorite ? Color("StatusWarningIcon") : ShellTheme.primaryText)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 50, height: 50)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .shellGlassCircle()
            .overlay(alignment: .bottomTrailing) {
                if !hasFavoritesAccess {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .offset(x: -9, y: -9)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(isFavorite ? "Remove from favourite routes" : "Add to favourite routes")
            .accessibilityHint(hasFavoritesAccess ? "" : "Requires GO transit watch Pro")
            .accessibilityValue("\(pair.from.displayName) to \(pair.to.displayName)")
        }
    }

    private func toggleFavorite() {
        guard let pair else { return }
        guard hasFavoritesAccess else { return presentFavoritesPaywall() }
        let saved = settings.toggleFavoriteBusRoute(from: pair.from.stopCode, to: pair.to.stopCode)
        if saved { ShellHaptics.lightImpact() } else { ShellHaptics.selection() }
        AppAnalytics.logEvent(.favoriteRouteToggled(saved: saved))
        UIAccessibility.post(
            notification: .announcement,
            argument: saved ? String(localized: "Added to favourite routes") : String(localized: "Removed from favourite routes")
        )
    }

    private func selectFavorite(_ route: ShellFavoriteRouteItem) {
        guard hasFavoritesAccess else { return presentFavoritesPaywall() }
        ShellHaptics.selection()
        from = route.from
        to = route.to
        fromIsClosest = false
        routeFilter = nil
        AppAnalytics.logEvent(.favoriteRouteOpened)
        pairChanged()
    }

    private func clearTo() {
        ShellHaptics.selection()
        to = nil
        from = nil
        fromIsClosest = true
        pairChanged()
        fillFromClosestStop()
    }

    private func showNearby() {
        selectRoute(nil)
        clearTo()
        viewModel.selectedServiceDate = Calendar.current.startOfDay(for: .now)
    }

    private func selectRoute(_ route: String?) {
        guard route != routeFilter else { return }
        ShellHaptics.selection()
        if route == nil, stopScheduleRequest != nil, fromIsClosest {
            fromIsClosest = false
            pairChanged()
        }
        routeFilter = route
        displayedTripCount = Self.pageSize
        AppAnalytics.logEvent(.lineFilterChanged(screen: .buses, line: route))
    }

    private var boardHeader: some View {
        HStack(spacing: 8) {
            Text("UPCOMING BUSES")
                .font(.system(size: 12, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(ShellTheme.tertiaryText)
            Spacer(minLength: 8)
            if let savedAt = viewModel.offlineScheduleUpdatedAt {
                Text("Saved \(savedAt.formattedTransitTime(using: settings.timeFormat))")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ShellTheme.tertiaryText)
            } else if let updated = viewModel.lastUpdated {
                ShellRelativeUpdatedLabel(updated: updated)
            }
        }
        .textCase(nil)
        .padding(.leading, 4)
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private func rows(from: GOStation, to: GOStation) -> some View {
        let trips = displayedTrips
        if trips.isEmpty, viewModel.isLoading || viewModel.isSearchingTrips {
            skeletons(4)
        } else if trips.isEmpty, let notice = viewModel.serviceDateNotice {
            nextServiceNotice(notice)
        } else if trips.isEmpty {
            if let error = viewModel.error {
                message(title: String(localized: "Schedule unavailable"), detail: error)
            } else if routeFilter != nil {
                message(title: String(localized: "No buses found"),
                        detail: String(localized: "Choose another bus, or show all buses."))
            } else {
                message(title: String(localized: "No buses found"),
                        detail: String(localized: "Try other stops or choose a different date."))
            }
        } else {
            let visible = Array(trips.prefix(displayedTripCount))
            let nextFreeID = ProFeatureGate.freeNextTripID(in: visible, now: now)
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, trip in
                ShellTripScheduleRow(
                    trip: trip,
                    from: from,
                    to: to,
                    fareDual: viewModel.routeFareDual,
                    now: now,
                    unlocksPlatform: trip.id == nextFreeID,
                    onTap: { open(trip, from: from, to: to) }
                )
                .onAppear { loadMore(after: index, visible: visible.count, total: trips.count) }
                .shellSwipeAddToMyTrains(
                    trip: trip, from: from, to: to,
                    isSaved: tracker.isSaved(trip: trip, from: from, to: to)
                ) {
                    add(trip, from: from, to: to)
                }
                .shellScheduleListRowChrome()

                // The ad pool is shared by every departure list, and AdMob loses
                // tracking when one ad sits in two live views.
                if isActive, let slot = ads.departureAdSlot(afterRowAt: index, rowCount: visible.count) {
                    ShellDepartureAdRow(slot: slot)
                }
            }
            if viewModel.isLoading || viewModel.isLoadingMore { skeletons(2) }
        }
    }

    private func skeletons(_ count: Int) -> some View {
        ForEach(0..<count, id: \.self) { _ in
            ShellScheduleSkeletonRow()
                .shellScheduleListRowChrome()
                .listRowSeparator(.hidden)
        }
    }

    private func nextServiceNotice(_ notice: String) -> some View {
        VStack(spacing: 20) {
            Text(notice)
                .font(.system(size: 15))
                .foregroundStyle(ShellTheme.secondaryText)
                .multilineTextAlignment(.center)
            if let next = viewModel.nextAvailableTrip {
                Button {
                    viewModel.showNextServiceDay()
                } label: {
                    Text("Show buses on \(next.departDate.formatted(.dateTime.weekday(.wide).locale(.autoupdatingCurrent)))")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 22)
                        .padding(.vertical, 13)
                        .modifier(ShellRoutesNextServiceDayButtonChrome())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .shellScheduleListRowChrome()
        .listRowSeparator(.hidden)
    }

    private func message(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 12)
        .shellScheduleListRowChrome()
        .listRowSeparator(.hidden)
    }

    // MARK: - Actions

    private func activate() {
        if !didRestore {
            didRestore = true
            from = ShellBusBoard.savedStop(settings.lastBusFromStopCode)
            to = ShellBusBoard.savedStop(settings.lastBusToStopCode)
        }
        guard isActive else { return }
        now = Date()
        if hasLocationAccess { location.requestLocationIfNeeded() }
        load()
        if refreshes { viewModel.startAutoRefresh() }
        updateMap()
    }

    private func load() {
        guard let pair else { return }
        viewModel.configureInitialServiceMode(.buses)
        viewModel.selectRoute(from: pair.from, to: pair.to)
    }

    private func pick(_ station: GOStation, for endpoint: Endpoint) {
        switch endpoint {
        case .from:
            from = station
            fromIsClosest = false
        case .to: to = station
        }
        pairChanged()
    }

    private func swap() {
        guard pair != nil else { return }
        ShellHaptics.swap()
        (from, to) = (to, from)
        fromIsClosest = false
        pairChanged()
    }

    private func pairChanged() {
        // A From the app filled in is not a choice until there is a trip.
        settings.lastBusFromStopCode = fromIsClosest && to == nil ? nil : from?.stopCode
        settings.lastBusToStopCode = to?.stopCode
        displayedTripCount = Self.pageSize
        guard pair != nil else {
            viewModel.stopAutoRefresh()
            return
        }
        fromIsClosest = false
        AppAnalytics.logEvent(.busPairChosen)
        load()
    }

    private func loadMore(after index: Int, visible: Int, total: Int) {
        guard index >= max(0, visible - 2) else { return }
        if displayedTripCount < total {
            displayedTripCount = min(total, displayedTripCount + Self.pageSize)
        } else if viewModel.hasMoreScheduledTrips {
            viewModel.loadMoreTripsIfNeeded()
        }
    }

    private func open(_ trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        storeLegs(of: trip, from: from, to: to)
        ShellScheduleRowActions.handleRowTap(
            trip: trip, from: from, to: to,
            navigation: navigation, entitlementManager: entitlementManager,
            settings: settings, source: .buses
        )
    }

    private func add(_ trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        storeLegs(of: trip, from: from, to: to)
        ShellScheduleRowActions.addFromSwipe(
            trip: trip, from: from, to: to,
            navigation: navigation, entitlementManager: entitlementManager, settings: settings
        )
    }

    private func storeLegs(of trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        guard let legs = trip.journeyLegs, !legs.isEmpty else { return }
        let payload = TripPayloadFactory.makePayload(
            trip: trip, from: from, to: to,
            hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager, tripID: trip.id)
        )
        BusJourneyLegStore.shared.store(legs, forID: payload.id)
    }

    // MARK: - Map

    private struct MapTaskID: Hashable {
        let legs: [GoViewModel.JourneyLeg]
        let from: String?
        let to: String?
        let isActive: Bool
    }

    private var mapLegs: [GoViewModel.JourneyLeg] {
        guard let pair, let trip = displayedTrips.first else { return [] }
        return SearchJourneyMap.legs(trip: trip, from: pair.from, to: pair.to)
    }

    private var mapTaskID: MapTaskID {
        MapTaskID(legs: mapLegs, from: from?.stopCode, to: to?.stopCode, isActive: isActive)
    }

    private func loadMap() async {
        guard isActive else { return }
        busMapPaths = [:]
        updateMap()
        let requests = mapLegs.compactMap { leg -> GOBusMapGeometry.Request? in
            guard leg.mode == .bus, let number = leg.tripNumber, let line = leg.lineCode,
                  let date = leg.departDate, let board = leg.boardStopCode, let alight = leg.alightStopCode else { return nil }
            return .init(id: leg.id, number: number, line: line, date: date, from: board, to: alight)
        }
        guard !requests.isEmpty,
              let paths = try? await GOBusGTFSSchedule.shared.mapPaths(for: requests),
              !Task.isCancelled else { return }
        busMapPaths = paths
        updateMap()
    }

    private func updateMap() {
        guard isActive, let pair else { return }
        mapController.showSearchJourney(legs: mapLegs, from: pair.from, to: pair.to, busPaths: busMapPaths)
    }
}
