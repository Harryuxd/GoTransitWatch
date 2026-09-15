//
//  DeparturesView.swift
//  Go Transit-Tracker
//
//  Trips home: Flighty from/to header, lime countdown hero, quieter later trains,
//  official line-color filters, and a Union hub card that opens the Union board sheet.
//

import SwiftUI
import CoreLocation
import Combine

// MARK: - Go View
struct GoView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var viewModel = GoViewModel()
    @StateObject private var location  = LocationManager()
    @StateObject private var alertsViewModel = AlertsViewModel()
    @State private var showFavoritesSheet = false
    @State private var showDatePickerSheet = false
    @State private var showUPExpress = false
    @State private var selectedScheduleLineCode: String? = nil

    private var currentRouteKey: String {
        "\(viewModel.fromStation.stopCode)|\(viewModel.toStation.stopCode)"
    }

    private var inferredCurrentLineCode: String? {
        GORouteLineAlignment.effectiveLine(
            from: viewModel.fromStation,
            to: viewModel.toStation,
            selectedLineCode: nil
        )
    }

    /// Line that constrains the TO picker — e.g. Brampton → Kitchener only.
    private var effectiveToLineCode: String? {
        GORouteLineAlignment.effectiveLine(
            from: viewModel.fromStation,
            to: viewModel.toStation,
            selectedLineCode: activeScheduleLineCode
        )
    }

    private var activeScheduleLineCode: String? {
        selectedScheduleLineCode
    }

    private var activeScheduleLine: GOLine? {
        GOLine.find(code: activeScheduleLineCode)
    }

    /// Toolbar / control label — “Today” when the service date is today, otherwise the calendar date.
    private var serviceDatePickerLabel: String {
        if Calendar.current.isDateInToday(viewModel.selectedServiceDate) {
            return "Today"
        }
        return viewModel.selectedServiceDate.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    /// Alerts for the selected corridor, shown once under Union Now.
    private var routeLineAlerts: [ServiceAlert] {
        let trips = viewModel.filteredTrips.isEmpty ? viewModel.trips : viewModel.filteredTrips
        return alertsViewModel.allAlerts.filter { alert in
            if let line = activeScheduleLine {
                return alert.applies(toLineCode: line.code, lineName: line.name, from: viewModel.fromStation, to: viewModel.toStation)
            }
            if let inferredCode = inferredCurrentLineCode {
                return alert.applies(toLineCode: inferredCode, lineName: nil, from: viewModel.fromStation, to: viewModel.toStation)
            }
            return trips.contains { alert.applies(to: $0, from: viewModel.fromStation, to: viewModel.toStation) }
        }
    }

    var body: some View {
        tripsNavigationStack
            .task { await performInitialLoad() }
            .onChange(of: location.nearestStation) { _, nearest in
                handleNearestStationChange(nearest)
            }
            .onChange(of: settings.allowAutoSwitchFromStation) { _, isEnabled in
                handleAutoSwitchFromStationChange(isEnabled)
            }
            .onChange(of: settings.preferNearbyStations) { _, isEnabled in
                if isEnabled {
                    location.requestLocationIfNeeded()
                }
            }
            .onChange(of: settings.autoRefreshDepartures) { _, isEnabled in
                if isEnabled {
                    viewModel.startAutoRefresh()
                } else {
                    viewModel.stopAutoRefresh()
                }
            }
            .onChange(of: currentRouteKey) { _, newKey in
                handleRouteKeyChange(newKey)
            }
            .onChange(of: viewModel.fromStation.stopCode) { _, _ in
                syncScheduleLineWithFromStation()
            }
            .onDisappear {
                viewModel.stopAutoRefresh()
                viewModel.stopPlatformBootstrap()
            }
            .onReceive(NotificationCenter.default.publisher(for: SharedDefaults.widgetRouteRequestedNotification)) { notification in
                handleWidgetRouteNotification(notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: SharedDefaults.paywallRequestedNotification)) { notification in
                handlePaywallNotification(notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: .shellOpenUPExpress)) { _ in
                showUPExpress = true
            }
    }

    private var tripsNavigationStack: some View {
        NavigationStack {
            Group {
                if isPadLayout {
                    ipadScheduleWorkspace
                } else {
                    phoneScheduleLayout
                }
            }
            .background(Color.ink.ignoresSafeArea())
            .toolbarBackground(Color.ink, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationTitle(isPadLayout ? "Trips" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isPadLayout {
                    tripsDateToolbarItem
                    tripsLineToolbarItem
                }
            }
            .sheet(isPresented: $showFavoritesSheet) {
                favoritesSheet
            }
            .sheet(isPresented: $showDatePickerSheet) {
                ServiceDatePickerSheet(selectedDate: viewModel.selectedServiceDate) { date in
                    viewModel.setSelectedServiceDate(date)
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showUPExpress) {
                UPExpressView()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $entitlementManager.presentedPaywallSource) { source in
                ProPaywallView(source: source)
                    .presentationDetents(isPadLayout ? [.large] : [.fraction(0.95)])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private var tripsDateToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                showDatePickerSheet = true
            } label: {
                HStack(spacing: 6) {
                    Text(serviceDatePickerLabel)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .allowsTightening(true)
                        .layoutPriority(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.lime)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
                .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Service date")
            .accessibilityValue(serviceDatePickerLabel)
        }
    }

    private var tripsLineToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            ScheduleLineDropdown(
                selectedLineCode: activeScheduleLineCode,
                onSelectAll: clearScheduleLineFilter,
                onSelectLine: selectScheduleLine,
                style: .compact
            )
        }
    }

    private var favoritesSheet: some View {
        FavoriteRoutesSheet(
            favoriteRouteKeys: $settings.favoriteRouteKeys,
            recentRouteKeys: $settings.recentRouteKeys,
            selectedRouteKey: currentRouteKey
        ) { fromCode, toCode in
            let selectedKey = "\(fromCode)|\(toCode)"
            guard let fromStation = GOStation.station(forStopCode: fromCode),
                  let toStation = GOStation.station(forStopCode: toCode) else { return }
            viewModel.selectFrom(fromStation)
            viewModel.selectTo(toStation)
            syncScheduleLineWithFromStation()
            settings.recordRecentRouteKey(selectedKey)
            prioritizeFavoriteRouteKey(selectedKey)
        }
        .presentationDetents(isPadLayout ? [.medium, .large] : [.large])
        .presentationDragIndicator(.visible)
    }

    @MainActor
    private func performInitialLoad() async {
        if settings.allowAutoSwitchFromStation || settings.preferNearbyStations {
            location.requestLocationIfNeeded()
        }
        await viewModel.loadTrips()
        await alertsViewModel.loadAlerts()
        await entitlementManager.refreshEntitlements()
        syncScheduleLineWithFromStation()
        settings.recordRecentRouteKey(currentRouteKey)
        viewModel.startPlatformBootstrap()
        if settings.autoRefreshDepartures {
            viewModel.startAutoRefresh()
        }
        entitlementManager.presentHomeUpsellIfNeeded()
    }

    private func handleNearestStationChange(_ nearest: GOStation?) {
        guard settings.allowAutoSwitchFromStation, let nearest else { return }
        guard activeScheduleLineCode.map({ nearest.lines.contains($0) }) ?? true else { return }
        viewModel.applyNearestStation(nearest, force: true)
    }

    private func handleAutoSwitchFromStationChange(_ isEnabled: Bool) {
        if isEnabled {
            location.requestLocationIfNeeded()
        }
        guard isEnabled, let nearest = location.nearestStation else { return }
        guard activeScheduleLineCode.map({ nearest.lines.contains($0) }) ?? true else { return }
        viewModel.applyNearestStation(nearest, force: true)
    }

    private func handleRouteKeyChange(_ newKey: String) {
        settings.recordRecentRouteKey(newKey)
        if let selectedScheduleLineCode,
           (!viewModel.fromStation.lines.contains(selectedScheduleLineCode) ||
            !viewModel.toStation.lines.contains(selectedScheduleLineCode)) {
            self.selectedScheduleLineCode = nil
        }
        guard settings.favoriteRouteKeys.contains(newKey) else { return }
        prioritizeFavoriteRouteKey(newKey)
    }

    /// When FROM is a single-line stop (e.g. Brampton), pin the line chip to that corridor.
    private func syncScheduleLineWithFromStation() {
        guard let primaryLine = GORouteLineAlignment.primaryLine(for: viewModel.fromStation) else { return }
        guard selectedScheduleLineCode != primaryLine else { return }
        selectedScheduleLineCode = primaryLine
    }

    private func handleWidgetRouteNotification(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let fromCode = userInfo["fromCode"] as? String,
              let toCode = userInfo["toCode"] as? String else { return }
        viewModel.applyExternalRoute(fromCode: fromCode, toCode: toCode)
    }

    private func handlePaywallNotification(_ notification: Notification) {
        let raw = notification.userInfo?["source"] as? String
        let source = PurchaseSource(rawValue: raw ?? "") ?? .lockedWidget
        entitlementManager.presentPaywall(source: source)
    }

    private func prioritizeFavoriteRouteKey(_ routeKey: String) {
        guard let idx = settings.favoriteRouteKeys.firstIndex(of: routeKey) else { return }
        if idx == 0 { return }
        settings.favoriteRouteKeys.remove(at: idx)
        settings.favoriteRouteKeys.insert(routeKey, at: 0)
    }

    private func openFavorites() {
        showFavoritesSheet = true
    }

    private func selectScheduleLine(_ line: GOLine) {
        selectedScheduleLineCode = line.code
        viewModel.applyLineScope(line.code)
    }

    private func clearScheduleLineFilter() {
        selectedScheduleLineCode = nil
    }

    private var scheduleLineDropdown: some View {
        ScheduleLineDropdown(
            selectedLineCode: activeScheduleLineCode,
            onSelectAll: clearScheduleLineFilter,
            onSelectLine: selectScheduleLine,
            style: .panel
        )
        .padding(.horizontal, FlightyTheme.horizontalPadding)
    }

    /// GO | UP Express service switch. UP now lives inside Trips (it is no longer a
    /// root tab), so this is the primary way to reach UP Express departures.
    private var tripsServiceSwitch: some View {
        HStack(spacing: 6) {
            serviceSwitchButton(title: "GO", isActive: true, color: Color.lime) { }
            serviceSwitchButton(title: "UP Express", isActive: false, color: Color.upBlue) {
                showUPExpress = true
            }
        }
        .padding(4)
        .background(Color.elevatedInk, in: Capsule())
        .overlay { Capsule().stroke(Color.paper.opacity(0.08), lineWidth: 1) }
        .padding(.horizontal, FlightyTheme.horizontalPadding)
        .padding(.top, 10)
    }

    private func serviceSwitchButton(
        title: String,
        isActive: Bool,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isActive ? Color.contrastTextOnLime : Color.paper.opacity(0.7))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(isActive ? color : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var phoneScheduleLayout: some View {
        VStack(spacing: 0) {
            tripsServiceSwitch

            GoRouteHeader(
                viewModel: viewModel,
                location: location,
                lineScopeCode: activeScheduleLineCode,
                toLineScopeCode: effectiveToLineCode
            )
            .padding(.top, 12)
            .padding(.bottom, 8)

            // Carousel lives inside the trip list so it scrolls with train cards;
            // TODAY'S SERVICE pins under From/To + line filters.
            tripResultsContent(includesHubCarousel: true)
                .frame(maxHeight: .infinity)
        }
    }

    private var ipadScheduleWorkspace: some View {
        GeometryReader { proxy in
            let compactWorkspace = proxy.size.width < 1180
            let horizontalPadding = compactWorkspace ? 18.0 : 24.0

            VStack(alignment: .leading, spacing: compactWorkspace ? 18 : IPadPolish.panelSpacing) {
                scheduleControlSection
                scheduleResultsSection(compactWorkspace: compactWorkspace)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, horizontalPadding)
            .padding(.bottom, 24)
        }
    }

    private var scheduleControlSection: some View {
        schedulePrimaryPanel {
            VStack(alignment: .leading, spacing: 18) {
                railEyebrow("Route control")
                scheduleLineDropdown
                GoRouteHeader(
                    viewModel: viewModel,
                    location: location,
                    lineScopeCode: activeScheduleLineCode,
                    toLineScopeCode: effectiveToLineCode
                )

                TripsHubPageCarousel(
                    line: activeScheduleLine,
                    alerts: routeLineAlerts,
                    onOpenUnion: { appShellNavigation.focusUnion() },
                    onOpenTracked: { appShellNavigation.focusTracked() }
                )

                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        railEyebrow("Service date")
                        Button {
                            showDatePickerSheet = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(Color.lime)
                                    .frame(width: 32, height: 32)
                                    .background(Color.lime.opacity(0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(serviceDatePickerLabel)
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                        .foregroundStyle(.primary)
                                    if !Calendar.current.isDateInToday(viewModel.selectedServiceDate) {
                                        Text(viewModel.selectedServiceDate.formatted(.dateTime.weekday(.wide)))
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer(minLength: 0)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(Color.lime.opacity(0.035))
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: IPadPolish.sectionSpacing) {
                    railEyebrow("Trip tools")
                    Text("Quick actions")
                        .font(.system(size: 19, weight: .bold, design: .rounded))

                    HStack(alignment: .top, spacing: 12) {
                        actionButton(
                            title: "Favorite routes",
                            subtitle: "Jump between recent and favorite routes faster.",
                            systemImage: "clock.arrow.circlepath"
                        ) {
                            openFavorites()
                        }
                    }
                }
            }
        }
    }

    private func scheduleResultsSection(compactWorkspace: Bool) -> some View {
        scheduleResultsPanel {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        railEyebrow("Current route")
                        Text("\(viewModel.fromStation.stopCode) → \(viewModel.toStation.stopCode)")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .foregroundStyle(Color.lime)
                        Text("\(viewModel.fromStation.displayName) to \(viewModel.toStation.displayName)")
                            .font(.system(size: compactWorkspace ? 22 : 24, weight: .bold, design: .rounded))
                            .lineLimit(2)
                        Text("Live departures and trip timeline details update in place. Platform numbers require GO Rider Pro.")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }

                tripResultsContent(includesHubCarousel: false)
            }
        }
    }

    @ViewBuilder
    private func tripResultsContent(includesHubCarousel: Bool) -> some View {
        if viewModel.sameStation {
            tripsScrollScaffold(includesHubCarousel: includesHubCarousel) {
                SameStationPrompt()
            }
        } else if viewModel.isLoading && viewModel.trips.isEmpty {
            tripsScrollScaffold(includesHubCarousel: includesHubCarousel) {
                TrainLoadingView()
            }
        } else if let error = viewModel.error, viewModel.trips.isEmpty {
            tripsScrollScaffold(includesHubCarousel: includesHubCarousel) {
                ServiceErrorView(message: error) {
                    Task { await viewModel.loadTrips() }
                }
            }
        } else if viewModel.filteredTrips.isEmpty && viewModel.serviceDateNotice == nil {
            tripsScrollScaffold(includesHubCarousel: includesHubCarousel) {
                EmptyTripsView(
                    nextAvailableTrip: viewModel.nextAvailableTrip,
                    destination: viewModel.toStation,
                    timeFormat: settings.timeFormat
                )
            }
        } else {
            GoTripList(
                trips: viewModel.filteredTrips,
                from: viewModel.fromStation,
                to: viewModel.toStation,
                updated: viewModel.lastUpdated,
                routeFare: viewModel.routeFare,
                serviceDate: viewModel.selectedServiceDate,
                serviceDateNotice: viewModel.serviceDateNotice,
                scheduleLine: activeScheduleLine,
                hubAlerts: includesHubCarousel ? routeLineAlerts : [],
                showsHubCarousel: includesHubCarousel,
                isShowingCachedData: viewModel.isShowingCachedData,
                onOpenUnion: includesHubCarousel ? { appShellNavigation.focusUnion() } : nil,
                onOpenTracked: includesHubCarousel ? { appShellNavigation.focusTracked() } : nil,
                onShowTomorrow: {
                    viewModel.showNextServiceDay()
                },
                onRefresh: {
                    await viewModel.loadTrips(forceScheduleRefresh: true)
                }
            )
        }
    }

    /// Empty / loading states scroll with the hub carousel; placeholder content fills
    /// the remaining viewport so Spacer-based layouts actually center.
    @ViewBuilder
    private func tripsScrollScaffold<Content: View>(
        includesHubCarousel: Bool,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    if includesHubCarousel {
                        TripsHubPageCarousel(
                            line: activeScheduleLine,
                            alerts: routeLineAlerts,
                            onOpenUnion: { appShellNavigation.focusUnion() },
                            onOpenTracked: { appShellNavigation.focusTracked() }
                        )
                        .padding(.horizontal, FlightyTheme.horizontalPadding)
                    }

                    content()
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: includesHubCarousel ? max(280, geo.size.height - 48) : geo.size.height)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.ink)
        }
    }

    private func schedulePrimaryPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IPadPolish.cardPadding)
        .background(Color.elevatedInk)
        .clipShape(RoundedRectangle(cornerRadius: IPadPolish.cardCornerRadius, style: .continuous))
        .shadow(color: IPadPolish.shadowColor, radius: IPadPolish.shadowRadius, y: IPadPolish.shadowYOffset)
    }

    private func scheduleSecondaryPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IPadPolish.cardPadding)
        .background(Color.elevatedInk)
        .clipShape(RoundedRectangle(cornerRadius: IPadPolish.quietCardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: IPadPolish.quietCardCornerRadius, style: .continuous)
                .stroke(Color.black.opacity(0.03), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.03), radius: 10, y: 4)
    }

    private func scheduleResultsPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(Color.elevatedInk)
        .clipShape(RoundedRectangle(cornerRadius: IPadPolish.cardCornerRadius, style: .continuous))
        .shadow(color: IPadPolish.shadowColor, radius: IPadPolish.shadowRadius, y: IPadPolish.shadowYOffset)
    }

    private func actionButton(title: String, subtitle: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.lime)
                    .frame(width: 28, height: 28)
                    .background(Color.lime.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .background(Color.lime.opacity(0.035))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .buttonStyle(.plain)
    }

    private func railEyebrow(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .foregroundStyle(Color.lime.opacity(0.9))
            .tracking(0.8)
    }
}

