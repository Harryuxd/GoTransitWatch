//
//  ShellTripDetailView.swift
//  Go Transit-Tracker
//
//  Light (V2 shell) trip-detail screen. Reuses the existing `TripDetailViewModel`
//  data engine (live glance times, GPS, stops, fare, coach consist) but renders
//  it in the white look: `ShellTheme` tokens, SF Pro Rounded, GO line
//  badge, yellow platform chip, and `ShellStopSpine` (same as expanded list rows). Primary actions live in
//  a floating Liquid Glass bar; a floating glass close sits top-right — matching
//  the map controls + main sheet chrome.
//

import SwiftUI
import MapKit
import CoreLocation
import Combine
import PostHog

struct ShellTripDetailView: View {
    @State private var selectedTrip: GoViewModel.GoTrip
    @State private var revision = UUID()
    @State private var resumedSelection: JourneyDepartureSelection?
    @State private var verticalOffset: CGFloat = 0
    let from: GOStation
    let to: GOStation
    let focusServiceAlerts: Bool
    let addsToMyTrips: Bool

    init(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation, focusServiceAlerts: Bool = false,
         addsToMyTrips: Bool = false) {
        _selectedTrip = State(initialValue: trip)
        self.from = from
        self.to = to
        self.focusServiceAlerts = focusServiceAlerts
        self.addsToMyTrips = addsToMyTrips
    }

    var body: some View {
        ShellTripDetailContent(trip: selectedTrip, from: from, to: to, focusServiceAlerts: focusServiceAlerts,
                               addsToMyTrips: addsToMyTrips && resumedSelection == nil,
                               resumedSelection: resumedSelection, initialVerticalOffset: verticalOffset) { selection, offset in
            resumedSelection = selection
            verticalOffset = offset
            selectedTrip = selection.trip
            revision = UUID()
        }
        // Recreate live data, platform and fare loaders for the newly selected vehicles.
        .id(revision)
    }
}

