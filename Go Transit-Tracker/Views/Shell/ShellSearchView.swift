//
//  ShellSearchView.swift
//  Go Transit-Tracker
//
//  V2 search: from/to station menus (valid corridors only),
//  line filter menu, from/to station menus, route schedule, popular stations.
//

import SwiftUI
import Combine

struct ShellSearchView: View {
    @Environment(\.shellPanelCollapseAction) private var collapsePanel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.shellStatusColumnInset) private var statusColumnInset
    @Environment(\.shellUsesWideLayout) private var usesWideLayout
    @EnvironmentObject private var mapController: ShellMapController
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @StateObject private var routeViewModel = LaunchRoutesPreparation.shared.viewModel
    @StateObject private var location = LocationManager()

    @State private var fromStation: GOStation = .union
    @State private var toStation: GOStation = GOStation.station(forStopCode: "KI") ?? .union
    @State private var selectedLineCode: String?
    /// Favourite the rider last picked from the line menu. Cleared when they pick a
    /// line, so choosing Lakeshore East ticks the line, not a favourite on it.
    @State private var activeFavoriteID: String?
    /// The rider left UP Express through the line menu, so From/To are already right.
    @State private var leftUPExpressFromMenu = false
    @State private var isEditingFavorites = false
    @State private var hasManuallyChangedFromThisSession: Bool = false
    @AppStorage(ShellSpotlightTour.seenKey) private var hasSeenSpotlight = false
    @AppStorage(ShellSpotlightTour.favoritesSeenKey) private var hasSeenFavoritesSpotlight = false
    @State private var isShowingSpotlight = false
    @State private var spotlightSettingsPresented = false
    /// Mirrors `ShellSpotlightTargets.isReady` so the tour re-checks as soon as the
    /// date pill and first train row land on screen, instead of checking once.
    @State private var spotlightTargetsReady = false
    @ObservedObject private var introductions = ShellIntroductionState.shared
    @ObservedObject private var adsManager = AdsManager.shared

    private var sameStation: Bool { fromStation.stopCode == toStation.stopCode }

    private var usesFloatingLineFilter: Bool {
        statusColumnInset > 0 && !usesWideLayout
    }

    private var viewingToday: Bool {
        Calendar.current.isDateInToday(routeViewModel.selectedServiceDate)
    }

    private var serviceDateSelection: Binding<Date> {
        Binding(
            get: { routeViewModel.selectedServiceDate },
            set: {
                if !Calendar.current.isDate(routeViewModel.selectedServiceDate, inSameDayAs: $0) {
                    ShellHaptics.selection()
                }
                routeViewModel.setSelectedServiceDate($0)
            }
        )
    }

    private var showsUPExpress: Bool { navigation.isShowingUPExpressInRoutes }

    /// Only the visible board polls.
    private var refreshesGOBoard: Bool {
        settings.autoRefreshDepartures && viewingToday && !showsUPExpress
    }

    var body: some View {
        // A ZStack, so the lifecycle handlers below belong to Routes and not to
        // whichever board is showing.
        ZStack {
            if showsUPExpress {
                ShellUPExpressView(isActive: navigation.isPresentingSearchTab) { lineFilterMenu }
            } else {
                goBoard
            }
        }
        .navigationTitle("")
        .navigationBarHidden(true)
        .onAppear {
            // Routes is a train board. Search owns its bus / mixed mode locally.
            routeViewModel.configureInitialServiceMode(.trains)
            location.requestLocationIfNeeded()
            hydrateFromSettings()
            syncRouteViewModel()
            applyPendingRouteServiceDateIfNeeded()
            if refreshesGOBoard {
                routeViewModel.startAutoRefresh()
            }
        }
        .onDisappear {
            location.stopUpdating()
            routeViewModel.stopAutoRefresh()
        }
        .onChange(of: location.authorizationStatus) { previous, status in
            // First grant from the system prompt (no longer asked in onboarding).
            guard previous == .notDetermined,
                  status == .authorizedWhenInUse || status == .authorizedAlways else { return }
            settings.enableLocationBasedSuggestions()
        }
        .onChange(of: location.nearestStation) { _, nearest in
            guard let nearest,
                  autoSwitchFromStationEnabled,
                  !hasManuallyChangedFromThisSession,
                  nearest.stopCode != fromStation.stopCode else { return }
            applyFromStationPick(nearest)
        }
        .onChange(of: settings.allowAutoSwitchFromStation) { _, isEnabled in
            if isEnabled, autoSwitchFromStationEnabled {
                hasManuallyChangedFromThisSession = false
                location.requestLocationIfNeeded()
                if let nearest = location.nearestStation, nearest.stopCode != fromStation.stopCode {
                    applyFromStationPick(nearest)
                }
            }
        }
        .onScheduleResume { previous, current in
            location.requestLocationIfNeeded()
            if autoSwitchFromStationEnabled,
               !hasManuallyChangedFromThisSession,
               let nearest = location.nearestStation,
               nearest.stopCode != fromStation.stopCode {
                applyFromStationPick(nearest)
            }
            guard !showsUPExpress else { return }
            Task { await routeViewModel.refreshAfterResume(previouslyActiveAt: previous, now: current) }
        }
        .onChange(of: settings.autoRefreshDepartures) { _, isEnabled in
            if isEnabled, refreshesGOBoard {
                routeViewModel.startAutoRefresh()
            } else {
                routeViewModel.stopAutoRefresh()
            }
        }
        .onChange(of: navigation.isPresentingSearchTab) { _, presenting in
            if presenting {
                routeViewModel.configureInitialServiceMode(.trains)
                location.requestLocationIfNeeded()
                hydrateFromSettings()
                syncRouteViewModel()
                applyPendingRouteServiceDateIfNeeded()
                if refreshesGOBoard {
                    routeViewModel.startAutoRefresh()
                }
            }
        }
        .onChange(of: showsUPExpress) { _, showing in
            if showing {
                routeViewModel.stopAutoRefresh()
                AppAnalytics.logScreenView(.upExpress)
            } else {
                // A menu pick has already set From/To (and saves a tick later, so don't
                // re-read it here). Anything else, like a widget's route, is in settings.
                if !leftUPExpressFromMenu { hydrateFromSettings() }
                leftUPExpressFromMenu = false
                syncRouteViewModel()
                if refreshesGOBoard, navigation.isPresentingSearchTab {
                    routeViewModel.startAutoRefresh()
                }
            }
        }
        .onChange(of: navigation.shellOverlays.isEmpty) { _, noOverlays in
            // A stacked sheet (trip detail / wrapped) covers Routes — stop the board
            // poll so it doesn't fire a redundant NextService + glance round behind it.
            if noOverlays {
                if refreshesGOBoard, navigation.isPresentingSearchTab {
                    routeViewModel.startAutoRefresh()
                }
            } else {
                routeViewModel.stopAutoRefresh()
            }
        }
        .onChange(of: entitlementManager.isProActive) { _, _ in
            // Unlocking (or losing) Pro changes the free 2-trip cap — reload the
            // board immediately so the full schedule appears right after purchase.
            routeViewModel.restartLoadTrips(forceScheduleRefresh: true)
        }
        .onReceive(ShellSpotlightTargets.shared.$revision) { _ in
            guard needsSpotlight else { return }
            let ready = spotlightReadyNow
            if ready != spotlightTargetsReady { spotlightTargetsReady = ready }
        }
        .onReceive(navigation.settingsPresentation.$isPresented) { spotlightSettingsPresented = $0 }
        .task(id: spotlightTrigger) { await presentSpotlightIfReady() }
        .sheet(isPresented: $isEditingFavorites) {
            ShellFavoriteRoutesEditor()
                .environmentObject(settings)
                .presentationDetents([.medium, .large])
        }
        .fullScreenCover(isPresented: $isShowingSpotlight, onDismiss: {
            introductions.isPresentingTour = false
        }) {
            ShellSpotlightTourView(onlySteps: spotlightOnlySteps) { completed in
                if completed {
                    // The full tour now includes favourites, so both count as seen.
                    hasSeenSpotlight = true
                    hasSeenFavoritesSpotlight = true
                }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { isShowingSpotlight = false }
                introductions.isPresentingTour = false
            }
            .presentationBackground(.clear)
        }
        .onChange(of: navigation.isPresentingSearchTab && navigation.shellOverlays.isEmpty && !navigation.isPresentingUnionBoard) { _, clear in
            if !clear && isShowingSpotlight {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { isShowingSpotlight = false }
            }
        }
        .onChange(of: entitlementManager.presentedPaywallSource == nil) { _, noPaywall in
            guard !noPaywall, isShowingSpotlight else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { isShowingSpotlight = false }
            introductions.isPresentingTour = false
        }
    }

    private var goBoard: some View {
        List {
            if !sameStation {
                ShellHomeUpcomingTrainsSection(
                    routeViewModel: routeViewModel,
                    fromStation: fromStation,
                    toStation: toStation,
                    lineFilterCode: selectedLineCode,
                    onRowTap: { handleUpcomingRowTap($0, from: fromStation, to: toStation) },
                    onAddTrain: { addTrain($0, from: fromStation, to: toStation) }
                )
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .shellPinnedHeader {
            homePinnedChrome
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if usesFloatingLineFilter {
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    favoriteRouteButton
                    lineFilterMenu
                        .shellGlassCapsule()
                }
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 12)
            } else {
                Color.clear.frame(height: ShellTheme.chromeInset)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // The list's safe area already ends at the top of the tab bar.
            if !usesFloatingLineFilter {
                favoriteRouteButton
                    .padding(.trailing, ShellTheme.horizontalPadding)
                    .padding(.bottom, 12)
            }
        }
        .refreshable {
            ShellHaptics.lightImpact()
            await routeViewModel.reloadTrips(forceScheduleRefresh: true)
            ShellHaptics.refreshCompleted()
        }
        .background(ShellTheme.sheetBackground)
    }

    /// Changes whenever the board might newly be ready for the one-time tour.
    /// Full tour for new riders; just the favourites step for riders who saw the
    /// tour before favourites existed.
    private var spotlightOnlySteps: Set<ShellSpotlightStep>? {
        hasSeenSpotlight ? [.favoriteRoute] : nil
    }

    private var needsSpotlight: Bool {
        !hasSeenSpotlight || !hasSeenFavoritesSpotlight
    }

    private var spotlightReadyNow: Bool {
        if let only = spotlightOnlySteps {
            return ShellSpotlightTargets.shared.isReady(only: only)
        }
        return ShellSpotlightTargets.shared.isReady
    }

    private var spotlightTrigger: String {
        guard needsSpotlight, settings.hasCompletedOnboarding else { return "off" }
        return [
            routeViewModel.trips.isEmpty ? "empty" : "trips",
            routeViewModel.isLoading ? "loading" : "idle",
            navigation.isPresentingSearchTab ? "routes" : "away",
            navigation.shellOverlays.isEmpty && !navigation.isPresentingUnionBoard ? "clear" : "covered",
            entitlementManager.presentedPaywallSource == nil ? "free" : "paywall",
            navigation.isShowingWhatsNew ? "whatsnew" : "nowhatsnew",
            introductions.blocksSystemPrompts ? "introduction" : "clearintro",
            spotlightSettingsPresented ? "settings" : "nosettings",
            scenePhase == .active ? "active" : "inactive",
            adsManager.isTrackingPromptPending ? "att" : "noatt",
            spotlightTargetsReady ? "ready" : "notready"
        ].joined(separator: "|")
    }

    private func presentSpotlightIfReady() async {
        guard needsSpotlight, settings.hasCompletedOnboarding, !showsUPExpress,
              !routeViewModel.trips.isEmpty, !routeViewModel.isLoading,
              navigation.isPresentingSearchTab, navigation.shellOverlays.isEmpty, !navigation.isPresentingUnionBoard,
              entitlementManager.presentedPaywallSource == nil, !navigation.isShowingWhatsNew,
              !introductions.blocksSystemPrompts,
              scenePhase == .active,
              !adsManager.isTrackingPromptPending, spotlightTargetsReady else { return }
        // Targets are already on screen; a short beat lets the sheet finish settling.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled, !isShowingSpotlight, spotlightReadyNow,
              navigation.isPresentingSearchTab, navigation.shellOverlays.isEmpty, !navigation.isPresentingUnionBoard,
              !navigation.isPresentingSettings, !navigation.isShowingWhatsNew,
              !introductions.blocksSystemPrompts, scenePhase == .active,
              entitlementManager.presentedPaywallSource == nil, !adsManager.isTrackingPromptPending else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        introductions.isPresentingTour = true
        withTransaction(transaction) { isShowingSpotlight = true }
    }

    private var homePinnedChrome: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                serviceDateMenu
                if let collapsePanel {
                    ShellPanelCollapseButton(action: collapsePanel)
                }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .shellTabHeaderTopPadding()
            .padding(.bottom, 4)

            HStack(alignment: .center, spacing: 12) {
                Text("Routes")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                if !usesFloatingLineFilter {
                    lineFilterMenu
                        .shellClearsStatusColumn()
                }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.bottom, 6)

            ShellHomeRouteSelectors(
                fromStation: fromStation,
                toStation: toStation,
                lineScopeCode: selectedLineCode,
                userLocation: location.userLocation,
                preferNearby: settings.preferNearbyStations,
                showsDistances: settings.preferNearbyStations && !AppAnalytics.hasConsent,
                onPickFrom: { picked in
                    hasManuallyChangedFromThisSession = true
                    applyFromStationPick(picked)
                },
                onPickTo: { picked in
                    toStation = picked
                    settings.recordShellHomeRouteChoice()
                    syncRouteViewModel()
                },
                onSwap: {
                    hasManuallyChangedFromThisSession = true
                    swapRoute()
                }
            )
            .equatable()
        }
        .background {
            ShellSheetChromeFadeBackground()
                .ignoresSafeArea(edges: .top)
        }
    }

    private var lineFilterMenu: some View {
        ShellHomeLineFilterMenu(
            selectedLineCode: selectedLineCode,
            favoriteRoutes: ShellFavoriteRouteItem.items(from: settings.favoriteRouteKeys),
            currentRouteID: activeFavoriteID == "\(fromStation.stopCode)|\(toStation.stopCode)" ? activeFavoriteID : nil,
            onSelectFavorite: selectFavoriteRoute,
            onEditFavorites: { isEditingFavorites = true },
            onUnlockFavorites: favoritesUnlockAction,
            isUPExpressSelected: showsUPExpress,
            onSelectUPExpress: selectUPExpress,
            onSelectAll: clearLineFilter,
            onSelectLine: selectLineFilter
        )
        .equatable()
    }

    private var hasFavoriteRoutesAccess: Bool {
        entitlementManager.hasAccess(to: .favoriteRoutes)
    }

    /// Non-nil only for free riders: the line menu then locks its favourites.
    private var favoritesUnlockAction: (() -> Void)? {
        guard !hasFavoriteRoutesAccess else { return nil }
        let manager = entitlementManager
        return { manager.presentPaywall(source: .favoriteRoutes, bypassSessionLimit: true) }
    }

    private func presentFavoritesPaywall() {
        entitlementManager.presentPaywall(source: .favoriteRoutes, bypassSessionLimit: true)
    }

    private var isCurrentRouteFavorite: Bool {
        settings.isFavoriteRoute(from: fromStation.stopCode, to: toStation.stopCode)
    }

    /// Floating star, bottom right: saves the current from/to pair for quick
    /// access from the line menu's Favourite Routes section.
    @ViewBuilder
    private var favoriteRouteButton: some View {
        if !sameStation {
            let isFavorite = isCurrentRouteFavorite
            Button(action: toggleFavoriteRoute) {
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
                if !hasFavoriteRoutesAccess {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .offset(x: -9, y: -9)
                        .accessibilityHidden(true)
                }
            }
            .shellSpotlightTarget(.favoriteRoute)
            .accessibilityLabel(isFavorite ? "Remove from favourite routes" : "Add to favourite routes")
            .accessibilityHint(hasFavoriteRoutesAccess ? "" : "Requires GO transit watch Pro")
            .accessibilityValue("\(fromStation.displayName) to \(toStation.displayName)")
        }
    }

    private var serviceDateMenu: some View {
        ShellCompactServiceDatePicker(
            selection: serviceDateSelection,
            isLocked: !entitlementManager.hasAccess(to: .datePicker),
            onLocked: { entitlementManager.presentPaywall(source: .datePicker, bypassSessionLimit: true) }
        ) {
            ShellServiceDateChevronLabel(date: routeViewModel.selectedServiceDate)
                .shellSpotlightTarget(.serviceDate)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var canSwap: Bool {
        let swappedFrom = toStation
        let swappedTo = fromStation
        return GORouteLineAlignment.isPlannable(from: swappedFrom, to: swappedTo)
    }

    /// Location-based auto-select is a Pro feature; free riders keep their manual pick.
    private var autoSwitchFromStationEnabled: Bool {
        settings.allowAutoSwitchFromStation && entitlementManager.hasAccess(to: .autoStation)
    }

    // MARK: - Actions

    private func hydrateFromSettings() {
        let savedRoute = ShellRouteSearch.savedTrainRoute(
            fromCode: settings.lastFromStopCode,
            toCode: settings.lastToStopCode,
            recentKeys: settings.recentRouteKeys
        )
        let savedFrom = savedRoute?.0
        let savedTo = savedRoute?.1

        if autoSwitchFromStationEnabled,
           !hasManuallyChangedFromThisSession,
           let nearest = location.nearestStation {
            fromStation = nearest
            if let savedTo, nearest.stopCode == savedTo.stopCode, let savedFrom {
                // Return commute: user arrived at previous destination (e.g. Union),
                // so the destination defaults back to their origin (e.g. Brampton).
                toStation = savedFrom
            } else if let savedTo {
                toStation = ShellRouteSearch.alignedDestination(
                    from: fromStation,
                    currentTo: savedTo,
                    lineScopeCode: selectedLineCode,
                    preferredFallback: savedFrom
                )
            }
        } else {
            if let from = savedFrom {
                fromStation = from
            }
            if let to = savedTo {
                toStation = ShellRouteSearch.alignedDestination(
                    from: fromStation,
                    currentTo: to,
                    lineScopeCode: selectedLineCode,
                    preferredFallback: savedFrom
                )
            }
        }
    }

    private func toggleFavoriteRoute() {
        guard hasFavoriteRoutesAccess else { return presentFavoritesPaywall() }
        let saved = settings.toggleFavoriteRoute(from: fromStation.stopCode, to: toStation.stopCode)
        if saved { ShellHaptics.lightImpact() } else { ShellHaptics.selection() }
        AppAnalytics.logEvent(.favoriteRouteToggled(saved: saved))
        UIAccessibility.post(
            notification: .announcement,
            argument: saved ? "Added to favourite routes" : "Removed from favourite routes"
        )
    }

    private func selectFavoriteRoute(_ route: ShellFavoriteRouteItem) {
        guard hasFavoriteRoutesAccess else { return presentFavoritesPaywall() }
        ShellHaptics.selection()
        leaveUPExpress()
        hasManuallyChangedFromThisSession = true
        fromStation = route.from
        toStation = route.to
        // Keep a line scope only when the saved route still runs on it.
        if let selectedLineCode,
           !(route.from.lines.contains(selectedLineCode) && route.to.lines.contains(selectedLineCode)) {
            self.selectedLineCode = nil
        }
        activeFavoriteID = route.id
        settings.recordShellHomeRouteChoice()
        AppAnalytics.logEvent(.favoriteRouteOpened)
        syncRouteViewModel()
    }

    private func selectUPExpress() {
        guard !showsUPExpress else { return }
        ShellHaptics.selection()
        navigation.isShowingUPExpressInRoutes = true
    }

    private func leaveUPExpress() {
        guard showsUPExpress else { return }
        leftUPExpressFromMenu = true
        navigation.isShowingUPExpressInRoutes = false
    }

    private func clearLineFilter() {
        leaveUPExpress()
        AppAnalytics.logEvent(.lineFilterChanged(screen: .routes, line: nil))
        activeFavoriteID = nil
        selectedLineCode = nil
    }

    private func selectLineFilter(_ line: GOLine) {
        leaveUPExpress()
        AppAnalytics.logEvent(.lineFilterChanged(screen: .routes, line: line.code))
        hasManuallyChangedFromThisSession = true
        activeFavoriteID = nil
        selectedLineCode = line.code
        let pair = ShellRouteSearch.routeAfterApplyingLineScope(
            lineCode: line.code,
            from: fromStation,
            to: toStation
        )
        fromStation = pair.from
        toStation = pair.to
        syncRouteViewModel()
    }

    private func applyFromStationPick(_ picked: GOStation) {
        ShellHaptics.selection()
        let previousFrom = fromStation
        let previousTo = toStation

        fromStation = picked

        if picked.stopCode == previousTo.stopCode {
            // Return commute: user picked or auto-switched to where they just went (e.g. Union),
            // so destination flips back to their departure origin (e.g. Brampton).
            toStation = previousFrom
        } else {
            toStation = ShellRouteSearch.alignedDestination(
                from: picked,
                currentTo: previousTo,
                lineScopeCode: selectedLineCode,
                preferredFallback: previousFrom
            )
        }

        selectedLineCode = ShellRouteSearch.inferredLineScopeAfterPickingFrom(
            station: fromStation,
            currentTo: toStation,
            currentLineScope: selectedLineCode
        )
        settings.recordShellHomeRouteChoice()
        syncRouteViewModel()
    }

    private func swapRoute() {
        guard canSwap else { return }
        ShellHaptics.swap()
        let newFrom = toStation
        let newTo = fromStation
        fromStation = newFrom
        toStation = newTo
        settings.recordShellHomeRouteChoice()
        syncRouteViewModel()
    }

    private func syncRouteViewModel() {
        guard !showsUPExpress else { return }
        if !LaunchRoutesPreparation.shared.consumePreparedRoute(from: fromStation, to: toStation) {
            routeViewModel.selectRoute(from: fromStation, to: toStation)
        }
        guard navigation.isPresentingSearchTab else { return }
        let lineCode = selectedLineCode ?? fromStation.lines.first(where: { toStation.lines.contains($0) })
        mapController.showCorridor(from: fromStation, to: toStation, lineCode: lineCode,
                                   stations: lineCode.map { GOStation.stationsAlongLine($0) } ?? [])
    }

    /// Consumes the Add Route flow's one-shot date override, if the rider picked
    /// something other than today in that flow's date chip.
    private func applyPendingRouteServiceDateIfNeeded() {
        guard let pending = settings.pendingRouteServiceDate else { return }
        settings.pendingRouteServiceDate = nil
        routeViewModel.setSelectedServiceDate(pending)
    }

    private func openTripDetail(_ trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        let payload = TripPayloadFactory.makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager, tripID: trip.id)
        )
        if let legs = trip.journeyLegs, !legs.isEmpty {
            BusJourneyLegStore.shared.store(legs, forID: payload.id)
        }
        let selection = TripDetailSelection(id: trip.id, trip: trip, from: from, to: to)
        navigation.presentTripDetail(selection, source: .routes)
    }

    private func addTrain(_ trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        ShellScheduleRowActions.addFromSwipe(
            trip: trip,
            from: from,
            to: to,
            navigation: navigation,
            entitlementManager: entitlementManager,
            settings: settings
        )
    }

    private func handleUpcomingRowTap(_ trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        ShellScheduleRowActions.handleRowTap(
            trip: trip,
            from: from,
            to: to,
            navigation: navigation,
            entitlementManager: entitlementManager,
            settings: settings,
            source: .routes
        )
    }

}

