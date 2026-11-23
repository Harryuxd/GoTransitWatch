//
//  ShellTripArrivalForecastSection.swift
//  Go Transit-Tracker
//
//  Flighty-style "Arrival Forecast" card for Trip Details. Shows 30-day
//  data.gotrain.cc performance for a specific train (or its line as a fallback):
//  headline Late % / Average of Late / Observed metrics, a horizontal delay
//  distribution, the most-used historical Union platform, and attribution.
//
//  Completely free — no Pro badge or gate.
//

import SwiftUI

/// One labelled distribution bar (capsule track + fill + right-aligned percent).
struct ArrivalForecastBar: View {
    let label: String
    let count: Int
    let total: Int
    let color: Color

    private var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(count) / Double(total)
    }

    private var percentText: String {
        guard total > 0 else { return "0%" }
        let pct = fraction * 100
        if pct > 0, pct < 1 { return "<1%" }
        return "\(Int(pct.rounded()))%"
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(LocalizedStringKey(label))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 72, alignment: .leading)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(ShellTheme.fieldBackground)
                    Capsule()
                        .fill(color)
                        .frame(width: max(fraction > 0 ? 6 : 0, proxy.size.width * fraction))
                }
            }
            .frame(height: 10)
            Text(percentText)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ShellTheme.secondaryText)
                .frame(width: 44, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(percentText)")
    }
}

/// One headline metric column (icon + value + caption).
struct ArrivalForecastMetric: View {
    let icon: String
    let value: String
    let caption: String
    var tint: Color = ShellTheme.primaryText

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(LocalizedStringKey(caption))
                .font(.system(size: 11, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(ShellTheme.tertiaryText)
                .textCase(.uppercase)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(caption): \(value)")
    }
}

/// The delay distribution shared by Trip Details and Station Performance. Early and
/// Cancelled are hidden when the source doesn't record them.
struct ArrivalForecastBars: View {
    let metrics: HistoryMetrics
    var body: some View {
        VStack(spacing: 8) {
            if let early = metrics.earlyCount {
                ArrivalForecastBar(label: "Early", count: early,
                                   total: metrics.observedRecords, color: Color(hex: "#00853F"))
            }
            ArrivalForecastBar(label: "On Time", count: metrics.onTimeCount,
                               total: metrics.observedRecords, color: ShellTheme.onTime)
            ArrivalForecastBar(label: "5m late", count: metrics.late5To15Count,
                               total: metrics.observedRecords, color: Color(hex: "#F5B800"))
            ArrivalForecastBar(label: "15m late", count: metrics.late15To30Count,
                               total: metrics.observedRecords, color: Color(hex: "#F58220"))
            ArrivalForecastBar(label: "30m+ late", count: metrics.late30PlusCount,
                               total: metrics.observedRecords, color: ShellTheme.late)
            if let cancelled = metrics.cancelledTrips {
                ArrivalForecastBar(label: "Cancelled", count: cancelled,
                                   total: metrics.observedRecords, color: ShellTheme.tertiaryText)
            }
        }
    }
}

/// The three headline metric columns (Late %, Avg of Late, Observed).
struct ArrivalForecastMetricsRow: View {
    let metrics: HistoryMetrics
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ArrivalForecastMetric(icon: "clock",
                                  value: "\(Int(metrics.latePercent.rounded()))%", caption: "Late",
                                  tint: metrics.latePercent >= 20 ? ShellTheme.late : ShellTheme.onTime)
            ArrivalForecastMetric(icon: "stopwatch",
                                  value: metrics.averageOfLateMinutes.map { Self.durationText($0) } ?? "0m",
                                  caption: "Avg of Late")
            ArrivalForecastMetric(icon: "tram.fill",
                                  value: "\(metrics.observedRecords)", caption: "Observed")
        }
    }
    static func durationText(_ minutes: Double) -> String {
        guard minutes.isFinite else { return "--" }
        let seconds = Int((max(0, minutes) * 60).rounded())
        let wholeMinutes = seconds / 60
        let remainder = seconds % 60
        if remainder == 0 { return "\(wholeMinutes)m" }
        if wholeMinutes == 0 { return "\(remainder)s" }
        return "\(wholeMinutes)m\(remainder)s"
    }
}

struct ShellTripArrivalForecastSection: View {
    let tripNumber: String?
    let lineCode: String?

    @State private var snapshot: ExternalHistorySnapshot?
    @State private var loaded = false

