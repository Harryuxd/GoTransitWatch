//
//  ShellTripScheduleRow.swift
//  Go Transit-Tracker
//
//  Single train list row for Home, My Trips, Union, and discover previews.
//

import SwiftUI
import UIKit

// MARK: - Layout

enum ShellTripListLayout {
    static let countdownWidth: CGFloat = 75
    static let columnSpacing: CGFloat = 14
    static let accentBarWidth: CGFloat = 3.5
    static let accentBarSpacing: CGFloat = 10

    static var separatorLeadingInset: CGFloat {
        ShellTheme.horizontalPadding
    }
}

// MARK: - Loading skeletons

/// Shared neutral shapes for API-backed loading states. The shimmer modifier
/// respects Reduce Motion, so callers only provide the layout they are reserving.
enum ShellSkeleton {
    static func block(
        width: CGFloat? = nil,
        height: CGFloat,
        cornerRadius: CGFloat = 5,
        fill: Color = ShellTheme.fieldBackground
    ) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(fill)
            .frame(width: width, height: height)
    }

    static func capsule(
        width: CGFloat? = nil,
        height: CGFloat,
        fill: Color = ShellTheme.fieldBackground
    ) -> some View {
        Capsule()
            .fill(fill)
            .frame(width: width, height: height)
    }
}

/// Layout-matched placeholder for `ShellTripScheduleRow` boards.
struct ShellScheduleSkeletonRow: View {
    private let fill: Color

    init(fill: Color = ShellTheme.fieldBackground) {
        self.fill = fill
    }

    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(fill)
                .frame(width: ShellTripListLayout.accentBarWidth, height: 106)

