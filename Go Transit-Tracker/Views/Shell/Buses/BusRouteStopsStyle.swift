//
//  BusRouteStopsStyle.swift
//  Go Transit-Tracker
//
//  The Buses route spine joins each stop with its next scheduled times.
//

import SwiftUI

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
