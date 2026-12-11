//
//  UnionV2View.swift
//  Go Transit-Tracker
//
//  V2 Union board that matches the My Trips shell style: a fixed
//  header, white background, and rows. Riders switch Trains and Buses.
//  Trains keep the service-date picker. Buses are the live Union Station
//  Bus Terminal board. Reuses `UnionViewModel`; tapping a train row opens
//  the shared trip-detail sheet (same as My Trips).
//

import SwiftUI
import Combine

struct UnionV2View: View {
    /// Full-height sheet on iPhone Duo's closed display: the header is level with the
    /// status column, so its controls float bottom-trailing instead (as Routes' filter does).
    @State private var headerBesideStatusColumn = false
    /// Side panel (iPad, open iPhone Duo) only: hides the panel, from a button beside the header controls.
    @Environment(\.shellPanelCollapseAction) private var collapsePanel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var mapController: ShellMapController
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @ObservedObject private var ads = AdsManager.shared
    @Environment(\.shellBottomInset) private var bottomInset
    @StateObject private var viewModel = UnionViewModel()

    @State private var now = Date()
    /// Selected GO line code to filter the train board by; nil = all lines.
    @State private var lineFilter: String?
    /// Selected bus route number; nil = all routes. Independent of `lineFilter`.
    @State private var busRouteFilter: String?
    @State private var busRouteMenuOpen = false

    /// Rows to render for the current direction / day, after the line filter.
    private var boardTrips: [GoViewModel.GoTrip] {
        let base: [GoViewModel.GoTrip]
        if viewModel.isLiveDeparturesPath && !viewModel.isPreviewingNextService {
            // Today's live board — hide trains that already left (grace rows stay in VM for polling).
            base = viewModel.trips.filter { viewModel.shouldShowOnLiveDeparturesBoard($0, now: now) }
        } else {
            base = viewModel.trips.filter { trip in
                !viewModel.isLiveDeparturesPath || trip.departDate > now
            }
        }
        guard let lineFilter else { return base }
        return base.filter { $0.lineCode == lineFilter }
    }

    private var serviceDateSelection: Binding<Date> {
        Binding(
            get: { viewModel.selectedServiceDate },
            set: {
                if !Calendar.current.isDate(viewModel.selectedServiceDate, inSameDayAs: $0) {
                    ShellHaptics.selection()
                }
                viewModel.updateServiceDate($0)
            }
        )
    }

    private var visibleBuses: [UnionBusDeparture] {
        viewModel.busDepartures.filter { BusRouteFilterMenu.matches($0.lineCode, filter: busRouteFilter) }
    }

