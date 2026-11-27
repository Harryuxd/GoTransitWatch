//
//  ShellWidgetUI.swift
//  Go Transit-Tracker Widgets
//
//  Simple Home Screen widgets: corridor header, departure times, platform + status pills.
//

import SwiftUI
import WidgetKit

/// Widget-facing mirror of `ShellTheme` (same asset names in `Media.xcassets`).
enum WidgetShellTheme {
    static let sheetBackground = Color("ThemeSheet")
    static let primaryText = Color("ThemePrimaryText")
    static let secondaryText = Color("ThemeSecondaryText")
    static let tertiaryText = Color("ThemeTertiaryText")
    static let accent = Color("ThemeAccent")
    /// GO brand green — darker than list `StatusOnTime` for legibility on white widget chrome.
    static let onTime = Color("TransitGreen")
    static let late = Color("StatusLate")
    static let platformFill = Color("BadgeYellow")
    static let fieldBackground = Color("ThemeField")

    static let widgetContentPadding: CGFloat = 4

    static func contentPadding(for family: WidgetFamily) -> CGFloat {
        widgetContentPadding
    }

    /// Matches V2 shell (`ShellMainTabChrome` `.fontDesign(.rounded)`).
    static func departureTimeFont(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Primary departure clock on small widgets (fits 12-hour with AM/PM in widget width).
    static let smallHeroTimeSize: CGFloat = 28

    static func departureRowTimeSize(family: WidgetFamily) -> CGFloat {
        switch family {
        case .systemMedium: return 17
        default: return 18
        }
    }

    static func departureListRowSpacing(family: WidgetFamily) -> CGFloat {
        switch family {
        case .systemMedium: return 10
        case .systemLarge: return 22
        default: return 14
        }
    }

    static func departureListTopSpacing(family: WidgetFamily) -> CGFloat {
        switch family {
        case .systemMedium: return 16
        case .systemLarge: return 12
        default: return 10
        }
    }

    static func usesFullPlatformLabel(family: WidgetFamily) -> Bool {
        family == .systemMedium || family == .systemLarge
    }
}

/// Shared typography + layout for medium/large departure list rows.
struct WidgetListRowStyle {
    let timeFontSize: CGFloat
    let secondaryFontSize: CGFloat
    let platformFontSize: CGFloat
    let timeColumnWidth: CGFloat
    let rowHeight: CGFloat

    static func forFamily(_ family: WidgetFamily) -> WidgetListRowStyle? {
        switch family {
        case .systemMedium:
            return WidgetListRowStyle(
                timeFontSize: 17,
                secondaryFontSize: 14,
                platformFontSize: 13,
                timeColumnWidth: 86,
                rowHeight: 22
            )
        case .systemLarge:
            return WidgetListRowStyle(
                timeFontSize: 18,
                secondaryFontSize: 15,
                platformFontSize: 14,
                timeColumnWidth: 90,
                rowHeight: 23
            )
        default:
            return nil
        }
    }
}

// MARK: - Background

struct WidgetContainer<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) {
                WidgetShellTheme.sheetBackground
            }
    }
}

// MARK: - Copy & formatting

enum WidgetSimpleFormatting {
    static func corridorLabel(from: GOStation, to: GOStation) -> String {
        "\(from.widgetShortName) → \(to.widgetShortName)"
    }

    static func corridorStops(fromCode: String, toCode: String) -> (from: String, to: String)? {
        guard let from = GOStation.station(forStopCode: fromCode),
              let to = GOStation.station(forStopCode: toCode) else { return nil }
        return (from.widgetShortName, to.widgetShortName)
    }

    static func corridorLabel(fromCode: String, toCode: String, fallback: String) -> String {
        if let from = GOStation.station(forStopCode: fromCode),
           let to = GOStation.station(forStopCode: toCode) {
            return corridorLabel(from: from, to: to)
        }
        return fallback
    }

