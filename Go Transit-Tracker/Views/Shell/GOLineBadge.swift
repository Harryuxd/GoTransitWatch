//
//  GOLineBadge.swift
//  Go Transit-Tracker
//
//  Small line identifier used in the V2 lists: the GO logo tinted to the line
//  color plus the line abbreviation (LW, KI, LE …). Replaces the old colored
//  dot + "GO 1234" treatment.
//

import SwiftUI

/// CN Tower tab glyph reused in list rows (Search, Union empty state, …).
struct ShellUnionTowerIcon: View {
    var height: CGFloat = 20
    var tint: Color = ShellTheme.primaryText

    var body: some View {
        Image("UnionTower")
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(height: height)
            .foregroundStyle(tint)
            .accessibilityLabel("Union Station")
    }
}

/// UP Express wordmark — template asset; use `ShellTheme.primaryText` (white on dark chrome).
struct ShellUPExpressLogo: View {
    var height: CGFloat = 28
    var tint: Color = ShellTheme.primaryText

    var body: some View {
        Image("UPExpressLogo")
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(height: height)
            .foregroundStyle(tint)
            .accessibilityLabel("UP Express")
    }
}

struct GOLineBadge: View {
    enum Layout {
        /// Logo and line code on one row (lists, corridor rows).
        case inline
        /// Line code under the logo (trip detail header).
        case stacked
    }

    let lineCode: String?
    var logoHeight: CGFloat = 13
    var fontSize: CGFloat = 13
    var layout: Layout = .inline
    /// Overrides the line colour (e.g. white on a line-coloured tile).
    var tint: Color? = nil

