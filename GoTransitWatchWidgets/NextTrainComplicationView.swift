import WidgetKit
import SwiftUI

struct NextTrainComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextTrainEntry

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryCorner: corner
        case .accessoryInline: inline
        default: rectangular
        }
    }

    private var routeTitle: String { "\(entry.routeFromCode) → \(entry.routeToCode)" }

    private func clock(_ item: WidgetDepartureItem) -> String {
        item.departDate.formattedTransitTime(using: entry.timeFormat)
    }

    /// Whole minutes until departure, never negative. Complications are static between entries, so
    /// the clock time is the primary value and the countdown is derived from this entry's date.
    private func minutes(_ item: WidgetDepartureItem) -> Int {
        max(0, Int(ceil(item.departDate.timeIntervalSince(entry.date) / 60)))
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(routeTitle)
                .font(.caption2.weight(.semibold))
                .widgetAccentable()
            if entry.isLocked {
                Label("Unlock with GO Pro", systemImage: "lock.fill")
                    .font(.footnote)
            } else if let next = entry.next {
                Text(clock(next))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .widgetAccentable()
                Text(secondLine(for: next))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(entry.message ?? "No more trains")
                    .font(.footnote)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(rectangularSpoken)
    }

    private func secondLine(for next: WidgetDepartureItem) -> String {
        var parts = ["in \(minutes(next)) min"]
        if let platform = next.watchPlatformLabel { parts.append(platform) }
        if next.status == .delayed { parts.append(next.statusDetail ?? "Delayed") }
        if entry.departures.count > 1 { parts.append(clock(entry.departures[1])) }
        return parts.joined(separator: " · ")
    }

    private var rectangularSpoken: String {
        if entry.isLocked { return "GO Transit. Unlock with GO Pro." }
        guard let next = entry.next else { return "GO Transit. No more trains." }
        return "\(routeTitle). Next train \(clock(next)), in \(minutes(next)) minutes."
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if entry.isLocked {
                Image(systemName: "lock.fill")
            } else if let next = entry.next {
                VStack(spacing: 0) {
                    Image(systemName: "tram.fill")
                        .font(.caption2)
                        .widgetAccentable()
                    Text("\(minutes(next))")
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .minimumScaleFactor(0.6)
                    Text("min")
                        .font(.system(size: 10))
                }
            } else {
                Image(systemName: "moon.zzz.fill")
            }
        }
        .accessibilityLabel(entry.next.map { "Next train in \(minutes($0)) minutes" } ?? "No more trains")
    }

    private var corner: some View {
        Group {
            if let next = entry.next, !entry.isLocked {
                Text("\(minutes(next))m")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .widgetAccentable()
                    .widgetLabel { Text("\(routeTitle)  \(clock(next))") }
            } else {
                Image(systemName: entry.isLocked ? "lock.fill" : "moon.zzz.fill")
                    .widgetLabel { Text(routeTitle) }
            }
        }
    }

    private var inline: some View {
        Group {
            if let next = entry.next, !entry.isLocked {
                Label("\(entry.routeToCode) \(clock(next))", systemImage: "tram.fill")
            } else {
                Label("GO Transit", systemImage: entry.isLocked ? "lock.fill" : "tram.fill")
            }
        }
    }
}

extension WidgetDepartureItem {
    /// "Plat 5" for the complication, nil when no platform is known yet.
    var watchPlatformLabel: String? {
        guard mode == .train, !usesPlatformPlaceholder, let badge = badgeText else { return nil }
        return badge.replacingOccurrences(of: "Platform ", with: "Plat ")
    }
}
