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
    /// Show only the origin station (used for arrival boards, e.g. Union arrivals).
    case originOnly
}

// MARK: - Stop helpers (GoTrip rows)

enum ShellTripListStopData {
    /// Metrolinx schedule line codes (e.g. `GT`) vs app catalog codes (`KI`).
    static func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    static func corridorStations(lineCode: String, from: GOStation, to: GOStation) -> [GOStation] {
        let stations = GOStation.stations(forLine: normalizedLineCode(lineCode))
        guard let fromIndex = stations.firstIndex(where: { $0.stopCode == from.stopCode }),
              let toIndex = stations.firstIndex(where: { $0.stopCode == to.stopCode }) else {
            return []
        }
        if fromIndex <= toIndex {
            return Array(stations[fromIndex...toIndex])
        }
        return Array(stations[toIndex...fromIndex].reversed())
    }

    /// Authoritative ordered corridor codes for list rows — schedule spine when known, else line geometry.
    static func effectiveStopCodes(
        stopCodes: [String]?,
        lineCode: String?,
        from: GOStation,
        to: GOStation
    ) -> [String] {
        let trimmed = (stopCodes ?? []).filter { !$0.isEmpty }
        if trimmed.count > 2 { return trimmed }

        let corridor = corridorStations(lineCode: lineCode ?? "", from: from, to: to).map(\.stopCode)
        if corridor.count >= 2 { return corridor }
        if trimmed.count >= 2 { return trimmed }
        return [from.stopCode, to.stopCode]
    }

    static func stopsSummary(
        stopCodes: [String]?,
        lineCode: String?,
        from: GOStation,
        to: GOStation,
        isExpress: Bool
    ) -> String? {
        if isExpress { return "Express" }
        let codes = effectiveStopCodes(stopCodes: stopCodes, lineCode: lineCode, from: from, to: to)
        guard codes.count >= 2 else { return nil }
        let intermediate = codes.count - 2
        return intermediate <= 0 ? "Nonstop" : "\(intermediate) stop\(intermediate == 1 ? "" : "s")"
    }