// MARK: - Route Header
struct GoRouteHeader: View {
    @ObservedObject var viewModel: GoViewModel
    @ObservedObject var location:  LocationManager
    @ObservedObject private var stationCatalog = StationCatalog.shared
    /// When set, the From menu only lists stops on this GO line.
    var lineScopeCode: String? = nil
    /// When set, the To menu only lists stops on this corridor line.
    var toLineScopeCode: String? = nil
    /// Spins the path mark 180° on each swap so the reverse reads as a clear turnaround.
    @State private var pathFlipDegrees: Double = 0

    private enum StationMenuScope {
        case lineFiltered(String?)
        case corridorLine(lineCode: String?, fromStation: GOStation)
    }

    var isNearestFrom: Bool {
        location.nearestStation?.stopCode == viewModel.fromStation.stopCode
    }

    var distanceText: String? {
        location.userLocation.flatMap {
            viewModel.fromStation.distanceString(from: $0)
        }
    }

    var body: some View {
        // Equal-width From / To columns keep the swap control locked in the horizontal center.
        HStack(alignment: .center, spacing: 12) {
            stationMenuCard(
                title: "FROM",
                code: viewModel.fromStation.stopCode,
                name: viewModel.fromStation.displayName,
                selectedCode: viewModel.fromStation.stopCode,
                excludeCode: viewModel.toStation.stopCode,
                scope: .lineFiltered(lineScopeCode),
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
                    InterwovenPathMark(lineColor: Color.lime)
                        .frame(width: 88, height: 24)
                        // Y-axis flip reads as “turn around” when FROM/TO reverse.
                        .rotation3DEffect(
                            .degrees(pathFlipDegrees),
                            axis: (x: 0, y: 1, z: 0),
                            perspective: 0.55
                        )
                    Text("Switch")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.lime)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Switch direction")

            stationMenuCard(
                title: "TO",
                code: viewModel.toStation.stopCode,
                name: viewModel.toStation.displayName,
                selectedCode: viewModel.toStation.stopCode,
                excludeCode: viewModel.fromStation.stopCode,
                scope: .corridorLine(lineCode: toLineScopeCode, fromStation: viewModel.fromStation),
                alignment: .trailing,
                onSelect: viewModel.selectTo
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, FlightyTheme.horizontalPadding)
        .padding(.bottom, 8)
    }

    /// FROM/TO labels stay bare; stop code chip opens a native context menu on tap.
    private func stationMenuCard(
        title: String,
        code: String,
        name: String,
        selectedCode: String,
        excludeCode: String,
        scope: StationMenuScope,
        alignment: HorizontalAlignment,
        onSelect: @escaping (GOStation) -> Void
    ) -> some View {
        let options = stationOptions(excluding: excludeCode, scope: scope)

        return Menu {
            Picker("", selection: Binding(
                get: { selectedCode },
                set: { newCode in
                    guard let station = options.first(where: { $0.stopCode == newCode }) else { return }
                    onSelect(station)
                }
            )) {
                ForEach(options, id: \.stopCode) { station in
                    Text("\(station.stopCode) — \(station.contextMenuName)")
                        .tag(station.stopCode)
                }
            }
            .labelsHidden()
        } label: {
            VStack(alignment: alignment, spacing: 6) {
                Text(title)
                    .font(FlightyTheme.trackedLabelFont)
                    .tracking(1.2)
                    .foregroundStyle(Color.paper.opacity(0.45))
                // Code then chevron on both sides so the disclose control always sits on the right.
                HStack(spacing: 6) {
                    Text(code)
                        .font(FlightyTheme.stationCodeFont(hero: true))
                        .foregroundStyle(Color.paper)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.lime)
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

    private func stationOptions(excluding excludeCode: String, scope: StationMenuScope) -> [GOStation] {
        var list = stationCatalog.stations
        switch scope {
        case .lineFiltered(let lineCode):
            if let lineCode {
                list = list.filter { $0.lines.contains(lineCode) }
            }
        case .corridorLine(let lineCode, let fromStation):
            if let lineCode {
                list = list.filter { $0.lines.contains(lineCode) }
            } else {
                let fromLines = Set(fromStation.lines)
                list = list.filter { !Set($0.lines).isDisjoint(with: fromLines) }
            }
        }
        list = list.filter { $0.stopCode != excludeCode }
        return list.sorted { lhs, rhs in
            if lhs.stopCode == "UN" { return true }
            if rhs.stopCode == "UN" { return false }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }
}

/// Full-name GO line picker — defaults to All lines.
private struct ScheduleLineDropdown: View {
    enum Style {
        /// Toolbar chip — hugs label width (Trips nav bar, trailing).
        case compact
        /// Full-width row inside a panel (iPad route control).
        case panel
    }

    private static let allLinesTag = "ALL"

    let selectedLineCode: String?
    let onSelectAll: () -> Void
    let onSelectLine: (GOLine) -> Void
    var style: Style = .panel

    private var selectedLine: GOLine? {
        GOLine.find(code: selectedLineCode)
    }

    private var accentColor: Color {
        selectedLine.map { Color(hex: $0.color) } ?? Color.lime
    }

    private var lineLabel: String {
        selectedLine?.name ?? "All lines"
    }

    var body: some View {
        Menu {
            Picker("", selection: Binding(
                get: { selectedLineCode ?? Self.allLinesTag },
                set: { newValue in
                    if newValue == Self.allLinesTag {
                        onSelectAll()
                    } else if let line = GOLine.find(code: newValue) {
                        onSelectLine(line)
                    }
                }
            )) {
                Text("All lines").tag(Self.allLinesTag)
                ForEach(GOLine.all, id: \.code) { line in
                    Text(line.name).tag(line.code)
                }
            }
            .labelsHidden()
        } label: {
            switch style {
            case .compact:
                HStack(spacing: 6) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 8, height: 8)
                    Text(lineLabel)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .allowsTightening(true)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.lime)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
                .fixedSize(horizontal: true, vertical: false)
            case .panel:
                HStack(spacing: 10) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 10, height: 10)

                    Text(lineLabel)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.paper)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.lime)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Train line")
        .accessibilityValue(lineLabel)
        .accessibilityHint("Choose a GO train line to filter departures")
    }
}

struct ServiceDatePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDate: Date
    let onSelect: (Date) -> Void

    init(selectedDate: Date, onSelect: @escaping (Date) -> Void) {
        _selectedDate = State(initialValue: selectedDate)
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                DatePicker(
                    "Service Date",
                    selection: $selectedDate,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(Color.lime)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .navigationTitle("Choose Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        onSelect(Calendar.current.startOfDay(for: selectedDate))
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .buttonStyle(.borderedProminent)
                    .tint(Color.lime)
                    .foregroundStyle(Color.ink)
                }
            }
        }
    }
}

