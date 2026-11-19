//
//  ShellListDepartureCountdown.swift
//  Go Transit-Tracker
//
//  Left-column copy for schedule rows: time until departure (not trip duration).
//

import SwiftUI

enum ShellListDepartureCountdown {
    struct Lines {
        let primary: String
        let secondary: String
        var isHour: Bool = false
    }

    /// Big + small lines for list rows (e.g. `5` / `MINUTES`, `1h` / `15 MINUTES`, `2` / `DAYS`).
    static func lines(
        until departure: Date,
        now: Date,
        isCompleted: Bool = false,
        hasDeparted: Bool = false
    ) -> Lines {
        if isCompleted {
            return Lines(primary: "✓", secondary: "DONE")
        }
        if hasDeparted {
            return Lines(primary: "Now", secondary: "EN ROUTE")
        }

        let seconds = departure.timeIntervalSince(now)
        if abs(seconds) <= OriginBoardingState.departsNowSeconds {
            return Lines(primary: "Now", secondary: "DEPARTS")
        }
        if seconds <= 0 {
            let ago = max(0, Int((-seconds) / 60))
            if ago <= 0 {
                return Lines(primary: "Now", secondary: "DEPARTS")
            }
            // Keep the big line to a single token so it never overflows the narrow
            // column (previously "119 min" truncated to "119…"). Roll up to hours.
            if ago < 60 {
                return Lines(primary: "\(ago)", secondary: "MIN AGO")
            }
            let hours = ago / 60
            // Up to 48h stays in hours; past that, whole days read better than "163h".
            if hours <= 48 {
                return Lines(primary: "\(hours)h", secondary: "AGO", isHour: true)
            }
            let days = hours / 24
            return Lines(primary: "\(days)", secondary: "DAYS AGO")
        }

        let totalMinutes = max(1, Int(ceil(seconds / 60)))
        if totalMinutes < 60 {
            return Lines(primary: "\(totalMinutes)", secondary: totalMinutes == 1 ? "MINUTE" : "MINUTES")
        }

        if seconds > 24 * 3600 {
            let days = Int(seconds / (24 * 3600))
            return Lines(primary: "\(days)", secondary: days == 1 ? "DAY" : "DAYS")
        }

        let hours = totalMinutes / 60
        let rem = totalMinutes % 60
        if rem == 0 {
            return Lines(primary: "\(hours)h", secondary: hours == 1 ? "HOUR" : "HOURS", isHour: true)
        }
        return Lines(primary: "\(hours)h", secondary: rem == 1 ? "1 MINUTE" : "\(rem) MINUTES", isHour: true)
    }
}

struct ShellTripListCountdownColumn<Below: View>: View {
    let departure: Date
    let now: Date
    var isCompleted: Bool = false
    var hasDeparted: Bool = false
    var showsBottomSpacer: Bool = false
    @ViewBuilder var below: () -> Below
}

extension ShellTripListCountdownColumn where Below == EmptyView {
    init(
        departure: Date,
        now: Date,
        isCompleted: Bool = false,
        hasDeparted: Bool = false
    ) {
        self.init(
            departure: departure,
            now: now,
            isCompleted: isCompleted,
            hasDeparted: hasDeparted,
            showsBottomSpacer: false,
            below: { EmptyView() }
        )
    }
}

extension ShellTripListCountdownColumn {

    private func countdown(at date: Date) -> ShellListDepartureCountdown.Lines {
        ShellListDepartureCountdown.lines(
            until: departure,
            now: date,
            isCompleted: isCompleted,
            hasDeparted: hasDeparted
        )
    }

    var body: some View {
        VStack(alignment: .center, spacing: showsBottomSpacer ? 0 : 6) {
            if isCompleted {
                arrivedBadge
                    .frame(width: ShellTripListLayout.countdownWidth)
            } else {
            // The countdown ticks on its own, once per departure-aligned minute,
            // so lists no longer rebuild every row each second to move it.
            TimelineView(ShellDepartureMinuteSchedule(departure: departure)) { context in
            let countdown = countdown(at: max(context.date, now))
            let isHourLabel = countdown.isHour || countdown.primary.hasSuffix("h")
            VStack(spacing: 3) {
                Text(countdown.primary)
                    .font(.system(size: isHourLabel ? 34 : 28, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .center)
                if !countdown.secondary.isEmpty {
                    Text(countdown.secondary)
                        .font(.system(size: 12, weight: .semibold))
                        .tracking(ShellTheme.sectionLabelTracking)
                        .foregroundStyle(ShellTheme.tertiaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .frame(width: ShellTripListLayout.countdownWidth)
            }
            }

            if showsBottomSpacer {
                Spacer(minLength: 6)
            }

            below()
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(width: ShellTripListLayout.countdownWidth, alignment: .center)
    }

    /// Flighty-style arrived marker: a soft grey circle with a checkmark over an
    /// "ARRIVED" caption, replacing the countdown once a trip is done.
    private var arrivedBadge: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(ShellTheme.fieldBackground)
                    .frame(width: 34, height: 34)
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            Text("ARRIVED")
                .font(.system(size: 11, weight: .bold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(ShellTheme.tertiaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Arrived")
    }
}

/// Fires exactly when a row's minute countdown changes: on the minute
/// boundaries counted back (and forward) from its departure time.
struct ShellDepartureMinuteSchedule: TimelineSchedule {
    let departure: Date

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        let offset = startDate.timeIntervalSince(departure)
        // The last boundary at or before `startDate`, then every 60 s after it.
        var next = departure.addingTimeInterval((offset / 60).rounded(.down) * 60)
        return AnyIterator {
            defer { next = next.addingTimeInterval(60) }
            return next
        }
    }
}
