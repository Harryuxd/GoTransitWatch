//
//  StationDetailSheet.swift
//  Go Transit-Tracker
//
//  Map station bottom sheet with GO Transit–style sections:
//  Details · Facilities · Departures · Alerts. Section chrome uses Riot Mobile–
//  style rounded section pills and a destination menu for the train board.
//  Amenities prefer Metrolinx GTFS `stop_amenities.txt`, then enrich with
//  gotransit.com page data plus Metrolinx NextService / alerts.
//  Carrier marks: bundled GO Transit + VIA Rail logos via BrandLogos.
//

import PostHog
import SwiftUI
import CoreLocation
import Combine
import MapKit

// MARK: - Appearance (map dark vs V2 shell light)

enum StationDetailAppearance {
    case mapDark
    case shellLight
}

private struct StationDetailPalette {
    let background: Color
    let elevated: Color
    let primary: Color
    let accent: Color
    let onAccent: Color
    let chipInset: Color
    let divider: Color
    let cardBorder: Color?

    static let mapDark = StationDetailPalette(
        background: Color.ink,
        elevated: Color.elevatedInk,
        primary: Color.paper,
        accent: Color.lime,
        onAccent: Color.contrastTextOnLime,
        chipInset: Color.ink.opacity(0.45),
        divider: Color.paper.opacity(0.08),
        cardBorder: nil
    )

    static let shellLight = StationDetailPalette(
        background: ShellTheme.sheetBackground,
        elevated: ShellTheme.cardBackground,
        primary: ShellTheme.primaryText,
        accent: ShellTheme.accent,
        onAccent: ShellTheme.onAccent,
        chipInset: ShellTheme.accentSoft,
        divider: ShellTheme.cardBorder,
        cardBorder: ShellTheme.cardBorder
    )
}

// MARK: - Sheet