private struct ShellTripDetailContent: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.shellPaneClose) private var paneClose
    @Environment(\.shellUsesClosedDuoTripControls) private var usesClosedDuoTripControls
    @Environment(\.openURL) private var openURL
    @Environment(\.shellPaneCloseOnLeadingEdge) private var closesOnLeadingEdge
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var viewModel: TripDetailViewModel
    @State private var isChangingMyTrips = false
    @State private var floatingActionBarHeight: CGFloat = 78
    @State private var now = Date()
    @State private var reminderToast: ReminderToast?
    @State private var supportMail: SupportMail?
    @State private var dataIssueReport: DataIssueReportContext?
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var trainMapCamera: MapCamera?
    @State private var isTripMapMounted = false
    @State private var mapMountTask: Task<Void, Never>?
    @State private var hasLoadedStops = false
    @State private var hasLoadedLive = false
    @State private var hasLoadedFare = false
    @State private var boardingPlatform: String?
    // Phased open (blank-sheet speed → content fills in):
    // 1) header + corridor card (immediate)
    // 2) stop spine + Where's My Train shell (~80ms)
    // 3) alerts, coach, stats, alternates (~1.2s after open)
    @State private var isStopSpineReady = false
    @State private var isSupplementalReady = false
    /// “More trains” runs a full-day Journey sweep — defer so the sheet stays draggable.
    @State private var isAlternatesReady = false
    private static let stopSpineRevealDelay: Duration = .milliseconds(80)
    private static let supplementalRevealDelay: Duration = .seconds(1.2)
    private static let alternatesRevealDelay: Duration = .seconds(4)
    /// Derived stop timeline + map pins are cached so the sheet's drag gesture
    /// isn't blocked re-running DateFormatter/GPS math on every body pass.
    @State private var derivedStops: [DerivedStop] = []
    @State private var derivedMapPins: [MapStopPin] = []
    @State private var lastDerivedMinute: Date = .distantPast
    /// Set from the More menu to scroll the sheet to a section (e.g. alternates).
    @State private var scrollTarget: String?
    @State private var stationDetailPoint: MapStationPoint?
    /// Tab to pre-select when opening the station sheet (e.g. from the status container).
    @State private var stationDetailInitialTab: StationDetailViewModel.Tab = .details
    /// Punctuality history for this train, and live/7-day obs for the origin.
    @State private var performanceTripHistory: ExternalHistorySnapshot?
    @State private var performanceOriginStation: StationObservationSnapshot?
    @State private var tripContextRefresh = UUID()
    @State private var liveMapLastUpdated: Date?
    @State private var isTripMapExpanded = false
    @State private var isExpandedMapMounted = false
    @State private var expandedMapMountTask: Task<Void, Never>?
    // Not observed: `TripTrackingObserver` updates `trackingState` only when this trip changes.
    private var tracker: TrainTrackingManager { .shared }
    private var reminderManager: ReminderManager { .shared }
    @State private var trackingState: TripTrackingState

    private static let liveMapRefreshIntervalSeconds = 15
    private static let showsRouteDetailMap = true

    /// History entries intentionally carry no trip number and are static
    /// records. They should not trigger live alert/network sections.
    private var isHistoryTrip: Bool {
        (trip.tripNumber?.isEmpty ?? true)
            && !(busJourneyLegs?.contains { !($0.tripNumber?.isEmpty ?? true) } ?? false)
    }

    /// Resolved in `init`, then replaced when a bus timetable is longer than the saved ends.
    /// It used to be a computed property read about 15 times per body pass.
    @State private var busJourneyLegs: [GoViewModel.JourneyLeg]?

    private var firstServiceMode: GoViewModel.ServiceMode { busJourneyLegs?.first?.mode ?? trip.mode }
    private var showsTrainPosition: Bool { TripDetailJourney.showsTrainPosition(firstLegMode: firstServiceMode, legCount: busJourneyLegs?.count ?? 1) }
    private var trainDestinationCode: String { busJourneyLegs?.first?.alightStopCode ?? to.stopCode }
    private var trainDestinationName: String {
        busJourneyLegs?.first?.alightStopName ?? to.routeHeadlineName
    }

    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation

    private let focusServiceAlerts: Bool
    private let addsToMyTrips: Bool
    private let onSelectDeparture: (JourneyDepartureSelection, CGFloat) -> Void
    private let resumedSelection: JourneyDepartureSelection?
    private let initialVerticalOffset: CGFloat
    @State private var verticalScrollPosition = ScrollPosition()
    @State private var currentVerticalOffset: CGFloat = 0

    init(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation, focusServiceAlerts: Bool = false,
         addsToMyTrips: Bool = false,
         resumedSelection: JourneyDepartureSelection?, initialVerticalOffset: CGFloat,
         onSelectDeparture: @escaping (JourneyDepartureSelection, CGFloat) -> Void) {
        self.resumedSelection = resumedSelection
        self.initialVerticalOffset = initialVerticalOffset
        _isStopSpineReady = State(initialValue: resumedSelection != nil)
        self.onSelectDeparture = onSelectDeparture
        self.focusServiceAlerts = focusServiceAlerts
        self.addsToMyTrips = addsToMyTrips
        self.trip = trip
        self.from = from
        self.to = to
        _trackingState = State(initialValue: .current(trip: trip, from: from, to: to))
        let legs = TripDetailJourney.legs(trip: trip, from: from, to: to)
        _busJourneyLegs = State(initialValue: legs)
        let firstLeg = legs?.first
        let trainFirst = (firstLeg?.mode ?? trip.mode) == .train
        _viewModel = StateObject(
            wrappedValue: TripDetailViewModel(
                tripNumber: trainFirst ? (firstLeg?.tripNumber ?? trip.tripNumber) : nil,
                fromStopCode: firstLeg?.boardStopCode ?? from.stopCode,
                toStopCode: trainFirst ? (firstLeg?.alightStopCode ?? to.stopCode) : to.stopCode,
                serviceDate: firstLeg?.departDate ?? trip.departDate
            )
        )
    }

    private var lineColor: Color {
        let code = busJourneyLegs?.first?.lineCode ?? trip.lineCode
        if firstServiceMode == .bus { return GOBusRouteColor.fill(for: code ?? "GO") }
        return GOLine.find(code: code)?.displayColor ?? Color("TransitGreen")
    }

    var body: some View {
        trainTripDetailBody
            .background {
                TripTrackingObserver(trip: trip, from: from, to: to) { state in
                    if trackingState != state { trackingState = state }
                }
            }
            .supportMailComposer(item: $supportMail)
    }

    private var trainTripDetailBody: some View {
        ZStack(alignment: .top) {
            ShellTheme.sheetBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                fixedTripHeader

                ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if isStopSpineReady && !isHistoryTrip {
                            TripContextAlertsSection(
                                trip: trip,
                                from: from,
                                to: to,
                                refreshTrigger: tripContextRefresh,
                                loadWhenReady: true,
                                appearance: .shellLight,
                                layout: .banner,
                                requestExpandBanner: focusServiceAlerts,
                                bannerTrailingInset: reservesPhoneStatusArea ? 32 : 0
                            )
                            .frame(maxWidth: .infinity)

                            if let skipBanner = tripStopSkipBannerText {
                                tripStopSkipBanner(text: skipBanner)
                                    .padding(.horizontal, ShellTheme.horizontalPadding)
                                    .padding(.top, 8)
                            }
                        }

                        VStack(spacing: 18) {
                        statsRow
                        tripStatusCard
                        corridorCard

                        // The map and the itinerary (with its departure pickers) are the heaviest
                        // sections, so they mount with the stop spine, after the sheet's first frame.
                        if isStopSpineReady {
                            if let journeyLegs = busJourneyLegs, !showsTrainPosition {
                                ShellJourneyMapCard(legs: journeyLegs)
                            }

                            if !isHistoryTrip { itinerarySection }
                        } else {
                            if busJourneyLegs != nil, !showsTrainPosition {
                                ShellJourneyMapCard.Skeleton()
                            }

                            if !isHistoryTrip { itinerarySkeleton }
                        }

                        // A combined itinerary has several vehicles, so no single train map applies.
                        if isStopSpineReady, showsTrainPosition {
                        ShellWheresMyTrainSection(
                            mode: .train,
                            showsRouteMap: Self.showsRouteDetailMap && hasLoadedStops && mapCoordinates.count > 1,
                            liveMapDetail: hasLoadedLive ? wheresMyTrainLocationText : nil,
                            liveMapLastUpdated: Self.showsRouteDetailMap ? liveMapLastUpdated : nil,
                            liveMapRefreshNote: nil,
                            onExpandMap: Self.showsRouteDetailMap && hasLoadedStops && mapCoordinates.count > 1 ? { isTripMapExpanded = true } : nil,
                            mapContent: {
                                if isTripMapExpanded {
                                    tripDetailMapPlaceholder
                                } else {
                                    tripDetailStaticMap
                                }
                            },
                            stopsContent: {
                                if isHistoryTrip || derivedStops.isEmpty { stopsTimelineContent }
                            }
                        )
                        }

                        if let number = railTripNumber {
                            ShellTripArrivalForecastSection(tripNumber: number, lineCode: trip.lineCode,
                                                            departing: scheduledDepartDate)
                        }

                        if isSupplementalReady {
                            if hasLoadedLive,
                               let coachAssetName = viewModel.coachAssetName,
                               let coachCount = viewModel.coachCount {
                                coachConsistCard(assetName: coachAssetName, count: coachCount)
                            }

                            if firstServiceMode == .train, unionBusConnectionsRailStop != nil {
                                ShellTripBusConnectionsSection(
                                    railStopCode: unionBusConnectionsRailStop!,
                                    subtitle: "Union Station Bus Terminal · Bay Street"
                                )
                            }

                            if isAlternatesReady {
                                ShellCorridorAlternatesSection(
                                    from: from,
                                    to: to,
                                    currentTrip: trip,
                                    refreshTrigger: tripContextRefresh,
                                    loadWhenReady: busJourneyLegs != nil || hasLoadedStops,
                                    onTripTap: openAlternateTrip
                                )
                                .id("alternates")
                            }

                            ShellNativeAdSlot(placement: .tripFooter, style: .card)
                        }
                        }
                        .padding(.horizontal, ShellTheme.horizontalPadding)
                        .padding(.top, 18)
                    }
                    .padding(.bottom, 148)
                }
                .scrollPosition($verticalScrollPosition)
                .onScrollGeometryChange(for: CGFloat.self) {
                    max(0, $0.contentOffset.y + $0.contentInsets.top)
                } action: { _, offset in
                    currentVerticalOffset = offset
                }
                .refreshable {
                    isStopSpineReady = true
                    isSupplementalReady = true
                    isAlternatesReady = true
                    // Reset the clock so relative phrases ("Departs in…/Departed…")
                    // reflect the real time. `now` only advances on the 15s timer,
                    // which pauses in the background — without this, refreshing after
                    // returning to the app shows a stale countdown until the next tick.
                    now = Date()
                    await refreshDetailData()
                    if Self.showsRouteDetailMap { updateMapCamera() }
                    now = Date()
                    tripContextRefresh = UUID()
                }
                .task {
                    if resumedSelection != nil {
                        verticalScrollPosition.scrollTo(y: initialVerticalOffset)
                    }
                }
                .onChange(of: scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                    scrollTarget = nil
                }
                }
            }
        }
        .overlay(alignment: .bottom) {
            floatingActionBar
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    floatingActionBarHeight = $0
                }
        }
        .overlay(alignment: .bottomTrailing) {
            if usesClosedDuoTripControls {
                actionCluster(vertical: true)
                    .padding(.trailing, 15)
                    .padding(.bottom, floatingActionBarHeight + 12)
            }
        }
        .shellToast($reminderToast)
        .onAppear { ShellOpenSignpost.endTripOpen() }
        .task(id: trip.id) { await addSharedTripIfNeeded() }
        .task(id: trip.id) {
            isStopSpineReady = resumedSelection != nil
            isSupplementalReady = false
            isAlternatesReady = false
            hasLoadedStops = false
            hasLoadedLive = false
            recomputeDerivedStops()

            // Opening details must never implicitly create a My Trips entry.
            if tracker.isSaved(trip: trip, from: from, to: to) {
                await tracker.reconcileVisibleTrip(
                    trip: trip,
                    from: from,
                    to: to,
                    hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager, tripID: trip.id)
                )
            }

            async let stopsTask: Void = loadInitialStops()
            async let liveTask: Void = {
                try? await Task.sleep(for: .milliseconds(100))
                await refreshLiveTrainPosition()
            }()

            Task { @MainActor in
                try? await Task.sleep(for: Self.stopSpineRevealDelay)
                isStopSpineReady = true
            }

            Task { @MainActor in
                try? await Task.sleep(for: Self.supplementalRevealDelay)
                isSupplementalReady = true
            }

            Task { @MainActor in
                try? await Task.sleep(for: Self.alternatesRevealDelay)
                isAlternatesReady = true
            }

            await stopsTask
            await liveTask
            if !isHistoryTrip {
                Task(priority: .utility) {
                    try? await Task.sleep(for: .milliseconds(200))
                    await loadRouteFareIfNeeded()
                }
            }
        }
        .onChange(of: viewModel.stops.count) { _, _ in
            guard Self.showsRouteDetailMap, isTripMapMounted || isExpandedMapMounted else { return }
            updateMapCamera()
        }
        .onChange(of: viewModel.liveTrainCoordinate?.latitude) { _, _ in
            recomputeDerivedStops()
            guard Self.showsRouteDetailMap, isTripMapMounted || isExpandedMapMounted else { return }
            updateMapCamera(includeLiveTrain: true)
        }
        .onChange(of: isTripMapExpanded) { _, expanded in
            guard Self.showsRouteDetailMap else { return }
            if expanded {
                teardownTripMap()
            } else {
                mountTripMapIfReady()
            }
        }
        .onDisappear {
            guard Self.showsRouteDetailMap else { return }
            teardownTripMap()
            teardownExpandedMap()
        }
        .onReceive(NotificationCenter.default.publisher(for: .tripDetailDeepLinkOpened)) { notification in
            guard let number = notification.userInfo?["tripNumber"] as? String,
                  number == trip.tripNumber else { return }
            Task {
                await refreshDetailData()
                await MainActor.run {
                    now = Date()
                    recomputeDerivedStops()
                    tripContextRefresh = UUID()
                }
            }
        }
        .onReceive(Timer.publish(every: TimeInterval(Self.liveMapRefreshIntervalSeconds), on: .main, in: .common).autoconnect()) { value in
            guard scenePhase == .active, isStopSpineReady else { return }
            now = value
            guard hasLoadedStops else { return }
            Task { await refreshLiveTrainPosition() }
        }
        .onChange(of: scenePhase) { _, phase in
            // The 15s timer pauses in the background, freezing `now`. Snap it back to
            // real time on return so relative phrases don't show a stale countdown.
            guard phase == .active else { return }
            now = Date()
            recomputeDerivedStops()
            guard isStopSpineReady else { return }
            Task {
                await GOTransitService.shared.invalidateCache()
                await refreshDetailData()
                tripContextRefresh = UUID()
            }
        }
        .shellSheet(isPresented: Self.showsRouteDetailMap ? $isTripMapExpanded : .constant(false)) {
            NavigationStack {
                tripDetailMap(interactionModes: [.pan, .zoom, .rotate], forceMount: true)
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle("Where's My Train?")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done", systemImage: "checkmark") { isTripMapExpanded = false }
                        }
                    }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .onAppear { mountExpandedMapIfReady() }
            .onDisappear { teardownExpandedMap() }
        }
        .shellSheet(item: $dataIssueReport) { report in
            ReportDataIssueSheet(
                context: report,
                onSent: { outcome in
                    reminderToast = ReminderToast(
                        message: outcome == .queued
                            ? String(localized: "You're offline. We'll send your report when you're back online.")
                            : String(localized: "Report sent. Thanks for your help!"),
                        style: .success
                    )
                },
                onEmailInstead: { mail in
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(450))
                        supportMail = mail
                    }
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
        .shellSheet(item: $stationDetailPoint) { point in
            ShellPresentedContent(signpost: "open.stationDetail", rows: 6) {
                StationDetailSheet(station: point, appearance: .shellLight, initialTab: stationDetailInitialTab)
            }
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(navigation)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
    }

    /// In the wide layout the station opens on top of this pane, full height; elsewhere as a sheet.
    private func openStationDetail(_ point: MapStationPoint) {
        if !navigation.pushOntoPane(.stationDetail(point)) { stationDetailPoint = point }
    }

    private func loadInitialStops() async {
        if firstServiceMode == .train {
            await viewModel.loadTripStops()
        } else {
            await fillBusStoppingPatternIfNeeded()
        }
        if let number = busJourneyLegs?.first?.tripNumber ?? trip.tripNumber, !isHistoryTrip {
            boardingPlatform = await TripSchedulePlatformLookup.originPlatformToken(
                tripNumber: number, departDate: trip.departDate,
                fromStopCode: from.stopCode, service: .shared)
        }
        guard !Task.isCancelled else { return }
        hasLoadedStops = true
        recomputeDerivedStops()
        if Self.showsRouteDetailMap {
            updateMapCamera()
            mountTripMapIfReady()
        }
    }

    private func loadRouteFareIfNeeded() async {
        if busJourneyLegs != nil {
            let fareFrom = busJourneyLegs?.first?.boardStopCode ?? from.stopCode
            let fareTo = busJourneyLegs?.last?.alightStopCode ?? to.stopCode
            if let fares = try? await GOTransitService.shared.getFares(from: fareFrom, to: fareTo) {
                viewModel.routeFareDual = fares.adultDualFare
            }
        } else {
            await viewModel.loadRouteFare()
        }
        hasLoadedFare = true
    }

    private func refreshDetailData() async {
        async let stops: Void = loadInitialStops()
        async let live: Void = refreshLiveTrainPosition()
        async let fare: Void = loadRouteFareIfNeeded()
        async let exceptions: Void = ScheduleExceptionsStore.ensureLoaded(forceRefresh: true)
        _ = await (stops, live, fare, exceptions)
        now = Date()
        recomputeDerivedStops()
    }

    // MARK: - Fixed header

    private var reservesPhoneStatusArea: Bool {
        paneClose != nil && UIDevice.current.userInterfaceIdiom == .phone
    }

    private var fixedTripHeader: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                if !usesClosedDuoTripControls && closesOnLeadingEdge {
                    tripHeaderCloseButton
                }
                if firstServiceMode != .bus {
                    Group {
                        GOLineBadge(lineCode: busJourneyLegs?.first?.lineCode ?? trip.lineCode, logoHeight: 18, fontSize: 11, layout: .stacked)
                    }
                    .frame(width: 40, alignment: .center)
                    .padding(.top, 4)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(headerMetadataLine)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .lineLimit(usesClosedDuoTripControls || reservesPhoneStatusArea ? nil : 1)
                            .fixedSize(horizontal: false, vertical: true)
                            .truncationMode(.tail)
                        if trip.isAccessible {
                            ShellAccessibleBadge()
                                .fixedSize()
                        }
                    }

                    (Text(from.routeHeadlineName) + Text(" to ").foregroundColor(lineColor) + Text(to.routeHeadlineName))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("uitest.tripDetailHeader")
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !usesClosedDuoTripControls && !closesOnLeadingEdge {
                    tripHeaderCloseButton
                }
            }
            .padding(.horizontal, 20)
            // Cap the text's available width before the Duo's status column.
            .padding(.trailing, reservesPhoneStatusArea ? 52 : 0)
            .padding(.top, ShellTheme.sheetHeaderTopPadding)
            .padding(.bottom, 14)
        }
        .background {
            ShellSheetChromeFadeBackground()
                .ignoresSafeArea(edges: .top)
        }
    }

    private var tripHeaderCloseButton: some View {
        Button { close() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 46, height: 46)
                .shellDetailGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close trip details")
    }

    private var headerMetadataLine: String {
        let dateText = trip.departDate
            .formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            .uppercased()
        if let number = trip.displayTripNumber {
            return String(localized: "Trip \(number) · \(dateText)")
        }
        return dateText
    }

    private var tripRouteTitle: String {
        "\(from.routeHeadlineName) to \(to.routeHeadlineName)"
    }

    private var resolvedPlatform: String? {
        ShellPlatformChip.preferredPlatform(live: viewModel.liveUnionPlatform,
                                            schedule: boardingPlatform, fallback: trip.platform)
    }

    private var resolvedLikelyPlatform: String? {
        resolvedPlatform != nil ? nil : trip.likelyPlatformToken
    }

    private var detailFareText: String? {
        if let dual = viewModel.routeFareDual, let amount = dual.eTicketAdult {
            return "\(dual.money(amount)) e-ticket"
        }
        return viewModel.routeFare?.formattedAmount
    }

    @ViewBuilder
    private var corridorTicketsRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
                Link(destination: goTransitTicketsURL) {
                    HStack(spacing: 4) {
                        Text("Buy tickets")
                            .font(.system(size: 14, weight: .semibold))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(ShellTheme.accent)
                }
                .accessibilityLabel("Buy tickets on GO Transit website")

                Text(detailFareText ?? "Fare unavailable")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel(detailFareText.map { "Fare \($0)" } ?? "Fare unavailable")
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 14)
    }

    private var goTransitTicketsURL: URL {
        let fromCode = GOStation.scheduleStopCode(for: from.stopCode)
        let toCode = GOStation.scheduleStopCode(for: to.stopCode)
        var components = URLComponents(string: "https://www.gotransit.com/en/tickets")!
        components.queryItems = [
            URLQueryItem(name: "fromStopCode", value: fromCode),
            URLQueryItem(name: "toStopCode", value: toCode),
            URLQueryItem(name: "adult", value: "1")
        ]
        return components.url!
    }

    // MARK: - Corridor card (origin / duration / destination)

    private var corridorCard: some View {
        ShellCard(padding: 18) {
            VStack(alignment: .leading, spacing: 0) {
                corridorTicketsRow

                endpointBlock(
                    station: from,
                    time: displayedDepartDate,
                    scheduled: scheduledDepartDate,
                    event: .depart
                )

                corridorDivider

                endpointBlock(
                    station: to,
                    time: displayedArriveDate,
                    scheduled: scheduledArriveDate,
                    event: .arrive
                )
            }
        }
    }

    private enum RelativeEvent { case depart, arrive }

    private func endpointBlock(
        station: GOStation,
        time: Date,
        scheduled: Date,
        event: RelativeEvent
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Bus-only stops carry no coordinates, so there's no station map/detail to
            // open — render the name as plain text without the tappable chevron.
            if station.hasCoordinates {
                Button {
                    openStationDetail(mapStationPoint(for: station))
                } label: {
                    HStack(spacing: 4) {
                        Text(station.routeHeadlineName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ShellTheme.primaryText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(ShellTheme.tertiaryText)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(station.routeHeadlineName), station details")
            } else {
                Text(station.routeHeadlineName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if abs(time.timeIntervalSince(scheduled)) >= 45 {
                HStack(spacing: 8) {
                    Text(scheduled.formattedTransitTime(using: settings.timeFormat))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ShellTheme.tertiaryText)
                        .strikethrough(true, color: ShellTheme.tertiaryText.opacity(0.7))
                    Text(time.formattedTransitTime(using: settings.timeFormat))
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(corridorLiveTimeColor)
                        .monospacedDigit()
                }
            } else {
                Text(time.formattedTransitTime(using: settings.timeFormat))
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(corridorLiveTimeColor)
                    .monospacedDigit()
            }

            Text(endpointLeadingStatus(event: event))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(endpointLeadingColor(event: event))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Next event for the rider: departure until the train leaves, then arrival.
    private var statusCardEvent: RelativeEvent {
        if isBoardingAtOrigin || now < displayedDepartDate { return .depart }
        return .arrive
    }

    private enum StatusTone { case onTime, warn }

    /// Alert-sized departure/arrival text; late trips use a pale red card with
    /// a brighter countdown. On-time trips keep a clear background.
    private var tripStatusCard: some View {
        let event = statusCardEvent
        let tone = statusTone
        let isLate = tone == .warn
        let lateAccent = Color(red: 0.86, green: 0.17, blue: 0.12)
        let toneColor: Color = isLate
            ? (colorScheme == .dark ? Color(red: 1, green: 0.74, blue: 0.70) : Color(red: 0.35, green: 0.10, blue: 0.06))
            : (colorScheme == .dark ? Color(red: 0.68, green: 0.86, blue: 0.73) : Color(red: 0.08, green: 0.30, blue: 0.16))
        let countdownColor: Color = isLate
            ? (colorScheme == .dark ? Color(red: 1, green: 0.40, blue: 0.35) : lateAccent)
            : (colorScheme == .dark ? Color(red: 0.30, green: 0.82, blue: 0.43) : Color(red: 0.08, green: 0.48, blue: 0.22))
        let headline = statusHeadline
        let context = statusContextLines
        let title = event == .depart ? "DEPARTURE" : "ARRIVAL"
        return Button {
            openStationPerformance()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                (Text(headline.prefix + " ").foregroundColor(toneColor)
                 + Text(headline.time).foregroundColor(countdownColor))
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let percentage = statusHistoricalPercentage {
                            (Text("\(from.contextMenuName) departures are on time ").foregroundColor(toneColor)
                             + (performanceTripHistory?.ownRecordedDays.map { Text("\(percentage)% of the time over \($0) recorded days") }
                                ?? Text("\(percentage)% of the time over 30 days")).bold().foregroundColor(countdownColor))
                                .font(.system(size: 15))
                        } else {
                            Text(context.0)
                                .font(.system(size: 15))
                                .foregroundStyle(toneColor)
                            if !context.1.isEmpty {
                                Text(context.1)
                                    .font(.system(size: 15))
                                    .foregroundStyle(toneColor)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(isLate ? lateAccent.opacity(colorScheme == .dark ? 0.14 : 0.035)
                        : (isBoardingAtOrigin ? countdownColor.opacity(colorScheme == .dark ? 0.14 : 0.035) : Color.clear),
                        in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                    .stroke(isLate ? lateAccent.opacity(colorScheme == .dark ? 0.45 : 0.28) : toneColor.opacity(0.28), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title.capitalized): \(headline.prefix) \(headline.time). \(context.0) \(context.1)")
        .accessibilityHint("View station performance and stats")
        .task(id: from.stopCode) { await loadPerformanceContext() }
    }

    /// Rail train number for history lookups (nil for bus / history / UP trips).
    private var railTripNumber: String? {
        guard firstServiceMode == .train, let number = trip.tripNumber, !number.isEmpty else { return nil }
        return number
    }

    private var hasKnownPlatform: Bool {
        ShellPlatformChip.displayLabel(resolvedPlatform) != nil
    }

    private var lineDisplayName: String {
        GOLine.find(code: trip.lineCode)?.name ?? "GO"
    }

    private var liveDelayMinutes: Int? {
        guard let seconds = viewModel.liveDelaySeconds else { return nil }
        return Int((Double(seconds) / 60).rounded())
    }

    private var originStationLiveDelayMinutes: Int? {
        guard let entry = performanceOriginStation?.station(code: from.stopCode),
              let live = entry.live, live.trains > 0, let maximum = live.maxDelayMinutes else { return nil }
        return maximum
    }

    private var tripHistoryMetrics: HistoryMetrics? {
        guard let number = railTripNumber else { return nil }
        return performanceTripHistory?.trip(number: number, lineCode: trip.lineCode, departing: scheduledDepartDate)?.metrics
    }

    private var statusTone: StatusTone {
        if displayedStatus == .cancelled { return .warn }
        switch statusCardEvent {
        case .depart:
            return displayedStatus == .delayed ? .warn : .onTime
        case .arrive:
            if OriginBoardingState.shouldSurfaceDelayUI(
                statusLabel: displayedStatus.label,
                statusDetail: displayedStatusDetail
            ) { return .warn }
            return .onTime
        }
    }

    private var statusHeadline: (prefix: String, time: String) {
        let event = statusCardEvent
        if event == .depart {
            if displayedStatus == .cancelled { return (String(localized: "Departure"), String(localized: "Cancelled")) }
            let seconds = displayedDepartDate.timeIntervalSince(now)
            if isBoardingAtOrigin || seconds <= OriginBoardingState.departsNowSeconds {
                return (String(localized: "Boarding ·"), String(localized: "Departs now"))
            }
            let prefix = firstServiceMode == .bus ? String(localized: "Gate Departure in")
                : (hasKnownPlatform ? String(localized: "Platform Departure in") : String(localized: "Train Departure in"))
            return (prefix, compactHM(minutes: max(0, Int(seconds / 60))))
        } else {
            if displayedStatus == .cancelled { return (String(localized: "Arrival"), String(localized: "Cancelled")) }
            let name = to.displayName
            if now >= displayedArriveDate {
                return (String(localized: "Arrived at \(name)"), pastTimePhrase(date: displayedArriveDate))
            }
            let seconds = displayedArriveDate.timeIntervalSince(now)
            return (String(localized: "Arrival at \(name) in"), compactHM(minutes: max(0, Int(seconds / 60))))
        }
    }

    private var statusContextLines: (String, String) {
        if displayedStatus == .cancelled {
            return (String(localized: "This trip has been cancelled."), String(localized: "See alternative trains below."))
        }
        let fromName = from.displayName
        switch statusCardEvent {
        case .depart:
            if let delay = liveDelayMinutes, delay >= 1 {
                return (String(localized: "\(lineDisplayName) is running \(delay) min late."), String(localized: "Monitoring for any impact on this train."))
            }
            if let stationDelay = originStationLiveDelayMinutes, stationDelay >= 3 {
                return (String(localized: "\(fromName) departures are running \(stationDelay) min late."), String(localized: "Monitoring for any impact on this train."))
            }
            if let percentage = statusHistoricalPercentage {
                if let days = performanceTripHistory?.ownRecordedDays {
                    return (String(localized: "\(from.contextMenuName) departures are on time \(percentage)% of the time over \(days) recorded days"), "")
                }
                return (String(localized: "\(from.contextMenuName) departures are on time \(percentage)% of the time over 30 days"), "")
            }
            return (String(localized: "\(fromName) departures are running on time."), String(localized: "Monitoring live GO feed for any updates."))
        case .arrive:
            if now >= displayedArriveDate {
                return (String(localized: "This trip is complete."), "")
            }
            if let delay = liveDelayMinutes, delay >= 1 {
                return (String(localized: "Running \(delay) min late on \(lineDisplayName)."), "")
            }
            return (String(localized: "Running on schedule toward \(to.displayName)."), "")
        }
    }

    private var statusHistoricalPercentage: Int? {
        guard statusCardEvent == .depart, statusTone == .onTime,
              (liveDelayMinutes ?? 0) < 1, (originStationLiveDelayMinutes ?? 0) < 3,
              let metrics = tripHistoryMetrics, metrics.timedTrips >= 3 else { return nil }
        return Int(metrics.withinFivePercent.rounded())
    }

    private func openStationPerformance() {
        let station = (statusCardEvent == .arrive && now >= displayedArriveDate) ? to : from
        stationDetailInitialTab = .performance
        stationDetailPoint = mapStationPoint(for: station)
    }

    @MainActor
    private func loadPerformanceContext() async {
        let fromCode = from.stopCode
        if let number = railTripNumber {
            async let station = StationPerformanceService.shared.stationObservations(forStationCode: fromCode)
            async let history = StationPerformanceService.shared.history(forTripNumber: number, lineCode: trip.lineCode)
            let (stationResult, historyResult) = await (station, history)
            performanceOriginStation = stationResult
            performanceTripHistory = historyResult
        } else {
            performanceOriginStation = await StationPerformanceService.shared.stationObservations(forStationCode: fromCode)
        }
    }

    /// Origin depart vs destination arrive use different status words (no “Boarding” on arrival).
    private func endpointLeadingStatus(event: RelativeEvent) -> String {
        switch event {
        case .depart:
            if isBoardingAtOrigin { return String(localized: "Boarding") }
            return corridorStatusWord(includeBoarding: true)
        case .arrive:
            return arrivalStatusWord
        }
    }

    private func endpointTrailingPhrase(event: RelativeEvent, date: Date) -> String {
        if event == .depart, isBoardingAtOrigin {
            return OriginBoardingState.departsSecondaryPhrase(until: date, now: now)
        }
        return relativeEventPhrase(event, date: date)
    }

    private func endpointLeadingColor(event: RelativeEvent) -> Color {
        switch event {
        case .depart:
            if isBoardingAtOrigin { return ShellTheme.onTime }
            return corridorStatusColor
        case .arrive:
            return arrivalStatusColor
        }
    }

    private var corridorStatusColor: Color {
        switch displayedStatus {
        case .delayed, .cancelled: return ShellTheme.late
        case .early, .boarding: return ShellTheme.onTime
        default: return ShellTheme.tertiaryText
        }
    }

    private var arrivalStatusColor: Color {
        if OriginBoardingState.shouldSurfaceDelayUI(
            statusLabel: displayedStatus.label,
            statusDetail: displayedStatusDetail
        ) {
            return ShellTheme.late
        }
        switch displayedStatus {
        case .early: return ShellTheme.onTime
        default: return ShellTheme.tertiaryText
        }
    }

    private func corridorStatusWord(includeBoarding: Bool) -> String {
        if includeBoarding, isBoardingAtOrigin { return String(localized: "Boarding") }
        switch displayedStatus {
        case .delayed:   return String(localized: "Delayed")
        case .early:     return String(localized: "Early")
        case .cancelled: return String(localized: "Cancelled")
        case .departed:  return String(localized: "Departed")
        case .boarding:  return String(localized: "Boarding")
        default:         return String(localized: "On Time")
        }
    }

    private var arrivalStatusWord: String {
        // Once the destination arrival has passed, lead with "Arrived" (+ punctuality)
        // so a completed trip reads naturally in the past.
        let arrived = now >= displayedArriveDate
        if OriginBoardingState.shouldSurfaceDelayUI(
            statusLabel: displayedStatus.label,
            statusDetail: displayedStatusDetail
        ) {
            return arrived ? String(localized: "Arrived late") : String(localized: "Delayed")
        }
        switch displayedStatus {
        case .early:     return arrived ? String(localized: "Arrived early") : String(localized: "Early")
        case .delayed:   return arrived ? String(localized: "Arrived late") : String(localized: "Delayed")
        case .cancelled: return String(localized: "Cancelled")
        default:         return arrived ? String(localized: "Arrived") : String(localized: "On Time")
        }
    }

    private func mapStationPoint(for station: GOStation) -> MapStationPoint {
        MapStationPoint(
            id: station.stopCode,
            stopCode: station.stopCode,
            title: station.displayName,
            coordinate: CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude),
            servedLines: station.lines
        )
    }

    private var corridorDivider: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(ShellTheme.cardBorder)
                .frame(height: 1)
            Text(corridorMetaText)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(lineColor)
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle()
                .fill(ShellTheme.cardBorder)
                .frame(height: 1)
        }
        .padding(.vertical, 14)
    }

    private var passengerStopCount: Int {
        // A direct bus counts every stop from boarding through the last stop.
        // Trains keep the rider count, which leaves out the station where you board.
        if firstServiceMode == .bus, (busJourneyLegs?.count ?? 1) <= 1 {
            let fromLeg = (busJourneyLegs?.first?.intermediateStops.count ?? 0) + 2
            return max(fromLeg, derivedStops.count)
        }
        let fromLegs = busJourneyLegs?.reduce(0) { $0 + $1.passengerStopCount }
        let fromSpine = derivedStops.count >= 2
            ? PassengerStopCount.total(in: derivedStops, excluding: { $0.isNotStopping })
            : nil
        return max(fromLegs ?? 0, fromSpine ?? 0)
    }

    /// The saved bus can be only Union and the last stop. The timetable has the stops between them.
    private func fillBusStoppingPatternIfNeeded() async {
        let known = busJourneyLegs?.first?.intermediateStops.count ?? 0
        guard firstServiceMode == .bus, known == 0, (busJourneyLegs?.count ?? 1) == 1,
              let number = trip.tripNumber, !number.isEmpty else { return }
        let pattern = await BusTripPattern.timeline(
            tripNumber: number, lineCode: trip.lineCode, boardingCode: from.stopCode, on: trip.departDate)
        guard pattern.count >= 3, var legs = busJourneyLegs, legs.count == 1, legs[0].mode == .bus else { return }
        let middle = pattern.dropFirst().dropLast().map {
            GoViewModel.JourneyLeg.LegStop(code: $0.code, name: $0.name, time: $0.time, isMajor: $0.isMajor)
        }
        guard middle.count > legs[0].intermediateStops.count else { return }
        let leg = legs[0]
        let last = pattern.last
        legs[0] = GoViewModel.JourneyLeg(
            mode: .bus,
            lineCode: leg.lineCode ?? trip.lineCode,
            lineName: leg.lineName ?? trip.lineName,
            tripNumber: leg.tripNumber ?? number,
            boardStopCode: pattern.first?.code ?? leg.boardStopCode,
            boardStopName: pattern.first?.name ?? leg.boardStopName,
            alightStopCode: last?.code ?? leg.alightStopCode,
            alightStopName: last?.name ?? leg.alightStopName,
            departDate: pattern.first?.time ?? leg.departDate,
            arriveDate: last?.time ?? leg.arriveDate,
            intermediateStops: middle
        )
        busJourneyLegs = legs
        viewModel.stops = pattern
        recomputeDerivedStops()
    }

    private var corridorMetaText: String {
        let stopsPart = passengerStopCount == 0 ? nil : PassengerStopCount.label(passengerStopCount)
        let transferPart = trip.transferCount == 0 ? String(localized: "Direct trip") : (trip.transferCount == 1 ? String(localized: "1 transfer") : String(localized: "\(trip.transferCount) transfers"))
        return [displayedDuration, stopsPart, transferPart].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Stats row

    private var statsRow: some View {
        HStack(spacing: 12) {
            statCard(title: String(localized: "DURATION"), value: displayedDuration)
            statCard(
                title: passengerStopCount == 1
                    ? String(localized: "STOP", comment: "Trip detail stat label when the ride calls at one stop after boarding.")
                    : String(localized: "STOPS"),
                value: passengerStopCount == 0 ? "--" : "\(passengerStopCount)"
            )
                .redacted(reason: !hasLoadedStops && derivedStops.isEmpty ? .placeholder : [])
                .shimmering(active: !hasLoadedStops && derivedStops.isEmpty)
            if let place = busBoardingPlace {
                busBoardingCard(place)
            } else {
            statCard(
                title: firstServiceMode == .bus ? String(localized: "GATE") : String(localized: "PLATFORM"),
                value: ProFeatureGate.platformStatValue(
                    platform: resolvedPlatform,
                    likelyPlatform: resolvedLikelyPlatform,
                    hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager, tripID: trip.id),
                    isBus: firstServiceMode == .bus,
                    fromStop: from.stopCode,
                    toStop: to.stopCode,
                    lineCode: trip.lineCode,
                    destination: to.stopCode
                ),
                platform: ProFeatureGate.platformChipRawText(
                    platform: resolvedPlatform,
                    likelyPlatform: resolvedLikelyPlatform,
                    hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager, tripID: trip.id),
                    route: .init(fromStop: from.stopCode, toStop: to.stopCode,
                                 lineCode: trip.lineCode, destination: to.stopCode)
                )
            )
            }
        }
    }

    private var busBoardingPlace: BusBoardingPlace? {
        guard firstServiceMode == .bus else { return nil }
        return BusBoardingPlace.parse(trip.platform) ?? BusBoardingPlace.parse(resolvedPlatform)
    }

    /// Zone above the gate when both are posted. A zone alone is not labeled as a gate.
    private func busBoardingCard(_ place: BusBoardingPlace) -> some View {
        if let zone = place.zone, let gate = place.gate {
            return statCard(
                title: "",
                value: String(localized: "Gate \(gate)", comment: "Trip detail gate, e.g. 'Gate 13'. Do not translate the gate number."),
                platform: trip.platform,
                captionAbove: String(localized: "Zone \(zone)", comment: "Bus zone shown above the gate on trip detail, e.g. 'Zone D'. Do not translate the zone letter.")
            )
        }
        if let gate = place.gate {
            return statCard(title: String(localized: "GATE"), value: gate, platform: trip.platform)
        }
        return statCard(
            title: String(localized: "ZONE", comment: "Trip detail stat label when GO has posted a bus zone and no gate."),
            value: String(localized: "Zone \(place.zone ?? "")", comment: "Bus zone on trip detail, e.g. 'Zone D'. Do not translate the zone letter."),
            platform: trip.platform
        )
    }

    private func statCard(title: String, value: String, platform: String? = nil, captionAbove: String? = nil) -> some View {
        let knownPlatform = platform != nil && value != "--" && value != ProFeatureGate.lockedPlatformBadge
            && platform != ProFeatureGate.noPlatformInfoBadge
        let certainty = PlatformCertainty(token: platform)
        let scheduled = knownPlatform && certainty == .scheduled
        let likely = knownPlatform && certainty == .likely
        let yellow = knownPlatform && certainty == .confirmed
        let locked = platform != nil && value == ProFeatureGate.lockedPlatformBadge
        return VStack(alignment: .leading, spacing: 6) {
            if let captionAbove {
                Text(captionAbove)
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(ShellTheme.sectionLabelTracking)
                    .foregroundStyle(yellow ? Color.black.opacity(0.7) : ShellTheme.tertiaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Group {
                if locked {
                    // Free riders: a lock instead of the word "Pro".
                    Image(systemName: "lock.fill")
                        .font(.system(size: 17, weight: .bold))
                        .frame(height: 22)
                } else {
                    Text(value)
                        .font(.system(size: 18, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .foregroundStyle(yellow ? Color.black : ShellTheme.primaryText)
            if captionAbove == nil {
            Text(likely ? String(localized: "LIKELY", comment: "Trip detail stat box title when the platform is the app's guess") : title)
                .font(.system(size: 13, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(yellow ? Color.black.opacity(0.7) : ShellTheme.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .scheduledPlatformAppearance(active: scheduled, cornerRadius: ShellTheme.cardRadius)
        .background(yellow ? Color("BadgeYellow") : ShellTheme.cardBackground,
                    in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
        .overlay {
            if likely {
                RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                    .strokeBorder(ShellTheme.secondaryText.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            } else if !knownPlatform {
                RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                    .stroke(ShellTheme.cardBorder, lineWidth: 1)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
        .onTapGesture {
            guard locked else { return }
            entitlementManager.presentPaywall(source: .platformNumbers, bypassSessionLimit: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(locked ? "\(title.capitalized), locked"
            : likely ? String(localized: "\(title.capitalized) \(value), likely, not confirmed", comment: "VoiceOver label for the platform box when the app guesses it. Values: 'Platform' and the number.")
            : scheduled ? String(localized: "\(title.capitalized) \(value), scheduled, not confirmed", comment: "VoiceOver label for the platform box from GO's timetable. Values: 'Platform' and the number.")
            : captionAbove.map { "\($0), \(value)" } ?? "\(title.capitalized), \(value)")
        .accessibilityHint(locked ? "Platform numbers for later trains need GO transit watch Pro" : "")
        .accessibilityAddTraits(locked ? .isButton : [])
    }

    // MARK: - Coach consist

    private func coachConsistCard(assetName: String, count: Int) -> some View {
        let displayCount = TrainConsistArt.displayCount(for: count)
        let isMoving = viewModel.liveIsInMotion == true
        return ShellCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("TRAIN LENGTH")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(ShellTheme.sectionLabelTracking)
                        .foregroundStyle(ShellTheme.tertiaryText)
                    Spacer()
                    Text("\(displayCount) coaches")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ShellTheme.secondaryText)
                }
                ShellTrainMotionGraphic(assetName: assetName, isMoving: isMoving)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isMoving ? "\(displayCount) coach train, moving" : "\(displayCount) coach train, stopped")
    }

    // MARK: - Train motion graphic
    //
    // Shows larger, undistorted artwork that can be scrolled when stopped.
    // While it's actually in motion, the illustration drifts
    // rightward and fades out at the trailing edge, looping seamlessly —
    // the loop point is invisible because the handoff frame between the two
    // copies looks identical to the resting frame.
    private struct ShellTrainMotionGraphic: View {
        let assetName: String
        let isMoving: Bool

        /// Seconds for the strip to travel one full artwork length.
        private static let loopDuration: Double = 7

        /// When the current run of motion started; nil while stopped. The offset
        /// is derived from the clock, so parent re-renders (live refreshes every
        /// 15 s) can't interrupt or snap the loop.
        @State private var motionStart: Date?

        var body: some View {
            let aspectRatio = TrainConsistArt.artworkAspectRatio(forAsset: assetName)
            GeometryReader { geo in
                let width = geo.size.width * 2
                let height = geo.size.height
                ZStack(alignment: .leading) {
                    if let motionStart {
                        TimelineView(.animation) { context in
                            let elapsed = context.date.timeIntervalSince(motionStart)
                            let progress = elapsed.truncatingRemainder(dividingBy: Self.loopDuration) / Self.loopDuration
                            movingStrip(width: width, height: height)
                                .offset(x: -width + CGFloat(progress) * width)
                        }
                        .frame(width: geo.size.width, height: height, alignment: .leading)
                        .clipped()
                        // A static fade painted over the strip, instead of masking
                        // the moving content (which re-rendered offscreen each frame).
                        .overlay(alignment: .trailing) {
                            LinearGradient(
                                colors: [ShellTheme.cardBackground.opacity(0), ShellTheme.cardBackground],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: geo.size.width * 0.18)
                            .allowsHitTesting(false)
                        }
                        .transition(.opacity)
                    } else {
                        ScrollView(.horizontal) {
                            trainImage(width: width, height: height)
                        }
                        .scrollIndicators(.hidden)
                        .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.3), value: motionStart == nil)
            }
            .aspectRatio(aspectRatio / 2, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipped()
            .accessibilityHidden(true)
            .onAppear { updateMotion() }
            .onChange(of: isMoving) { _, _ in updateMotion() }
        }

        /// Two copies side by side, flattened into one layer so each frame only
        /// moves a texture rather than re-drawing both images.
        private func movingStrip(width: CGFloat, height: CGFloat) -> some View {
            HStack(spacing: 0) {
                trainImage(width: width, height: height)
                trainImage(width: width, height: height)
            }
            .frame(width: width * 2, height: height)
            .drawingGroup()
        }

        private func trainImage(width: CGFloat, height: CGFloat) -> some View {
            Image(assetName)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: width, height: height)
        }

        private func updateMotion() {
            if isMoving {
                if motionStart == nil { motionStart = Date() }
            } else {
                motionStart = nil
            }
        }
    }

    // MARK: - Route map

    private var routeMapCard: some View {
        ShellCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("ROUTE")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(ShellTheme.sectionLabelTracking)
                        .foregroundStyle(ShellTheme.tertiaryText)
                    Spacer(minLength: 8)
                    if viewModel.liveTrainCoordinate != nil {
                        HStack(spacing: 4) {
                            Circle().fill(ShellTheme.onTime).frame(width: 6, height: 6)
                            Text(wheresMyTrainLiveCaption ?? "Live position")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ShellTheme.onTime)
                                .lineLimit(1)
                        }
                    }
                }
                tripDetailStaticMap
                    .frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var tripDetailMapPlaceholder: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(ShellTheme.cardBorder.opacity(0.35))
    }

    /// Inline route map as a static snapshot (cheap) — live interactive map opens on expand.
    private var tripDetailStaticMap: some View {
        TripCorridorStaticMap(
            fullCoordinates: mapCoordinates,
            passedCoordinates: mapPassedCoordinates,
            upcomingCoordinates: mapUpcomingCoordinates,
            stopPins: visibleMapStopPins.map {
                TripCorridorStaticMap.StopPin(
                    coordinate: $0.coordinate,
                    passed: $0.passed,
                    isBoarding: $0.isBoardingStop,
                    isDestination: $0.isDestination
                )
            },
            trainCoordinate: displayedTrainCoordinate,
            trainHeading: displayedTrainHeading,
            trainFormation: MapTrainFormation(count: viewModel.coachCount),
            lineColor: lineColor
        )
        // Same reason as the live map: the rider's train is their location.
        .postHogMask()
    }

    private func tripDetailMap(
        interactionModes: MapInteractionModes = [.pan, .zoom],
        forceMount: Bool = false
    ) -> some View {
        GeometryReader { geo in
            let sizeReady = geo.size.width >= 44 && geo.size.height >= 44
            let canMountMap = sizeReady && (isTripMapMounted || (forceMount && isExpandedMapMounted))
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(ShellTheme.cardBorder.opacity(0.4))
                if canMountMap {
                    MapReader { proxy in
                    Map(position: $mapPosition, interactionModes: interactionModes) {
                        // The whole trip route is one solid line; progress shows on the stop dots.
                        if mapCoordinates.count >= 2 {
                            MapPolyline(coordinates: mapCoordinates)
                                .stroke(
                                    lineColor,
                                    style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
                                )
                        }
                        ForEach(visibleMapStopPins) { pin in
                            Annotation(pin.name, coordinate: pin.coordinate) {
                                mapStopPinView(pin)
                            }
                        }
                        if let trainCoordinate = displayedTrainCoordinate {
                            Annotation("Your train", coordinate: trainCoordinate, anchor: .center) {
                                ShellLiveTrainMarker(
                                    lineColor: lineColor, formation: MapTrainFormation(count: viewModel.coachCount),
                                    heading: (displayedTrainHeading ?? 0) - (trainMapCamera?.heading ?? 0),
                                    rail: ProjectedRail.trip(mapCoordinates, at: trainCoordinate) {
                                        proxy.convert($0, to: .local)
                                    }
                                )
                            }
                        }
                    }
                    .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
                    // The rider's train is their location; keep it out of replays.
                    .postHogMask()
                    .onMapCameraChange(frequency: .continuous) { context in
                        trainMapCamera = context.camera
                    }
                    }
                }
            }
        }
        .onAppear {
            if !forceMount {
                mountTripMapIfReady()
            }
        }
        .onChange(of: hasLoadedStops) { _, _ in
            if !forceMount {
                mountTripMapIfReady()
            }
        }
    }

    private func mountTripMapIfReady() {
        guard hasLoadedStops, !isTripMapMounted, !isTripMapExpanded else { return }
        mapMountTask?.cancel()
        mapMountTask = Task { @MainActor in
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled, hasLoadedStops, !isTripMapExpanded else { return }
            updateMapCamera(includeLiveTrain: true)
            isTripMapMounted = true
        }
    }

    private func teardownTripMap() {
        mapMountTask?.cancel()
        mapMountTask = nil
        isTripMapMounted = false
    }

    private func mountExpandedMapIfReady() {
        expandedMapMountTask?.cancel()
        expandedMapMountTask = Task { @MainActor in
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled, isTripMapExpanded else { return }
            updateMapCamera(includeLiveTrain: true)
            isExpandedMapMounted = true
        }
    }

    private func teardownExpandedMap() {
        expandedMapMountTask?.cancel()
        expandedMapMountTask = nil
        isExpandedMapMounted = false
    }

    @MainActor
    private func refreshLiveTrainPosition() async {
        guard showsTrainPosition, !isHistoryTrip else { return }
        await viewModel.loadLiveTrainSnapshot()
        hasLoadedLive = true
        recomputeDerivedStops()
        // Stamp "Updated …" on every completed poll, not just when the feed
        // happens to include a GPS fix — otherwise trips without a live lat/lon
        // (common; not every GO train broadcasts position) look like they've
        // stopped refreshing even though we're polling right on schedule.
        liveMapLastUpdated = Date()
    }

    private var unionBusConnectionsRailStop: String? {
        let touchesUnion = from.stopCode.uppercased() == "UN" || to.stopCode.uppercased() == "UN"
        return touchesUnion ? "UN" : nil
    }

    private var wheresMyTrainLiveCaption: String? {
        if viewModel.liveTrainCoordinate != nil || viewModel.liveAtStationCode != nil {
            if viewModel.liveIsInMotion == true { return String(localized: "Live · Moving") }
            if viewModel.liveIsInMotion == false { return String(localized: "Live · Stopped") }
            return String(localized: "Live position")
        }
        if viewModel.liveActiveTrain != nil { return String(localized: "Live tracking") }
        return nil
    }

    private var wheresMyTrainLocationText: String? {
        if let atCode = viewModel.liveAtStationCode,
           GOStation.glanceStopCodesMatch(atCode, from.stopCode), isBoardingAtOrigin {
            return String(localized: "At \(from.routeHeadlineName)")
        }
        let train = viewModel.liveActiveTrain
        if let location = LiveTrainLocationText.description(
            atStationCode: viewModel.liveAtStationCode,
            previousStopCode: train?.prevStopCode,
            nextStopCode: train?.nextStopCode,
            nextStop: train?.nextStop,
            isInMotion: viewModel.liveIsInMotion
        ) {
            return location
        }
        if let gpsDetail = liveTrainMapDetail { return gpsDetail }
        if hasLoadedLive {
            return String(localized: "Live location unavailable · awaiting a train update")
        }
        return nil
    }

    private var liveTrainMapDetail: String? {
        guard let train = viewModel.liveTrainCoordinate else { return nil }
        let boardName = from.routeHeadlineName
        let destName = trainDestinationName
        let trainLocation = CLLocation(latitude: train.latitude, longitude: train.longitude)

        if let board = GOStation.station(forStopCode: from.stopCode) {
            let meters = board.distance(from: trainLocation)
            if meters < 450 {
                if viewModel.liveIsInMotion == false {
                    return String(localized: "At or near \(boardName)")
                }
                return String(localized: "Passing \(boardName)")
            }
            if now < displayedDepartDate {
                let km = meters / 1000
                let distance = km >= 1
                    ? String(localized: "\(String(format: "%.1f", km)) km away")
                    : String(localized: "\(max(1, Int(meters.rounded()))) m away")
                return String(localized: "\(distance) · heading to pick you up at \(boardName)")
            }
        }

        if let dest = GOStation.station(forStopCode: trainDestinationCode) {
            let meters = dest.distance(from: trainLocation)
            if meters < 450 { return String(localized: "Near \(destName)") }
        }

        if displayedStatus == .departed || now >= displayedDepartDate {
            return String(localized: "En route to \(destName)")
        }
        return String(localized: "Train position · your trip is \(boardName) to \(destName)")
    }

    /// Same as the stop spine: a white dot on the line, with a line-coloured centre
    /// once the train has passed. Every dot has a line-coloured ring (thicker at the ends).
    private func mapStopPinView(_ pin: MapStopPin) -> some View {
        let endpoint = pin.isBoardingStop || pin.isDestination
        let size: CGFloat = endpoint ? 14 : 10
        return Circle()
            .fill(Color.white)
            .frame(width: size, height: size)
            .overlay {
                Circle().stroke(lineColor, lineWidth: endpoint ? 2.5 : 1.5)
            }
            .overlay {
                if pin.passed {
                    Circle()
                        .fill(lineColor)
                        .frame(width: endpoint ? 6 : 4, height: endpoint ? 6 : 4)
                }
            }
    }

    // MARK: - Stops (inside Where's My Train card)

    private var itinerarySection: some View {
        let journey = busJourneyLegs
        let chooseDeparture: ((JourneyDepartureSelection) -> Void)? = trip.status == .cancelled ? nil : { selection in
            onSelectDeparture(selection, currentVerticalOffset)
        }
        let selectStop: ((String) -> Void)? = journey == nil ? { code in openJourneyStop(code) } : nil
        let platformAccess: Bool? = journey == nil
            ? ProFeatureGate.hasPlatformAccess(entitlementManager, tripID: trip.id) : nil
        return ShellBusJourneySection(
            legs: journey ?? [directRideLeg],
            firstBoardingPlatform: journey == nil ? resolvedPlatform : trip.platform,
            trip: trip,
            resumedSelection: resumedSelection,
            onSelectDeparture: chooseDeparture,
            onSelectStop: selectStop,
            refreshPlatforms: journey != nil,
            firstLegPlatformAccess: platformAccess
        )
    }

    /// Keep the loading state aligned with the current departure tiles and stop card.
    private var itinerarySkeleton: some View {
        ShellBusJourneySection.Skeleton(
            legCount: busJourneyLegs?.count ?? 1,
            showsDeparturePicker: trip.status != .cancelled
        )
    }

    private var directRideLeg: GoViewModel.JourneyLeg {
        .init(mode: trip.mode, lineCode: trip.lineCode, lineName: trip.lineName,
              tripNumber: trip.tripNumber, boardStopCode: from.stopCode,
              boardStopName: from.routeHeadlineName, alightStopCode: to.stopCode,
              alightStopName: to.routeHeadlineName, departDate: displayedDepartDate,
              arriveDate: displayedArriveDate,
              intermediateStops: derivedStops.filter {
                  $0.code != from.stopCode && $0.code != to.stopCode && !$0.isNotStopping
              }.map { .init(code: $0.code, name: $0.name, time: $0.date, isMajor: false) })
    }

    private func openJourneyStop(_ code: String) {
        guard let station = GOStation.station(forStopCode: code) else { return }
        stationDetailInitialTab = .details
        openStationDetail(mapStationPoint(for: station))
    }

    @ViewBuilder
    private var stopsTimelineContent: some View {
        if (!hasLoadedStops || viewModel.isLoading) && derivedStops.isEmpty {
            TripDetailLoadingSkeleton(label: "Loading stops")
        } else if let error = viewModel.error, derivedStops.isEmpty {
            Text(error)
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
                .padding(.top, 8)
        } else if derivedStops.isEmpty {
            Text("Pull down to refresh stop times.")
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
                .padding(.top, 8)
        } else {
            ShellStopSpine(stops: shellStopSpineItems, lineColor: lineColor, now: now, onSelectStop: openSpineStop)
        }
    }

    /// Tapping a stop in Where's My Train opens that station's detail.
    private func openSpineStop(_ index: Int) {
        let timeline = derivedStops
        guard timeline.indices.contains(index),
              let station = GOStation.station(forStopCode: timeline[index].code) else { return }
        stationDetailInitialTab = .details
        openStationDetail(mapStationPoint(for: station))
    }

    /// Same spine model as expanded schedule / My Trips rows (`ShellStopSpine`).
    private var shellStopSpineItems: [ShellStopItem] {
        let timeline = derivedStops
        guard !timeline.isEmpty else { return [] }
        let last = timeline.count - 1
        return timeline.enumerated().map { index, stop in
            let displayName = GOStation.station(forStopCode: stop.code)?.routeHeadlineName
                ?? GOStation.compactGlanceStationName(stop.name)
            return ShellStopItem(
                id: "\(stop.code)-\(index)",
                name: displayName,
                time: stop.time,
                stopDate: stop.date,
                isEndpoint: index == 0 || index == last,
                apiPassed: stop.passed,
                isNotStopping: stop.isNotStopping
            )
        }
    }

    private var tripStopSkipBannerText: String? {
        let skipped = derivedStops.filter(\.isNotStopping)
        guard !skipped.isEmpty else { return nil }

        let affectsBoarding = skipped.contains { LiveActivityStopProgress.passengerCodesMatch(from.stopCode, $0.code) }
        let affectsDestination = skipped.contains { LiveActivityStopProgress.passengerCodesMatch(to.stopCode, $0.code) }

        if affectsBoarding {
            let name = from.routeHeadlineName
            return String(localized: "GO isn’t stopping at \(name) on this run. Check another train or boarding stop before you head out.")
        }
        if affectsDestination {
            let name = to.routeHeadlineName
            return String(localized: "This train won’t stop at \(name). You may need a different trip to reach your destination.")
        }

        let names = skipped.map(\.name).prefix(3).joined(separator: ", ")
        let suffix = skipped.count > 3 ? String(localized: " and others") : ""
        return String(localized: "Some stops are skipped on this trip (\(names)\(suffix)). The train is still running.")
    }

    private func tripStopSkipBanner(text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ShellTheme.late)
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(ShellTheme.late.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Floating Liquid Glass controls

    @ViewBuilder
    private var floatingActionBar: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 12) { floatingActionBarContent }
                .padding(.top, 16)
                .background {
                    LinearGradient(
                        stops: [
                            .init(color: ShellTheme.sheetBackground.opacity(0), location: 0),
                            .init(color: ShellTheme.sheetBackground.opacity(0.85), location: 0.35),
                            .init(color: ShellTheme.sheetBackground, location: 0.75)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                }
        } else {
            floatingActionBarContent
                .padding(.top, 16)
                .background {
                    LinearGradient(
                        stops: [
                            .init(color: ShellTheme.sheetBackground.opacity(0), location: 0),
                            .init(color: ShellTheme.sheetBackground.opacity(0.85), location: 0.35),
                            .init(color: ShellTheme.sheetBackground, location: 0.75)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                }
        }
        #else
        floatingActionBarContent
            .padding(.top, 16)
            .background {
                LinearGradient(
                    stops: [
                        .init(color: ShellTheme.sheetBackground.opacity(0), location: 0),
                        .init(color: ShellTheme.sheetBackground.opacity(0.85), location: 0.35),
                        .init(color: ShellTheme.sheetBackground, location: 0.75)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            }
        #endif
    }

    private var floatingActionBarContent: some View {
        HStack(spacing: 8) {
            if !usesClosedDuoTripControls {
                secondaryActionCluster
                    .fixedSize(horizontal: true, vertical: false)
            }
            if !isHistoryTrip {
                addToMyTripsButton
            } else {
                Spacer(minLength: 0)
            }
            if usesClosedDuoTripControls {
                tripHeaderCloseButton
                    .frame(height: 56)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var addToMyTripsButton: some View {
        if #available(iOS 26.0, *) {
            addToMyTripsControl
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(isTrackedOnMyTrains ? .red : ShellTheme.accent)
        } else {
            addToMyTripsControl
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(isTrackedOnMyTrains ? .red : ShellTheme.accent)
        }
    }

    private var addToMyTripsForeground: Color {
        isTrackedOnMyTrains ? .white : ShellTheme.onAccent
    }

    private var addToMyTripsControl: some View {
        Button(action: toggleMyTrips) {
            HStack(spacing: 8) {
                if isChangingMyTrips { ProgressView().tint(addToMyTripsForeground) }
                else {
                    Image(systemName: isTrackedOnMyTrains ? "minus" : "plus")
                        .font(.system(size: 20, weight: .semibold))
                }
                Text(isTrackedOnMyTrains ? "Remove trip" : "Add to My Trips")
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .foregroundStyle(addToMyTripsForeground)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .frame(maxWidth: .infinity)
        .disabled(isChangingMyTrips || (!isTrackedOnMyTrains && !ScheduleResumePolicy.canSave(departure: trip.departDate, arrival: trip.arrivalDate)))
        .accessibilityLabel(isTrackedOnMyTrains ? "Remove trip from My Trips" : "Add to My Trips")
    }

    /// A shared trip link saves the trip to My Trips, so the person meeting the rider
    /// keeps it (and its live platform and alerts) without hunting for the button.
    /// Waits for the stops so the saved row matches one added by hand.
    private func addSharedTripIfNeeded() async {
        guard addsToMyTrips, !isTrackedOnMyTrains,
              entitlementManager.hasAccess(to: .savedTrips),
              ScheduleResumePolicy.canSave(departure: trip.departDate, arrival: trip.arrivalDate) else { return }
        for _ in 0..<20 where !hasLoadedStops {
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard !Task.isCancelled, !isTrackedOnMyTrains, !isChangingMyTrips else { return }
        isChangingMyTrips = true
        defer { isChangingMyTrips = false }
        await tracker.saveToMyTrains(reminderPayload, entitlementManager: entitlementManager)
        guard isTrackedOnMyTrains else { return }
        AppAnalytics.logEvent(.tripSaved(source: "shared_link", line: trip.lineCode))
        ShellHaptics.trainAdded()
        reminderToast = ReminderToast(message: String(localized: "Added to My Trips"), style: .success)
    }

    private func toggleMyTrips() {
        guard !isChangingMyTrips else { return }
        if isTrackedOnMyTrains {
            isChangingMyTrips = true
            Task { @MainActor in
                defer { isChangingMyTrips = false }
                await tracker.untrack(trip: trip, from: from, to: to)
                AppAnalytics.logEvent(.tripRemoved(source: "primary_action"))
                ShellHaptics.trainRemoved()
            }
            return
        }
        guard entitlementManager.hasAccess(to: .savedTrips) else {
            entitlementManager.presentPaywall(source: .savedTrips, bypassSessionLimit: true)
            return
        }
        isChangingMyTrips = true
        Task { @MainActor in
            defer { isChangingMyTrips = false }
            await tracker.saveToMyTrains(reminderPayload, entitlementManager: entitlementManager)
            if isTrackedOnMyTrains {
                AppAnalytics.logEvent(.tripSaved(source: "trip_detail", line: trip.lineCode))
                AppStoreReviewPromptCoordinator.shared.registerTripSavedFromDetail(payload: reminderPayload)
                ShellHaptics.trainAdded()
                settings.recordRecentRouteKey("\(from.stopCode)|\(to.stopCode)")
            } else {
                ShellHaptics.error()
                reminderToast = ReminderToast(message: tracker.lastError ?? String(localized: "Could not add this trip. Try again."), style: .error)
            }
        }
    }

    /// Glass cluster: Share · Remind · More (floating controls).
    private var secondaryActionCluster: some View {
        actionCluster(vertical: false)
    }

    private func actionCluster(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        return layout {
            TripShareButton(trip: trip, from: from, to: to, depart: scheduledDepartDate, arrive: scheduledArriveDate) {
                clusterIcon("square.and.arrow.up", vertical: vertical)
            }
            .accessibilityLabel("Share trip")

            if let reminder = activeReminder {
                Button {
                    Task { await cancelActiveReminder(reminder) }
                } label: {
                    if vertical {
                        clusterIcon("bell.fill", vertical: true)
                    } else {
                        reminderCountdownCluster(reminder.fireDate)
                    }
                }
                .accessibilityLabel("Cancel departure reminder")
            } else if canCreateReminder {
                Menu {
                    reminderMenuItems
                } label: {
                    clusterIcon("bell", vertical: vertical)
                }
                .accessibilityLabel("Set a reminder")
            }

            // Live data refreshes this screen every few seconds. Rebuilding an open menu
            // dropped taps (Report data issue often needed several tries), so the menu
            // only rebuilds when one of its options actually changes.
            ShellStableMenu(key: [
                isTrackedOnMyTrains, isLiveActivityOn, firstServiceMode == .train,
                entitlementManager.hasAccess(to: .tracking), vertical,
            ]) {
                ellipsisMenuItems
            } label: {
                clusterIcon("ellipsis", vertical: vertical)
            }
            .equatable()
            .accessibilityLabel("More options")
        }
        .padding(.horizontal, vertical ? 0 : 6)
        .padding(.vertical, vertical ? 6 : 0)
        .frame(width: vertical ? 56 : nil, height: vertical ? nil : 56)
        .shellDetailGlassCapsule()
    }

    private func clusterIcon(_ systemName: String, vertical: Bool = false) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(ShellTheme.primaryText)
            .frame(width: vertical ? 54 : 44, height: vertical ? 44 : 54)
            .contentShape(Rectangle())
    }

    private var isLiveActivityOn: Bool { trackingState.hasLiveActivity }

    private var isTrackedOnMyTrains: Bool { trackingState.isSaved }

    private var activeReminder: PendingTripReminder? {
        guard trackingState.reminderFireDate != nil else { return nil }
        return reminderManager.activeReminder(forTripID: trip.id, now: now)
    }

    private func reminderCountdownCluster(_ fireDate: Date) -> some View {
        VStack(spacing: 2) {
            Text(reminderCountdownText(until: fireDate))
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ShellTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("REMIND")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(ShellTheme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
        }
        .frame(width: 54, height: 54)
        .contentShape(Rectangle())
    }

    private func reminderCountdownText(until fireDate: Date) -> String {
        let seconds = max(0, Int(fireDate.timeIntervalSince(now)))
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rem = minutes % 60
        return rem == 0 ? "\(hours)h" : "\(hours)h \(rem) min"
    }

    @MainActor
    private func cancelActiveReminder(_ reminder: PendingTripReminder) async {
        await reminderManager.cancelReminder(id: reminder.id)
        AppAnalytics.logEvent(.tripReminderCancelled)
        ShellHaptics.lightImpact()
        reminderToast = ReminderToast(message: String(localized: "Reminder cancelled"), style: .success)
    }

    @ViewBuilder
    private var reminderMenuItems: some View {
        Button("5 minutes before") { Task { await scheduleReminder(.fiveMinutes) } }
        Button("15 minutes before") { Task { await scheduleReminder(.fifteenMinutes) } }
        Button("30 minutes before") { Task { await scheduleReminder(.thirtyMinutes) } }
        Button("45 minutes before") { Task { await scheduleReminder(.fortyFiveMinutes) } }
        Button("1 hour before") { Task { await scheduleReminder(.oneHour) } }
    }

    @ViewBuilder
    private var ellipsisMenuItems: some View {
        // Menu presents items in reverse declaration order — declare bottom-of-sheet rows first.
        if isTrackedOnMyTrains {
            deleteTrainMenuButton
        }

        Button {
            // Present after the menu finishes closing. Setting the sheet while the menu is
            // still animating away sometimes made UIKit drop the presentation (tap did nothing).
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                guard dataIssueReport == nil else { return }
                reportDataIssue()
            }
        } label: {
            Label("Report data issue", systemImage: "exclamationmark.bubble")
        }

        if firstServiceMode == .train {
            Section {
                Menu {
                    Picker("Live Activity", selection: Binding(
                        get: { isLiveActivityOn },
                        set: { setLiveActivity(on: $0) }
                    )) {
                        Text("On").tag(true)
                        Text("Off").tag(false)
                    }
                } label: {
                    Text("Live Activity")
                    Text(isLiveActivityOn ? "On" : "Off")
                    Image(systemName: "bolt.fill")
                }
            }
        }

        Section {
            Menu {
                stopsInfoMenuButtons
            } label: {
                Label("Stops info", systemImage: "list.bullet.rectangle")
            }

            Menu {
                Button {
                    openInMaps(destination: from)
                } label: {
                    Label("Open to \(from.routeHeadlineName)", systemImage: "tram.fill")
                }
                Button {
                    openInMaps(destination: to)
                } label: {
                    Label("Open to \(to.routeHeadlineName)", systemImage: "mappin.and.ellipse")
                }
            } label: {
                Label("Open in Maps", systemImage: "map")
            }

            Menu {
                Button {
                    callGOTransit()
                } label: {
                    Label("Call GO Transit", systemImage: "phone.fill")
                }
                Button {
                    openGOContact()
                } label: {
                    Label("Visit gotransit.com", systemImage: "safari")
                }
            } label: {
                Label("Contact GO Transit", systemImage: "phone")
            }
        }

        TripShareButton(trip: trip, from: from, to: to, depart: scheduledDepartDate, arrive: scheduledArriveDate) {
            Label("Share trip", systemImage: "square.and.arrow.up")
        }

        if !entitlementManager.hasAccess(to: .tracking) {
            Button {
                entitlementManager.presentPaywall(source: .tracking, bypassSessionLimit: true)
            } label: {
                Label("Get Pro", systemImage: "sparkles")
            }
        }
    }

    private var deleteTrainMenuButton: some View {
        Button(role: .destructive) {
            removeTrip()
        } label: {
            Label {
                Text("Delete trip")
            } icon: {
                Image(systemName: "trash")
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(.red)
            }
        }
        .tint(.red)
    }

    @ViewBuilder
    private var stopsInfoMenuButtons: some View {
        Button {
            openStationDetail(mapStationPoint(for: from))
        } label: {
            Label("Origin · \(from.routeHeadlineName)", systemImage: "tram.fill")
        }
        Button {
            openStationDetail(mapStationPoint(for: to))
        } label: {
            Label("Destination · \(to.routeHeadlineName)", systemImage: "flag.checkered")
        }
        ForEach(derivedStops.indices.filter { $0 > 0 && $0 < derivedStops.count - 1 }, id: \.self) { index in
            let stop = derivedStops[index]
            if let station = GOStation.station(forStopCode: stop.code) {
                Button {
                    openStationDetail(mapStationPoint(for: station))
                } label: {
                    Label(stop.name, systemImage: "circle.fill")
                }
            }
        }
    }

    /// Toggle the Live Activity / tracking state from the More menu.
    private func setLiveActivity(on: Bool) {
        Task {
            if on {
                guard NetworkMonitor.shared.isConnected else {
                    ShellHaptics.error()
                    reminderToast = ReminderToast(
                        message: String(localized: "Cannot track while offline"),
                        style: .error
                    )
                    return
                }
                guard entitlementManager.hasAccess(to: .tracking) else {
                    entitlementManager.presentPaywall(source: .tracking, bypassSessionLimit: true)
                    return
                }
                guard TrainTrackingManager.isWithinLiveTrackingWindow(reminderPayload) else {
                    // Too far out: keep the trip saved, start the card later.
                    await tracker.track(reminderPayload)
                    ShellHaptics.selection()
                    reminderToast = ReminderToast(
                        message: String(localized: "Live Activity starts 3 hours before departure"),
                        style: .success
                    )
                    return
                }
                ShellHaptics.liveActivityStarted()
                await tracker.track(reminderPayload)
                if tracker.hasLiveActivity(trip: trip, from: from, to: to) {
                    AppAnalytics.logEvent(.tripTrackingStarted)
                }
            } else if tracker.hasLiveActivity(trip: trip, from: from, to: to) {
                ShellHaptics.liveActivityStopped()
                await tracker.pauseLiveActivity(trip: trip, from: from, to: to)
                AppAnalytics.logEvent(.tripTrackingPaused)
            }
        }
    }

    /// Closes the pane in the wide layout, or dismisses the sheet.
    private func close() {
        if let paneClose { paneClose() } else { dismiss() }
    }

    /// Remove the trip from My Trips (ends the Live Activity) and close the sheet.
    private func removeTrip() {
        Task {
            ShellHaptics.trainRemoved()
            await tracker.untrack(trip: trip, from: from, to: to)
            AppAnalytics.logEvent(.tripRemoved(source: "menu"))
            close()
        }
    }

    private func callGOTransit() {
        guard let url = URL(string: "tel:+18884386646") else { return }
        openURL(url)
    }

    private func openGOContact() {
        guard let url = URL(string: "https://www.gotransit.com/en/contact-us") else { return }
        openURL(url)
    }

    /// Opens driving directions to the station in the user's preferred maps app.
    ///
    /// iOS exposes no API for the OS-level "default" maps app, so we detect which
    /// third-party maps apps are installed (via `canOpenURL`, declared in
    /// `LSApplicationQueriesSchemes`) and prefer Google Maps, then Waze, then fall
    /// back to Apple Maps. We reverse-geocode the station coordinate first so Maps
    /// shows the station's real street address rather than a bare lat/long pin.
    private func openInMaps(destination station: GOStation) {
        Task { await presentDirections(to: station) }
    }

    @MainActor
    private func presentDirections(to station: GOStation) async {
        let coordinate = CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude)
        let placemark = await reverseGeocodedPlacemark(for: coordinate)
        let address = placemark.flatMap(formattedAddress)
        let application = UIApplication.shared

        // Prefer the resolved address so third-party apps drop a labelled pin;
        // fall back to precise coordinates when geocoding is unavailable.
        let coordinateParam = "\(station.latitude),\(station.longitude)"
        let daddr = address?
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? coordinateParam

        if let googleMaps = URL(string: "comgooglemaps://?daddr=\(daddr)&directionsmode=driving"),
           application.canOpenURL(googleMaps) {
            openURL(googleMaps)
            return
        }

        if let waze = URL(string: "waze://?ll=\(coordinateParam)&navigate=yes"),
           application.canOpenURL(waze) {
            openURL(waze)
            return
        }

        let mkPlacemark = placemark.map(MKPlacemark.init(placemark:))
            ?? MKPlacemark(coordinate: coordinate)
        let mapItem = MKMapItem(placemark: mkPlacemark)
        mapItem.name = station.displayName
        mapItem.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
    }

    /// Best-effort reverse geocode of a station coordinate to a postal placemark.
    private func reverseGeocodedPlacemark(for coordinate: CLLocationCoordinate2D) async -> CLPlacemark? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return try? await CLGeocoder().reverseGeocodeLocation(location).first
    }

    /// Compact single-line street address from a reverse-geocoded placemark.
    private func formattedAddress(_ placemark: CLPlacemark) -> String? {
        let street = [placemark.subThoroughfare, placemark.thoroughfare]
            .compactMap { $0 }
            .joined(separator: " ")
        let parts = [street.isEmpty ? nil : street, placemark.locality, placemark.administrativeArea]
            .compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private func reportDataIssue() {
        let isBus = firstServiceMode == .bus
        let tripLine = trip.displayTripNumber.map { "Trip \($0)" }
        let lineCode = busJourneyLegs?.first?.lineCode ?? trip.lineCode
        let lineName = busJourneyLegs?.first?.lineName ?? trip.lineName ?? GOLine.find(code: lineCode)?.name
        let routeLabel = "\(from.displayName) → \(to.displayName)"
        let modeLabel = isBus ? "Bus \(lineCode ?? "")".trimmingCharacters(in: .whitespaces) : (lineName ?? "GO train")
        let title = [tripLine ?? modeLabel, routeLabel].joined(separator: " · ")
        let heading = tripLine.map { String(localized: "Noticed an issue with \($0)?") } ?? String(localized: "Noticed an issue with this trip?")

        let when = Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: TimeZone(identifier: "America/Toronto") ?? .current)
        let statusText = [displayedStatus.label, displayedStatusDetail].compactMap { $0 }.joined(separator: " · ")
        var summary: [(name: String, value: String)] = [
            ("Mode", isBus ? "Bus" : "Train"),
            ("Line", [lineCode, lineName].compactMap { $0 }.joined(separator: " · ")),
            ("Trip", trip.tripNumber ?? "None"),
            ("Scheduled", "\(scheduledDepartDate.formatted(when)) → \(scheduledArriveDate.formatted(.dateTime.hour().minute()))"),
            ("Shown", "\(displayedDepartDate.formatted(when)) → \(displayedArriveDate.formatted(.dateTime.hour().minute()))"),
            ("Status", statusText),
            ("Platform", resolvedPlatform ?? resolvedLikelyPlatform.map { "Likely \($0)" } ?? "None"),
            ("Live data", isCorridorLiveReady ? "Loaded" : "Not loaded"),
        ]
        if let delay = viewModel.liveDelaySeconds { summary.append(("Live delay", "\(delay / 60) min")) }
        if let station = viewModel.liveAtStationCode { summary.append(("Vehicle at", station)) }
        if let coordinate = viewModel.liveTrainCoordinate {
            summary.append(("Vehicle position", String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)))
        }

        let snapshot = DataIssueTripSnapshot(
            capturedAt: Date(),
            mode: isBus ? "bus" : "train",
            tripNumber: trip.tripNumber,
            lineCode: lineCode,
            lineName: lineName,
            fromCode: from.stopCode,
            fromName: from.displayName,
            toCode: to.stopCode,
            toName: to.displayName,
            listDeparture: trip.departDate,
            listArrival: trip.arrivalDate,
            scheduledDeparture: scheduledDepartDate,
            scheduledArrival: scheduledArriveDate,
            shownDeparture: displayedDepartDate,
            shownArrival: displayedArriveDate,
            shownDuration: displayedDuration,
            shownStatus: String(describing: displayedStatus),
            shownStatusDetail: displayedStatusDetail,
            listStatus: String(describing: trip.status),
            listStatusDetail: trip.statusDetail,
            shownPlatform: resolvedPlatform,
            livePlatform: viewModel.liveUnionPlatform,
            schedulePlatform: boardingPlatform,
            listPlatform: trip.platform,
            likelyPlatform: trip.likelyPlatform,
            likelyPlatformConfidence: trip.likelyPlatformConfidence,
            likelyPlatformSampleSize: trip.likelyPlatformSampleSize,
            isLiveReady: isCorridorLiveReady,
            liveStatus: viewModel.liveStatus.map { String(describing: $0) },
            liveStatusDetail: viewModel.liveStatusDetail,
            liveDelaySeconds: viewModel.liveDelaySeconds,
            liveAtStationCode: viewModel.liveAtStationCode,
            liveIsInMotion: viewModel.liveIsInMotion,
            liveVehicleCoordinate: viewModel.liveTrainCoordinate.map { .init(latitude: $0.latitude, longitude: $0.longitude) },
            liveVehicleCourse: viewModel.liveTrainCourse,
            liveMapLastUpdated: liveMapLastUpdated,
            liveVehicle: viewModel.liveActiveTrain,
            coachCount: viewModel.coachCount,
            isExpress: trip.isExpress,
            loadError: viewModel.error,
            stops: derivedStops.map {
                .init(code: $0.code, name: $0.name, time: $0.time, scheduledTime: $0.scheduledTime,
                      actualTime: $0.actualTime, date: $0.date, passed: $0.passed, isNotStopping: $0.isNotStopping)
            },
            journeyLegs: busJourneyLegs,
            tripPayload: reminderPayload
        )

        let fallbackMail = SupportMail(
            subject: "\(AppBranding.displayName) data issue",
            prompt: "Hi Harry, here's what looks wrong on this trip:",
            context: [title] + summary.map { "\($0.name): \($0.value)" }
        )
        dataIssueReport = DataIssueReportContext(
            title: title, heading: heading, isBus: isBus,
            summary: summary.filter { !$0.value.isEmpty },
            snapshot: snapshot, fallbackMail: fallbackMail
        )
    }

    private func openAlternateTrip(_ alternate: GoViewModel.GoTrip) {
        let payload = TripPayloadFactory.makePayload(
            trip: alternate,
            from: from,
            to: to,
            hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager, tripID: alternate.id)
        )
        guard let selection = ShellTripFactory.selection(from: payload) else { return }
        navigation.presentTripDetail(selection, source: .alternateTrip)
    }

    // MARK: - Ported live-time logic (mirrors TripDetailView)

    /// Cached, derived stop timeline (see `recomputeDerivedStops`).
    private struct DerivedStop: Equatable {
        let code: String
        let name: String
        let time: String
        let scheduledTime: String?
        let actualTime: String?
        let date: Date
        let passed: Bool
        let isNotStopping: Bool
    }

    private func computeStopTimeline() -> [DerivedStop] {
        let firstLegStops: [GoViewModel.TimelineStop]? = busJourneyLegs?.first.map { leg in
            let board = GoViewModel.TimelineStop(code: leg.boardStopCode ?? from.stopCode,
                name: leg.boardStopName ?? from.displayName, time: leg.departDate ?? trip.departDate,
                isMajor: true, isPassed: false)
            let alight = GoViewModel.TimelineStop(code: leg.alightStopCode ?? to.stopCode,
                name: leg.alightStopName ?? to.displayName, time: leg.arriveDate ?? trip.arrivalDate,
                isMajor: true, isPassed: false)
            return [board] + leg.intermediateStops.compactMap { stop in
                guard let time = stop.time else { return nil }
                return GoViewModel.TimelineStop(code: stop.code, name: stop.name, time: time,
                    isMajor: stop.isMajor, isPassed: false)
            } + [alight]
        }
        let source = viewModel.stops.isEmpty ? (firstLegStops ?? trip.timelineStops ?? []) : viewModel.stops
        let glanceDelay = viewModel.liveDelaySeconds
        let gpsPassedThroughIndex = liveGPSPassedThroughIndex(in: source)

        return source.enumerated().map { index, stop in
            let scheduled = stop.scheduledTime ?? stop.time
            let live: Date = {
                if let glanceDelay, glanceDelay >= 60 {
                    return scheduled.addingTimeInterval(TimeInterval(glanceDelay))
                }
                if let actual = stop.actualTime { return actual }
                return stop.time
            }()
            let dual = abs(live.timeIntervalSince(scheduled)) >= 45
            let passedByClock = stop.isPassed || live <= now
            let passed: Bool = {
                if let gpsPassedThroughIndex { return index <= gpsPassedThroughIndex }
                return passedByClock
            }()
            return DerivedStop(
                code: stop.code,
                name: stop.name,
                time: live.formattedTransitTime(using: settings.timeFormat),
                scheduledTime: dual ? scheduled.formattedTransitTime(using: settings.timeFormat) : nil,
                actualTime: dual ? live.formattedTransitTime(using: settings.timeFormat) : nil,
                date: live,
                passed: passed,
                isNotStopping: stop.isNotStopping
            )
        }
    }

    /// Recompute derived stops + map pins once per data/minute change instead of
    /// per body pass (keeps the sheet drag gesture responsive during load).
    private func recomputeDerivedStops() {
        let stops = computeStopTimeline()
        if stops != derivedStops {
            derivedStops = stops
            if Self.showsRouteDetailMap {
                derivedMapPins = computeMapStopPins(from: stops)
            } else {
                derivedMapPins = []
            }
        }
        lastDerivedMinute = minuteBucket(now)
    }

    private func minuteBucket(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    private func liveGPSPassedThroughIndex(in stops: [GoViewModel.TimelineStop]) -> Int? {
        guard let coordinate = viewModel.liveTrainCoordinate, stops.count >= 2 else { return nil }

        let firstCode = stops.first?.code ?? from.stopCode
        let lastCode = stops.last?.code ?? to.stopCode
        let fallbackCoords = stops.compactMap { stop -> CLLocationCoordinate2D? in
            guard let stn = GOStation.station(forStopCode: stop.code), stn.hasCoordinates else { return nil }
            return CLLocationCoordinate2D(latitude: stn.latitude, longitude: stn.longitude)
        }
        let trackCoords = (firstServiceMode == .bus)
            ? fallbackCoords
            : GORailTrackShapes.corridorCoordinates(
                lineCode: trip.lineCode,
                fromCode: firstCode,
                toCode: lastCode,
                fallback: fallbackCoords
            )

        guard let trainSplit = GORailTrackShapes.splitPolyline(trackCoords, at: coordinate),
              trainSplit.perpendicularDistanceMeters <= 2_500 else {
            return nil
        }

        // If the train is still at or upstream of the boarding stop (within 100m of track start),
        // no stops on the passenger's corridor have been passed yet.
        if trainSplit.distanceAlongMeters < 100 {
            return -1
        }

        var passedIndex = 0
        let lastStopIdx = stops.count - 1
        for (index, stop) in stops.enumerated() where index > 0 {
            guard let station = GOStation.station(forStopCode: stop.code), station.hasCoordinates else { continue }
            let stationCoord = CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude)
            guard let stopSplit = GORailTrackShapes.splitPolyline(trackCoords, at: stationCoord) else { continue }
            let threshold = index == lastStopIdx
                ? max(0, stopSplit.distanceAlongMeters - 200)
                : stopSplit.distanceAlongMeters + 100
            if trainSplit.distanceAlongMeters >= threshold {
                passedIndex = index
            } else {
                break
            }
        }
        return passedIndex
    }

    private struct MapStopPin: Identifiable {
        let id: String
        let name: String
        let coordinate: CLLocationCoordinate2D
        let passed: Bool
        let isBoardingStop: Bool
        let isDestination: Bool
    }

    private func computeMapStopPins(from stops: [DerivedStop]) -> [MapStopPin] {
        let last = stops.count - 1
        return stops.enumerated().compactMap { index, stop in
            guard let station = GOStation.station(forStopCode: stop.code) else { return nil }
            return MapStopPin(
                id: stop.code,
                name: stop.name,
                coordinate: CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude),
                passed: stop.passed,
                isBoardingStop: index == 0,
                isDestination: index == last
            )
        }
    }

    private var mapCoordinates: [CLLocationCoordinate2D] {
        let pinCoords = derivedMapPins.map(\.coordinate)
        guard firstServiceMode != .bus else { return pinCoords }
        let firstCode = derivedMapPins.first?.id ?? from.stopCode
        let lastCode = derivedMapPins.last?.id ?? to.stopCode
        return GORailTrackShapes.corridorCoordinates(
            lineCode: trip.lineCode,
            fromCode: firstCode,
            toCode: lastCode,
            fallback: pinCoords
        )
    }

    /// Single-path split of `mapCoordinates` into `(passed, upcoming)` plus the snapped train coordinate.
    private var mapTrackSplitState: (
        passed: [CLLocationCoordinate2D],
        upcoming: [CLLocationCoordinate2D],
        trainCoordinate: CLLocationCoordinate2D?
    ) {
        let track = mapCoordinates
        guard track.count >= 2 else {
            return ([], [], viewModel.liveTrainCoordinate)
        }

        if let rawTrain = viewModel.liveTrainCoordinate,
           let split = GORailTrackShapes.splitPolyline(track, at: rawTrain) {
            // When the live train is on the passenger's corridor track, snap it to the track
            // and split the single polyline right at the train icon.
            if split.perpendicularDistanceMeters <= 1_200 {
                if split.distanceAlongMeters <= 30 {
                    let trainPin = split.perpendicularDistanceMeters <= 250 ? split.splitPoint : rawTrain
                    return ([], track, trainPin)
                }
                return (split.passed, split.upcoming, split.splitPoint)
            }
            // Train is upstream/downstream off the passenger's slice (e.g. still approaching boarding stop).
            if split.progressFraction <= 0.02 {
                return ([], track, rawTrain)
            } else if split.progressFraction >= 0.98 {
                return (track, [], rawTrain)
            }
        }

        guard let firstOpen = derivedMapPins.firstIndex(where: { !$0.passed }) else {
            return (track, [], viewModel.liveTrainCoordinate)
        }
        if firstOpen == 0 {
            return ([], track, viewModel.liveTrainCoordinate)
        }
        let lastPassedCoord = derivedMapPins[firstOpen - 1].coordinate
        if let split = GORailTrackShapes.splitPolyline(track, at: lastPassedCoord) {
            return (split.passed, split.upcoming, viewModel.liveTrainCoordinate)
        }
        return (
            derivedMapPins.prefix(firstOpen).map(\.coordinate),
            derivedMapPins.suffix(from: max(0, firstOpen - 1)).map(\.coordinate),
            viewModel.liveTrainCoordinate
        )
    }

    /// Solid = track the train has already run past; faded = track still ahead on your trip.
    private var mapPassedCoordinates: [CLLocationCoordinate2D] {
        mapTrackSplitState.passed
    }

    private var mapUpcomingCoordinates: [CLLocationCoordinate2D] {
        mapTrackSplitState.upcoming
    }

    private var displayedTrainHeading: Double? {
        if let course = viewModel.liveTrainCourse { return course }
        guard let coordinate = displayedTrainCoordinate else { return nil }
        return TrainMapHeading.routeBearing(at: coordinate, route: mapCoordinates)
    }

    private var displayedTrainCoordinate: CLLocationCoordinate2D? {
        mapTrackSplitState.trainCoordinate
    }

    /// Hide a station dot when the train marker would sit underneath it.
    private var visibleMapStopPins: [MapStopPin] {
        guard let train = displayedTrainCoordinate else { return derivedMapPins }
        let trainLocation = CLLocation(latitude: train.latitude, longitude: train.longitude)
        return derivedMapPins.filter { pin in
            let station = CLLocation(latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude)
            return trainLocation.distance(from: station) > 180
        }
    }

    /// Keep corridor hero on the Routes row until Schedule/Trip + Glance both land — one update, not a mid-load flip.
    private var isCorridorLiveReady: Bool {
        busJourneyLegs == nil && hasLoadedStops && hasLoadedLive
    }

    private var displayedCorridorDates: (depart: Date, arrive: Date) {
        guard isCorridorLiveReady else { return (trip.departDate, trip.arrivalDate) }
        return viewModel.displayedCorridorDates(fallbackDepart: trip.departDate, fallbackArrive: trip.arrivalDate)
    }

    private var scheduledCorridorDates: (depart: Date, arrive: Date) {
        guard isCorridorLiveReady else { return (trip.departDate, trip.arrivalDate) }
        return viewModel.scheduledCorridorDates(fallbackDepart: trip.departDate, fallbackArrive: trip.arrivalDate)
    }

    private var displayedDepartDate: Date { displayedCorridorDates.depart }
    private var displayedArriveDate: Date { displayedCorridorDates.arrive }
    private var scheduledDepartDate: Date { scheduledCorridorDates.depart }
    private var scheduledArriveDate: Date { scheduledCorridorDates.arrive }

    private var corridorLiveTimeColor: Color {
        if isBoardingAtOrigin { return ShellTheme.onTime }
        switch displayedStatus {
        case .delayed: return ShellTheme.late
        case .early:   return ShellTheme.onTime
        default:       return ShellTheme.primaryText
        }
    }

    private var displayedDuration: String {
        guard isCorridorLiveReady else { return trip.duration }
        return viewModel.displayedDurationLabel(
            fallbackDepart: trip.departDate,
            fallbackArrive: trip.arrivalDate,
            fallbackDuration: trip.duration
        )
    }

    private var isBoardingAtOrigin: Bool {
        guard isCorridorLiveReady else { return trip.status == .boarding }
        return viewModel.isBoardingAtOrigin(
            fromCode: from.stopCode,
            fallbackDepart: displayedDepartDate,
            now: now
        )
    }

    private var displayedStatus: DepartureStatus {
        if viewModel.isTripCancelled { return .cancelled }
        guard isCorridorLiveReady else { return trip.status }
        return viewModel.resolvedLiveStatus(fromCode: from.stopCode, fallbackDepart: displayedDepartDate, now: now)
            ?? trip.status
    }

    private var displayedStatusDetail: String? {
        if viewModel.isTripCancelled { return nil }
        guard isCorridorLiveReady else { return trip.statusDetail }
        if isBoardingAtOrigin { return nil }
        return viewModel.liveStatusDetail ?? trip.statusDetail
    }

    private var canCreateReminder: Bool {
        displayedStatus != .departed && displayedStatus != .cancelled && displayedDepartDate > Date()
    }

    private var reminderPayload: TripReminderPayload {
        if busJourneyLegs != nil || trip.mode == .bus {
            return TripPayloadFactory.makePayload(trip: trip, from: from, to: to,
                hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager, tripID: trip.id))
        }
        let codes = derivedStops.map(\.code).filter { !$0.isEmpty }
        let scheduled = viewModel.scheduledCorridorDates(fallbackDepart: trip.departDate, fallbackArrive: trip.arrivalDate)
        return TripReminderPayload(
            id: TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to),
            routeLabel: "\(from.displayName) → \(to.displayName)",
            fromCode: from.stopCode,
            toCode: to.stopCode,
            fromName: from.displayName,
            toName: to.displayName,
            departureDate: scheduled.depart,
            arrivalDate: scheduled.arrive,
            lineName: trip.lineName ?? GOLine.find(code: trip.lineCode)?.name ?? "GO",
            lineCode: trip.lineCode,
            tripNumber: trip.tripNumber,
            platformText: ProFeatureGate.platformTextForPayload(
                platform: resolvedPlatform,
                likelyPlatform: resolvedLikelyPlatform,
                hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager, tripID: trip.id),
                fromStop: from.stopCode,
                toStop: to.stopCode,
                lineCode: trip.lineCode,
                destination: to.stopCode
            ),
            statusLabel: displayedStatus.label,
            statusDetail: displayedStatusDetail,
            mode: "train",
            stopCodes: codes.count >= 2 ? codes : [from.stopCode, to.stopCode],
            terminusStopCode: TripCorridorTerminus.resolvedTerminusStopCode(for: trip)
        )
    }

    /// Trailing time phrase for depart/arrive. Future keeps the verb ("Arrives in 54m");
    /// past reads as a natural timestamp ("2 min ago", String(localized: "yesterday"), "10:45 PM", "Oct 18")
    /// since the leading status word already carries "Arrived"/"Departed".
    private func relativeEventPhrase(_ event: RelativeEvent, date: Date) -> String {
        let seconds = date.timeIntervalSince(now)

        if seconds <= 0 {
            return pastTimePhrase(date: date)
        }

        let countdown = compactHM(minutes: max(0, Int(seconds / 60)))
        return event == .depart ? String(localized: "Departs in \(countdown)") : String(localized: "Arrives in \(countdown)")
    }

    /// Natural past timestamp used after the "Arrived"/"Departed" leading word:
    /// String(localized: "just now"), "2 min ago", "10:45 PM" (today), String(localized: "yesterday"), or "Oct 18".
    private func pastTimePhrase(date: Date) -> String {
        let secondsAgo = max(0, -date.timeIntervalSince(now))
        if secondsAgo < 60 { return String(localized: "just now") }

        let minutesAgo = Int(secondsAgo / 60)
        if minutesAgo < 60 { return String(localized: "\(minutesAgo) min ago") }

        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return date.formattedTransitTime(using: settings.timeFormat)
        }
        if calendar.isDateInYesterday(date) {
            return String(localized: "yesterday")
        }

        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let style = Date.FormatStyle(locale: .autoupdatingCurrent).month(.abbreviated).day()
        return date.formatted(sameYear ? style : style.year())
    }

    /// e.g. 62 → `1h 2min`, 45 → `45 min`
    private func compactHM(minutes: Int) -> String {
        if minutes > 24 * 60 {
            let days = minutes / (24 * 60)
            return days == 1 ? String(localized: "1 day") : String(localized: "\(days) days")
        }
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60
        let rem = minutes % 60
        if rem == 0 { return "\(hours)h" }
        return "\(hours)h \(rem) min"
    }

    private func updateMapCamera(includeLiveTrain: Bool = false) {
        guard isTripMapMounted || isExpandedMapMounted else { return }
        var coordinates = mapCoordinates
        if includeLiveTrain, let train = viewModel.liveTrainCoordinate {
            coordinates.append(train)
        }
        guard let first = coordinates.first else { return }
        var minLat = first.latitude, maxLat = first.latitude
        var minLon = first.longitude, maxLon = first.longitude
        for coordinate in coordinates {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
        }
        mapPosition = .region(
            MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
                span: MKCoordinateSpan(
                    latitudeDelta: max(0.04, (maxLat - minLat) * 1.4),
                    longitudeDelta: max(0.04, (maxLon - minLon) * 1.4)
                )
            )
        )
    }

    @MainActor
    private func scheduleReminder(_ leadTime: ReminderLeadTime) async {
        do {
            let message = try await ReminderManager.shared.scheduleReminder(for: reminderPayload, leadTime: leadTime)
            AppAnalytics.logEvent(.tripReminderCreated)
            AppStoreReviewPromptCoordinator.shared.registerReminderScheduled()
            ShellHaptics.success()
            reminderToast = ReminderToast(message: message, style: .success)
        } catch {
            if let reminderError = error as? ReminderError, reminderError == .premiumRequired {
                entitlementManager.presentPaywall(source: .reminders)
            }
            ShellHaptics.error()
            reminderToast = ReminderToast(message: error.localizedDescription, style: .error)
        }
    }
}

/// Accent live-position marker for the light route map.
private struct ShellLiveTrainMarker: View {
    let lineColor: Color
    let formation: MapTrainFormation?
    let heading: Double
    let rail: ProjectedRail?

    var body: some View {
        ZStack {
            Circle().fill(lineColor.opacity(0.2)).frame(width: 36, height: 36)
            if let formation {
                Canvas { context, size in
                    context.translateBy(x: size.width / 2, y: size.height / 2)
                    context.withCGContext { formation.draw(in: $0, heading: heading * .pi / 180, spacing: 13, project: rail?.point) }
                }
                .frame(width: 166, height: 166)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            } else {
                Image("GOTrainMapTop")
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 64)
                    .rotationEffect(.degrees(heading))
                    .accessibilityHidden(true)
            }
        }
        .shadow(color: .black.opacity(0.22), radius: 4, y: 1)
        .accessibilityLabel("Train position")
    }
}

// MARK: - Liquid Glass helpers

private extension View {
    @ViewBuilder
    func shellDetailGlassCapsule(disabled: Bool = false) -> some View {
        if disabled {
            self
        } else {
            shellGlassCapsule()
        }
    }
}


/// Lightweight placeholders shared by the trip sheet's independently loaded sections.
struct TripDetailLoadingSkeleton: View {
    let label: String

    var body: some View {
        VStack(spacing: 16) {
            ForEach(0..<3) { index in
                HStack(spacing: 12) {
                    Circle().frame(width: 12, height: 12)
                    RoundedRectangle(cornerRadius: 4)
                        .frame(width: index == 1 ? 120 : 160, height: 12)
                    Spacer(minLength: 8)
                    RoundedRectangle(cornerRadius: 4)
                        .frame(width: 40, height: 12)
                }
            }
        }
        .foregroundStyle(.quaternary)
        .frame(maxWidth: .infinity)
        .shimmering()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(LocalizedStringKey(label)))
    }
}

private struct ShellPaneCloseOnLeadingEdgeKey: EnvironmentKey {
    static let defaultValue = false
}

private struct ShellPaneCloseKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    /// The landscape phone pane keeps its close clear of the right status column.
    var shellPaneCloseOnLeadingEdge: Bool {
        get { self[ShellPaneCloseOnLeadingEdgeKey.self] }
        set { self[ShellPaneCloseOnLeadingEdgeKey.self] = newValue }
    }

    /// Set when the view is shown in the wide layout's pane rather than a sheet,
    /// where `dismiss` has nothing to dismiss; close buttons call this instead.
    var shellPaneClose: (() -> Void)? {
        get { self[ShellPaneCloseKey.self] }
        set { self[ShellPaneCloseKey.self] = newValue }
    }
}


/// A `Menu` that skips re-rendering while `key` is unchanged, so parent refreshes
/// don't rebuild it (and swallow taps) while it is open.
struct ShellStableMenu<Content: View, MenuLabel: View>: View, Equatable {
    let key: [AnyHashable]
    @ViewBuilder let content: () -> Content
    @ViewBuilder let label: () -> MenuLabel

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.key == rhs.key }

    var body: some View {
        Menu(content: content, label: label)
    }
}
