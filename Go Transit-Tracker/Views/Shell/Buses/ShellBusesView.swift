//
//  ShellBusesView.swift
//  Go Transit-Tracker
//
//  V2 Buses tab: browse route stops, nearby buses, and saved schedules.
//

import Combine
import CoreLocation
import PostHog
import SwiftUI
import UIKit

enum ShellBusBoard {
    static func showsRelativeTime(until date: Date, now: Date) -> Bool {
        date.timeIntervalSince(now) <= 8 * 3600
    }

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
    /// Lives on the tab chrome, so leaving Buses does not throw away the board.
    final class Store: ObservableObject {
        let viewModel = GoViewModel(
            persistsRouteSelection: false,
            showsUpcomingDepartures: true,
            offersNextServiceDay: true,
            ignoresFreeTripLimit: true
        )
        let stopSchedule = NearbyBusProvider()
        @Published var loggedNearby = false
        @Published var isEditingFavorites = false
        @Published var fromIsClosest = false
        @Published var selectedBus: String?
        @Published var mapLinesBeforeBusSelection: (mode: ShellMapLineMode, codes: Set<String>)?
        /// A stop opened from a map pin: the map stays as it was until the rider moves on.
        @Published var mapKeptForStop: KeptMap?
        @Published var routeOptions: [BusRouteFilterMenu.Option] = [] {
            didSet { sortRoutesByDistance() }
        }
        /// `routeOptions` nearest first, sorted when the routes or nearby buses change rather than on every render.
        @Published private(set) var routesByDistance: [BusRouteFilterMenu.Option] = []
        private var nearbyBuses: [NearbyBus] = []
        @Published var from: GOStation?
        @Published var to: GOStation?
        @Published var didRestore = false
        @Published var picking: Endpoint?
        @Published var isSearchingStops = false
        @Published var stopQuery = ""
        @Published var loadedStopScope: (date: Date, connections: BusStopConnections)?
        @Published var failedStopScope: Date?
        @Published var routePatterns: (request: RoutePatternRequest, patterns: [RouteStopsProvider.BusPattern])?
        @Published var failedRoutePatterns: RoutePatternRequest?
        @Published var expandedRoutePatterns = Set<String>()
        @Published var stopScopeRetry = 0
        @Published var now = Date()
        @Published var displayedTripCount = 6
        @Published var busMapPaths: [String: [CLLocationCoordinate2D]] = [:]
        /// The route circles have already rolled in during this launch.
        @Published var didRollStrip = false

        private var cancellables = Set<AnyCancellable>()

