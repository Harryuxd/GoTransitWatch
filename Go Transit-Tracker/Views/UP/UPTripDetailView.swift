//
//  UPTripDetailView.swift
//  Go Transit-Tracker
//
//  UP Express trip detail mirrored after TripDetailView: hero, fare, stop spine.
//  Schedule comes from attached GTFS timelineStops — never GO Schedule/Trip.
//

import SwiftUI
import MapKit
import Combine

struct UPTripDetailView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @State private var now = Date()
    @State private var routeFare: FareQuote?
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var isTripMapMounted = false
    @State private var reminderToast: ReminderToast?

    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation

    private let lineColor = Color.upBlue

    private var stopTimeline: [(
        code: String,
        name: String,
        time: String,
        scheduledTime: String?,
        actualTime: String?,
        date: Date,
        passed: Bool
    )] {
        let source = trip.timelineStops ?? []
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

    private var mapStops: [(name: String, coordinate: CLLocationCoordinate2D)] {
        let fromTimeline = stopTimeline.compactMap { stop -> (name: String, coordinate: CLLocationCoordinate2D)? in
            guard let coordinate = Self.coordinate(forStopCode: stop.code) else { return nil }
            return (name: stop.name, coordinate: coordinate)
        }
        if fromTimeline.count >= 2 { return fromTimeline }

        // Fallback so the route map still mounts when timeline codes are thin.
        // Prefer embedded from/to coords (always set on UP asGOStation), then code lookup.
        var fallback: [(name: String, coordinate: CLLocationCoordinate2D)] = []
        if let fromCoord = Self.coordinate(forStation: from) {
            fallback.append((name: from.displayName, coordinate: fromCoord))
        }
        if let toCoord = Self.coordinate(forStation: to) {
            fallback.append((name: to.displayName, coordinate: toCoord))
        }
        return fallback
    }

    private var mapCoordinates: [CLLocationCoordinate2D] {
        mapStops.map(\.coordinate)
    }

    private var canCreateReminder: Bool {
        trip.status != .departed && trip.status != .cancelled && trip.departDate > Date()
    }

    private var reminderPayload: TripReminderPayload {
        let codes = (trip.timelineStops ?? []).map(\.code).filter { !$0.isEmpty }
        return TripReminderPayload(
            id: TripPayloadFactory.stableSaveID(trip: trip, from: from, to: to),
            routeLabel: "\(from.displayName) → \(to.displayName)",
            fromCode: from.stopCode,
            toCode: to.stopCode,
            fromName: from.displayName,
            toName: to.displayName,
            departureDate: trip.departDate,
            arrivalDate: trip.arrivalDate,
            lineName: trip.lineName ?? UPExpressBrand.displayName,
            lineCode: trip.lineCode,
            tripNumber: trip.tripNumber,
            platformText: ProFeatureGate.noPlatformInfoBadge,
            statusLabel: trip.status.label,
            statusDetail: trip.statusDetail,
            mode: "train",
            stopCodes: codes.count >= 2 ? codes : [from.stopCode, to.stopCode]
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 16) {
                    HStack(alignment: .top) {
                        Text(UPExpressBrand.displayName.uppercased())
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.paper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.upBlue, in: Capsule())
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
                            .foregroundStyle(Color.upBlue)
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
                    detailStat(title: "SERVICE", value: "UP")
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
                                .background(Color.upBlue, in: Capsule())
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

                    if stopTimeline.isEmpty {
                        Text("Schedule unavailable for this trip.")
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
        .navigationTitle("Trip \(UPExpressService.tripIDSuffix(trip.tripNumber ?? ""))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.ink, for: .navigationBar)
        .task {
            await loadFare()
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

    @ViewBuilder
    private var tripFareBadge: some View {
        if let fare = routeFare, let amount = fare.formattedAmount {
            VStack(alignment: .trailing, spacing: 2) {
                Text(amount)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.upBlue)
                    .monospacedDigit()
                Text(fareBadgeCaption(for: fare))
                    .font(FlightyTheme.trackedLabelFont)
                    .tracking(1.1)
                    .foregroundStyle(Color.paper.opacity(0.45))
            }
        }
    }

    private var tripPathMapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ROUTE")
                .font(FlightyTheme.trackedLabelFont)
                .tracking(1.2)
                .foregroundStyle(Color.paper.opacity(0.45))

            // Same mount pattern as GO TripDetailView — avoid 0×0 Map in ScrollView.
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

    private func fareBadgeCaption(for fare: FareQuote) -> String {
        let label = fare.label.lowercased()
        if label.contains("day pass") || label.contains("daypass") { return "DAY PASS" }
        if label.contains("group") { return "GROUP" }
        if label.contains("presto") { return "PRESTO" }
        return "ONE WAY"
    }

    private func isSegmentActive(leadingIndex: Int) -> Bool {
        guard let lastPassedStopIndex else { return false }
        return leadingIndex <= lastPassedStopIndex
    }

    private func loadFare() async {
        do {
            let response = try await GOTransitService.shared.getFares(
                from: from.stopCode,
                to: to.stopCode
            )
            routeFare = response.primaryFare
        } catch {
            routeFare = nil
        }
    }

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
                    latitudeDelta: max((maxLat - minLat) * 1.6, 0.04),
                    longitudeDelta: max((maxLon - minLon) * 1.6, 0.04)
                )
            )
        )
    }

    private static func coordinate(forStation station: GOStation) -> CLLocationCoordinate2D? {
        let embedded = CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude)
        if CLLocationCoordinate2DIsValid(embedded),
           abs(station.latitude) > 0.001 || abs(station.longitude) > 0.001 {
            return embedded
        }
        return coordinate(forStopCode: station.stopCode)
    }

    private static func coordinate(forStopCode code: String) -> CLLocationCoordinate2D? {
        if let up = UPStation.bundledDefaults.first(where: { $0.stopID == code }) {
            return CLLocationCoordinate2D(latitude: up.latitude, longitude: up.longitude)
        }
        if let go = GOStation.station(forStopCode: code) {
            return CLLocationCoordinate2D(latitude: go.latitude, longitude: go.longitude)
        }
        return nil
    }
}
