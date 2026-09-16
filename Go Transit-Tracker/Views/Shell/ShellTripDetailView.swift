//
//  ShellTripDetailView.swift
//  Go Transit-Tracker
//
//  Light (V2 shell) trip-detail screen. Reuses the existing `TripDetailViewModel`
//  data engine (live glance times, GPS, stops, fare, coach consist) but renders
//  it in the white Flighty look: `ShellTheme` tokens, SF Pro Rounded, GO line
//  badge, yellow platform chip, and `ShellStopSpine` (same as expanded list rows). Primary actions live in
//  a floating Liquid Glass bar; a floating glass close sits top-right — matching
//  the map controls + main sheet chrome. The classic dark `TripDetailView` is
//  left untouched for the V1 shell.
//

import SwiftUI
import MapKit
import Combine

struct ShellTripDetailView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: TripDetailViewModel
    @State private var now = Date()
    @State private var reminderToast: ReminderToast?
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var isTripMapMounted = false
    @State private var hasPresentedContent = false
    @State private var hasLoadedStops = false
    @State private var stationDetailPoint: MapStationPoint?
    @State private var tripContextRefresh = UUID()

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

    private var lineColor: Color {
        Color(hex: GOLine.find(code: trip.lineCode)?.color ?? "#00853F")
    }

    var body: some View {
        ZStack(alignment: .top) {
            ShellTheme.sheetBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                fixedTripHeader

                ScrollView {
                    VStack(spacing: 18) {
                        corridorCard

                        if hasPresentedContent {
                            ShellWheresMyTrainSection(
                                showsRouteMap: mapCoordinates.count > 1,
                                liveMapCaption: viewModel.liveTrainCoordinate != nil ? liveTrainMapCaption : nil,
                                liveMapDetail: liveTrainMapDetail,
                                mapContent: { tripDetailMap },
                                stopsContent: { stopsTimelineContent }
                            )

                            if let coachAssetName = viewModel.coachAssetName,
                               let coachCount = viewModel.coachCount {
                                coachConsistCard(assetName: coachAssetName, count: coachCount)
                            }

                            statsRow

                            TripContextAlertsSection(
                                trip: trip,
                                from: from,
                                to: to,
                                refreshTrigger: tripContextRefresh,
                                appearance: .shellLight
                            )

                            ShellCorridorAlternatesSection(
                                from: from,
                                to: to,
                                currentTrip: trip,
                                refreshTrigger: tripContextRefresh,
                                onTripTap: openAlternateTrip
                            )
                        } else {
                            ShellCard {
                                VStack(alignment: .leading, spacing: 16) {
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(ShellTheme.cardBorder)
                                        .frame(height: 196)
                                    TripDetailLoadingSkeleton(label: "Loading trip details")
                                }
                            }
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 148)
                }
                .refreshable {
                    await viewModel.refreshAll()
                    updateMapCamera()
                    tripContextRefresh = UUID()
                }
            }
        }
        .overlay(alignment: .bottom) { floatingActionBar }
        .overlay(alignment: .bottom) {
            if let reminderToast {
                ReminderToastView(toast: reminderToast)
                    .padding(.bottom, 96)
            }
        }
        .task {
            // Keep MapKit, artwork decoding and child view models out of the
            // sheet's opening animation. This task is cancelled on dismissal.
            do {
                try await Task.sleep(for: .milliseconds(350))
            } catch { return }
            hasPresentedContent = true
            async let stops: Void = loadInitialStops()
            async let live: Void = viewModel.loadLiveTrainSnapshot()
            async let fare: Void = viewModel.loadRouteFare()
            _ = await (stops, live, fare)
        }
        .onChange(of: viewModel.stops.count) { _, _ in updateMapCamera() }
        .onChange(of: viewModel.liveTrainCoordinate?.latitude) { _, _ in
            updateMapCamera(includeLiveTrain: true)
        }
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { value in
            now = value
            guard hasPresentedContent else { return }
            Task { await viewModel.loadLiveTrainSnapshot() }
        }
        .sheet(item: $stationDetailPoint) { point in
            StationDetailSheet(station: point, appearance: .shellLight)
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(navigation)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
    }

    private func loadInitialStops() async {
        await viewModel.loadTripStops()
        guard !Task.isCancelled else { return }
        hasLoadedStops = true
        updateMapCamera()
    }

    // MARK: - Fixed header (Flighty-style)

    private var fixedTripHeader: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                GOLineBadge(lineCode: trip.lineCode, logoHeight: 18, fontSize: 11, layout: .stacked)
                    .frame(width: 40, alignment: .center)
                    .padding(.top, 4)

                VStack(alignment: .leading, spacing: 6) {
                    Text(headerMetadataLine)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(tripRouteTitle)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(ShellTheme.primaryText)
                            .frame(width: 46, height: 46)
                            .shellDetailGlassCircle()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close trip details")
            }
            .padding(.horizontal, 20)
            .padding(.top, ShellTheme.sheetHeaderTopPadding)
            .padding(.bottom, 14)

            Rectangle()
                .fill(ShellTheme.cardBorder)
                .frame(height: 1)
        }
        .background(ShellTheme.sheetBackground)
    }

    private var headerMetadataLine: String {
        let dateText = trip.departDate
            .formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            .uppercased()
        if let number = trip.tripNumber {
            return "Trip \(number) · \(dateText)"
        }
        return dateText
    }

    private var tripRouteTitle: String {
        "\(from.routeHeadlineName) to \(to.routeHeadlineName)"
    }

    @ViewBuilder
    private var corridorTicketsRow: some View {
        if viewModel.routeFare?.formattedAmount != nil {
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

                if let amount = viewModel.routeFare?.formattedAmount {
                    Text(amount)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .monospacedDigit()
                        .accessibilityLabel("Fare \(amount)")
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 14)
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
                    event: .depart,
                    platform: ProFeatureGate.platformDetailValue(
                        platform: trip.platform,
                        likelyPlatform: trip.likelyPlatform,
                        hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager)
                    ),
                    showPlatformChip: true
                )

                corridorDivider

                endpointBlock(
                    station: to,
                    time: displayedArriveDate,
                    scheduled: scheduledArriveDate,
                    event: .arrive,
                    platform: nil,
                    showPlatformChip: false
                )
            }
        }
    }

    private enum RelativeEvent { case depart, arrive }

    private func endpointBlock(
        station: GOStation,
        time: Date,
        scheduled: Date,
        event: RelativeEvent,
        platform: String?,
        showPlatformChip: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                stationDetailPoint = mapStationPoint(for: station)
            } label: {
                HStack(spacing: 4) {
                    Text(station.displayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(station.displayName), station details")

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

            endpointStatusLine(event: event, date: time)

            if showPlatformChip {
                ShellPlatformChip(platformText: platform, large: true)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func endpointStatusLine(event: RelativeEvent, date: Date) -> some View {
        HStack(spacing: 0) {
            Text("\(statusWord) · ")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(statusLabelColor)
            Text(relativeEventPhrase(event, date: date))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    private var statusLabelColor: Color {
        if isBoardingAtOrigin { return ShellTheme.onTime }
        switch displayedStatus {
        case .delayed, .cancelled: return ShellTheme.late
        case .boarding: return ShellTheme.onTime
        default: return ShellTheme.tertiaryText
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
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle()
                .fill(ShellTheme.cardBorder)
                .frame(height: 1)
        }
        .padding(.vertical, 14)
    }

    private var corridorMetaText: String {
        let stopsPart = stopTimeline.isEmpty ? nil : "\(stopTimeline.count) stops"
        return [displayedDuration, stopsPart].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Stats row

    private var statsRow: some View {
        HStack(spacing: 12) {
            statCard(title: "DURATION", value: displayedDuration)
            statCard(title: "STOPS", value: stopTimeline.isEmpty ? "—" : "\(stopTimeline.count)")
                .redacted(reason: !hasLoadedStops && stopTimeline.isEmpty ? .placeholder : [])
            statCard(
                title: "PLATFORM",
                value: ProFeatureGate.platformDetailValue(
                    platform: trip.platform,
                    likelyPlatform: trip.likelyPlatform,
                    hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager)
                )
            )
        }
    }

    private func statCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(ShellTheme.tertiaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        }
    }

    // MARK: - Coach consist

    private func coachConsistCard(assetName: String, count: Int) -> some View {
        let displayCount = TrainConsistArt.displayCount(for: count)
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
                Image(assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .colorInvert()          // consist art is drawn light-on-dark
                    .opacity(0.85)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(displayCount) coach train")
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
                            Text(liveTrainMapCaption)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ShellTheme.onTime)
                                .lineLimit(1)
                        }
                    }
                }
                tripDetailMap
                    .frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var tripDetailMap: some View {
        GeometryReader { geo in
            let canMountMap = geo.size.width > 1 && geo.size.height > 1 && isTripMapMounted
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(ShellTheme.cardBorder.opacity(0.4))
                if canMountMap {
                    Map(position: $mapPosition, interactionModes: [.pan, .zoom]) {
                        if mapPassedCoordinates.count >= 2 {
                            MapPolyline(coordinates: mapPassedCoordinates)
                                .stroke(lineColor, lineWidth: 4)
                        }
                        if mapUpcomingCoordinates.count >= 2 {
                            MapPolyline(coordinates: mapUpcomingCoordinates)
                                .stroke(lineColor.opacity(0.35), lineWidth: 4)
                        } else if mapPassedCoordinates.count < 2, mapCoordinates.count >= 2 {
                            MapPolyline(coordinates: mapCoordinates)
                                .stroke(lineColor.opacity(0.35), lineWidth: 4)
                        }
                        ForEach(mapStopPins) { pin in
                            Annotation(pin.name, coordinate: pin.coordinate) {
                                mapStopPinView(pin)
                            }
                        }
                        if let trainCoordinate = viewModel.liveTrainCoordinate {
                            Annotation("Your train", coordinate: trainCoordinate) {
                                ShellLiveTrainMarker()
                            }
                        }
                    }
                    .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
                    .animation(.easeInOut(duration: 0.85), value: viewModel.liveTrainCoordinate?.latitude)
                    .animation(.easeInOut(duration: 0.85), value: viewModel.liveTrainCoordinate?.longitude)
                }
            }
        }
        .onAppear {
            updateMapCamera(includeLiveTrain: true)
            Task { @MainActor in
                await Task.yield()
                isTripMapMounted = true
            }
        }
    }

    private var liveTrainMapCaption: String {
        if viewModel.liveIsInMotion == true { return "Live · Moving" }
        if viewModel.liveIsInMotion == false { return "Live · Stopped" }
        return "Live position"
    }

    private var liveTrainMapDetail: String? {
        guard let train = viewModel.liveTrainCoordinate else { return nil }
        let boardName = from.routeHeadlineName
        let destName = to.routeHeadlineName
        let trainLocation = CLLocation(latitude: train.latitude, longitude: train.longitude)

        if let board = GOStation.station(forStopCode: from.stopCode) {
            let meters = board.distance(from: trainLocation)
            if meters < 450 {
                if viewModel.liveIsInMotion == false {
                    return "At or near \(boardName)"
                }
                return "Passing \(boardName)"
            }
            if now < displayedDepartDate {
                let km = meters / 1000
                let distance = km >= 1
                    ? String(format: "%.1f km away", km)
                    : "\(max(1, Int(meters.rounded()))) m away"
                return "\(distance) · heading to pick you up at \(boardName)"
            }
        }

        if let dest = GOStation.station(forStopCode: to.stopCode) {
            let meters = dest.distance(from: trainLocation)
            if meters < 450 { return "Near \(destName)" }
        }

        if displayedStatus == .departed || now >= displayedDepartDate {
            return "En route to \(destName)"
        }
        return "Train position · your trip is \(boardName) to \(destName)"
    }

    @ViewBuilder
    private func mapStopPinView(_ pin: MapStopPin) -> some View {
        let endpoint = pin.isBoardingStop || pin.isDestination
        let size: CGFloat = endpoint ? 14 : 9
        if pin.passed {
            Circle()
                .fill(lineColor)
                .frame(width: size, height: size)
                .overlay { Circle().stroke(Color.white, lineWidth: 2) }
        } else if pin.isBoardingStop {
            ZStack {
                Circle()
                    .stroke(lineColor, lineWidth: 3)
                    .frame(width: size + 4, height: size + 4)
                Circle()
                    .fill(ShellTheme.sheetBackground)
                    .frame(width: size, height: size)
            }
        } else {
            Circle()
                .fill(ShellTheme.sheetBackground)
                .frame(width: size, height: size)
                .overlay { Circle().stroke(lineColor.opacity(0.45), lineWidth: 2) }
        }
    }

    // MARK: - Stops (inside Where's My Train card)

    @ViewBuilder
    private var stopsTimelineContent: some View {
        if (!hasLoadedStops || viewModel.isLoading) && stopTimeline.isEmpty {
            TripDetailLoadingSkeleton(label: "Loading stops")
        } else if let error = viewModel.error, stopTimeline.isEmpty {
            Text(error)
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
                .padding(.top, 8)
        } else if stopTimeline.isEmpty {
            Text("Pull down to refresh stop times.")
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
                .padding(.top, 8)
        } else {
            ShellStopSpine(stops: shellStopSpineItems, lineColor: lineColor, now: now)
        }
    }

    /// Same spine model as expanded schedule / My Trains rows (`ShellStopSpine`).
    private var shellStopSpineItems: [ShellStopItem] {
        let timeline = stopTimeline
        guard !timeline.isEmpty else { return [] }
        let last = timeline.count - 1
        return timeline.enumerated().map { index, stop in
            ShellStopItem(
                id: "\(stop.code)-\(index)",
                name: stop.name,
                time: stop.time,
                stopDate: stop.date,
                isEndpoint: index == 0 || index == last,
                apiPassed: stop.passed
            )
        }
    }

    // MARK: - Floating Liquid Glass controls

    private var floatingActionBar: some View {
        HStack(spacing: 10) {
            ShareLink(item: shareText) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .frame(width: 48, height: 48)
                    .shellDetailGlassCircle()
            }
            .accessibilityLabel("Share trip")

            if canCreateReminder {
                Menu {
                    Button("5 minutes before") { Task { await scheduleReminder(.fiveMinutes) } }
                    Button("15 minutes before") { Task { await scheduleReminder(.fifteenMinutes) } }
                    Button("30 minutes before") { Task { await scheduleReminder(.thirtyMinutes) } }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Remind me")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundStyle(ShellTheme.onAccent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(ShellTheme.accent, in: Capsule())
                }
            } else {
                Text(displayedStatus == .departed ? "In progress" : "Scheduled")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .shellDetailGlassCapsule()
            }

            trackButton
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    private var trackButton: some View {
        let isSaved = TrainTrackingManager.shared.isSaved(tripID: trip.id)
        return Button {
            Task {
                do {
                    try await TrainTrackingManager.shared.toggleTracking(for: reminderPayload)
                } catch {
                    if let trackingError = error as? TrackingError, trackingError == .premiumRequired {
                        entitlementManager.presentPaywall(source: .tracking, bypassSessionLimit: true)
                    }
                }
            }
        } label: {
            Image(systemName: isSaved ? "star.fill" : "star")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(isSaved ? ShellTheme.onAccent : ShellTheme.primaryText)
                .frame(width: 48, height: 48)
                .background {
                    if isSaved {
                        Circle().fill(ShellTheme.accent)
                    }
                }
                .shellDetailGlassCircle(disabled: isSaved)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isSaved ? "Untrack train" : "Track train")
    }

    private var shareText: String {
        "\(from.displayName) → \(to.displayName) · \(trip.departDate.formattedTransitTime(using: settings.timeFormat)) · \(displayedDuration)"
    }

    private func openAlternateTrip(_ alternate: GoViewModel.GoTrip) {
        let payload = CommuteTripMatcher.makePayload(
            trip: alternate,
            from: from,
            to: to,
            hasPlatformAccess: entitlementManager.hasAccess(to: .platformNumbers)
        )
        guard let selection = ShellTripFactory.selection(from: payload) else { return }
        navigation.presentTripDetail(selection)
    }

    // MARK: - Ported live-time logic (mirrors TripDetailView)

    private var stopTimeline: [(code: String, name: String, time: String, scheduledTime: String?, actualTime: String?, date: Date, passed: Bool)] {
        let source = viewModel.stops.isEmpty ? (trip.timelineStops ?? []) : viewModel.stops
        let glanceDelay = viewModel.liveDelaySeconds
        let gpsPassedThroughIndex = liveGPSPassedThroughIndex(in: source)

        return source.enumerated().map { index, stop in
            let scheduled = stop.scheduledTime ?? stop.time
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
                if let gpsPassedThroughIndex { return index <= gpsPassedThroughIndex }
                return passedByClock
            }()
            return (
                code: stop.code,
                name: stop.name,
                time: live.formattedTransitTime(using: settings.timeFormat),
                scheduledTime: dual ? scheduled.formattedTransitTime(using: settings.timeFormat) : nil,
                actualTime: dual ? live.formattedTransitTime(using: settings.timeFormat) : nil,
                date: live,
                passed: passed
            )
        }
    }

    private func liveGPSPassedThroughIndex(in stops: [GoViewModel.TimelineStop]) -> Int? {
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
        if nearestDistance <= 350 { return nearestIndex - 1 }
        return nearestIndex
    }

    private struct MapStopPin: Identifiable {
        let id: String
        let name: String
        let coordinate: CLLocationCoordinate2D
        let passed: Bool
        let isBoardingStop: Bool
        let isDestination: Bool
    }

    private var mapStopPins: [MapStopPin] {
        let last = stopTimeline.count - 1
        return stopTimeline.enumerated().compactMap { index, stop in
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

    private var mapCoordinates: [CLLocationCoordinate2D] { mapStopPins.map(\.coordinate) }

    /// Solid = stops the train has cleared; faded = still ahead on your trip.
    private var mapPassedCoordinates: [CLLocationCoordinate2D] {
        guard let firstOpen = mapStopPins.firstIndex(where: { !$0.passed }) else {
            return mapCoordinates
        }
        if firstOpen == 0 { return [] }
        return mapStopPins.prefix(firstOpen).map(\.coordinate)
    }

    private var mapUpcomingCoordinates: [CLLocationCoordinate2D] {
        guard let firstOpen = mapStopPins.firstIndex(where: { !$0.passed }) else { return [] }
        return mapStopPins.suffix(from: firstOpen).map(\.coordinate)
    }

    private var displayedCorridorDates: (depart: Date, arrive: Date) {
        viewModel.displayedCorridorDates(fallbackDepart: trip.departDate, fallbackArrive: trip.arrivalDate)
    }

    private var scheduledCorridorDates: (depart: Date, arrive: Date) {
        viewModel.scheduledCorridorDates(fallbackDepart: trip.departDate, fallbackArrive: trip.arrivalDate)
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

    private var statusWord: String {
        if isBoardingAtOrigin { return "Boarding" }
        switch displayedStatus {
        case .delayed:   return "Delayed"
        case .early:     return "Early"
        case .cancelled: return "Cancelled"
        case .departed:  return "Departed"
        case .boarding:  return "Boarding"
        default:         return "On Time"
        }
    }

    private var displayedDuration: String {
        viewModel.displayedDurationLabel(fallbackDepart: trip.departDate, fallbackArrive: trip.arrivalDate, fallbackDuration: trip.duration)
    }

    private var isBoardingAtOrigin: Bool {
        viewModel.isBoardingAtOrigin(
            fromCode: from.stopCode,
            fallbackDepart: displayedDepartDate,
            now: now
        )
    }

    private var displayedStatus: DepartureStatus {
        viewModel.resolvedLiveStatus(fromCode: from.stopCode, fallbackDepart: displayedDepartDate, now: now)
            ?? trip.status
    }

    private var displayedStatusDetail: String? {
        if isBoardingAtOrigin { return nil }
        return viewModel.liveStatusDetail ?? trip.statusDetail
    }

    private var canCreateReminder: Bool {
        displayedStatus != .departed && displayedStatus != .cancelled && displayedDepartDate > Date()
    }

    private var reminderPayload: TripReminderPayload {
        let codes = stopTimeline.map(\.code).filter { !$0.isEmpty }
        let scheduled = viewModel.scheduledCorridorDates(fallbackDepart: trip.departDate, fallbackArrive: trip.arrivalDate)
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

    /// Past/future copy for depart and arrive (e.g. "Departed 2m ago", "Arrives in 54m").
    private func relativeEventPhrase(_ event: RelativeEvent, date: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        let label: (future: String, past: String) = switch event {
        case .depart: ("Departs", "Departed")
        case .arrive: ("Arrives", "Arrived")
        }

        if seconds <= 0 {
            let ago = max(0, Int((-seconds) / 60))
            let when = ago <= 0 ? "just now" : "\(compactHM(minutes: ago)) ago"
            return "\(label.past) \(when)"
        }

        let minutes = max(0, Int(seconds / 60))
        return "\(label.future) in \(compactHM(minutes: minutes))"
    }

    /// e.g. 62 → `1h 2m`, 45 → `45m`
    private func compactHM(minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes)m" }
        let hours = minutes / 60
        let rem = minutes % 60
        if rem == 0 { return "\(hours)h" }
        return "\(hours)h \(rem)m"
    }

    private func updateMapCamera(includeLiveTrain: Bool = false) {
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
            reminderToast = ReminderToast(message: message, style: .success)
        } catch {
            if let reminderError = error as? ReminderError, reminderError == .premiumRequired {
                entitlementManager.presentPaywall(source: .reminders)
            }
            reminderToast = ReminderToast(message: error.localizedDescription, style: .error)
        }
    }
}

/// Accent live-position marker for the light route map.
private struct ShellLiveTrainMarker: View {
    var body: some View {
        ZStack {
            Circle().fill(ShellTheme.onTime.opacity(0.22)).frame(width: 34, height: 34)
            Circle().fill(ShellTheme.onTime).frame(width: 26, height: 26)
                .overlay { Circle().stroke(Color.white, lineWidth: 2) }
            Image(systemName: "tram.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
        }
        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
        .accessibilityLabel("Train position")
    }
}

// MARK: - Liquid Glass helpers

private extension View {
    @ViewBuilder
    func shellDetailGlassCapsule() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self
                .background(.regularMaterial, in: Capsule())
                .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1) }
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}
