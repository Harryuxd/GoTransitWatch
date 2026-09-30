//
//  ShellTripEndpointTimesRow.swift
//  Go Transit-Tracker
//
//  From/to stop code + time on one horizontal row (PO 2:00 PM · UN 2:56 PM · 56 min
//  or 13:51 – 15:30 · 1 h 39 min for buses).
//

import SwiftUI

struct ShellTripEndpointTimesRow: View {
    @EnvironmentObject private var settings: AppSettings

    let fromCode: String
    let fromTime: Date
    let toCode: String
    let toTime: Date
    var timeColor: Color = ShellTheme.primaryText
    var isBus: Bool = false
    var duration: String? = nil
    /// Shown under the origin stop/time (Union boarding platform or Gate).
    var platformText: String? = nil
    var isAccessible: Bool = false

    private var durationText: String {
        if let duration, !duration.isEmpty {
            return duration
        }
        let totalMinutes = max(1, Int(toTime.timeIntervalSince(fromTime) / 60))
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

    private var isNumericStopCode: Bool {
        fromCode.allSatisfy({ $0.isNumber }) || toCode.allSatisfy({ $0.isNumber })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if isBus || isNumericStopCode {
                    HStack(spacing: 5) {
                        Image(systemName: "clock.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ShellTheme.accent)
                        Text("\(timeString(fromTime)) – \(timeString(toTime))")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(timeColor)
                    }

                    Text("·")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(ShellTheme.tertiaryText)

                    Text(durationText)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(ShellTheme.secondaryText)
                } else {
                    endpoint(code: fromCode, time: fromTime, symbol: "arrow.up.right")
                    endpoint(code: toCode, time: toTime, symbol: "arrow.down.right")

                    Text("·")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(ShellTheme.tertiaryText)

                    Text(durationText)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(ShellTheme.secondaryText)
                }

                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)

            HStack(spacing: 8) {
                // Full content width so long labels (e.g. Platform 5 | 6, Gate 43, Gate —) don’t shrink.
                ShellPlatformChip(platformText: platformText, isBus: isBus, style: .filled, listRow: true)

                if isAccessible {
                    Image(systemName: "figure.roll")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .accessibilityLabel("Accessible Trip")
                }
            }
        }
    }

    private func endpoint(code: String, time: Date, symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(ShellTheme.accent)
            Text(code)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(ShellTheme.secondaryText)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            Text(timeString(time))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(timeColor)
                .fixedSize(horizontal: true, vertical: false)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = settings.timeFormat.dateFormat
        return formatter.string(from: date)
    }
}