// MARK: - Trip List
///
/// Hub carousel scrolls with trip cards. TODAY'S SERVICE pins via ScrollView section headers
/// so the bar stays fully opaque while trains scroll underneath.
struct TripDetailSelection: Identifiable, Hashable {
    let id: String
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation

    static func == (lhs: TripDetailSelection, rhs: TripDetailSelection) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct GoTripList: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel
    let trips:   [GoViewModel.GoTrip]
    let from:    GOStation
    let to:      GOStation
    let updated: Date?
    let routeFare: FareQuote?
    let serviceDate: Date
    var serviceDateNotice: String? = nil
    var scheduleLine: GOLine? = nil
    var hubAlerts: [ServiceAlert] = []
    var showsHubCarousel: Bool = false
    var isShowingCachedData: Bool = false
    var onOpenUnion: (() -> Void)? = nil
    var onOpenTracked: (() -> Void)? = nil
    var onShowTomorrow: (() -> Void)? = nil
    var onRefresh: (() async -> Void)? = nil
    @State private var now = Date()
    @State private var tripDetailSelection: TripDetailSelection?
    /// Hybrid list: show the first page immediately, then grow as the user scrolls.
    @State private var visibleCount = 10

    private let pageSize = 10

    /// Apply rail chip filter to trains on the active corridor.
    private var lineScopedTrips: [GoViewModel.GoTrip] {
        guard let lineCode = scheduleLine?.code else { return trips }
        return trips.filter { Self.matchesRailLine($0.lineCode, selected: lineCode) }
    }

    /// Drop departed / past trains so the list always opens on the next ride.
    private var activeTrips: [GoViewModel.GoTrip] {
        lineScopedTrips.filter { Self.isActiveTrip($0, now: now) }
    }

    private var displayedTrips: [GoViewModel.GoTrip] {
        Array(activeTrips.prefix(visibleCount))
    }

    /// Caption beside the count — singular when one trip remains.
    private var serviceHeaderCaption: String {
        let unitWord = activeTrips.count == 1 ? "train" : "trains"
        if Calendar.current.isDateInToday(serviceDate) {
            return "\(unitWord) left today"
        }
        let dateLabel = serviceDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return "\(unitWord) · \(dateLabel)"
    }

