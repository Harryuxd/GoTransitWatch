//
//  BusRouteStopsStyle.swift
//  Go Transit-Tracker
//
//  Two designs for a bus route's stop list on the Buses tab: a route spine joining
//  every stop with its next times, or the expandable rows. Release uses the spine.
//

import SwiftUI

enum BusRouteStopsStyle: String, CaseIterable {
    case spine, rows

    static let storageKey = "debug.busRouteStopsStyle"
    static let releaseDefault = BusRouteStopsStyle.spine

    /// For the debug switcher only.
    var name: String {
        switch self {
        case .spine: "Spine"
        case .rows: "Rows"
        }
    }

    func moved(by offset: Int) -> BusRouteStopsStyle {
        let all = Self.allCases
        return all[((all.firstIndex(of: self) ?? 0) + offset + all.count) % all.count]
    }
}

/// One stop on the route spine: next bus on the left, the line and dot, then the
/// stop with its later times, like the Nearby rows.
struct BusRouteSpineStopRow: View {
    let stopName: String
    let route: String
    let times: [Date]
    let isFirst: Bool
    let isLast: Bool
    let now: Date
    let timeFormat: AppSettings.TimeFormat

    static let laterTimeCount = NearbyBusPlanner.laterDeparturesPerBus
    private static let spineWidth: CGFloat = 28
    private static let lineWidth: CGFloat = 4
    private static let dotSize: CGFloat = 14
    private static let verticalPadding: CGFloat = 14
    /// Puts the dot level with the stop name's first line.
    private static let dotCenter: CGFloat = verticalPadding + 11

    private var color: Color { GOBusRouteColor.fill(for: route) }
    private var laterTimes: ArraySlice<Date> { times.dropFirst().prefix(Self.laterTimeCount) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Group {
                if let next = times.first {
                    ShellBusTimeColumn(departure: next, now: now, timeFormat: timeFormat)
                } else {
                    Text(verbatim: "—")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(ShellTheme.tertiaryText)
                        .frame(width: ShellTripListLayout.countdownWidth)
                }
            }
            .padding(.vertical, Self.verticalPadding)

            spine
                .padding(.horizontal, 6)

            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: stopName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !laterTimes.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        laterTimesRow
                        ScrollView(.horizontal) { laterTimesRow }
                            .scrollIndicators(.hidden)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Self.verticalPadding)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spine: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(isFirst ? Color.clear : color)
                .frame(width: Self.lineWidth, height: Self.dotCenter - Self.dotSize / 2)
            Circle()
                .fill(isFirst || isLast ? color : Color(uiColor: .systemBackground))
                .overlay { Circle().strokeBorder(color, lineWidth: 3) }
                .frame(width: Self.dotSize, height: Self.dotSize)
            Rectangle()
                .fill(isLast ? Color.clear : color)
                .frame(width: Self.lineWidth)
                .frame(maxHeight: .infinity)
        }
        .frame(width: Self.spineWidth)
        .accessibilityHidden(true)
    }

    private var laterTimesRow: some View {
        HStack(spacing: 10) {
            ForEach(Array(laterTimes), id: \.self) { time in
                ShellBusDepartureTime(departure: time, now: now, timeFormat: timeFormat, route: route)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var spoken: String {
        let clocks = times.prefix(Self.laterTimeCount + 1).map { $0.formattedTransitTime(using: timeFormat) }
        guard !clocks.isEmpty else {
            return String(localized: "\(stopName), no more buses today", comment: "VoiceOver label for a bus route stop with no later departures. Do not translate the stop name.")
        }
        return String(localized: "\(stopName), next buses \(clocks.joined(separator: ", "))", comment: "VoiceOver label for a bus route stop and its next departure times. Do not translate the stop name.")
    }
}

#if DEBUG
/// A pill to flick between the route stop designs on a phone. Drag it out of the way.
struct BusRouteStopsStyleSwitcher: View {
    @Binding var style: BusRouteStopsStyle
    @State private var offset: CGSize = .zero
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        HStack(spacing: 4) {
            button("chevron.left", label: "Previous design", by: -1)
            Text(verbatim: "\((BusRouteStopsStyle.allCases.firstIndex(of: style) ?? 0) + 1) · \(style.name)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(minWidth: 84)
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
