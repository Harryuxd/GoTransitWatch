//
//  ShellTripScheduleRow.swift
//  Go Transit-Tracker
//
//  Single train list row for Home, My Trains, Union, and discover previews.
//

import SwiftUI

// MARK: - Layout

enum ShellTripListLayout {
    static let countdownWidth: CGFloat = 75
    static let columnSpacing: CGFloat = 14

    static var separatorLeadingInset: CGFloat {
        ShellTheme.horizontalPadding + countdownWidth + columnSpacing
    }
}

/// How the bold title line reads on schedule rows.
enum ShellTripRowTitleStyle {
    case corridor
    case destinationOnly
}

// MARK: - Stop helpers (GoTrip rows)

enum ShellTripListStopData {
    static func corridorStations(lineCode: String, from: GOStation, to: GOStation) -> [GOStation] {
        let stations = GOStation.stations(forLine: lineCode)
        guard let fromIndex = stations.firstIndex(where: { $0.stopCode == from.stopCode }),
              let toIndex = stations.firstIndex(where: { $0.stopCode == to.stopCode }) else {
            return []
        }
        if fromIndex <= toIndex {
            return Array(stations[fromIndex...toIndex])
        }
        return Array(stations[toIndex...fromIndex].reversed())
    }

    static func stopsSummary(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> String? {
        if trip.isExpress { return "Express" }
        if let timeline = trip.timelineStops, timeline.count >= 2 {
            let intermediate = timeline.count - 2
            return intermediate <= 0 ? "Nonstop" : "\(intermediate) stop\(intermediate == 1 ? "" : "s")"
        }
        let stations = corridorStations(lineCode: trip.lineCode ?? "", from: from, to: to)
        guard stations.count >= 2 else { return nil }
        let intermediate = stations.count - 2
        return intermediate <= 0 ? "Nonstop" : "\(intermediate) stop\(intermediate == 1 ? "" : "s")"
    }

    static func canExpandStops(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> Bool {
        if trip.isExpress { return false }
        if let timeline = trip.timelineStops, timeline.count > 2 { return true }
        return corridorStations(lineCode: trip.lineCode ?? "", from: from, to: to).count > 2
    }

    static func placeholderStopItems(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation,
        timeFormat: AppSettings.TimeFormat
    ) -> [ShellStopItem] {
        if let timeline = trip.timelineStops, !timeline.isEmpty {
            let last = timeline.count - 1
            return timeline.enumerated().map { index, stop in
                ShellStopItem(
                    id: stop.id,
                    name: stop.name,
                    time: timeString(stop.time, format: timeFormat),
                    isEndpoint: index == 0 || index == last
                )
            }
        }

        let stations = corridorStations(lineCode: trip.lineCode ?? "", from: from, to: to)
        guard stations.count >= 2 else { return [] }
        let last = stations.count - 1
        return stations.enumerated().map { index, station in
            let time: String? = index == 0
                ? timeString(trip.departDate, format: timeFormat)
                : (index == last ? timeString(trip.arrivalDate, format: timeFormat) : nil)
            return ShellStopItem(
                id: "\(station.stopCode)-\(index)",
                name: station.displayName,
                time: time,
                isEndpoint: index == 0 || index == last
            )
        }
    }

    static func timeString(_ date: Date, format: AppSettings.TimeFormat) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = format.dateFormat
        return formatter.string(from: date)
    }
}

// MARK: - Shared row body

struct ShellTripListRow: View {
    let lineCode: String
    let title: String
    let fromCode: String
    let toCode: String
    let departDate: Date
    let arriveDate: Date
    let platformText: String?
    let statusText: String
    let statusColor: Color
    let timeColor: Color
    var isCompleted: Bool = false
    var hasDeparted: Bool = false
    var stopsSummary: String?
    var canExpandStops: Bool = false
    @Binding var isExpanded: Bool
    let stopItems: [ShellStopItem]
    var loadedStopItems: [ShellStopItem]?
    var onExpandTask: (() async -> Void)?
    var now: Date = Date()
    let onTap: () -> Void

    private var lineColor: Color {
        Color(hex: GOLine.find(code: lineCode)?.color ?? "#00853F")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: ShellTripListLayout.columnSpacing) {
                ShellTripListCountdownColumn(
                    departure: departDate,
                    now: now,
                    isCompleted: isCompleted,
                    hasDeparted: hasDeparted
                ) {
                    EmptyView()
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        GOLineBadge(lineCode: lineCode)
                        ShellTripListStopsControl(
                            text: stopsSummary,
                            canExpand: canExpandStops,
                            isExpanded: isExpanded,
                            onToggle: {
                                withAnimation(.easeInOut(duration: 0.28)) { isExpanded.toggle() }
                            }
                        )
                        Spacer(minLength: 4)
                        Text(statusText)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(statusColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }

                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .minimumScaleFactor(0.85)

                    ShellTripEndpointTimesRow(
                        fromCode: fromCode,
                        fromTime: departDate,
                        toCode: toCode,
                        toTime: arriveDate,
                        timeColor: timeColor,
                        platformText: platformText
                    )
                }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 16)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)