    private static func matchesRailLine(_ tripLineCode: String?, selected: String) -> Bool {
        let raw = tripLineCode?.uppercased() ?? ""
        let normalized = raw == "GT" ? "KI" : raw
        return normalized == selected || raw == selected
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                if showsHubCarousel, let onOpenUnion, let onOpenTracked {
                    TripsHubPageCarousel(
                        line: scheduleLine,
                        alerts: hubAlerts,
                        onOpenUnion: onOpenUnion,
                        onOpenTracked: onOpenTracked
                    )
                    .padding(.horizontal, FlightyTheme.horizontalPadding)
                }

                Section {
                    if isShowingCachedData {
                        OfflineScheduleBanner()
                            .padding(.horizontal, 16)
                            .padding(.bottom, 6)
                    }

                    if activeTrips.isEmpty, let notice = serviceDateNotice {
                        EndOfDayServiceListBanner(
                            message: notice,
                            onShowTomorrow: onShowTomorrow
                        )
                        .padding(.horizontal, 16)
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
                        .id(trip.id)
                        .onAppear {
                            loadMoreIfNeeded(currentIndex: index)
                        }
                    }
                } header: {
                    stickyServiceHeader
                }
            }
        }
        .refreshable {
            await onRefresh?()
        }
        .sheet(item: $tripDetailSelection) { selection in
            TripDetailView(trip: selection.trip, from: selection.from, to: selection.to)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .frame(maxHeight: .infinity)
        .background(Color.ink)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
        .onChange(of: trips.map(\.id).joined(separator: "|")) { _, _ in
            visibleCount = pageSize
        }
        .onAppear {
            openPendingTripDeepLinkIfNeeded()
        }
        .onChange(of: appShellNavigation.pendingTripDeepLink) { _, _ in
            openPendingTripDeepLinkIfNeeded()
        }
        .onChange(of: from.stopCode) { _, _ in
            openPendingTripDeepLinkIfNeeded()
        }
        .onChange(of: to.stopCode) { _, _ in
            openPendingTripDeepLinkIfNeeded()
        }
    }

    /// Opens Trip Detail when the user tapped a Live Activity for this corridor.
    private func openPendingTripDeepLinkIfNeeded() {
        guard let pending = appShellNavigation.pendingTripDeepLink else { return }
        guard let linkFrom = GOStation.station(forStopCode: pending.fromCode),
              let linkTo = GOStation.station(forStopCode: pending.toCode),
              linkFrom.stopCode != linkTo.stopCode else {
            return
        }

        let _ = appShellNavigation.consumePendingTripDeepLink()

        // Prefer a loaded list match; otherwise build a synthetic trip from the deep link.
        let matched = trips.first { trip in
            if let pendingTrip = pending.tripNumber, let tripNumber = trip.tripNumber {
                return LiveActivityTripUpdater.tripNumbersMatch(pendingTrip, tripNumber)
                    && abs(trip.departDate.timeIntervalSince(pending.departDate)) < 15 * 60
            }
            return abs(trip.departDate.timeIntervalSince(pending.departDate)) < 2 * 60
        }

        let trip = matched ?? GoViewModel.GoTrip(
            tripNumber: pending.tripNumber,
            lineCode: pending.lineCode,
            lineName: pending.lineName ?? GOLine.find(code: pending.lineCode)?.name,
            departDate: pending.departDate,
            arrivalDate: pending.arrivalDate,
            duration: deepLinkDurationLabel(from: pending.departDate, to: pending.arrivalDate),
            platform: deepLinkPlatformNumber(pending.platformText),
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: .onTime,
            statusDetail: nil,
            mode: .train,
            timelineStops: nil
        )

        tripDetailSelection = TripDetailSelection(
            id: "deeplink-\(trip.id)",
            trip: trip,
            from: linkFrom,
            to: linkTo
        )
    }

    private func deepLinkDurationLabel(from start: Date, to end: Date) -> String {
        let totalMinutes = max(1, Int(round(end.timeIntervalSince(start) / 60)))
        return FlightyTheme.durationLabel(minutes: totalMinutes)
    }

    private func deepLinkPlatformNumber(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw
            .replacingOccurrences(of: "Platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Scheduled platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Predicted platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Plat ", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Opaque bar that fully masks trip cards while pinned — matches alerts eyebrow style.
    private var stickyServiceHeader: some View {
        HStack(spacing: 8) {
            Text("\(activeTrips.count) \(serviceHeaderCaption)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.55))
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .accessibilityLabel("\(activeTrips.count) \(serviceHeaderCaption)")

            Spacer(minLength: 8)

            if let updated {
                Text("Updated \(relativeUpdatedText(from: updated, now: now))")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.paper.opacity(0.55))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.ink)
        .textCase(nil)
    }

    /// Boarding stays visible; recently departed trains stay until arrival or grace elapses.
    static let boardingVisibilityGrace: TimeInterval = 20 * 60

    static func isActiveTrip(_ trip: GoViewModel.GoTrip, now: Date) -> Bool {
        if trip.status == .cancelled { return false }
        if trip.status == .boarding { return true }
        if trip.arrivalDate <= now { return false }
        if trip.departDate > now { return true }
        return now.timeIntervalSince(trip.departDate) <= boardingVisibilityGrace
    }

    private func loadMoreIfNeeded(currentIndex: Int) {
        guard currentIndex >= displayedTrips.count - 2 else { return }
        guard visibleCount < activeTrips.count else { return }
        visibleCount = min(activeTrips.count, visibleCount + pageSize)
    }

    private func relativeUpdatedText(from updated: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(updated)))
        if seconds < 60 { return "\(seconds)s ago" }

        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }

        let hours = minutes / 60
        let remMinutes = minutes % 60
        if remMinutes == 0 { return "\(hours)h ago" }
        return "\(hours)h \(remMinutes)m ago"
    }
}

private extension ServiceAlert {
    func applies(to trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> Bool {
        if let tripNumber = trip.tripNumber,
           trips?.contains(where: { $0.number == tripNumber }) == true {
            return true
        }

        let lineTokens = [
            trip.lineCode,
            normalizedLineCode(trip.lineCode),
            trip.lineName,
        ]
        .compactMap { $0?.lowercased() }
        .filter { !$0.isEmpty }

        let alertLineCodes = lines?
            .compactMap(\.code)
            .map { normalizedLineCode($0).lowercased() } ?? []
        if !Set(alertLineCodes).intersection(Set(lineTokens)).isEmpty {
            return true
        }

        let affectedLinesText = affectedLines?.lowercased() ?? ""
        if lineTokens.contains(where: { affectedLinesText.contains($0) }) {
            return true
        }

        let routeCodes = Set([
            from.stopCode,
            to.stopCode,
            normalizedStopCode(from.stopCode),
            normalizedStopCode(to.stopCode),
        ].map { $0.lowercased() })

        let affectedStopCodes = stops?
            .compactMap(\.code)
            .flatMap { [$0, normalizedStopCode($0)] }
            .map { $0.lowercased() } ?? []

        return !routeCodes.intersection(Set(affectedStopCodes)).isEmpty
    }

    func applies(toLineCode lineCode: String?, lineName: String?, from: GOStation, to: GOStation) -> Bool {
        let lineTokens = [
            lineCode,
            normalizedLineCode(lineCode),
            lineName,
        ]
        .compactMap { $0?.lowercased() }
        .filter { !$0.isEmpty }

        let alertLineCodes = lines?
            .compactMap(\.code)
            .map { normalizedLineCode($0).lowercased() } ?? []
        if !Set(alertLineCodes).intersection(Set(lineTokens)).isEmpty {
            return true
        }

        let affectedLinesText = affectedLines?.lowercased() ?? ""
        if lineTokens.contains(where: { affectedLinesText.contains($0) }) {
            return true
        }

        let routeCodes = Set([
            from.stopCode,
            to.stopCode,
            normalizedStopCode(from.stopCode),
            normalizedStopCode(to.stopCode),
        ].map { $0.lowercased() })

        let affectedStopCodes = stops?
            .compactMap(\.code)
            .flatMap { [$0, normalizedStopCode($0)] }
            .map { $0.lowercased() } ?? []

        return !routeCodes.intersection(Set(affectedStopCodes)).isEmpty
    }

    private func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    private func normalizedStopCode(_ code: String) -> String {
        GOStation.scheduleStopCode(for: code)
    }
}


// MARK: - Hub carousel (Union Now + line alerts)
///
/// Full-width cards in a horizontal paging scroll. Pages: Live Board (+ active tracking when live),
/// optional line alerts.
private struct TripsHubUnionStack: View {
    let onOpenUnion: () -> Void
    let onOpenTracked: () -> Void

    @ObservedObject private var tracker = TrainTrackingManager.shared

    private var showsTrackingCard: Bool {
        tracker.isTracking && tracker.activeTrackingPayload != nil
    }

    var body: some View {
        VStack(spacing: 10) {
            Button(action: onOpenUnion) {
                UnionNowHubCard(compact: showsTrackingCard)
            }
            .buttonStyle(.plain)

            if let payload = tracker.activeTrackingPayload, tracker.isTracking {
                Button(action: onOpenTracked) {
                    TrackingNowHubCard(
                        payload: payload,
                        motionLabel: tracker.motionLabel,
                        isInMotion: tracker.isInMotion
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct TripsHubPageCarousel: View {
    let line: GOLine?
    let alerts: [ServiceAlert]
    let onOpenUnion: () -> Void
    let onOpenTracked: () -> Void

    @State private var activePage: Int? = 0
    @State private var alertsExpanded = false

    private enum HubPage: Int, Hashable {
        case union = 0
        case alerts = 1
    }

    private var pages: [HubPage] {
        var result: [HubPage] = [.union]
        if !alerts.isEmpty { result.append(.alerts) }
        return result
    }

    private var pageCount: Int { pages.count }

    var body: some View {
        VStack(spacing: 10) {
            if pageCount == 1 {
                TripsHubUnionStack(
                    onOpenUnion: onOpenUnion,
                    onOpenTracked: onOpenTracked
                )
            } else {
                pagingCards
                HubPageIndicator(pageCount: pageCount, activePage: resolvedActiveIndex)
            }
        }
        .onChange(of: pageCount) { _, _ in
            activePage = pages.first?.rawValue ?? 0
            alertsExpanded = false
        }
        .task(id: pageCount) {
            guard pageCount > 1 else { return }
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

    private var pagingCards: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(pages, id: \.self) { page in
                    Group {
                        switch page {
                        case .union:
                            TripsHubUnionStack(
                                onOpenUnion: onOpenUnion,
                                onOpenTracked: onOpenTracked
                            )
                        case .alerts:
                            RouteLineAlertsCard(
                                line: line,
                                alerts: alerts,
                                onExpandedChange: { expanded in
                                    alertsExpanded = expanded
                                }
                            )
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .containerRelativeFrame(.horizontal)
                    .id(page.rawValue)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $activePage)
    }
}

/// Inline end-of-day notice above an empty trip list.
private struct EndOfDayServiceListBanner: View {
    let message: String
    var onShowTomorrow: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.lime)
                Text("End of rail service")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.paper.opacity(0.55))
            }

            Text(message)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.paper)
                .fixedSize(horizontal: false, vertical: true)

            if let onShowTomorrow {
                Button(action: onShowTomorrow) {
                    Text("Show tomorrow's trains")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color.lime, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct HubPageIndicator: View {
    let pageCount: Int
    let activePage: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<pageCount, id: \.self) { index in
                Circle()
                    .fill(index == activePage ? Color.lime : Color.paper.opacity(0.25))
                    .frame(width: 6, height: 6)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: activePage)
    }
}

private struct RouteLineAlertsCard: View {
    let line: GOLine?
    let alerts: [ServiceAlert]
    var onExpandedChange: ((Bool) -> Void)? = nil
    @State private var isExpanded = false

    private var headline: ServiceAlert? { alerts.first }
    private var extraAlerts: [ServiceAlert] { Array(alerts.dropFirst()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                toggleExpanded()
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.orange)

                        Text(headerTitle)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.paper.opacity(0.55))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        Spacer(minLength: 8)

                        Text(updatesSubtitle)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.paper.opacity(0.55))
                            .layoutPriority(1)
                    }

                    // Match Live board’s white title (15pt) so carousel pages share one scale.
                    Text(headline?.alertTitle ?? "Service alert")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.paper)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    let headlineTags = stationTags(for: headline)
                    if !headlineTags.isEmpty {
                        stationTagRow(headlineTags)
                    }
                }
            }
            .buttonStyle(.plain)

            if isExpanded {
                ScrollView(.vertical, showsIndicators: true) {
                    expandedBody
                }
                .frame(maxHeight: 280)
            }

            Button {
                toggleExpanded()
            } label: {
                Text(isExpanded ? "Show less" : "Show more")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.lime)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(headerTitle)
        .accessibilityValue("\(headline?.alertTitle ?? "Service alert"). \(updatesSubtitle)")
        .accessibilityHint(isExpanded ? "Double tap to show less" : "Double tap to show more")
        .accessibilityAddTraits(.isButton)
    }

