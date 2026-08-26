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
                    tabPicker
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 12)

                Divider().overlay(Color.paper.opacity(0.08))

                ScrollView {
                    tabContent
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 32)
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
        .preferredColorScheme(.dark)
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
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(station.stopCode)
                    .font(FlightyTheme.stationCodeFont(hero: true))
                    .foregroundStyle(Color.paper)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                Spacer(minLength: 8)

                // Carrier mark for the GO network this station belongs to.
                GOTransitLogoImage(height: 22)

                if let distanceText {
                    Text(distanceText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.lime)
                }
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

    /// Riot Mobile–style section tabs: left-aligned labels, bold paper when
    /// selected, thick lime underline under the active title only.
    /// Reference: https://mobbin.com/screens/9c23aaa2-2ffc-4f58-8a90-a41459d65bf6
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
                        // Underline width follows the title (Riot: accent bar under text, not full track).
                        VStack(alignment: .leading, spacing: 8) {
                            Text(tab.title)
                                .font(.system(size: 15, weight: isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? Color.paper : Color.paper.opacity(0.45))

                            Group {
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
            .padding(.trailing, 8)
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
            alertsTab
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

                if let connections = page?.connectingTransit, !connections.isEmpty {
                    detailCard(title: "TRANSIT CONNECTIONS") {
                        ForEach(connections, id: \.self) { name in
                            HStack(spacing: 10) {
                                if let carrier = BrandLogoAsset.carrier(matching: name) {
                                    CarrierLogoView(carrier: carrier, height: 14)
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
                        HStack {
                            Text("Open on gotransit.com")
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(Color.lime, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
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
                if viewModel.isLoading && viewModel.lines.isEmpty {
                    ProgressView()
                        .tint(Color.lime)
                        .scaleEffect(0.7)
                } else if !viewModel.isShowingCachedData, !viewModel.lines.isEmpty {
                    Circle()
                        .fill(Color.lime)
                        .frame(width: 6, height: 6)
                }
                Spacer(minLength: 0)
            }

            if viewModel.isLoading && viewModel.lines.isEmpty {
                tabShimmer
            } else if let error = viewModel.errorMessage, viewModel.lines.isEmpty {
                emptyState(
                    icon: "exclamationmark.triangle",
                    title: "Couldn't load departures",
                    message: error
                )
            } else if viewModel.lines.isEmpty {
                emptyState(
                    icon: "clock.badge.questionmark",
                    title: "No upcoming service",
                    message: "Nothing scheduled from this stop right now."
                )
            } else {
                ForEach(viewModel.lines) { group in
                    StationLineDepartureGroup(group: group)
                }
            }
        }
    }

    // MARK: - Alerts tab

    @ViewBuilder
    private var alertsTab: some View {
        if viewModel.isLoading && viewModel.alerts.isEmpty {
            tabShimmer
        } else if viewModel.alerts.isEmpty {
            emptyState(
                icon: "bell.slash",
                title: "No alerts for this station",
                message: "Service looks clear on the lines that serve this stop."
            )
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(viewModel.alerts) { alert in
                    ServiceAlertRow(alert: alert, style: .compact, showsDivider: true)
                }
            }
            .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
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

// MARK: - Departure group

private struct StationLineDepartureGroup: View {
    let group: StationDetailViewModel.LineGroup

    private var lineColor: Color {
        Color(hex: GOLine.find(code: group.lineCode)?.color ?? "#00853F")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(group.lineCode)
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(Color.paper)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(lineColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                Text(group.lineName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.paper.opacity(0.75))
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Rectangle()
                .fill(Color.paper.opacity(0.06))
                .frame(height: 1)

            ForEach(Array(group.trips.enumerated()), id: \.element.id) { index, trip in
                StationDepartureRow(trip: trip, lineColor: lineColor)
                if index < group.trips.count - 1 {
                    Rectangle()
                        .fill(Color.paper.opacity(0.05))
                        .frame(height: 1)
                        .padding(.leading, 14)
                }
            }
        }
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct StationDepartureRow: View {
    let trip: StationDetailViewModel.DepartureRow
    let lineColor: Color

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(trip.timeLabel)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper)
                    .monospacedDigit()

                Text(trip.statusLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(statusColor)
            }
            .frame(width: 72, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                Text(trip.destination)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.paper.opacity(0.88))
                    .lineLimit(2)

                if let platform = trip.platformLabel {
                    Text(platform)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.paper.opacity(0.45))
                }
            }

            Spacer(minLength: 8)

            Text(trip.countdownLabel)
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Color.lime)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var statusColor: Color {
        switch trip.status {
        case .delayed: return Color.orange.opacity(0.9)
        case .cancelled: return Color.red.opacity(0.9)
        case .boarding: return Color.lime
        case .early: return Color.lime.opacity(0.85)
        default: return Color.paper.opacity(0.45)
        }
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

    struct DepartureRow: Identifiable, Hashable {
        let id: String
        let timeLabel: String
        let destination: String
        let platformLabel: String?
        let status: DepartureStatus
        let statusLabel: String
        let countdownLabel: String
        let departDate: Date?
    }

    struct LineGroup: Identifiable, Hashable {
        let id: String
        let lineCode: String
        let lineName: String
        let trips: [DepartureRow]
    }

    @Published var selectedTab: Tab = .departures
    @Published private(set) var lines: [LineGroup] = []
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

    init(stopCode: String, stationName: String, servedLines: [String]) {
        self.stopCode = stopCode
        self.stationName = stationName
        self.servedLines = servedLines
    }

    func load() async {
        paintFromCache()
        rebuildAmenityChips()
        isLoading = lines.isEmpty && stationPage == nil && amenityChips.isEmpty && alerts.isEmpty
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
        reconcileCacheBanner()
    }

    private func paintFromCache() {
        if let cached = TransitDataCache.loadNextService(stopCode: stopCode) {
            lines = Self.makeGroups(from: cached.nextService)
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

    /// Rebuild amenity chips whenever GTFS catalog or station page changes.
    private func rebuildAmenityChips() {
        amenityChips = GOStopAmenitiesCatalog.mergedAmenityChips(
            stopCode: stopCode,
            stationPage: stationPage
        )
    }

    private func reconcileCacheBanner() {
        // Banner stays if any primary feed is still only from cache after refresh attempts.
        // Cleared when live next-service or station page succeeded.
    }

    private func refreshNextService() async {
        do {
            let response = try await service.getNextService(stopCode: stopCode)
            let next = response.nextService
            lines = Self.makeGroups(from: next)
            errorMessage = nil
            TransitDataCache.saveNextService(
                .init(stopCode: stopCode, nextService: next, savedAt: Date())
            )
            isShowingCachedData = false
        } catch {
            if lines.isEmpty {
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
            // GTFS amenity chips still paint without the website page.
            rebuildAmenityChips()
        }
    }

    private func refreshAlerts() async {
        do {
            async let serviceAlerts = service.getServiceAlerts()
            async let infoAlerts = service.getInfoAlerts()
            let (serviceResponse, infoResponse) = try await (serviceAlerts, infoAlerts)
            let all = (serviceResponse.serviceAlerts ?? []) + (infoResponse.serviceAlerts ?? [])
            alerts = Self.filterAlerts(
                all,
                stopCode: stopCode,
                stationName: stationName,
                servedLines: servedLines
            )
            TransitDataCache.saveAlerts(
                .init(
                    serviceAlerts: serviceResponse.serviceAlerts ?? [],
                    infoAlerts: infoResponse.serviceAlerts ?? [],
                    savedAt: Date()
                )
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

    private static func makeGroups(from data: NextServiceData?) -> [LineGroup] {
        guard let lines = data?.lines, !lines.isEmpty else { return [] }
        let now = Date()

        return lines.compactMap { line -> LineGroup? in
            let code = (line.lineCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let displayCode = code.isEmpty ? "GO" : code
            let name = line.lineName
                ?? GOLine.find(code: displayCode)?.name
                ?? line.directionName
                ?? "GO Service"

            let trips = line.extractedTrips.prefix(6).enumerated().map { index, trip in
                makeRow(trip: trip, lineCode: displayCode, index: index, now: now)
            }
            guard !trips.isEmpty else { return nil }

            return LineGroup(
                id: "\(displayCode)|\(line.directionName ?? "")|\(line.tripNumber ?? "")",
                lineCode: displayCode,
                lineName: name,
                trips: Array(trips)
            )
        }
    }

    private static func makeRow(
        trip: TripService,
        lineCode: String,
        index: Int,
        now: Date
    ) -> DepartureRow {
        let departDate = dateFromTransitTime(
            trip.computedDepartureTime
                ?? trip.estimatedTime
                ?? trip.scheduledDepartureTime
                ?? trip.scheduledTime,
            reference: now
        )
        let status = DepartureStatus(fromString: trip.status)
        let platform = trip.resolvedPlatform.map { "Platform \($0)" }

        return DepartureRow(
            id: "\(lineCode)|\(trip.tripNumber ?? "-")|\(index)|\(trip.displayTime)",
            timeLabel: trip.displayTime,
            destination: compactDestination(trip.destinationName ?? trip.destinationCode ?? "Destination"),
            platformLabel: platform,
            status: status,
            statusLabel: status.label,
            countdownLabel: countdownPhrase(until: departDate, now: now, status: status),
            departDate: departDate
        )
    }

    private static func countdownPhrase(until date: Date?, now: Date, status: DepartureStatus) -> String {
        if status == .cancelled { return "—" }
        if status == .boarding { return "Board" }
        guard let date else { return "—" }
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return "Now" }
        let totalMinutes = max(1, Int(ceil(seconds / 60)))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 {
            return totalMinutes == 1 ? "1 min" : "\(totalMinutes) min"
        }
        if minutes == 0 {
            return hours == 1 ? "1 hr" : "\(hours) hr"
        }
        return "\(hours)h \(minutes)m"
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
        return calendar.date(from: parts)
    }
}
