//
//  FlightyTheme.swift
//  Go Transit-Tracker
//
//  Shared Flighty-inspired tokens and small reusable pieces for the GO rebuild.
//  Canvas is charcoal (#231F20), accent is lime (#B6DC79), type is white.
//  Official GO line hex values stay on badges, map polylines, and filter chips.
//

import SwiftUI

extension Color {
    static let ink = Color(hex: "#231F20")
    static let elevatedInk = Color(hex: "#2C2829")
    static let lime = Color(hex: "#B6DC79")
    static let paper = Color.white
    /// Official UP Express brand blue from GTFS `route_color`.
    static let upBlue = Color(hex: "#0075D2")
}

enum FlightyTheme {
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
        return "\(trimmed) line"
    }

    /// Formats delay detail like "+2" or "2" into "Delayed +2m".
    static func delayLabel(detail: String?) -> String {
        guard let raw = detail?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return "Delayed"
        }
        let lower = raw.lowercased()
        if lower.contains("min") || lower.hasSuffix("m") {
            if lower.hasPrefix("delayed") { return raw }
            return "Delayed \(raw)"
        }
        let digits = raw.replacingOccurrences(of: "+", with: "")
        if Int(digits) != nil {
            return "Delayed +\(digits)m"
        }
        return "Delayed \(raw)"
    }

    /// Card subtitle: "Ride 6 stops (45 mins)" when stop count is known.
    static func rideSummary(stopCount: Int?, duration: String) -> String {
        let friendly = friendlyDuration(duration)
        guard let stopCount, stopCount > 0 else {
            return "Ride · \(friendly)"
        }
        let noun = stopCount == 1 ? "stop" : "stops"
        return "Ride \(stopCount) \(noun) (\(friendly))"
    }

    static func friendlyDuration(_ duration: String) -> String {
        let trimmed = duration.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "—" }
        if trimmed.lowercased().contains("min") || trimmed.lowercased().contains("hr") {
            return trimmed
        }
        // Convert compact forms like "45m" / "1h 5m" into rider-facing copy.
        var result = trimmed
            .replacingOccurrences(of: "hrs", with: " hr")
            .replacingOccurrences(of: "hr", with: " hr")
            .replacingOccurrences(of: "mins", with: " mins")
            .replacingOccurrences(of: "min", with: " mins")
        if result.hasSuffix("m"), let value = Int(result.dropLast()) {
            return value == 1 ? "1 min" : "\(value) mins"
        }
        if result.hasSuffix("h"), let value = Int(result.dropLast()) {
            return value == 1 ? "1 hr" : "\(value) hr"
        }
        result = result.replacingOccurrences(of: #"(\d+)m\b"#, with: "$1 mins", options: .regularExpression)
        result = result.replacingOccurrences(of: #"(\d+)h\b"#, with: "$1 hr", options: .regularExpression)
        return result.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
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
                .font(FlightyTheme.stationCodeFont(hero: isHero))
                .foregroundStyle(Color.paper)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            InterwovenPathMark(lineColor: lineColor)
                .frame(height: isHero ? 28 : 18)
                .frame(maxWidth: 96)
            Text(toCode)
                .font(FlightyTheme.stationCodeFont(hero: isHero))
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

struct InterwovenPathMark: View {
    var lineColor: Color = .lime

    var body: some View {
        Canvas { context, size in
            let stroke = max(3, size.height * 0.22)
            var lower = Path()
            lower.move(to: CGPoint(x: 0, y: size.height * 0.72))
            lower.addLine(to: CGPoint(x: size.width * 0.38, y: size.height * 0.28))
            lower.addLine(to: CGPoint(x: size.width, y: size.height * 0.72))
            var upper = Path()
            upper.move(to: CGPoint(x: 0, y: size.height * 0.38))
            upper.addLine(to: CGPoint(x: size.width * 0.62, y: size.height * 0.78))
            upper.addLine(to: CGPoint(x: size.width, y: size.height * 0.32))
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
            // Ink on lime/orange for contrast; paper only on dark cancelled/departed chips.
            .foregroundStyle(usesInkText ? Color.ink : Color.paper)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(chipBackground, in: Capsule())
    }

    private var labelText: String {
        if status == .delayed {
            return FlightyTheme.delayLabel(detail: detail)
        }
        if let detail, !detail.isEmpty { return detail }
        return status.label
    }

    private var usesInkText: Bool {
        switch status {
        case .delayed, .onTime, .early, .scheduled, .boarding:
            return true
        default:
            return false
        }
    }

    private var chipBackground: Color {
        switch status {
        case .delayed: return .orange
        case .cancelled: return .red
        case .departed: return Color.paper.opacity(0.18)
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
            .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: FlightyTheme.cardRadius, style: .continuous))
    }
}

struct FlightyLineFilterRow: View {
    let selectedLineCode: String?
    let onSelectAll: () -> Void
    let onSelectLine: (GOLine) -> Void
    /// Leading/trailing inset for the first and last chips; scroll track itself stays full-bleed.
    var contentInset: CGFloat = FlightyTheme.horizontalPadding

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("ALL", color: Color.lime, selected: selectedLineCode == nil, usesInkWhenSelected: true, action: onSelectAll)
                ForEach(GOLine.all, id: \.code) { line in
                    chip(
                        line.shortName,
                        color: Color(hex: line.color),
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
                // Lime/ALL keeps ink text; dark line chips use white when selected.
                .foregroundStyle(selected ? (usesInkWhenSelected ? Color.ink : Color.paper) : Color.paper)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(selected ? color : Color.elevatedInk, in: Capsule())
                .overlay { Capsule().stroke(color.opacity(selected ? 0 : 0.85), lineWidth: 1) }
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
    var trainCount: Int?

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

                if let trainCount {
                    Text("\(trainCount)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.ink)
                        .monospacedDigit()
                        .frame(minWidth: 24, minHeight: 24)
                        .padding(.horizontal, trainCount >= 10 ? 4 : 0)
                        .background(Color.paper, in: Circle())
                }
            }

            Text("Every departure from Union Station")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.paper)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 0)

            Text("View all")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.lime)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.elevatedInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityHint("Opens Union departures")
    }

    private var accessibilitySummary: String {
        if let trainCount {
            return "Live board. \(trainCount) trains at Union. Every departure from Union Station."
        }
        return "Live board. Every departure from Union Station."
    }
}