    private func toggleExpanded() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            isExpanded.toggle()
            onExpandedChange?(isExpanded)
        }
    }

    @ViewBuilder
    private var expandedBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let detail = headline?.alertDescription, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.paper.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(extraAlerts) { alert in
                VStack(alignment: .leading, spacing: 6) {
                    Divider().overlay(Color.paper.opacity(0.12))
                    Text(alert.alertTitle ?? "Service alert")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.paper)
                    let alertTags = stationTags(for: alert)
                    if !alertTags.isEmpty {
                        stationTagRow(alertTags)
                    }
                    if let detail = alert.alertDescription, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.paper.opacity(0.7))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var headerTitle: String {
        if let line {
            return "\(line.name) line alerts"
        }
        return "Line alerts"
    }

    private var updatesSubtitle: String {
        let count = alerts.count
        return count == 1 ? "1 update" : "\(count) updates"
    }

    private func stationTags(for alert: ServiceAlert?) -> [String] {
        guard let stops = alert?.stops, !stops.isEmpty else { return [] }
        return stops.compactMap { stop in
            if let name = stop.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return name
            }
            if let code = stop.code,
               let station = GOStation.station(forStopCode: code) {
                return station.displayName
            }
            return stop.code
        }
    }

    private func stationTagRow(_ tags: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    Text(tag)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.paper, in: Capsule())
                }
            }
        }
    }
}

