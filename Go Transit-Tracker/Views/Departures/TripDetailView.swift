//
//  TripDetailView.swift
//  Go Transit-Tracker
//
//  Flighty-style trip screen: station codes, countdown, delay under ETA,
//  duration/stops/platform stats, route fare (top-right), live train length,
//  trip-path mini map, stop spine, pull-to-refresh, and a “Remind me to leave”
//  menu on the CTA.
//
//  Map note: the route preview uses a flat Map style and only mounts after the
//  card has a non-zero size. That avoids CAMetalLayer 0×0 drawable warnings and
//  MapKit “cannot add handler to 0 from 0” noise when the Map first appears
//  inside a ScrollView before layout settles.
//

import SwiftUI
import MapKit
import Combine

struct TripDetailView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @StateObject private var viewModel: TripDetailViewModel
    @State private var now = Date()
    @State private var reminderToast: ReminderToast?
    @State private var mapPosition: MapCameraPosition = .automatic
    /// Gates Map creation until the ROUTE card has laid out with a real size.
    @State private var isTripMapMounted = false

    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation

    init(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        self.trip = trip
        self.from = from
        self.to = to
        _viewModel = StateObject(
            wrappedValue: TripDetailViewModel(
                tripNumber: trip.tripNumber,
                fromStopCode: from.stopCode,
                toStopCode: to.stopCode,
                serviceDate: trip.departDate
            )
        )
    }

    var lineColor: Color {
        Color(hex: GOLine.find(code: trip.lineCode)?.color ?? "#00853F")
    }

    var stopTimeline: [(
        code: String,
        name: String,
        time: String,
        scheduledTime: String?,
        actualTime: String?,
        date: Date,
        passed: Bool
    )] {
        let source = viewModel.stops.isEmpty ? (trip.timelineStops ?? []) : viewModel.stops
        return source.map { stop in
            let dual = stop.showsScheduledAndActual
            return (
                code: stop.code,
                name: stop.name,
                time: stop.time.formattedTransitTime(using: settings.timeFormat),
                scheduledTime: dual
                    ? stop.scheduledTime?.formattedTransitTime(using: settings.timeFormat)
                    : nil,
                actualTime: dual
                    ? stop.actualTime?.formattedTransitTime(using: settings.timeFormat)
                    : nil,
                date: stop.time,
                passed: stop.isPassed || stop.time <= now
            )
        }
    }

    private var lastPassedStopIndex: Int? {
        stopTimeline.lastIndex(where: { $0.passed })
    }

    private var approachingStopIndex: Int? {
        guard let lastPassedStopIndex else { return stopTimeline.isEmpty ? nil : 0 }
        let nextIndex = lastPassedStopIndex + 1
        return nextIndex < stopTimeline.count ? nextIndex : nil
    }

    /// Stops that resolve to a known station coordinate, kept in trip order for the polyline.
    private var mapStops: [(name: String, coordinate: CLLocationCoordinate2D)] {
        stopTimeline.compactMap { stop in
            guard let station = GOStation.station(forStopCode: stop.code) else { return nil }
            return (
                name: stop.name,
                coordinate: CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude)
            )
        }
    }

    private var mapCoordinates: [CLLocationCoordinate2D] {
        mapStops.map(\.coordinate)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 16) {
                    HStack(alignment: .top) {
                        Text(FlightyTheme.lineChipTitle(trip.lineName ?? GOLine.find(code: trip.lineCode)?.name ?? trip.lineCode))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.paper, in: Capsule())
                        Spacer()
                        tripFareBadge
                    }

                    TripRouteHeader(
                        fromCode: from.stopCode,
                        toCode: to.stopCode,
                        lineColor: lineColor,
                        isHero: true
                    )

                    VStack(spacing: 8) {
                        Text(FlightyTheme.countdownPhrase(until: trip.departDate, now: now))
                            .font(.system(size: 42, weight: .light))
                            .foregroundStyle(Color.lime)
                            .contentTransition(.numericText())

                        if trip.status == .delayed {
                            Text(FlightyTheme.delayLabel(detail: trip.statusDetail))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.ink)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.orange, in: Capsule())
                        }
                    }

                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(trip.departDate.formattedTransitTime(using: settings.timeFormat))
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Color.paper.opacity(0.7))
                            Text("Departs at")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.paper.opacity(0.4))
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(trip.arrivalDate.formattedTransitTime(using: settings.timeFormat))
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Color.paper.opacity(0.7))
                            Text("Arrives at")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.paper.opacity(0.4))
                        }
                    }
                }
                .padding(20)
                .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                HStack(spacing: 12) {
                    detailStat(title: "DURATION", value: trip.duration)
                    detailStat(
                        title: "STOPS",
                        value: stopTimeline.isEmpty ? "—" : "\(stopTimeline.count)"
                    )
                    detailStat(title: "PLATFORM", value: trip.platform ?? trip.likelyPlatform ?? "—")
                }

                if let coachAssetName = viewModel.coachAssetName,
                   let coachCount = viewModel.coachCount {
                    coachConsistCard(assetName: coachAssetName, count: coachCount)
                }

                if canCreateReminder {
                    HStack(alignment: .top, spacing: 12) {
                        Menu {
                            Button("5 minutes before") {
                                Task { await scheduleReminder(.fiveMinutes) }
                            }
                            Button("15 minutes before") {
                                Task { await scheduleReminder(.fifteenMinutes) }
                            }
                            Button("30 minutes before") {
                                Task { await scheduleReminder(.thirtyMinutes) }
                            }
                        } label: {
                            Text("Remind me to leave")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Color.ink)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(Color.lime, in: Capsule())
                        }

                        TrackTrainButton(payload: reminderPayload, size: 52)
                    }
                } else {
                    // After departure, Remind me is gone — promote Track to the same capsule CTA.
                    TrackTrainButton(payload: reminderPayload, style: .capsule)
                }

                if mapCoordinates.count > 1 {
                    tripPathMapCard
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text("STOPS")
                        .font(FlightyTheme.trackedLabelFont)
                        .tracking(1.4)
                        .foregroundStyle(Color.paper.opacity(0.45))
                        .padding(.bottom, 12)

                    if viewModel.isLoading && stopTimeline.isEmpty {
                        ProgressView()
                            .tint(Color.lime)
                    } else if let error = viewModel.error, stopTimeline.isEmpty {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.paper.opacity(0.55))
                    } else if stopTimeline.isEmpty {
                        Text("Pull down to refresh stop times.")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.paper.opacity(0.55))
                    } else {
                        ForEach(Array(stopTimeline.enumerated()), id: \.offset) { idx, stop in
                            StopTimelineRow(
                                name: stop.name,
                                time: stop.time,
                                scheduledTime: stop.scheduledTime,
                                actualTime: stop.actualTime,
                                passed: stop.passed,
                                isApproaching: idx == approachingStopIndex && !stop.passed,
                                topSegmentActive: idx > 0 && isSegmentActive(leadingIndex: idx - 1),
                                bottomSegmentActive: idx < stopTimeline.count - 1 && isSegmentActive(leadingIndex: idx),
                                lineColor: lineColor,
                                isFirst: idx == 0,
                                isLast: idx == stopTimeline.count - 1
                            )
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Color.ink.ignoresSafeArea())
        .navigationTitle("Trip \(trip.tripNumber ?? "")")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.ink, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .refreshable {
            await viewModel.refreshAll()
            updateMapCamera()
        }
        .task {
            await viewModel.refreshAll()
            updateMapCamera()
        }
        .onChange(of: viewModel.stops.count) { _, _ in
            updateMapCamera()
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
        .overlay(alignment: .bottom) {
            if let reminderToast {
                ReminderToastView(toast: reminderToast)
                    .padding(.bottom, 20)
            }
        }
    }

    private var tripPathMapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ROUTE")
                .font(FlightyTheme.trackedLabelFont)
                .tracking(1.2)
                .foregroundStyle(Color.paper.opacity(0.45))

            // GeometryReader so we never create a Metal-backed Map at 0×0
            // (ScrollView inserts children before their frame is known).
            GeometryReader { geo in
                let canMountMap = geo.size.width > 1 && geo.size.height > 1 && isTripMapMounted
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.ink.opacity(0.55))

                    if canMountMap {
                        Map(position: $mapPosition, interactionModes: [.pan, .zoom]) {
                            MapPolyline(coordinates: mapCoordinates)
                                .stroke(lineColor, lineWidth: 4)

                            ForEach(Array(mapStops.enumerated()), id: \.offset) { index, stop in
                                Annotation(stop.name, coordinate: stop.coordinate) {
                                    Circle()
                                        .fill(index == 0 || index == mapStops.count - 1 ? lineColor : Color.paper)
                                        .frame(width: index == 0 || index == mapStops.count - 1 ? 12 : 8)
                                        .overlay(Circle().stroke(lineColor, lineWidth: 2))
                                }
                            }
                        }
                        // Flat elevation: a 180pt route preview does not need 3D terrain,
                        // and realistic mode triggers heavy MapKit pack / Metal HUD spam.
                        .mapStyle(
                            .standard(
                                elevation: .flat,
                                emphasis: .muted,
                                pointsOfInterest: .excludingAll,
                                showsTraffic: false
                            )
                        )
                    }
                }
            }
            .frame(height: 180)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onAppear {
                // Camera first, then mount Map on the next turn so layout is settled.
                updateMapCamera()
                Task { @MainActor in
                    await Task.yield()
                    isTripMapMounted = true
                }
            }
        }
        .padding(16)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// Wide coach silhouette from Assets (`6_coaches` / `10_coaches` / `12_coaches`).
    private func coachConsistCard(assetName: String, count: Int) -> some View {
        let displayCount = TrainConsistArt.displayCount(for: count)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("TRAIN LENGTH")
                    .font(FlightyTheme.trackedLabelFont)
                    .tracking(1.2)
                    .foregroundStyle(Color.paper.opacity(0.45))
                Spacer()
                Text("\(displayCount) coaches")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.paper.opacity(0.7))
            }

            Image(assetName)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
        .padding(16)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(displayCount) coach train")
    }

    /// Top-right fare amount from Metrolinx `/Fares/{from}/{to}`, plus a text link
    /// into GO’s ticket site with from/to prefilled.
    @ViewBuilder
    private var tripFareBadge: some View {
        if let fare = viewModel.routeFare, let amount = fare.formattedAmount {
            VStack(alignment: .trailing, spacing: 4) {
                Text(amount)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.paper)
                    .monospacedDigit()
                    .accessibilityLabel("Fare \(amount)")

                // Hand off to Metrolinx — this app does not sell tickets.
                Link(destination: goTransitTicketsURL) {
                    HStack(spacing: 4) {
                        Text("Buy tickets")
                            .font(.system(size: 11, weight: .semibold))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(Color.lime.opacity(0.9))
                }
                .accessibilityLabel("Buy tickets on GO Transit website")
            }
        }
    }

    /// GO e-ticket portal with origin/destination schedule codes (e.g. BR → UN).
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

    private var canCreateReminder: Bool {
        trip.status != .departed && trip.status != .cancelled && trip.departDate > Date()
    }

    private func detailStat(title: String, value: String) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .default))
                .foregroundStyle(Color.paper)
            Text(title)
                .font(FlightyTheme.trackedLabelFont)
                .tracking(1.1)
                .foregroundStyle(Color.paper.opacity(0.45))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func isSegmentActive(leadingIndex: Int) -> Bool {
        guard let lastPassedStopIndex else { return false }
        return leadingIndex <= lastPassedStopIndex
    }

    private func updateMapCamera() {
        let coordinates = mapCoordinates
        guard let first = coordinates.first else { return }
        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude
        for coordinate in coordinates {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
        }
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        mapPosition = .region(
            MKCoordinateRegion(
                center: center,
                span: MKCoordinateSpan(
                    latitudeDelta: max(0.04, (maxLat - minLat) * 1.4),
                    longitudeDelta: max(0.04, (maxLon - minLon) * 1.4)
                )
            )
        )
    }

    private var reminderPayload: TripReminderPayload {
        let codes = stopTimeline.map(\.code).filter { !$0.isEmpty }
        return TripReminderPayload(
            id: trip.id,
            routeLabel: "\(from.displayName) → \(to.displayName)",
            fromCode: from.stopCode,
            toCode: to.stopCode,
            fromName: from.displayName,
            toName: to.displayName,
            departureDate: trip.departDate,
            arrivalDate: trip.arrivalDate,
            lineName: trip.lineName ?? GOLine.find(code: trip.lineCode)?.name ?? "GO",
            lineCode: trip.lineCode,
            tripNumber: trip.tripNumber,
            platformText: trip.platform.map { "Platform \($0)" },
            statusLabel: trip.status.label,
            statusDetail: trip.statusDetail,
            mode: "train",
            stopCodes: codes.count >= 2 ? codes : [from.stopCode, to.stopCode]
        )
    }

    @MainActor
    private func scheduleReminder(_ leadTime: ReminderLeadTime) async {
        do {
            let message = try await ReminderManager.shared.scheduleReminder(for: reminderPayload, leadTime: leadTime)
            reminderToast = ReminderToast(message: message, style: .success)
        } catch {
            if let reminderError = error as? ReminderError, reminderError == .premiumRequired {
                entitlementManager.presentPaywall(source: .reminders)
            }
            reminderToast = ReminderToast(message: error.localizedDescription, style: .error)
        }
    }
}

