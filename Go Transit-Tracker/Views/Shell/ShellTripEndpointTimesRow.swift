//
//  ShellTripEndpointTimesRow.swift
//  Go Transit-Tracker
//
//  From/to stop code + time on one horizontal row (PO 2:00 PM · UN 2:56 PM).
//

import SwiftUI

struct ShellTripEndpointTimesRow: View {
    @EnvironmentObject private var settings: AppSettings

    let fromCode: String
    let fromTime: Date
    let toCode: String
    let toTime: Date
    var timeColor: Color = ShellTheme.primaryText
    /// Shown under the origin stop/time (Union boarding platform).
    var platformText: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                endpoint(code: fromCode, time: fromTime, symbol: "arrow.up.right")
                endpoint(code: toCode, time: toTime, symbol: "arrow.down.right")
                Spacer(minLength: 0)
            }
            .lineLimit(1)

            // Full content width so long labels (e.g. Platform 5 | 6) don’t shrink in Union rows.
            ShellPlatformChip(platformText: platformText, style: .filled, listRow: true)
        }
    }

    private func endpoint(code: String, time: Date, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(ShellTheme.accent)
            Text(code)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(ShellTheme.secondaryText)
            Text(timeString(time))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(timeColor)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = settings.timeFormat.dateFormat
        return formatter.string(from: date)
    }
}