// MARK: - Trip Card
// MARK: - Trip Card
struct GoTripCard: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to:   GOStation
    let routeFare: FareQuote?
    let allowsExpansion: Bool
    var isHero: Bool = false
    var onOpenTripDetail: (() -> Void)? = nil

    @State private var isExpanded = false
    @State private var customReminderMinutes = 20
    @State private var isShowingCustomReminderSheet = false
    @State private var isShowingReminderActionSheet = false
    @State private var reminderToast: ReminderToast?
    @State private var now = Date()
    @StateObject private var timelineLoader = GoTripTimelineLoader()

    var lineColor: Color {
        if trip.lineCode == UPExpressBrand.routeID {
            return Color.upBlue
        }
        if trip.mode == .bus {
            // Neutral bus accent — buses are not tied to a GO rail line color.
            return Color.paper.opacity(0.35)
        }
        return Color(hex: GOLine.find(code: trip.lineCode)?.color ?? "#00853F")
    }

    private var cardSurfaceColor: Color {
        Color.elevatedInk
    }

    private var cardPrimaryTextColor: Color {
        Color.paper.opacity(isDeparted ? 0.66 : 1)
    }

    private var cardSecondaryTextColor: Color {
        Color.paper.opacity(isDeparted ? 0.48 : 0.82)
    }

    private var cardMutedTextColor: Color {
        Color.paper.opacity(isDeparted ? 0.44 : 0.68)
    }

    private var cardRailColor: Color {
        Color.paper.opacity(isDeparted ? 0.26 : 0.42)
    }

    private var isDeparted: Bool {
        trip.status == .departed
    }

    private var canCreateReminder: Bool {
        trip.status != .departed && trip.status != .cancelled && trip.departDate > Date()
    }

    private var hasPlatformAccess: Bool {
        ProFeatureGate.hasPlatformAccess(entitlementManager)
    }

    private var hasConfirmedPlatform: Bool {
        hasPlatformAccess && trip.platform.map { !$0.isEmpty } == true
    }

    private var hasLikelyPlatform: Bool {
        hasPlatformAccess && trip.likelyPlatform.map { !$0.isEmpty } == true
    }

    private var platformText: String {
        ProFeatureGate.platformBadgeText(
            for: trip,
            hasPlatformAccess: hasPlatformAccess
        )
    }

    private var platformBadgeColor: Color {
        if trip.status == .departed {
            return Color.paper.opacity(0.12)
        }
        if !hasPlatformAccess, trip.mode == .train, trip.lineCode != UPExpressBrand.routeID {
            return Color.paper.opacity(0.12)
        }
        if hasConfirmedPlatform {
            return Color.lime
        }
        if hasLikelyPlatform {
            return Color.lime.opacity(0.88)
        }
        return Color.paper.opacity(0.16)
    }

    private var platformBadgeTextColor: Color {
        if trip.status == .departed {
            return Color.paper.opacity(0.72)
        }
        if !hasPlatformAccess, trip.mode == .train, trip.lineCode != UPExpressBrand.routeID {
            return Color.paper.opacity(0.82)
        }
        if hasConfirmedPlatform || hasLikelyPlatform {
            return Color.contrastTextOnLime
        }
        return Color.paper
    }

    private var platformStatusText: String? {
        nil
    }

    private var expressBadgeText: String? {
        trip.isExpress ? "Express" : nil
    }

    private var bottomNoteText: String? {
        trip.isLastTrainToday ? "Last train today" : nil
    }

    private var reminderPayload: TripReminderPayload {
        let codes = timelineStops.map(\.code).filter { !$0.isEmpty }
        return TripReminderPayload(
            id: trip.id,
            routeLabel: "\(compactStationName(from)) → \(compactStationName(to))",
            fromCode: from.stopCode,
            toCode: to.stopCode,
            fromName: from.displayName,
            toName: to.displayName,
            departureDate: trip.departDate,
            arrivalDate: trip.arrivalDate,
            lineName: trip.lineName ?? GOLine.find(code: trip.lineCode)?.name ?? "GO Service",
            lineCode: trip.lineCode,
            tripNumber: trip.tripNumber,
            platformText: reminderPlatformText,
            statusLabel: trip.status.label,
            statusDetail: trip.statusDetail,
            mode: "train",
            stopCodes: codes.count >= 2 ? codes : [from.stopCode, to.stopCode]
        )
    }

    private var reminderPlatformText: String? {
        ProFeatureGate.platformTextForPayload(
            platform: trip.platform,
            likelyPlatform: trip.likelyPlatform,
            hasPlatformAccess: hasPlatformAccess
        )
    }

    private var countdownText: String {
        let seconds = trip.departDate.timeIntervalSinceNow
        if seconds <= 0 { return "Now" }
        let totalMinutes = Int(ceil(seconds / 60))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours == 0 {
            return totalMinutes == 1 ? "in 1min" : "in \(totalMinutes)mins"
        }

        if minutes == 0 {
            return hours == 1 ? "in 1hr" : "in \(hours)hrs"
        }

        let hourText = hours == 1 ? "1hr" : "\(hours)hrs"
        let minuteText = minutes == 1 ? "1min" : "\(minutes)mins"
        return "in \(hourText) \(minuteText)"
    }

    private var centerLabelText: String {
        switch trip.status {
        case .boarding:
            return "Boarding"
        case .departed:
            return ""
        case .cancelled:
            return "Cancelled"
        case .delayed, .onTime, .early, .scheduled:
            return isHero
                ? FlightyTheme.countdownPhrase(until: trip.departDate, now: now)
                : countdownText
        }
    }

    private var centerLabelColor: Color {
        switch trip.status {
        case .boarding:
            return .white
        case .departed:
            return cardMutedTextColor
        case .cancelled:
            return Color(hex: "#FFD6D6")
        case .delayed, .onTime, .early, .scheduled:
            return isHero ? Color.lime : cardSecondaryTextColor
        }
    }

    /// Maps-style clock tint: light orange when delayed, red when cancelled.
    private var departTimeColor: Color {
        switch trip.status {
        case .delayed: return Color(hex: "#FFB020")
        case .cancelled: return Color(hex: "#FF6B4A")
        default: return cardSecondaryTextColor
        }
    }

    private var statusUnderTimeColor: Color {
        switch trip.status {
        case .delayed: return Color(hex: "#FFB020")
        case .cancelled: return Color(hex: "#FF6B4A")
        case .early: return Color.lime.opacity(0.9)
        default: return Color.paper.opacity(0.45)
        }
    }

    private var statusUnderTimeLabel: String {
        trip.status.statusUnderTimeLabel(detail: trip.statusDetail)
    }

    private var rideSummaryText: String {
        let stopCount = timelineStops.isEmpty ? nil : timelineStops.count
        return FlightyTheme.rideSummary(stopCount: stopCount, duration: trip.duration)
    }

    private var timelineStops: [GoViewModel.TimelineStop] {
        if !timelineLoader.stops.isEmpty {
            return timelineLoader.stops
        }
        return trip.timelineStops ?? []
    }

    private var lastPassedTimelineIndex: Int? {
        timelineStops.lastIndex(where: { $0.isPassed || $0.time <= now })
    }

    private var approachingTimelineIndex: Int? {
        guard let lastPassedTimelineIndex else { return timelineStops.isEmpty ? nil : 0 }
        let nextIndex = lastPassedTimelineIndex + 1
        return nextIndex < timelineStops.count ? nextIndex : nil
    }

    var body: some View {
        // One card, one background: header stays put and the schedule simply
        // increases this VStack's height — same expand model as the alerts card.
        VStack(spacing: 0) {
            Button {
                guard allowsExpansion else { return }
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    isExpanded.toggle()
                }
            } label: {
                // Full header bounds must be tappable — not only the text glyphs.
                tripHeader
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isDeparted ? 0.72 : 1)
            .accessibilityHint(allowsExpansion ? (isExpanded ? "Collapses the full schedule" : "Expands the full schedule") : "")

            if isExpanded {
                fullScheduleSection
            }
        }
        .background(cardSurfaceColor, in: RoundedRectangle(cornerRadius: FlightyTheme.cardRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: FlightyTheme.cardRadius, style: .continuous))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(.black.opacity(0.12))
                .frame(height: 1)
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: isExpanded)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilitySummary)
        .overlay(alignment: .bottom) {
            if let reminderToast {
                ReminderToastView(toast: reminderToast)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                    .transition(.opacity)
            }
        }
        .contextMenu {
            Button {
                Task {
                    await addToCalendar()
                }
            } label: {
                Label("Add to Calendar", systemImage: "calendar.badge.plus")
            }

            Divider()

            ForEach(ReminderLeadTime.allCases, id: \.id) { leadTime in
                Button {
                    Task {
                        await scheduleReminder(leadTime)
                    }
                } label: {
                    Label("Remind me \(leadTime.label) before departure", systemImage: "bell.badge")
                }
            }

            Button {
                customReminderMinutes = 20
                isShowingCustomReminderSheet = true
            } label: {
                Label("Custom time", systemImage: "clock.badge")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                isShowingReminderActionSheet = true
            } label: {
                Label("Remind me", systemImage: "bell.badge")
            }
            .tint(Color.lime)
        }
        .sheet(isPresented: $isShowingCustomReminderSheet) {
            CustomReminderSheet(minutesBeforeDeparture: $customReminderMinutes) {
                Task {
                    if await scheduleReminder(.custom(customReminderMinutes)) {
                        isShowingCustomReminderSheet = false
                    }
                }
            }
            .presentationDetents([.height(430), .medium])
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Remind me", isPresented: $isShowingReminderActionSheet, titleVisibility: .visible) {
            Button("5 minutes before departure") {
                Task {
                    await scheduleReminder(.fiveMinutes)
                }
            }

            Button("15 minutes before departure") {
                Task {
                    await scheduleReminder(.fifteenMinutes)
                }
            }

            Button("30 minutes before departure") {
                Task {
                    await scheduleReminder(.thirtyMinutes)
                }
            }

            Button("Cancel", role: .cancel) { }
        }
        .task(id: isExpanded) {
            guard allowsExpansion else { return }
            guard isExpanded else { return }
            await timelineLoader.loadIfNeeded(for: trip, from: from, to: to)
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
    }

    /// Collapsed trip face: codes, countdown, platform. Tapping this grows the card.
    private var tripHeader: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(lineColor)
                .frame(width: 8)

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(from.stopCode)
                        .font(FlightyTheme.stationCodeFont(hero: isHero))
                        .foregroundColor(cardPrimaryTextColor)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    Text(trip.departDate.formattedTransitTime(using: settings.timeFormat))
                        .font(.system(size: isHero ? 15 : 13, weight: .medium))
                        .foregroundColor(departTimeColor)
                    Text(statusUnderTimeLabel)
                        .font(.system(size: isHero ? 11 : 10, weight: .semibold))
                        .foregroundColor(statusUnderTimeColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(minWidth: 72, alignment: .leading)

                VStack(spacing: 8) {
                    // UP Express has no platforms — omit the useless center chip.
                    if trip.lineCode != UPExpressBrand.routeID {
                        Group {
                            if hasPlatformAccess {
                                Text(platformText)
                            } else {
                                Button {
                                    entitlementManager.presentPaywall(source: .platformNumbers, bypassSessionLimit: true)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 8, weight: .bold))
                                        Text(platformText)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(hasPlatformAccess ? Color.contrastTextOnLime : Color.paper.opacity(0.82))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(hasPlatformAccess ? Color.lime : Color.paper.opacity(0.12))
                        .clipShape(Capsule())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    }

                    Text(centerLabelText)
                        .font(.system(size: isHero ? 22 : 11, weight: isHero ? .light : .semibold))
                        .foregroundColor(centerLabelColor)
                        .lineLimit(1)
                        .contentTransition(.numericText())

                    Text(rideSummaryText)
                        .font(.system(size: isHero ? 11 : 10, weight: .medium))
                        .foregroundStyle(Color.paper.opacity(0.45))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    if let expressBadgeText {
                        Text(expressBadgeText)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(Color.paper)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.elevatedInk)
                            .overlay(Capsule().stroke(Color.paper.opacity(0.12), lineWidth: 1))
                            .clipShape(Capsule())
                    }
                    if let bottomNoteText {
                        Text(bottomNoteText)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(Color.contrastTextOnLime)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.lime.opacity(0.92))
                            .clipShape(Capsule())
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .trailing, spacing: 4) {
                    Text(to.stopCode)
                        .font(FlightyTheme.stationCodeFont(hero: isHero))
                        .foregroundColor(cardPrimaryTextColor)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    Text(trip.arrivalDate.formattedTransitTime(using: settings.timeFormat))
                        .font(.system(size: isHero ? 15 : 13, weight: .medium))
                        .foregroundColor(cardSecondaryTextColor)
                }
                .frame(minWidth: 72, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// Extra height below the header — trip-details CTA, then stop spine.
    private var fullScheduleSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
                .overlay(Color.paper.opacity(0.12))
                .padding(.horizontal, 16)

            HStack(alignment: .top, spacing: 10) {
                Button {
                    onOpenTripDetail?()
                } label: {
                    Text("Trip details")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.contrastTextOnLime)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.lime, in: Capsule())
                }
                .buttonStyle(.plain)

                // Tracking uses train ServiceataGlance for GO; UP uses GTFS-RT VehiclePosition.
                if trip.mode != .bus {
                    TrackTrainButton(payload: reminderPayload, size: 44)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 8)

            Text("FULL SCHEDULE")
                .font(.system(size: 11, weight: .medium))
                .tracking(1.2)
                .foregroundColor(Color.paper.opacity(0.45))
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 8)

            if timelineLoader.isLoading && timelineStops.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(Color.lime)
                    Text("Loading trip stops…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            } else if let error = timelineLoader.error, timelineStops.isEmpty {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
            } else {
                ForEach(Array(timelineStops.enumerated()), id: \.element.id) { idx, stop in
                    let hasPassed = stop.isPassed || stop.time <= now
                    StopTimelineRow(
                        name:     stop.name,
                        time:     stop.time.formattedTransitTime(using: settings.timeFormat),
                        scheduledTime: stop.showsScheduledAndActual
                            ? stop.scheduledTime?.formattedTransitTime(using: settings.timeFormat)
                            : nil,
                        actualTime: stop.showsScheduledAndActual
                            ? stop.actualTime?.formattedTransitTime(using: settings.timeFormat)
                            : nil,
                        passed:   hasPassed,
                        isApproaching: idx == approachingTimelineIndex && !hasPassed,
                        topSegmentActive: idx > 0 && isTimelineSegmentActive(leadingIndex: idx - 1),
                        bottomSegmentActive: idx < timelineStops.count - 1 && isTimelineSegmentActive(leadingIndex: idx),
                        lineColor: lineColor,
                        isFirst:  idx == 0,
                        isLast:   idx == timelineStops.count - 1
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 16)
    }

    private var accessibilitySummary: String {
        return "Train \(trip.lineCode ?? trip.lineName ?? "GO"), departs \(trip.departDate.formattedTransitTime(using: settings.timeFormat)) from \(from.displayName), arrives \(trip.arrivalDate.formattedTransitTime(using: settings.timeFormat)) at \(to.displayName), status \(trip.status.label)."
    }

    private func compactStationName(_ station: GOStation) -> String {
        station.name
            .replacingOccurrences(of: " Station", with: "")
            .replacingOccurrences(of: " Innovation District", with: "")
            .replacingOccurrences(of: " GO", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @MainActor
    private func scheduleReminder(_ leadTime: ReminderLeadTime) async -> Bool {
        do {
            let message = try await ReminderManager.shared.scheduleReminder(for: reminderPayload, leadTime: leadTime)
            showToast(message, style: .success)
            return true
        } catch {
            if let reminderError = error as? ReminderError, reminderError == .premiumRequired {
                entitlementManager.presentPaywall(source: .reminders)
            }
            showToast(error.localizedDescription, style: .error)
            return false
        }
    }

    @MainActor
    private func addToCalendar() async {
        do {
            let message = try await CalendarManager.shared.addDepartureEvent(for: reminderPayload)
            showToast(message, style: .success)
        } catch {
            showToast(error.localizedDescription, style: .error)
        }
    }

    @MainActor
    private func showToast(_ message: String, style: ReminderToast.Style) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.88)) {
            reminderToast = ReminderToast(message: message, style: style)
        }

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            guard reminderToast?.message == message else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                reminderToast = nil
            }
        }
    }

    private func isTimelineSegmentActive(leadingIndex: Int) -> Bool {
        guard let lastPassedTimelineIndex else { return false }
        return leadingIndex <= lastPassedTimelineIndex
    }

    private func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }
}

