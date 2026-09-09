//
//  StationDetailSheet.swift
//  Go Transit-Tracker
//
//  Flighty-styled map station bottom sheet with GO Transit–style sections:
//  Details · Facilities · Departures · Alerts. Section chrome uses Riot Mobile–
//  style left-aligned text tabs + lime underline (not UIKit segmented control).
//  Amenities prefer Metrolinx GTFS `stop_amenities.txt`, then enrich with
//  gotransit.com page data plus Metrolinx NextService / fares / alerts.
//  Carrier marks: bundled GO Transit + VIA Rail logos via BrandLogos.
//

import SwiftUI
import CoreLocation
import Combine

// MARK: - Sheet

struct StationDetailSheet: View {
    @EnvironmentObject private var settings: AppSettings
    let station: MapStationPoint
    var userLocation: CLLocation? = nil

    @StateObject private var viewModel: StationDetailViewModel
    /// Drives the sliding lime underline under the active section tab.
    @Namespace private var stationTabUnderline

    init(
        station: MapStationPoint,
        userLocation: CLLocation? = nil
    ) {
        self.station = station
        self.userLocation = userLocation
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

    var body: some View {
        NavigationStack {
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

                // Lime underline sits on the horizontal divider (ZStack), not above it.
                tabPicker

                if viewModel.selectedTab == .alerts {
                    alertsScrollContent
                } else {
                    ScrollView {
                        tabContent
                            .padding(.horizontal, 20)
                            .padding(.top, 16)
                            .padding(.bottom, 32)
                    }
                }
            }
            .background(Color.ink.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Station")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.paper.opacity(0.55))
                }
            }
        }
        .preferredColorScheme(settings.appearance.colorScheme)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.ink)
        .task {
            await viewModel.load()
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Stop code + distance share one baseline row (km next to BR).
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(station.stopCode)
                    .font(FlightyTheme.stationCodeFont(hero: true))
                    .foregroundStyle(Color.paper)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                if let distanceText {
                    Text(distanceText)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.lime)
                }

                Spacer(minLength: 0)
            }

            Text(station.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)

            if !station.servedLines.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(station.servedLines, id: \.self) { code in
                            if let line = GOLine.find(code: code) {
                                stationLineChip(
                                    code: code,
                                    name: line.name,
                                    color: Color(hex: line.color)
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    private func stationLineChip(code: String, name: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(code)
                .font(.system(size: 10, weight: .black, design: .monospaced))
            Text(name)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(color, in: Capsule())
    }

    private var cachedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 12, weight: .semibold))
            Text("Showing cached station info")
                .font(.system(size: 12, weight: .medium))
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.paper.opacity(0.55))
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// Riot Mobile–style section tabs. Lime underline shares the divider edge
    /// (ZStack) so the accent rides the rule instead of floating above it.
    private var tabPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 24) {
                ForEach(StationDetailViewModel.Tab.allCases) { tab in
                    let isSelected = viewModel.selectedTab == tab
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            viewModel.selectedTab = tab
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(tab.title)
                                .font(.system(size: 15, weight: isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? Color.paper : Color.paper.opacity(0.45))
                                .padding(.bottom, 10)

                            // 3pt band: divider paints behind; selected lime bar on top.
                            ZStack {
                                if isSelected {
                                    Capsule()
                                        .fill(Color.lime)
                                        .frame(height: 3)
                                        .frame(maxWidth: .infinity)
                                        .matchedGeometryEffect(
                                            id: "stationTabUnderline",
                                            in: stationTabUnderline
                                        )
                                } else {
                                    Color.clear.frame(height: 3)
                                }
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
            .padding(.trailing, 8)
            .background(alignment: .bottom) {
                Rectangle()
                    .fill(Color.paper.opacity(0.08))
                    .frame(height: 1)
            }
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
            departuresTab
        case .alerts:
            EmptyView()
        }
    }

    /// Dedicated scroll host so Recent / Earlier headers can pin like AlertsView.
    private var alertsScrollContent: some View {
        Group {
            if viewModel.isLoading && viewModel.alerts.isEmpty {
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
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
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

        if viewModel.isLoading && page == nil {
            tabShimmer
        } else if page == nil, viewModel.stationPageError != nil {
            emptyState(
                icon: "building.2",
                title: "Couldn't load station details",
                message: viewModel.stationPageError ?? "Try again when you're online."
            )
        } else {
            VStack(alignment: .leading, spacing: 16) {
                detailCard(title: "ABOUT") {
                    if let type = info?.transportType ?? info?.locationType {
                        detailRow(label: "Type", value: type)
                    }
                    if let address = info?.address, !address.isEmpty {
                        detailRow(label: "Address", value: address)
                    }
                    accessibilityRows(info: info)
                    if let hours = page?.ticketSaleHours, !hours.isEmpty {
                        detailRow(label: "Staffed hours", value: hours.joined(separator: "\n"))
                    }
                }

                if let connections = sortedTransitConnections, !connections.isEmpty {
                    detailCard(title: "TRANSIT CONNECTIONS") {
                        ForEach(connections, id: \.self) { name in
                            HStack(spacing: 10) {
                                if let carrier = BrandLogoAsset.carrier(matching: name) {
                                    CarrierLogoView(carrier: carrier, height: 16)
                                } else {
                                    Image(systemName: "arrow.triangle.branch")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Color.lime)
                                        .frame(width: 20)
                                }
                                Text(name)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Color.paper.opacity(0.85))
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                if let contacts = page?.contacts, !contacts.isEmpty {
                    detailCard(title: "CONTACT") {
                        ForEach(contacts) { contact in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(contact.displayName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.paper)
                                if let phone = contact.servicePhone, !phone.isEmpty {
                                    Text(phone)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Color.lime)
                                }
                            }
                            .padding(.vertical, 4)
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
                        .foregroundStyle(Color.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color.lime, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open station page on gotransit.com")
                }
            }
        }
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
        case .none: return 2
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
            VStack(alignment: .leading, spacing: 16) {
                // GTFS flags first, then GO website enrichment (Wi‑Fi, elevators, …).
                if !amenityChips.isEmpty {
                    detailCard(title: "AMENITIES") {
                        LazyVGrid(
                            columns: [GridItem(.flexible()), GridItem(.flexible())],
                            spacing: 8
                        ) {
                            ForEach(amenityChips) { chip in
                                HStack(spacing: 8) {
                                    amenityChipIcon(chip)
                                    Text(chip.label)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(Color.paper.opacity(0.85))
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.85)
                                    Spacer(minLength: 0)
                                }
                                .padding(10)
                                .background(Color.ink.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }

                if !parkingLots.isEmpty {
                    detailCard(title: "PARKING") {
                        ForEach(parkingLots) { lot in
                            HStack {
                                Text(lot.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Color.paper)
                                Spacer()
                                if let spots = lot.spotCount {
                                    Text("\(spots) spots")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Color.paper.opacity(0.55))
                                        .monospacedDigit()
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                if let fare = viewModel.fareToUnion {
                    detailCard(title: "FARES") {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("To Union Station")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Color.paper)
                                Text(fare.label)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Color.paper.opacity(0.5))
                            }
                            Spacer()
                            Text(fare.formattedAmount ?? fare.amountText ?? "—")
                                .font(.system(size: 18, weight: .light))
                                .foregroundStyle(Color.lime)
                        }
                    }
                } else if station.stopCode.uppercased() == "UN" {
                    detailCard(title: "FARES") {
                        Text("You're at Union — open Trips to price a journey.")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.paper.opacity(0.55))
                    }
                }
            }
        }
    }

    // MARK: - Departures tab

    @ViewBuilder
    private var departuresTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("NEXT DEPARTURES")
                    .font(FlightyTheme.trackedLabelFont)
                    .tracking(1.2)
                    .foregroundStyle(Color.paper.opacity(0.5))
                if viewModel.isLoading && viewModel.departureItems.isEmpty {
                    ProgressView()
                        .tint(Color.lime)
                        .scaleEffect(0.7)
                } else if !viewModel.isShowingCachedData, !viewModel.departureItems.isEmpty {
                    Circle()
                        .fill(Color.lime)
                        .frame(width: 6, height: 6)
                }
                Spacer(minLength: 0)
            }

            if viewModel.isLoading && viewModel.departureItems.isEmpty {
                tabShimmer
            } else if let error = viewModel.errorMessage, viewModel.departureItems.isEmpty {
                emptyState(
                    icon: "exclamationmark.triangle",
                    title: "Couldn't load departures",
                    message: error
                )
            } else if viewModel.departureItems.isEmpty {
                emptyState(
                    icon: "clock.badge.questionmark",
                    title: "No upcoming service",
                    message: "Nothing scheduled from this stop right now."
                )
            } else if let fromStation = goStation {
                ForEach(Array(viewModel.departureItems.enumerated()), id: \.element.id) { index, item in
                    GoTripCard(
                        trip: item.trip,
                        from: fromStation,
                        to: item.destination,
                        routeFare: nil,
                        allowsExpansion: true,
                        isHero: index == 0,
                        onOpenTripDetail: nil
                    )
                }
            } else {
                emptyState(
                    icon: "mappin.and.ellipse",
                    title: "Station unavailable",
                    message: "Couldn't match this stop to the GO station catalog."
                )
            }
        }
    }

    // MARK: - Shared chrome

    @ViewBuilder
    private func amenityChipIcon(_ chip: StationAmenityChip) -> some View {
        if let assetName = chip.assetName {
            BrandLogoImage(assetName: assetName, height: 14)
                .frame(width: 28, alignment: .leading)
        } else if let systemImage = chip.systemImage {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.lime)
                .frame(width: 20)
        }
    }

    private func detailCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(FlightyTheme.trackedLabelFont)
                .tracking(1.2)
                .foregroundStyle(Color.paper.opacity(0.5))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func detailRow(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.paper.opacity(0.4))
                .tracking(0.8)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.paper.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private var tabShimmer: some View {
        VStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.elevatedInk)
                    .frame(height: 72)
                    .shimmering()
            }
        }
    }

    private func emptyState(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.35))
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.7))
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.paper.opacity(0.45))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 16)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - View model