struct StationDetailSheet: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.shellPaneClose) private var paneClose
    let station: MapStationPoint
    var userLocation: CLLocation? = nil
    var appearance: StationDetailAppearance = .mapDark

    @ObservedObject private var tracker = TrainTrackingManager.shared
    @StateObject private var viewModel: StationDetailViewModel
    @State private var now = Date()
    @State private var photoHeaderCollapsed = false
    @State private var photoHeroHeight: CGFloat = 320
    @Environment(\.accessibilityReduceTransparency) private var reducePhotoTransparency
    @State private var eventPerformance: StationEventPerformance?
    @State private var alertBrief: StationAlertBriefSnapshot?
    @Environment(\.locale) private var stationLocale
    @State private var amenitiesExpanded = false
    @State private var selectedStationAlert: ServiceAlert?
    @State private var showingStationNotices = false
    @State private var selectedDestinationCode: String?
    /// Performance & Stats tab data (lazy-loaded via StationPerformanceService).
    @State private var stationHistory: ExternalHistorySnapshot?
    @State private var stationObservations: StationObservationSnapshot?
    @State private var performanceLoaded = false
    @State private var performanceLineFilter: String?
    @State private var reliabilityHalf: ReliabilityHalf = .first
    @State private var reliabilitySchedule: HistoricalScheduleGroup = Calendar.current.isDateInWeekend(Date()) ? .weekends : .weekdays

    private enum ReliabilityHalf: String, CaseIterable, Identifiable {
        case first = "First 12 hours"
        case last = "Last 12 hours"
        var id: String { rawValue }
        var range: String { self == .first ? "12 AM–12 PM" : "12 PM–12 AM" }
    }
    @ScaledMetric(relativeTo: .footnote) private var amenityRowHeight: CGFloat = 64
    /// Drives the selected section pill.
    @Namespace private var stationTabSelection

    init(
        station: MapStationPoint,
        userLocation: CLLocation? = nil,
        appearance: StationDetailAppearance = .mapDark,
        initialTab: StationDetailViewModel.Tab = .details
    ) {
        self.station = station
        self.userLocation = userLocation
        self.appearance = appearance
        _viewModel = StateObject(
            wrappedValue: StationDetailViewModel(
                stopCode: station.stopCode,
                stationName: station.title,
                servedLines: station.servedLines,
                initialTab: initialTab
            )
        )
    }

    private var goStation: GOStation? {
        GOStation.station(forStopCode: station.stopCode)
    }

    private var distanceText: String? {
        goStation?.distanceString(from: userLocation)
    }

    private var p: StationDetailPalette {
        appearance == .shellLight ? .shellLight : .mapDark
    }

    var body: some View {
        Group {
            if appearance == .mapDark {
                coreSheet
                    .appPreferredColorScheme()
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(p.background)
            } else {
                coreSheet
                    .appPreferredColorScheme()
            }
        }
        .shellSheet(item: $selectedStationAlert) { alert in
            ShellAlertDetailSheet(alert: alert)
                .environment(\.shellPaneClose, { selectedStationAlert = nil })
                .environment(\.shellPaneCloseOnLeadingEdge, false)
                .fontDesign(.rounded)
                .appPreferredColorScheme()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
                .presentationBackground(ShellTheme.sheetBackground)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .accessibilityIdentifier("station.alertDetail")
        }
        .shellSheet(isPresented: $showingStationNotices) {
            ShellAlertsView(stationScope: .init(stopCode: station.stopCode, stationName: station.title,
                servedLines: station.servedLines, initialAlerts: viewModel.alerts))
                .environmentObject(AlertsFeed.shared)
                .environment(\.shellPaneClose, { showingStationNotices = false })
                .appPreferredColorScheme()
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationBackground(ShellTheme.sheetBackground)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
        .onAppear {
            AppStoreReviewPromptCoordinator.shared.registerStationDetailViewed()
        }
        .task {
            // Presenters mount this behind `ShellPresentedContent`, so the sheet
            // is already moving; a short beat keeps the cache paint off its first frames.
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            await viewModel.load()
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { tick in
            now = tick
            if settings.stationPhotoLayoutEnabled || viewModel.selectedTab == .departures || viewModel.selectedTab == .buses {
                Task {
                    await viewModel.refreshDepartures()
                    if settings.stationPhotoLayoutEnabled { await refreshPhotoData() }
                }
            }
        }
    }

    private var coreSheet: some View {
        NavigationStack {
            Group {
                if settings.stationPhotoLayoutEnabled {
                    photoLayout
                } else if appearance == .shellLight {
                    shellLightScrollHost
                } else {
                    mapDarkSheetBody
                }
            }
            .background(p.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if appearance == .mapDark {
                    ToolbarItem(placement: .principal) {
                        Text("Station")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(p.primary.opacity(0.55))
                    }
                }
            }
            .toolbar(appearance == .shellLight || settings.stationPhotoLayoutEnabled ? .hidden : .automatic, for: .navigationBar)
            .shellPaneNavigationContent()
        }
    }

    private var mapDarkSheetBody: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                header
                if viewModel.isShowingCachedData {
                    cachedBanner
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 8)

            tabPicker

            retainedTabScrollHosts
        }
    }

    private var shellLightScrollHost: some View {
        retainedTabScrollHosts
            .shellPinnedHeader {
                shellLightPinnedChrome
            }
    }

    // Stable tagged pages give every tab its own scroll host and native swiping.
    private var retainedTabScrollHosts: some View {
        TabView(selection: $viewModel.selectedTab) {
            ForEach(StationDetailViewModel.Tab.allCases) { tab in
                stationScrollHost(for: tab)
                    .tag(tab)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .onChange(of: viewModel.selectedTab) { _, _ in ShellHaptics.selection() }
    }

    @ViewBuilder
    private func stationScrollHost(for tab: StationDetailViewModel.Tab) -> some View {
        switch tab {
        case .alerts:
            alertsScrollContent
        case .departures:
            stationDeparturesList
        default:
            ScrollView {
                tabContent(for: tab)
                    .padding(.horizontal, 20)
                    .padding(.top, appearance == .shellLight ? 8 : 16)
                    .padding(.bottom, 32)
            }
            .refreshable {
                await viewModel.load()
                ShellHaptics.refreshCompleted()
            }
        }
    }

    private var shellLightPinnedChrome: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                header
                if viewModel.isShowingCachedData {
                    cachedBanner
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 8)

            tabPicker

            Color.clear.frame(height: ShellTheme.stationSheetHeaderFadeHeight)
        }
        .background {
            ShellSheetChromeFadeBackground(fadeHeight: ShellTheme.stationSheetHeaderFadeHeight)
                .ignoresSafeArea(edges: .top)
        }
    }

    // MARK: - Experimental continuous page

    private var photoLayout: some View {
        ScrollViewReader { proxy in
            List {
                StationPhotoHero(title: station.title, address: formattedStationAddress ?? StationPhoto.photo(for: station.stopCode)?.location,
                                 photo: StationPhoto.photo(for: station.stopCode), background: p.background,
                                 openMaps: openStationInMaps)
                    .id("hero")
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { photoHeroHeight = $0 }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(p.background)

                photoPageRow {
                    VStack(alignment: .leading, spacing: 16) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(station.servedLines, id: \.self) { headerLineIdentityChip(lineCode: $0) }
                            }
                        }
                        .accessibilityIdentifier("station.trainLines")
                        if let distanceText { Text(distanceText).font(.caption).postHogMask() }
                        amenitiesSection
                    }
                }.id(StationDetailViewModel.Tab.details.rawValue)

                photoPageRow {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 20) {
                            HStack(spacing: 10) {
                                Circle().fill(photoStatusColor).frame(width: 12, height: 12)
                                    .padding(4).background(photoStatusColor.opacity(0.2), in: Circle())
                                    .accessibilityHidden(true)
                                Text(photoStatusTitle).font(.title3.bold()).foregroundStyle(p.primary)
                            }
                            stationAlertBriefContent
                            if viewModel.isShowingCachedData { cachedBanner }
                            let notices = viewModel.alertSections.flatMap(\.alerts)
                            ForEach(notices.prefix(1)) { alert in
                                stationAlertRow(alert, showsDivider: true)
                            }
                            if notices.count > 1 {
                                Button {
                                    ShellHaptics.selection()
                                    showingStationNotices = true
                                } label: {
                                    HStack {
                                        Text("View more service notices")
                                        Spacer(minLength: 8)
                                        Image(systemName: "chevron.right").accessibilityHidden(true)
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(p.primary)
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("station.moreServiceNotices")
                            }
                        }.padding(20).stationPhotoCard()
                    }
                }.id(StationDetailViewModel.Tab.alerts.rawValue)

                photoPageRow { StationPhotoStatistics(snapshot: eventPerformance) }
                    .id(StationDetailViewModel.Tab.performance.rawValue)

                photoPageRow {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Departures").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        if !boardDestinations.isEmpty { directionMenu }
                        if viewModel.isLoadingBoard && viewModel.departureItems.isEmpty {
                            ProgressView()
                        } else if let error = viewModel.errorMessage, viewModel.departureItems.isEmpty {
                            Text(error).font(.subheadline)
                        } else if filteredDepartureItems.isEmpty {
                            Text("No upcoming service").foregroundStyle(p.primary.opacity(0.6))
                        }
                    }
                }.id(StationDetailViewModel.Tab.departures.rawValue)
                if let fromStation = goStation {
                    let nextFreeID = ProFeatureGate.freeNextTripID(in: filteredDepartureItems.map(\.trip), now: now)
                    ForEach(filteredDepartureItems) { item in
                        ShellTripScheduleRow(trip: item.trip, from: fromStation, to: item.destination,
                                             titleStyle: .destinationOnly, now: now,
                                             unlocksPlatform: item.trip.id == nextFreeID,
                                             onTap: { openDepartureDetail(item, from: fromStation) })
                        .shellSwipeAddToMyTrains(trip: item.trip, from: fromStation, to: item.destination, isSaved: tracker.isSaved(tripID: item.trip.id)) {
                            addDepartureToMyTrains(item, from: fromStation)
                        }
                        .shellScheduleListRowChrome()
                        .stationDepartureRowSurface(appearance: appearance)
                    }
                }
                photoPageRow { detailsTab }
                photoPageRow { busesTab }
                    .id(StationDetailViewModel.Tab.buses.rawValue)
                if let photo = StationPhoto.photo(for: station.stopCode) {
                    photoPageRow {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Station photo").font(.caption.bold())
                            Link(photo.creator, destination: photo.source)
                            Link(photo.licence, destination: photo.licenceURL)
                            Text("Resized and cropped for display")
                        }.font(.caption).foregroundStyle(p.primary.opacity(0.6))
                    }
                }
            }
            .accessibilityIdentifier("station.photoPage")
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 0, for: .scrollContent)
            .background(p.background)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let titleInset: CGFloat = colorScheme == .light && StationPhoto.photo(for: station.stopCode) != nil ? 146 : 90
                return geometry.contentOffset.y + geometry.contentInsets.top > photoHeroHeight - titleInset
            } action: { _, collapsed in photoHeaderCollapsed = collapsed }
            .overlay(alignment: .top) { photoPinnedControls }
            .refreshable {
                await viewModel.load()
                await refreshPhotoData()
                ShellHaptics.refreshCompleted()
            }
            .task {
                // The ordinary Details entry opens at the hero; explicit section entries deep-link.
                if viewModel.selectedTab != .details {
                    await Task.yield()
                    proxy.scrollTo(viewModel.selectedTab.rawValue, anchor: .top)
                }
                await refreshPhotoData()
            }
            .onChange(of: viewModel.selectedTab) { _, tab in
                proxy.scrollTo(tab.rawValue, anchor: .top)
            }
        }
    }

    private func photoPageRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .foregroundStyle(p.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(p.background)
    }

    private var photoPinnedControls: some View {
        HStack(spacing: 12) {
            Button { if let paneClose { paneClose() } else { dismiss() } } label: {
                photoControlIcon("xmark", font: .system(size: 17, weight: .bold))
            }.accessibilityLabel("Close station details")
            Spacer(minLength: 0)
            if photoHeaderCollapsed {
                Text(station.title).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            Button {
                settings.toggleFavoriteStation(station.stopCode)
                ShellHaptics.selection()
            } label: {
                photoControlIcon(settings.favoriteStationCodes.contains(station.stopCode.uppercased()) ? "star.fill" : "star",
                    font: .system(size: 21, weight: .semibold),
                    tint: settings.favoriteStationCodes.contains(station.stopCode.uppercased())
                        ? (colorScheme == .dark ? .yellow : Color(hex: "#815600")) : nil)
            }
            .accessibilityLabel(settings.favoriteStationCodes.contains(station.stopCode.uppercased()) ? String(localized: "Remove favourite station") : String(localized: "Favourite station"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(photoControlsForeground)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            if photoHeaderCollapsed {
                if reducePhotoTransparency { p.background.ignoresSafeArea(edges: .top) }
                else { Rectangle().fill(.regularMaterial).ignoresSafeArea(edges: .top) }
            }
        }
    }

    private var photoControlsForeground: Color {
        colorScheme == .dark ? .white : .black
    }

    private func photoControlIcon(_ symbol: String, font: Font, tint: Color? = nil) -> some View {
        Image(systemName: symbol)
            .font(font)
            .foregroundStyle(tint ?? photoControlsForeground)
            .frame(width: 46, height: 46)
            .background((colorScheme == .dark ? Color(white: 0.10) : .white).opacity(0.94), in: Circle())
            .overlay { Circle().stroke(photoControlsForeground.opacity(0.16), lineWidth: 1) }
            .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
    }

    private var currentAlertStatus: StationAlertStatus {
        if let alertBrief, alertBrief.isFresh(at: now) { return alertBrief.visibleStatus(at: now) }
        // The alerts screen remains usable on older servers and without AI credentials.
        guard !viewModel.isLoadingAlerts,
              let payload = ServiceAlertsStore.cachedPayload(now: now), ServiceAlertsStore.isFresh(payload, now: now) else { return .unavailable }
        return viewModel.alerts.isEmpty ? .clear : .notices
    }

    private var photoStatusTitle: String { currentAlertStatus.title }

    private var photoStatusColor: Color {
        switch currentAlertStatus {
        case .clear: .green
        case .notices: .orange
        case .unavailable: .secondary
        }
    }

    @ViewBuilder
    private var stationAlertBriefContent: some View {
        if let alertBrief, alertBrief.isFresh(at: now), let brief = alertBrief.brief, !brief.text.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(brief.source == "ai" ? String(localized: "AI brief", comment: "Label for a machine-generated summary of official GO Transit alerts") : String(localized: "From GO Transit alerts", comment: "Label for official alert titles used when the AI summary is unavailable"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(p.primary.opacity(0.6))
                Text(brief.text).font(.subheadline).foregroundStyle(p.primary)
                if let raw = alertBrief.sourceUpdatedAt, let updated = StationEventPerformance.date(raw) {
                    Text(updated, style: .relative).font(.caption).foregroundStyle(p.primary.opacity(0.5))
                }
            }
            .accessibilityIdentifier("station.alertBrief")
        }
    }

    private func stationAlertRow(_ alert: ServiceAlert, showsDivider: Bool) -> some View {
        Button {
            ShellHaptics.lightImpact()
            selectedStationAlert = alert
        } label: {
            HStack(alignment: .top, spacing: 4) {
                ServiceAlertRow(alert: alert,
                    isUnread: alert.isUnread(since: SharedDefaults.lastAlertsOpenedAt),
                    style: .full, showsDivider: showsDivider, showsUnreadIndicator: false, contentHorizontalPadding: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .padding(.top, 20)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, settings.stationPhotoLayoutEnabled ? 0 : 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("station.alert.\(alert.id)")
    }

    private func refreshPhotoData() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITesting"), ProcessInfo.processInfo.arguments.contains("-UITestStationStats") {
            alertBrief = StationAlertBriefSnapshot(version: 1, stationCode: station.stopCode,
                locale: StationAlertBriefService.supportedLocale(stationLocale.identifier), status: "notices", alertCount: 1,
                sourceUpdatedAt: ISO8601DateFormatter().string(from: Date()), fingerprint: "ui-fixture",
                brief: .init(text: "Kitchener line has service notices. Review the official notices below.", sourceIDs: ["fixture-notice"], source: "ai", generatedAt: ISO8601DateFormatter().string(from: Date())))
            eventPerformance = .stationPhotoFixture(code: station.stopCode)
            return
        }
        #endif
        async let brief = StationAlertBriefService.shared.fetch(code: station.stopCode, locale: stationLocale.identifier)
        async let performance = StationEventPerformanceService.shared.fetch(code: station.stopCode)
        let latestBrief = await brief
        if let latestBrief, latestBrief.fingerprint != alertBrief?.fingerprint {
            let clientSavedAt = ServiceAlertsStore.cachedPayload()?.savedAt ?? .distantPast
            let sourceUpdated = latestBrief.sourceUpdatedAt.flatMap(StationEventPerformance.date) ?? .distantPast
            if alertBrief != nil || sourceUpdated.timeIntervalSince(clientSavedAt) > 30 {
                await viewModel.refreshStatusAlerts()
            }
        }
        alertBrief = latestBrief
        eventPerformance = await performance
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                if appearance == .shellLight {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(station.servedLines, id: \.self) { code in
                                headerLineIdentityChip(lineCode: code)
                            }
                        }
                    }
                    // Scroll views draw into safe-area space; in the iPhone Duo pane that
                    // would run the chips under the close button beside them.
                    .clipped()
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            headerMetaChip(station.stopCode)
                            ForEach(station.servedLines.prefix(2), id: \.self) { code in
                                headerMetaChip(code)
                            }
                            if let distanceText {
                                headerMetaChip(distanceText)
                                    // Distance from the rider; keep it out of replays.
                                    .postHogMask()
                            }
                            headerMetaChip(headerLocalTime)
                        }
                    }
                }

                Text(station.title)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(p.primary)
                    .fixedSize(horizontal: false, vertical: true)

                if let address = formattedStationAddress {
                    Button(action: openStationInMaps) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.top, 1)
                            Text(address)
                                .font(.system(size: 13, weight: .medium))
                                .multilineTextAlignment(.leading)
                                .underline(appearance == .shellLight, color: ShellTheme.accent.opacity(0.35))
                        }
                        .foregroundStyle(appearance == .shellLight ? ShellTheme.accent : p.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(address) in Maps")
                } else {
                    Button(action: openStationInMaps) {
                        HStack(spacing: 6) {
                            Image(systemName: "map")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Open in Maps")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(appearance == .shellLight ? ShellTheme.accent : p.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open station in Maps")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if appearance == .shellLight {
                Button { if let paneClose { paneClose() } else { dismiss() } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .frame(width: 46, height: 46)
                        .shellDetailGlassCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close station details")
            }
        }
    }

    private func headerMetaChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(p.primary.opacity(0.55))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(p.divider, lineWidth: 1)
            )
    }

    /// V2 shell header: GO line badge + full line name in one bordered chip (no clock).
    private func headerLineIdentityChip(lineCode: String) -> some View {
        let line = GOLine.find(code: lineCode)
        return HStack(spacing: 8) {
            GOLineBadge(lineCode: lineCode, logoHeight: 14, fontSize: 13)
            Text(line?.name ?? lineCode)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        )
        .accessibilityLabel(line.map { "\($0.name) line" } ?? "\(lineCode) line")
    }

    private var headerLocalTime: String {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.dateFormat = settings.timeFormat.dateFormat
        formatter.timeZone = .current
        let time = formatter.string(from: Date())
        let zone = TimeZone.current.abbreviation(for: Date()) ?? "EST"
        return "\(time) \(zone)"
    }

    private var formattedStationAddress: String? {
        guard let raw = viewModel.stationPage?.info?.address?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    private func openStationInMaps() {
        let placemark = MKPlacemark(coordinate: station.coordinate)
        let item = MKMapItem(placemark: placemark)
        item.name = station.title
        if let address = formattedStationAddress {
            item.name = "\(station.title), \(address)"
        }
        item.openInMaps(launchOptions: nil)
    }

    private var cachedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 12, weight: .semibold))
            Text("Showing cached station info")
                .font(.system(size: 12, weight: .medium))
            Spacer(minLength: 0)
        }
        .foregroundStyle(p.primary.opacity(0.55))
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(p.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// Quiet, rounded selection pills, matching the station sheet's typography.
    private var tabPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(StationDetailViewModel.Tab.allCases) { tab in
                    let isSelected = viewModel.selectedTab == tab
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            viewModel.selectedTab = tab
                        }
                    } label: {
                        Text(tab.title)
                            .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? p.primary : p.primary.opacity(0.5))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(p.primary.opacity(0.05))
                                        .matchedGeometryEffect(id: "stationTabSelection", in: stationTabSelection)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Station sections")
    }

    @ViewBuilder
    private func tabContent(for tab: StationDetailViewModel.Tab) -> some View {
        switch tab {
        case .details:
            detailsTab
        case .buses:
            busesTab
        case .performance:
            performanceTab
        case .departures:
            EmptyView()
        case .alerts:
            EmptyView()
        }
    }

    /// Dedicated scroll host so Recent / Earlier headers can pin like AlertsView.
    private var alertsScrollContent: some View {
        Group {
            if viewModel.isLoadingAlerts && viewModel.alerts.isEmpty {
                ScrollView {
                    tabShimmer
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 32)
                }
            } else if viewModel.alerts.isEmpty {
                ScrollView {
                    emptyState(
                        icon: "bell.slash",
                        title: "No alerts for this station",
                        message: "Service looks clear on the lines that serve this stop."
                    )
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 32)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(viewModel.alertSections) { section in
                            Section {
                                ForEach(Array(section.alerts.enumerated()), id: \.element.id) { index, alert in
                                    stationAlertRow(alert, showsDivider: index < section.alerts.count - 1)
                                }
                            } header: {
                                AlertsSectionHeader(title: section.title)
                            }
                        }
                    }
                    .padding(.bottom, 32)
                }
            }
        }
    }

    // MARK: - Performance & Stats tab

    /// Rail corridors (train history coverage) serving this station.
    private var performanceRailLines: [String] {
        let served = station.servedLines.map { GOLine.normalizedCode($0) }
        var ordered = served.filter { StationPerformanceService.railLineCodes.contains($0) }
        // Include any lines present in the history payload we might have missed.
        for line in stationHistory?.lines ?? [] where !ordered.contains(line.lineCode.uppercased()) {
            if StationPerformanceService.railLineCodes.contains(line.lineCode.uppercased()) {
                ordered.append(line.lineCode.uppercased())
            }
        }
        return Array(NSOrderedSet(array: ordered)) as? [String] ?? ordered
    }

    private var performanceLineMetrics: [HistoricalLineMetrics] {
        guard let lines = stationHistory?.lines else { return [] }
        let wanted = Set(performanceRailLines)
        return lines.filter { wanted.contains($0.lineCode.uppercased()) }
    }

    private var isUnionStation: Bool {
        station.stopCode.uppercased() == "UN"
    }

    @ViewBuilder
    private var performanceTab: some View {
        if !performanceLoaded && stationHistory == nil && stationObservations == nil {
            tabShimmer
                .task { await loadPerformanceData() }
        } else if performanceRailLines.isEmpty && stationObservations?.station(code: station.stopCode) == nil {
            emptyState(
                icon: "chart.bar.xaxis",
                title: "No performance data yet",
                message: "Historical reliability isn't available for this station's lines."
            )
            .task { await loadPerformanceData() }
        } else {
            VStack(alignment: .leading, spacing: 24) {
                performanceObservationsSection
                performanceForecastSection
                performanceRecentHistorySection
                performanceTrainReliabilitySection
                performanceMethodologySection
            }
            .task { await loadPerformanceData() }
        }
    }

    // Section A — live + 7-day station stop observations.
    @ViewBuilder
    private var performanceObservationsSection: some View {
        if let entry = stationObservations?.station(code: station.stopCode) {
            stationSection("Station Observations") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        performanceStatCard(
                            title: "TODAY",
                            value: "\(entry.today?.observed ?? entry.history?.observedTrips ?? 0)",
                            caption: entry.today?.scheduled.map { "of \($0) due" } ?? "seen so far"
                        )
                        performanceStatCard(
                            title: "7-DAY OBSERVED",
                            value: "\(entry.history?.observedTrips ?? 0)",
                            caption: "\(entry.history?.delayedTrips ?? 0) delayed 3+ min"
                        )
                        performanceStatCard(
                            title: "AVG DELAY",
                            value: entry.history?.averageDelayMinutes.map { ArrivalForecastMetricsRow.durationText($0) } ?? "--",
                            caption: "reported, 7 days"
                        )
                    }
                    if let daily = entry.historyDaily, daily.contains(where: { $0.observedTrips > 0 }) {
                        performanceDailyStrip(daily)
                    }
                    if let live = entry.live, live.trains > 0 {
                        Text((live.trains == 1
                                ? String(localized: "Live now: 1 train near this stop")
                                : String(localized: "Live now: \(live.trains) trains near this stop"))
                             + (live.delayed > 0 ? String(localized: " · \(live.delayed) delayed") : String(localized: " · on time")))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(live.delayed > 0 ? ShellTheme.late : ShellTheme.onTime)
                    }
                }
            }
        }
    }

    private func performanceStatCard(title: String, value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(p.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(LocalizedStringKey(title))
                .font(.system(size: 11, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(p.primary.opacity(0.5))
            Text(LocalizedStringKey(caption))
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(p.primary.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(p.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            if let border = p.cardBorder {
                RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(border, lineWidth: 1)
            }
        }
    }

    private func performanceDailyStrip(_ daily: [StationDailyHistory]) -> some View {
        let maxTrips = max(1, daily.map(\.observedTrips).max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Trips observed each day")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(p.primary)
            if let first = daily.first, let last = daily.last {
                Text("\(Self.shortDate(first.day)) – \(Self.shortDate(last.day))")
                    .font(.system(size: 11))
                    .foregroundStyle(p.primary.opacity(0.6))
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(daily) { day in
                    VStack(spacing: 4) {
                        Text("\(day.observedTrips)")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(p.primary)
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(ShellTheme.fieldBackground)
                                .frame(height: 60)
                            Rectangle()
                                .fill(p.primary.opacity(0.3))
                                .frame(height: 60 * CGFloat(max(0, day.observedTrips)) / CGFloat(maxTrips))
                                .overlay(alignment: .bottom) {
                                    Rectangle()
                                        .fill(ShellTheme.late)
                                        .frame(height: 60 * CGFloat(min(max(0, day.delayedTrips), max(0, day.observedTrips))) / CGFloat(maxTrips))
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                        .frame(width: 18)
                        .accessibilityHidden(true)
                        Text(Self.weekdayLabel(day.day))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(p.primary.opacity(0.6))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Self.weekdayLabel(day.day)), \(Self.shortDate(day.day)): \(day.observedTrips) trips observed, \(day.delayedTrips) delayed by 3 minutes or more")
                }
            }
            Label {
                Text("Delayed 3+ min")
                    .foregroundStyle(p.primary.opacity(0.7))
            } icon: {
                Image(systemName: "square.fill")
                    .foregroundStyle(ShellTheme.late)
            }
            .font(.system(size: 11, weight: .semibold))
            Text("Each bar shows the total trips recorded at this station that day. The highlighted portion counts delayed trips. Zero means no trips were recorded.")
                .font(.system(size: 11))
                .foregroundStyle(p.primary.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // Section B — corridor Arrival Forecast (aggregated across the station's lines).
    @ViewBuilder
    private var performanceForecastSection: some View {
        let filtered = performanceLineFilter.map { code in performanceLineMetrics.filter { $0.lineCode.uppercased() == code } } ?? performanceLineMetrics
        let metrics = Self.aggregate(filtered)
        if metrics.observedRecords > 0 {
            stationSection("Arrival Forecast") {
                VStack(alignment: .leading, spacing: 12) {
                    if performanceRailLines.count > 1 {
                        performanceLineFilterBar
                    }
                    sectionCard {
                        VStack(alignment: .leading, spacing: 16) {
                            ArrivalForecastMetricsRow(metrics: metrics)
                            ArrivalForecastBars(metrics: metrics)
                            performancePeriodText
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(p.primary.opacity(0.6))
                        }
                    }
                }
            }
        }
    }

    private var performancePeriodText: Text {
        if let days = stationHistory?.ownRecordedDays {
            return performanceLineFilter == nil
                ? Text("Performance over \(days) recorded days across all lines here.")
                : Text("Performance over \(days) recorded days.")
        }
        return performanceLineFilter == nil
            ? Text("30-day corridor performance across all lines here.")
            : Text("30-day corridor performance.")
    }

    private var performanceLineFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                performanceLinePill(code: nil, label: "All lines")
                ForEach(performanceRailLines, id: \.self) { code in
                    performanceLinePill(code: code, label: GOLine.find(code: code)?.shortName ?? code)
                }
            }
        }
    }

    private func performanceLinePill(code: String?, label: String) -> some View {
        let isSelected = performanceLineFilter == code
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { performanceLineFilter = code }
        } label: {
            Text(LocalizedStringKey(label))
                .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? p.primary : p.primary.opacity(0.5))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(isSelected ? p.primary.opacity(0.08) : p.elevated))
        }
        .buttonStyle(.plain)
    }

    // Section C — Recent train history by line (matches the website cards).
    @ViewBuilder
    private var performanceRecentHistorySection: some View {
        if !performanceLineMetrics.isEmpty {
            stationSection("Recent Train History") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(performanceLineMetrics, id: \.lineCode) { line in
                        performanceLineCard(line)
                    }
                    if let range = performanceDateRange {
                        Text(range)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(p.primary.opacity(0.6))
                    }
                }
            }
        }
    }

    private func performanceLineCard(_ line: HistoricalLineMetrics) -> some View {
        let m = line.metrics
        return sectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    GOLineBadge(lineCode: line.lineCode)
                    Text(GOLine.find(code: line.lineCode)?.name ?? line.lineCode)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(p.primary)
                }
                HStack(spacing: 12) {
                    performanceMiniStat(value: "\(Int(m.withinFivePercent.rounded()))%", label: "Within 5 min")
                    performanceMiniStat(value: m.averageDelayMinutes.map { ArrivalForecastMetricsRow.durationText($0) } ?? "--", label: "Avg delay")
                    if let cancelled = m.cancelledTrips {
                        performanceMiniStat(value: "\(cancelled)", label: "Cancelled")
                    }
                }
                (m.cancelledTrips == nil
                    ? Text("\(m.timedTrips) timed trips")
                    : Text("\(m.timedTrips) timed trips · \(m.observedRecords) known records"))
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(p.primary.opacity(0.6))
            }
        }
    }

    private func performanceMiniStat(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(p.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(LocalizedStringKey(label))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(p.primary.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Section D — per-train reliability list.
    @ViewBuilder
    private var performanceTrainReliabilitySection: some View {
        let trips = performanceTrips
        if !allPerformanceTrips.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("TRAIN RELIABILITY")
                        .font(.system(size: 12, weight: .semibold))
                        .tracking(ShellTheme.sectionLabelTracking)
                        .foregroundStyle(sectionHeaderForeground)
                    Spacer(minLength: 8)
                    Menu {
                        Picker("Train start time", selection: $reliabilityHalf) {
                            ForEach(ReliabilityHalf.allCases) { half in
                                Text("\(half.rawValue) (\(half.range))").tag(half)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(reliabilityHalf.rawValue)
                            Image(systemName: "chevron.down")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(p.primary)
                    }
                }
                Picker("Schedule", selection: $reliabilitySchedule) {
                    Text("Weekdays").tag(HistoricalScheduleGroup.weekdays)
                    Text("Weekends").tag(HistoricalScheduleGroup.weekends)
                    if allPerformanceTrips.contains(where: { HistoricalScheduleGroup.classify($0.schedule) == .special }) {
                        Text("Special").tag(HistoricalScheduleGroup.special)
                    }
                }
                .pickerStyle(.segmented)
                Text("Train start times · \(reliabilityHalf.range)")
                    .font(.system(size: 11))
                    .foregroundStyle(p.primary.opacity(0.6))
                LazyVStack(spacing: 0) {
                    if trips.isEmpty {
                        Text("No \(reliabilitySchedule.rawValue.lowercased()) train history in this time range.")
                            .font(.system(size: 13))
                            .foregroundStyle(p.primary.opacity(0.6))
                            .padding(.vertical, 12)
                    }
                    ForEach(Array(trips.enumerated()), id: \.offset) { index, trip in
                        performanceTripRow(trip)
                        if index < trips.count - 1 { sectionDivider }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(p.elevated, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
                .overlay {
                    if let border = p.cardBorder {
                        RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous).stroke(border, lineWidth: 1)
                    }
                }
            }
        }
    }

    private var performanceTrips: [HistoricalTripMetrics] {
        allPerformanceTrips.filter { trip in
            guard HistoricalScheduleGroup.classify(trip.schedule) == reliabilitySchedule else { return false }
            guard let hour = Int(trip.start.split(separator: ":").first ?? "") else { return false }
            return reliabilityHalf == .first ? hour % 24 < 12 : hour % 24 >= 12
        }
    }

    private var allPerformanceTrips: [HistoricalTripMetrics] {
        guard let trips = stationHistory?.trips else { return [] }
        let wanted = Set(performanceRailLines)
        return trips
            .filter { wanted.contains($0.lineCode.uppercased()) && $0.metrics.observedRecords >= 3 }
            .sorted { ($0.start) < ($1.start) }
    }

    private func performanceTripRow(_ trip: HistoricalTripMetrics) -> some View {
        let m = trip.metrics
        return HStack(spacing: 10) {
            GOLineBadge(lineCode: trip.lineCode)
            VStack(alignment: .leading, spacing: 2) {
                Text("Trip \(trip.normalizedTripNumber)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(p.primary)
                Text(verbatim: [Self.reliabilityTime(trip.start), trip.destination].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(p.primary.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if isUnionStation, let platform = trip.platform {
                ShellPlatformChip(platformText: "Platform \(platform.mostUsed)", style: .filled, compactPlatformLabel: true)
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Int(m.withinFivePercent.rounded()))%")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(m.withinFivePercent >= 80 ? ShellTheme.onTime : ShellTheme.late)
                Text(m.averageDelayMinutes.map { "\(ArrivalForecastMetricsRow.durationText($0)) avg" } ?? "--")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(p.primary.opacity(0.6))
            }
        }
        .frame(minHeight: 48)
    }

    // Footer — the tab's data sources, named once here rather than under each section.
    private var performanceMethodologySection: some View {
        Group {
            if let days = stationHistory?.ownRecordedDays {
                Text("Source: Metrolinx GO feed. Train history covers \(days) recorded days. Early trains count as on time; cancelled trains aren't recorded.")
            } else {
                Text("Sources: data.gotrain.cc (30-day train history) and the Metrolinx GO feed (live and 7-day stop observations). Counts can differ between sources.")
            }
        }
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(p.primary.opacity(0.6))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
    }

    private static func reliabilityTime(_ clock: String) -> String {
        let parts = clock.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              hour >= 0, (0..<60).contains(minute) else { return clock }
        let civilHour = hour % 24
        return "\(civilHour % 12 == 0 ? 12 : civilHour % 12):\(String(format: "%02d", minute)) \(civilHour < 12 ? "AM" : "PM")"
    }

    private var performanceDateRange: String? {
        guard let from = stationHistory?.from, let to = stationHistory?.to else { return nil }
        return "\(Self.shortDate(from))\u{2013}\(Self.shortDate(to))"
    }

    @MainActor
    private func loadPerformanceData() async {
        guard !performanceLoaded else { return }
        async let history = StationPerformanceService.shared.history(forStationCode: station.stopCode)
        async let observations = StationPerformanceService.shared.stationObservations(forStationCode: station.stopCode)
        let (historyResult, observationsResult) = await (history, observations)
        stationHistory = historyResult
        stationObservations = observationsResult
        performanceLoaded = true
    }

    static func aggregate(_ lines: [HistoricalLineMetrics]) -> HistoryMetrics {
        // Unknown stays unknown: a total is shown only when every line reports it.
        let knowsCancelled = !lines.contains { $0.metrics.cancelledTrips == nil }
        let knowsEarly = !lines.contains { $0.metrics.earlyCount == nil }
        var result = HistoryMetrics(timedTrips: 0, cancelledTrips: knowsCancelled ? 0 : nil, withinFiveMinutes: 0,
                                    averageDelayMinutes: nil, earlyCount: knowsEarly ? 0 : nil, onTimeCount: 0,
                                    late5To15Count: 0, late15To30Count: 0, late30PlusCount: 0,
                                    averageOfLateMinutes: nil)
        var delaySum = 0.0, delayWeight = 0, lateSum = 0.0, lateWeight = 0
        for line in lines {
            let m = line.metrics
            result.timedTrips += m.timedTrips
            if knowsCancelled { result.cancelledTrips? += m.cancelledTrips ?? 0 }
            result.withinFiveMinutes += m.withinFiveMinutes
            if knowsEarly { result.earlyCount? += m.earlyCount ?? 0 }
            result.onTimeCount += m.onTimeCount
            result.late5To15Count += m.late5To15Count
            result.late15To30Count += m.late15To30Count
            result.late30PlusCount += m.late30PlusCount
            if let avg = m.averageDelayMinutes { delaySum += avg * Double(m.timedTrips); delayWeight += m.timedTrips }
            let lateCount = m.timedTrips - m.withinFiveMinutes
            if let avgLate = m.averageOfLateMinutes, lateCount > 0 { lateSum += avgLate * Double(lateCount); lateWeight += lateCount }
        }
        result.averageDelayMinutes = delayWeight > 0 ? (delaySum / Double(delayWeight) * 10).rounded() / 10 : nil
        result.averageOfLateMinutes = lateWeight > 0 ? (lateSum / Double(lateWeight) * 10).rounded() / 10 : nil
        return result
    }

    private static func shortDate(_ iso: String) -> String {
        let parts = iso.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]), let day = Int(parts[2]), (1...12).contains(month) else { return iso }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(months[month - 1]) \(day)"
    }

    private static let isoDayParser: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.dateFormat = "EEE"
        return formatter
    }()

    private static func weekdayLabel(_ iso: String) -> String {
        guard let date = isoDayParser.date(from: iso) else { return "" }
        return weekdayFormatter.string(from: date)
    }

    // MARK: - Details tab

    @ViewBuilder
    /// Facilities and station info; photo layout promotes amenities beneath the hero.
    private var detailsTab: some View {
        let page = viewModel.stationPage
        let info = page?.info

        if viewModel.isLoadingPage && page == nil && !hasFacilitiesContent {
            tabShimmer
        } else if page == nil, !hasFacilitiesContent, viewModel.stationPageError != nil {
            emptyState(
                icon: "building.2",
                title: "Couldn't load station details",
                message: viewModel.stationPageError ?? "Try again when you're online."
            )
        } else {
            VStack(alignment: .leading, spacing: 20) {
                facilitiesSections

                if page != nil {
                stationSection("About") {
                    sectionCard {
                        if let type = info?.transportType ?? info?.locationType {
                            detailRow(label: "Type", value: type)
                        }
                        accessibilityRows(info: info)
                        if let hours = page?.ticketSaleHours, !hours.isEmpty {
                            detailRow(label: "Staffed hours", value: hours.joined(separator: "\n"))
                        }
                    }
                }
                }

                if let connections = sortedTransitConnections, !connections.isEmpty {
                    stationSection("Transit connections") {
                        sectionCard {
                            ForEach(connections, id: \.self) { name in
                                HStack(spacing: 10) {
                                    if let carrier = BrandLogoAsset.carrier(matching: name) {
                                        CarrierLogoView(carrier: carrier, height: 16, tint: p.primary)
                                    } else {
                                        Image(systemName: "arrow.triangle.branch")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(p.accent)
                                            .frame(width: 20)
                                    }
                                    Text(name)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(p.primary.opacity(0.85))
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }

                if let contacts = page?.contacts, !contacts.isEmpty {
                    stationSection("Contact") {
                        sectionCard {
                            ForEach(contacts) { contact in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(contact.displayName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(p.primary)
                                    if let phone = contact.servicePhone, !phone.isEmpty {
                                        Text(phone)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(p.accent)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }

                if let url = GOStationPageService.pageURL(stopCode: station.stopCode) {
                    Link(destination: url) {
                        HStack(spacing: 8) {
                            Text("Open on gotransit.com")
                                .font(.system(size: 16, weight: .bold))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .foregroundStyle(p.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(p.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open station page on gotransit.com")
                }
            }
        }
    }

    // MARK: - Buses tab

    /// GO buses from this station (or its paired terminal), in the same row style as
    /// Search. Tapping a row opens that route in Search to pick a stop.
    @ViewBuilder
    private var busesTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let terminalNote = busTerminalNote {
                Text(terminalNote)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .padding(.bottom, 8)
            }
            if viewModel.isLoadingBuses && viewModel.busConnections.isEmpty {
                TripDetailLoadingSkeleton(label: "Loading buses")
            } else if viewModel.busConnections.isEmpty {
                emptyState(
                    icon: "bus",
                    title: "No upcoming buses",
                    message: (viewModel.busError != nil || viewModel.errorMessage != nil)
                        ? String(localized: "Buses are temporarily unavailable. Pull down to retry.", comment: "Station detail empty state message when bus departures fail to load")
                        : String(localized: "No GO buses are due here right now. Nearby stops may have more service.", comment: "Station detail empty state message when no GO buses are scheduled soon")
                )
            } else {
                ForEach(viewModel.busConnections) { bus in
                    busConnectionRow(bus)
                    if bus.id != viewModel.busConnections.last?.id {
                        Divider().overlay(ShellTheme.cardBorder)
                    }
                }
                if viewModel.busesAreCached || viewModel.busError != nil {
                    Text("Saved departures · Pull down to refresh")
                        .font(.system(size: 12))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .padding(.top, 12)
                }
            }
        }
    }

    private var busTerminalNote: String? {
        switch station.stopCode.uppercased() {
        case "BR": return String(localized: "Board at Brampton Bus Terminal · Nearby", comment: "Note shown on Brampton GO station buses tab. Keep 'Brampton Bus Terminal' untranslated.")
        case "UN": return String(localized: "Union Station Bus Terminal · Bay Street", comment: "Note shown on Union Station buses tab. Keep 'Union Station Bus Terminal · Bay Street' untranslated.")
        default: return nil
        }
    }

    private func busConnectionRow(_ bus: StationDetailViewModel.BusConnection) -> some View {
        let time = bus.departure.formattedTransitTime(using: settings.timeFormat)
        return Button {
            openBusRouteInSearch(bus)
        } label: {
            HStack(alignment: .top, spacing: ShellTripListLayout.columnSpacing) {
                ShellTripListCountdownColumn(departure: bus.departure, now: now)
                    .frame(width: ShellTripListLayout.countdownWidth)

                VStack(alignment: .leading, spacing: 6) {
                    GOLineBadge(lineCode: bus.route)
                    Text(bus.destination)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .bold))
                        Text(time)
                            .font(.system(size: 15, weight: .semibold))
                            .monospacedDigit()
                    }
                    .foregroundStyle(ShellTheme.onTime)
                    if let platform = bus.platform {
                        ShellPlatformChip(platformText: platform, isBus: true, style: .filled, listRow: true)
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
                    .padding(.top, 4)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Route \(bus.route) to \(bus.destination), departs \(time)")
        .accessibilityHint("Opens this bus route in Search")
        .accessibilityAddTraits(.isButton)
    }

    private func openBusRouteInSearch(_ bus: StationDetailViewModel.BusConnection) {
        ShellHaptics.selection()
        navigation.openBusRouteInSearch(code: bus.route)
        dismiss()
    }

    /// GO Transit connections first (logo above VIA), then VIA, then everything else.
    private var sortedTransitConnections: [String]? {
        guard let connections = viewModel.stationPage?.connectingTransit, !connections.isEmpty else {
            return nil
        }
        return connections.sorted { lhs, rhs in
            connectionSortRank(lhs) < connectionSortRank(rhs)
        }
    }

    private func connectionSortRank(_ name: String) -> Int {
        switch BrandLogoAsset.carrier(matching: name) {
        case .goTransit: return 0
        case .viaRail: return 1
        default: return 2
        }
    }

    @ViewBuilder
    private func accessibilityRows(info: GOStationPageInfo?) -> some View {
        if info?.isTrainAccessible == true {
            detailRow(label: "Train", value: "Accessible")
        }
        if info?.isBusAccessible == true {
            detailRow(label: "Bus", value: "Accessible")
        }
    }

    // MARK: - Facilities tab

    private var hasFacilitiesContent: Bool {
        !viewModel.amenityChips.isEmpty
            || !(viewModel.stationPage?.parkingLots ?? []).isEmpty
    }

    @ViewBuilder
    private var amenitiesSection: some View {
        if !viewModel.amenityChips.isEmpty {
            stationSection("Amenities") {
                amenitiesListCard(chips: viewModel.amenityChips)
            }
        } else if viewModel.isLoadingPage {
            ProgressView().accessibilityLabel("Loading")
        }
    }

    /// Parking and classic-layout amenities, shown in Details.
    @ViewBuilder
    private var facilitiesSections: some View {
        let page = viewModel.stationPage
        let parkingLots = page?.parkingLots ?? []
        Group {
            VStack(alignment: .leading, spacing: 20) {
                if !settings.stationPhotoLayoutEnabled {
                    amenitiesSection
                }

                if !parkingLots.isEmpty {
                    stationSection("Parking") {
                        sectionCard {
                            VStack(spacing: 0) {
                                ForEach(parkingLots) { lot in
                                    HStack {
                                        Text(lot.name)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(p.primary)
                                        Spacer()
                                        if let spots = lot.spotCount {
                                            Text("\(spots) spots")
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundStyle(p.primary.opacity(0.55))
                                                .monospacedDigit()
                                        }
                                    }
                                    .padding(.vertical, 12)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Departures tab (List — same rows as Union / Home)

    private func directionAxis(_ stop: GOStation, line: String) -> Double {
        ["BR", "RH", "ST"].contains(line) ? stop.latitude : stop.longitude
    }

    private var boardDestinations: [GOStation] {
        guard let origin = goStation else { return [] }
        var seen = Set<String>()
        return origin.lines.flatMap { line -> [GOStation] in
            let corridor = GOStation.stations(forLine: line)
                .sorted { directionAxis($0, line: line) < directionAxis($1, line: line) }
            return [corridor.first, corridor.last].compactMap { $0 }
        }
        .filter { $0.stopCode != origin.stopCode && seen.insert($0.stopCode).inserted }
        .sorted { directionLabel($0) < directionLabel($1) }
    }

    private func directionLabel(_ destination: GOStation) -> String {
        guard let origin = goStation,
              let line = origin.lines.first(where: { destination.lines.contains($0) }) else {
            return String(localized: "Towards \(destination.displayName)", comment: "Direction filter option towards a destination station. Do not translate station name.")
        }
        let increasing = directionAxis(destination, line: line) > directionAxis(origin, line: line)
        let direction = ["BR", "RH", "ST"].contains(line)
            ? (increasing
                ? String(localized: "Northbound", comment: "Cardinal direction: Northbound")
                : String(localized: "Southbound", comment: "Cardinal direction: Southbound"))
            : (increasing
                ? String(localized: "Eastbound", comment: "Cardinal direction: Eastbound")
                : String(localized: "Westbound", comment: "Cardinal direction: Westbound"))
        return String(localized: "\(direction) towards \(destination.displayName)", comment: "Direction filter option with cardinal direction and destination station. Do not translate station name.")
    }

    private var filteredDepartureItems: [StationDetailViewModel.DepartureItem] {
        guard let selectedDestinationCode,
              let endpoint = boardDestinations.first(where: { $0.stopCode == selectedDestinationCode }),
              let origin = goStation else { return viewModel.departureItems }
        return viewModel.departureItems.filter { item in
            guard let line = item.trip.lineCode else { return false }
            guard endpoint.lines.contains(line) else { return false }
            let originAxis = directionAxis(origin, line: line)
            let endpointDelta = directionAxis(endpoint, line: line) - originAxis
            let tripDelta = directionAxis(item.destination, line: line) - originAxis
            return endpointDelta * tripDelta > 0
        }
    }

    private var directionMenu: some View {
        Menu {
            Picker("Direction", selection: $selectedDestinationCode) {
                Text("All directions").tag(String?.none)
                ForEach(boardDestinations, id: \.stopCode) { destination in
                    Text(directionLabel(destination))
                        .tag(Optional(destination.stopCode))
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(boardDestinations.first { $0.stopCode == selectedDestinationCode }
                    .map { directionLabel($0) } ?? String(localized: "All directions", comment: "Direction filter option showing all directions"))
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(p.primary)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(p.primary.opacity(0.05), in: Capsule())
        }
        .accessibilityLabel("Train direction")
        .onChange(of: boardDestinations.map(\.stopCode)) { _, codes in
            if let selectedDestinationCode, !codes.contains(selectedDestinationCode) {
                self.selectedDestinationCode = nil
            }
        }
    }

    private var departuresSectionHeader: some View {
        HStack(spacing: 8) {
            Text("UPCOMING TRAINS")
                .font(.system(size: 12, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(sectionHeaderForeground)
            if viewModel.isLoadingBoard && viewModel.departureItems.isEmpty {
                Text("Loading")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(sectionHeaderForeground)
            } else if !viewModel.isShowingCachedData, !viewModel.departureItems.isEmpty {
                Circle()
                    .fill(p.accent)
                    .frame(width: 6, height: 6)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    private var isKnownBusOnlyStop: Bool {
        guard goStation?.lines.isEmpty != false,
              let entry = GOStopSearchCatalog.shared.entry(forCode: station.stopCode) else { return false }
        return !entry.kind.isRail
    }

    @ViewBuilder
    private var stationDeparturesList: some View {
        VStack(spacing: 0) {
            if !viewModel.departureItems.isEmpty, !boardDestinations.isEmpty {
                directionMenu
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
            }

            if isKnownBusOnlyStop && viewModel.departureItems.isEmpty {
                trainBoardMessage(icon: "bus.fill", title: "No trains at this stop") {
                    Button {
                        viewModel.selectedTab = .buses
                    } label: {
                        Label("Buses", systemImage: "arrow.right")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(p.accent)
                }
            } else if viewModel.isLoadingBoard && viewModel.departureItems.isEmpty {
                departuresSectionHeader
                VStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { _ in
                        ShellScheduleSkeletonRow()
                    }
                }
                .padding(.bottom, 32)
            } else if let error = viewModel.errorMessage, viewModel.departureItems.isEmpty {
                emptyState(
                    icon: "exclamationmark.triangle",
                    title: "Couldn't load trains",
                    message: error
                )
                .padding(.horizontal, 20)
                .padding(.top, 16)
            } else if viewModel.departureItems.isEmpty {
                trainBoardMessage(icon: "clock", title: "No upcoming service") {
                    Text("Nothing scheduled from this stop right now.")
                        .font(.subheadline)
                        .foregroundStyle(p.primary.opacity(0.7))
                }
            } else if filteredDepartureItems.isEmpty {
                trainBoardMessage(icon: "clock", title: "No upcoming trains in this direction") {
                    Button("All directions") { selectedDestinationCode = nil }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(p.accent)
                        .buttonStyle(.plain)
                        .frame(minHeight: 44)
                }
            } else if let fromStation = goStation {
                departuresSectionHeader
                List {
                    let nextFreeID = ProFeatureGate.freeNextTripID(in: filteredDepartureItems.map(\.trip), now: now)
                    ForEach(filteredDepartureItems) { item in
                        ShellTripScheduleRow(
                            trip: item.trip,
                            from: fromStation,
                            to: item.destination,
                            titleStyle: .destinationOnly,
                            now: now,
                            unlocksPlatform: item.trip.id == nextFreeID,
                            onTap: { openDepartureDetail(item, from: fromStation) }
                        )
                        .shellSwipeAddToMyTrains(trip: item.trip, from: fromStation, to: item.destination, isSaved: tracker.isSaved(tripID: item.trip.id)) {
                            addDepartureToMyTrains(item, from: fromStation)
                        }
                        .shellScheduleListRowChrome()
                        .stationDepartureRowSurface(appearance: appearance)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .background(departuresListBackground)
                .refreshable {
                    await viewModel.load()
                    ShellHaptics.refreshCompleted()
                }
            } else {
                emptyState(
                    icon: "mappin.and.ellipse",
                    title: "Station unavailable",
                    message: "Couldn't match this stop to the GO station catalog."
                )
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func trainBoardMessage<Detail: View>(
        icon: String,
        title: LocalizedStringKey,
        @ViewBuilder detail: () -> Detail
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(p.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(p.primary)
                detail()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var departuresListBackground: Color {
        appearance == .shellLight ? ShellTheme.sheetBackground : p.background
    }

    private func openDepartureDetail(_ item: StationDetailViewModel.DepartureItem, from: GOStation) {
        navigation.presentTripDetail(
            TripDetailSelection(
                id: item.trip.id,
                trip: item.trip,
                from: from,
                to: item.destination
            ),
            source: .stationSheet
        )
    }

    private func addDepartureToMyTrains(_ item: StationDetailViewModel.DepartureItem, from: GOStation) {
        let payload = TripPayloadFactory.makePayload(
            trip: item.trip,
            from: from,
            to: item.destination,
            hasPlatformAccess: entitlementManager.hasAccess(to: .platformNumbers)
        )
        guard !tracker.isSaved(tripID: item.trip.id) else { return }
        guard NetworkMonitor.shared.isConnected else {
            ShellHaptics.error()
            navigation.notifyOfflineActionBlocked(message: String(localized: "Cannot track trains while offline"))
            return
        }
        Task {
            await tracker.saveToMyTrains(payload, entitlementManager: entitlementManager)
            if tracker.isSaved(tripID: payload.id) {
                AppAnalytics.logEvent(.tripSaved(source: "station_sheet", line: item.trip.lineCode))
            }
        }
        if let selection = ShellTripFactory.selection(from: payload) {
            navigation.notifyAddedToMyTrains(selection: selection)
        }
    }

    // MARK: - Shared chrome

    @ViewBuilder
    private var sectionHeaderForeground: Color {
        appearance == .shellLight ? ShellTheme.tertiaryText : p.primary.opacity(0.5)
    }

    private var sectionDivider: some View {
        Rectangle()
            .fill(appearance == .shellLight ? ShellTheme.cardBorder : p.divider)
            .frame(height: 1)
    }

    private func stationSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey(title)).textCase(.uppercase)
                .font(.system(size: 12, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(sectionHeaderForeground)
                .textCase(nil)
            content()
        }
    }

    private func sectionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(p.elevated, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
            .overlay {
                if let cardBorder = p.cardBorder {
                    RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                        .stroke(cardBorder, lineWidth: 1)
                }
            }
    }

    private func amenitiesListCard(chips: [StationAmenityChip]) -> some View {
        let visibleChips = amenitiesExpanded ? chips : Array(chips.prefix(5))
        return sectionCard {
            VStack(spacing: 0) {
                ForEach(Array(visibleChips.enumerated()), id: \.element.id) { index, chip in
                    VStack(spacing: 0) {
                        amenityListRow(chip)
                        if index < visibleChips.count - 1 {
                            sectionDivider
                        }
                    }
                }
                if chips.count > 5 {
                    sectionDivider
                    Button {
                        ShellHaptics.selection()
                        amenitiesExpanded.toggle()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: amenitiesExpanded ? "chevron.up" : "chevron.down")
                                .frame(width: 44, alignment: .center)
                                .accessibilityHidden(true)
                            Text(amenitiesExpanded ? String(localized: "Show less") : String(localized: "View more", comment: "Button expanding a station's amenities beyond the first five"))
                            Spacer(minLength: 0)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(p.primary)
                        .frame(minHeight: amenityRowHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("station.amenities.expand")
                }
            }
        }
    }

    private func amenityListRow(_ chip: StationAmenityChip) -> some View {
        HStack(spacing: 12) {
            amenityRowIcon(chip)
                .frame(width: 44, alignment: .center)

            Text(chip.label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(p.primary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .frame(minHeight: amenityRowHeight)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("station.amenity.\(chip.id)")
    }

    @ViewBuilder
    private func amenityRowIcon(_ chip: StationAmenityChip) -> some View {
        if let assetName = chip.assetName {
            BrandLogoImage(
                assetName: assetName,
                height: assetName == BrandLogoAsset.viaRail ? 22 : 18
            )
        } else if let systemImage = chip.systemImage {
            Image(systemName: systemImage)
                .symbolVariant(.fill)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(appearance == .shellLight ? ShellTheme.primaryText : p.primary)
        }
    }

    private func detailRow(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: String.LocalizationValue(label)).uppercased())
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(p.primary.opacity(0.6))
                .tracking(0.8)
            Text(LocalizedStringKey(value))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(p.primary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private var tabShimmer: some View {
        VStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(p.elevated)
                    .frame(height: 72)
                    .shimmering()
            }
        }
    }

    private func emptyState(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(p.primary.opacity(0.5))
            Text(LocalizedStringKey(title))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(p.primary.opacity(0.7))
            Text(LocalizedStringKey(message))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.primary.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 16)
        .background(p.elevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            if let cardBorder = p.cardBorder {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(cardBorder, lineWidth: 1)
            }
        }
    }
}

// MARK: - View model

@MainActor
final class StationDetailViewModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case details
        case performance
        case departures
        case buses
        case alerts

        var id: String { rawValue }

        var title: String {
            switch self {
            case .details: return String(localized: "Details")
            case .performance: return String(localized: "Performance & Stats")
            case .departures: return String(localized: "Trains")
            case .buses: return String(localized: "Buses")
            case .alerts: return String(localized: "Alerts")
            }
        }
    }

    /// One board row ready for `GoTripCard` (same cards as Trips / UP / Union).
    struct DepartureItem: Identifiable, Hashable {
        let id: String
        let trip: GoViewModel.GoTrip
        let destination: GOStation
        var expectedDelayMinutes: Double? = nil

        static func == (lhs: DepartureItem, rhs: DepartureItem) -> Bool {
            lhs.id == rhs.id
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
    }

    struct BusConnection: Identifiable {
        let id: String
        let route: String
        let destination: String
        let departure: Date
        let platform: String?
        var tripNumber: String? = nil
    }

    @Published private(set) var busesAreCached = false
    @Published private(set) var busError: String?
    @Published private(set) var busConnections: [BusConnection] = []
    @Published private(set) var isLoadingBuses = true
    @Published var selectedTab: Tab
    @Published private(set) var departureItems: [DepartureItem] = []
    @Published private(set) var stopDetails: StopDetails?
    @Published private(set) var stationPage: GOStationPageSnapshot?
    /// GTFS `stop_amenities` preferred, then GO website facility flags.
    @Published private(set) var amenityChips: [StationAmenityChip] = []
    @Published private(set) var alerts: [ServiceAlert] = []
    @Published private(set) var isLoading = true
    @Published private(set) var isLoadingBoard = true
    @Published private(set) var isLoadingPage = true
    @Published private(set) var isLoadingAlerts = true
    @Published private(set) var isShowingCachedData = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var stationPageError: String?

    private let stopCode: String
    private let stationName: String
    private let servedLines: [String]
    private let service = GOTransitService.shared

    /// Recent / Earlier buckets matching AlertsView.
    var alertSections: [AlertsSection] {
        Self.groupedAlertSections(from: alerts)
    }

    init(stopCode: String, stationName: String, servedLines: [String], initialTab: Tab = .details) {
        self.stopCode = stopCode
        self.stationName = stationName
        self.servedLines = servedLines
        self.selectedTab = initialTab
    }

    func refreshDepartures() async {
        async let board: Void = refreshNextService()
        async let buses: Void = refreshConnectingBuses()
        _ = await (board, buses)
    }

    func load() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITesting"), ProcessInfo.processInfo.arguments.contains("-UITestStationDetails") {
            amenityChips = [
                ("shelter", "Shelter", "house"), ("washroom", "Washrooms", "toilet"),
                ("bike", "Bike racks", "bicycle"), ("bench", "Benches", "chair"),
                ("parking", "Parking", "parkingsign"), ("tickets", "Ticket machines", "ticket"),
                ("accessibility", "Accessible station", "figure.roll"), ("presto", "PRESTO", "creditcard")
            ].map { .gtfs(id: "fixture.\($0.0)", label: $0.1, systemImage: $0.2) }
            alerts = [
                ServiceAlert(code: "station-detail-ui-notice", lines: [AlertLine(code: "KI"), AlertLine(code: "LW"), AlertLine(code: "LE"), AlertLine(code: "BR")],
                    alertTitle: "Station alert test notice", alertDescription: "Full official notice text for the station alert interaction test."),
                ServiceAlert(code: "station-detail-ui-second", lines: [AlertLine(code: "KI")],
                    alertTitle: "Second station notice", alertDescription: "Additional notice for this train line."),
                ServiceAlert(code: "station-detail-ui-elsewhere", lines: [AlertLine(code: "KI")], stops: [AlertStop(name: "Bramalea GO", code: "BE")],
                    alertTitle: "Other station facility notice", alertDescription: "This unrelated facility notice must not appear in the scoped inbox."),
            ]
            isLoading = false
            return
        }
        #endif
        paintFromCache()
        rebuildAmenityChips()
        isLoading = departureItems.isEmpty && stationPage == nil && amenityChips.isEmpty && alerts.isEmpty
        errorMessage = nil
        stationPageError = nil

        async let busTask: Void = refreshConnectingBuses()
        async let nextTask: Void = refreshNextService()
        async let detailsTask: Void = refreshStopDetails()
        async let pageTask: Void = refreshStationPage()
        async let alertsTask: Void = refreshAlerts()
        _ = await (nextTask, detailsTask, pageTask, alertsTask, busTask)

        rebuildAmenityChips()
        isLoading = false
    }

    private func paintFromCache() {
        if let cached = TransitDataCache.loadNextService(stopCode: stopCode) {
            busConnections = Self.makeBusConnections(from: cached.nextService)
            busesAreCached = true
            departureItems = Self.makeDepartureItems(from: cached.nextService, originStopCode: stopCode)
            isShowingCachedData = true
        }
        if let cached = TransitDataCache.loadStopDetails(stopCode: stopCode) {
            stopDetails = cached.details
        }
        if let cached = TransitDataCache.loadStationPage(stopCode: stopCode) {
            stationPage = cached
            isShowingCachedData = true
        }
        if let cached = TransitDataCache.loadAlerts() {
            alerts = Self.filterAlerts(
                cached.serviceAlerts + cached.infoAlerts,
                stopCode: stopCode,
                stationName: stationName,
                servedLines: servedLines
            )
        }
    }

    private func rebuildAmenityChips() {
        amenityChips = GOStopAmenitiesCatalog.mergedAmenityChips(
            stopCode: stopCode,
            stationPage: stationPage
        )
    }

    private func refreshNextService() async {
        isLoadingBoard = true
        defer {
            isLoadingBoard = false
            if Self.connectingBusNextServiceStopCode(forRailStop: stopCode) == nil {
                isLoadingBuses = false
            }
        }
        do {
            let response = try await service.getNextService(stopCode: stopCode)
            let next = response.nextService
            if Self.connectingBusNextServiceStopCode(forRailStop: stopCode) == nil {
                busConnections = Self.makeBusConnections(from: next)
                busesAreCached = false
            }
            departureItems = Self.makeDepartureItems(from: next, originStopCode: stopCode)
            errorMessage = nil
            TransitDataCache.saveNextService(
                .init(stopCode: stopCode, nextService: next, savedAt: Date())
            )
            isShowingCachedData = false
        } catch {
            if departureItems.isEmpty && busConnections.isEmpty {
                errorMessage = error.localizedDescription
            } else {
                isShowingCachedData = true
            }
        }
    }

    /// Verified GO bus terminals paired with rail stops (Brampton, Union).
    private func refreshConnectingBuses() async {
        guard let busBoardStopCode = Self.connectingBusNextServiceStopCode(forRailStop: stopCode) else { return }
        isLoadingBuses = true
        defer { isLoadingBuses = false }
        if let cached = TransitDataCache.loadNextService(stopCode: busBoardStopCode) {
            busConnections = Self.makeBusConnections(from: cached.nextService)
            busesAreCached = true
        }
        do {
            let response = try await service.getNextService(stopCode: busBoardStopCode)
            busConnections = Self.makeBusConnections(from: response.nextService)
            TransitDataCache.saveNextService(
                .init(stopCode: busBoardStopCode, nextService: response.nextService, savedAt: Date())
            )
            busesAreCached = false
            busError = nil
        } catch {
            busError = String(localized: "Bus connections are temporarily unavailable. Pull down to retry.")
        }
    }

    /// Metrolinx NextService stop for the paired bus terminal (not the rail platform board).
    static func connectingBusNextServiceStopCode(forRailStop railStopCode: String) -> String? {
        switch railStopCode.uppercased() {
        case "BR": return "00221"
        case "UN": return "02300"
        default: return nil
        }
    }

    static func busConnections(from data: NextServiceData?) -> [BusConnection] {
        makeBusConnections(from: data)
    }

    private func refreshStopDetails() async {
        do {
            let response = try await service.getStopDetails(stopCode: stopCode)
            stopDetails = response.stop
            TransitDataCache.saveStopDetails(
                .init(stopCode: stopCode, details: response.stop, savedAt: Date())
            )
        } catch {
            // Keep cached Metrolinx stop details if present.
        }
    }

    private func refreshStationPage() async {
        isLoadingPage = true
        defer { isLoadingPage = false }
        do {
            let snapshot = try await GOStationPageService.shared.fetchStationPage(stopCode: stopCode)
            stationPage = snapshot
            stationPageError = nil
            TransitDataCache.saveStationPage(snapshot)
            rebuildAmenityChips()
            isShowingCachedData = false
        } catch {
            if stationPage == nil {
                stationPageError = error.localizedDescription
            } else {
                isShowingCachedData = true
            }
            rebuildAmenityChips()
        }
    }

    func refreshStatusAlerts() async { await refreshAlerts(forceRefresh: true) }

    private func refreshAlerts(forceRefresh: Bool = false) async {
        isLoadingAlerts = true
        defer { isLoadingAlerts = false }
        do {
            // Reuses device cache + coalesced network refresh (10 min freshness).
            let payload = try await ServiceAlertsStore.load(forceRefresh: forceRefresh)
            alerts = Self.filterAlerts(
                payload.serviceAlerts + payload.infoAlerts,
                stopCode: stopCode,
                stationName: stationName,
                servedLines: servedLines
            )
        } catch {
            // Keep filtered cache if present.
        }
    }

    static func groupedAlertSections(from alerts: [ServiceAlert]) -> [AlertsSection] {
        let recentCutoff = Date().addingTimeInterval(-48 * 3600)
        var recent: [ServiceAlert] = []
        var earlier: [ServiceAlert] = []

        for alert in alerts {
            if let date = alert.postedDate {
                if date >= recentCutoff {
                    recent.append(alert)
                } else {
                    earlier.append(alert)
                }
            } else {
                recent.append(alert)
            }
        }

        var sections: [AlertsSection] = []
        if !recent.isEmpty {
            sections.append(AlertsSection(id: "recent", title: String(localized: "Recent", comment: "Section header for recent service alerts"), alerts: recent))
        }
        if !earlier.isEmpty {
            sections.append(AlertsSection(id: "earlier", title: String(localized: "Earlier", comment: "Section header for earlier service alerts"), alerts: earlier))
        }
        return sections
    }

    static func filterAlerts(
        _ alerts: [ServiceAlert],
        stopCode: String,
        stationName: String,
        servedLines: [String]
    ) -> [ServiceAlert] {
        let stationStopCodes = Set([
            stopCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
            GOStation.scheduleStopCode(for: stopCode).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        ].filter { !$0.isEmpty })

        let stationLineCodes = Set(
            servedLines.compactMap { GOLine.find(code: $0)?.code }
        )
        let stationLineNames = Set(
            servedLines.compactMap { GOLine.find(code: $0)?.name.lowercased() }
        )
        let trimmedStationName = stationName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return alerts.filter { alert in
            if alert.isExpired() { return false }
            if !alert.indexedStopCodes().isDisjoint(with: stationStopCodes) {
                return true
            }
            if !trimmedStationName.isEmpty,
               let stops = alert.stops,
               stops.contains(where: {
                   let stopName = ($0.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                   return !stopName.isEmpty && (stopName == trimmedStationName || stopName.contains(trimmedStationName))
               }) {
                return true
            }

            if !(alert.stops?.isEmpty ?? true) { return false }

            var explicitLineCodes = Set<String>()
            var hasExplicitLineTags = false

            if let lines = alert.lines {
                for raw in lines.compactMap({ $0.code?.trimmingCharacters(in: .whitespacesAndNewlines) }) where !raw.isEmpty {
                    hasExplicitLineTags = true
                    if let goLine = GOLine.find(code: raw) ?? GOLine.match(text: raw) {
                        explicitLineCodes.insert(goLine.code)
                    }
                }
            }

            if let affected = alert.affectedLines {
                for raw in affected.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !raw.isEmpty {
                    hasExplicitLineTags = true
                    if let goLine = GOLine.find(code: raw) ?? GOLine.match(text: raw) {
                        explicitLineCodes.insert(goLine.code)
                    }
                }
            }

            if !explicitLineCodes.isDisjoint(with: stationLineCodes) {
                return true
            }

            let hasExplicitStops = !(alert.stops?.isEmpty ?? true)
            if hasExplicitLineTags || hasExplicitStops {
                return false
            }

            let haystack = [
                alert.alertTitle,
                alert.alertDescription,
                alert.subjectEnglish,
                alert.bodyEnglish
            ]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")

            if !trimmedStationName.isEmpty && haystack.contains(trimmedStationName) {
                return true
            }

            return stationLineNames.contains(where: { haystack.contains($0) })
        }
    }

    private static func makeBusConnections(from data: NextServiceData?) -> [BusConnection] {
        let now = Date()
        var seen = Set<String>()
        return (data?.lines ?? []).flatMap { line -> [BusConnection] in
            guard let route = busRouteLabel(from: line) else { return [] }
            return line.extractedTrips.compactMap { trip in
                guard let departure = dateFromTransitTime(trip.departureTimeRaw, reference: now),
                      departure >= now.addingTimeInterval(-60) else { return nil }
                let destination = busConnectionDestination(trip: trip, line: line)
                let id = "\(route)|\(trip.tripNumber ?? destination)|\(departure.timeIntervalSince1970)"
                guard seen.insert(id).inserted else { return nil }
                return BusConnection(id: id, route: route, destination: destination,
                                     departure: departure, platform: trip.resolvedPlatform == "*" ? nil : trip.resolvedPlatform,
                                     tripNumber: trip.tripNumber)
            }
        }.sorted { $0.departure < $1.departure }
    }

    /// Route number for the left column (numeric `LineCode`, optionally with a branch letter).
    private static func busRouteLabel(from line: LineService) -> String? {
        guard let code = line.lineCode?.trimmingCharacters(in: .whitespacesAndNewlines),
              !code.isEmpty,
              code.first?.isNumber == true else { return nil }
        return code
    }

    private static func busConnectionDestination(trip: TripService, line: LineService) -> String {
        let candidates = [trip.destinationName, line.directionName, trip.destinationCode]
        for raw in candidates {
            guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
            if isGenericBusServiceLabel(text) { continue }
            return text
        }
        return String(localized: "Destination unavailable")
    }

    private static func isGenericBusServiceLabel(_ text: String) -> Bool {
        let normalized = text.lowercased()
        return normalized == "go bus"
            || normalized == "go buses"
            || normalized == "bus"
            || normalized.hasPrefix("go bus ")
    }

    private static func makeDepartureItems(from data: NextServiceData?, originStopCode: String) -> [DepartureItem] {
        guard let lines = data?.lines, !lines.isEmpty else { return [] }
        let now = Date()
        var items: [DepartureItem] = []

        for line in lines {
            let code = (line.lineCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let displayCode = code.uppercased() == "GT" ? "KI" : code.uppercased()
            guard GOLine.find(code: displayCode) != nil else { continue }
            let resolvedLineName = line.lineName
                ?? GOLine.find(code: displayCode)?.name
                ?? line.directionName
                ?? "GO Service"

            for (index, trip) in line.extractedTrips.prefix(8).enumerated() {
                guard let item = makeDepartureItem(
                    trip: trip,
                    lineCode: displayCode,
                    lineName: resolvedLineName,
                    directionName: line.directionName,
                    index: index,
                    now: now,
                    originStopCode: originStopCode
                ) else { continue }
                items.append(item)
            }
        }

        return items.sorted { lhs, rhs in
            lhs.trip.departDate < rhs.trip.departDate
        }
    }

    private static func makeDepartureItem(
        trip: TripService,
        lineCode: String,
        lineName: String,
        directionName: String?,
        index: Int,
        now: Date,
        originStopCode: String
    ) -> DepartureItem? {
        let departDate = dateFromTransitTime(
            trip.computedDepartureTime
                ?? trip.estimatedTime
                ?? trip.scheduledDepartureTime
                ?? trip.scheduledTime,
            reference: now
        )
        guard let departDate else { return nil }

        let status = DepartureStatus(fromString: trip.status)
        let destinationName = compactDestination(
            trip.destinationName ?? trip.destinationCode ?? directionName ?? lineName
        )
        let destination = resolveDestination(
            code: trip.destinationCode,
            name: trip.destinationName ?? destinationName,
            lineCode: lineCode
        )
        let travelMinutes = estimatedTravelMinutes(
            fromCode: originStopCode,
            to: destination
        )
        let arriveDate = Calendar.current.date(byAdding: .minute, value: travelMinutes, to: departDate)
            ?? departDate

        let patterns = PlatformPatternsStore.loadPatterns()
        let platformPrediction = PlatformPatternsStore.prediction(
            from: patterns,
            fromStop: originStopCode,
            toStop: destination.stopCode,
            tripNumber: trip.tripNumber,
            lineCode: lineCode,
            departDate: departDate
        )
        let observedPlatform = trip.resolvedPlatform
        let goTrip = GoViewModel.GoTrip(
            tripNumber: trip.tripNumber,
            lineCode: lineCode,
            lineName: lineName,
            departDate: departDate,
            arrivalDate: arriveDate,
            duration: AppTheme.durationLabel(minutes: travelMinutes),
            platform: observedPlatform,
            likelyPlatform: observedPlatform == nil ? platformPrediction?.platform : nil,
            likelyPlatformConfidence: observedPlatform == nil ? platformPrediction?.confidence : nil,
            likelyPlatformSampleSize: observedPlatform == nil ? platformPrediction?.sampleSize : nil,
            status: status,
            statusDetail: nil,
            mode: GOLine.find(code: lineCode) != nil ? .train : .bus,
            timelineStops: nil,
            isExpress: false
        )

        return DepartureItem(
            id: "\(lineCode)|\(trip.tripNumber ?? "-")|\(index)|\(Int(departDate.timeIntervalSince1970))",
            trip: goTrip,
            destination: destination,
            expectedDelayMinutes: {
                guard let scheduled = dateFromTransitTime(trip.scheduledDepartureTime ?? trip.scheduledTime, reference: now),
                      let expected = dateFromTransitTime(trip.computedDepartureTime ?? trip.estimatedTime, reference: now) else { return nil }
                return max(0, expected.timeIntervalSince(scheduled) / 60)
            }()
        )
    }

    private static func resolveDestination(code: String?, name: String, lineCode: String) -> GOStation {
        if let code, let station = GOStation.station(forStopCode: code) {
            return station
        }

        let needle = normalizedDestinationName(name)
        if !needle.isEmpty {
            let stations = GOStation.all
            if let exact = stations.first(where: {
                normalizedDestinationName($0.name) == needle
                    || normalizedDestinationName($0.contextMenuName) == needle
            }) {
                return exact
            }
            let contained = stations.filter {
                let candidate = normalizedDestinationName($0.name)
                return candidate.contains(needle) || needle.contains(normalizedDestinationName($0.contextMenuName))
            }
            if contained.count == 1 {
                return contained[0]
            }
        }

        let terminals = GOStation.stations(forLine: lineCode)
            .filter { $0.stopCode != "UN" }
        if let terminal = terminals.last {
            return terminal
        }

        return GOStation(
            stopCode: "--",
            name: name,
            latitude: GOStation.union.latitude,
            longitude: GOStation.union.longitude,
            lines: [lineCode]
        )
    }

    private static func estimatedTravelMinutes(fromCode: String, to: GOStation) -> Int {
        guard let from = GOStation.station(forStopCode: fromCode) else { return 25 }
        let distanceKm = from.distance(
            from: CLLocation(latitude: to.latitude, longitude: to.longitude)
        ) / 1000
        return max(8, Int(distanceKm / 50 * 60))
    }

    private static func normalizedDestinationName(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "^[A-Z]{2}\\s*-\\s*", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static func compactDestination(_ name: String) -> String {
        name.components(separatedBy: " - ").last!
            .replacingOccurrences(of: " Station", with: "")
            .replacingOccurrences(of: " Innovation District", with: "")
            .replacingOccurrences(of: " GO", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Built once: this runs for every departure and bus row.
    private static let transitTimestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static func dateFromTransitTime(_ raw: String?, reference: Date) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }

        if let date = transitTimestampFormatter.date(from: raw) {
            return date
        }

        guard let time = raw.transitDate() else { return nil }
        let calendar = Calendar.current
        let day = calendar.dateComponents([.year, .month, .day], from: reference)
        let clock = calendar.dateComponents([.hour, .minute, .second], from: time)
        var parts = DateComponents()
        parts.year = day.year
        parts.month = day.month
        parts.day = day.day
        parts.hour = clock.hour
        parts.minute = clock.minute
        parts.second = clock.second ?? 0
        guard var date = calendar.date(from: parts) else { return nil }
        if date < reference.addingTimeInterval(-2 * 60 * 60) {
            date = calendar.date(byAdding: .day, value: 1, to: date) ?? date
        }
        return date
    }
}