struct ReminderToastView: View {
    let toast: ReminderToast

    private var backgroundColor: Color {
        switch toast.style {
        case .success:
            return Color.lime
        case .error:
            return Color.black.opacity(0.85)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.style == .success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 12, weight: .bold))
            Text(toast.message)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(2)
        }
        .foregroundStyle(toast.style == .success ? Color.ink : Color.paper)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(backgroundColor)
        .clipShape(Capsule())
        .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)
    }
}

private struct PulsingBadgeText: View {
    let text: String
    @State private var isPulsing = false

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.lime)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.lime.opacity(0.12))
            .clipShape(Capsule())
            .scaleEffect(isPulsing ? 1.04 : 0.98)
            .opacity(isPulsing ? 1 : 0.72)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    isPulsing = true
                }
            }
    }
}

struct CustomReminderSheet: View {
    @Binding var minutesBeforeDeparture: Int
    let onConfirm: () -> Void

    @Environment(\.dismiss) private var dismiss

    private let quickPicks = [5, 10, 15, 20, 30, 45, 60]
    private let quickPickColumns = [
        GridItem(.adaptive(minimum: 72), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    reminderTimeCard
                    quickPickSection
                }
                .padding(.bottom, 2)
            }

            Button {
                onConfirm()
            } label: {
                Label("Set Reminder", systemImage: "bell.badge.fill")
                    .font(.system(size: 17, weight: .black, design: .rounded))
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.ink)
            .background(Color.lime)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityHint("Schedules a reminder \(minutesBeforeDeparture) minutes before departure.")
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 18)
        .background(Color.elevatedInk)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Custom reminder")
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                Text("Choose when to get notified before this train leaves.")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .black))
                    .frame(width: 40, height: 40)
                    .background(Color(UIColor.secondarySystemBackground))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Cancel custom reminder")
        }
    }

    private var reminderTimeCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(minutesBeforeDeparture)")
                        .font(.system(size: 48, weight: .black, design: .rounded))
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())

                    Text("minutes before")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                Image(systemName: "bell.and.waves.left.and.right.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Color.lime)
                    .frame(width: 58, height: 58)
                    .background(Color.lime.opacity(0.11))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            HStack(spacing: 12) {
                adjustButton(systemImage: "minus", delta: -5, label: "Decrease reminder time")

                Text("Adjust by 5 min")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)

                adjustButton(systemImage: "plus", delta: 5, label: "Increase reminder time")
            }
        }
        .padding(18)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var quickPickSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick picks")
                .font(.system(size: 13, weight: .black, design: .monospaced))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: quickPickColumns, alignment: .leading, spacing: 8) {
                ForEach(quickPicks, id: \.self) { minutes in
                    let isSelected = minutesBeforeDeparture == minutes
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            minutesBeforeDeparture = minutes
                        }
                    } label: {
                        Text("\(minutes)m")
                            .font(.system(size: 14, weight: .black, design: .rounded))
                            .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(isSelected ? Color.ink : Color.lime)
                    .background(isSelected ? Color.lime : Color.lime.opacity(0.09))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("\(minutes) minutes before departure")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private func adjustButton(systemImage: String, delta: Int, label: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                minutesBeforeDeparture = min(180, max(1, minutesBeforeDeparture + delta))
            }
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .black))
                .frame(width: 54, height: 44)
                .background(Color.elevatedInk)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel(label)
        .accessibilityValue("\(minutesBeforeDeparture) minutes before departure")
    }
}

// MARK: - Favorite Routes Sheet
struct FavoriteRoutesSheet: View {
    @Binding var favoriteRouteKeys: [String]
    @Binding var recentRouteKeys: [String]
    let selectedRouteKey: String
    var isReadOnly = false
    let onSelectRoute: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss

    private func parseRoutes(from keys: [String]) -> [(key: String, from: GOStation, to: GOStation)] {
        keys.compactMap { key in
            let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2,
                  let from = GOStation.station(forStopCode: parts[0]),
                  let to = GOStation.station(forStopCode: parts[1]) else { return nil }
            return (key: key, from: from, to: to)
        }
    }

    private var favoriteRoutes: [(key: String, from: GOStation, to: GOStation)] {
        parseRoutes(from: favoriteRouteKeys)
    }

    private var recentRoutes: [(key: String, from: GOStation, to: GOStation)] {
        parseRoutes(from: recentRouteKeys.filter { !favoriteRouteKeys.contains($0) })
    }

    var body: some View {
        NavigationStack {
            List {
                if favoriteRoutes.isEmpty && recentRoutes.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 28))
                            .foregroundColor(.secondary)
                        Text("No saved routes yet")
                            .font(.headline)
                        Text("Browse a route and it will appear here. Favorite any route to pin it at the top.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowSeparator(.hidden)
                }

                if !favoriteRoutes.isEmpty {
                    Section("Favorite Routes") {
                        ForEach(favoriteRoutes, id: \.key) { route in
                            RouteSheetRow(
                                route: route,
                                selectedRouteKey: selectedRouteKey,
                                isFavorite: true
                            ) {
                                onSelectRoute(route.from.stopCode, route.to.stopCode)
                                dismiss()
                            }
                            .swipeActions(edge: .trailing) {
                                if !isReadOnly {
                                    Button(role: .destructive) {
                                        favoriteRouteKeys.removeAll { $0 == route.key }
                                    } label: {
                                        Label("Unfavorite", systemImage: "heart.slash")
                                    }
                                }
                            }
                        }
                    }
                }

                if !recentRoutes.isEmpty {
                    Section("Recently Viewed") {
                        ForEach(recentRoutes, id: \.key) { route in
                            RouteSheetRow(
                                route: route,
                                selectedRouteKey: selectedRouteKey,
                                isFavorite: false
                            ) {
                                onSelectRoute(route.from.stopCode, route.to.stopCode)
                                dismiss()
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if !isReadOnly {
                                    Button {
                                        favoriteRouteKeys.removeAll { $0 == route.key }
                                        favoriteRouteKeys.insert(route.key, at: 0)
                                    } label: {
                                        Label("Favorite", systemImage: "heart")
                                    }
                                    .tint(.pink)

                                    Button(role: .destructive) {
                                        recentRouteKeys.removeAll { $0 == route.key }
                                    } label: {
                                        Label("Remove", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Routes")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct RouteSheetRow: View {
    let route: (key: String, from: GOStation, to: GOStation)
    let selectedRouteKey: String
    let isFavorite: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                Image(systemName: isFavorite ? "heart.fill" : "clock.arrow.circlepath")
                    .foregroundColor(isFavorite ? .pink : Color.lime)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(route.from.displayName) → \(route.to.displayName)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                    Text("Stops: \(route.from.stopCode) to \(route.to.stopCode)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if route.key == selectedRouteKey {
                    Text("Current")
                        .font(.caption2)
                        .foregroundColor(Color.lime)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Same Station Prompt
struct SameStationPrompt: View {
    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            InterwovenPathMark(lineColor: Color.lime)
                .frame(width: 96, height: 36)
            Text("Pick a trip")
                .font(.title3)
                .fontWeight(.bold)
                .foregroundStyle(Color.paper)
            Text("Tap FROM or TO above to set your stations.")
                .font(.body)
                .foregroundStyle(Color.paper.opacity(0.55))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Empty Trips View
struct EmptyTripsView: View {
    var searchActive: Bool = false
    var onClear: (() -> Void)? = nil
    var nextAvailableTrip: GoViewModel.GoTrip? = nil
    var destination: GOStation? = nil
    var timeFormat: AppSettings.TimeFormat = .twelveHour

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            if searchActive {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 52))
                    .foregroundStyle(Color.paper.opacity(0.45))
            } else {
                InterwovenPathMark(lineColor: Color.lime)
                    .frame(width: 96, height: 36)
            }
            Text(searchActive ? "No results" : "Pick a trip")
                .font(.headline)
                .foregroundStyle(Color.paper)
            Text(searchActive
                 ? "Try a different line or trip number"
                 : emptyMessage)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            if searchActive, let onClear {
                Button("Clear Search", action: onClear)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color.lime)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyMessage: String {
        guard let nextAvailableTrip, let destination else {
            return "No upcoming trips for this route.\nCheck back soon or try a different time."
        }

        let departTime = nextAvailableTrip.departDate.formattedTransitTime(using: timeFormat)
        return "No departures right now.\nNext train to \(destination.displayName) is at \(departTime)."
    }
}

// MARK: - Service Error View
struct ServiceErrorView: View {
    let message: String
    var onRetry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 52))
                .foregroundColor(.orange)
            Text("Live service unavailable")
                .font(.headline)
            Text(message)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            if let onRetry {
                Button(action: onRetry) {
                    Label("Retry", systemImage: "arrow.clockwise")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(Color.ink)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.lime)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Attempts to load departures again.")
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Pulse Dot
struct PulseDot: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.lime.opacity(0.3))
                .frame(width: pulse ? 14 : 8, height: pulse ? 14 : 8)
                .animation(.easeInOut(duration: 1).repeatForever(autoreverses: true), value: pulse)
            Circle()
                .fill(Color.lime)
                .frame(width: 8, height: 8)
        }
        .onAppear { pulse = true }
    }
}

// MARK: - Status Badge (shared with TripDetailView)
struct StatusBadge: View {
    let status: DepartureStatus
    var detail: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.icon)
                .font(.system(size: 8, weight: .bold))
                .frame(width: 10, alignment: .center)
            Text(status.label.uppercased())
                .font(.system(size: 8, weight: .bold, design: .monospaced))
            if let detail, !detail.isEmpty {
                Text("•")
                    .font(.system(size: 7, weight: .bold))
                Text(detail)
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
            }
        }
        .multilineTextAlignment(.center)
        .foregroundColor(status.color)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(status.color.opacity(0.12))
        .cornerRadius(5)
    }
}

// MARK: - Train Loading View (shared)
struct TrainLoadingView: View {
    var body: some View {
        List {
            HStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(width: 116, height: 12)
                Spacer()
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(width: 92, height: 12)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .redacted(reason: .placeholder)
            .shimmering()

            ForEach(0..<4, id: \.self) { _ in
                ScheduleTripSkeletonRow()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.ink)
    }
}

private struct ScheduleTripSkeletonRow: View {
    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(Color(UIColor.secondarySystemBackground))
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 8) {
                        skeletonBlock(width: 90, height: 22)
                        skeletonBlock(width: 72, height: 11)
                    }

                    VStack(spacing: 8) {
                        skeletonCapsule(width: 102, height: 20)
                        HStack(spacing: 6) {
                            skeletonLine(width: 48)
                            skeletonLine(width: 48)
                        }
                        skeletonBlock(width: 68, height: 10)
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
        .background(Color.elevatedInk)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.03), radius: 6, y: 2)
        .redacted(reason: .placeholder)
        .shimmering()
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

// MARK: - Liquid Glass Search Bar (shared)
struct LiquidGlassSearchBar: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isFocused ? Color.lime : Color.secondary)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isFocused)

            TextField("", text: $text, prompt:
                Text("Search lines, trip\u{00A0}#, destination\u{2026}")
                    .foregroundStyle(Color.secondary.opacity(0.7))
            )
            .focused($isFocused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)

            if !text.isEmpty {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { text = "" }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.secondary)
                        .font(.system(size: 17))
                }
                .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    isFocused ? Color.lime.opacity(0.55) : Color.clear,
                    lineWidth: 1.5
                )
                .animation(.easeInOut(duration: 0.2), value: isFocused)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 10, y: 4)
        .scaleEffect(isFocused ? 1.015 : 1)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: isFocused)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }
}