    static func statusLabel(status: DepartureStatus, detail: String?) -> String {
        switch status {
        case .scheduled, .onTime:
            return String(localized: "On time", comment: "Widget departure status: on schedule")
        case .delayed:
            if let detail, !detail.isEmpty { return String(localized: "Delayed \(detail)", comment: "Widget departure status with delay detail, e.g. 'Delayed +5 min'") }
            return String(localized: "Delayed", comment: "Widget departure status: delayed")
        case .early:
            if let detail, !detail.isEmpty { return String(localized: "Early \(detail)", comment: "Widget departure status with early detail, e.g. 'Early 2 min'") }
            return String(localized: "Early", comment: "Widget departure status: ahead of schedule")
        case .cancelled:
            return String(localized: "Cancelled", comment: "Widget departure status: cancelled")
        case .departed:
            return String(localized: "Departed", comment: "Widget departure status: already left")
        case .boarding:
            return String(localized: "Boarding", comment: "Widget departure status: boarding now")
        case .trackingUnavailable:
            return String(localized: "Scheduled", comment: "Widget departure status: scheduled, live tracking unavailable")
        }
    }

    static func statusTextColor(status: DepartureStatus) -> Color {
        switch status {
        case .delayed, .cancelled: return WidgetShellTheme.late
        case .departed, .trackingUnavailable: return WidgetShellTheme.secondaryText
        default: return WidgetShellTheme.onTime
        }
    }

}

// MARK: - Simple components

struct WidgetSimpleCorridorHeader: View {
    let title: String
    /// When set, a route too long for one line stacks From over To beside a stop spine instead of truncating.
    var stops: (from: String, to: String)? = nil
    /// Spine rail colour; GO green when nil.
    var lineColor: Color? = nil
    var updated: Date? = nil
    var timeFormat: AppSettings.TimeFormat? = nil