// MARK: - Route selectors (isolated from live clock / trip polls)

/// From/To station menus stay stable while the parent re-renders every second for countdowns.
private struct ShellHomeRouteSelectors: View, Equatable {
    let fromStation: GOStation
    let toStation: GOStation
    let lineScopeCode: String?
    var userLocation: CLLocation? = nil
    var preferNearby: Bool = false
    /// Distances to several stations pinpoint the rider, and native menu rows can't be masked
    /// in session replays, so they only show when analytics is off. Nearest-first order stays.
    var showsDistances = false
    let onPickFrom: (GOStation) -> Void
    let onPickTo: (GOStation) -> Void
    let onSwap: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.fromStation.stopCode == rhs.fromStation.stopCode
            && lhs.toStation.stopCode == rhs.toStation.stopCode
            && lhs.lineScopeCode == rhs.lineScopeCode
            && lhs.preferNearby == rhs.preferNearby
            && lhs.showsDistances == rhs.showsDistances
            && lhs.canSwap == rhs.canSwap
    }

    private var canSwap: Bool {
        let swappedFrom = toStation
        let swappedTo = fromStation
        return GORouteLineAlignment.isPlannable(from: swappedFrom, to: swappedTo)
    }

    var body: some View {
        ShellFromToSelectorRow(
            fromLabel: String(localized: "From"),
            fromFieldTitle: fromStation.contextMenuName,
            fromSelectedID: fromStation.stopCode,
            fromOptions: ShellRouteSearch.sortedFromStations(
                lineScopeCode: lineScopeCode,
                userLocation: userLocation,
                preferNearby: preferNearby
            ).map { station in
                let title: String
                if showsDistances, let userLocation, let dist = station.distanceString(from: userLocation) {
                    title = "\(station.contextMenuName) (\(dist))"
                } else {
                    title = station.contextMenuName
                }
                return ShellRouteStationMenuOption(id: station.stopCode, menuTitle: title, fieldTitle: station.contextMenuName)
            },
            onPickFrom: { option in
                guard let station = GOStation.station(forStopCode: option.id) else { return }
                onPickFrom(station)
            },
            toLabel: String(localized: "To"),
            toFieldTitle: toStation.contextMenuName,
            toSelectedID: toStation.stopCode,
            toOptions: ShellRouteSearch.validDestinations(
                from: fromStation,
                lineScopeCode: lineScopeCode,
                userLocation: userLocation,
                preferNearby: preferNearby
            ).map { station in
                let title: String
                if showsDistances, let userLocation, let dist = station.distanceString(from: userLocation) {
                    title = "\(station.contextMenuName) (\(dist))"
                } else {
                    title = station.contextMenuName
                }
                return ShellRouteStationMenuOption(id: station.stopCode, menuTitle: title, fieldTitle: station.contextMenuName)
            },
            onPickTo: { option in
                guard let station = GOStation.station(forStopCode: option.id) else { return }
                ShellHaptics.selection()
                onPickTo(station)
            },
            canSwap: canSwap,
            onSwap: onSwap
        )
    }
}