// MARK: - Station Picker Sheet (shared, used for both FROM and TO)
struct StationPickerSheet: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var stationCatalog = StationCatalog.shared
    let title:       String
    let currentCode: String             // currently selected stop code (shows checkmark)
    @ObservedObject var location: LocationManager
    var excludeCode: String? = nil      // optionally exclude one station (the other end)
    var lineScopeCode: String? = nil
    let onSelect:    (GOStation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var lineFilter: String? = nil
    @State private var searchText: String  = ""

    private var selectedLinePillID: String {
        lineFilter ?? "ALL"
    }

    private var preferredLineCode: String? {
        if let lineScopeCode {
            return lineScopeCode
        }

        guard let currentStation = GOStation.station(forStopCode: currentCode) else { return nil }

        if let excludeCode,
           let otherStation = GOStation.station(forStopCode: excludeCode) {
            let currentLines = Set(currentStation.lines)
            let otherLines = Set(otherStation.lines)
            let shared = currentLines.intersection(otherLines)
            if let sharedPreferred = GOLine.all.first(where: { shared.contains($0.code) })?.code {
                return sharedPreferred
            }
        }

        return GOLine.all.first(where: { currentStation.lines.contains($0.code) })?.code
    }

    var stations: [GOStation] {
        var list = scopedStations

        if !searchText.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(searchText) ||
                $0.stopCode.localizedCaseInsensitiveContains(searchText)
            }
        }

        // Always keep Union Station pinned to the top.
        if settings.preferNearbyStations, let userLoc = location.userLocation {
            return list.sorted { lhs, rhs in
                if lhs.stopCode == "UN" { return true }
                if rhs.stopCode == "UN" { return false }
                return lhs.distance(from: userLoc) < rhs.distance(from: userLoc)
            }
        }
        return list.sorted { lhs, rhs in
            if lhs.stopCode == "UN" { return true }
            if rhs.stopCode == "UN" { return false }
            return lhs.name < rhs.name
        }
    }

    /// Stations available under the active line scope / filter (ignores search).
    private var scopedStations: [GOStation] {
        let catalog = stationCatalog.stations
        let activeLineFilter = lineScopeCode ?? lineFilter
        return activeLineFilter.map { selectedLine in
            catalog.filter { $0.lines.contains(selectedLine) }
        } ?? catalog
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Button {
                    selectNearestStationNearMe()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Auto detect station near me")
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(Color.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .accessibilityHint("Selects the closest GO station using your location")

                if let lineScopeCode,
                   let scopedLine = GOLine.find(code: lineScopeCode) {
                    HStack(spacing: 10) {
                        Text(scopedLine.shortName)
                            .font(.system(size: 11, weight: .semibold, design: .default))
                            .foregroundStyle(Color.paper)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color(hex: scopedLine.color), in: Capsule())

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Showing \(scopedLine.name) stations")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.paper)
                            Text("Change the line filter from the Schedule screen to browse another corridor.")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.paper.opacity(0.55))
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.elevatedInk)
                    .overlay(alignment: .bottom) { Divider() }
                } else {
                    // Filter pills
                    ScrollViewReader { pillsProxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                StationLinePill(code: "All", label: "All Stations",
                                                color: Color.lime, isSelected: lineFilter == nil) {
                                    lineFilter = nil
                                }
                                .id("ALL")
                                ForEach(GOLine.all, id: \.code) { line in
                                    StationLinePill(
                                        code: line.code, label: line.name,
                                        color: Color(hex: line.color),
                                        isSelected: lineFilter == line.code
                                    ) {
                                        lineFilter = (lineFilter == line.code) ? nil : line.code
                                    }
                                    .id(line.code)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                        .onAppear {
                            scrollLinePillsToSelected(using: pillsProxy)
                        }
                        .onChange(of: lineFilter) { _, _ in
                            scrollLinePillsToSelected(using: pillsProxy)
                        }
                    }
                    .background(Color.elevatedInk)
                    .overlay(alignment: .bottom) { Divider() }
                }

                List(stations) { station in
                    StationPickerRow(
                        station:    station,
                        isSelected: station.stopCode == currentCode,
                        isNearest:  station.stopCode == location.nearestStation?.stopCode,
                        distance:   station.distanceString(from: location.userLocation)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onSelect(station)
                        dismiss()
                    }
                    .listRowBackground(Color.elevatedInk)
                    .listRowSeparatorTint(Color(UIColor.systemGray5))
                }
                .listStyle(.plain)
                .searchable(text: $searchText, prompt: "Search stations…")
            }
            .navigationTitle(title + " Station")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
        .onAppear {
            lineFilter = preferredLineCode
            if settings.preferNearbyStations || location.userLocation == nil {
                location.requestLocationIfNeeded()
            }
        }
        .onChange(of: currentCode) { _, _ in
            lineFilter = preferredLineCode
        }
        .onChange(of: excludeCode) { _, _ in
            lineFilter = preferredLineCode
        }
        .onChange(of: lineScopeCode) { _, _ in
            lineFilter = preferredLineCode
        }
    }

    /// Picks the closest station in the current line scope and dismisses the sheet.
    private func selectNearestStationNearMe() {
        location.requestLocationIfNeeded()

        let candidates = scopedStations.filter { station in
            guard let excludeCode else { return true }
            return station.stopCode != excludeCode
        }

        if let userLoc = location.userLocation,
           let nearest = candidates.min(by: { $0.distance(from: userLoc) < $1.distance(from: userLoc) }) {
            onSelect(nearest)
            dismiss()
            return
        }

        if let nearest = location.nearestStation,
           candidates.contains(where: { $0.stopCode == nearest.stopCode }) {
            onSelect(nearest)
            dismiss()
        }
    }

    private func scrollLinePillsToSelected(using proxy: ScrollViewProxy) {
        let target = selectedLinePillID
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(target, anchor: .center)
            }
        }
    }
}

// MARK: - Station Line Pill
struct StationLinePill: View {
    let code: String; let label: String; let color: Color
    let isSelected: Bool; let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if code != "All" {
                    Text(code)
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                }
                Text(code == "All" ? label : String(label.split(separator: " ").first ?? Substring(label)))
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundColor(isSelected ? .white : color)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(isSelected ? color : color.opacity(0.12))
            .clipShape(Capsule())
        }
    }
}

// MARK: - Station Picker Row
struct StationPickerRow: View {
    let station: GOStation; let isSelected: Bool
    let isNearest: Bool; let distance: String?

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(isSelected ? Color.lime : Color.lime.opacity(0.10))
                    .frame(width: 40, height: 40)
                Image(systemName: isSelected ? "checkmark" : "tram.fill")
                    .font(.system(size: isSelected ? 14 : 16))
                    .foregroundColor(isSelected ? Color.ink : Color.lime)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(station.displayName)
                        .font(.system(size: 15, weight: isSelected ? .bold : .semibold))
                        .foregroundColor(.primary)
                }
                HStack(spacing: 4) {
                    ForEach(station.lines, id: \.self) { code in
                        if let line = GOLine.find(code: code) {
                            Text(code)
                                .font(.system(size: 9, weight: .black, design: .monospaced))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color(hex: line.color))
                                .cornerRadius(3)
                        }
                    }
                    if isNearest {
                        HStack(spacing: 3) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text("Nearest")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundColor(Color.lime)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.lime.opacity(0.10))
                        .clipShape(Capsule())
                    }
                }
            }

            Spacer()

            if let dist = distance {
                Text(dist)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        let lineText = station.lines.isEmpty ? "" : ", lines \(station.lines.joined(separator: ", "))"
        let nearestText = isNearest ? ", nearest station" : ""
        let distanceText = distance.map { ", \($0) away" } ?? ""
        return "\(station.displayName)\(lineText)\(nearestText)\(distanceText)"
    }
}