            VStack(spacing: 5) {
                ShellSkeleton.block(width: 52, height: 33, cornerRadius: 7, fill: fill)
                ShellSkeleton.block(width: 48, height: 10, cornerRadius: 4, fill: fill)
            }
            .frame(width: ShellTripListLayout.countdownWidth)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    ShellSkeleton.capsule(width: 44, height: 14, fill: fill)
                    ShellSkeleton.block(width: 48, height: 10, cornerRadius: 4, fill: fill)
                }
                ShellSkeleton.block(width: 132, height: 18, fill: fill)
                ShellSkeleton.block(width: 156, height: 11, cornerRadius: 4, fill: fill)
                ShellSkeleton.capsule(width: 105, height: 24, fill: fill)
            }

            Spacer(minLength: 0)

            ShellSkeleton.block(width: 44, height: 11, cornerRadius: 4, fill: fill)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 12)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading schedule")
        .shimmering()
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

    /// Combine saved vehicle legs without repeating the shared transfer stop.
    static func savedJourneyStopItems(
        legs: [GoViewModel.JourneyLeg], timeFormat: AppSettings.TimeFormat, now: Date
    ) -> [ShellStopItem] {
        var stops: [(code: String, name: String, date: Date?)] = []
        func append(_ code: String?, _ name: String?, _ date: Date?) {
            guard let code, !code.isEmpty, stops.last?.code != code else { return }
            stops.append((code, name ?? RouteStopsProvider.name(forStopCode: code), date))
        }
        for leg in legs {
            append(leg.boardStopCode, leg.boardStopName, leg.departDate)
            for stop in leg.intermediateStops { append(stop.code, stop.name, stop.time) }
            append(leg.alightStopCode, leg.alightStopName, leg.arriveDate)
        }
        return stops.enumerated().map { index, stop in
            ShellStopItem(id: "\(stop.code)-\(index)", name: stop.name,
                time: stop.date.map { timeString($0, format: timeFormat) }, stopDate: stop.date,
                isEndpoint: index == 0 || index == stops.count - 1,
                apiPassed: stop.date.map { $0 <= now } ?? false)
        }
    }

    /// Colors each stop by the leg that serves it, so the spine blends from one
    /// line or route color to the next where the journey changes vehicle.
    /// Stop items carry their code as the id prefix (`code-…`).
    static func tinted(_ items: [ShellStopItem], legs: [GoViewModel.JourneyLeg]?) -> [ShellStopItem] {
        guard let legs, legs.count > 1, !items.isEmpty else { return items }
        let legCodes = legs.map { leg in
            ([leg.boardStopCode] + leg.intermediateStops.map(\.code) + [leg.alightStopCode]).compactMap { $0 }
        }
        var current = 0
        return items.map { item in
            let code = String(item.id.prefix { $0 != "-" })
            if !legCodes[current].contains(code),
               let later = legCodes.indices.first(where: { $0 > current && legCodes[$0].contains(code) }) {
                current = later
            }
            var tinted = item
            tinted.tint = ShellTripLineColor.fill(for: legs[current])
            if current + 1 < legs.count, legs[current].alightStopCode == code {
                tinted.isTransfer = legs[current + 1].boardStopCode == code
                current += 1
            }
            return tinted
        }
    }

    static func stopsSummary(
        stopCodes: [String]?,
        lineCode: String?,
        from: GOStation,
        to: GOStation,
        isExpress: Bool
    ) -> String? {
        // Line geometry is not a stopping pattern: trains can skip stations even
        // when Journey does not mark them express. Endpoint-only saved payloads
        // are incomplete, so wait for the detailed timetable before counting.
        let codes = (stopCodes ?? []).filter { !$0.isEmpty }
        guard codes.count > 2 || (isExpress && codes.count >= 2) else {
            return isExpress ? nil : "Stops"
        }
        return PassengerStopCount.label(PassengerStopCount.total(in: codes))
    }

    static func stopsSummary(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> String? {
        let timelineCodes = trip.timelineStops?.filter { !$0.isNotStopping }.map(\.code).filter { !$0.isEmpty }
        if let timeline = trip.timelineStops, timeline.count >= 2 {
            return PassengerStopCount.label(PassengerStopCount.total(in: timeline, excluding: { $0.isNotStopping }))
        }
        return stopsSummary(
            stopCodes: timelineCodes,
            lineCode: trip.lineCode,
            from: from,
            to: to,
            isExpress: trip.isExpress
        )
    }

    static func resolvedStopsSummary(loadedStops: [ShellStopItem]?, fallback: String?) -> String? {
        guard let loadedStops, loadedStops.count >= 2 else { return fallback }
        return PassengerStopCount.label(PassengerStopCount.total(in: loadedStops, excluding: { $0.isNotStopping }))
    }

    static func canExpandStops(
        stopCodes: [String]?,
        lineCode: String?,
        from: GOStation,
        to: GOStation,
        isExpress: Bool
    ) -> Bool {
        // Express services can have intermediate stops, but corridor geometry
        // must not stand in for their actual stopping pattern.
        if isExpress { return (stopCodes ?? []).filter { !$0.isEmpty }.count > 2 }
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
        if let legs = trip.journeyLegs, !legs.isEmpty, (legs.count > 1 || !legs[0].intermediateStops.isEmpty) {
            let items = savedJourneyStopItems(legs: legs, timeFormat: timeFormat, now: now)
            if !items.isEmpty { return items }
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
            apiPassed: stop.isPassed,
            isNotStopping: stop.isNotStopping
        )
    }

    static func timeString(_ date: Date, format: AppSettings.TimeFormat) -> String {
        timeFormatters[format, default: makeTimeFormatter(format)].string(from: date)
    }

    /// One per format: rows label every stop on each render, and building a formatter costs far
    /// more than using one. Never mutate them.
    private static let timeFormatters: [AppSettings.TimeFormat: DateFormatter] = Dictionary(
        uniqueKeysWithValues: AppSettings.TimeFormat.allCases.map { ($0, makeTimeFormatter($0)) }
    )

    private static func makeTimeFormatter(_ format: AppSettings.TimeFormat) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = format.dateFormat
        return formatter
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
    var tripDateText: String? = nil
    let statusColor: Color
    let timeColor: Color
    var isCompleted: Bool = false
    var hasDeparted: Bool = false
    var isExpress: Bool = false
    var endsAtLabel: String?
    var stopsSummary: String?
    /// Bus/mixed composition, e.g. "Bus + Train" or "2 buses" (nil for direct trains).
    var legCompositionLabel: String? = nil
    /// Transfer summary under the title, e.g. "Transfer at Bramalea GO" or "Direct".
    var transferDetailLabel: String? = nil
    /// Wheelchair-accessible service glyph (from Journey `Accessible`).
    var isAccessible: Bool = false
    /// e.g. "Train ~20 min faster" shown on slower bus/mixed cards (Maps-style).
    var fasterAlternativeLabel: String? = nil
    var canExpandStops: Bool = false
    var isBus: Bool = false
    var showsPendingBusZone: Bool = false
    var showsTransferCount: Bool = false
    @Binding var isExpanded: Bool
    let stopItems: [ShellStopItem]
    var loadedStopItems: [ShellStopItem]?
    var onExpandTask: (() async -> Void)?
    var journeyLegs: [GoViewModel.JourneyLeg]? = nil
    var fareDual: RouteFareDual? = nil
    var now: Date = Date()
    let onTap: () -> Void

    private var lineColor: Color {
        isBus ? GOBusRouteColor.fill(for: lineCode) : ShellTripLineColor.fill(for: lineCode)
    }

    private var legColors: [Color] {
        guard let journeyLegs, journeyLegs.count > 1 else { return [] }
        return journeyLegs.map { ShellTripLineColor.fill(for: $0) }
    }

    /// Multi-leg rows blend leg colors top to bottom, like their stop spine.
    private var accentBarFill: AnyShapeStyle {
        if isCompleted { return AnyShapeStyle(ShellTheme.cardBorder) }
        guard legColors.count > 1 else { return AnyShapeStyle(lineColor) }
        return AnyShapeStyle(LinearGradient(colors: legColors, startPoint: .top, endPoint: .bottom))
    }

    private var usesBusStyleTimesRow: Bool {
        isBus || fromCode.allSatisfy(\.isNumber) || toCode.allSatisfy(\.isNumber)
    }

    private var durationText: String? {
        let totalMinutes = Int(arriveDate.timeIntervalSince(departDate) / 60)
        guard totalMinutes > 0 else { return nil }
        if totalMinutes > 24 * 60 {
            let days = totalMinutes / (24 * 60)
            return "\(days) \(days == 1 ? "day" : "days")"
        }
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

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                // Leading line/route color bar (GO Transit design parity). Completed
                // trips dim to a neutral grey so an arrived row reads as "done".
                RoundedRectangle(cornerRadius: 2)
                    .fill(accentBarFill)
                    .frame(width: ShellTripListLayout.accentBarWidth)
                    .padding(.vertical, 2)
                    .padding(.trailing, ShellTripListLayout.accentBarSpacing)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: ShellTripListLayout.columnSpacing) {
                        VStack(spacing: 8) {
                            ShellTripListCountdownColumn(
                                departure: countdownDate ?? departDate,
                                now: now,
                                isCompleted: isCompleted,
                                hasDeparted: hasDeparted
                            )
                        }
                        .frame(width: ShellTripListLayout.countdownWidth)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Group {
                                    if isBus {
                                        JourneyBusRouteBadge(number: lineCode, size: 34)
                                    } else {
                                        GOLineBadge(lineCode: lineCode)
                                    }
                                }
                                .saturation(isCompleted ? 0 : 1)
                                .opacity(isCompleted ? 0.65 : 1)
                                ShellTripListStopsControl(
                                    text: ShellTripListStopData.resolvedStopsSummary(loadedStops: loadedStopItems, fallback: stopsSummary),
                                    isExpress: isExpress,
                                    canExpand: canExpandStops,
                                    isExpanded: isExpanded,
                                    onToggle: {
                                        withAnimation(.easeInOut(duration: 0.28)) { isExpanded.toggle() }
                                    }
                                )
                                if usesBusStyleTimesRow, isAccessible {
                                    ShellAccessibleBadge(isMuted: isCompleted)
                                }
                                Spacer(minLength: 4)
                                if tripDateText != nil || !statusText.isEmpty {
                                VStack(alignment: .trailing, spacing: 2) {
                                    if let tripDateText {
                                        Text(tripDateText)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(ShellTheme.secondaryText)
                                            .lineLimit(1)
                                    }
                                    Text(statusText)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(statusColor)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                    if let statusSubtext {
                                        Text(statusSubtext)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(ShellTheme.tertiaryText)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                    }
                                }
                                }
                            }

                            Text(title)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(isCompleted ? ShellTheme.tertiaryText : ShellTheme.primaryText)
                                .fixedSize(horizontal: false, vertical: true)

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

                            if let legs = journeyLegs, legs.count > 1 {
                                ShellTripTransferChips(legs: legs, isCompleted: isCompleted, showsCount: showsTransferCount)
                            } else if let transferDetailLabel, transferDetailLabel != "Direct Trip" {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.triangle.swap")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(transferDetailLabel)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                }
                                .foregroundStyle(ShellTheme.secondaryText)
                                .accessibilityLabel(transferDetailLabel)
                            }

                            if let fasterAlternativeLabel {
                                HStack(spacing: 5) {
                                    Image(systemName: "tram.fill")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(fasterAlternativeLabel)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                }
                                .foregroundStyle(ShellTheme.accent)
                                .accessibilityLabel(fasterAlternativeLabel)
                            }

                            ShellTripEndpointTimesRow(
                                fromCode: fromCode,
                                fromTime: departDate,
                                toCode: toCode,
                                toTime: arriveDate,
                                timeColor: timeColor,
                                isBus: isBus,
                                duration: durationText,
                                platformText: platformText,
                                isAccessible: isAccessible,
                                showsPendingBusZone: showsPendingBusZone,
                                isMuted: isCompleted
                            )
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 16)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)

            if isExpanded, canExpandStops {
                ShellStopSpine(
                    stops: ShellTripListStopData.tinted(loadedStopItems ?? stopItems, legs: journeyLegs),
                    lineColor: lineColor,
                    now: now
                )
                .padding(.leading, ShellTheme.horizontalPadding + ShellTripListLayout.accentBarWidth + ShellTripListLayout.accentBarSpacing + ShellTripListLayout.countdownWidth + ShellTripListLayout.columnSpacing)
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

/// Compact pill on bus/mixed rows conveying the itinerary composition (e.g. "Bus + Train").
struct ShellLegCompositionTag: View {
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.triangle.swap")
                .font(.system(size: 11, weight: .bold))
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(ShellTheme.secondaryText)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(ShellTheme.fieldBackground))
        .accessibilityLabel(text)
    }
}

