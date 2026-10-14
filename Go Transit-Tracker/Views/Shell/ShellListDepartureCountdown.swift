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
            return Lines(primary: "\(hours)h", secondary: "AGO", isHour: true)
        }

        let totalMinutes = max(1, Int(ceil(seconds / 60)))
        if totalMinutes < 60 {
            return Lines(primary: "\(totalMinutes)", secondary: "MINUTES")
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
        return Lines(primary: "\(hours)h", secondary: "\(rem) MINUTES", isHour: true)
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

    private var countdown: ShellListDepartureCountdown.Lines {
        ShellListDepartureCountdown.lines(
            until: departure,
            now: now,
            isCompleted: isCompleted,
            hasDeparted: hasDeparted
        )
    }

    private var isHourLabel: Bool {
        countdown.isHour || countdown.primary.hasSuffix("h")
    }

    var body: some View {
        VStack(alignment: .center, spacing: showsBottomSpacer ? 0 : 6) {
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

            if showsBottomSpacer {
                Spacer(minLength: 6)
            }

            below()
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(width: ShellTripListLayout.countdownWidth, alignment: .center)
    }
}
