//
//  TripDetailView.swift
//  Go Transit-Tracker
//
//  Flighty-style trip screen: station codes, countdown, live Early/Delayed
//  (ServiceataGlance DelaySeconds — same source as Live Activity), duration /
//  stops / platform stats, route fare, train length, route map, stop spine,
//  pull-to-refresh, and Remind me / Track train.
//
//  Departs / Arrives show timetable + live when Early/Delayed so a "12:34"
//  board card still reads as the same trip after glance shifts clocks to 12:20.
//  Stop spine always applies glance DelaySeconds (≥60s) over Schedule Computed —
//  otherwise intermediates can stay at a smaller shift and look “passed” while
//  the train is still near origin (trip 3017).
//
//  Map note: the route preview uses a flat Map style and only mounts after the
//  card has a non-zero size. That avoids CAMetalLayer 0×0 drawable warnings and
//  MapKit “cannot add handler to 0 from 0” noise when the Map first appears
//  inside a ScrollView before layout settles. When ServiceataGlance publishes
//  Latitude/Longitude for this trip, a live train annotation tracks along the route.
//

import SwiftUI
import MapKit
import Combine

struct TripDetailView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: TripDetailViewModel
    @State private var now = Date()
    @State private var reminderToast: ReminderToast?
    @State private var mapPosition: MapCameraPosition = .automatic
    /// Gates Map creation until the ROUTE card has laid out with a real size.
    @State private var isTripMapMounted = false
    @State private var tripContextRefresh = UUID()
    @State private var alternateTripSelection: TripDetailSelection?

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
        let glanceDelay = viewModel.liveDelaySeconds
        let gpsPassedThroughIndex = liveGPSPassedThroughIndex(in: source)

        return source.enumerated().map { index, stop in
            let scheduled = stop.scheduledTime ?? stop.time
            // Trip-level glance delay wins over stale Schedule Computed. Trip 3017 had
            // Union/BE at +28m while mid stops stayed ~+7m, so Bloor–Weston looked passed
            // while GPS was still ~0.7 km from Union.
            let live: Date = {
                if let glanceDelay, abs(glanceDelay) >= 60 {
                    return scheduled.addingTimeInterval(TimeInterval(glanceDelay))
                }
                if let actual = stop.actualTime { return actual }
                return stop.time
            }()
            let dual = abs(live.timeIntervalSince(scheduled)) >= 45
            let passedByClock = stop.isPassed || live <= now
            let passed: Bool = {
                if let gpsPassedThroughIndex {
                    return index <= gpsPassedThroughIndex
                }
                return passedByClock
            }()
            return (
                code: stop.code,
                name: stop.name,
                time: live.formattedTransitTime(using: settings.timeFormat),
                scheduledTime: dual
                    ? scheduled.formattedTransitTime(using: settings.timeFormat)
                    : nil,
                actualTime: dual
                    ? live.formattedTransitTime(using: settings.timeFormat)
                    : nil,
                date: live,
                passed: passed
            )
        }
    }

    /// Highest corridor index the live train has physically cleared (GPS).
    /// Nil when glance has no usable coordinates — fall back to clock-based passed.
    private func liveGPSPassedThroughIndex(
        in stops: [GoViewModel.TimelineStop]
    ) -> Int? {
        guard let coordinate = viewModel.liveTrainCoordinate else { return nil }
        let train = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)

        var nearestIndex: Int?
        var nearestDistance = CLLocationDistance.greatestFiniteMagnitude
        for (index, stop) in stops.enumerated() {
            guard let station = GOStation.station(forStopCode: stop.code) else { continue }
            let distance = station.distance(from: train)
            if distance < nearestDistance {
                nearestDistance = distance
                nearestIndex = index
            }
        }
        guard let nearestIndex else { return nil }
        // Within ~350 m of a platform — that stop is current, not cleared.
        if nearestDistance <= 350 {
            return nearestIndex - 1
        }
        // Between stops — treat the nearest stop as cleared once we've left its bubble.
        return nearestIndex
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

    private var isBoardingAtOrigin: Bool {
        viewModel.isBoardingAtOrigin(
            fromCode: from.stopCode,
            fallbackDepart: displayedDepartDate,
            now: now
        )
    }

    private var mapCoordinates: [CLLocationCoordinate2D] {
        mapStops.map(\.coordinate)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack(spacing: 12) {
                    GOTransitLogoImage(height: 20)
                    Text(trip.tripNumber.map { "Trip \($0)" } ?? FlightyTheme.lineChipTitle(trip.lineName))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.paper.opacity(0.72))
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 44, height: 44)
                            .background(Color.elevatedInk, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.paper)
                    .accessibilityLabel("Close trip details")
                }

                VStack(spacing: 16) {
                    HStack(alignment: .top) {
                        Text(FlightyTheme.lineChipTitle(trip.lineName ?? GOLine.find(code: trip.lineCode)?.name ?? trip.lineCode))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.paper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.elevatedInk, in: Capsule())
                            .overlay(Capsule().stroke(Color.paper.opacity(0.12), lineWidth: 1))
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
                        if isBoardingAtOrigin {
                            Text("Boarding")
                                .font(.system(size: 42, weight: .light))
                                .foregroundStyle(Color.lime)
                            Text(
                                OriginBoardingState.departsHeroSecondaryPhrase(
                                    until: displayedDepartDate,
                                    now: now
                                )
                            )
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.paper.opacity(0.7))
                        } else {
                            let phrase = FlightyTheme.countdownPhrase(until: displayedDepartDate, now: now)
                            Text(phrase)
                                .font(.system(size: 42, weight: .light))
                                // Departed is a settled state — dark green, not bright lime.
                                .foregroundStyle(
                                    phrase == "Departed"
                                        ? Color(hex: "#006847")
                                        : Color.lime
                                )
                                .contentTransition(.numericText())
                        }

                        // Live glance Early/Delayed — hidden when boarding is the hero story.
                        if !isBoardingAtOrigin, displayedStatus == .delayed {
                            Text(FlightyTheme.delayLabel(detail: displayedStatusDetail))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.orange, in: Capsule())
                        } else if !isBoardingAtOrigin, displayedStatus == .early {
                            Text(FlightyTheme.earlyLabel(detail: displayedStatusDetail))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.contrastTextOnLime)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.lime, in: Capsule())
                        }
                    }

                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            // When glance Early/Delayed shifts the clock, keep the board timetable
                            // visible above so "12:34" still matches the card the user opened.
                            if showsDualCorridorClocks {
                                Text(scheduledDepartDate.formattedTransitTime(using: settings.timeFormat))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Color.paper.opacity(0.4))
                                Text(displayedDepartDate.formattedTransitTime(using: settings.timeFormat))
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(corridorLiveTimeColor)
                            } else {
                                Text(displayedDepartDate.formattedTransitTime(using: settings.timeFormat))
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(Color.paper.opacity(0.7))
                            }
                            Text("Departs at")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.paper.opacity(0.4))
                            if isBoardingAtOrigin {
                                Text("Boarding")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.lime.opacity(0.9))
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            if showsDualCorridorClocks {
                                Text(scheduledArriveDate.formattedTransitTime(using: settings.timeFormat))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Color.paper.opacity(0.4))
                                Text(displayedArriveDate.formattedTransitTime(using: settings.timeFormat))
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(corridorLiveTimeColor)
                            } else {
                                Text(displayedArriveDate.formattedTransitTime(using: settings.timeFormat))
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(Color.paper.opacity(0.7))
                            }
                            Text("Arrives at")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.paper.opacity(0.4))
                        }
                    }
                }
                .padding(20)
                .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                HStack(spacing: 12) {
                    detailStat(title: "DURATION", value: displayedDuration)
                    detailStat(
                        title: "STOPS",
                        value: stopTimeline.isEmpty ? "—" : "\(stopTimeline.count)"
                    )
                    detailStat(
                        title: "PLATFORM",
                        value: ProFeatureGate.platformDetailValue(
                            platform: trip.platform,
                            likelyPlatform: trip.likelyPlatform,
                            hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager)
                        )
                    )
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
                                .foregroundStyle(Color.contrastTextOnLime)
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

                TripContextAlertsSection(
                    trip: trip,
                    from: from,
                    to: to,
                    refreshTrigger: tripContextRefresh,
                    appearance: .classicDark
                )

                ShellCorridorAlternatesSection(
                    from: from,
                    to: to,
                    currentTrip: trip,
                    refreshTrigger: tripContextRefresh,
                    onTripTap: { alternate in
                        alternateTripSelection = TripDetailSelection(
                            id: alternate.id,
                            trip: alternate,
                            from: from,
                            to: to
                        )
                    }
                )
            }
            .padding(20)
        }
        .background(Color.ink.ignoresSafeArea())
        .navigationTitle("Trip \(trip.tripNumber ?? "")")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.ink, for: .navigationBar)
        .navigationDestination(item: $alternateTripSelection) { selection in
            TripDetailView(trip: selection.trip, from: selection.from, to: selection.to)
        }
        .refreshable {
            await viewModel.refreshAll()
            updateMapCamera()
            tripContextRefresh = UUID()
        }
        .task {
            await viewModel.refreshAll()
            updateMapCamera()
        }
        .onChange(of: viewModel.stops.count) { _, _ in
            updateMapCamera()
        }
        .onChange(of: viewModel.liveTrainCoordinate?.latitude) { _, _ in
            updateMapCamera(includeLiveTrain: true)
        }
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { value in
            now = value
            Task { await viewModel.loadLiveTrainSnapshot() }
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
            HStack(alignment: .firstTextBaseline) {
                Text("ROUTE")
                    .font(FlightyTheme.trackedLabelFont)
                    .tracking(1.2)
                    .foregroundStyle(Color.paper.opacity(0.45))

                Spacer(minLength: 8)

                if viewModel.liveTrainCoordinate != nil {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.lime)
                            .frame(width: 6, height: 6)
                        Text(liveTrainMapCaption)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.lime)
                            .lineLimit(1)
                    }
                    .accessibilityLabel(liveTrainMapCaption)
                }
            }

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

                            if let trainCoordinate = viewModel.liveTrainCoordinate {
                                Annotation("Live train", coordinate: trainCoordinate) {
                                    TripDetailLiveTrainMarker(
                                        course: viewModel.liveTrainCourse,
                                        isInMotion: viewModel.liveIsInMotion
                                    )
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
                        .animation(.easeInOut(duration: 0.85), value: viewModel.liveTrainCoordinate?.latitude)
                        .animation(.easeInOut(duration: 0.85), value: viewModel.liveTrainCoordinate?.longitude)
                    }
                }
            }
            .frame(height: 180)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onAppear {
                // Camera first, then mount Map on the next turn so layout is settled.
                updateMapCamera(includeLiveTrain: true)
                Task { @MainActor in
                    await Task.yield()
                    isTripMapMounted = true
                }
            }
        }
        .padding(16)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// Caption beside ROUTE when glance GPS is present.
    private var liveTrainMapCaption: String {
        if viewModel.liveIsInMotion == true {
            return "Live · Moving"
        }
        if viewModel.liveIsInMotion == false {
            return "Live · Stopped"
        }
        return "Live position"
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
        // Use live clocks/status — board trip.departDate can still be timetable while Early.
        displayedStatus != .departed
            && displayedStatus != .cancelled
            && displayedDepartDate > Date()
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

    private func updateMapCamera(includeLiveTrain: Bool = false) {
        var coordinates = mapCoordinates
        if includeLiveTrain, let train = viewModel.liveTrainCoordinate {
            coordinates.append(train)
        }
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
        // Seed LA with timetable times — updater applies DelaySeconds / Computed.
        let scheduled = viewModel.scheduledCorridorDates(
            fallbackDepart: trip.departDate,
            fallbackArrive: trip.arrivalDate
        )
        return TripReminderPayload(
            id: trip.id,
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
                platform: trip.platform,
                likelyPlatform: trip.likelyPlatform,
                hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager)
            ),
            statusLabel: displayedStatus.label,
            statusDetail: displayedStatusDetail,
            mode: "train",
            stopCodes: codes.count >= 2 ? codes : [from.stopCode, to.stopCode]
        )
    }

    private var displayedCorridorDates: (depart: Date, arrive: Date) {
        viewModel.displayedCorridorDates(
            fallbackDepart: trip.departDate,
            fallbackArrive: trip.arrivalDate
        )
    }

    private var scheduledCorridorDates: (depart: Date, arrive: Date) {
        viewModel.scheduledCorridorDates(
            fallbackDepart: trip.departDate,
            fallbackArrive: trip.arrivalDate
        )
    }

    private var displayedDepartDate: Date { displayedCorridorDates.depart }
    private var displayedArriveDate: Date { displayedCorridorDates.arrive }
    private var scheduledDepartDate: Date { scheduledCorridorDates.depart }
    private var scheduledArriveDate: Date { scheduledCorridorDates.arrive }

    /// True when live clocks differ from the timetable the board card showed.
    private var showsDualCorridorClocks: Bool {
        abs(displayedDepartDate.timeIntervalSince(scheduledDepartDate)) >= 45
            || abs(displayedArriveDate.timeIntervalSince(scheduledArriveDate)) >= 45
    }

    private var corridorLiveTimeColor: Color {
        if isBoardingAtOrigin { return Color.paper.opacity(0.85) }
        switch displayedStatus {
        case .delayed: return Color.orange
        case .early: return Color.lime
        default: return Color.paper.opacity(0.85)
        }
    }

    private var displayedDuration: String {
        viewModel.displayedDurationLabel(
            fallbackDepart: trip.departDate,
            fallbackArrive: trip.arrivalDate,
            fallbackDuration: trip.duration
        )
    }

    /// Prefer ServiceataGlance Early/Delayed when present; boarding at origin overrides delay.
    private var displayedStatus: DepartureStatus {
        viewModel.resolvedLiveStatus(fromCode: from.stopCode, fallbackDepart: displayedDepartDate)
            ?? trip.status
    }

    private var displayedStatusDetail: String? {
        if isBoardingAtOrigin { return nil }
        return viewModel.liveStatusDetail ?? trip.statusDetail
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

/// Lime location pin for ServiceataGlance GPS on the trip detail route map.
/// Rotates with glance `Course` when moving; sits upright when stopped / unknown.
private struct TripDetailLiveTrainMarker: View {
    var course: Double?
    var isInMotion: Bool?

    private var rotationDegrees: Double {
        guard isInMotion == true, let course else { return 0 }
        // MapKit / SF Symbol `location.fill` points up; Course is degrees clockwise from north.
        return course
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.lime.opacity(0.22))
                .frame(width: 28, height: 28)

            Circle()
                .fill(Color.lime)
                .frame(width: 18, height: 18)
                .overlay {
                    Image(systemName: "location.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.ink)
                        .rotationEffect(.degrees(rotationDegrees))
                }
                .overlay(
                    Circle()
                        .stroke(Color.ink.opacity(0.35), lineWidth: 1)
                )
        }
        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        .accessibilityLabel(isInMotion == true ? "Train moving" : "Train position")
    }
}