// MARK: - Stop timeline row (shared with trip cards)

struct StopTimelineRow: View {
    let name: String
    let time: String
    var scheduledTime: String? = nil
    var actualTime: String? = nil
    let passed: Bool
    let isApproaching: Bool
    let topSegmentActive: Bool
    let bottomSegmentActive: Bool
    let lineColor: Color
    let isFirst: Bool
    let isLast: Bool
    @State private var isPulsing = false

    private var isEndpoint: Bool { isFirst || isLast }
    private var showsDualTimes: Bool {
        guard let scheduledTime, let actualTime else { return false }
        return scheduledTime != actualTime
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? Color.clear : Color.paper.opacity(topSegmentActive ? 1 : 0.25))
                    .frame(width: 2, height: 16)

                // Stop dots and spine stay white for contrast on the ink canvas.
                Circle()
                    .fill(passed || isFirst ? Color.paper : Color.clear)
                    .frame(width: isEndpoint ? 14 : 10, height: isEndpoint ? 14 : 10)
                    .overlay(Circle().stroke(Color.paper, lineWidth: 2))
                    .scaleEffect(isApproaching ? (isPulsing ? 1.18 : 1) : 1)

                Rectangle()
                    .fill(isLast ? Color.clear : Color.paper.opacity(bottomSegmentActive ? 1 : 0.25))
                    .frame(width: 2)
                    .frame(minHeight: 24)
            }
            .frame(width: 44)

            HStack(alignment: .top) {
                // White names for readability; approaching keeps a soft emphasis without line-color body text.
                Text(name)
                    .font(.system(size: isEndpoint ? 15 : 14, weight: isEndpoint ? .semibold : .regular))
                    .foregroundStyle(Color.paper.opacity(isApproaching ? 1 : (passed ? 0.85 : 0.55)))
                Spacer(minLength: 8)
                if showsDualTimes, let scheduledTime, let actualTime {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(scheduledTime)
                            .font(.system(size: 12, weight: .medium, design: .default))
                            .foregroundStyle(Color.paper.opacity(0.4))
                            .strikethrough(true, color: Color.paper.opacity(0.35))
                        Text(actualTime)
                            .font(.system(size: 13, weight: .semibold, design: .default))
                            .foregroundStyle(Color.orange)
                    }
                } else {
                    Text(time)
                        .font(.system(size: 13, weight: .medium, design: .default))
                        .foregroundStyle(Color.paper.opacity(passed ? 0.85 : 0.55))
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 8)
            .padding(.trailing, 16)
        }
        .onAppear {
            guard isApproaching else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }
}