    var body: some View {
        content
            .background(ShellTheme.sheetBackground)
            .shellPinnedHeader { unionHeader }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                    if headerBesideStatusColumn {
                    ShellFloatingHeaderControls {
                        boardFilterMenu.shellGlassCapsule()
                        if viewModel.boardMode == .trains { dateButton }
                    }
                }
            }
            .onAppear {
                now = Date()
                if viewModel.boardMode == .buses {
                    if settings.autoRefreshDepartures { viewModel.startBusRefresh() }
                } else {
                    viewModel.prepareInitialLoad()
                    if settings.autoRefreshDepartures { viewModel.startLiveRefresh() }
                }
            }
            .task {
                // Allow the tab selection and skeleton to render before the
                // Union live-board requests begin.
                await Task.yield()
                if viewModel.boardMode == .buses {
                    if viewModel.busDepartures.isEmpty { await viewModel.loadBusBoard() }
                } else {
                    await viewModel.loadBoard()
                }
            }
            .onChange(of: lineFilter) { _, _ in
                ShellHaptics.selection()
            }
            .onChange(of: busRouteFilter) { _, _ in
                ShellHaptics.selection()
                syncMapBuses()
            }
            // On Buses, the map shows every live GO bus (or the filtered route).
            .onChange(of: viewModel.boardMode, initial: true) { _, _ in syncMapBuses() }
            .onAppear { syncMapBuses() }
            .onChange(of: entitlementManager.isProActive) { _, isPro in
                if isPro {
                    Task {
                        if viewModel.boardMode == .buses {
                            await viewModel.loadBusBoard(forceRefresh: true)
                        } else {
                            await viewModel.loadBoard()
                        }
                    }
                }
            }
            .onDisappear {
                viewModel.stopLiveRefresh()
                mapController.showsAllBuses = false
            }
            .onScheduleResume { previous, current in
                now = current
                Task { await viewModel.refreshAfterResume(previouslyActiveAt: previous, now: current) }
            }
            .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
                now = value
            }
    }

    private func syncMapBuses() {
        let showsBuses = viewModel.boardMode == .buses
        if mapController.showsAllBuses != showsBuses { mapController.showsAllBuses = showsBuses }
        if mapController.allBusesFilter != busRouteFilter { mapController.allBusesFilter = busRouteFilter }
    }

    // MARK: - Header

    private var unionHeader: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                unionTitle
                    .layoutPriority(1)
                Spacer(minLength: 8)
                if !headerBesideStatusColumn { headerControls }
                if let collapsePanel { ShellPanelCollapseButton(action: collapsePanel) }
            }
            .shellReportsBesideStatusColumn($headerBesideStatusColumn)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .shellTabHeaderTopPadding()

            HStack {
                modeSwitch
            }
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.top, 2)
                .padding(.bottom, ShellTheme.sheetHeaderBottomPadding)
        }
        .background {
            ShellSheetChromeFadeBackground()
                .ignoresSafeArea(edges: .top)
        }
    }

    private var unionTitle: some View {
        Text("Union")
            .font(.system(size: 32, weight: .bold))
            .foregroundStyle(ShellTheme.primaryText)
            .fixedSize()
    }

    private var headerControls: some View {
        HStack(spacing: 12) {
            boardFilterMenu
            if viewModel.boardMode == .trains { dateButton }
        }
    }

    @ViewBuilder
    private var boardFilterMenu: some View {
        if viewModel.boardMode == .buses {
            busRouteMenu
        } else {
            lineFilterMenu
        }
    }

    private var dateButton: some View {
        ShellCompactServiceDatePicker(
            selection: serviceDateSelection,
            isLocked: !entitlementManager.hasAccess(to: .datePicker),
            onLocked: { entitlementManager.presentPaywall(source: .datePicker, bypassSessionLimit: true) }
        ) {
            ShellHeaderCircleButton(
                systemName: "calendar",
                isActive: !viewModel.isViewingToday
            )
        }
        .fixedSize()
    }

    /// Same line selector and native menu as the Routes sheet.
    private var lineFilterMenu: some View {
        ShellHomeLineFilterMenu(
            selectedLineCode: lineFilter,
            allowsCompactLabel: true,
            onSelectAll: {
                lineFilter = nil
                AppAnalytics.logEvent(.lineFilterChanged(screen: .union, line: nil))
            },
            onSelectLine: {
                lineFilter = $0.code
                AppAnalytics.logEvent(.lineFilterChanged(screen: .union, line: $0.code))
            }
        )
        .equatable()
    }

    /// Subtitle switch under "Union" — Trains vs Buses. Opens on Trains.
    private var modeSwitch: some View {
        HStack(spacing: 4) {
            ForEach(UnionViewModel.BoardMode.allCases) { mode in
                let selected = viewModel.boardMode == mode
                Button {
                    guard viewModel.boardMode != mode else { return }
                    ShellHaptics.selection()
                    Task { await viewModel.updateBoardMode(mode) }
                } label: {
                    Text(mode.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(selected ? ShellTheme.primaryText : ShellTheme.secondaryText)
                        .frame(height: 34)
                        .padding(.horizontal, 14)
                        .background {
                            if selected {
                                Capsule().fill(.ultraThinMaterial)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            Spacer(minLength: 8)
            if let updated = viewModel.lastUpdated {
                ShellRelativeUpdatedLabel(updated: updated)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Trains or buses", comment: "Accessibility label for the Union tab switch between train and bus departures."))
    }

    /// Route numbers on the loaded bus board, plus all routes. Same slot as All lines.
    /// A popover, not a system menu: the system menu keeps only the GO logo and drops the route number.
    private var busRouteMenu: some View {
        let choices = UnionViewModel.busRouteChoices(from: viewModel.busDepartures)
        let label = busRouteFilter ?? String(localized: "All routes", comment: "Union bus board filter: every route on the terminal board.")
        let value = busRouteFilter == nil ? label : routeMenuName(busRouteFilter ?? "")
        return Button {
            busRouteMenuOpen = true
        } label: {
            HStack(spacing: 8) {
                if let busRouteFilter {
                    // Same content height as the train line chip (15pt text), so Union does not jump.
                    JourneyBusRouteBadge(number: busRouteFilter, size: 18, showsLogo: false)
                }
                Text(value)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1) }
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Bus route", comment: "Accessibility label for the Union bus route filter."))
        .accessibilityValue(value)
        .popover(isPresented: $busRouteMenuOpen, arrowEdge: .top) {
            busRouteMenuList(choices: choices)
                .presentationCompactAdaptation(.popover)
        }
    }

    private func busRouteMenuList(choices: [String]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                busRouteMenuRow(
                    code: nil,
                    name: String(localized: "All routes", comment: "Union bus board filter: every route on the terminal board.")
                )
                ForEach(choices, id: \.self) { code in
                    busRouteMenuRow(code: code, name: routeMenuName(code))
                }
            }
            .padding(.vertical, 8)
        }
        .frame(width: 300)
        .frame(maxHeight: 460)
    }

    private func busRouteMenuRow(code: String?, name: String) -> some View {
        let selected = busRouteFilter == code
        return Button {
            busRouteFilter = code
            busRouteMenuOpen = false
            ShellHaptics.selection()
        } label: {
            HStack(spacing: 12) {
                if let code {
                    JourneyBusRouteBadge(number: code, size: 40)
                }
                Text(verbatim: name)
                    .font(.system(size: 16, weight: selected ? .semibold : .regular))
                    .foregroundStyle(ShellTheme.primaryText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Official route name when the catalog has it, otherwise the board's service name.
    private func routeMenuName(_ code: String) -> String {
        if let entry = ShellRouteCatalog.shared.entry(forCode: code, kind: .bus) {
            let title = entry.menuTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty, title != code { return title }
        }
        if let service = viewModel.busDepartures.first(where: { BusRouteFilterMenu.matches($0.lineCode, filter: code) })?.service,
           !service.isEmpty {
            return service
        }
        return code
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if viewModel.boardMode == .buses {
            busContent
        } else if viewModel.isLoading && viewModel.trips.isEmpty {
            loadingSkeleton
        } else if let error = viewModel.error, viewModel.trips.isEmpty {
            errorState(error)
        } else if boardTrips.isEmpty && viewModel.boardNotice == nil {
            emptyState
        } else {
            boardList
        }
    }

    @ViewBuilder
    private var busContent: some View {
        if viewModel.isLoading && viewModel.busDepartures.isEmpty {
            loadingSkeleton
        } else if let error = viewModel.error, viewModel.busDepartures.isEmpty {
            errorState(error)
        } else if visibleBuses.isEmpty {
            busEmptyState
        } else {
            busList
        }
    }

    private var boardList: some View {
        List {
            if let notice = viewModel.boardNotice {
                noticeBanner(notice)
            }

            let rows = boardTrips
            let nextFreeID = ProFeatureGate.freeNextTripID(in: rows, now: now)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, trip in
                let endpoints = viewModel.rowEndpoints(for: trip)
                ShellTripScheduleRow(
                    trip: trip,
                    from: endpoints.from,
                    to: endpoints.to,
                    titleStyle: viewModel.boardDirection == .arrivals ? .originOnly : .destinationOnly,
                    now: now,
                    unlocksPlatform: trip.id == nextFreeID,
                    onTap: {
                        ShellScheduleRowActions.handleRowTap(
                            trip: trip,
                            from: endpoints.from,
                            to: endpoints.to,
                            navigation: navigation,
                            entitlementManager: entitlementManager,
                            settings: settings,
                            source: .union
                        )
                    }
                )
                .shellSwipeAddToMyTrains(trip: trip, from: endpoints.from, to: endpoints.to, isSaved: tracker.isSaved(tripID: trip.id)) {
                    ShellScheduleRowActions.addFromSwipe(
                        trip: trip,
                        from: endpoints.from,
                        to: endpoints.to,
                        navigation: navigation,
                        entitlementManager: entitlementManager,
                        settings: settings
                    )
                }
                .shellScheduleListRowChrome()

                if let adSlot = ads.departureAdSlot(afterRowAt: index, rowCount: rows.count) {
                    ShellDepartureAdRow(slot: adSlot)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(ShellTheme.sheetBackground)
        .scrollIndicators(.hidden)
        .refreshable {
            await viewModel.loadBoard(forceRefresh: true)
            ShellHaptics.refreshCompleted()
        }
    }

    private var busList: some View {
        List {
            let rows = visibleBuses
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, departure in
                let trip = departure.scheduleTrip(now: now)
                let endpoints = departure.scheduleEndpoints
                ShellTripScheduleRow(
                    trip: trip,
                    from: endpoints.from,
                    to: endpoints.to,
                    titleStyle: .destinationOnly,
                    titleText: departure.destinationName,
                    now: now,
                    unlocksPlatform: true,
                    showsAccessibilityBadge: false,
                    showsPendingBusZone: true,
                    onTap: {
                        ShellScheduleRowActions.handleRowTap(
                            trip: trip,
                            from: endpoints.from,
                            to: endpoints.to,
                            navigation: navigation,
                            entitlementManager: entitlementManager,
                            settings: settings,
                            source: .union
                        )
                    }
                )
                .shellSwipeAddToMyTrains(trip: trip, from: endpoints.from, to: endpoints.to, isSaved: tracker.isSaved(tripID: trip.id)) {
                    ShellScheduleRowActions.addFromSwipe(
                        trip: trip,
                        from: endpoints.from,
                        to: endpoints.to,
                        navigation: navigation,
                        entitlementManager: entitlementManager,
                        settings: settings
                    )
                }
                .shellScheduleListRowChrome()

                if let adSlot = ads.departureAdSlot(afterRowAt: index, rowCount: rows.count) {
                    ShellDepartureAdRow(slot: adSlot)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(ShellTheme.sheetBackground)
        .scrollIndicators(.hidden)
        .refreshable {
            await viewModel.loadBusBoard(forceRefresh: true)
            ShellHaptics.refreshCompleted()
        }
    }

    private func noticeBanner(_ banner: UnionBoardBanner) -> some View {
        bannerText(banner)
            .font(.system(size: 14))
            .foregroundStyle(ShellTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 10)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    private func bannerText(_ banner: UnionBoardBanner) -> Text {
        guard let first = banner.segments.first else { return Text(verbatim: "") }
        var combined = Text(first.text).fontWeight(first.emphasized ? .bold : .regular)
        for segment in banner.segments.dropFirst() {
            combined = combined + Text(segment.text).fontWeight(segment.emphasized ? .bold : .regular)
        }
        return combined
    }

    // MARK: - Empty / loading

    private var loadingSkeleton: some View {
        List {
            ForEach(0..<4, id: \.self) { _ in
                ShellScheduleSkeletonRow()
                    .shellScheduleListRowChrome()
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .background(ShellTheme.sheetBackground)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color("StatusWarning"))
            Text("Couldn't load Union board")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            Button("Try again") {
                Task {
                    if viewModel.boardMode == .buses {
                        await viewModel.loadBusBoard(forceRefresh: true)
                    } else {
                        await viewModel.loadBoard(forceRefresh: true)
                    }
                }
            }
            .font(.system(size: 15, weight: .semibold))
            .buttonStyle(.borderedProminent)
            .tint(ShellTheme.accent)
            .foregroundStyle(ShellTheme.onAccent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 28)
        .padding(.bottom, 60)
    }

    private var emptyState: some View {
        let isFilteredEmpty = lineFilter != nil && !viewModel.trips.isEmpty
        let filteredLineName = lineFilter.flatMap { GOLine.find(code: $0)?.name }
        return ShellEmptyState(
            symbol: "tram.fill",
            title: Text(
                isFilteredEmpty
                    ? "No \(filteredLineName ?? "selected line") trains to show"
                    : (viewModel.boardDirection == .arrivals
                        ? "No Union arrivals to show"
                        : "No Union departures to show")
            ),
            message: Text(
                isFilteredEmpty
                    ? "Try another line or remove the filter."
                    : "Try another day or check back closer to service hours."
            )
        )
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
    }

    private var busEmptyState: some View {
        let isFilteredEmpty = busRouteFilter != nil && !viewModel.busDepartures.isEmpty
        return ShellEmptyState(
            symbol: "bus.fill",
            title: Text(isFilteredEmpty
                 ? String(localized: "No route \(busRouteFilter ?? "") buses to show", comment: "Union bus board empty state when a route filter matches nothing. The value is a route number.")
                 : String(localized: "No upcoming buses", comment: "Union bus board empty state when the terminal has no upcoming departures.")),
            message: Text(isFilteredEmpty
                 ? String(localized: "Try another route or show all routes.", comment: "Union bus board hint when a route filter matches nothing.")
                 : String(localized: "Check back closer to departure.", comment: "Union bus board hint when no buses are upcoming."))
        )
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
    }

    // MARK: - Helpers

    private func openDetail(_ trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        navigation.presentTripDetail(
            TripDetailSelection(id: trip.id, trip: trip, from: from, to: to),
            source: .union
        )
    }
}

extension UnionBusDeparture {
    /// Same row model as a Union train, with the posted zone and gate in the platform slot.
    func scheduleTrip(now: Date) -> GoViewModel.GoTrip {
        let depart = stops.first?.time ?? departDate(relativeTo: now) ?? now
        let arrive = stops.last?.time ?? depart
        let timeline: [GoViewModel.TimelineStop]? = stops.count >= 2
            ? stops.map { stop in
                GoViewModel.TimelineStop(
                    code: stop.code,
                    name: stop.name,
                    time: stop.time,
                    isMajor: false,
                    isPassed: stop.time <= now
                )
            }
            : nil
        let legs: [GoViewModel.JourneyLeg]? = stops.count >= 2
            ? [GoViewModel.JourneyLeg(
                mode: .bus,
                lineCode: lineCode,
                lineName: service.isEmpty ? nil : service,
                tripNumber: tripNumber.isEmpty ? nil : tripNumber,
                boardStopCode: stops.first?.code ?? UnionBusDeparturesClient.stopCode,
                boardStopName: stops.first?.name ?? "Union Station Bus Terminal",
                alightStopCode: stops.last?.code ?? "BUS\(lineCode)",
                alightStopName: destinationName,
                departDate: depart,
                arriveDate: arrive,
                intermediateStops: stops.dropFirst().dropLast().map {
                    .init(code: $0.code, name: $0.name, time: $0.time, isMajor: false)
                }
            )]
            : nil
        return GoViewModel.GoTrip(
            tripNumber: tripNumber.isEmpty ? nil : tripNumber,
            lineCode: lineCode,
            lineName: nil,
            departDate: depart,
            arrivalDate: arrive,
            duration: stops.count >= 2
                ? AppTheme.durationLabel(minutes: Int((arrive.timeIntervalSince(depart) / 60).rounded()))
                : "",
            platform: boardingChipText,
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: .scheduled,
            statusDetail: nil,
            mode: .bus,
            timelineStops: timeline,
            journeyLegs: legs
        )
    }

    var scheduleEndpoints: (from: GOStation, to: GOStation) {
        let destination = destinationName
        let toCode = stops.last?.code ?? "BUS\(lineCode)"
        return (
            from: .transient(code: UnionBusDeparturesClient.stopCode, name: "Union Station Bus Terminal", locationType: "bus"),
            to: .transient(code: toCode, name: destination, locationType: "bus")
        )
    }
}