// MARK: - Stop timeline row (shared with trip cards + V2 shell)

enum StopTimelineAppearance {
    /// Dark trip detail / expandable cards on ink.
    case darkInk
    /// V2 white sheet — line-colored connected spine.
    case shellLight
}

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
    var appearance: StopTimelineAppearance = .darkInk
    @State private var isPulsing = false

    private var isEndpoint: Bool { isFirst || isLast }
    private var showsDualTimes: Bool {
        guard let scheduledTime, let actualTime else { return false }
        return scheduledTime != actualTime
    }

    private func spineSegmentColor(active: Bool) -> Color {
        switch appearance {
        case .darkInk:
            return Color.paper.opacity(active ? 1 : 0.25)
        case .shellLight:
            return lineColor.opacity(active ? 1 : 0.28)
        }
    }

    private var dotFill: Color {
        switch appearance {
        case .darkInk:
            return passed ? Color.paper : Color.clear
        case .shellLight:
            return passed ? lineColor : ShellTheme.sheetBackground
        }
    }

    private var dotDiameter: CGFloat {
        if isApproaching { return 12 }
        return isEndpoint ? 14 : 10
    }

    private var dotStroke: Color {
        switch appearance {
        case .darkInk: return Color.paper
        case .shellLight: return lineColor
        }
    }

    private var nameColor: Color {
        switch appearance {
        case .darkInk:
            return Color.paper.opacity(isApproaching ? 1 : (passed ? 0.85 : 0.55))
        case .shellLight:
            if isApproaching { return ShellTheme.primaryText }
            return passed ? ShellTheme.primaryText.opacity(0.9) : ShellTheme.secondaryText
        }
    }

    private var timeColor: Color {
        switch appearance {
        case .darkInk:
            return Color.paper.opacity(passed ? 0.85 : (isApproaching ? 0.95 : 0.55))
        case .shellLight:
            if isApproaching { return ShellTheme.primaryText }
            return passed ? ShellTheme.primaryText.opacity(0.8) : ShellTheme.secondaryText
        }
    }

    private var nameWeight: Font.Weight {
        if isApproaching || isEndpoint { return .semibold }
        return passed ? .medium : .regular
    }

    private var liveTimeColor: Color {
        switch appearance {
        case .darkInk: return Color.orange
        case .shellLight: return ShellTheme.late
        }
    }

    /// Fixed rail column height for the dot — pulse overlays must not stretch the spine.
    private let dotSlotHeight: CGFloat = 20

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? Color.clear : spineSegmentColor(active: topSegmentActive))
                    .frame(width: 2, height: 16)

                Color.clear
                    .frame(width: 44, height: dotSlotHeight)
                    .overlay {
                        VStack(spacing: 0) {
                            if !isFirst {
                                Rectangle()
                                    .fill(spineSegmentColor(active: topSegmentActive))
                                    .frame(width: 2, height: dotSlotHeight / 2)
                            }
                            if !isLast {
                                Rectangle()
                                    .fill(spineSegmentColor(active: bottomSegmentActive))
                                    .frame(width: 2, height: dotSlotHeight / 2)
                            }
                        }
                    }
                    .overlay {
                        Circle()
                            .fill(dotFill)
                            .frame(width: dotDiameter, height: dotDiameter)
                            .overlay(Circle().stroke(dotStroke, lineWidth: 2))
                            .overlay {
                                if isApproaching {
                                    Circle()
                                        .stroke(lineColor.opacity(isPulsing ? 0.5 : 0.22), lineWidth: 2)
                                        .frame(width: 24, height: 24)
                                        .scaleEffect(isPulsing ? 1.14 : 0.94)
                                }
                            }
                    }

                Rectangle()
                    .fill(isLast ? Color.clear : spineSegmentColor(active: bottomSegmentActive))
                    .frame(width: 2)
                    .frame(minHeight: 24)
            }
            .frame(width: 44)

            HStack(alignment: .top) {
                Text(name)
                    .font(.system(size: isEndpoint ? 15 : 14, weight: nameWeight))
                    .foregroundStyle(nameColor)
                Spacer(minLength: 8)
                if showsDualTimes, let scheduledTime, let actualTime {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(scheduledTime)
                            .font(.system(size: 12, weight: .medium, design: .default))
                            .foregroundStyle(
                                appearance == .darkInk
                                    ? Color.paper.opacity(0.4)
                                    : ShellTheme.tertiaryText
                            )
                            .strikethrough(
                                true,
                                color: appearance == .darkInk
                                    ? Color.paper.opacity(0.35)
                                    : ShellTheme.tertiaryText.opacity(0.7)
                            )
                        Text(actualTime)
                            .font(.system(size: 13, weight: .semibold, design: .default))
                            .foregroundStyle(liveTimeColor)
                    }
                } else {
                    Text(time)
                        .font(.system(size: 13, weight: .medium, design: .default))
                        .foregroundStyle(timeColor)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 8)
            .padding(.trailing, appearance == .darkInk ? 16 : 0)
        }
        .onAppear { updateApproachingPulse(active: isApproaching) }
        .onChange(of: isApproaching) { _, active in
            updateApproachingPulse(active: active)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isApproaching ? "\(name), next stop" : name)
    }

    private func updateApproachingPulse(active: Bool) {
        if active {
            isPulsing = false
            withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                isPulsing = false
            }
        }
    }
}
