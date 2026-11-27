//
//  AppTheme.swift
//  Go Transit-Tracker
//
//  Shared tokens and small reusable pieces for the GO rebuild.
//  Canvas is charcoal (#231F20), accent is lime (#B6DC79), type is white.
//  Official GO line hex values stay on badges, map polylines, and filter chips.
//  Duration helper: under 60 min stays `45 min`; longer rides use `1hr` / `1hr 1 min`.
//

import SwiftUI

extension Color {
    static let ink = Color("ThemeCanvas")
    static let elevatedInk = Color("ThemeElevated")
    static let lime = Color("ThemeAccent")
    static let paper = Color("ThemePaper")
    static let contrastTextOnLime = Color("ThemeOnAccent")
    /// Official UP Express brand blue from GTFS `route_color`.
    static let upBlue = Color("UPExpressBlue")
}

enum AppTheme {
    static let horizontalPadding: CGFloat = 20
    static let sectionSpacing: CGFloat = 24
    static let cardRadius: CGFloat = 20
    static let innerSpacing: CGFloat = 12

    static func stationCodeFont(hero: Bool) -> Font {
        .system(size: hero ? 40 : 28, weight: .light, design: .default)
    }

    static var trackedLabelFont: Font {
        .system(size: 11, weight: .medium, design: .default)
    }

    static var bodyFont: Font {
        .system(size: 15, weight: .regular)
    }

    static func countdownPhrase(until date: Date, now: Date = Date()) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return "Departed" }
        let totalMinutes = max(1, Int(ceil(seconds / 60)))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 {
            return totalMinutes == 1 ? "1 min" : "\(totalMinutes) min"
        }
        if minutes == 0 {
            return hours == 1 ? "1 hr" : "\(hours) hr"
        }
        return "\(hours) hr \(minutes) min"
    }

    /// Line chip copy: "Stouffville line" (avoids doubling an existing "line" suffix).
    static func lineChipTitle(_ rawName: String?) -> String {
        let trimmed = (rawName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "GO line" }
        if trimmed.lowercased().hasSuffix(" line") {
            return trimmed
        }
        return String(localized: "\(trimmed) line", comment: "Appends the word 'line' to a GO line name, e.g. 'Stouffville line'. Do not translate the line name itself.")
    }

    /// Formats delay detail like "+2", "2", or the stored "+2m" into "Delayed +2 min".
    static func delayLabel(detail: String?) -> String {
        guard let raw = detail?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return String(localized: "Delayed", comment: "Trip status when a departure is delayed")
        }
        let lower = raw.lowercased()
        if lower.hasPrefix("delayed") { return raw }
        let digits = raw
            .replacingOccurrences(of: "+", with: "")
            .replacingOccurrences(of: "min", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "m", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let minutes = Int(digits) {
            return String(localized: "Delayed +\(minutes) min", comment: "Trip status with delay amount in minutes, e.g. 'Delayed +2 min'")
        }
        return String(localized: "Delayed \(raw)", comment: "Trip status when delayed with a raw detail value appended")
    }

    /// Formats early detail into "Early 1 min" (no bullet, no minus sign).
    static func earlyLabel(detail: String?) -> String {
        guard let raw = detail?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return String(localized: "Early", comment: "Trip status when a departure is ahead of schedule")
        }
        let digits = raw
            .replacingOccurrences(of: "−", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "min", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "m", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "early", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let minutes = Int(digits), minutes > 0 {
            return String(localized: "Early \(minutes) min", comment: "Trip status with early amount in minutes, e.g. 'Early 2 min'")
        }
        return String(localized: "Early", comment: "Trip status when a departure is ahead of schedule")
    }

    /// Compact ride length for trip cards: `45 min`, `1hr`, `1hr 1 min`.
    /// Uses hours once the trip is longer than 60 minutes.
    nonisolated static func durationLabel(minutes: Int) -> String {
        let total = max(1, minutes)
        if total > 24 * 60 {
            let days = total / (24 * 60)
            return String(localized: "\(days) days", comment: "Trip duration in whole days")
        }
        let hours = total / 60
        let mins = total % 60
        if hours == 0 { return String(localized: "\(mins) min", comment: "Trip duration in minutes, e.g. '45 min'") }
        if mins == 0 { return String(localized: "\(hours)hr", comment: "Compact trip duration in whole hours, e.g. '1hr'") }
        return String(localized: "\(hours)hr \(mins) min", comment: "Compact trip duration in hours and minutes, e.g. '1hr 5 min'")
    }

    /// Card subtitle: "Ride 6 stops (45m)" when stop count is known.
    static func rideSummary(stopCount: Int?, duration: String) -> String {
        let friendly = friendlyDuration(duration)
        guard let stopCount, stopCount > 0 else {
            return String(localized: "Ride · \(friendly)", comment: "Trip card subtitle with only the ride duration, e.g. 'Ride · 45 min'")
        }
        return String(localized: "Ride \(stopCount) stops (\(friendly))", comment: "Trip card subtitle with stop count and duration, e.g. 'Ride 6 stops (45 min)'")
    }

    /// Normalizes stored duration strings (`90m`, `1h 5m`, `1 hr 5 mins`) into card form.
    static func friendlyDuration(_ duration: String) -> String {
        let trimmed = duration.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "--" }

        if let minutes = parseDurationMinutes(trimmed) {
            return durationLabel(minutes: minutes)
        }

        // Already compact with hr / m — just tidy spacing.
        let result = trimmed
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(\d+)\s*h(?:ou)?rs?\b"#, with: "$1hr", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"(\d+)\s*mins?\b"#, with: "$1 min", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"(\d+)h\b"#, with: "$1hr", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespaces)
    }

    /// Parses compact or verbose duration strings into total minutes when possible.
    private static func parseDurationMinutes(_ raw: String) -> Int? {
        let lower = raw.lowercased()

        // Pure minutes: "90m", "90 min", "90 mins"
        if let match = lower.range(of: #"^(\d+)\s*(m|min|mins)$"#, options: .regularExpression) {
            let digits = lower[match].prefix(while: { $0.isNumber })
            return Int(digits)
        }

        // Hours + optional minutes: "1h 1m", "1hr 1m", "1 hr 1 min", "2h"
        let pattern = #"^(\d+)\s*h(?:ou)?rs?\s*(?:(\d+)\s*(?:m|min|mins)?)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }
        let range = NSRange(lower.startIndex..<lower.endIndex, in: lower)
        guard let match = regex.firstMatch(in: lower, options: [], range: range),
              match.numberOfRanges >= 2,
              let hoursRange = Range(match.range(at: 1), in: lower),
              let hours = Int(lower[hoursRange]) else {
            return nil
        }
        var minutes = 0
        if match.numberOfRanges >= 3, let minsRange = Range(match.range(at: 2), in: lower) {
            minutes = Int(lower[minsRange]) ?? 0
        }
        return hours * 60 + minutes
    }
}