    static func stopsSummary(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> String? {
        let timelineCodes = trip.timelineStops?.map(\.code).filter { !$0.isEmpty }
        return stopsSummary(
            stopCodes: timelineCodes,
            lineCode: trip.lineCode,
            from: from,
            to: to,
            isExpress: trip.isExpress
        )
    }

    static func canExpandStops(
        stopCodes: [String]?,
        lineCode: String?,
        from: GOStation,
        to: GOStation,
        isExpress: Bool
    ) -> Bool {
        if isExpress { return false }
        return effectiveStopCodes(stopCodes: stopCodes, lineCode: lineCode, from: from, to: to).count > 2
    }

    static func canExpandStops(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> Bool {
        let timelineCodes = trip.timelineStops?.map(\.code).filter { !$0.isEmpty }
        return canExpandStops(
            stopCodes: timelineCodes,
            lineCode: trip.lineCode,
            from: from,
            to: to,
            isExpress: trip.isExpress
        )
    }

    static func placeholderStopItems(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation,
        timeFormat: AppSettings.TimeFormat,
        now: Date = Date()
    ) -> [ShellStopItem] {
        if let timeline = trip.timelineStops, !timeline.isEmpty {
            let last = timeline.count - 1
            return timeline.enumerated().map { index, stop in
                item(from: stop, index: index, lastIndex: last, timeFormat: timeFormat)
            }
        }

        let stations = corridorStations(lineCode: trip.lineCode ?? "", from: from, to: to)
        guard stations.count >= 2 else { return [] }
        let last = stations.count - 1
        return stations.enumerated().map { index, station in
            let date: Date? = index == 0
                ? trip.departDate
                : (index == last ? trip.arrivalDate : nil)
            let time = date.map { timeString($0, format: timeFormat) }
            return ShellStopItem(
                id: "\(station.stopCode)-\(index)",
                name: station.displayName,
                time: time,
                stopDate: date,
                isEndpoint: index == 0 || index == last,
                apiPassed: date.map { $0 <= now } ?? false
            )
        }
    }

    static func item(
        from stop: GoViewModel.TimelineStop,
        index: Int,
        lastIndex: Int,
        timeFormat: AppSettings.TimeFormat
    ) -> ShellStopItem {
        ShellStopItem(
            id: stop.id,
            name: stop.name,
            time: timeString(stop.time, format: timeFormat),
            stopDate: stop.time,
            isEndpoint: index == 0 || index == lastIndex,
            apiPassed: stop.isPassed
        )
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
    var countdownDate: Date? = nil
    let platformText: String?
    let statusText: String
    /// Second line under status (e.g. original schedule when delayed).
    var statusSubtext: String? = nil
    let statusColor: Color
    let timeColor: Color
    var isCompleted: Bool = false
    var hasDeparted: Bool = false
    var isExpress: Bool = false
    var endsAtLabel: String?
    var stopsSummary: String?
    var canExpandStops: Bool = false
    @Binding var isExpanded: Bool
    let stopItems: [ShellStopItem]
    var loadedStopItems: [ShellStopItem]?
    var onExpandTask: (() async -> Void)?
    var now: Date = Date()
    let onTap: () -> Void

    private var lineColor: Color {
        if lineCode.uppercased() == UPExpressBrand.routeID {
            return Color.upBlue
        }
        return GOLine.find(code: lineCode)?.displayColor ?? Color("TransitGreen")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: ShellTripListLayout.columnSpacing) {
                ShellTripListCountdownColumn(
                    departure: countdownDate ?? departDate,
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
                            isExpress: isExpress,
                            canExpand: canExpandStops,
                            isExpanded: isExpanded,
                            onToggle: {
                                withAnimation(.easeInOut(duration: 0.28)) { isExpanded.toggle() }
                            }
                        )
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(statusText)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(statusColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            if let statusSubtext {
                                Text(statusSubtext)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(ShellTheme.tertiaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                        }
                    }

                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .minimumScaleFactor(0.85)

                    if let endsAtLabel {
                        HStack(spacing: 5) {
                            Image(systemName: "flag.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text(endsAtLabel)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(ShellTheme.late)
                        .accessibilityLabel(endsAtLabel)
                    }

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
                    lineColor: lineColor,
                    now: now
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
    var isExpress: Bool = false
    let canExpand: Bool
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        if isExpress {
            HStack(spacing: 4) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11, weight: .bold))
                Text("Express")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(ShellTheme.express)
            .lineLimit(1)
            .accessibilityLabel("Express train")
        } else if let text {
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
        case .originOnly:
            return from.routeHeadlineName
        }
    }

    private var isArrivalBoard: Bool {
        titleStyle == .originOnly
    }

    private var countdownDate: Date {
        isArrivalBoard ? trip.arrivalDate : trip.departDate
    }

    private var inServiceFromOrigin: Bool {
        trip.departDate <= now && trip.arrivalDate > now && trip.status != .cancelled
    }

    private var hasDepartedOrArrived: Bool {
        if isArrivalBoard {
            return trip.arrivalDate <= now
        }
        return inServiceFromOrigin
    }

    var body: some View {
        ShellTripListRow(
            lineCode: trip.lineCode ?? "",
            title: rowTitle,
            fromCode: from.stopCode,
            toCode: to.stopCode,
            departDate: trip.departDate,
            arriveDate: trip.arrivalDate,
            countdownDate: countdownDate,
            platformText: ProFeatureGate.platformDetailValue(
                platform: trip.platform ?? StationDefaultPlatforms.defaultPlatform(
                    fromStop: from.stopCode,
                    toStop: to.stopCode,
                    lineCode: trip.lineCode,
                    destination: to.stopCode
                ),
                likelyPlatform: trip.likelyPlatform,
                hasPlatformAccess: ProFeatureGate.hasPlatformAccess(entitlementManager)
            ),
            statusText: delayStatusPresentation.primary,
            statusSubtext: delayStatusPresentation.secondary,
            statusColor: statusColor,
            timeColor: timeColor,
            isCompleted: isArrivalBoard ? trip.arrivalDate <= now : false,
            hasDeparted: hasDepartedOrArrived,
            isExpress: trip.isExpress,
            endsAtLabel: TripCorridorTerminus.endsAtLabel(trip: trip, from: from, to: to),
            stopsSummary: ShellTripListStopData.stopsSummary(trip: trip, from: from, to: to),
            canExpandStops: ShellTripListStopData.canExpandStops(trip: trip, from: from, to: to),
            isExpanded: $isExpanded,
            stopItems: ShellTripListStopData.placeholderStopItems(
                trip: trip,
                from: from,
                to: to,
                timeFormat: settings.timeFormat,
                now: now
            ),
            loadedStopItems: loadedStopItems,
            onExpandTask: { await loadDetailedStops() },
            now: now,
            onTap: onTap
        )
    }

    private var delayStatusPresentation: (primary: String, secondary: String?) {
        switch trip.status {
        case .delayed:
            guard let detail = trip.statusDetail?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !detail.isEmpty else {
                return ("Delayed", nil)
            }
            let wasMarker = " · was "
            if let range = detail.range(of: wasMarker) {
                let delayPart = String(detail[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let schedPart = String(detail[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                let primary = delayPart.isEmpty ? "Delayed" : "Delayed \(delayPart)"
                let secondary = schedPart.isEmpty ? nil : "Sched \(schedPart)"
                return (primary, secondary)
            }
            return ("Delayed \(detail)", nil)
        case .cancelled:
            return ("Cancelled", nil)
        case .departed:
            return ("Departed", nil)
        case .boarding:
            return ("Boarding", nil)
        case .early:
            if let detail = trip.statusDetail, !detail.isEmpty {
                return ("Early \(detail)", nil)
            }
            return ("Early", nil)
        case .trackingUnavailable:
            return ("Live tracking unavailable", nil)
        default:
            return ("On Time", nil)
        }
    }

    private var statusColor: Color {
        switch trip.status {
        case .delayed, .cancelled: return ShellTheme.late
        case .departed, .trackingUnavailable: return ShellTheme.tertiaryText
        case .boarding: return ShellTheme.onTime
        default: return ShellTheme.onTime
        }
    }

    private var timeColor: Color {
        if trip.status == .trackingUnavailable {
            return ShellTheme.tertiaryText
        }
        return OriginBoardingState.shouldSurfaceDelayUI(
            statusLabel: trip.status.label,
            statusDetail: trip.statusDetail
        ) ? ShellTheme.late : ShellTheme.onTime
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
            ShellTripListStopData.item(
                from: stop,
                index: index,
                lastIndex: last,
                timeFormat: settings.timeFormat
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
        let isUnavailable = payload.statusLabel.localizedCaseInsensitiveContains("unavailable")
            || DepartureStatus(fromString: payload.statusLabel) == .trackingUnavailable
        let completed = !isUnavailable && payload.statusLabel.localizedCaseInsensitiveContains("arrived")
        let hasDeparted = !completed && !isUnavailable && payload.departureDate <= now && now < payload.arrivalDate
        let delayed = isDelayed
        let timeColor: Color = (completed || isUnavailable)
            ? ShellTheme.tertiaryText
            : (delayed ? ShellTheme.late : ShellTheme.onTime)
        let fromStation = GOStation.station(forStopCode: payload.fromCode)
            ?? GOStation(stopCode: payload.fromCode, name: payload.fromName, latitude: 0, longitude: 0, lines: [])
        let toStation = GOStation.station(forStopCode: payload.toCode)
            ?? GOStation(stopCode: payload.toCode, name: payload.toName, latitude: 0, longitude: 0, lines: [])
        let placeholderItems = stopItems(from: payload, from: fromStation, to: toStation, now: now)

        ShellTripListRow(
            lineCode: payload.lineCode ?? "",
            title: routeTitle,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            departDate: payload.departureDate,
            arriveDate: payload.arrivalDate,
            platformText: payload.platformText ?? StationDefaultPlatforms.defaultPlatform(
                fromStop: payload.fromCode,
                toStop: payload.toCode,
                lineCode: payload.lineCode,
                destination: payload.toCode
            ),
            statusText: statusText(completed: completed, isActive: isActive, motionLabel: motionLabel),
            statusColor: statusColor(completed: completed, isActive: isActive),
            timeColor: timeColor,
            isCompleted: completed,
            hasDeparted: hasDeparted,
            isExpress: payload.isExpress,
            stopsSummary: ShellTripListStopData.stopsSummary(
                stopCodes: payload.stopCodes,
                lineCode: payload.lineCode,
                from: fromStation,
                to: toStation,
                isExpress: payload.isExpress
            ),
            canExpandStops: ShellTripListStopData.canExpandStops(
                stopCodes: payload.stopCodes,
                lineCode: payload.lineCode,
                from: fromStation,
                to: toStation,
                isExpress: payload.isExpress
            ),
            isExpanded: $isExpanded,
            stopItems: placeholderItems,
            loadedStopItems: loadedStopItems,
            onExpandTask: { await loadDetailedStops() },
            now: now,
            onTap: onTap
        )
        .onChange(of: payload) { _, _ in
            guard isExpanded, isActive else { return }
            Task { await reloadDetailedStops() }
        }
    }

    private var routeTitle: String {
        payload.routeLabel
            .replacingOccurrences(of: " → ", with: " – ")
            .replacingOccurrences(of: "→", with: "–")
    }

    private var isDelayed: Bool {
        OriginBoardingState.shouldSurfaceDelayUI(
            statusLabel: payload.statusLabel,
            statusDetail: payload.statusDetail
        )
    }

    private func statusText(completed: Bool, isActive: Bool, motionLabel: String?) -> String {
        let label = payload.statusLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if label.localizedCaseInsensitiveContains("unavailable")
            || DepartureStatus(fromString: label) == .trackingUnavailable {
            return DepartureStatus.trackingUnavailable.label
        }
        if completed { return "Arrived" }
        if isActive, let motionLabel, !motionLabel.isEmpty { return motionLabel }
        if isActive { return "Live Activity" }
        if label.isEmpty { return "On Time" }
        if label.lowercased() == "boarding", now < payload.departureDate {
            return OriginBoardingState.departsSecondaryPhrase(until: payload.departureDate, now: now)
        }
        return label
    }

    private func statusColor(completed: Bool, isActive: Bool) -> Color {
        let label = payload.statusLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if label.localizedCaseInsensitiveContains("unavailable")
            || DepartureStatus(fromString: label) == .trackingUnavailable {
            return ShellTheme.tertiaryText
        }
        if completed { return ShellTheme.tertiaryText }
        if isActive { return ShellTheme.accent }
        if isDelayed { return ShellTheme.late }
        return ShellTheme.onTime
    }

    private func stopItems(from payload: TripReminderPayload, from: GOStation, to: GOStation, now: Date) -> [ShellStopItem] {
        let codes = ShellTripListStopData.effectiveStopCodes(
            stopCodes: payload.stopCodes,
            lineCode: payload.lineCode,
            from: from,
            to: to
        )
        let last = codes.count - 1
        return codes.enumerated().map { index, code in
            let station = GOStation.station(forStopCode: code)
            let isEndpoint = index == 0 || index == last
            let date: Date? = index == 0
                ? payload.departureDate
                : (index == last ? payload.arrivalDate : nil)
            let time = date.map { ShellTripListStopData.timeString($0, format: settings.timeFormat) }
            return ShellStopItem(
                id: "\(code)-\(index)",
                name: station?.displayName ?? code,
                time: time,
                stopDate: date,
                isEndpoint: isEndpoint,
                apiPassed: date.map { $0 <= now } ?? false
            )
        }
    }

    @MainActor
    private func reloadDetailedStops() async {
        await loadDetailedStops(force: true)
    }

    @MainActor
    private func loadDetailedStops(force: Bool = false) async {
        guard force || loadedStopItems == nil,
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
            ShellTripListStopData.item(
                from: stop,
                index: index,
                lastIndex: last,
                timeFormat: settings.timeFormat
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
                    Label {
                        Text("Add")
                            .font(.system(size: 13, weight: .semibold))
                    } icon: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 32, height: 32)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay { Circle().stroke(ShellTheme.cardBorder, lineWidth: 1) }
                    }
                }
                .tint(Color(white: 0.94))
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
