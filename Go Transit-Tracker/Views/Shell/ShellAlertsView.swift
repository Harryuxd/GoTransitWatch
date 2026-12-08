//
//  ShellAlertsView.swift
//  Go Transit-Tracker
//
//  White, alerts inbox for the V2 shell. Mirrors the classic
//  `AlertsView` data (same `AlertsViewModel`) but renders on the light sheet
//  surface with a fixed `ShellSheetHeader` so it matches My Trips / Union /
//  Settings. The dark `AlertsView` is untouched (still used by the
//  classic shell + iPad).
//

import SwiftUI

struct StationServiceAlertScope {
    let stopCode: String
    let stationName: String
    let servedLines: [String]
    var initialAlerts: [ServiceAlert] = []

    func filter(_ alerts: [ServiceAlert]) -> [ServiceAlert] {
        StationDetailViewModel.filterAlerts(alerts, stopCode: stopCode, stationName: stationName, servedLines: servedLines)
    }

    func includes(lineCode: String) -> Bool {
        servedLines.contains { GOLine.normalizedCode($0) == GOLine.normalizedCode(lineCode) }
    }
}

struct ShellAlertsView: View {
    var stationScope: StationServiceAlertScope? = nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: AlertsViewModel
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @ObservedObject private var closuresStore = PlannedClosuresStore.shared
    @ObservedObject private var settings = AppSettings.shared
    /// The rider's last inbox filter (favourites, a line, a station or a saved route).
    @AppStorage("alerts.inboxFilter.v1") private var storedFilter = ""
    @Environment(\.openURL) private var openURL
    @State private var selectedAlert: ServiceAlert?
    @State private var showsAllClosures = false
    private static let collapsedClosureCount = 3

    private var lastOpenedAt: Date? { SharedDefaults.lastAlertsOpenedAt }