    private var normalizedCode: String {
        (lineCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private var isUPExpress: Bool {
        normalizedCode == UPExpressBrand.routeID
    }

    private var line: GOLine? { GOLine.find(code: lineCode) }
    private var color: Color { tint ?? line?.displayColor ?? Color("TransitGreen") }

    /// GO bus routes are numeric (e.g. 40, 41, 37) and have no `GOLine` match.
    private var isBus: Bool {
        line == nil && !isUPExpress && (normalizedCode.first?.isNumber ?? false)
    }

    private var busColor: Color { Color("TransitGreen") }

    var body: some View {
        Group {
            if isUPExpress {
                upExpressBadge
            } else if isBus {
                busBadge
            } else {
                switch layout {
                case .inline:
                    HStack(spacing: 5) {
                        logoMark
                        lineAbbreviation
                    }
                case .stacked:
                    VStack(spacing: 3) {
                        logoMark
                        lineAbbreviation
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabelText)
    }

    private var accessibilityLabelText: String {
        if isUPExpress { return UPExpressBrand.displayName }
        if isBus { return String(localized: "GO bus route \(normalizedCode)") }
        if let line { return String(localized: "\(line.name) line") }
        return String(localized: "GO line")
    }

    @ViewBuilder
    private var busBadge: some View {
        ShellBusRouteBadge(number: normalizedCode, numberSize: max(fontSize - 1, 11))
    }

    @ViewBuilder
    private var upExpressBadge: some View {
        let markHeight = max(logoHeight, layout == .stacked ? logoHeight : 14)
        switch layout {
        case .inline:
            ShellUPExpressLogo(height: markHeight, tint: tint ?? Color.upBlue)
        case .stacked:
            // Trip detail header: wordmark only (no redundant "UP" under the logo).
            ShellUPExpressLogo(height: markHeight + 2, tint: tint ?? Color.upBlue)
        }
    }

    private var logoMark: some View {
        Image("GO_Transit_white")
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(height: logoHeight)
            .foregroundStyle(color)
    }

    private var lineAbbreviation: some View {
        Text(line?.shortName ?? "GO")
            .font(.system(size: fontSize, weight: .bold))
            .foregroundStyle(color)
    }
}

/// GO bus route badge — flat corridor-colour capsule with inline `bus.fill` +
/// route number (Main Screens Figma node 203:1003). Same information layout as
/// `GOLineBadge` (mark beside code), but the mark sits on a solid GO-assigned
/// fill (`GOBusRouteColor`) with contrasting icon and text. Metrics scale from
/// `numberSize` (design reference: 22pt number).
struct ShellBusRouteBadge: View {
    @Environment(\.usesSearchBusBadgeColors) private var usesSearchBusBadgeColors

    let number: String
    var numberSize: CGFloat = 22
    var vertical: Bool = false

    private static let designNumberSize: CGFloat = 22

    private var iconHeight: CGFloat { vertical ? numberSize : numberSize * (13.1 / Self.designNumberSize) }
    private var horizontalPadding: CGFloat { numberSize * (11 / Self.designNumberSize) }
    private var verticalPadding: CGFloat { numberSize * (6 / Self.designNumberSize) }
    private var contentSpacing: CGFloat { numberSize * (6 / Self.designNumberSize) }

    var body: some View {
        (vertical ? AnyLayout(VStackLayout(spacing: contentSpacing)) : AnyLayout(HStackLayout(spacing: contentSpacing))) {
            Image(systemName: "bus.fill")
                .font(.system(size: iconHeight, weight: .semibold))
            Text(number)
                .font(.system(size: numberSize, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(usesSearchBusBadgeColors ? BusRouteTint.searchInk(number) : BusRouteTint.onFill(number))
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .background(usesSearchBusBadgeColors ? BusRouteTint.searchFill(number) : GOBusRouteColor.fill(for: number), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("GO bus route \(number)")
    }
}

enum ShellPlatformChipStyle {
    /// Yellow Live Activity–style capsule (trip detail, legacy emphasis).
    case filled
    /// Square outline: dark stroke + text in light mode, white in dark mode.
    case outlined
    /// Platform chip for colored ride cards. The icon still indicates certainty.
    case onRoute
}

/// Platform label chip. Known platforms use yellow; pending / Pro / empty use grey.
struct ShellPlatformChip: View {
    @Environment(\.colorScheme) private var colorScheme

    let platformText: String?
    var isBus: Bool = false
    var style: ShellPlatformChipStyle = .filled
    /// Trip-detail corridor card (largest filled capsule).
    var large: Bool = false
    /// Train list rows (My Trips, Union, Home) — same size everywhere.
    var listRow: Bool = false
    /// Dense history rows: `P4 | P5` instead of `Platform 4 | 5`.
    var compactPlatformLabel: Bool = false

    static let pendingZone = "Zone --"

    /// GO buses board at gates, zones and bays only at stations and bus terminals (letter
    /// codes such as UN or SQ). A numbered curb stop has none, so it never gets a
    /// placeholder or a Pro chip; a real posted label still shows.
    nonisolated static func busStopHasBoardingAreas(_ stopCode: String?) -> Bool {
        guard let code = stopCode?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty else { return false }
        return !code.allSatisfy(\.isNumber)
    }

    /// The chip text for a bus boarding stop, or nil when that stop has no boarding areas
    /// and nothing real is posted (hides "Gate --" and the Pro lock at curb stops).
    static func busChipText(_ raw: String?, stopCode: String?) -> String? {
        if busStopHasBoardingAreas(stopCode) || displayLabel(raw, isBus: true) != nil { return raw }
        return nil
    }
    private static let fill = Color("BadgeYellow")
    private static let pendingFill = ShellTheme.fieldBackground

    private var iconSize: CGFloat {
        if large { return 12 }
        if listRow { return 10 }
        return 9
    }

    private var iconWeight: Font.Weight {
        if listRow { return .semibold }
        return .bold
    }

    private var textSize: CGFloat {
        if large { return 14 }
        if listRow { return 12 }
        return style == .outlined ? 12 : 11
    }

    private var textWeight: Font.Weight {
        if listRow { return .semibold }
        return .heavy
    }

    private var hPadding: CGFloat {
        if large { return 9 }
        if listRow { return 8 }
        return style == .outlined ? 7 : 7
    }

    private var vPadding: CGFloat {
        if large { return 5 }
        if listRow { return 4 }
        return style == .outlined ? 4 : 3
    }

    private var outlineInk: Color {
        colorScheme == .dark ? .white : ShellTheme.primaryText
    }

    private var presentation: PlatformChipPresentation {
        Self.presentation(for: platformText, isBus: isBus)
    }

    private var chipLabel: String {
        let label = presentation.label
        if compactPlatformLabel, !isBus, presentation.isKnown,
           label.hasPrefix("Platform ") {
            return label.dropFirst("Platform ".count)
                .split(separator: "|")
                .map { "P" + $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: " | ")
        }
        if presentation.certainty == .likely, presentation.isKnown, label.hasPrefix("Platform ") || label.hasPrefix("Gate ") {
            let number = label.split(separator: " ", maxSplits: 1).last.map(String.init) ?? label
            return String(localized: "Likely \(number)", comment: "Platform chip when the app guesses the platform from past days, e.g. 'Likely 9'. Keep short; do not translate the number.")
        }
        return Self.localizedChipLabel(label)
    }

    private var chipAccessibilityLabel: String {
        let label = Self.localizedChipLabel(presentation.accessibilityLabel)
        guard presentation.isKnown else { return label }
        switch presentation.certainty {
        case .confirmed: return label
        case .scheduled: return String(localized: "\(label), scheduled, not confirmed", comment: "VoiceOver label for a platform from GO's timetable. The value is e.g. 'Platform 5'.")
        case .likely: return String(localized: "\(label), likely, not confirmed", comment: "VoiceOver label for a platform the app guesses from past days. The value is e.g. 'Platform 5'.")
        }
    }

    private static func localizedChipLabel(_ label: String) -> String {
        if label == ProFeatureGate.noPlatformInfoBadge {
            return String(localized: "No platform info")
        }
        if label == "Platform --" {
            return String(localized: "Platform --")
        }
        if label == "Gate --" {
            return String(localized: "Gate --")
        }
        if label == pendingZone {
            return String(localized: "Zone --", comment: "Grey chip on a Union bus whose boarding zone is not posted yet")
        }
        if label.hasPrefix("Platform ") {
            let tail = String(label.dropFirst("Platform ".count))
            return String(localized: "Platform \(tail)")
        }
        if label.hasPrefix("Gate ") {
            let tail = String(label.dropFirst("Gate ".count))
            return String(localized: "Gate \(tail)")
        }
        if label.hasPrefix("Zone ") {
            let tail = String(label.dropFirst("Zone ".count))
            return String(localized: "Zone \(tail)", comment: "Union bus boarding zone, e.g. Zone A. The letter is posted on the terminal board.")
        }
        return label
    }

    var body: some View {
        Group {
            switch style {
            case .filled, .onRoute:
                filledChip(
                    label: chipLabel,
                    isKnown: presentation.isKnown,
                    certainty: presentation.certainty,
                    isLocked: presentation.isLocked
                )
            case .outlined where presentation.isKnown:
                HStack(spacing: 4) {
                    if presentation.isScheduled {
                        Image(systemName: presentation.certainty.symbolName)
                            .font(.system(size: iconSize, weight: iconWeight))
                    }
                    Text(chipLabel)
                        .font(.system(size: textSize, weight: textWeight, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .foregroundStyle(presentation.certainty == .scheduled ? AnyShapeStyle(Color.primary) : AnyShapeStyle(outlineInk))
                .padding(.horizontal, hPadding)
                .padding(.vertical, vPadding)
                .background {
                    switch presentation.certainty {
                    case .confirmed: Capsule().stroke(outlineInk, lineWidth: 1.5)
                    case .scheduled: EmptyView()
                    case .likely: Self.likelyOutline
                    }
                }
                .scheduledPlatformAppearance(active: presentation.certainty == .scheduled, borderLineWidth: 1.2)
            default:
                filledChip(
                    label: Self.localizedChipLabel(presentation.label),
                    isKnown: false,
                    isLocked: presentation.isLocked
                )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(chipAccessibilityLabel)
    }

    private func filledChip(
        label: String,
        isKnown: Bool,
        certainty: PlatformCertainty = .confirmed,
        isLocked: Bool = false
    ) -> some View {
        let isConfirmed = isKnown && certainty == .confirmed
        return HStack(spacing: 4) {
            if certainty != .confirmed {
                Image(systemName: certainty.symbolName)
                    .font(.system(size: iconSize, weight: iconWeight))
            } else {
                Image(systemName: "figure.walk")
                    .font(.system(size: iconSize, weight: iconWeight))
            }
            if isLocked {
                Text(isBus ? String(localized: "Gate") : String(localized: "Platform"))
                    .font(.system(size: textSize, weight: textWeight, design: .rounded))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "lock.fill")
                    .font(.system(size: textSize, weight: iconWeight))
            } else {
                Text(label)
                    .font(.system(size: textSize, weight: textWeight, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(listRow || large ? 1.0 : 0.75)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .foregroundStyle(
            style == .onRoute ? AnyShapeStyle(isConfirmed ? Color.black : Color.white) :
            certainty == .scheduled ? AnyShapeStyle(Color.primary) :
            certainty == .likely ? AnyShapeStyle(ShellTheme.primaryText) :
            (isKnown ? AnyShapeStyle(Color.black) : AnyShapeStyle(ShellTheme.secondaryText))
        )
        .padding(.horizontal, hPadding)
        .padding(.vertical, vPadding)
        .background {
            if style == .onRoute {
                if isConfirmed {
                    Capsule().fill(Self.fill)
                } else {
                    Capsule().fill(Color.black.opacity(0.20))
                        .overlay {
                            Capsule().strokeBorder(
                                Color.white.opacity(0.10),
                                style: StrokeStyle(lineWidth: 2, dash: certainty == .likely ? [3, 2.5] : [])
                            )
                        }
                }
            } else if certainty == .likely {
                Self.likelyOutline
            } else if certainty == .confirmed {
                if isKnown {
                    Capsule()
                        .fill(Self.fill)
                } else {
                    Capsule()
                        .fill(Self.pendingFill)
                }
            }
        }
        .scheduledPlatformAppearance(active: style != .onRoute && certainty == .scheduled, borderLineWidth: 1.2)
    }

    /// Dashed grey: our guess, so it never looks like GO said it.
    private static var likelyOutline: some View {
        Capsule().strokeBorder(ShellTheme.secondaryText.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5]))
    }

    private struct PlatformChipPresentation {
        let label: String
        let isKnown: Bool
        var certainty: PlatformCertainty = .confirmed
        var isScheduled: Bool { certainty != .confirmed }
        /// Pro-gated for free riders — render a lock glyph in place of the number.
        var isLocked: Bool = false
        let accessibilityLabel: String
    }

    private static func presentation(for raw: String?, isBus: Bool = false) -> PlatformChipPresentation {
        let trimmedRaw = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedRaw.caseInsensitiveCompare(ProFeatureGate.noPlatformInfoBadge) == .orderedSame {
            return PlatformChipPresentation(
                label: ProFeatureGate.noPlatformInfoBadge,
                isKnown: false,
                accessibilityLabel: String(localized: "No platform information available for this trip")
            )
        }

        if let label = displayLabel(raw, isBus: isBus) {
            let certainty = PlatformCertainty(token: raw)
            return PlatformChipPresentation(
                label: label,
                isKnown: true,
                certainty: certainty,
                accessibilityLabel: label
            )
        }

        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed == pendingZone {
            return PlatformChipPresentation(
                label: pendingZone,
                isKnown: false,
                accessibilityLabel: String(localized: "Zone not available yet", comment: "VoiceOver label for a Union bus whose boarding zone is not posted yet")
            )
        }
        if trimmed.caseInsensitiveCompare(ProFeatureGate.lockedPlatformBadge) == .orderedSame {
            return PlatformChipPresentation(
                label: ProFeatureGate.lockedPlatformBadge,
                isKnown: false,
                isLocked: true,
                accessibilityLabel: isBus ? String(localized: "Gate numbers require GO transit watch Pro") : String(localized: "Platform numbers require GO transit watch Pro")
            )
        }

        return PlatformChipPresentation(
            label: isBus ? "Gate --" : "Platform --",
            isKnown: false,
            accessibilityLabel: isBus ? String(localized: "Gate not available yet") : String(localized: "Platform not available yet")
        )
    }

    /// Not confirmed: GO's timetable or our own guess.
    static func isScheduledPlatform(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return PlatformCertainty(token: raw) != .confirmed
    }

    /// A late schedule lookup must not replace an already-confirmed platform.
    static func preferredPlatform(live: String?, schedule: String?, fallback: String?) -> String? {
        let candidates = [live, schedule, fallback].compactMap { raw -> String? in
            guard let raw, displayLabel(raw) != nil else { return nil }
            return raw
        }
        // Most certain wins; ties keep the live > schedule > fallback order.
        let best = candidates.map { PlatformCertainty(token: $0) }.max()
        return candidates.first { PlatformCertainty(token: $0) == best }
    }

    /// e.g. `5` → `Platform 5` (train) or `Gate 5` (bus), `5 & 6` → `Platform 5 | 6`, `Zone A` → `Zone A`.
    static func displayLabel(_ raw: String?, isBus: Bool = false) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == "—" || trimmed == "--" || trimmed == "Platform --" || trimmed == "Platform —" || trimmed == "Gate --" || trimmed == "Gate —" || trimmed == "Zone --" {
            return nil
        }
        if trimmed.caseInsensitiveCompare(ProFeatureGate.lockedPlatformBadge) == .orderedSame {
            return nil
        }
        if trimmed.caseInsensitiveCompare(ProFeatureGate.noPlatformInfoBadge) == .orderedSame {
            return trimmed
        }

        let lower = trimmed.lowercased()
        if lower.hasPrefix("zone ") || lower.hasPrefix("gate ") || lower.hasPrefix("bay ") {
            return trimmed
        }

        guard let number = ShellTripFactory.platformNumber(from: raw)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !number.isEmpty else { return nil }

        let separators = CharacterSet(charactersIn: "&/,")
        let tokens = number
            .components(separatedBy: separators)
            .map { stripLeadingPlatformLetter($0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.isEmpty }
        guard let first = tokens.first else { return nil }
        let prefix = isBus ? "Gate " : "Platform "
        if tokens.count >= 2 {
            return prefix + tokens.prefix(3).joined(separator: " | ")
        }
        return "\(prefix)\(first)"
    }

    private static func stripLeadingPlatformLetter(_ value: String) -> String {
        var clean = value
        if clean.lowercased().hasPrefix("scheduled platform ") {
            clean = String(clean.dropFirst(19)).trimmingCharacters(in: .whitespaces)
        } else if clean.lowercased().hasPrefix("platform ") {
            clean = String(clean.dropFirst(9)).trimmingCharacters(in: .whitespaces)
        } else if clean.lowercased().hasPrefix("scheduled gate ") {
            clean = String(clean.dropFirst(15)).trimmingCharacters(in: .whitespaces)
        } else if clean.lowercased().hasPrefix("gate ") {
            clean = String(clean.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        }
        guard clean.count > 1, clean.uppercased().hasPrefix("P") || clean.uppercased().hasPrefix("G"),
              clean.dropFirst().first?.isNumber == true else {
            return clean
        }
        return String(clean.dropFirst())
    }
}