struct TripRouteHeader: View {
    let fromCode: String
    let toCode: String
    var lineColor: Color = .lime
    var isHero: Bool = true

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(fromCode)
                .font(AppTheme.stationCodeFont(hero: isHero))
                .foregroundStyle(Color.paper)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            InterwovenPathMark(lineColor: lineColor)
                .frame(height: isHero ? 28 : 18)
                .frame(maxWidth: 96)
            Text(toCode)
                .font(AppTheme.stationCodeFont(hero: isHero))
                .foregroundStyle(Color.paper)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .multilineTextAlignment(.trailing)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(fromCode) to \(toCode)")
    }
}

/// Crisscross brand mark (lime + paper). Round caps are inset so start/end
/// terminals aren’t clipped flat by the canvas bounds.
struct InterwovenPathMark: View {
    var lineColor: Color = .lime

    var body: some View {
        Canvas { context, size in
            let stroke = max(3, size.height * 0.22)
            // Half-stroke inset keeps fully round line caps inside the view.
            let inset = stroke * 0.5
            let minX = inset
            let maxX = size.width - inset
            var lower = Path()
            lower.move(to: CGPoint(x: minX, y: size.height * 0.72))
            lower.addLine(to: CGPoint(x: size.width * 0.38, y: size.height * 0.28))
            lower.addLine(to: CGPoint(x: maxX, y: size.height * 0.72))
            var upper = Path()
            upper.move(to: CGPoint(x: minX, y: size.height * 0.38))
            upper.addLine(to: CGPoint(x: size.width * 0.62, y: size.height * 0.78))
            upper.addLine(to: CGPoint(x: maxX, y: size.height * 0.32))
            context.stroke(lower, with: .color(lineColor), style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
            context.stroke(upper, with: .color(Color.paper), style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

struct StatusChip: View {
    let status: DepartureStatus
    var detail: String? = nil

    var body: some View {
        Text(labelText)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(textColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(chipBackground, in: Capsule())
    }

    private var labelText: String {
        if status == .delayed {
            return AppTheme.delayLabel(detail: detail)
        }
        if let detail, !detail.isEmpty { return detail }
        return status.label
    }

    private var textColor: Color {
        switch status {
        case .delayed, .cancelled:
            return .white
        case .departed:
            return Color.paper.opacity(0.55)
        default:
            return Color.contrastTextOnLime
        }
    }

    private var chipBackground: Color {
        switch status {
        case .delayed: return .orange
        case .cancelled: return .red
        case .departed: return Color.paper.opacity(0.12)
        default: return Color.lime
        }
    }
}

struct InkCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                    .stroke(Color.paper.opacity(0.06), lineWidth: 1)
            }
    }
}

struct LineFilterRow: View {
    let selectedLineCode: String?
    let onSelectAll: () -> Void
    let onSelectLine: (GOLine) -> Void
    /// Leading/trailing inset for the first and last chips; scroll track itself stays full-bleed.
    var contentInset: CGFloat = AppTheme.horizontalPadding

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("ALL", color: Color.lime, selected: selectedLineCode == nil, usesInkWhenSelected: true, action: onSelectAll)
                ForEach(GOLine.all, id: \.code) { line in
                    chip(
                        line.shortName,
                        color: line.displayColor,
                        selected: selectedLineCode == line.code,
                        usesInkWhenSelected: false
                    ) {
                        onSelectLine(line)
                    }
                }
            }
            // Padding lives on the content so chips can scroll under the screen edge
            // instead of clipping against an outer padded ScrollView frame.
            .padding(.horizontal, contentInset)
            .padding(.vertical, 4)
        }
    }

