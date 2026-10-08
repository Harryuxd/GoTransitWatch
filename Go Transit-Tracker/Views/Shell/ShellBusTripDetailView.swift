//
//  ShellBusTripDetailView.swift
//  Go Transit-Tracker
//
//  Modern transit-journey trip details sheet for bus & mixed (bus + train) itineraries:
//  • Blended Flighty-style header with duration, arrival time, fare, route badges chain, and glass close
//  • Maps-style interactive journey spine with colored route tracks, GO roundels, and transfer connectors
//  • Collapsible per-leg intermediate stops ("Ride N stops (X min)")
//  • Boarding / alighting times and destination markers
//  • Adult dual fare cards (E-Ticket / PRESTO) & ticketing link
//  • Floating quick actions (Share, Save / Track)
//

import SwiftUI
import CoreLocation

struct ShellBusTripDetailView: View {
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @State private var expandedLegIDs: Set<String> = []
    @State private var isRefreshing = false
    @State private var routeFareDual: RouteFareDual?
    @State private var selectedStopForInfo: GOStation?
    @State private var tripContextRefresh = UUID()

    private var transitGreen: Color {
        Color("TransitGreen")
    }

    private var legs: [GoViewModel.JourneyLeg] {
        if let journeyLegs = trip.journeyLegs, !journeyLegs.isEmpty {
            return journeyLegs
        }
        let stableID = TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to)
        if let stored = BusJourneyLegStore.shared.legs(forID: stableID), !stored.isEmpty {
            return stored
        }

        // Fallback: construct single direct leg from timeline stops or endpoints
        let timeline = trip.timelineStops ?? []
        let intermediate: [GoViewModel.JourneyLeg.LegStop] = timeline.count > 2
            ? Array(timeline.dropFirst().dropLast()).map {
                GoViewModel.JourneyLeg.LegStop(
                    code: $0.code,
                    name: $0.name,
                    time: $0.time,
                    isMajor: $0.isMajor
                )
            }
            : []

