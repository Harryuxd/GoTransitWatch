//
//  ShellSearchView.swift
//  Go Transit-Tracker
//
//  V2 search: Flighty-style from/to station menus (valid corridors only),
//  line filter menu, from/to station menus, route schedule, popular stations.
//

import SwiftUI
import Combine

struct ShellSearchView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @StateObject private var routeViewModel = GoViewModel()

    @State private var fromStation: GOStation = .union
    @State private var toStation: GOStation = GOStation.station(forStopCode: "KI") ?? .union
    @State private var selectedLineCode: String?
    @State private var showDatePickerSheet = false

    private var sameStation: Bool { fromStation.stopCode == toStation.stopCode }

    private var viewingToday: Bool {
        Calendar.current.isDateInToday(routeViewModel.selectedServiceDate)
    }

    private var serviceDateLabel: String {
        if Calendar.current.isDateInToday(routeViewModel.selectedServiceDate) {
            return "Today"
        }
        return routeViewModel.selectedServiceDate.formatted(.dateTime.month(.abbreviated).day().year())
    }

    var body: some View {
        List {
            if !sameStation {
                ShellHomeUpcomingTrainsSection(
                    routeViewModel: routeViewModel,
                    fromStation: fromStation,
                    toStation: toStation,
                    lineFilterCode: selectedLineCode,
                    onTripTap: { openTripDetail($0, from: fromStation, to: toStation) },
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
            Color.clear.frame(height: ShellTheme.chromeInset)
        }
        .refreshable {
            await routeViewModel.loadTrips(forceScheduleRefresh: true)
        }
        .background(ShellTheme.sheetBackground)
        .navigationTitle("")
        .navigationBarHidden(true)
        .sheet(isPresented: $showDatePickerSheet) {
            ServiceDatePickerSheet(selectedDate: routeViewModel.selectedServiceDate) { date in
                routeViewModel.setSelectedServiceDate(date)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onAppear {
            hydrateFromSettings()
            syncRouteViewModel()
            if settings.autoRefreshDepartures, viewingToday {
                routeViewModel.startAutoRefresh()
            }
        }
        .onDisappear {
            routeViewModel.stopAutoRefresh()
        }
        .onChange(of: settings.autoRefreshDepartures) { _, isEnabled in
            if isEnabled, viewingToday {
                routeViewModel.startAutoRefresh()
            } else {
                routeViewModel.stopAutoRefresh()
            }
        }
        .onChange(of: navigation.isPresentingSearchTab) { _, presenting in
            if presenting {
                hydrateFromSettings()
                syncRouteViewModel()
                if settings.autoRefreshDepartures, viewingToday {
                    routeViewModel.startAutoRefresh()
                }
            }
        }
    }

    private var homePinnedChrome: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                serviceDateHeaderButton
                Spacer(minLength: 8)
                ShellHomeLineFilterMenu(
                    selectedLineCode: selectedLineCode,
                    onSelectAll: clearLineFilter,
                    onSelectLine: selectLineFilter
                )
                .equatable()
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.top, ShellTheme.sheetHeaderTopPadding)
            .padding(.bottom, 6)

            ShellSheetHeader(
                title: "Home",
                topPadding: 0,
                showsBottomFade: false
            ) {
                EmptyView()
            }

            ShellHomeRouteSelectors(
                fromStation: fromStation,
                toStation: toStation,
                lineScopeCode: selectedLineCode,
                onPickFrom: { picked in
                    fromStation = picked
                    toStation = ShellRouteSearch.alignedDestination(
                        from: picked,
                        currentTo: toStation,
                        lineScopeCode: selectedLineCode
                    )
                    settings.recordShellHomeRouteChoice()
                    syncRouteViewModel()
                },
                onPickTo: { picked in
                    toStation = picked
                    settings.recordShellHomeRouteChoice()
                    syncRouteViewModel()
                },
                onSwap: swapRoute
            )
            .equatable()

            if !settings.hasChosenShellHomeRoute {
                ShellPopularStationsStrip(currentFromStopCode: fromStation.stopCode) {
                    selectFromPopularStation($0)
                }
                .padding(.top, 4)
                .padding(.bottom, 2)
            }
        }
        .background {
            ShellSheetChromeFadeBackground()
                .ignoresSafeArea(edges: .top)
        }
    }

    private var serviceDateHeaderButton: some View {
        Button {
            showDatePickerSheet = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                    .font(.system(size: 12, weight: .semibold))
                Text(serviceDateLabel)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(ShellTheme.primaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Service date")
        .accessibilityValue(serviceDateLabel)
    }

    private var canSwap: Bool {
        let swappedFrom = toStation
        let swappedTo = fromStation
        return swappedFrom.stopCode != swappedTo.stopCode
            && !GORouteLineAlignment.sharedLines(between: swappedFrom, and: swappedTo).isEmpty
    }

    // MARK: - Actions

    private func hydrateFromSettings() {
        if let from = GOStation.station(forStopCode: settings.lastFromStopCode) {
            fromStation = from
        }
        if let to = GOStation.station(forStopCode: settings.lastToStopCode) {
            toStation = ShellRouteSearch.alignedDestination(
                from: fromStation,
                currentTo: to,
                lineScopeCode: selectedLineCode
            )
        }
    }

    private func clearLineFilter() {
        selectedLineCode = nil
    }

    private func selectLineFilter(_ line: GOLine) {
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

    private func selectFromPopularStation(_ station: GOStation) {
        guard station.stopCode != fromStation.stopCode else { return }
        fromStation = station
        toStation = ShellRouteSearch.alignedDestination(
            from: station,
            currentTo: toStation,
            lineScopeCode: selectedLineCode
        )
        settings.recordShellHomeRouteChoice()
        syncRouteViewModel()
    }

    private func swapRoute() {
        guard canSwap else { return }
        let newFrom = toStation
        let newTo = fromStation
        fromStation = newFrom
        toStation = newTo
        settings.recordShellHomeRouteChoice()
        syncRouteViewModel()
    }

    private func syncRouteViewModel() {
        routeViewModel.selectFrom(fromStation)
        routeViewModel.selectTo(toStation)
    }

    private func openTripDetail(_ trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        let payload = CommuteTripMatcher.makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: entitlementManager.hasAccess(to: .platformNumbers)
        )
        guard let selection = ShellTripFactory.selection(from: payload) else { return }
        navigation.presentTripDetail(selection)
    }

    private func addTrain(_ trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        let payload = CommuteTripMatcher.makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: entitlementManager.hasAccess(to: .platformNumbers)
        )
        if tracker.isSaved(tripID: trip.id) {
            if let selection = ShellTripFactory.selection(from: payload) {
                navigation.presentTripDetail(selection)
            }
            return
        }
        tracker.saveToMyTrains(payload)
        settings.recordRecentRouteKey("\(from.stopCode)|\(to.stopCode)")
        navigation.isPresentingSearchTab = false
        if let selection = ShellTripFactory.selection(from: payload) {
            navigation.presentTripDetail(selection)
        } else {
            navigation.selectedSection = .myTrains
        }
    }

}

// MARK: - Route selectors (isolated from live clock / trip polls)

/// From/To station menus stay stable while the parent re-renders every second for countdowns.
private struct ShellHomeRouteSelectors: View, Equatable {
    let fromStation: GOStation
    let toStation: GOStation
    let lineScopeCode: String?
    let onPickFrom: (GOStation) -> Void
    let onPickTo: (GOStation) -> Void
    let onSwap: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.fromStation.stopCode == rhs.fromStation.stopCode
            && lhs.toStation.stopCode == rhs.toStation.stopCode
            && lhs.lineScopeCode == rhs.lineScopeCode
            && lhs.canSwap == rhs.canSwap
    }

    private var canSwap: Bool {
        let swappedFrom = toStation
        let swappedTo = fromStation
        return swappedFrom.stopCode != swappedTo.stopCode
            && !GORouteLineAlignment.sharedLines(between: swappedFrom, and: swappedTo).isEmpty
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            stationMenu(
                label: "From",
                station: fromStation,
                stations: ShellRouteSearch.sortedFromStations(lineScopeCode: lineScopeCode),
                onPick: onPickFrom
            )

            Button(action: onSwap) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(canSwap ? ShellTheme.primaryText : ShellTheme.tertiaryText)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .disabled(!canSwap)
            .accessibilityLabel("Swap stations")

            stationMenu(
                label: "To",
                station: toStation,
                stations: ShellRouteSearch.validDestinations(from: fromStation, lineScopeCode: lineScopeCode),
                onPick: onPickTo
            )
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.bottom, 6)
    }

    private func stationMenu(
        label: String,
        station: GOStation,
        stations: [GOStation],
        onPick: @escaping (GOStation) -> Void
    ) -> some View {
        Menu {
            ForEach(stations, id: \.stopCode) { item in
                Button(item.contextMenuName) { onPick(item) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
                HStack(spacing: 6) {
                    Text(station.contextMenuName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ShellTheme.fieldBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

// MARK: - Upcoming trains (owns the 1s live clock)

private struct ShellHomeUpcomingTrainsSection: View {
    @ObservedObject var routeViewModel: GoViewModel
    @ObservedObject private var tracker = TrainTrackingManager.shared

    let fromStation: GOStation
    let toStation: GOStation
    var lineFilterCode: String?
    let onTripTap: (GoViewModel.GoTrip) -> Void
    let onAddTrain: (GoViewModel.GoTrip) -> Void

    @State private var now = Date()

    private var viewingToday: Bool {
        Calendar.current.isDateInToday(routeViewModel.selectedServiceDate)
    }

    private var displayedTrips: [GoViewModel.GoTrip] {
        routeViewModel.trips.filter { trip in
            if viewingToday {
                guard GoTripList.isActiveTrip(trip, now: now) else { return false }
                return trip.departDate > now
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

    var body: some View {
        Section {
            routeResultsRows
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("UPCOMING TRAINS")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(ShellTheme.sectionLabelTracking)
                    .foregroundStyle(ShellTheme.tertiaryText)
                Spacer(minLength: 8)
                if let updated = routeViewModel.lastUpdated {
                    ShellRelativeUpdatedLabel(updated: updated)
                }
            }
            .textCase(nil)
            .padding(.top, 0)
            .padding(.bottom, 2)
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { tick in
            now = tick
        }
    }

    @ViewBuilder
    private var routeResultsRows: some View {
        if routeViewModel.isLoading && routeViewModel.trips.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                Text("Loading schedule…")
                    .font(.system(size: 14))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 16)
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
        } else if let notice = routeViewModel.serviceDateNotice, displayedTrips.isEmpty {
            Text(notice)
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.vertical, 12)
                .shellScheduleListRowChrome()
                .listRowSeparator(.hidden)
        } else if displayedTrips.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("No upcoming trains on this corridor.")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text("Try another destination or check again later.")
                    .font(.system(size: 13))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 12)
            .shellScheduleListRowChrome()
            .listRowSeparator(.hidden)
        } else {
            ForEach(displayedTrips, id: \.id) { trip in
                ShellTripScheduleRow(
                    trip: trip,
                    from: fromStation,
                    to: toStation,
                    now: now,
                    onTap: { onTripTap(trip) }
                )
                .shellSwipeAddToMyTrains(isSaved: tracker.isSaved(tripID: trip.id)) {
                    onAddTrain(trip)
                }
                .shellScheduleListRowChrome()
            }
        }
    }
}

private struct ShellRelativeUpdatedLabel: View {
    let updated: Date
    @State private var now = Date()

    var body: some View {
        Text("Updated \(relativeUpdatedText(from: updated, now: now))")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(ShellTheme.tertiaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { tick in
                now = tick
            }
    }

    private func relativeUpdatedText(from updated: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(updated)))
        if seconds < 60 { return "\(seconds)s ago" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        let rem = minutes % 60
        if rem == 0 { return "\(hours)h ago" }
        return "\(hours)h \(rem)m ago"
    }
}

extension Notification.Name {
    static let shellOpenUPExpress = Notification.Name("shellOpenUPExpress")
}