    private func chip(
        _ title: String,
        color: Color,
        selected: Bool,
        usesInkWhenSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                // Lime/ALL keeps contrastTextOnLime; dark line chips use white when selected.
                .foregroundStyle(selected ? (usesInkWhenSelected ? Color.contrastTextOnLime : Color.white) : Color.paper)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(selected ? color : Color.elevatedInk, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(selected ? Color.clear : color.opacity(0.85), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }
}

/// Shown when live refresh failed but a saved schedule snapshot is on screen.
struct OfflineScheduleBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 12, weight: .semibold))
            Text("Showing saved schedule · offline")
                .font(.system(size: 12, weight: .medium))
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.paper.opacity(0.55))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.elevatedInk.opacity(0.65))
    }
}

struct UnionNowHubCard: View {
    /// When stacked with another hub card, omit the spacer and fill height.
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                InterwovenPathMark(lineColor: Color.lime)
                    .frame(width: 44, height: 20)

                Text("Live board")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.paper.opacity(0.55))
                    .lineLimit(1)

                Spacer(minLength: 8)
            }

            Text("Every departure from Union Station")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.paper)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !compact {
                Spacer(minLength: 0)
            }

            Text("View all")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.lime)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: compact ? nil : .infinity, alignment: .topLeading)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.paper.opacity(0.06), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Live board. Every departure from Union Station.")
        .accessibilityHint("Opens Union departures")
    }
}

/// Trips hub card for the train the rider is actively tracking (Live Activity session).
/// Header: “Tracking” on the left; line chip + On Time (or live motion) top-right.
struct TrackingNowHubCard: View {
    let payload: TripReminderPayload
    var motionLabel: String?
    var isInMotion: Bool?

    private var lineChipColor: Color {
        (GOLine.find(code: payload.lineCode)?.displayColor ?? Color("TransitGreen"))
    }

    private var statusText: String {
        if let motionLabel, !motionLabel.isEmpty {
            return motionLabel
        }
        return payload.statusLabel
    }

    private var lineTitle: String {
        AppTheme.lineChipTitle(payload.lineName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.lime)

                Text("Tracking")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.paper.opacity(0.55))
                    .lineLimit(1)

                Spacer(minLength: 8)

                // Line + status live in the header trailing edge (same slot as Union’s count).
                HStack(alignment: .center, spacing: 8) {
                    if let lineCode = payload.lineCode, !lineCode.isEmpty {
                        Text(lineCode)
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .foregroundStyle(Color.paper)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(lineChipColor, in: Capsule())
                            .accessibilityLabel(lineTitle)
                    }

                    Text(statusText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.paper.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    if isInMotion == true {
                        Circle()
                            .fill(Color.lime)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                    }
                }
            }

            Text(payload.routeLabel)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.paper)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text("View tracked")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.lime)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.paper.opacity(0.06), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityHint("Opens tracked trips")
    }

    private var accessibilitySummary: String {
        "Tracking \(payload.routeLabel). \(lineTitle). \(statusText)."
    }
}