        init() {
            viewModel.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            }.store(in: &cancellables)
            stopSchedule.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            }.store(in: &cancellables)
        }

        func nearbyBusesChanged(_ buses: [NearbyBus]) {
            nearbyBuses = buses
            sortRoutesByDistance()
        }

        private func sortRoutesByDistance() {
            let sorted = ShellBusesView.sortedByDistance(routeOptions, nearby: nearbyBuses)
            if sorted != routesByDistance { routesByDistance = sorted }
        }
    }

    @Environment(\.shellPanelCollapseAction) private var collapsePanel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject var store: Store

    private var viewModel: GoViewModel { store.viewModel }
    private var stopSchedule: NearbyBusProvider { store.stopSchedule }
    private var loggedNearby: Bool {
        get { store.loggedNearby }
        nonmutating set { store.loggedNearby = newValue }
    }
    private var isEditingFavorites: Bool {
        get { store.isEditingFavorites }
        nonmutating set { store.isEditingFavorites = newValue }
    }
    private var fromIsClosest: Bool {
        get { store.fromIsClosest }
        nonmutating set { store.fromIsClosest = newValue }
    }
    private var selectedBus: String? {
        get { store.selectedBus }
        nonmutating set { store.selectedBus = newValue }
    }
    private var mapLinesBeforeBusSelection: (mode: ShellMapLineMode, codes: Set<String>)? {
        get { store.mapLinesBeforeBusSelection }
        nonmutating set { store.mapLinesBeforeBusSelection = newValue }
    }
    private var mapKeptForStop: KeptMap? {
        get { store.mapKeptForStop }
        nonmutating set { store.mapKeptForStop = newValue }
    }
    private var routeOptions: [BusRouteFilterMenu.Option] {
        get { store.routeOptions }
        nonmutating set { store.routeOptions = newValue }
    }
    private var from: GOStation? {
        get { store.from }
        nonmutating set { store.from = newValue }
    }
    private var to: GOStation? {
        get { store.to }
        nonmutating set { store.to = newValue }
    }
    private var didRestore: Bool {
        get { store.didRestore }
        nonmutating set { store.didRestore = newValue }
    }
    private var picking: Endpoint? {
        get { store.picking }
        nonmutating set { store.picking = newValue }
    }
    private var isSearchingStops: Bool {
        get { store.isSearchingStops }
        nonmutating set { store.isSearchingStops = newValue }
    }
    private var stopQuery: String {
        get { store.stopQuery }
        nonmutating set { store.stopQuery = newValue }
    }
    private var loadedStopScope: (date: Date, connections: BusStopConnections)? {
        get { store.loadedStopScope }
        nonmutating set { store.loadedStopScope = newValue }
    }
    private var failedStopScope: Date? {
        get { store.failedStopScope }
        nonmutating set { store.failedStopScope = newValue }
    }
    private var routePatterns: (request: RoutePatternRequest, patterns: [RouteStopsProvider.BusPattern])? {
        get { store.routePatterns }
        nonmutating set { store.routePatterns = newValue }
    }
    private var failedRoutePatterns: RoutePatternRequest? {
        get { store.failedRoutePatterns }
        nonmutating set { store.failedRoutePatterns = newValue }
    }
    private var expandedRoutePatterns: Set<String> {
        get { store.expandedRoutePatterns }
        nonmutating set { store.expandedRoutePatterns = newValue }
    }
    private var stopScopeRetry: Int {
        get { store.stopScopeRetry }
        nonmutating set { store.stopScopeRetry = newValue }
    }
    private var now: Date {
        get { store.now }
        nonmutating set { store.now = newValue }
    }
    private var displayedTripCount: Int {
        get { store.displayedTripCount }
        nonmutating set { store.displayedTripCount = newValue }
    }
    private var busMapPaths: [String: [CLLocationCoordinate2D]] {
        get { store.busMapPaths }
        nonmutating set { store.busMapPaths = newValue }
    }

    enum BusBoard: String { case nearby, favourites }
    private var board: BusBoard { BusBoard(rawValue: boardRaw) ?? .nearby }

    enum Endpoint: String, Identifiable {
        case from, to
        var id: String { rawValue }
    }

    struct KeptMap: Equatable {
        let stopCode: String
        /// Nearby pins were on the map when the stop was tapped.
        let showsNearby: Bool
    }

    struct RoutePatternRequest: Hashable {
        let route: String
        let date: Date
    }

    private struct StopScopeTask: Hashable {
        let date: Date
        let retry: Int
    }

    private static let pageSize = 6
    private static let routeStopPreviewCount = 8

    @ObservedObject var location: LocationManager
    @ObservedObject var nearby: NearbyBusProvider
    /// Not observed: map moves, tab switches and other tabs' sheets must not re-render Buses,
    /// which stays mounted behind them. `ShellBusesTab` passes in the two flags Buses shows.
    let navigation: AppShellNavigationModel
    let mapController: ShellMapController
    let isActive: Bool
    /// No shell sheet covers Buses. Only meaningful while `isActive`.
    let isUncovered: Bool
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var introductions = ShellIntroductionState.shared
    @ObservedObject private var adsManager = AdsManager.shared
    @AppStorage(UpdateReleaseFlow.busesTourKey) private var hasSeenBusTour = false
    @State private var isShowingBusTour = false
    @State private var busTourTargetsReady = false
    @State private var busTourSettingsPresented = false
    @FocusState private var stopFieldFocused: Bool
    /// Nearby Routes or Favourite Buses, chosen from the title menu.
    @AppStorage("buses.board", store: SharedDefaults.userDefaults()) private var boardRaw = BusBoard.nearby.rawValue
    private var pair: (from: GOStation, to: GOStation)? {
        guard selectedBus == nil, let from, let to, from.stopCode != to.stopCode else { return nil }
        return (from, to)
    }

    private var stopScheduleRequest: NearbyBusProvider.StopScheduleRequest? {
        guard selectedBus == nil, let from, to == nil, !fromIsClosest || !viewingToday else { return nil }
        return .init(stopCode: from.stopCode, route: nil, day: viewModel.selectedServiceDate)
    }

    private var departureStop: GOStation? { from }

    private var nearbyMapStops: [MapBusStop] {
        isActive && (showsNearby || mapKeptForStop?.showsNearby == true)
            ? MapBusStop.stops(fromNearby: nearby.buses, now: now) : []
    }
    private var showsNearby: Bool { selectedBus == nil && pair == nil && !sameStop && stopScheduleRequest == nil }

    private var serviceDay: Date { Calendar.current.startOfDay(for: viewModel.selectedServiceDate) }

    private var routePatternRequest: RoutePatternRequest? {
        selectedBus.map { .init(route: $0, date: serviceDay) }
    }

    private var stopConnections: BusStopConnections? {
        guard loadedStopScope?.date == serviceDay else { return nil }
        return loadedStopScope?.connections
    }

    private var usesLocation: Bool { isActive && selectedBus == nil && isUncovered }
    private var canLoadStopDepartures: Bool { isActive && isUncovered }

    private var hasLocationAccess: Bool {
        location.authorizationStatus == .authorizedWhenInUse || location.authorizationStatus == .authorizedAlways
    }

    private var sameStop: Bool { from != nil && from?.stopCode == to?.stopCode }

    private var viewingToday: Bool { Calendar.current.isDateInToday(viewModel.selectedServiceDate) }

    private var refreshes: Bool {
        isActive && pair != nil && viewingToday && settings.autoRefreshDepartures
            && isUncovered
    }

    /// Chosen stops are the rider's trip and nearby ones give away where they are, so replays hide them, the rows and the map.
    private var hidesInReplay: Bool { isActive && selectedBus == nil && (from != nil || to != nil || showsNearby) }

    private var displayedTrips: [GoViewModel.GoTrip] {
        ShellBusBoard.trips(viewModel.trips, on: viewModel.selectedServiceDate, now: now)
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

    private var boardContent: some View {
        VStack(spacing: 0) {
            pinnedChrome
            List {
                content
                    .postHogMask(hidesInReplay)
            }
            .id(selectedBus)
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: ShellTheme.chromeInset)
            }
            .refreshable {
                if let departureStop, let request = stopScheduleRequest {
                    ShellHaptics.lightImpact()
                    now = Date()
                    await stopSchedule.loadDepartures(from: departureStop, request: request, now: now)
                    ShellHaptics.refreshCompleted()
                    return
                }
                if let request = routePatternRequest {
                    now = Date()
                    await loadRoutePatterns(request)
                    return
                }
                if showsNearby {
                    ShellHaptics.lightImpact()
                    now = Date()
                    if let point = location.userLocation { await nearby.load(near: point, now: now) }
                    ShellHaptics.refreshCompleted()
                    return
                }
                guard pair != nil else { return }
                ShellHaptics.lightImpact()
                now = Date()
                await viewModel.loadTrips(forceScheduleRefresh: true)
                ShellHaptics.refreshCompleted()
            }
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
    }

    private var liveBoardContent: some View {
        boardContent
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
                               point: location.userLocation.map { [$0.coordinate.latitude, $0.coordinate.longitude] })) {
            await refreshNearby()
        }
        .task(id: canLoadStopDepartures ? stopScheduleRequest : nil) {
            guard canLoadStopDepartures, let departureStop, let request = stopScheduleRequest else { return }
            repeat {
                now = Date()
                await stopSchedule.loadDepartures(from: departureStop, request: request, now: now)
                guard viewingToday, settings.autoRefreshDepartures else { return }
                try? await Task.sleep(for: .seconds(60))
            } while !Task.isCancelled
        }
        .onChange(of: nearby.closestStop) { _, _ in fillFromClosestStop() }
        .onReceive(nearby.$buses) { store.nearbyBusesChanged($0) }
        // Nearby stops and their next buses on the map, only while this list is showing.
        .onChange(of: nearbyMapStops, initial: true) { _, stops in mapController.setNearbyBusStops(stops) }
        .onDisappear { mapController.setNearbyBusStops([]) }
        // Leaving a stop opened from the map puts the map back the way the sheet expects.
        .onChange(of: KeptMapRelease(from: from?.stopCode, to: to?.stopCode, route: selectedBus)) { _, state in
            guard let kept = mapKeptForStop,
                  state.from != kept.stopCode || state.to != nil || state.route != nil else { return }
            releaseKeptMap()
        }
        // Tapping a stop pin opens its departures here, but only while Buses is the tab in front.
        .onChange(of: isActive, initial: true) { _, active in
            mapController.onBusStopTap = active ? { pickMapStop($0) } : nil
        }
        .onChange(of: isActive) { _, active in
            if active { activate() } else { viewModel.stopAutoRefresh() }
        }
        .onChange(of: refreshes) { _, shouldRefresh in
            if shouldRefresh {
                viewModel.startAutoRefresh()
            } else if !isActive || !isUncovered {
                // Hidden or covered. A date change must not land here: stopping also
                // cancels the load it just started.
                viewModel.stopAutoRefresh()
            }
        }
        .onChange(of: isUncovered) { _, uncovered in
            // Opening a sheet cancelled any load in progress.
            if uncovered, isActive { load() }
        }
        .onChange(of: displayedTrips.count) { oldCount, newCount in
            if oldCount == 0 || newCount < displayedTripCount { displayedTripCount = Self.pageSize }
        }
        .onChange(of: entitlementManager.isProActive) { _, _ in now = Date() }
        .onScheduleResume { previous, current in
            // Hidden: `activate()` catches `now` up on the way back.
            guard isActive else { return }
            now = current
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
            guard isActive else { return }
            let previous = now
            now = tick
            guard viewModel.needsServiceDayRollover(now: tick) else { return }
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
    }

    private var tourBoardContent: some View {
        liveBoardContent
        .onReceive(ShellSpotlightTargets.shared.$revision) { _ in
            guard isActive, !hasSeenBusTour else { return }
            let ready = ShellSpotlightTargets.shared.isReady(only: ShellSpotlightStep.busSteps)
            if ready != busTourTargetsReady { busTourTargetsReady = ready }
        }
        .onReceive(navigation.settingsPresentation.$isPresented) { busTourSettingsPresented = $0 }
        .task(id: busTourTrigger) { await presentBusTourIfReady() }
        .onChange(of: isActive && isUncovered && entitlementManager.presentedPaywallSource == nil) { _, clear in
            if !clear && isShowingBusTour {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { isShowingBusTour = false }
            }
        }
        .fullScreenCover(isPresented: $isShowingBusTour, onDismiss: {
            introductions.isPresentingTour = false
        }) {
            ShellSpotlightTourView(onlySteps: ShellSpotlightStep.busSteps) { completed in
                if completed { hasSeenBusTour = true }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { isShowingBusTour = false }
            }
            .presentationBackground(.clear)
        }
    }

    var body: some View {
        let activePickerScope = picking.flatMap { pickerScope(for: $0) }
        tourBoardContent
        .task(id: mapTaskID) { await loadMap() }
        .onChange(of: routePatternRequest) { _, _ in
            expandedRoutePatterns = []
        }
        .task(id: isActive ? routePatternRequest : nil) {
            if isActive, let request = routePatternRequest { await loadRoutePatterns(request) }
        }
        .task(id: isActive && selectedBus == nil && from != nil
              ? StopScopeTask(date: serviceDay, retry: stopScopeRetry) : nil) {
            if isActive, selectedBus == nil, from != nil { await loadStopScope() }
        }
        .sheet(isPresented: Binding(get: { isEditingFavorites }, set: { isEditingFavorites = $0 })) {
            ShellFavoriteRoutesEditor(editsBuses: true)
                .environmentObject(settings)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: Binding(get: { picking }, set: { picking = $0 })) { endpoint in
            ShellStopSearchSheet(
                title: endpoint == .from ? String(localized: "From") : String(localized: "To"),
                mode: .buses,
                otherEndpointCode: endpoint == .from ? to?.stopCode : from?.stopCode,
                scope: activePickerScope,
                retryScope: { stopScopeRetry += 1 },
                onSelect: { pick($0, for: endpoint) }
            )
            .environmentObject(settings)
            .appPreferredColorScheme()
        }
    }

    private var busTourEligible: Bool {
        (!ProcessInfo.processInfo.arguments.contains("-UITesting")
            || ProcessInfo.processInfo.arguments.contains("-UITestBusesTour"))
            && isActive && isUncovered && settings.hasCompletedOnboarding && !hasSeenBusTour
            && !isSearchingStops && !isEditingFavorites && picking == nil
            && scenePhase == .active && !introductions.blocksSystemPrompts
            && !adsManager.isTrackingPromptPending && entitlementManager.presentedPaywallSource == nil
            && !navigation.isShowingWhatsNew && !busTourSettingsPresented
    }

    private var busTourTrigger: String {
        "\(busTourEligible)|\(busTourTargetsReady)|\(store.didRollStrip)"
    }

    private func presentBusTourIfReady() async {
        guard busTourEligible, busTourTargetsReady, store.didRollStrip else { return }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled, busTourEligible,
              ShellSpotlightTargets.shared.isReady(only: ShellSpotlightStep.busSteps) else { return }
        introductions.isPresentingTour = true
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isShowingBusTour = true }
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
                .shellSpotlightTarget(.busDate, isActive: isActive)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let collapsePanel { ShellPanelCollapseButton(action: collapsePanel) }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .shellTabHeaderTopPadding()
            .padding(.bottom, 4)

            HStack(alignment: .center, spacing: 12) {
                boardMenu
                    .shellSpotlightTarget(.busMenu, isActive: isActive)
                Spacer(minLength: 8)
            }
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.bottom, 2)

            stopSearchField
                .shellSpotlightTarget(.busSearch, isActive: isActive && !isSearchingStops)
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.top, 6)
                .padding(.bottom, 8)

            if !isSearchingStops {
                BusRouteCircleStrip(
                    routes: stripRoutes, selected: selectedBus, favoriteNumbers: settings.favoriteBusNumbers,
                    onSelect: { selectRoute(selectedBus == $0 ? nil : $0) },
                    onToggleFavoriteNumber: toggleFavoriteNumber
                )
                .offset(x: store.didRollStrip ? 0 : UIScreen.main.bounds.width)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 4)
                .shellSpotlightTarget(.busRoute, isActive: isActive && !stripRoutes.isEmpty && store.didRollStrip)
                .onAppear { rollRouteStripIn() }
                .onChange(of: stripRoutes.count) { _, _ in rollRouteStripIn() }
            }

            if isSearchingStops {
                EmptyView()
            } else if selectedBus == nil, let request = stopScheduleRequest {
                departureHeader("UPCOMING BUSES", updated: stopSchedule.stopScheduleRequest == request ? stopSchedule.lastUpdated : nil)
            } else if showsNearby, board == .nearby, hasLocationAccess, !nearbyRows.isEmpty {
                departureHeader("NEARBY STOPS", updated: nearby.lastUpdated)
            }
        }
        .background {
            ShellTheme.sheetBackground
                .ignoresSafeArea(edges: .top)
        }
    }

    /// The route circles slide in from the right the first time Buses opens.
    private func rollRouteStripIn() {
        guard !stripRoutes.isEmpty, !store.didRollStrip else { return }
        if UIAccessibility.isReduceMotionEnabled {
            store.didRollStrip = true
        } else {
            withAnimation(.easeOut(duration: 0.45)) { store.didRollStrip = true }
        }
    }

    /// The stop whose departures are listed, when the rider picked it (not the closest-stop fill).
    private var searchedStop: GOStation? {
        guard selectedBus == nil, to == nil, !fromIsClosest else { return nil }
        return from
    }

    /// Search GO bus stops and route numbers from the same field.
    private var stopSearchField: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.secondaryText)
                if isSearchingStops {
                    TextField(String(localized: "Search stops and bus routes", comment: "Buses tab search field for stop names and bus route numbers."), text: Binding(get: { stopQuery }, set: { stopQuery = $0 }))
                        .postHogMask()
                        .font(.system(size: 16))
                        .foregroundStyle(ShellTheme.primaryText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.words)
                        .submitLabel(.search)
                        .focused($stopFieldFocused)
                    if !stopQuery.isEmpty {
                        Button { stopQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(ShellTheme.tertiaryText)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                } else {
                    Button(action: startStopSearch) {
                        HStack {
                            if let stop = searchedStop {
                                Text(verbatim: stop.displayName)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(ShellTheme.primaryText)
                                    .lineLimit(1)
                            } else {
                                Text("Search stops and bus routes", comment: "Buses tab search field for stop names and bus route numbers.")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(ShellTheme.secondaryText)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(searchedStop.map { Text(verbatim: $0.displayName) } ?? Text("Search stops and bus routes"))
                    if searchedStop != nil {
                        Button(action: showNearby) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(ShellTheme.tertiaryText)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(ShellTheme.fieldBackground, in: Capsule())

            if isSearchingStops {
                Button("Cancel", action: endStopSearch)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(ShellTheme.accent)
                    .buttonStyle(.plain)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(ShellAddRouteModel.chainAnimation, value: isSearchingStops)
    }

    private func startStopSearch() {
        ShellHaptics.selection()
        stopQuery = ""
        withAnimation(ShellAddRouteModel.chainAnimation) { isSearchingStops = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            stopFieldFocused = true
        }
    }

    private func endStopSearch() {
        stopFieldFocused = false
        stopQuery = ""
        withAnimation(ShellAddRouteModel.chainAnimation) { isSearchingStops = false }
    }

    /// A stop picked in search or from Favourite Buses: list its departures.
    private func pickSearchedStop(_ station: GOStation) {
        pickStop(station, keepingMap: false)
    }

    private func pickStop(_ station: GOStation, keepingMap: Bool) {
        if keepingMap {
            mapKeptForStop = KeptMap(stopCode: station.stopCode,
                                     showsNearby: mapKeptForStop?.showsNearby ?? showsNearby)
        }
        selectRoute(nil, keepingMap: keepingMap)
        to = nil
        from = station
        fromIsClosest = false
        settings.recordRecentBusStop(station.stopCode)
        endStopSearch()
        pairChanged()
    }

    private func pickMapStop(_ stop: MapBusStop) {
        guard let code = stop.stopCode else { return }
        let station = GOStopSearchCatalog.shared.resolveStation(forCode: code)
            ?? .transient(code: code, name: stop.name, locationType: nil)
        // The rider tapped what they see; leave the map as it is.
        pickStop(station, keepingMap: true)
    }

    private func releaseKeptMap() {
        mapKeptForStop = nil
        // A picked route draws its own map and keeps its saved lines for later.
        guard selectedBus == nil else { return }
        // A trip draws its own path.
        if pair == nil { mapController.setFocusPath([]) }
        if let previous = mapLinesBeforeBusSelection {
            mapController.customLineCodes = previous.codes
            mapController.lineMode = previous.mode
            mapLinesBeforeBusSelection = nil
        }
    }

    private func openRouteInSearch(_ route: String) {
        ShellHaptics.selection()
        if isSearchingStops { endStopSearch() }
        navigation.openBusRouteInSearch(code: route)
    }

    // MARK: - Title menu

    /// Nearby Routes: closest first when we know where the rider is. Favourite Buses:
    /// starred routes only (all routes until any are starred).
    private var stripRoutes: [BusRouteFilterMenu.Option] {
        if board == .favourites {
            guard !settings.favoriteBusNumbers.isEmpty else { return routeOptions }
            let starred = Set(settings.favoriteBusNumbers)
            return routeOptions.filter { $0.code == selectedBus || starred.contains(AppSettings.normalizedBusNumber($0.code)) }
        }
        return store.routesByDistance
    }

    /// Routes stopping near the rider first, by their closest stop; the rest keep their order.
    /// Trips run as variants ("31E", "33A") of the circle's route ("31", "33"), so a variant
    /// counts for its base route too.
    static func sortedByDistance(_ routes: [BusRouteFilterMenu.Option], nearby: [NearbyBus]) -> [BusRouteFilterMenu.Option] {
        var closest: [String: Double] = [:]
        for bus in nearby {
            let exact = AppSettings.normalizedBusNumber(bus.route)
            for key in Set([exact, baseRouteNumber(exact)]) {
                closest[key] = min(closest[key] ?? .infinity, bus.stop.distance)
            }
        }
        guard !closest.isEmpty else { return routes }
        func distance(_ code: String) -> Double {
            let exact = AppSettings.normalizedBusNumber(code)
            return closest[exact] ?? closest[baseRouteNumber(exact)] ?? .infinity
        }
        typealias Ranked = (distance: Double, offset: Int, route: BusRouteFilterMenu.Option)
        let ranked: [Ranked] = routes.enumerated().map { offset, route in
            (distance(route.code), offset, route)
        }
        return ranked
            .sorted { lhs, rhs in lhs.distance != rhs.distance ? lhs.distance < rhs.distance : lhs.offset < rhs.offset }
            .map(\.route)
    }

    /// "31E" → "31"; codes without a letter suffix are unchanged.
    static func baseRouteNumber(_ code: String) -> String {
        let digits = code.prefix { $0.isNumber }
        return digits.isEmpty ? code : String(digits)
    }

    private var boardTitle: Text {
        board == .favourites
            ? Text("Favourite Buses", comment: "Buses tab title when showing the rider's favourite stops and routes.")
            : Text("Nearby Routes", comment: "Buses tab title when showing GO bus routes near the rider, closest first.")
    }

    /// "Nearby Routes ⌄": switches the board and holds saved bus routes (was the ••• menu).
    private var boardMenu: some View {
        Menu {
            Button { switchBoard(.nearby) } label: {
                Label { Text("Nearby Routes") } icon: { Image(systemName: board == .nearby ? "checkmark" : "location") }
            }
            Button { switchBoard(.favourites) } label: {
                Label { Text("Favourite Buses") } icon: { Image(systemName: board == .favourites ? "checkmark" : "star") }
            }
            Section("Favourite Routes") {
                let favorites = ShellFavoriteRouteItem.busItems(from: settings.favoriteBusRouteKeys)
                if favorites.isEmpty {
                    Text("Tap the star on Buses to save one.")
                } else {
                    ForEach(favorites) { route in
                        Button { selectFavorite(route) } label: {
                            Label(route.busTitle, systemImage: hasFavoritesAccess ? "star.fill" : "lock.fill")
                        }
                    }
                    Button {
                        hasFavoritesAccess ? isEditingFavorites = true : presentFavoritesPaywall()
                    } label: {
                        Label("Edit Favourites", systemImage: hasFavoritesAccess ? "pencil" : "lock.fill")
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                boardTitle
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint(Text("Switch between nearby routes and favourite buses", comment: "VoiceOver hint for the Buses tab title menu."))
    }

    private func switchBoard(_ next: BusBoard) {
        ShellHaptics.selection()
        if isSearchingStops { endStopSearch() }
        if next == .nearby || board != next { showNearby() }
        boardRaw = next.rawValue
    }

    // MARK: - Board

    @ViewBuilder
    private var content: some View {
        if isSearchingStops {
            BusStopSearchContent(query: stopQuery, onSelect: pickSearchedStop, onSelectRoute: openRouteInSearch)
                .postHogMask()
        } else if let request = routePatternRequest {
            routeStops(request)
        } else if sameStop {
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
        } else if board == .favourites {
            FavouriteBusStopsBoard(
                now: now,
                routeFilter: settings.favoriteBusNumbers.isEmpty ? nil : Set(settings.favoriteBusNumbers),
                onOpen: pickSearchedStop,
                onSearch: startStopSearch
            )
        } else {
            nearbyContent
        }
    }

    @ViewBuilder
    private func routeStops(_ request: RoutePatternRequest) -> some View {
        if let routePatterns, routePatterns.request == request {
            if routePatterns.patterns.isEmpty {
                message(title: String(localized: "No stops available"),
                        detail: String(localized: "Try another bus route or date."))
            } else {
                ForEach(routePatterns.patterns) { pattern in
                    if let terminal = pattern.stops.last {
                        if pattern.id != routePatterns.patterns.first?.id {
                            Divider()
                                .padding(.horizontal, ShellTheme.horizontalPadding)
                                .padding(.top, 8)
                                .shellScheduleListRowChrome()
                                .listRowSeparator(.hidden)
                        }
                        directionStops(pattern, toward: terminal, request: request)
                    }
                }
            }
        } else if failedRoutePatterns == request {
            nearbyMessage("wifi.exclamationmark", String(localized: "Schedule unavailable"),
                          String(localized: "Check your connection and try again."),
                          action: String(localized: "Try again")) {
                Task { await loadRoutePatterns(request) }
            }
        } else {
            skeletons(4)
        }
    }

    @ViewBuilder
    private func directionStops(_ pattern: RouteStopsProvider.BusPattern, toward terminal: RouteStop,
                                request: RoutePatternRequest) -> some View {
        let expanded = expandedRoutePatterns.contains(pattern.id)
        let visibleStops = pattern.stops.prefix(expanded ? pattern.stops.count : Self.routeStopPreviewCount)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Next toward \(terminal.name)", comment: "Heading for next bus arrivals in one direction. The placeholder is the destination stop name.")
                .font(.headline)
                .foregroundStyle(ShellTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Text("Scheduled")
                .font(.caption)
                .foregroundStyle(ShellTheme.secondaryText)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 12)
        .shellScheduleListRowChrome()
        .listRowSeparator(.hidden)

        ForEach(Array(visibleStops.enumerated()), id: \.element.id) { index, stop in
            let arrivals = pattern.arrivals[index].filter { $0.date >= max(now, request.date) }
            routeStopActions(
                routeSpineStop(stop, arrivals: arrivals, route: request.route,
                               isFirst: index == 0, isLast: index == pattern.stops.count - 1),
                route: request.route, stopCode: stop.code
            )
        }

        if pattern.stops.count > Self.routeStopPreviewCount {
            Button {
                ShellHaptics.selection()
                if expanded {
                    expandedRoutePatterns = expandedRoutePatterns.subtracting([pattern.id])
                } else {
                    expandedRoutePatterns = expandedRoutePatterns.union([pattern.id])
                }
            } label: {
                if expanded {
                    Label("Show less", systemImage: "chevron.up")
                } else {
                    Label("Show more", systemImage: "chevron.down")
                }
            }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ShellTheme.accent)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 16)
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private func routeSpineStop(_ stop: RouteStop, arrivals: [RouteStopsProvider.BusStopArrival],
                                route: String, isFirst: Bool, isLast: Bool) -> some View {
        let row = BusRouteSpineStopRow(
            stopName: stop.name, route: route, times: Array(Set(arrivals.map(\.date))).sorted(),
            isFirst: isFirst, isLast: isLast, now: now, timeFormat: settings.timeFormat
        )
        if let next = arrivals.first {
            Button {
                if let selection = next.tripDetail() {
                    open(selection.trip, from: selection.from, to: selection.to)
                }
            } label: {
                row.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("buses.spineStop.\(stop.code)")
        } else {
            row
        }
    }

    /// Favourite the route or stop, or search the route, from the spine.
    private func routeStopActions(_ row: some View, route: String, stopCode: String) -> some View {
        let routeIsFavourite = settings.isFavoriteBusNumber(route)
        let stopIsFavourite = settings.isFavoriteBusStop(stopCode)
        return row
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button {
                    toggleFavoriteNumber(route)
                } label: {
                    if routeIsFavourite {
                        Label("Remove from favourite routes", systemImage: "star.slash")
                    } else {
                        Label("Add to favourite routes", systemImage: "star")
                    }
                }
                .tint(ShellTheme.accent)

                Button {
                    openRouteInSearch(route)
                } label: {
                    Label("Search", systemImage: "magnifyingglass")
                }
                .tint(.blue)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                Button {
                    ShellHaptics.selection()
                    settings.toggleFavoriteBusStop(stopCode)
                } label: {
                    if stopIsFavourite {
                        Label("Remove from favourites", systemImage: "star.slash")
                    } else {
                        Label("Add to favourites", systemImage: "star")
                    }
                }
                .tint(ShellTheme.accent)
            }
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
    }

    private func inlineTimeRow(at date: Date, route: String) -> some View {
        HStack(spacing: 8) {
            JourneyBusRouteBadge(number: route, size: 34)
            ShellBusDepartureTime(departure: date, now: now, timeFormat: settings.timeFormat, route: route)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, ShellTheme.horizontalPadding + ShellTripListLayout.accentBarSpacing)
        .padding(.trailing, ShellTheme.horizontalPadding)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var noLaterDepartures: some View {
        Text("No later departures", comment: "Expanded stop row when no buses are scheduled after the first departure shown on the left.")
            .font(.subheadline)
            .foregroundStyle(ShellTheme.secondaryText)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 10)
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
    }

    private func loadRoutePatterns(_ request: RoutePatternRequest) async {
        failedRoutePatterns = nil
        do {
            let patterns = try await RouteStopsProvider.busStopPatterns(route: request.route, date: request.date, now: now)
            guard !Task.isCancelled, routePatternRequest == request else { return }
            routePatterns = (request, patterns)
            showRouteMap(request.route, patterns: patterns)
            let shapeRequests = patterns.compactMap(\.shapeRequest)
            if !shapeRequests.isEmpty,
               let paths = try? await GOBusGTFSSchedule.shared.mapPaths(for: shapeRequests),
               !Task.isCancelled, isActive, routePatternRequest == request {
                showRouteMap(request.route, patterns: patterns, paths: paths)
            }
        } catch {
            guard !Task.isCancelled, routePatternRequest == request else { return }
            failedRoutePatterns = request
        }
    }

    private func showRouteMap(_ route: String, patterns: [RouteStopsProvider.BusPattern],
                              paths: [String: [CLLocationCoordinate2D]] = [:]) {
        guard isActive else { return }
        let segments = patterns.compactMap { pattern -> SearchJourneyMap.Segment? in
            let coordinates = paths[pattern.id] ?? SearchJourneyMap.throughStops(pattern.stops.map(\.code))
            guard coordinates.count >= 2 else { return nil }
            return .init(id: pattern.id, coordinates: coordinates, lineCode: route)
        }
        mapController.showBusRoute(route, segments: segments,
                                   stops: MapBusStop.stops(fromPatterns: patterns, route: route, now: now))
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

    private func scheduledDepartures(for request: NearbyBusProvider.StopScheduleRequest) -> [(bus: NearbyBus, departure: NearbyBusDeparture)] {
        guard stopSchedule.stopScheduleRequest == request else { return [] }
        let isToday = NearbyBusProvider.serviceCalendar.isDate(request.day, inSameDayAs: now)
        return stopSchedule.buses.flatMap { bus in
            bus.departures.filter { !isToday || $0.date > now }.map { (bus: bus, departure: $0) }
        }.sorted { $0.departure.date < $1.departure.date }
    }

    @ViewBuilder
    private func stopDepartures(from: GOStation, request: NearbyBusProvider.StopScheduleRequest, inline: Bool = false) -> some View {
        let calendar = NearbyBusProvider.serviceCalendar
        let isToday = calendar.isDate(request.day, inSameDayAs: now)
        let departures = scheduledDepartures(for: request)
        if stopSchedule.stopScheduleRequest != request || (departures.isEmpty && stopSchedule.isLoading) {
            if inline {
                ForEach(0..<NearbyBusPlanner.laterDeparturesPerBus, id: \.self) { _ in
                    HStack(spacing: 8) {
                        ShellSkeleton.block(width: 34, height: 34, cornerRadius: 17)
                        ShellSkeleton.block(width: 48, height: 14)
                    }
                    .padding(.leading, ShellTheme.horizontalPadding + ShellTripListLayout.accentBarSpacing)
                    .padding(.vertical, 10)
                    .shimmering()
                    .accessibilityHidden(true)
                    .shellScheduleListRowChrome()
                    .listRowSeparator(.hidden)
                }
            } else {
                skeletons(4)
            }
        } else if departures.isEmpty, stopSchedule.failed {
            nearbyMessage("wifi.exclamationmark", String(localized: "Schedule unavailable"),
                          String(localized: "Check your connection and try again."),
                          action: String(localized: "Try again")) {
                Task { await stopSchedule.loadDepartures(from: from, request: request, now: .now) }
            }
        } else if inline {
            let laterDepartures = departures.dropFirst().prefix(NearbyBusPlanner.laterDeparturesPerBus)
            if laterDepartures.isEmpty {
                noLaterDepartures
            } else {
                ForEach(Array(laterDepartures.enumerated()), id: \.element.departure.id) { index, row in
                    busRow(row.bus, departures: [row.departure], index: index, count: laterDepartures.count, inline: true)
                }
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
                       showsCountdown: isToday && calendar.isDate(row.departure.date, inSameDayAs: now))
            }
        } else {
            nearbyMessage("bus", String(localized: "No departures at this stop"),
                          String(localized: "No buses are scheduled for the selected day or the following day."),
                          action: String(localized: "Choose stop")) {
                startStopSearch()
            }
        }
    }

    @ViewBuilder
    private func busRow(_ bus: NearbyBus, departures: [NearbyBusDeparture], index: Int, count: Int,
                        showsCountdown: Bool = true, inline: Bool = false,
                        showsLaterDeparturePlaceholders: Bool = false) -> some View {
        let row = Group {
            if inline, let departure = departures.first {
                Button {
                    open(bus, departure)
                } label: {
                    inlineTimeRow(at: departure.date, route: bus.route)
                }
                .buttonStyle(.plain)
            } else {
                NearbyBusRow(bus: bus, departures: departures, now: now, timeFormat: settings.timeFormat,
                             showsCountdown: showsCountdown, showsLaterDeparturePlaceholders: showsLaterDeparturePlaceholders) {
                    if let departure = departures.first { open(bus, departure) }
                }
            }
        }
        if let departure = departures.first, let made = bus.rowTrip(for: departure) {
            row
                .modifier(BusRowSaveActions(trip: made.trip, from: made.from, to: made.to, showsMenu: true) {
                    add(bus, departure)
                })
                .shellScheduleListRowChrome()
                .listRowSeparator(inline ? .hidden : .automatic)
        } else {
            row.shellScheduleListRowChrome()
                .listRowSeparator(inline ? .hidden : .automatic)
        }
        if isActive, let slot = AdsConfig.departureAdSlot(afterRowAt: index, rowCount: count) {
            BusDepartureAdRow(slot: slot)
        }
    }

    @ViewBuilder
    private var nearbyContent: some View {
        let rows = nearbyRows
        if !rows.isEmpty, hasLocationAccess {
            ForEach(Array(rows.enumerated()), id: \.element.bus.id) { index, row in
                busRow(row.bus, departures: row.departures, index: index, count: rows.count,
                       showsLaterDeparturePlaceholders: nearby.nearbyDeparturesArePartial)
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
                        Task { if let point = location.userLocation { await nearby.load(near: point, route: nil) } }
                    }
                } else if nearby.isLoading || nearby.lastUpdated == nil {
                    skeletons(4)
                } else {
                    nearbyMessage("bus", String(localized: "No buses nearby"),
                                  String(localized: "No GO buses leave near you soon. Choose stops to plan a trip."),
                                  action: String(localized: "Choose stop")) { if from == nil { startStopSearch() } else { picking = .to } }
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
        if let stop = nearby.closestStop, hasLocationAccess, let station = station(for: stop), let to,
           station.stopCode != from?.stopCode, canTravel(from: station, to: to) {
            Button {
                ShellHaptics.selection()
                pick(station, for: .from)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "location.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color("TransitGreen"))
                        .accessibilityHidden(true)
                    Text("Closest stop: \(stop.name)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .multilineTextAlignment(.leading)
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
        guard from == nil || fromIsClosest, to == nil else { return }
        guard selectedBus == nil, let stop = nearby.closestStop, let station = station(for: stop),
              station.stopCode != from?.stopCode else { return }
        from = station
        fromIsClosest = true
    }

    private struct NearbyTaskID: Hashable {
        let isOn: Bool
        let listsBuses: Bool
        let point: [Double]?
    }

    private func refreshNearby() async {
        guard usesLocation, hasLocationAccess, let point = location.userLocation else { return }
        guard showsNearby else {
            if pair != nil { await nearby.findClosestStop(near: point) }
            return
        }
        while !Task.isCancelled {
            now = Date()
            await nearby.load(near: point, now: now, reuseFreshResult: true)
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

    private func add(_ bus: NearbyBus, _ departure: NearbyBusDeparture) {
        guard let made = bus.trip(for: departure) else { return }
        add(made.trip, from: made.from, to: made.to)
    }

    // MARK: - Favourites

    private var hasFavoritesAccess: Bool { entitlementManager.hasAccess(to: .favoriteRoutes) }

    private func toggleFavoriteNumber(_ number: String) {
        ShellHaptics.selection()
        settings.toggleFavoriteBusNumber(number)
    }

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
        selectedBus = nil
        mapLinesBeforeBusSelection = nil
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

    private func selectRoute(_ route: String?, keepingMap: Bool = false) {
        guard route != selectedBus else { return }
        ShellHaptics.selection()
        // A kept map still shows the route; its saved lines are the ones to go back to.
        if selectedBus == nil, mapLinesBeforeBusSelection == nil {
            mapLinesBeforeBusSelection = (mapController.lineMode, mapController.customLineCodes)
        }
        selectedBus = route
        if keepingMap, route == nil { return }
        mapController.setFocusPath([])
        if route != nil {
            viewModel.stopAutoRefresh()
        } else if let previous = mapLinesBeforeBusSelection {
            mapController.customLineCodes = previous.codes
            mapController.lineMode = previous.mode
            mapLinesBeforeBusSelection = nil
        }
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
                .modifier(BusRowSaveActions(trip: trip, from: from, to: to, showsMenu: false) {
                    add(trip, from: from, to: to)
                })
                .shellScheduleListRowChrome()

                // The ad pool is shared by every departure list, and AdMob loses
                // tracking when one ad sits in two live views.
                if isActive, let slot = AdsConfig.departureAdSlot(afterRowAt: index, rowCount: visible.count) {
                    BusDepartureAdRow(slot: slot)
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

    private func pickerScope(for endpoint: Endpoint) -> ShellStopSearchSheet.Scope? {
        if endpoint == .from { return nil }
        guard let stopConnections else {
            return failedStopScope == serviceDay ? .unavailable : .loading
        }
        return .allowed(from.map { stopConnections.destinations(from: $0.stopCode) } ?? [])
    }

    private func canTravel(from: GOStation, to: GOStation) -> Bool {
        stopConnections?.destinations(from: from.stopCode).contains(NearbyBusPlanner.normalizedCode(to.stopCode)) == true
    }

    private func loadStopScope() async {
        let date = serviceDay
        if loadedStopScope?.date == date { return }
        failedStopScope = nil
        do {
            let connections = try await RouteStopsProvider.busConnections(route: nil, date: date)
            guard !Task.isCancelled, serviceDay == date else { return }
            loadedStopScope = (date, connections)
        } catch {
            guard !Task.isCancelled, serviceDay == date else { return }
            failedStopScope = date
        }
    }

    private func activate() {
        if !didRestore {
            didRestore = true
            from = ShellBusBoard.savedStop(settings.lastBusFromStopCode)
            to = ShellBusBoard.savedStop(settings.lastBusToStopCode)
        }
        guard isActive else { return }
        now = Date()
        if usesLocation, hasLocationAccess { location.requestLocationIfNeeded() }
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
        guard pickerScope(for: endpoint)?.allows(station.stopCode) != false else { return }
        switch endpoint {
        case .from:
            if let to, from?.stopCode != station.stopCode, !canTravel(from: station, to: to) {
                self.to = nil
            }
            from = station
            fromIsClosest = false
        case .to: to = station
        }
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
        let requests = mapLegs.compactMap { leg -> GOBusMapGeometry.Request? in
            guard leg.mode == .bus, let number = leg.tripNumber, let line = leg.lineCode,
                  let date = leg.departDate, let board = leg.boardStopCode, let alight = leg.alightStopCode else { return nil }
            return .init(id: leg.id, number: number, line: line, date: date, from: board, to: alight)
        }
        guard !requests.isEmpty else {
            if !busMapPaths.isEmpty { busMapPaths = [:] }
            updateMap()
            return
        }
        // Geometry is cached on the Store and survives tab switches, so keep the
        // existing paths drawn while we confirm them. Wiping to `[:]` here forced
        // the map to redraw empty and refill on every return to Buses — the
        // tab-switch flicker/lag. The schedule caches `mapPaths`, so this is cheap.
        updateMap()
        guard let paths = try? await GOBusGTFSSchedule.shared.mapPaths(for: requests),
              !Task.isCancelled else { return }
        // Only republish when the geometry actually changed (keyed by trip identity),
        // otherwise we trigger a redundant redraw on each switch.
        if Set(paths.keys) != Set(busMapPaths.keys) {
            busMapPaths = paths
        }
        updateMap()
    }

    private func updateMap() {
        guard isActive, let pair else { return }
        mapController.showSearchJourney(legs: mapLegs, from: pair.from, to: pair.to, busPaths: busMapPaths)
    }
}

/// Observes navigation and the map so `ShellBusesView` doesn't: a switch to another tab or a
/// sheet over it rebuilds Buses with the same values, so SwiftUI skips its body.
struct ShellBusesTab: View {
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var mapController: ShellMapController
    let store: ShellBusesView.Store
    let location: LocationManager
    let nearby: NearbyBusProvider

    var body: some View {
        let isActive = navigation.isPresentingBusesTab
        ShellBusesView(store: store, location: location, nearby: nearby,
                       navigation: navigation, mapController: mapController,
                       isActive: isActive, isUncovered: !isActive || (navigation.shellOverlays.isEmpty
                           && !navigation.isPresentingUnionBoard && !navigation.hasSecondaryPane))
    }
}

/// Saved state for one row, observed here so My Trips changes redraw the row, not the whole tab.
private struct BusRowSaveActions: ViewModifier {
    @ObservedObject private var tracker = TrainTrackingManager.shared
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    let showsMenu: Bool
    let onAdd: () -> Void

    func body(content: Content) -> some View {
        let isSaved = tracker.isSaved(trip: trip, from: from, to: to)
        let swipeable = content.shellSwipeAddToMyTrains(trip: trip, from: from, to: to, isSaved: isSaved, onAdd: onAdd)
        if showsMenu {
            swipeable.contextMenu {
                if !isSaved {
                    Button("Add to My Trips", systemImage: "plus", action: onAdd)
                }
            }
        } else {
            swipeable
        }
    }
}

/// An ad row once its slot has loaded, observed here so ad loads don't redraw the whole tab.
private struct BusDepartureAdRow: View {
    @ObservedObject private var ads = AdsManager.shared
    let slot: Int

    var body: some View {
        if ads.ad(for: .departures, slot: slot) != nil {
            ShellDepartureAdRow(slot: slot)
        }
    }
}

private struct KeptMapRelease: Equatable {
    let from: String?
    let to: String?
    let route: String?
}