struct ShellTripListStopsControl: View {
    let text: String?
    var isExpress: Bool = false
    let canExpand: Bool
    let isExpanded: Bool
    let onToggle: () -> Void

    /// Narrow rows (trip details' other trains) drop the word and keep the lightning
    /// rather than truncating "Express" to "Ex…".
    private var expressContent: some View {
        ViewThatFits(in: .horizontal) {
            expressLabel(showsWord: true)
            expressLabel(showsWord: false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Express", text].compactMap { $0 }.joined(separator: ", "))
    }

    private func expressLabel(showsWord: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "bolt.fill").font(.system(size: 11, weight: .bold))
            if showsWord { Text("Express").font(.system(size: 12, weight: .semibold)) }
            if let text { Text("· \(text)").font(.system(size: 12, weight: .medium)) }
            if canExpand {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
        }
        .foregroundStyle(ShellTheme.express)
        .lineLimit(1)
    }

    var body: some View {
        if isExpress {
            if canExpand {
                Button(action: onToggle) { expressContent }
                    .buttonStyle(.plain)
            } else {
                expressContent
            }
        } else if let text {
            if canExpand {
                Button(action: onToggle) {
                    HStack(spacing: 3) {
                        Text("· \(text)")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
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

private struct ShellSelectedTripIDKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    /// The trip whose details are open, so its row can stay highlighted beside them.
    var shellSelectedTripID: String? {
        get { self[ShellSelectedTripIDKey.self] }
        set { self[ShellSelectedTripIDKey.self] = newValue }
    }
}

struct ShellTripScheduleRow: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.shellSelectedTripID) private var selectedTripID

    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    var titleStyle: ShellTripRowTitleStyle = .corridor
    /// Full destination when the station short name would hide where a bus is going.
    var titleText: String? = nil
    /// Fastest pure-train travel time on the corridor (for the "train is faster" hint).
    var fastestTrainMinutes: Int? = nil
    var fareDual: RouteFareDual? = nil
    var now: Date = Date()
    /// Free riders see the platform for the next train only; the list sets this on that row.
    var unlocksPlatform: Bool = false
    var limitsTerminusToDirectTrips = false
    var showsAccessibilityBadge = true
    var showsPendingBusZone = false
    /// "2 transfers" instead of "Transfers:" before the transfer chips.
    var showsTransferCount = false
    let onTap: () -> Void

    @State private var isExpanded = false
    @State private var loadedStopItems: [ShellStopItem]?

    private var rowTitle: String {
        if let titleText, !titleText.isEmpty { return titleText }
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

    private var isBusRow: Bool {
        (trip.journeyLegs?.first?.mode ?? trip.mode) == .bus
    }

    private var involvesBus: Bool {
        trip.mode == .bus || trip.isMixedMode
    }

    /// "Train ~N min faster" when this is a bus/mixed trip meaningfully slower than
    /// the fastest train on the corridor (Maps-style faster-alternative nudge).
    private var fasterTrainLabel: String? {
        guard involvesBus, let trainMinutes = fastestTrainMinutes else { return nil }
        let tripMinutes = max(1, Int(trip.arrivalDate.timeIntervalSince(trip.departDate) / 60))
        let delta = tripMinutes - trainMinutes
        guard delta >= 15 else { return nil }
        return String(localized: "Train ~\(delta) min faster")
    }

    /// Planner-parity transfer summary shown on bus/mixed cards when there are transfers.
    /// Identify direct bus service as well as transfers, matching the GO planner.
    private var transferDetailLabel: String? {
        guard involvesBus else { return nil }
        guard let legs = trip.journeyLegs, legs.count > 1 else { return String(localized: "Direct Trip") }
        let transfers = legs.count - 1
        if transfers == 1, let point = legs.first?.alightStopName, !point.isEmpty {
            return String(localized: "Transfer at \(point)")
        }
        return String(localized: "\(transfers) transfers")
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
            platformText: ProFeatureGate.platformChipRawText(
                platform: trip.platform,
                likelyPlatform: trip.likelyPlatformToken,
                hasPlatformAccess: unlocksPlatform || ProFeatureGate.hasPlatformAccess(entitlementManager),
                route: ProFeatureGate.RouteContext(
                    fromStop: from.stopCode,
                    toStop: to.stopCode,
                    lineCode: trip.lineCode,
                    destination: to.stopCode
                )
            ),
            statusText: delayStatusPresentation.primary,
            statusSubtext: delayStatusPresentation.secondary,
            statusColor: statusColor,
            timeColor: timeColor,
            isCompleted: isArrivalBoard ? trip.arrivalDate <= now : false,
            hasDeparted: hasDepartedOrArrived,
            isExpress: trip.isExpress,
            endsAtLabel: limitsTerminusToDirectTrips && trip.transferCount > 0
                ? nil : TripCorridorTerminus.endsAtLabel(trip: trip, from: from, to: to),
            stopsSummary: ShellTripListStopData.stopsSummary(trip: trip, from: from, to: to),
            legCompositionLabel: trip.transferCount > 0 ? trip.legCompositionLabel : nil,
            transferDetailLabel: transferDetailLabel,
            isAccessible: showsAccessibilityBadge && trip.isAccessible,
            fasterAlternativeLabel: fasterTrainLabel,
            canExpandStops: (loadedStopItems?.count ?? 0) > 2 || ShellTripListStopData.canExpandStops(trip: trip, from: from, to: to),
            isBus: isBusRow,
            showsPendingBusZone: showsPendingBusZone,
            showsTransferCount: showsTransferCount,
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
            journeyLegs: trip.journeyLegs,
            fareDual: fareDual,
            now: now,
            onTap: onTap
        )
        // Stays light grey while this trip's details are open, to show what was picked.
        .background(selectedTripID == trip.id ? Color(uiColor: .systemGray6) : Color.clear)
        .animation(.easeInOut(duration: 0.2), value: selectedTripID == trip.id)
        .task(id: "\(trip.id)|\(from.stopCode)|\(to.stopCode)") {
            loadedStopItems = nil
            // The live board can omit the stopping pattern. Resolve visible rows
            // immediately only when `timelineStops` does not already carry the intermediate stops.
            if trip.transferCount == 0,
               trip.mode == .train,
               (trip.timelineStops?.count ?? 0) <= 2 {
                await loadDetailedStops()
            }
        }
    }

    var delayStatusPresentation: (primary: String, secondary: String?) {
        switch trip.status {
        case .delayed:
            guard let detail = trip.statusDetail?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !detail.isEmpty else {
                return (String(localized: "Delayed", comment: "Departure status: delayed"), nil)
            }
            let wasMarker = " · was "
            let rawDelay: String
            if let range = detail.range(of: wasMarker) {
                rawDelay = String(detail[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            } else {
                rawDelay = detail
            }
            let normalizedDelay = Self.normalizeDelayText(rawDelay)
            let primary = normalizedDelay.isEmpty
                ? String(localized: "Delayed", comment: "Departure status: delayed")
                : String(localized: "Delayed \(normalizedDelay)", comment: "Departure status with the delay, e.g. 'Delayed 5 min'")
            return (primary, nil)
        case .cancelled:
            return (String(localized: "Cancelled", comment: "Departure status: cancelled"), nil)
        case .departed:
            return (String(localized: "Departed", comment: "Departure status: departed"), nil)
        case .boarding:
            return (String(localized: "Boarding", comment: "Departure status: boarding"), nil)
        case .early:
            if let detail = trip.statusDetail, !detail.isEmpty {
                let normalized = Self.normalizeDelayText(detail)
                return (String(localized: "Early \(normalized)", comment: "Departure status with how early, e.g. 'Early 2 min'"), nil)
            }
            return (String(localized: "Early", comment: "Departure status: early"), nil)
        case .trackingUnavailable:
            return ("", nil)
        default:
            return (String(localized: "On Time", comment: "Departure status: on schedule"), nil)
        }
    }

    static func normalizeDelayText(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("delayed") {
            text = String(text.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        }
        if text.hasSuffix("m") && !text.lowercased().hasSuffix("pm") && !text.lowercased().hasSuffix("am") {
            let num = text.dropLast().trimmingCharacters(in: .whitespaces)
            return "\(num) min"
        }
        if text.hasSuffix("min") || text.hasSuffix("mins") {
            if let range = text.range(of: "min", options: .backwards) {
                let prefix = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let suffix = String(text[range.lowerBound...])
                if !prefix.isEmpty {
                    return "\(prefix) \(suffix)"
                }
            }
            return text
        }
        if text.lowercased().hasSuffix(" min delay") || text.lowercased().hasSuffix(" min late") {
            let num = text.components(separatedBy: " ").first ?? text
            return "\(num) min"
        }
        let digits = text.trimmingCharacters(in: CharacterSet(charactersIn: "+- "))
        if Int(digits) != nil {
            return "\(text) min"
        }
        return text
    }

    var statusColor: Color {
        switch trip.status {
        case .delayed, .cancelled: return ShellTheme.late
        case .departed, .trackingUnavailable: return ShellTheme.tertiaryText
        case .boarding: return ShellTheme.onTime
        default: return ShellTheme.onTime
        }
    }

    var timeColor: Color {
        return OriginBoardingState.shouldSurfaceDelayUI(
            statusLabel: trip.status.label,
            statusDetail: trip.statusDetail
        ) ? ShellTheme.late : ShellTheme.onTime
    }

    @MainActor
    private func loadDetailedStops() async {
        // Multi-leg / bus itineraries already carry a full combined spine in
        // `timelineStops`; fetching a single trip number would drop the other legs.
        guard trip.transferCount == 0, trip.mode == .train else { return }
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
        guard !Task.isCancelled, !viewModel.stops.isEmpty else { return }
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

// MARK: - Saved trip row (My Trips)

struct ShellTripReminderRow: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager

    let payload: TripReminderPayload
    let now: Date
    let isActive: Bool
    /// Past trips open collapsed (rider taps to expand stops); Current stays expanded.
    var startsExpanded: Bool = true
    var showsTripDate: Bool = false
    let onTap: () -> Void

    @State private var isExpanded: Bool
    @State private var loadedStopItems: [ShellStopItem]?

    init(
        payload: TripReminderPayload,
        now: Date,
        isActive: Bool,
        startsExpanded: Bool = true,
        showsTripDate: Bool = false,
        onTap: @escaping () -> Void
    ) {
        self.payload = payload
        self.now = now
        self.isActive = isActive
        self.startsExpanded = startsExpanded
        self.showsTripDate = showsTripDate
        self.onTap = onTap
        _isExpanded = State(initialValue: startsExpanded)
    }

    var body: some View {
        // Trips that end at/after midnight can be stored with an arrival that sorts
        // before departure (e.g. a 10:00 PM → 12:00 AM bus). Reconcile the arrival so
        // the "en route" window is correct — otherwise an in-progress trip wrongly
        // falls through to a "N min AGO" countdown.
        let effectiveArrival = payload.arrivalDate > payload.departureDate
            ? payload.arrivalDate
            : TransitDateParser.reconcileCorridorTravelDates(
                departure: payload.departureDate,
                arrival: payload.arrivalDate
            ).arrival
        // Flip to the greyed "Arrived" state once the live feed reports arrival OR the
        // scheduled arrival simply passes (a saved trip may not be actively polled at
        // the exact moment it arrives).
        let completed = SavedJourneyLifecycle.hasArrived(payload: payload, legCount: savedJourneyLegs.count, now: now)
        let hasDeparted = !completed && DepartureStatus(fromString: payload.statusLabel) != .cancelled
            && payload.departureDate <= now && now < effectiveArrival
        let delayed = isDelayed
        let timeColor: Color = completed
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
            platformText: payload.platformText,
            statusText: statusText(completed: completed),
            tripDateText: showsTripDate ? pastTripDateText : nil,
            statusColor: statusColor(completed: completed, isActive: isActive),
            timeColor: timeColor,
            isCompleted: completed,
            hasDeparted: hasDeparted,
            isExpress: payload.isExpress,
            endsAtLabel: TripCorridorTerminus.endsAtLabel(
                trip: ShellTripFactory.goTrip(from: payload, now: now),
                from: fromStation,
                to: toStation
            ),
            stopsSummary: ShellTripListStopData.stopsSummary(
                stopCodes: payload.stopCodes,
                lineCode: payload.lineCode,
                from: fromStation,
                to: toStation,
                isExpress: payload.isExpress
            ),
            legCompositionLabel: savedJourneyLegs.count > 1 ? ShellTripFactory.goTrip(from: payload).legCompositionLabel : nil,
            transferDetailLabel: savedTransferDetail,
            canExpandStops: (loadedStopItems?.count ?? 0) >= 2 || payload.resolvedStopCodes.count >= 2,
            isBus: payload.mode.lowercased() == "bus",
            isExpanded: $isExpanded,
            stopItems: placeholderItems,
            loadedStopItems: loadedStopItems,
            onExpandTask: { await loadDetailedStops() },
            journeyLegs: savedJourneyLegs.isEmpty ? nil : savedJourneyLegs,
            now: now,
            onTap: onTap
        )
        .saturation(completed ? 0 : 1)
        .task(id: payload.id) {
            await loadDetailedStops()
        }
        .onChange(of: payload) { _, _ in
            guard isExpanded, isActive else { return }
            Task { await reloadDetailedStops() }
        }
    }

    private var pastTripDateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: payload.departureDate)
    }

    private var savedJourneyLegs: [GoViewModel.JourneyLeg] {
        BusJourneyLegStore.shared.legs(forID: payload.id) ?? []
    }

    private var savedTransferDetail: String? {
        guard let legs = BusJourneyLegStore.shared.legs(forID: payload.id), !legs.isEmpty else { return nil }
        if legs.count == 1 { return legs[0].mode == .bus ? String(localized: "Direct Trip") : nil }
        if legs.count == 2, let point = legs[0].alightStopName { return String(localized: "Transfer at \(point)") }
        return String(localized: "\(legs.count - 1) transfers")
    }

    private var routeTitle: String {
        "\(GOStation.compactGlanceStationName(payload.fromName)) – \(GOStation.compactGlanceStationName(payload.toName))"
    }

    private var isDelayed: Bool {
        OriginBoardingState.shouldSurfaceDelayUI(
            statusLabel: payload.statusLabel,
            statusDetail: payload.statusDetail
        )
    }

    private func statusText(completed: Bool) -> String {
        let label = payload.statusLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if label.localizedCaseInsensitiveContains("unavailable")
            || DepartureStatus(fromString: label) == .trackingUnavailable {
            return ""
        }
        // The left column already shows the "ARRIVED" badge, so don't repeat an
        // "Arrived" label on the right of a completed row.
        if completed { return "" }
        switch DepartureStatus(fromString: label) {
        case .cancelled: return String(localized: "Cancelled")
        case .delayed: return String(localized: "Delayed")
        case .early: return String(localized: "Early")
        default: return ""
        }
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
        if let legs = BusJourneyLegStore.shared.legs(forID: payload.id),
           !legs.isEmpty,
           (legs.count > 1 || !legs[0].intermediateStops.isEmpty) {
            let items = ShellTripListStopData.savedJourneyStopItems(legs: legs, timeFormat: settings.timeFormat, now: now)
            if !items.isEmpty { return items }
        }
        let codes = payload.isExpress ? payload.resolvedStopCodes : ShellTripListStopData.effectiveStopCodes(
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
                name: station?.displayName ?? GOStopSearchCatalog.shared.entry(forCode: code)?.name ?? code,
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
        if payload.mode.lowercased() == "bus" {
            await LiveActivityTripUpdater.hydrateBusLegsIfNeeded(payload: payload)
        }
        if let legs = BusJourneyLegStore.shared.legs(forID: payload.id),
           !legs.isEmpty,
           (legs.count > 1 || !legs[0].intermediateStops.isEmpty) {
            let items = ShellTripListStopData.savedJourneyStopItems(legs: legs, timeFormat: settings.timeFormat, now: now)
            if !items.isEmpty { loadedStopItems = items; return }
        }
        guard NetworkMonitor.shared.isConnected, force || loadedStopItems == nil,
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

/// Transfer stop names and onward vehicles, shared by the schedule and Search tiles.
struct ShellTripTransferChips: View {
    @Environment(\.usesSearchBusBadgeColors) private var usesSearchBusBadgeColors

    let legs: [GoViewModel.JourneyLeg]
    var isCompleted = false
    var showsCount = false

    private var countLabel: String {
        guard showsCount else { return String(localized: "Transfers:") }
        let count = max(0, legs.count - 1)
        return count == 1 ? String(localized: "1 transfer") : String(localized: "\(count) transfers")
    }


    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(countLabel)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(showsCount ? ShellTheme.primaryText : ShellTheme.tertiaryText)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(legs.dropFirst().enumerated()), id: \.offset) { index, leg in
                        HStack(spacing: 6) {
                            if let code = leg.lineCode, !code.isEmpty {
                                // 2-char codes (train lines, most bus numbers) keep the
                                // round badge — a 20x20 square frame on a Capsule already
                                // renders as a perfect circle. Longer codes (e.g. "40C")
                                // would get clipped in a fixed circle, so let the capsule
                                // widen with padding instead of truncating.
                                let ink: Color = leg.mode == .bus
                                    ? (usesSearchBusBadgeColors ? BusRouteTint.searchInk(code) : BusRouteTint.onFill(code))
                                    : .white
                                Text(code)
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                    .frame(minWidth: 20, minHeight: 20)
                                    .padding(.horizontal, code.count > 2 ? 5 : 0)
                                    .background(
                                        leg.mode == .train
                                            ? (GOLine.find(code: code)?.displayColor ?? Color("TransitGreen"))
                                            : (usesSearchBusBadgeColors ? BusRouteTint.searchFill(code) : GOBusRouteColor.fill(for: code)),
                                        in: Capsule()
                                    )
                            }

                            if let transferStation = leg.boardStopName ?? leg.alightStopName, !transferStation.isEmpty {
                                Text(transferStation)
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                    .foregroundStyle(isCompleted ? ShellTheme.tertiaryText : ShellTheme.primaryText)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.leading, 3)
                        .padding(.trailing, 8)
                        .padding(.vertical, 3)
                        .background {
                            Capsule()
                                .fill(Color.clear)
                        }
                        .overlay {
                            Capsule()
                                .strokeBorder(ShellTheme.cardBorder, lineWidth: 1)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - List chrome

enum ShellTripLineColor {
    /// A journey leg's color: its bus route's or train line's.
    static func fill(for leg: GoViewModel.JourneyLeg) -> Color {
        if leg.mode == .bus { return GOBusRouteColor.fill(for: leg.lineCode ?? "") }
        return fill(for: leg.lineCode ?? "")
    }

    /// Train line colour, UP blue, or the bus route's colour.
    static func fill(for lineCode: String) -> Color {
        if lineCode.uppercased() == UPExpressBrand.routeID {
            return Color.upBlue
        }
        if let gol = GOLine.find(code: lineCode) {
            return gol.displayColor
        }
        if !lineCode.isEmpty {
            return GOBusRouteColor.fill(for: lineCode)
        }
        return Color("TransitGreen")
    }
}

extension View {
    /// Trailing swipe: Add (full swipe, hidden once saved) and Share in the trip's line colour.
    @ViewBuilder
    func shellSwipeAddToMyTrains(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation,
        isSaved: Bool,
        onAdd: @escaping () -> Void
    ) -> some View {
        modifier(ShellSwipeAddToMyTrains(trip: trip, from: from, to: to, isSaved: isSaved, onAdd: onAdd))
    }

    func shellScheduleListRowChrome() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(ShellTheme.sheetBackground)
            .listRowSeparatorTint(ShellTheme.cardBorder)
            .alignmentGuide(.listRowSeparatorLeading) { _ in
                ShellTripListLayout.separatorLeadingInset
            }
            .alignmentGuide(.listRowSeparatorTrailing) { dimensions in
                dimensions.width - ShellTheme.horizontalPadding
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

private struct ShellSwipeAddToMyTrains: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    let isSaved: Bool
    let onAdd: () -> Void

    private var plusImage: UIImage? {
        let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        let ink = UIColor(named: "ThemeOnAccent")?.resolvedColor(with: traits) ?? .label
        // Native swipe actions can replace a template symbol's foreground with
        // white. Original rendering preserves our accent contrast ink.
        return UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .bold))?
            .withTintColor(ink, renderingMode: .alwaysOriginal)
    }

    func body(content: Content) -> some View {
        content.swipeActions(edge: .trailing, allowsFullSwipe: !isSaved) {
            if !isSaved {
                Button(action: onAdd) {
                    Label {
                        Text("Add")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.contrastTextOnLime)
                    } icon: {
                        if let plusImage {
                            Image(uiImage: plusImage)
                                .renderingMode(.original)
                        } else {
                            Image(systemName: "plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color.contrastTextOnLime)
                        }
                    }
                }
                .tint(Color.lime)
                .foregroundStyle(Color.contrastTextOnLime)
            }
            TripShareButton(trip: trip, from: from, to: to, depart: trip.departDate, arrive: trip.arrivalDate) {
                Label("Share trip", systemImage: "square.and.arrow.up")
            }
            .tint(ShellTripLineColor.fill(for: trip.lineCode ?? ""))
        }
    }

}
