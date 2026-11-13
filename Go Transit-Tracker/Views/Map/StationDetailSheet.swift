//
//  StationDetailSheet.swift
//  Go Transit-Tracker
//
//  Map station bottom sheet with GO Transit–style sections:
//  Details · Facilities · Departures · Alerts. Section chrome uses Riot Mobile–
//  style rounded section pills and a destination menu for the train board.
//  Amenities prefer Metrolinx GTFS `stop_amenities.txt`, then enrich with
//  gotransit.com page data plus Metrolinx NextService / fares / alerts.
//  Carrier marks: bundled GO Transit + VIA Rail logos via BrandLogos.
//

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
    @Environment(\.shellPaneClose) private var paneClose
    let station: MapStationPoint
    var userLocation: CLLocation? = nil
    var appearance: StationDetailAppearance = .mapDark

    @ObservedObject private var tracker = TrainTrackingManager.shared
    @StateObject private var viewModel: StationDetailViewModel
    @State private var now = Date()
    @State private var selectedDestinationCode: String?
    @ScaledMetric(relativeTo: .footnote) private var amenityRowHeight: CGFloat = 64
    /// Drives the selected section pill.
    @Namespace private var stationTabSelection

    init(
        station: MapStationPoint,
        userLocation: CLLocation? = nil,
        appearance: StationDetailAppearance = .mapDark
    ) {
        self.station = station
        self.userLocation = userLocation
        self.appearance = appearance
        _viewModel = StateObject(
            wrappedValue: StationDetailViewModel(
                stopCode: station.stopCode,
                stationName: station.title,
                servedLines: station.servedLines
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
        .task {
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            await viewModel.load()
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { tick in
            now = tick
            if viewModel.selectedTab == .departures || viewModel.selectedTab == .details {
                Task { await viewModel.refreshDepartures() }
            }
        }
    }

    private var coreSheet: some View {
        NavigationStack {
            Group {
                if appearance == .shellLight {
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
            .toolbar(appearance == .shellLight ? .hidden : .automatic, for: .navigationBar)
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

            if viewModel.selectedTab == .alerts {
                alertsScrollContent
            } else if viewModel.selectedTab == .departures {
                stationDeparturesList
            } else {
                ScrollView {
                    tabContent
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 32)
                }
                .refreshable {
                    await viewModel.load()
                    ShellHaptics.refreshCompleted()
                }
            }
        }
    }

    private var shellLightScrollHost: some View {
        Group {
            if viewModel.selectedTab == .alerts {
                alertsScrollContent
            } else if viewModel.selectedTab == .departures {
                stationDeparturesList
            } else {
                ScrollView {
                    tabContent
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                }
                .refreshable {
                    await viewModel.load()
                    ShellHaptics.refreshCompleted()
                }
            }
        }
        .shellPinnedHeader {
            shellLightPinnedChrome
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
        formatter.locale = Locale(identifier: "en_CA")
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
                        if viewModel.selectedTab != tab {
                            ShellHaptics.selection()
                        }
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
    private var tabContent: some View {
        switch viewModel.selectedTab {
        case .details:
            detailsTab
        case .facilities:
            facilitiesTab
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
                                    ServiceAlertRow(
                                        alert: alert,
                                        isUnread: alert.isUnread(since: SharedDefaults.lastAlertsOpenedAt),
                                        style: .full,
                                        showsDivider: index < section.alerts.count - 1
                                    )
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

    // MARK: - Details tab

    @ViewBuilder
    private var detailsTab: some View {
        let page = viewModel.stationPage
        let info = page?.info

        busConnectionsSection
            .padding(.bottom, 20)

        if viewModel.isLoadingPage && page == nil {
            tabShimmer
        } else if page == nil, viewModel.stationPageError != nil {
            emptyState(
                icon: "building.2",
                title: "Couldn't load station details",
                message: viewModel.stationPageError ?? "Try again when you're online."
            )
        } else {
            VStack(alignment: .leading, spacing: 20) {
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

                if let connections = sortedTransitConnections, !connections.isEmpty {
                    stationSection("Transit connections") {
                        sectionCard {
                            ForEach(connections, id: \.self) { name in
                                HStack(spacing: 10) {
                                    if let carrier = BrandLogoAsset.carrier(matching: name) {
                                        CarrierLogoView(carrier: carrier, height: 16)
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

    private var busConnectionsSection: some View {
        stationSection("Bus connections") {
            sectionCard {
                if station.stopCode == "BR" {
                    Text("Board at Brampton Bus Terminal · Nearby")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(p.primary.opacity(0.65))
                } else if station.stopCode.uppercased() == "UN" {
                    Text("Union Station Bus Terminal · Bay Street")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(p.primary.opacity(0.65))
                }
                if viewModel.isLoadingBuses && viewModel.busConnections.isEmpty {
                    TripDetailLoadingSkeleton(label: "Loading bus connections")
                } else if viewModel.busConnections.isEmpty {
                    Text((viewModel.busError != nil || viewModel.errorMessage != nil)
                         ? "Bus connections are temporarily unavailable. Pull down to retry."
                         : "No upcoming buses returned for this station. Nearby bus stops may have additional service.")
                        .font(.system(size: 13))
                        .foregroundStyle(p.primary.opacity(0.65))
                } else {
                    ForEach(viewModel.busConnections) { bus in
                        busConnectionRow(bus)
                    }
                    if viewModel.busesAreCached || viewModel.busError != nil {
                        Text("Saved departures · Pull down to refresh")
                            .font(.system(size: 12))
                            .foregroundStyle(p.primary.opacity(0.65))
                    }
                }
            }
        }
    }

    private func busConnectionRow(_ bus: StationDetailViewModel.BusConnection) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(bus.route)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(p.primary)
                .frame(minWidth: 52, alignment: .leading)
                .accessibilityLabel("Route \(bus.route)")

            VStack(alignment: .leading, spacing: 4) {
                Text("Towards \(bus.destination)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(p.primary)
                if let platform = bus.platform {
                    ShellPlatformChip(platformText: platform, isBus: true, style: .filled, listRow: true)
                }
            }

            Spacer(minLength: 8)

            Text(bus.departure.formattedTransitTime(using: settings.timeFormat))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(p.primary)
                .monospacedDigit()
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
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

    @ViewBuilder
    private var facilitiesTab: some View {
        let page = viewModel.stationPage
        let amenityChips = viewModel.amenityChips
        let parkingLots = page?.parkingLots ?? []
        let hasFareContent = viewModel.fareToUnion != nil || station.stopCode.uppercased() == "UN"
        let hasAnyContent = !amenityChips.isEmpty || !parkingLots.isEmpty || hasFareContent

        if viewModel.isLoading && !hasAnyContent {
            tabShimmer
        } else if !hasAnyContent {
            emptyState(
                icon: "wrench.and.screwdriver",
                title: "No facilities yet",
                message: "Station amenities will appear here when available."
            )
        } else {
            VStack(alignment: .leading, spacing: 20) {
                if !amenityChips.isEmpty {
                    stationSection("Amenities") {
                        amenitiesListCard(chips: amenityChips)
                    }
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

                if let fare = viewModel.fareToUnion {
                    stationSection("Fares") {
                        sectionCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("To Union Station")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(p.primary)
                                    Text(fare.label)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(p.primary.opacity(0.5))
                                }
                                Spacer()
                                Text(fare.formattedAmount ?? fare.amountText ?? "--")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(p.accent)
                                    .monospacedDigit()
                            }
                        }
                    }
                } else if station.stopCode.uppercased() == "UN" {
                    stationSection("Fares") {
                        sectionCard {
                            Text("You're at Union. Open Trips to price a journey.")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(p.primary.opacity(0.55))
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
            return "Towards \(destination.displayName)"
        }
        let increasing = directionAxis(destination, line: line) > directionAxis(origin, line: line)
        let direction = ["BR", "RH", "ST"].contains(line)
            ? (increasing ? "Northbound" : "Southbound")
            : (increasing ? "Eastbound" : "Westbound")
        return "\(direction) towards \(destination.displayName)"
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
                    .map { directionLabel($0) } ?? "All directions")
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

    @ViewBuilder
    private var stationDeparturesList: some View {
        VStack(spacing: 0) {
            directionMenu
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 8)
            departuresSectionHeader

            if viewModel.isLoadingBoard && viewModel.departureItems.isEmpty {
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
                .padding(.bottom, 32)
            } else if viewModel.departureItems.isEmpty {
                emptyState(
                    icon: "clock.badge.questionmark",
                    title: "No upcoming service",
                    message: "Nothing scheduled from this stop right now."
                )
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            } else if filteredDepartureItems.isEmpty {
                emptyState(
                    icon: "clock.badge.questionmark",
                    title: "No upcoming trains in this direction",
                    message: "Choose All directions to see other trains from this station."
                )
                .padding(.horizontal, 20)
            } else if let fromStation = goStation {
                List {
                    ForEach(filteredDepartureItems) { item in
                        ShellTripScheduleRow(
                            trip: item.trip,
                            from: fromStation,
                            to: item.destination,
                            titleStyle: .destinationOnly,
                            now: now,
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
            navigation.notifyOfflineActionBlocked(message: "Cannot track trains while offline")
            return
        }
        Task {
            await tracker.saveToMyTrains(payload, entitlementManager: entitlementManager)
            if tracker.isSaved(tripID: payload.id) {
                AppAnalytics.logEvent(.tripSaved(source: "station_sheet"))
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
            Text(title.uppercased())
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
        sectionCard {
            VStack(spacing: 0) {
                ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                    VStack(spacing: 0) {
                        amenityListRow(chip)
                        if index < chips.count - 1 {
                            sectionDivider
                        }
                    }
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
            Text(label.uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(p.primary.opacity(0.4))
                .tracking(0.8)
            Text(value)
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
                .foregroundStyle(p.primary.opacity(0.35))
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(p.primary.opacity(0.7))
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.primary.opacity(0.45))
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
        case facilities
        case details
        case departures
        case alerts

        var id: String { rawValue }

        var title: String {
            switch self {
            case .details: return "Details"
            case .facilities: return "Facilities"
            case .departures: return "Trains"
            case .alerts: return "Alerts"
            }
        }
    }

    /// One board row ready for `GoTripCard` (same cards as Trips / UP / Union).
    struct DepartureItem: Identifiable, Hashable {
        let id: String
        let trip: GoViewModel.GoTrip
        let destination: GOStation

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
    }

    @Published private(set) var busesAreCached = false
    @Published private(set) var busError: String?
    @Published private(set) var busConnections: [BusConnection] = []
    @Published private(set) var isLoadingBuses = true
    @Published var selectedTab: Tab = .facilities
    @Published private(set) var departureItems: [DepartureItem] = []
    @Published private(set) var stopDetails: StopDetails?
    @Published private(set) var stationPage: GOStationPageSnapshot?
    /// GTFS `stop_amenities` preferred, then GO website facility flags.
    @Published private(set) var amenityChips: [StationAmenityChip] = []
    @Published private(set) var alerts: [ServiceAlert] = []
    @Published private(set) var fareToUnion: FareQuote?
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

    init(stopCode: String, stationName: String, servedLines: [String]) {
        self.stopCode = stopCode
        self.stationName = stationName
        self.servedLines = servedLines
    }

    func refreshDepartures() async {
        async let board: Void = refreshNextService()
        async let buses: Void = refreshConnectingBuses()
        _ = await (board, buses)
    }

    func load() async {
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
        async let fareTask: Void = refreshFareToUnion()
        _ = await (nextTask, detailsTask, pageTask, alertsTask, fareTask, busTask)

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
            busError = "Bus connections are temporarily unavailable. Pull down to retry."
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

    private func refreshAlerts() async {
        isLoadingAlerts = true
        defer { isLoadingAlerts = false }
        do {
            // Reuses device cache + coalesced network refresh (10 min freshness).
            let payload = try await ServiceAlertsStore.load(forceRefresh: false)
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

    private func refreshFareToUnion() async {
        let code = stopCode.uppercased()
        guard code != "UN" else {
            fareToUnion = nil
            return
        }
        do {
            let response = try await service.getFares(from: code, to: "UN")
            fareToUnion = response.primaryFare
        } catch {
            fareToUnion = nil
        }
    }

    private static func groupedAlertSections(from alerts: [ServiceAlert]) -> [AlertsSection] {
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
            sections.append(AlertsSection(id: "recent", title: "Recent", alerts: recent))
        }
        if !earlier.isEmpty {
            sections.append(AlertsSection(id: "earlier", title: "Earlier", alerts: earlier))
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
                                     departure: departure, platform: trip.resolvedPlatform == "*" ? nil : trip.resolvedPlatform)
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
        return "Destination unavailable"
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
            destination: destination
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

    private static func dateFromTransitTime(_ raw: String?, reference: Date) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }

        let full = DateFormatter()
        full.locale = Locale(identifier: "en_CA_POSIX")
        full.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let date = full.date(from: raw) {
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