@MainActor
final class StationDetailViewModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case details
        case facilities
        case departures
        case alerts

        var id: String { rawValue }

        var title: String {
            switch self {
            case .details: return "Details"
            case .facilities: return "Facilities"
            case .departures: return "Departures"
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

    @Published var selectedTab: Tab = .facilities
    @Published private(set) var departureItems: [DepartureItem] = []
    @Published private(set) var stopDetails: StopDetails?
    @Published private(set) var stationPage: GOStationPageSnapshot?
    /// GTFS `stop_amenities` preferred, then GO website facility flags.
    @Published private(set) var amenityChips: [StationAmenityChip] = []
    @Published private(set) var alerts: [ServiceAlert] = []
    @Published private(set) var fareToUnion: FareQuote?
    @Published private(set) var isLoading = false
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

    func load() async {
        paintFromCache()
        rebuildAmenityChips()
        isLoading = departureItems.isEmpty && stationPage == nil && amenityChips.isEmpty && alerts.isEmpty
        errorMessage = nil
        stationPageError = nil

        async let nextTask: Void = refreshNextService()
        async let detailsTask: Void = refreshStopDetails()
        async let pageTask: Void = refreshStationPage()
        async let alertsTask: Void = refreshAlerts()
        async let fareTask: Void = refreshFareToUnion()
        _ = await (nextTask, detailsTask, pageTask, alertsTask, fareTask)

        rebuildAmenityChips()
        isLoading = false
    }

    private func paintFromCache() {
        if let cached = TransitDataCache.loadNextService(stopCode: stopCode) {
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
        do {
            let response = try await service.getNextService(stopCode: stopCode)
            let next = response.nextService
            departureItems = Self.makeDepartureItems(from: next, originStopCode: stopCode)
            errorMessage = nil
            TransitDataCache.saveNextService(
                .init(stopCode: stopCode, nextService: next, savedAt: Date())
            )
            isShowingCachedData = false
        } catch {
            if departureItems.isEmpty {
                errorMessage = error.localizedDescription
            } else {
                isShowingCachedData = true
            }
        }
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

    private static func filterAlerts(
        _ alerts: [ServiceAlert],
        stopCode: String,
        stationName: String,
        servedLines: [String]
    ) -> [ServiceAlert] {
        let lineTokens = Set(
            servedLines.flatMap { code -> [String] in
                var tokens = [code.lowercased()]
                if let name = GOLine.find(code: code)?.name {
                    tokens.append(name.lowercased())
                }
                return tokens
            }
        )
        let stop = stopCode.lowercased()
        let name = stationName.lowercased()

        return alerts.filter { alert in
            if let stops = alert.stops, stops.contains(where: {
                ($0.code ?? "").lowercased() == stop
                    || ($0.name ?? "").lowercased().contains(name)
            }) {
                return true
            }

            if let lines = alert.lines {
                let alertCodes = lines.compactMap { $0.code?.lowercased() }
                if !Set(alertCodes).isDisjoint(with: lineTokens) {
                    return true
                }
            }

            if let affected = alert.affectedLines?.lowercased() {
                if lineTokens.contains(where: { affected.contains($0) }) {
                    return true
                }
            }

            let haystack = [
                alert.alertTitle,
                alert.alertDescription,
                alert.subjectEnglish,
                alert.bodyEnglish
            ]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")

            if haystack.contains(stop) || (!name.isEmpty && haystack.contains(name)) {
                return true
            }

            return lineTokens.contains(where: { haystack.contains($0) })
        }
    }

    private static func makeDepartureItems(from data: NextServiceData?, originStopCode: String) -> [DepartureItem] {
        guard let lines = data?.lines, !lines.isEmpty else { return [] }
        let now = Date()
        var items: [DepartureItem] = []

        for line in lines {
            let code = (line.lineCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let displayCode = code.isEmpty ? "GO" : code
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

        let goTrip = GoViewModel.GoTrip(
            tripNumber: trip.tripNumber,
            lineCode: lineCode,
            lineName: lineName,
            departDate: departDate,
            arrivalDate: arriveDate,
            duration: FlightyTheme.durationLabel(minutes: travelMinutes),
            platform: trip.resolvedPlatform,
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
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
            stopCode: "—",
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
        name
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
