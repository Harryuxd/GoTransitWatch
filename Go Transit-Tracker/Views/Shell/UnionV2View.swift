//
//  UnionV2View.swift
//  Go Transit-Tracker
//
//  V2 Union board that matches the My Trips shell style: a fixed
//  header, white background, and rows. Riders can switch the day
//  (service-date picker), toggle Departures vs Arrivals, and the board is
//  always populated — when today's live service is done it previews the next
//  service day with a short explanatory banner. Reuses `UnionViewModel`; tapping
//  a row opens the shared trip-detail sheet (same as My Trips).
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
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @ObservedObject private var ads = AdsManager.shared
    @Environment(\.shellBottomInset) private var bottomInset
    @StateObject private var viewModel = UnionViewModel()

    @State private var now = Date()
    /// Selected GO line code to filter the board by; nil = all lines.
    @State private var lineFilter: String?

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

    private var directionBinding: Binding<UnionViewModel.BoardDirection> {
        Binding(
            get: { viewModel.boardDirection },
            set: {
                if viewModel.boardDirection != $0 {
                    ShellHaptics.selection()
                }
                viewModel.updateDirection($0)
            }
        )
    }

    var body: some View {
        content
            .background(ShellTheme.sheetBackground)
            .shellPinnedHeader { unionHeader }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if headerBesideStatusColumn {
                    ShellFloatingHeaderControls {
                        lineFilterMenu.shellGlassCapsule()
                        dateButton
                    }
                }
            }
            .onAppear {
                now = Date()
                viewModel.prepareInitialLoad()
                if settings.autoRefreshDepartures { viewModel.startLiveRefresh() }
            }
            .task {
                // Allow the tab selection and skeleton to render before the
                // Union live-board requests begin.
                await Task.yield()
                await viewModel.loadBoard()
            }
            .onChange(of: lineFilter) { _, _ in
                ShellHaptics.selection()
            }
            .onChange(of: entitlementManager.isProActive) { _, isPro in
                if isPro {
                    Task { await viewModel.loadBoard() }
                }
            }
            .onDisappear { viewModel.stopLiveRefresh() }
            .onScheduleResume { previous, current in
                now = current
                Task { await viewModel.refreshAfterResume(previouslyActiveAt: previous, now: current) }
            }
            .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
                now = value
            }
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
                directionMenu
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
            lineFilterMenu
            dateButton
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

    /// Subtitle switch under "Union" — Departures vs Arrivals.
    private var directionMenu: some View {
        Menu {
            Picker("Board direction", selection: directionBinding) {
                ForEach(UnionViewModel.BoardDirection.allCases) { direction in
                    Text(direction.title).tag(direction)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(viewModel.boardDirection.title)
                    .font(.system(size: 16, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                Spacer(minLength: 8)
                if let updated = viewModel.lastUpdated {
                    ShellRelativeUpdatedLabel(updated: updated)
                }
            }
            .foregroundStyle(ShellTheme.secondaryText)
        }
        .accessibilityLabel("Board direction")
        .accessibilityValue(viewModel.boardDirection.title)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading && viewModel.trips.isEmpty {
            loadingSkeleton
        } else if let error = viewModel.error, viewModel.trips.isEmpty {
            errorState(error)
        } else if boardTrips.isEmpty && viewModel.boardNotice == nil {
            emptyState
        } else {
            boardList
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
                Task { await viewModel.loadBoard(forceRefresh: true) }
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
        return VStack(spacing: 10) {
            ShellUnionTowerIcon(height: 36, tint: ShellTheme.accent)
            Text(
                isFilteredEmpty
                    ? "No \(filteredLineName ?? "selected line") trains to show"
                    : (viewModel.boardDirection == .arrivals
                        ? "No Union arrivals to show"
                        : "No Union departures to show")
            )
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
            Text(
                isFilteredEmpty
                    ? "Try another line or remove the filter."
                    : "Try another day or check back closer to service hours."
            )
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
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