        return [
            GoViewModel.JourneyLeg(
                mode: trip.mode,
                lineCode: trip.lineCode ?? "GO",
                lineName: trip.lineName ?? trip.lineCode ?? "GO Bus",
                tripNumber: trip.tripNumber,
                boardStopCode: from.stopCode,
                boardStopName: from.displayName,
                alightStopCode: to.stopCode,
                alightStopName: to.displayName,
                departDate: trip.departDate,
                arriveDate: trip.arrivalDate,
                intermediateStops: intermediate
            )
        ]
    }

    private var tripDurationText: String {
        if !trip.duration.isEmpty {
            return trip.duration
        }
        let totalMinutes = max(1, Int(trip.arrivalDate.timeIntervalSince(trip.departDate) / 60))
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 && mins > 0 {
            return "\(hours) h \(mins) min"
        } else if hours > 0 {
            return "\(hours) h"
        } else {
            return "\(mins) min"
        }
    }

    private var fareSubtitleText: String? {
        if let presto = routeFareDual?.prestoAdult {
            return String(format: "PRESTO $%.2f", presto)
        } else if let eTicket = routeFareDual?.eTicketAdult {
            return String(format: "CA$%.2f", eTicket)
        }
        return nil
    }

    var body: some View {
        ZStack(alignment: .top) {
            ShellTheme.sheetBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                pinnedHeader

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        TripContextAlertsSection(
                            trip: trip,
                            from: from,
                            to: to,
                            refreshTrigger: tripContextRefresh,
                            loadWhenReady: true,
                            appearance: .shellLight,
                            layout: .banner,
                            requestExpandBanner: false
                        )
                        .frame(maxWidth: .infinity)

                        VStack(alignment: .leading, spacing: 18) {
                            journeyCard

                            if let fare = routeFareDual, fare.hasAny {
                                fareCard(fare)
                            }

                            quickActionsRow
                        }
                        .padding(.horizontal, ShellTheme.horizontalPadding)
                        .padding(.top, 18)
                    }
                    .padding(.bottom, 48)
                }
            }
        }
        .task {
            await loadFares()
        }
        .shellSheet(item: $selectedStopForInfo) { station in
            let point = MapStationPoint(
                id: station.stopCode,
                stopCode: station.stopCode,
                title: station.displayName,
                coordinate: CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude),
                servedLines: station.lines
            )
            StationDetailSheet(station: point)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Pinned Header (Blended with Train Details Header)

    private var pinnedHeader: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    // 1. Duration + Mode Icon
                    HStack(spacing: 8) {
                        Image(systemName: trip.isMixedMode ? "tram.fill" : (trip.mode == .train ? "tram.fill" : "bus.fill"))
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(ShellTheme.primaryText)

                        Text(tripDurationText)
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(ShellTheme.primaryText)
                    }

                    // 2. Arrival Time + Fare
                    HStack(spacing: 6) {
                        Text("Arrive \(formatTransitTime(trip.arrivalDate))")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(ShellTheme.secondaryText)

                        if let fareText = fareSubtitleText {
                            Text("·")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(ShellTheme.tertiaryText)
                            Text(fareText)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(ShellTheme.secondaryText)
                        }
                    }

                    // 3. Route Badges Chain (e.g. [15] > [41])
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(legs.enumerated()), id: \.element.id) { index, leg in
                                if index > 0 {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(ShellTheme.tertiaryText)
                                }

                                HStack(spacing: 5) {
                                    Image(systemName: leg.mode == .train ? "tram.fill" : "bus.fill")
                                        .font(.system(size: 10, weight: .bold))
                                    Text(leg.lineCode ?? "GO")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(legColor(for: leg), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                        }
                    }
                    .padding(.top, 2)

                    ShellPlatformChip(
                        platformText: ProFeatureGate.platformChipRawText(
                            platform: trip.platform, likelyPlatform: trip.likelyPlatform,
                            hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager),
                            route: .init(fromStop: from.stopCode, toStop: to.stopCode,
                                         lineCode: trip.lineCode, destination: to.stopCode)
                        ),
                        isBus: (trip.journeyLegs?.first?.mode ?? trip.mode) == .bus, listRow: true
                    )

                    // 4. Route Title
                    Text("\(from.routeHeadlineName) to \(to.routeHeadlineName)")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ShellTheme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    ShellHaptics.lightImpact()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .frame(width: 44, height: 44)
                        .shellDetailGlassCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close trip details")
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.top, ShellTheme.sheetHeaderTopPadding)
            .padding(.bottom, 14)
        }
        .background {
            ShellSheetChromeFadeBackground()
                .ignoresSafeArea(edges: .top)
        }
    }

    // MARK: - Journey Card (Maps Transit Spine)

    private var journeyCard: some View {
        ShellCard(padding: 20) {
            VStack(alignment: .leading, spacing: 0) {
                // Each leg's own boarding/alighting rows already show the trip's true
                // origin (first leg's board) and destination (last leg's alight) — no
                // separate summary rows, so the first/last stop isn't shown twice.
                ForEach(Array(legs.enumerated()), id: \.element.id) { index, leg in
                    legSection(leg: leg, isLastLeg: index == legs.count - 1)

                    if index < legs.count - 1 {
                        transferSection(after: leg, before: legs[index + 1])
                    }
                }
            }
        }
    }

    // MARK: - Leg Section

    @ViewBuilder
    private func legSection(leg: GoViewModel.JourneyLeg, isLastLeg: Bool) -> some View {
        let isExpanded = expandedLegIDs.contains(leg.id)
        let color = legColor(for: leg)

        VStack(alignment: .leading, spacing: 0) {
            // 1. Boarding Row
            HStack(alignment: .top, spacing: 14) {
                // Spine icon
                ZStack {
                    Circle()
                        .fill(color)
                        .frame(width: 24, height: 24)

                    Image(systemName: leg.mode == .train ? "tram.fill" : "bus.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 24)

                VStack(alignment: .leading, spacing: 6) {
                    // Station Name
                    Text(leg.boardStopName ?? leg.boardStopCode ?? "Boarding Station")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(ShellTheme.primaryText)

                    // Route Pill (e.g. [15] Aldershot GO)
                    HStack(spacing: 8) {
                        Text(leg.lineCode ?? "GO")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))

                        Text(routeDestinationName(for: leg))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(ShellTheme.primaryText)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                    }

                    // Status & Accessibility
                    HStack(spacing: 6) {
                        Text("Scheduled")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(ShellTheme.onTime)

                        if trip.isAccessible {
                            Text("·")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(ShellTheme.tertiaryText)

                            Image(systemName: "figure.roll")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ShellTheme.secondaryText)
                                .accessibilityLabel("Accessible")
                        }
                    }
                }

                Spacer(minLength: 8)

                // Departure Time
                if let depart = leg.departDate {
                    Text(formatTransitTime(depart))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(ShellTheme.primaryText)
                        .monospacedDigit()
                }
            }

            // 2. Intermediate Stops Spine & Expand Button
            HStack(alignment: .top, spacing: 14) {
                // Colored Vertical Spine Bar
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(color)
                        .frame(width: 4)
                        .frame(minHeight: isExpanded ? 40 : 28)
                }
                .frame(width: 24, alignment: .center)

                VStack(alignment: .leading, spacing: 8) {
                    if !leg.intermediateStops.isEmpty {
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                                toggleLeg(leg.id)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 11, weight: .bold))

                                let count = leg.passengerStopCount
                                let duration = legDurationString(for: leg)
                                Text("Ride \(count) stop\(count == 1 ? "" : "s") (\(duration))")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(ShellTheme.primaryText)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)

                        if isExpanded {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(leg.intermediateStops) { stop in
                                    HStack(spacing: 12) {
                                        Circle()
                                            .fill(color.opacity(0.8))
                                            .frame(width: 6, height: 6)

                                        Text(stop.name)
                                            .font(.system(size: 13, weight: .medium, design: .rounded))
                                            .foregroundStyle(ShellTheme.secondaryText)
                                            .lineLimit(1)

                                        Spacer(minLength: 6)

                                        if let time = stop.time {
                                            Text(formatTransitTime(time))
                                                .font(.system(size: 12, weight: .regular, design: .rounded))
                                                .foregroundStyle(ShellTheme.tertiaryText)
                                                .monospacedDigit()
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    } else {
                        Text("Ride \(PassengerStopCount.label(leg.passengerStopCount)) (\(legDurationString(for: leg)))")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(ShellTheme.primaryText)
                            .padding(.vertical, 6)
                    }
                }
            }

            // 3. Alighting Row — final leg uses a destination pin instead of the plain
            // transfer-stop circle, so the trip's true endpoint still reads distinctly
            // without a separate (duplicate) destination row.
            HStack(alignment: .top, spacing: 14) {
                if isLastLeg {
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.red)
                        .frame(width: 24, alignment: .center)
                } else {
                    Circle()
                        .strokeBorder(color, lineWidth: 3.5)
                        .background(Circle().fill(ShellTheme.cardBackground))
                        .frame(width: 16, height: 16)
                        .frame(width: 24, alignment: .center)
                }

                Text(leg.alightStopName ?? leg.alightStopCode ?? "Transfer Stop")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 8)

                if let arrive = leg.arriveDate {
                    Text(formatTransitTime(arrive))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(ShellTheme.primaryText)
                        .monospacedDigit()
                }
            }
        }
    }

    // MARK: - Transfer Section

    @ViewBuilder
    private func transferSection(after leg: GoViewModel.JourneyLeg, before nextLeg: GoViewModel.JourneyLeg) -> some View {
        HStack(alignment: .center, spacing: 14) {
            // Dotted vertical line
            VStack(spacing: 4) {
                ForEach(0..<3) { _ in
                    Circle()
                        .fill(ShellTheme.tertiaryText)
                        .frame(width: 3, height: 3)
                }
            }
            .frame(width: 24, alignment: .center)
            .padding(.vertical, 8)

            HStack(spacing: 8) {
                Image(systemName: "figure.walk")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ShellTheme.secondaryText)

                Text("Transfer")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(ShellTheme.primaryText)

                if let arr = leg.arriveDate, let dep = nextLeg.departDate {
                    let waitMin = max(0, Int(dep.timeIntervalSince(arr) / 60))
                    if waitMin > 0 {
                        Text("· \(waitMin) min wait")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(ShellTheme.secondaryText)
                    }
                }
            }

            Spacer()
        }
    }

    // MARK: - Fare Card

    private func fareCard(_ fare: RouteFareDual) -> some View {
        ShellCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "creditcard.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(transitGreen)

                    Text("FARE ESTIMATE")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .tracking(ShellTheme.sectionLabelTracking)
                        .foregroundStyle(ShellTheme.secondaryText)

                    Spacer()

                    Link(destination: goTransitTicketsURL) {
                        HStack(spacing: 4) {
                            Text("Buy tickets")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(ShellTheme.accent)
                    }
                }

                HStack(spacing: 20) {
                    if let presto = fare.prestoAdult {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("PRESTO / Card")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(ShellTheme.secondaryText)
                            Text(String(format: "$%.2f", presto))
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(ShellTheme.onTime)
                        }
                    }

                    if let eTicket = fare.eTicketAdult {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("E-Ticket / Paper")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(ShellTheme.secondaryText)
                            Text(String(format: "$%.2f", eTicket))
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(ShellTheme.primaryText)
                        }
                    }

                    Spacer()
                }
            }
        }
    }

    // MARK: - Quick Actions

    private var quickActionsRow: some View {
        HStack(spacing: 12) {
            TripShareButton(
                trip: trip,
                from: from,
                to: to,
                depart: trip.departDate,
                arrive: trip.arrivalDate
            ) {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Share Trip")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(ShellTheme.primaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(ShellTheme.cardBorder, lineWidth: 1)
                }
            }
        }
    }

    // MARK: - Helpers

    private func legColor(for leg: GoViewModel.JourneyLeg) -> Color {
        if leg.mode == .train {
            return GOLine.find(code: leg.lineCode)?.displayColor ?? Color("TransitGreen")
        }
        return GOBusRouteColor.fill(for: leg.lineCode ?? "")
    }

    private func routeDestinationName(for leg: GoViewModel.JourneyLeg) -> String {
        if let alight = leg.alightStopName, !alight.isEmpty {
            return alight
        }
        if let lineName = leg.lineName, !lineName.isEmpty {
            return lineName
        }
        return leg.lineCode ?? "GO"
    }

    private func legDurationString(for leg: GoViewModel.JourneyLeg) -> String {
        guard let dep = leg.departDate, let arr = leg.arriveDate else { return "direct" }
        let totalMinutes = max(1, Int(arr.timeIntervalSince(dep) / 60))
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 && mins > 0 {
            return "\(hours) h \(mins) min"
        } else if hours > 0 {
            return "\(hours) h"
        } else {
            return "\(mins) min"
        }
    }

    private func formatTransitTime(_ date: Date) -> String {
        date.formattedTransitTime(using: settings.timeFormat)
    }

    private func toggleLeg(_ legID: String) {
        ShellHaptics.selection()
        if expandedLegIDs.contains(legID) {
            expandedLegIDs.remove(legID)
        } else {
            expandedLegIDs.insert(legID)
        }
    }

    private func loadFares() async {
        let fromCode = from.stopCode
        let toCode = to.stopCode
        guard let response = try? await GOTransitService.shared.getFares(from: fromCode, to: toCode) else {
            return
        }
        await MainActor.run {
            self.routeFareDual = response.adultDualFare
        }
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
        return components.url ?? URL(string: "https://www.gotransit.com")!
    }
}