// MARK: - Upcoming trains (owns the 1s live clock)

private struct ShellHomeUpcomingTrainsSection: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject var routeViewModel: GoViewModel
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @ObservedObject private var ads = AdsManager.shared

    let fromStation: GOStation
    let toStation: GOStation
    var lineFilterCode: String?
    let onRowTap: (GoViewModel.GoTrip) -> Void
    let onAddTrain: (GoViewModel.GoTrip) -> Void

    private static let initialPageSize = 6
    private static let pageStepSize = 6

    @State private var now = Date()
    @State private var displayedTripCount: Int = 6

    private var sectionHeaderTitle: String {
        String(localized: "UPCOMING TRAINS")
    }

    private var viewingToday: Bool {
        Calendar.current.isDateInToday(routeViewModel.selectedServiceDate)
    }

    private var displayedTrips: [GoViewModel.GoTrip] {
        routeViewModel.trips.filter { trip in
            guard trip.mode == .train, !trip.isMixedMode else { return false }
            if viewingToday {
                guard GoTripList.isActiveTrip(trip, now: now) else { return false }
                return trip.departDate > now && Calendar.current.isDate(trip.departDate, inSameDayAs: routeViewModel.selectedServiceDate)
            }
            return Calendar.current.isDate(trip.departDate, inSameDayAs: routeViewModel.selectedServiceDate)
        }
        .filter { trip in
            guard let lineFilterCode else { return true }
            let code = trip.lineCode?.uppercased()
            let filter = lineFilterCode.uppercased()
            if filter == "KI" { return code == "KI" || code == "GT" }
            return code == filter
        }
        .sorted { $0.departDate < $1.departDate }
    }

    /// Non-Pro riders past their grace window see only the next few departures.
    private var freePreviewLimit: Int? {
        entitlementManager.freeTripLimit
    }

    private var visibleTrips: [GoViewModel.GoTrip] {
        let base = Array(displayedTrips.prefix(displayedTripCount))
        if let limit = freePreviewLimit {
            return Array(base.prefix(limit))
        }
        return base
    }

    /// Keep the schedule upgrade visible even on a short one-departure board.
    /// Empty boards use the header upgrade button without suggesting hidden trains.
    private var showsProTeaser: Bool {
        freePreviewLimit != nil && !displayedTrips.isEmpty
    }

    /// Weekday name for the next-service CTA, e.g. "Monday". Falls back to
    /// "tomorrow" when the next service day is literally the following day.
    private func nextServiceDayLabel(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInTomorrow(date) { return String(localized: "tomorrow's") }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        formatter.locale = .autoupdatingCurrent
        return formatter.string(from: date)
    }

    /// Splits a two-sentence `serviceDateNotice` into lead + follow-up lines.
    private func serviceDateNoticeParts(_ notice: String) -> (lead: String, followUp: String?) {
        guard let split = notice.range(of: ". ") else {
            return (notice, nil)
        }
        let lead = String(notice[..<split.upperBound]).trimmingCharacters(in: .whitespaces)
        let followUp = String(notice[split.upperBound...]).trimmingCharacters(in: .whitespaces)
        return (lead, followUp.isEmpty ? nil : followUp)
    }

    var body: some View {
        Section {
            routeResultsRows
        } header: {
            HStack(alignment: .center, spacing: 8) {
                Text(sectionHeaderTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(ShellTheme.sectionLabelTracking)
                    .foregroundStyle(ShellTheme.tertiaryText)
                Spacer(minLength: 8)
                if routeViewModel.isLoading, !routeViewModel.trips.isEmpty {
                    HStack(spacing: 5) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Loading full schedule…")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ShellTheme.tertiaryText)
                    .accessibilityElement(children: .combine)
                } else if routeViewModel.offlineScheduleUpdatedAt == nil, let updated = routeViewModel.lastUpdated {
                    ShellRelativeUpdatedLabel(updated: updated)
                }
            }
            .textCase(nil)
            .padding(.leading, 4)
            .padding(.top, 0)
            .padding(.bottom, 2)
        }
        .onAppear { now = Date() }
        .onScheduleResume { _, current in now = current }
        // Row countdowns tick on their own (`ShellDepartureMinuteSchedule`); this
        // list clock only drops departed trains and checks the service-day
        // rollover, so it no longer rebuilds every row each second.
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { tick in
            let previous = now
            now = tick
            if routeViewModel.needsServiceDayRollover(now: tick) {
                Task { await routeViewModel.refreshAfterResume(previouslyActiveAt: previous, now: tick) }
            }
        }
        .onChange(of: "\(fromStation.stopCode)|\(toStation.stopCode)|\(routeViewModel.selectedServiceDate.timeIntervalSince1970)") { _, _ in
            displayedTripCount = Self.initialPageSize
        }
        .onChange(of: displayedTrips.count) { oldCount, newCount in
            if oldCount == 0 && newCount > 0 {
                displayedTripCount = max(Self.initialPageSize, min(displayedTripCount, newCount))
            } else if newCount > displayedTripCount && displayedTripCount < Self.initialPageSize {
                displayedTripCount = min(Self.initialPageSize, newCount)
            }
        }
    }

    private func handleRowAppear(for trip: GoViewModel.GoTrip) {
        LaunchMetrics.markDeparturesVisible()
        guard freePreviewLimit == nil else { return }
        guard let index = visibleTrips.firstIndex(where: { $0.id == trip.id }) else { return }
        let thresholdIndex = max(0, visibleTrips.count - 2)
        guard index >= thresholdIndex else { return }

        if displayedTripCount < displayedTrips.count {
            let nextCount = min(displayedTrips.count, displayedTripCount + Self.pageStepSize)
            withAnimation(ShellAddRouteModel.chainAnimation) {
                displayedTripCount = nextCount
            }
        } else if routeViewModel.hasMoreScheduledTrips {
            routeViewModel.loadMoreTripsIfNeeded()
        }
    }

    @ViewBuilder
    private var nextServiceDayButton: some View {
        if let nextTrip = routeViewModel.nextAvailableTrip {
            Button {
                routeViewModel.showNextServiceDay()
            } label: {
                Text("Show \(nextServiceDayLabel(for: nextTrip.departDate)) trains")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .modifier(ShellRoutesNextServiceDayButtonChrome())
            }
            .buttonStyle(.plain)
        }
    }

    /// Train icon, a short headline, the next departure, and the two choices.
    private func serviceDateNoticeRow(_ notice: String) -> some View {
        let parts = serviceDateNoticeParts(notice)
        // End of today's direct trains gets a short headline; other notices keep their own.
        let endsToday = routeViewModel.nextAvailableTrip != nil && routeViewModel.serviceMode == .trains
        let headline = endsToday
            ? String(localized: "No more direct trains today", comment: "Routes empty-state headline when today's direct trains have ended. The next departure follows below.")
            : parts.lead
        return VStack(spacing: 0) {
            // Kubai Icons "train" (two-tone, MIT), tinted with the app green.
            Image("KubaiTrain")
                .resizable()
                .scaledToFit()
                .frame(width: 52, height: 52)
                .foregroundStyle(ShellTheme.accent)
                .accessibilityHidden(true)
                .padding(.bottom, 18)
            Text(headline)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
            if let followUp = parts.followUp {
                Text(followUp)
                    .font(.system(size: 15))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 6) {
                nextServiceDayButton
                showTransfersButton
            }
            .padding(.top, 26)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 56)
        .padding(.bottom, 24)
    }

    /// Today's direct trains have ended and transfers weren't planned yet.
    @ViewBuilder
    private var showTransfersButton: some View {
        if routeViewModel.skippedTransfers, routeViewModel.error == nil {
            Button {
                ShellHaptics.selection()
                routeViewModel.showTransfersInstead()
            } label: {
                Text("Show trips with transfers", comment: "Routes button when no direct trains are left today: plans today's trips that change trains or buses.")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.accent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var routeResultsRows: some View {
        if routeViewModel.isLoading && routeViewModel.trips.isEmpty {
            ForEach(0..<4, id: \.self) { _ in
                ShellScheduleSkeletonRow()
                    .shellScheduleListRowChrome()
                    .listRowSeparator(.hidden)
            }
        } else if let notice = routeViewModel.serviceDateNotice, displayedTrips.isEmpty {
            serviceDateNoticeRow(notice)
                .shellScheduleListRowChrome()
                .listRowSeparator(.hidden)
        } else if displayedTrips.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(routeViewModel.error == nil ? String(localized: "No upcoming trains on this corridor.") : String(localized: "Schedule unavailable"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text(routeViewModel.error ?? String(localized: "Try another destination or check again later."))
                    .font(.system(size: 13))
                    .foregroundStyle(ShellTheme.secondaryText)
                showTransfersButton
                    .padding(.leading, -16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 12)
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
        } else {
            let rows = visibleTrips
            let nextFreeID = ProFeatureGate.freeNextTripID(in: rows, now: now)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, trip in
                ShellTripScheduleRow(
                    trip: trip,
                    from: fromStation,
                    to: toStation,
                    fareDual: routeViewModel.routeFareDual,
                    now: now,
                    unlocksPlatform: trip.id == nextFreeID,
                    onTap: { onRowTap(trip) }
                )
                .environment(\.shellSpotlightPlatformChip, index == 0)
                .shellSpotlightTarget(.saveTrip, isActive: index == 0)
                .onAppear { handleRowAppear(for: trip) }
                .shellSwipeAddToMyTrains(trip: trip, from: fromStation, to: toStation, isSaved: tracker.isSaved(trip: trip, from: fromStation, to: toStation)) {
                    onAddTrain(trip)
                }
                .shellScheduleListRowChrome()

                if let adSlot = ads.departureAdSlot(afterRowAt: index, rowCount: rows.count) {
                    ShellDepartureAdRow(slot: adSlot)
                }
            }

            // The first trains can arrive before the full day's schedule, or more batches
            // may be streaming in on scroll; placeholder rows show more is coming.
            if (routeViewModel.isLoading || routeViewModel.isLoadingMore), freePreviewLimit == nil {
                ForEach(0..<2, id: \.self) { _ in
                    ShellScheduleSkeletonRow()
                        .shellScheduleListRowChrome()
                        .listRowSeparator(.hidden)
                }
            }
        }

        if showsProTeaser, !routeViewModel.isLoading {
            ShellProPreviewTeaser {
                entitlementManager.presentPaywall(source: .fullSchedule, bypassSessionLimit: true)
            }
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
        }
    }
}

/// Green next-service CTA — dark label on lime/glass so it stays readable on light Routes.
struct ShellRoutesNextServiceDayButtonChrome: ViewModifier {
    /// Status green, and the app's lime in dark mode.
    private static let tint = Color(uiColor: UIColor { traits in
        UIColor(traits.userInterfaceStyle == .dark ? ShellTheme.accent : ShellTheme.onTime).resolvedColor(with: traits)
    })

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .foregroundStyle(Color.contrastTextOnLime)
                .shellGreenGlassCapsule(tint: Self.tint)
        } else {
            content
                .foregroundStyle(Color.contrastTextOnLime)
                .background(Color.lime, in: Capsule())
        }
        #else
        content
            .foregroundStyle(Color.contrastTextOnLime)
            .background(Color.lime, in: Capsule())
        #endif
    }
}

extension Notification.Name {
    static let shellOpenUPExpress = Notification.Name("shellOpenUPExpress")
}