    private let titleFont = Font.system(size: 15, weight: .medium)

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Group {
                if let stops {
                    ViewThatFits(in: .horizontal) {
                        Text(title)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        HStack(alignment: .center, spacing: 6) {
                            WidgetRouteSpine(color: lineColor ?? WidgetRouteSpine.defaultColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(stops.from)
                                Text(stops.to)
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(title)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .font(titleFont)
            .foregroundStyle(WidgetShellTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)

            if let updated, let timeFormat {
                Text("Updated \(updated.formattedTransitTime(using: timeFormat))")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(WidgetShellTheme.tertiaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(1)
            }
        }
    }
}

/// Two-stop version of the app's stop spine: a line-coloured rail with a white
/// dot beside each stop name. Stretches to the height of the From / To stack.
struct WidgetRouteSpine: View {
    var color: Color
    static let defaultColor = Color(hex: "#00853F")

    static func color(forLineCode code: String?) -> Color? {
        guard let code, let line = GOLine.find(code: code) else { return nil }
        return Color(hex: line.color)
    }

    var body: some View {
        Capsule()
            .fill(color)
            .frame(width: 7)
            .overlay {
                VStack {
                    dot
                    Spacer(minLength: 0)
                    dot
                }
                // Centres each dot on its ~18pt text line.
                .padding(.vertical, 6)
            }
            .padding(.vertical, 1)
            .accessibilityHidden(true)
    }

    private var dot: some View {
        Circle()
            .fill(.white)
            .frame(width: 4, height: 4)
    }
}

struct WidgetSimpleUpdatedFooter: View {
    let updated: Date
    let timeFormat: AppSettings.TimeFormat

    var body: some View {
        Text("Updated \(updated.formattedTransitTime(using: timeFormat))")
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(WidgetShellTheme.tertiaryText)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WidgetSimpleStatusLabel: View {
    let status: DepartureStatus
    let statusDetail: String?
    var fontSize: CGFloat = 14
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let label = family == .systemSmall && status == .delayed
            ? String(localized: "Late", comment: "Compact widget departure status shown in the small widget when delayed") : WidgetSimpleFormatting.statusLabel(status: status, detail: statusDetail)

        if status == .scheduled || status == .onTime || (family == .systemSmall && status == .delayed) {
            Text(label)
                .font(.system(size: family == .systemSmall ? 14 : fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .allowsTightening(true)
                .padding(.horizontal, family == .systemSmall ? 8 : (fontSize <= 13 ? 5 : 6))
                .padding(.vertical, family == .systemSmall ? 6 : (fontSize <= 13 ? 2 : 3))
                .background(status == .delayed ? WidgetShellTheme.late : WidgetShellTheme.onTime,
                            in: RoundedRectangle(cornerRadius: family == .systemSmall ? 5 : 20))
        } else {
            Text(label)
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(WidgetSimpleFormatting.statusTextColor(status: status))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .allowsTightening(true)
        }
    }
}

// MARK: - Compact platform (Live Activity parity: P5, P5 | P6)

enum WidgetCompactPlatform {
    static func hasKnownPlatform(_ raw: String?) -> Bool {
        compactLabel(raw) != "P–"
    }

    static func compactLabel(_ raw: String?) -> String {
        guard let raw else { return "P–" }
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "P–" }

        let prefixes = [
            "Scheduled platform ", "Scheduled Platform ",
            "Predicted platform ", "Predicted Platform ",
            "Platform ", "Plat ", "Track ", "P ",
        ]
        for prefix in prefixes where text.lowercased().hasPrefix(prefix.lowercased()) {
            text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }

        if text == "-" || text == "--" || text == "–" || text == "—" { return "P–" }

        if let dotRange = text.range(of: "·") {
            text = String(text[..<dotRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let wasRange = text.range(of: " was ", options: .caseInsensitive) {
            text = String(text[..<wasRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let tokens = text
            .replacingOccurrences(of: " and ", with: "&", options: .caseInsensitive)
            .replacingOccurrences(of: "/", with: "&")
            .split(separator: "&", omittingEmptySubsequences: true)
            .map { String($0).trimmingCharacters(in: .whitespaces).uppercased() }
            .filter { !$0.isEmpty }

        if tokens.count >= 2 {
            return tokens.prefix(3).map { token in
                token.hasPrefix("P") ? token : "P\(token)"
            }.joined(separator: " | ")
        }
        if let one = tokens.first {
            return one.hasPrefix("P") ? one : "P\(one)"
        }
        if text.allSatisfy(\.isNumber) { return "P\(text)" }
        return text.count <= 4 ? (text.hasPrefix("P") ? text : "P\(text)") : "P–"
    }

    /// Medium/large widgets — `Platform 5`, `Platform 5 | 6`, or `Likely 5` for our guess.
    static func fullLabel(_ raw: String?, certainty: PlatformCertainty = .confirmed) -> String {
        let compact = compactLabel(raw)
        guard compact != "P–" else { return String(localized: "Platform --", comment: "Widget placeholder for an unknown platform") }

        let numbers = compact
            .split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .map { token -> String in
                token.hasPrefix("P") ? String(token.dropFirst()) : token
            }
        if certainty == .likely {
            return String(localized: "Likely \(numbers.joined(separator: " | "))", comment: "Widget platform label when the app guesses the platform from past days, e.g. 'Likely 5'. Keep short; do not translate the number.")
        }
        return String(localized: "Platform \(numbers.joined(separator: " | "))", comment: "Widget platform label, e.g. 'Platform 5' or 'Platform 5 | 6'. Do not translate the platform numbers.")
    }
}

/// Routes / Union parity: confirmed = yellow + walk; scheduled = gradient + calendar; likely = dashed + sparkles.
struct WidgetCompactPlatformPill: View {
    @Environment(\.widgetFamily) private var family

    let platformText: String?
    var certainty: PlatformCertainty = .confirmed
    var usesPlaceholder: Bool = false
    var compact: Bool = true
    var useFullPlatformLabel: Bool = false
    /// Text-height chip for medium/large list rows (no tall capsule).
    var inlineWithText: Bool = false
    var labelFontSizeOverride: CGFloat?
    /// Small widget: shares a row with the status pill, so it gives up width first.
    var tight: Bool = false

    private var label: String {
        if usesPlaceholder {
            return useFullPlatformLabel ? String(localized: "Platform --", comment: "Widget placeholder for an unknown platform") : "P–"
        }
        if useFullPlatformLabel {
            return WidgetCompactPlatform.fullLabel(platformText, certainty: certainty)
        }
        return WidgetCompactPlatform.compactLabel(platformText)
    }

    private var labelFontSize: CGFloat {
        if let labelFontSizeOverride { return labelFontSizeOverride }
        if useFullPlatformLabel { return compact ? 12 : 13 }
        return compact ? 14 : 15
    }

    private var iconSpacing: CGFloat { inlineWithText || tight ? 3 : 5 }

    private var horizontalPadding: CGFloat {
        if inlineWithText { return 8 }
        if tight { return 6 }
        if family == .systemLarge, useFullPlatformLabel { return 14 }
        return compact ? 10 : 11
    }

    private var verticalPadding: CGFloat {
        if inlineWithText { return 2.5 }
        if family == .systemLarge, useFullPlatformLabel { return 9 }
        return compact ? 6 : 7
    }
    /// Thicker on the small widget so the outline stays visible.
    private var outlineWidth: CGFloat { family == .systemSmall ? 2 : 1.2 }
    private var sparklesSize: CGFloat { max(10, labelFontSize - 2) }

    private var isKnown: Bool {
        !usesPlaceholder && WidgetCompactPlatform.hasKnownPlatform(platformText)
    }

    private var shown: PlatformCertainty { isKnown ? certainty : .confirmed }

    var body: some View {
        Group {
            if shown == .confirmed {
                confirmedOrPendingChip
            } else {
                unconfirmedChip
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(1)
        .accessibilityLabel(pillAccessibilityLabel)
    }

    private var pillAccessibilityLabel: String {
        guard isKnown else { return String(localized: "Platform unknown", comment: "Accessibility label when the platform is unknown") }
        let platform = String(localized: "Platform \(WidgetCompactPlatform.compactLabel(platformText))", comment: "Accessibility label for a known platform. Do not translate the platform value.")
        switch shown {
        case .confirmed: return platform
        case .scheduled: return String(localized: "\(platform), scheduled, not confirmed", comment: "VoiceOver label for a platform from GO's timetable. The value is e.g. 'Platform 5'.")
        case .likely: return String(localized: "\(platform), likely, not confirmed", comment: "VoiceOver label for a platform the app guesses from past days. The value is e.g. 'Platform 5'.")
        }
    }

    private var unconfirmedChip: some View {
        HStack(spacing: iconSpacing) {
            Image(systemName: shown.symbolName)
                .font(.system(size: sparklesSize, weight: .semibold))
            Text(label)
                .font(.system(size: labelFontSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(WidgetShellTheme.primaryText)
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .background {
            if shown == .likely {
                RoundedRectangle(cornerRadius: family == .systemSmall ? 5 : 20)
                    .strokeBorder(WidgetShellTheme.secondaryText.opacity(0.7), style: StrokeStyle(lineWidth: outlineWidth, dash: [3, 2.5]))
            }
        }
        .widgetScheduledPlatformAppearance(active: shown == .scheduled, borderLineWidth: outlineWidth)
    }

    private var confirmedOrPendingChip: some View {
        HStack(spacing: iconSpacing) {
            if isKnown {
                Image(systemName: "figure.walk")
                    .font(.system(size: max(10, labelFontSize - 2), weight: .semibold))
            }
            Text(label)
                .font(.system(size: labelFontSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
            .foregroundStyle(Color.black.opacity(isKnown ? 1 : 0.55))
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background {
                RoundedRectangle(cornerRadius: family == .systemSmall ? 5 : 20)
                    .fill(
                        isKnown
                            ? WidgetShellTheme.platformFill
                            : WidgetShellTheme.fieldBackground.opacity(0.72)
                    )
            }
    }
}

struct WidgetSimpleDepartureRow: View {
    let departDate: Date
    let status: DepartureStatus
    let statusDetail: String?
    let platformText: String?
    let usesPlatformPlaceholder: Bool
    let platformCertainty: PlatformCertainty
    let showInlinePlatform: Bool
    let timeFontSize: CGFloat
    let useFullPlatformLabel: Bool
    var listStyle: WidgetListRowStyle?
    let timeFormat: AppSettings.TimeFormat

    var body: some View {
        HStack(alignment: .center, spacing: listStyle == nil ? 8 : 10) {
            Text(departDate.formattedTransitTime(using: timeFormat))
                .font(WidgetShellTheme.departureTimeFont(size: timeFontSize))
                .foregroundStyle(WidgetShellTheme.primaryText)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: listStyle?.timeColumnWidth, alignment: .leading)
                .fixedSize(horizontal: listStyle == nil, vertical: false)
                .layoutPriority(1)

            if showInlinePlatform {
                WidgetCompactPlatformPill(
                    platformText: platformText,
                    certainty: platformCertainty,
                    usesPlaceholder: usesPlatformPlaceholder,
                    useFullPlatformLabel: useFullPlatformLabel,
                    inlineWithText: listStyle != nil,
                    labelFontSizeOverride: listStyle?.platformFontSize
                )
            }

            Spacer(minLength: 4)

            WidgetSimpleStatusLabel(
                status: status,
                statusDetail: statusDetail,
                fontSize: listStyle?.secondaryFontSize ?? 14
            )
        }
        .frame(height: listStyle?.rowHeight)
    }
}

// MARK: - Departure list (top-aligned on large)

private struct WidgetDepartureList<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: WidgetShellTheme.departureListRowSpacing(family: family)) {
            content()
        }
        .padding(.top, WidgetShellTheme.departureListTopSpacing(family: family))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Routes board

struct WidgetRouteBoard: View {
    @Environment(\.widgetFamily) private var family
    let selection: WidgetRouteSelection
    let departures: [WidgetDepartureItem]
    let timeFormat: AppSettings.TimeFormat
    let updated: Date

    private var rowLimit: Int {
        switch family {
        case .systemSmall: return 1
        case .systemMedium: return 3
        case .systemLarge: return 5
        default: return 3
        }
    }

    private var rows: [WidgetDepartureItem] {
        let upcoming = departures.filter { $0.status != .departed }
        let source = upcoming.isEmpty ? departures : upcoming
        return Array(source.prefix(rowLimit))
    }

    private var corridorTitle: String {
        WidgetSimpleFormatting.corridorLabel(from: selection.fromStation, to: selection.toStation)
    }

    private var showsUpdatedInHeader: Bool {
        family == .systemMedium || family == .systemLarge
    }

    var body: some View {
        WidgetContainer {
            VStack(alignment: .leading, spacing: 0) {
                WidgetSimpleCorridorHeader(
                    title: corridorTitle,
                    stops: (selection.fromStation.widgetShortName, selection.toStation.widgetShortName),
                    lineColor: WidgetRouteSpine.color(forLineCode: rows.first?.lineCode),
                    updated: showsUpdatedInHeader ? updated : nil,
                    timeFormat: showsUpdatedInHeader ? timeFormat : nil
                )

                if rows.isEmpty {
                    Spacer(minLength: 0)
                    Text("No upcoming departures")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(WidgetShellTheme.secondaryText)
                    Spacer(minLength: 0)
                } else if family == .systemSmall, let next = rows.first {
                    Spacer(minLength: 8)
                    smallNextDeparture(next)
                    Spacer(minLength: 8)
                } else {
                    WidgetDepartureList {
                        ForEach(rows) { dep in
                            WidgetSimpleDepartureRow(
                                departDate: dep.departDate,
                                status: dep.status,
                                statusDetail: dep.statusDetail,
                                platformText: dep.badgeText,
                                usesPlatformPlaceholder: dep.usesPlatformPlaceholder,
                                platformCertainty: dep.platformCertainty,
                                showInlinePlatform: true,
                                timeFontSize: WidgetListRowStyle.forFamily(family)?.timeFontSize
                                    ?? WidgetShellTheme.departureRowTimeSize(family: family),
                                useFullPlatformLabel: WidgetShellTheme.usesFullPlatformLabel(family: family),
                                listStyle: WidgetListRowStyle.forFamily(family),
                                timeFormat: timeFormat
                            )
                        }
                    }
                }

                if !showsUpdatedInHeader {
                    WidgetSimpleUpdatedFooter(updated: updated, timeFormat: timeFormat)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(WidgetShellTheme.contentPadding(for: family))
        }
    }

    @ViewBuilder
    private func smallNextDeparture(_ dep: WidgetDepartureItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(dep.departDate.formattedTransitTime(using: timeFormat))
                .font(WidgetShellTheme.departureTimeFont(size: WidgetShellTheme.smallHeroTimeSize))
                .foregroundStyle(WidgetShellTheme.primaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                WidgetCompactPlatformPill(
                    platformText: dep.badgeText,
                    certainty: dep.platformCertainty,
                    usesPlaceholder: dep.usesPlatformPlaceholder,
                    labelFontSizeOverride: 13,
                    tight: true
                )
                WidgetSimpleStatusLabel(
                    status: dep.status,
                    statusDetail: dep.statusDetail,
                    fontSize: 13
                )
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

// MARK: - My Trips board

struct WidgetMyTrainsBoard: View {
    @Environment(\.widgetFamily) private var family
    let trains: [TripReminderPayload]
    let timeFormat: AppSettings.TimeFormat
    let updated: Date

    private var rowLimit: Int {
        switch family {
        case .systemSmall: return 1
        case .systemMedium: return 3
        case .systemLarge: return 5
        default: return 3
        }
    }

    private var rows: [TripReminderPayload] {
        Array(trains.prefix(rowLimit))
    }

    private var headerTitle: String {
        guard let train = trains.first else { return String(localized: "My Trips", comment: "Widget header title when no trips are configured") }
        return WidgetSimpleFormatting.corridorLabel(
            fromCode: train.fromCode,
            toCode: train.toCode,
            fallback: train.routeLabel
        )
    }

    private var showsUpdatedInHeader: Bool {
        family == .systemMedium || family == .systemLarge
    }

    var body: some View {
        WidgetContainer {
            VStack(alignment: .leading, spacing: 0) {
                WidgetSimpleCorridorHeader(
                    title: headerTitle,
                    stops: trains.first.flatMap {
                        WidgetSimpleFormatting.corridorStops(fromCode: $0.fromCode, toCode: $0.toCode)
                    },
                    lineColor: WidgetRouteSpine.color(forLineCode: trains.first?.lineCode),
                    updated: showsUpdatedInHeader ? updated : nil,
                    timeFormat: showsUpdatedInHeader ? timeFormat : nil
                )

                if rows.isEmpty {
                    Spacer(minLength: 0)
                    Text("No trips added")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(WidgetShellTheme.primaryText)
                    Text("Tap to plan a trip")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(WidgetShellTheme.secondaryText)
                    Spacer(minLength: 0)
                } else if family == .systemSmall, let train = rows.first {
                    Spacer(minLength: 8)
                    smallTrain(train)
                    Spacer(minLength: 8)
                } else {
                    WidgetDepartureList {
                        ForEach(rows) { train in
                            trainRow(
                                train,
                                showPlatform: true,
                                timeFontSize: WidgetListRowStyle.forFamily(family)?.timeFontSize
                                    ?? WidgetShellTheme.departureRowTimeSize(family: family)
                            )
                        }
                    }
                }

                if !showsUpdatedInHeader {
                    WidgetSimpleUpdatedFooter(updated: updated, timeFormat: timeFormat)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(WidgetShellTheme.contentPadding(for: family))
        }
    }

    @ViewBuilder
    private func smallTrain(_ train: TripReminderPayload) -> some View {
        let status = DepartureStatus(fromString: train.statusLabel)
        VStack(alignment: .leading, spacing: 12) {
            Text(train.departureDate.formattedTransitTime(using: timeFormat))
                .font(WidgetShellTheme.departureTimeFont(size: WidgetShellTheme.smallHeroTimeSize))
                .foregroundStyle(WidgetShellTheme.primaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                WidgetCompactPlatformPill(
                    platformText: train.platformText,
                    certainty: PlatformCertainty(token: train.platformText),
                    usesPlaceholder: train.platformText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true,
                    labelFontSizeOverride: 13,
                    tight: true
                )
                WidgetSimpleStatusLabel(status: status, statusDetail: train.statusDetail, fontSize: 13)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func trainRow(_ train: TripReminderPayload, showPlatform: Bool, timeFontSize: CGFloat = 18) -> some View {
        let status = DepartureStatus(fromString: train.statusLabel)
        let placeholder = train.platformText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
        return WidgetSimpleDepartureRow(
            departDate: train.departureDate,
            status: status,
            statusDetail: train.statusDetail,
            platformText: train.platformText,
            usesPlatformPlaceholder: placeholder,
            platformCertainty: PlatformCertainty(token: train.platformText),
            showInlinePlatform: showPlatform,
            timeFontSize: timeFontSize,
            useFullPlatformLabel: WidgetShellTheme.usesFullPlatformLabel(family: family),
            listStyle: WidgetListRowStyle.forFamily(family),
            timeFormat: timeFormat
        )
    }
}

struct WidgetBoardPremiumLockedView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        WidgetContainer {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(verbatim: "GO transit watch Pro")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(WidgetShellTheme.secondaryText)
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WidgetShellTheme.tertiaryText)
                }
                Text("Unlock widgets")
                    .font(.system(size: family == .systemSmall ? 14 : 20, weight: .bold))
                    .foregroundStyle(WidgetShellTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .allowsTightening(true)
                Text("Live departures and platforms on your Home Screen.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(WidgetShellTheme.secondaryText)
                    .lineLimit(family == .systemSmall ? 3 : 4)
                Spacer(minLength: 0)
            }
            .padding(WidgetShellTheme.contentPadding(for: family))
        }
        .widgetURL(SharedDefaults.paywallURL(source: .lockedWidget))
    }
}

// MARK: - Scheduled platform chip styling (widget module)

private enum WidgetScheduledPlatformPalette {
    static let colors: [Color] = [
        Color(hex: "#FFB300"),
        Color(hex: "#FF5E3A"),
        Color(hex: "#FF2D55"),
        Color(hex: "#AF52DE"),
        Color(hex: "#FF2D55"),
        Color(hex: "#FF5E3A"),
        Color(hex: "#FFB300"),
    ]

    static let staticGradient = LinearGradient(
        colors: [
            Color(hex: "#FFB300"),
            Color(hex: "#FF3B30"),
            Color(hex: "#FF2D55"),
            Color(hex: "#AF52DE"),
        ],
        startPoint: .leading,
        endPoint: .trailing
    )
}

private struct WidgetScheduledPlatformGradientSlab: View {
    let phase: CGFloat
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let gradientWidth = max(width * 2.5, 140)
            let maxOffset = (gradientWidth - width) * 0.45

            Group {
                if reduceMotion {
                    WidgetScheduledPlatformPalette.staticGradient
                } else {
                    LinearGradient(
                        colors: WidgetScheduledPlatformPalette.colors,
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: gradientWidth, height: height)
                    .position(x: width / 2, y: height / 2)
                    .offset(x: (phase * 2 - 1) * maxOffset, y: 0)
                }
            }
            .frame(width: width, height: height)
        }
    }
}

private struct WidgetScheduledPlatformCapsuleBorder: View {
    var lineWidth: CGFloat = 1.2
    let phase: CGFloat
    @Environment(\.widgetFamily) private var family
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        WidgetScheduledPlatformGradientSlab(phase: phase, reduceMotion: reduceMotion)
            .mask {
                RoundedRectangle(cornerRadius: family == .systemSmall ? 5 : 20)
                    .strokeBorder(lineWidth: lineWidth)
            }
            .allowsHitTesting(false)
    }
}

private struct WidgetScheduledPlatformTextGradientModifier: ViewModifier {
    let active: Bool
    let phase: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            content
                .opacity(0)
                .overlay {
                    WidgetScheduledPlatformGradientSlab(phase: phase, reduceMotion: reduceMotion)
                        .allowsHitTesting(false)
                }
                .mask(content)
        } else {
            content
        }
    }
}

private struct WidgetScheduledPlatformAppearanceModifier: ViewModifier {
    let active: Bool
    var borderLineWidth: CGFloat = 1.2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .modifier(WidgetScheduledPlatformTextGradientModifier(active: active, phase: phase))
            .background {
                if active {
                    WidgetScheduledPlatformCapsuleBorder(lineWidth: borderLineWidth, phase: phase)
                        .padding(1)
                }
            }
            .onAppear {
                guard active, !reduceMotion, phase == 0 else { return }
                withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                    phase = 1
                }
            }
            .onChange(of: active) { _, isActive in
                guard isActive, !reduceMotion else { return }
                if isActive, phase == 0 {
                    withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                        phase = 1
                    }
                }
            }
    }
}

private extension View {
    /// Widget copy of `Shared/ScheduledPlatformGradient.swift` (widget target does not compile that file).
    func widgetScheduledPlatformAppearance(active: Bool, borderLineWidth: CGFloat = 1.2) -> some View {
        modifier(WidgetScheduledPlatformAppearanceModifier(active: active, borderLineWidth: borderLineWidth))
    }
}
