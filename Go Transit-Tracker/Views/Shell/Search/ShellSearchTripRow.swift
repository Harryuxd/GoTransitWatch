//
//  ShellSearchTripRow.swift
//  Go Transit-Tracker
//
//  Trial trip rows for the new Search: the shared row's colour bar, countdown and status
//  with "To" and "From" on their own lines. Release builds keep the shared schedule row.
//

import SwiftUI

enum SearchTripRowStyle: String, CaseIterable, Identifiable {
    case blend, routeTile, transfers, current

    static let storageKey = "debug.searchTripRowStyle.v2"
    var id: String { rawValue }
    var showsRouteTile: Bool { self == .routeTile || self == .transfers }

    /// For the debug switcher only.
    var name: String {
        switch self {
        case .blend: "Blend"
        case .routeTile: "Route tile"
        case .transfers: "Transfers"
        case .current: "Current"
        }
    }

    func moved(by offset: Int) -> SearchTripRowStyle {
        let all = Self.allCases
        return all[((all.firstIndex(of: self) ?? 0) + offset + all.count) % all.count]
    }
}

struct ShellSearchTripRow: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.shellSelectedTripID) private var selectedTripID

    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    let now: Date
    let unlocksPlatform: Bool
    let style: SearchTripRowStyle
    var showsTopDivider = false
    let onTap: () -> Void

    private var accentLeadingInset: CGFloat {
        ShellPlacesStyle.endpointMarkerCenter - ShellTripListLayout.accentBarWidth / 2
    }

    private var accentTrailingSpacing: CGFloat {
        max(0, ShellTripListLayout.accentBarSpacing + ShellTheme.horizontalPadding - accentLeadingInset)
    }

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 0) {
                if style != .routeTile {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(accentBar)
                        .frame(width: ShellTripListLayout.accentBarWidth)
                        .padding(.vertical, 2)
                        .padding(.trailing, accentTrailingSpacing)
                }
                ShellTripListCountdownColumn(departure: trip.departDate, now: now)
                    .frame(width: ShellTripListLayout.countdownWidth)
                    .padding(.trailing, ShellTripListLayout.columnSpacing)
                details
            }
            .padding(.leading, style == .routeTile ? ShellTheme.horizontalPadding : accentLeadingInset)
            .padding(.trailing, style.showsRouteTile ? 12 : ShellTheme.horizontalPadding)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, style.showsRouteTile ? Self.tileWidth : 0)
            .fixedSize(horizontal: false, vertical: true)
            // The inset reserves the tile column before measuring the row. The
            // overlay then fills that column without affecting the row's size.
            .overlay(alignment: .trailing) {
                if style.showsRouteTile { routeTile }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(selectedTripID == trip.id ? Color(uiColor: .systemGray6) : Color.clear)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    /// Vehicles, then where to and from, then the clock times.
    private var details: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !usesTransferChips { badges }
            let status = helper.delayStatusPresentation.primary
            if !status.isEmpty, !style.showsRouteTile || !isOnTime {
                Text(verbatim: status)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(helper.statusColor)
                    .lineLimit(1)
            }
            if style != .transfers {
                Text("To \(to.routeHeadlineName)")
                    .font(.body.weight(.bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text("From \(from.routeHeadlineName)")
                    .font(.footnote)
                    .foregroundStyle(ShellTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if usesTransferChips {
                ShellTripTransferChips(legs: legs, isCompleted: trip.arrivalDate <= now, showsCount: true)
            }
            if style.showsRouteTile {
                ShellTripEndpointTimesRow(
                    fromCode: from.stopCode,
                    fromTime: trip.departDate,
                    toCode: to.stopCode,
                    toTime: trip.arrivalDate,
                    timeColor: helper.timeColor,
                    showsPlatform: false,
                    usesEndpointArrows: true
                )
            } else {
                HStack(spacing: 5) {
                    Image(systemName: "clock.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .accessibilityHidden(true)
                    Text(verbatim: "\(clock(trip.departDate)) – \(clock(trip.arrivalDate))")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(helper.timeColor)
                .lineLimit(1)
            }
            if trip.transferCount == 0, let ends = TripCorridorTerminus.endsAtLabel(trip: trip, from: from, to: to) {
                Label(ends, systemImage: "flag.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ShellTheme.late)
            }
            if !isBus {
                ShellPlatformChip(platformText: platform, isBus: false, style: .filled, listRow: true)
                    .padding(.top, 2)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The first vehicle's route, filling the row's height.
    private var routeTile: some View {
        let code = legs.first?.lineCode ?? trip.lineCode ?? "GO"
        let fill = isBus ? BusRouteTint.searchFill(code) : ShellTripLineColor.fill(for: code)
        return ShellRouteTileMark(code: code, isBus: isBus)
        .padding(.horizontal, 8)
        .frame(width: Self.tileWidth)
        .frame(maxHeight: .infinity)
        .background(fill)
        .overlay(alignment: .top) {
            if showsTopDivider {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.32), location: 0),
                        .init(color: .black.opacity(0.12), location: 0.35),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 4)
                .allowsHitTesting(false)
            }
        }
        .accessibilityHidden(true)
    }

    static let tileWidth: CGFloat = 76

    private var isOnTime: Bool { trip.status == .onTime || trip.status == .scheduled }

    private var accentBar: AnyShapeStyle {
        colors.count > 1 ? AnyShapeStyle(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
            : AnyShapeStyle(colors.first ?? ShellTheme.accent)
    }

    // MARK: Shared pieces

    /// Status and colour rules live on the shared row.
    private var helper: ShellTripScheduleRow {
        ShellTripScheduleRow(trip: trip, from: from, to: to, now: now, onTap: {})
    }


    private var legs: [GoViewModel.JourneyLeg] { trip.journeyLegs ?? [] }
    private var usesTransferChips: Bool { style == .routeTile && legs.count > 1 }
    private var colors: [Color] {
        legs.isEmpty ? [ShellTripLineColor.fill(for: trip.lineCode ?? "")] : legs.map { ShellTripLineColor.fill(for: $0) }
    }
    private var routeCodes: [String] {
        legs.isEmpty ? [trip.lineCode].compactMap { $0 } : legs.compactMap(\.lineCode)
    }

    /// All the routes stay reachable without enlarging the list row.
    private var badges: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 5) {
                ForEach(Array(routeCodes.enumerated()), id: \.offset) { index, code in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(ShellTheme.tertiaryText)
                    }
                    if style == .routeTile && isBus {
                        JourneyBusRouteBadge(number: code, size: 34)
                    } else {
                        GOLineBadge(
                            lineCode: code,
                            logoHeight: style == .transfers ? 18 : 13,
                            fontSize: style == .transfers ? 20 : 13
                        )
                    }
                }
            }
            .fixedSize()
        }
        .scrollIndicators(.hidden)
    }

    private var duration: String {
        let minutes = max(1, Int(trip.arrivalDate.timeIntervalSince(trip.departDate) / 60))
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    private var changes: String {
        if trip.transferCount == 0 { return String(localized: "Direct") }
        if trip.transferCount == 1 { return String(localized: "1 transfer") }
        return String(localized: "\(trip.transferCount) transfers")
    }

    private var summary: String {
        var parts = [duration]
        if trip.transferCount > 0 {
            parts.append(changes)
        } else if let stops = ShellTripListStopData.stopsSummary(trip: trip, from: from, to: to), stops != "Stops" {
            parts.append(stops)
        }
        return parts.joined(separator: " · ")
    }

    private var platform: String? {
        ProFeatureGate.platformChipRawText(
            platform: trip.platform,
            likelyPlatform: trip.likelyPlatformToken,
            hasPlatformAccess: unlocksPlatform || ProFeatureGate.hasPlatformAccess(entitlementManager),
            route: ProFeatureGate.RouteContext(fromStop: from.stopCode, toStop: to.stopCode,
                                               lineCode: trip.lineCode, destination: to.stopCode)
        )
    }

    private var isBus: Bool { (legs.first?.mode ?? trip.mode) == .bus }

    private func clock(_ date: Date) -> String { date.formattedTransitTime(using: settings.timeFormat) }

    private var spoken: String {
        let route = routeCodes.joined(separator: ", ")
        let base = String(localized: "Route \(route) to \(to.displayName), departs \(clock(trip.departDate)) from \(from.displayName)", comment: "VoiceOver label for a bus. Do not translate the route code or stop names.")
        var parts = [base, clock(trip.arrivalDate), summary, helper.delayStatusPresentation.primary]
        if usesTransferChips {
            parts += legs.dropFirst().compactMap { $0.boardStopName ?? $0.alightStopName }
        }
        if trip.isAccessible { parts.append(String(localized: "Accessible Trip")) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

#if DEBUG
/// A pill to flick between row designs on a phone. Drag it out of the way.
struct SearchTripRowSwitcher: View {
    @Binding var style: SearchTripRowStyle
    @State private var offset: CGSize = .zero
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        HStack(spacing: 4) {
            button("chevron.left", label: "Previous design", by: -1)
            Text(verbatim: "\((SearchTripRowStyle.allCases.firstIndex(of: style) ?? 0) + 1) · \(style.name)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(minWidth: 96)
            button("chevron.right", label: "Next design", by: 1)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 4)
        .shellGlassCapsule()
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .offset(x: offset.width + drag.width, y: offset.height + drag.height)
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .updating($drag) { value, state, _ in state = value.translation }
                .onEnded { value in
                    offset.width = min(90, max(-90, offset.width + value.translation.width))
                    offset.height = min(0, max(-420, offset.height + value.translation.height))
                }
        )
    }

    private func button(_ symbol: String, label: String, by step: Int) -> some View {
        Button {
            ShellHaptics.selection()
            style = style.moved(by: step)
        } label: {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
    }
}
#endif
