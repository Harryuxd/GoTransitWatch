//
//  ShellTripEndpointTimesRow.swift
//  Go Transit-Tracker
//
//  Departure and arrival clocks for schedule rows. Bus gates and ride duration
//  are shown in trip details; rail platforms and accessibility remain glanceable.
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
    var showsPlatform: Bool = true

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
                            .foregroundStyle(timeColor)
                        Text("\(timeString(fromTime)) – \(timeString(toTime))")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(timeColor)
                    }
                } else {
                    endpoint(code: fromCode, time: fromTime, symbol: "arrow.up.right")
                    endpoint(code: toCode, time: toTime, symbol: "arrow.down.right")
                }

                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)

            if (!isBus && !isNumericStopCode && showsPlatform) || isAccessible {
                HStack(spacing: 8) {
                    if !isBus && !isNumericStopCode && showsPlatform {
                        ShellPlatformChip(platformText: platformText, isBus: false, style: .filled, listRow: true)
                    }
                    if isAccessible {
                        Image(systemName: "figure.roll")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .accessibilityLabel("Accessible Trip")
                    }
                }
            }
        }
    }

    private func endpoint(code: String, time: Date, symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(timeColor)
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