    var body: some View {
        content
            .background(ShellTheme.sheetBackground)
            .shellPinnedHeader {
                VStack(spacing: 0) {
                    ShellSubpageHeader(title: "Service alerts")
                    if let subtitle = stationScope?.stationName ?? notificationScope?.title, !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.horizontal, ShellTheme.horizontalPadding)
                            .padding(.bottom, 12)
                    }
                    if usesInboxFilters {
                        filterBar
                            .padding(.bottom, 10)
                    }
                }
                // Rows under the title stay opaque so scrolled alerts don't show through.
                .background(ShellTheme.sheetBackground)
            }
        .fontDesign(.rounded)
        .task {
            if usesStationFixture { return }
            async let closures: Void = closuresStore.load()
            await AlertsFeed.ensureLoaded()
            markVisibleInboxOpened()
            await closures
        }
        .refreshable {
            if usesStationFixture { return }
            async let closures: Void = closuresStore.load(forceRefresh: true)
            await AlertsFeed.ensureLoaded(forceRefresh: true)
            markVisibleInboxOpened()
            await closures
        }
        .onChange(of: viewModel.sortedAlerts) { _, _ in markVisibleInboxOpened() }
        .onDisappear { markVisibleInboxOpened() }
        .shellSheet(item: $selectedAlert) { alert in
            ShellAlertDetailSheet(alert: alert)
                .environment(\.shellPaneClose, { selectedAlert = nil })
                .fontDesign(.rounded)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
                .presentationBackground(ShellTheme.sheetBackground)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
        .accessibilityIdentifier(stationScope != nil ? "station.scopedServiceAlerts" : notificationScope != nil ? "alerts.notificationScoped" : "alerts.inbox")
    }

    private func markVisibleInboxOpened() {
        // Opening one station or one notification must not mark unrelated network notices as read.
        if stationScope == nil, notificationScope == nil { viewModel.markAlertsOpened() }
    }

    /// Filters apply to the full network inbox only; station and notification views are already narrow.
    private var usesInboxFilters: Bool { stationScope == nil && notificationScope == nil }

    private var inboxFilter: ServiceAlertsInboxFilter {
        usesInboxFilters ? ServiceAlertsInboxFilter(storageValue: storedFilter) : .all
    }

    private var favourites: ServiceAlertFavourites { ServiceAlertFavourites(settings: settings) }

    /// The alerts a grouped notification named; nil for the ordinary inbox.
    private var notificationScope: NotificationAlertScope? {
        stationScope == nil ? navigation.serviceAlertsInboxScope : nil
    }

    private var usesStationFixture: Bool {
        #if DEBUG
        return stationScope != nil && ProcessInfo.processInfo.arguments.contains("-UITesting") && ProcessInfo.processInfo.arguments.contains("-UITestStationDetails")
        #else
        return false
        #endif
    }

    private var visibleAlerts: [ServiceAlert] {
        if let notificationScope { return notificationScope.filter(viewModel.sortedAlerts) }
        guard let stationScope else { return inboxFilter.filter(viewModel.filteredAlerts(for: .all), favourites: favourites) }
        let source = usesStationFixture || viewModel.sortedAlerts.isEmpty ? stationScope.initialAlerts : viewModel.sortedAlerts
        return stationScope.filter(source)
    }

    private var visibleSections: [AlertsSection] {
        if let notificationScope { return notificationScope.filter(viewModel.groupedSections(for: .all)) }
        return stationScope == nil
            ? inboxFilter.filter(viewModel.groupedSections(for: .all), favourites: favourites)
            : StationDetailViewModel.groupedAlertSections(from: visibleAlerts)
    }

    private var visibleClosures: [PlannedClosure] {
        if usesStationFixture || notificationScope != nil { return [] }
        guard let stationScope else {
            let filter = inboxFilter
            guard filter != .all else { return closuresStore.closures }
            let favourites = favourites
            return closuresStore.closures.filter { filter.includesClosure(onLine: $0.lineCode, favourites: favourites) }
        }
        return closuresStore.closures.filter { stationScope.includes(lineCode: $0.lineCode) }
    }

    @ViewBuilder
    private var content: some View {
        let closures = visibleClosures
        if viewModel.isLoading && visibleAlerts.isEmpty && closures.isEmpty {
            alertSkeletonRows
        } else if let error = viewModel.error, visibleAlerts.isEmpty, closures.isEmpty {
            errorState(error)
        } else if visibleAlerts.isEmpty && closures.isEmpty {
            if notificationScope != nil {
                endedNotificationAlertsState
            } else if inboxFilter != .all {
                noFilterMatchesState
            } else {
                emptyState
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if !closures.isEmpty {
                        let visible = showsAllClosures ? closures : Array(closures.prefix(Self.collapsedClosureCount))
                        Section {
                            ForEach(Array(visible.enumerated()), id: \.element.id) { index, closure in
                                Button {
                                    if let url = closure.noticeLink { openURL(url) }
                                } label: {
                                    closureRow(closure, showsDivider: index < visible.count - 1)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Opens GO's construction notice")
                            }
                            if closures.count > Self.collapsedClosureCount {
                                Button {
                                    withAnimation(.snappy) { showsAllClosures.toggle() }
                                } label: {
                                    Text(showsAllClosures ? "Show fewer" : "Show all \(closures.count) planned closures")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(ShellTheme.accent)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, ShellTheme.horizontalPadding + 28)
                                        .padding(.bottom, 12)
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            sectionHeader("Planned closures")
                        }
                        if visibleAlerts.isEmpty {
                            sectionHeader("Service alerts")
                            (inboxFilter == .all ? Text("No active service alerts right now") : Text("No alerts match this filter"))
                                .font(.system(size: 14))
                                .foregroundStyle(ShellTheme.secondaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, ShellTheme.horizontalPadding)
                                .padding(.vertical, 12)
                        }
                    }
                    ForEach(visibleSections) { section in
                        Section {
                            ForEach(Array(section.alerts.enumerated()), id: \.element.id) { index, alert in
                                Button {
                                    if stationScope != nil || !navigation.pushOntoPane(.serviceAlert(alert)) { selectedAlert = alert }
                                } label: {
                                    if stationScope != nil {
                                        ServiceAlertRow(alert: alert, showsDivider: index < section.alerts.count - 1, showsUnreadIndicator: false)
                                    } else {
                                        alertRow(alert, isUnread: viewModel.isUnread(alert, since: lastOpenedAt), showsDivider: index < section.alerts.count - 1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            sectionHeader(section.title)
                        }
                    }
                    if notificationScope != nil || inboxFilter != .all {
                        showAllAlertsButton
                            .padding(.top, 16)
                    }
                }
                .padding(.bottom, ShellTheme.chromeInset)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var alertSkeletonRows: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { index in
                    HStack(alignment: .top, spacing: 12) {
                        Circle()
                            .fill(ShellTheme.fieldBackground)
                            .frame(width: 8, height: 8)
                            .padding(.top, 6)
                        VStack(alignment: .leading, spacing: 8) {
                            ShellSkeleton.block(width: 190, height: 16)
                            ShellSkeleton.capsule(width: 116, height: 20)
                            ShellSkeleton.block(width: 248, height: 13, cornerRadius: 4)
                            ShellSkeleton.block(width: 80, height: 11, cornerRadius: 4)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, ShellTheme.horizontalPadding)
                    .padding(.vertical, 16)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading service alerts")
                    .shimmering()

                    if index < 3 {
                        Rectangle()
                            .fill(ShellTheme.cardBorder)
                            .frame(height: 0.5)
                            .padding(.leading, ShellTheme.horizontalPadding + 20)
                    }
                }
            }
            .padding(.bottom, ShellTheme.chromeInset)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Rows

    private func alertRow(_ alert: ServiceAlert, isUnread: Bool, showsDivider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Circle()
                    .fill(isUnread ? ShellTheme.late : Color.clear)
                    .frame(width: 8, height: 8)
                    .padding(.top, 6)

                VStack(alignment: .leading, spacing: 6) {
                    Text(alert.alertTitle ?? "Service alert")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    if !alert.affectedChipLabels.isEmpty {
                        chipRow(alert.affectedChipLabels)
                    }

                    if !alert.previewBody.isEmpty {
                        Text(alert.previewBody)
                            .font(.system(size: 14))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !alert.relativeTimestamp.isEmpty {
                        Text(alert.relativeTimestamp)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ShellTheme.tertiaryText)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 16)

            if showsDivider {
                Rectangle()
                    .fill(ShellTheme.cardBorder)
                    .frame(height: 0.5)
                    .padding(.leading, ShellTheme.horizontalPadding + 20)
            }
        }
        .background(ShellTheme.sheetBackground)
        .contentShape(Rectangle())
    }

    /// Notice-derived closure: GO hasn't published the schedule yet, so it's labelled as such.
    private func closureRow(_ closure: PlannedClosure, showsDivider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color("StatusWarning"))
                    .frame(width: 16)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(closure.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    chipRow([closure.lineName])

                    Text(closure.whenLabel)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ShellTheme.secondaryText)

                    if !closure.summary.isEmpty {
                        Text(closure.summary)
                            .font(.system(size: 14))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 4) {
                        Text("From GO's construction notice · Not in the schedule yet, details may change")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ShellTheme.tertiaryText)
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 16)

            if showsDivider {
                Rectangle()
                    .fill(ShellTheme.cardBorder)
                    .frame(height: 0.5)
                    .padding(.leading, ShellTheme.horizontalPadding + 20)
            }
        }
        .background(ShellTheme.sheetBackground)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func chipRow(_ labels: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(labels, id: \.self) { label in
                    AlertChipPill(label: label, isDarkBackground: false)
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(LocalizedStringKey(title)).textCase(.uppercase)
                .font(.system(size: 12, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(ShellTheme.tertiaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    // MARK: - States

    private func centered<V: View>(@ViewBuilder _ inner: () -> V) -> some View {
        VStack { Spacer(); inner(); Spacer() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        centered {
            VStack(spacing: 12) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(ShellTheme.onTime)
                Text("All clear")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text("No active service alerts at this time")
                    .font(.system(size: 14))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 40)
        }
    }

    /// Leaves the notification's subset for the full network inbox.
    private var showAllAlertsButton: some View {
        Button {
            withAnimation(.snappy) {
                if notificationScope != nil { navigation.serviceAlertsInboxScope = nil } else { storedFilter = "" }
            }
        } label: {
            Text("Show all service alerts", comment: "Button under the alerts from one notification; opens the full list of GO service alerts")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ShellTheme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("alerts.showAll")
    }

    private var endedNotificationAlertsState: some View {
        centered {
            VStack(spacing: 12) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(ShellTheme.onTime)
                Text("These alerts have ended", comment: "Title when the alerts a notification announced are no longer listed by GO Transit")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .multilineTextAlignment(.center)
                showAllAlertsButton
            }
            .padding(.horizontal, 40)
        }
    }

    private var noFilterMatchesState: some View {
        centered {
            VStack(spacing: 12) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 44))
                    .foregroundStyle(ShellTheme.tertiaryText)
                Text("No alerts match this filter", comment: "Service alerts inbox: the chosen line, station, route or favourites filter has no active alerts")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .multilineTextAlignment(.center)
                showAllAlertsButton
            }
            .padding(.horizontal, 40)
        }
    }

    // MARK: - Filters

    private func select(_ filter: ServiceAlertsInboxFilter) {
        withAnimation(.snappy) { storedFilter = filter.storageValue }
    }

    private var filterBar: some View {
        let filter = inboxFilter
        let favourites = favourites
        let alerts = viewModel.sortedAlerts
        var lines = ServiceAlertsInboxFilter.lineOptions(for: alerts)
        if case .line(let code) = filter, !lines.contains(where: { $0.code == code }), let line = GOLine.find(code: code) {
            lines.insert(line, at: 0)
        }
        var stations = ServiceAlertsInboxFilter.stationOptions(for: alerts, favouriteStationCodes: favourites.stationCodes)
        if case .station(let code) = filter, !stations.contains(where: { $0.stopCode == code }),
           let station = GOStation.station(forStopCode: code) {
            stations.insert(station, at: 0)
        }
        let routes = ShellFavoriteRouteItem.items(from: favourites.routeKeys)

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { select(.all) } label: {
                    filterChip(Text("All"), isSelected: filter == .all)
                }
                if !favourites.isEmpty || filter == .favourites {
                    Button { select(.favourites) } label: {
                        filterChip(Text("Favourites", comment: "Service alerts filter chip: alerts on the rider's favourite lines, stations, buses and routes"),
                                   systemImage: "star.fill", isSelected: filter == .favourites)
                    }
                }
                if !lines.isEmpty {
                    Menu {
                        ForEach(lines, id: \.code) { line in
                            Button { select(.line(line.code)) } label: {
                                Label {
                                    Text(verbatim: filter == .line(line.code) ? "\(line.name)  ✓" : line.name)
                                } icon: {
                                    Image(uiImage: RouteMenuBadgeRenderer.trainIcon(forLineCode: line.code))
                                }
                            }
                        }
                    } label: {
                        filterChip(selectedLineName(filter).map { Text(verbatim: $0) } ?? Text("Line"),
                                   isSelected: selectedLineName(filter) != nil, showsMenuIndicator: true)
                    }
                }
                if !stations.isEmpty {
                    Menu {
                        ForEach(stations, id: \.stopCode) { station in
                            Button { select(.station(station.stopCode)) } label: {
                                if favourites.stationCodes.contains(station.stopCode.uppercased()) {
                                    Image(systemName: "star.fill")
                                }
                                Text(verbatim: filter == .station(station.stopCode) ? "\(station.name)  ✓" : station.name)
                            }
                        }
                    } label: {
                        filterChip(selectedStationName(filter).map { Text(verbatim: $0) } ?? Text("Station"),
                                   isSelected: selectedStationName(filter) != nil, showsMenuIndicator: true)
                    }
                }
                if !routes.isEmpty {
                    Menu {
                        ForEach(routes) { route in
                            Button { select(.route(from: route.from.stopCode, to: route.to.stopCode)) } label: {
                                Image(systemName: "star.fill")
                                Text(verbatim: filter == .route(from: route.from.stopCode, to: route.to.stopCode) ? "\(route.title)  ✓" : route.title)
                                    .accessibilityLabel(route.spokenTitle)
                                if let lineName = route.lineName { Text(verbatim: lineName) }
                            }
                        }
                    } label: {
                        filterChip(selectedRouteTitle(filter).map { Text(verbatim: $0) } ?? Text("Route"),
                                   isSelected: selectedRouteTitle(filter) != nil, showsMenuIndicator: true)
                    }
                }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Filter service alerts", comment: "Accessibility label for the row of filters above the service alerts list"))
        .accessibilityIdentifier("alerts.filters")
    }

    private func selectedLineName(_ filter: ServiceAlertsInboxFilter) -> String? {
        if case .line(let code) = filter { return GOLine.find(code: code)?.name ?? code }
        return nil
    }

    private func selectedStationName(_ filter: ServiceAlertsInboxFilter) -> String? {
        if case .station(let code) = filter { return GOStation.station(forStopCode: code)?.name ?? code }
        return nil
    }

    private func selectedRouteTitle(_ filter: ServiceAlertsInboxFilter) -> String? {
        if case .route(let from, let to) = filter { return "\(from) – \(to)" }
        return nil
    }

    private func filterChip(_ title: Text, systemImage: String? = nil, isSelected: Bool, showsMenuIndicator: Bool = false) -> some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 11, weight: .semibold))
            }
            title
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
            if showsMenuIndicator {
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            }
        }
        .foregroundStyle(isSelected ? ShellTheme.onAccent : ShellTheme.primaryText)
        .padding(.horizontal, 12)
        .frame(minHeight: 34)
        .background(isSelected ? ShellTheme.accent : ShellTheme.fieldBackground, in: Capsule())
        .contentShape(Capsule())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func errorState(_ message: String) -> some View {
        centered {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color("StatusWarningIcon"))
                Text("Alerts unavailable")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)
                Button {
                    Task { await AlertsFeed.ensureLoaded(forceRefresh: true) }
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ShellTheme.onAccent)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(ShellTheme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 40)
        }
    }
}

// MARK: - Light detail sheet

struct ShellAlertDetailSheet: View {
    let alert: ServiceAlert

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(alert.alertTitle ?? "Service alert")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                if !alert.affectedChipLabels.isEmpty {
                    chipRow(alert.affectedChipLabels)
                }

                if let detail = alert.alertDescription, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 15))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !alert.previewBody.isEmpty {
                    Text(alert.previewBody)
                        .font(.system(size: 15))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                metadataSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(ShellTheme.sheetBackground)
        .shellPinnedHeader {
            ShellSheetHeader(title: "Alert")
        }
        .onAppear { ServiceAlertPushAckStore.acknowledge(alert) }
    }

    private func chipRow(_ labels: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(labels, id: \.self) { label in
                    AlertChipPill(label: label, isDarkBackground: true)
                }
            }
        }
    }

    @ViewBuilder
    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let lines = alert.affectedLines, !lines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AFFECTED LINES")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ShellTheme.tertiaryText)
                    chipRow(lines.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
                }
            }
            let names = alert.affectedStopNames.joined(separator: ", ")
            if !names.isEmpty {
                metadataRow(title: "Affected stops", value: names)
            }
            if let start = ServiceAlert.formatAlertDateString(alert.startDate) {
                metadataRow(title: "Start", value: start)
            }
            if let end = ServiceAlert.formatAlertDateString(alert.endDate),
               end != ServiceAlert.formatAlertDateString(alert.startDate) {
                metadataRow(title: "End", value: end)
            }
            if let posted = ServiceAlert.formatAlertDisplayDate(alert.postedDate) {
                metadataRow(title: "Posted", value: posted)
            } else if !alert.relativeTimestamp.isEmpty {
                metadataRow(title: "Posted", value: alert.relativeTimestamp)
            }
            sourceSection
        }
        .padding(.top, 4)
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("SOURCE")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
            if let url = URL(string: "https://www.gotransit.com/en/service-updates/service-updates") {
                Link(destination: url) {
                    HStack(spacing: 4) {
                        Text("Metrolinx Service Updates")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(ShellTheme.accent)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ShellTheme.accent)
                    }
                }
            } else {
                Text("Metrolinx")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ShellTheme.primaryText)
            }
        }
    }

    private func metadataRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: String.LocalizationValue(title)).uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ShellTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