            if isExpanded, canExpandStops {
                ShellStopSpine(
                    stops: loadedStopItems ?? stopItems,
                    lineColor: lineColor
                )
                .padding(.leading, ShellTripListLayout.separatorLeadingInset)
                .padding(.trailing, ShellTheme.horizontalPadding)
                .padding(.bottom, 14)
                .transition(.opacity)
                .task(id: isExpanded) {
                    guard isExpanded else { return }
                    await onExpandTask?()
                }
            }
        }
    }
}

struct ShellTripListStopsControl: View {
    let text: String?
    let canExpand: Bool
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        if let text {
            if canExpand {
                Button(action: onToggle) {
                    HStack(spacing: 3) {
                        Text("· \(text)")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .foregroundStyle(ShellTheme.tertiaryText)
                    .lineLimit(1)
                }
                .buttonStyle(.plain)
            } else {
                Text("· \(text)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ShellTheme.tertiaryText)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - GoTrip schedule row

struct ShellTripScheduleRow: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager

    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    var titleStyle: ShellTripRowTitleStyle = .corridor
    var now: Date = Date()
    let onTap: () -> Void

    @State private var isExpanded = false
    @State private var loadedStopItems: [ShellStopItem]?

    private var rowTitle: String {
        switch titleStyle {
        case .corridor:
            return ShellRouteSearch.corridorTitle(from: from, to: to)
        case .destinationOnly:
            return to.routeHeadlineName
        }
    }

    private var inServiceFromOrigin: Bool {
        trip.departDate <= now && trip.arrivalDate > now && trip.status != .cancelled
    }

    var body: some View {
        ShellTripListRow(
            lineCode: trip.lineCode ?? "",
            title: rowTitle,
            fromCode: from.stopCode,
            toCode: to.stopCode,
            departDate: trip.departDate,
            arriveDate: trip.arrivalDate,
            platformText: ProFeatureGate.platformDetailValue(
                platform: trip.platform,
                likelyPlatform: trip.likelyPlatform,
                hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager)
            ),
            statusText: statusText,
            statusColor: statusColor,
            timeColor: timeColor,
            isCompleted: false,
            hasDeparted: inServiceFromOrigin,
            stopsSummary: ShellTripListStopData.stopsSummary(trip: trip, from: from, to: to),
            canExpandStops: ShellTripListStopData.canExpandStops(trip: trip, from: from, to: to),
            isExpanded: $isExpanded,
            stopItems: ShellTripListStopData.placeholderStopItems(
                trip: trip,
                from: from,
                to: to,
                timeFormat: settings.timeFormat
            ),
            loadedStopItems: loadedStopItems,
            onExpandTask: { await loadDetailedStops() },
            now: now,
            onTap: onTap
        )
    }

    private var statusText: String {
        switch trip.status {
        case .delayed:
            return trip.statusDetail.map { "Delayed \($0)" } ?? "Delayed"
        case .cancelled: return "Cancelled"
        case .departed: return "Departed"
        case .early: return trip.statusDetail.map { "Early \($0)" } ?? "Early"
        default: return "On Time"
        }
    }

    private var statusColor: Color {
        switch trip.status {
        case .delayed, .cancelled: return ShellTheme.late
        case .departed: return ShellTheme.tertiaryText
        default: return ShellTheme.onTime
        }
    }

    private var timeColor: Color {
        trip.status == .delayed ? ShellTheme.late : ShellTheme.onTime
    }

    @MainActor
    private func loadDetailedStops() async {
        guard loadedStopItems == nil,
              let tripNumber = trip.tripNumber,
              !tripNumber.isEmpty else { return }

        let viewModel = TripDetailViewModel(
            tripNumber: tripNumber,
            fromStopCode: from.stopCode,
            toStopCode: to.stopCode,
            serviceDate: trip.departDate
        )
        await viewModel.loadTripStops()
        guard !viewModel.stops.isEmpty else { return }
        let last = viewModel.stops.count - 1
        loadedStopItems = viewModel.stops.enumerated().map { index, stop in
            ShellStopItem(
                id: stop.id,
                name: stop.name,
                time: ShellTripListStopData.timeString(stop.time, format: settings.timeFormat),
                isEndpoint: index == 0 || index == last
            )
        }
    }
}

// MARK: - Saved trip row (My Trains)

struct ShellTripReminderRow: View {
    @EnvironmentObject private var settings: AppSettings

    let payload: TripReminderPayload
    let now: Date
    let isActive: Bool
    var motionLabel: String?
    let onTap: () -> Void

    @State private var isExpanded = false
    @State private var loadedStopItems: [ShellStopItem]?

    var body: some View {
        let completed = now >= payload.arrivalDate
        let hasDeparted = !completed && payload.departureDate <= now && now < payload.arrivalDate
        let delayed = isDelayed
        let timeColor: Color = completed
            ? ShellTheme.tertiaryText
            : (delayed ? ShellTheme.late : ShellTheme.onTime)
        let placeholderItems = stopItems(from: payload)

        ShellTripListRow(
            lineCode: payload.lineCode ?? "",
            title: routeTitle,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            departDate: payload.departureDate,
            arriveDate: payload.arrivalDate,
            platformText: payload.platformText,
            statusText: statusText(completed: completed, isActive: isActive, motionLabel: motionLabel),
            statusColor: statusColor(completed: completed, isActive: isActive),
            timeColor: timeColor,
            isCompleted: completed,
            hasDeparted: hasDeparted,
            stopsSummary: stopsSummary(for: payload),
            canExpandStops: placeholderItems.count > 2,
            isExpanded: $isExpanded,
            stopItems: placeholderItems,
            loadedStopItems: loadedStopItems,
            onExpandTask: { await loadDetailedStops() },
            now: now,
            onTap: onTap
        )
    }

    private var routeTitle: String {
        payload.routeLabel
            .replacingOccurrences(of: " → ", with: " – ")
            .replacingOccurrences(of: "→", with: "–")
    }

    private var isDelayed: Bool {
        payload.statusLabel.lowercased().contains("delay")
            || payload.statusLabel.lowercased().contains("late")
    }

    private func statusText(completed: Bool, isActive: Bool, motionLabel: String?) -> String {
        if completed { return "Arrived" }
        if isActive, let motionLabel, !motionLabel.isEmpty { return motionLabel }
        if isActive { return "Live Activity" }
        let label = payload.statusLabel
        return label.isEmpty ? "On Time" : label
    }

    private func statusColor(completed: Bool, isActive: Bool) -> Color {
        if completed { return ShellTheme.tertiaryText }
        if isActive { return ShellTheme.accent }
        if isDelayed { return ShellTheme.late }
        return ShellTheme.onTime
    }

    private func stopsSummary(for payload: TripReminderPayload) -> String? {
        let codes = payload.stopCodes ?? []
        guard codes.count >= 2 else { return nil }
        let intermediate = codes.count - 2
        return intermediate == 0 ? "Nonstop" : "\(intermediate) stop\(intermediate == 1 ? "" : "s")"
    }

    private func stopItems(from payload: TripReminderPayload) -> [ShellStopItem] {
        let codes = payload.stopCodes ?? [payload.fromCode, payload.toCode]
        let last = codes.count - 1
        return codes.enumerated().map { index, code in
            let station = GOStation.station(forStopCode: code)
            let isEndpoint = index == 0 || index == last
            let time: String? = index == 0
                ? ShellTripListStopData.timeString(payload.departureDate, format: settings.timeFormat)
                : (index == last ? ShellTripListStopData.timeString(payload.arrivalDate, format: settings.timeFormat) : nil)
            return ShellStopItem(
                id: "\(code)-\(index)",
                name: station?.displayName ?? code,
                time: time,
                isEndpoint: isEndpoint
            )
        }
    }

    @MainActor
    private func loadDetailedStops() async {
        guard loadedStopItems == nil,
              let tripNumber = payload.tripNumber,
              !tripNumber.isEmpty else { return }

        let viewModel = TripDetailViewModel(
            tripNumber: tripNumber,
            fromStopCode: payload.fromCode,
            toStopCode: payload.toCode,
            serviceDate: payload.departureDate
        )
        await viewModel.loadTripStops()
        guard !viewModel.stops.isEmpty else { return }
        let last = viewModel.stops.count - 1
        loadedStopItems = viewModel.stops.enumerated().map { index, stop in
            ShellStopItem(
                id: stop.id,
                name: stop.name,
                time: ShellTripListStopData.timeString(stop.time, format: settings.timeFormat),
                isEndpoint: index == 0 || index == last
            )
        }
    }
}

// MARK: - List chrome

extension View {
    @ViewBuilder
    func shellSwipeAddToMyTrains(isSaved: Bool, onAdd: @escaping () -> Void) -> some View {
        swipeActions(edge: .trailing, allowsFullSwipe: !isSaved) {
            if !isSaved {
                Button(action: onAdd) {
                    Label("My Trains", systemImage: "star.fill")
                }
                .tint(ShellTheme.accent)
            }
        }
    }

    func shellScheduleListRowChrome() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(ShellTheme.sheetBackground)
            .listRowSeparatorTint(ShellTheme.cardBorder)
            .alignmentGuide(.listRowSeparatorLeading) { _ in
                ShellTripListLayout.separatorLeadingInset
            }
    }

    /// Light row on the dark map station sheet; shell light is unchanged.
    @ViewBuilder
    func stationDepartureRowSurface(appearance: StationDetailAppearance) -> some View {
        if appearance == .mapDark {
            environment(\.colorScheme, .light)
                .listRowBackground(ShellTheme.sheetBackground)
        } else {
            self
        }
    }
}