    private var tripMatch: HistoricalTripMetrics? {
        guard let tripNumber, let snapshot else { return nil }
        let target = StationPerformanceService.normalizeTrip(tripNumber)
        let matches = snapshot.trips.filter { $0.normalizedTripNumber == target }
        if let line = lineCode?.uppercased(), let exact = matches.first(where: { $0.lineCode.uppercased() == line }) {
            return exact
        }
        // Prefer the variant with the most observations.
        return matches.max(by: { $0.metrics.observedRecords < $1.metrics.observedRecords })
    }

    private var lineMatch: HistoricalLineMetrics? {
        guard let line = lineCode?.uppercased(), let snapshot else { return nil }
        return snapshot.lines.first { $0.lineCode.uppercased() == line }
    }

    /// Use the specific trip when it has enough observations, else the line.
    private var resolved: (metrics: HistoryMetrics, usesTrip: Bool)? {
        if let trip = tripMatch, trip.metrics.observedRecords >= 3 {
            return (trip.metrics, true)
        }
        if let line = lineMatch, line.metrics.observedRecords >= 3 {
            return (line.metrics, false)
        }
        if let trip = tripMatch, trip.metrics.observedRecords > 0 {
            return (trip.metrics, true)
        }
        return nil
    }

    private var lineName: String { GOLine.find(code: lineCode)?.name ?? "GO" }

    private var subtitle: Text {
        guard let resolved else { return Text(verbatim: "") }
        let trip = resolved.usesTrip ? tripNumber.map(StationPerformanceService.normalizeTrip) : nil
        if let days = snapshot?.ownRecordedDays {
            return trip.map { Text("Trip \($0) performance over \(days) recorded days") }
                ?? Text("\(lineName) line performance over \(days) recorded days")
        }
        return trip.map { Text("Trip \($0) performance over the last 30 days") }
            ?? Text("\(lineName) line performance over the last 30 days")
    }

    private var dateRangeText: String? {
        guard let snapshot, let from = snapshot.from, let to = snapshot.to else { return nil }
        return "\(Self.shortDate(from))\u{2013}\(Self.shortDate(to))"
    }

    var body: some View {
        Group {
            if let resolved {
                content(metrics: resolved.metrics)
            } else if !loaded {
                skeleton
            }
            // When loaded with no usable history, render nothing (hidden cleanly).
        }
        .task(id: "\(tripNumber ?? "")|\(lineCode ?? "")") { await load() }
    }

    @ViewBuilder
    private func content(metrics: HistoryMetrics) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Arrival Forecast")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                subtitle
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(ShellTheme.secondaryText)
            }

            ShellCard {
                VStack(alignment: .leading, spacing: 16) {
                    ArrivalForecastMetricsRow(metrics: metrics)
                    ArrivalForecastBars(metrics: metrics)

                    if let platform = tripMatch?.platform, resolved?.usesTrip == true {
                        platformFooter(platform)
                    }

                    attribution
                }
            }
        }
    }

    @ViewBuilder
    private func platformFooter(_ platform: HistoricalUnionPlatform) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "figure.walk")
                .font(.system(size: 12, weight: .bold))
            Text("Most used Union platform: \(platform.mostUsed) (\(platform.observations) of \(platform.total) departures)")
                .font(.system(size: 12, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ShellTheme.primaryText)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ShellTheme.fieldBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var attribution: some View {
        HStack(spacing: 4) {
            if let dateRangeText { Text("\(dateRangeText) · ") }
            if snapshot?.ownRecordedDays != nil {
                Text("Data from the Metrolinx GO feed")
            } else {
                Text("Data by data.gotrain.cc")
            }
        }
        .font(.system(size: 11, weight: .regular))
        .foregroundStyle(ShellTheme.tertiaryText)
    }

    private var skeleton: some View {
        ShellCard {
            VStack(alignment: .leading, spacing: 14) {
                RoundedRectangle(cornerRadius: 6).frame(width: 160, height: 18)
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 6).frame(height: 12)
                }
            }
            .foregroundStyle(ShellTheme.fieldBackground)
            .redacted(reason: .placeholder)
        }
    }

    private func load() async {
        guard let tripNumber else {
            loaded = true
            return
        }
        snapshot = await StationPerformanceService.shared.history(forTripNumber: tripNumber, lineCode: lineCode)
        loaded = true
    }

    private static func shortDate(_ iso: String) -> String {
        // ISO date string (YYYY-MM-DD) → "MMM d".
        let parts = iso.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month) else { return iso }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(months[month - 1]) \(day)"
    }
}
