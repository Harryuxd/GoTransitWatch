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

    private var normalizedCode: String {
        (lineCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private var isUPExpress: Bool {
        normalizedCode == UPExpressBrand.routeID
    }

    private var line: GOLine? { GOLine.find(code: lineCode) }
    private var color: Color { (line?.displayColor ?? Color("TransitGreen")) }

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
        if isBus { return "GO bus route \(normalizedCode)" }
        if let line { return "\(line.name) line" }
        return "GO line"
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
            ShellUPExpressLogo(height: markHeight, tint: Color.upBlue)
        case .stacked:
            VStack(spacing: 3) {
                ShellUPExpressLogo(height: markHeight, tint: Color.upBlue)
                Text("UP")
                    .font(.system(size: fontSize, weight: .bold))
                    .foregroundStyle(Color.upBlue)
            }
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
/// fill (`GOBusRouteColor`) with white icon and text. Metrics scale from
/// `numberSize` (design reference: 22pt number).
struct ShellBusRouteBadge: View {
    let number: String
    var numberSize: CGFloat = 22

    private static let designNumberSize: CGFloat = 22

    private var iconHeight: CGFloat { numberSize * (13.1 / Self.designNumberSize) }
    private var horizontalPadding: CGFloat { numberSize * (11 / Self.designNumberSize) }
    private var verticalPadding: CGFloat { numberSize * (6 / Self.designNumberSize) }
    private var contentSpacing: CGFloat { numberSize * (6 / Self.designNumberSize) }

    var body: some View {
        HStack(spacing: contentSpacing) {
            Image(systemName: "bus.fill")
                .font(.system(size: iconHeight, weight: .semibold))
            Text(number)
                .font(.system(size: numberSize, weight: .bold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .background(GOBusRouteColor.fill(for: number), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("GO bus route \(number)")
    }
}

enum ShellPlatformChipStyle {
    /// Yellow Live Activity–style capsule (trip detail, legacy emphasis).
    case filled
    /// Square outline: dark stroke + text in light mode, white in dark mode.
    case outlined
}

/// Platform label chip. Known platforms use yellow; pending / Pro / empty use grey.
struct ShellPlatformChip: View {
    @Environment(\.colorScheme) private var colorScheme

    let platformText: String?
    var isBus: Bool = false
    var style: ShellPlatformChipStyle = .filled
    /// Trip-detail corridor card (largest filled capsule).
    var large: Bool = false
    /// Train list rows (My Trains, Union, Home) — same size everywhere.
    var listRow: Bool = false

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

    var body: some View {
        Group {
            switch style {
            case .filled:
                filledChip(
                    label: presentation.label,
                    isKnown: presentation.isKnown,
                    isScheduled: presentation.isScheduled,
                    isLocked: presentation.isLocked
                )
            case .outlined where presentation.isKnown:
                HStack(spacing: 4) {
                    if presentation.isScheduled {
                        Image(systemName: "sparkles")
                            .font(.system(size: iconSize, weight: iconWeight))
                    }
                    Text(presentation.label)
                        .font(.system(size: textSize, weight: textWeight, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .scheduledTextGradient(active: presentation.isScheduled)
                .foregroundStyle(presentation.isScheduled ? AnyShapeStyle(Color.primary) : AnyShapeStyle(outlineInk))
                .padding(.horizontal, hPadding)
                .padding(.vertical, vPadding)
                .background {
                    if presentation.isScheduled {
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.22), lineWidth: 1)
                    } else {
                        Capsule()
                            .stroke(outlineInk, lineWidth: 1.5)
                    }
                }
            default:
                filledChip(
                    label: presentation.label,
                    isKnown: false,
                    isScheduled: false,
                    isLocked: presentation.isLocked
                )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(presentation.accessibilityLabel)
    }

    private func filledChip(
        label: String,
        isKnown: Bool,
        isScheduled: Bool = false,
        isLocked: Bool = false
    ) -> some View {
        HStack(spacing: 4) {
            if isScheduled {
                Image(systemName: "sparkles")
                    .font(.system(size: iconSize, weight: iconWeight))
            } else if isBus {
                Image(systemName: "bus.fill")
                    .font(.system(size: iconSize, weight: iconWeight))
            } else {
                Image(systemName: "figure.walk")
                    .font(.system(size: iconSize, weight: iconWeight))
            }
            if isLocked {
                Text(isBus ? "Gate" : "Platform")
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
        .scheduledTextGradient(active: isScheduled)
        .foregroundStyle(
            isScheduled ? AnyShapeStyle(Color.primary) :
            (isKnown ? AnyShapeStyle(Color.black) : AnyShapeStyle(ShellTheme.secondaryText))
        )
        .padding(.horizontal, hPadding)
        .padding(.vertical, vPadding)
        .background {
            if isScheduled {
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.22), lineWidth: 1)
            } else if isKnown {
                Capsule()
                    .fill(Self.fill)
            } else {
                Capsule()
                    .fill(Self.pendingFill)
            }
        }
    }

    private struct PlatformChipPresentation {
        let label: String
        let isKnown: Bool
        var isScheduled: Bool = false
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
                isScheduled: false,
                accessibilityLabel: "No platform information available for this trip"
            )
        }

        let scheduled = isScheduledPlatform(raw)

        if let label = displayLabel(raw, isBus: isBus) {
            return PlatformChipPresentation(
                label: label,
                isKnown: true,
                isScheduled: scheduled,
                accessibilityLabel: label
            )
        }

        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.caseInsensitiveCompare(ProFeatureGate.lockedPlatformBadge) == .orderedSame {
            return PlatformChipPresentation(
                label: ProFeatureGate.lockedPlatformBadge,
                isKnown: false,
                isScheduled: false,
                isLocked: true,
                accessibilityLabel: isBus ? "Gate numbers require GO Train Watch Pro" : "Platform numbers require GO Train Watch Pro"
            )
        }

        return PlatformChipPresentation(
            label: isBus ? "Gate —" : "Platform —",
            isKnown: false,
            isScheduled: false,
            accessibilityLabel: isBus ? "Gate not available yet" : "Platform not available yet"
        )
    }

    static func isScheduledPlatform(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let lower = raw.lowercased()
        if (lower.hasPrefix("platform ") || lower.hasPrefix("gate ") || lower.hasPrefix("zone ")) && !lower.contains("scheduled") && !lower.contains("predicted") {
            return false
        }
        return lower.contains("scheduled") || lower.contains("predicted")
    }

    /// e.g. `5` → `Platform 5` (train) or `Gate 5` (bus), `5 & 6` → `Platform 5 | 6`, `Zone A` → `Zone A`.
    static func displayLabel(_ raw: String?, isBus: Bool = false) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == "—" || trimmed == "--" || trimmed == "Platform --" || trimmed == "Gate --" || trimmed == "Zone --" {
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

// MARK: - Animated Scheduled Platform Gradient Modifier

private struct ScheduledTextGradientModifier: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    private static let colors: [Color] = [
        Color(hex: "#FFB300"), // Amber / Warm Yellow
        Color(hex: "#FF5E3A"), // Orange
        Color(hex: "#FF2D55"), // Pink
        Color(hex: "#AF52DE"), // Purple
        Color(hex: "#FF2D55"), // Pink
        Color(hex: "#FF5E3A"), // Orange
        Color(hex: "#FFB300")  // Amber / Warm Yellow
    ]

    private static let staticGradient = LinearGradient(
        colors: [
            Color(hex: "#FFB300"),
            Color(hex: "#FF3B30"),
            Color(hex: "#FF2D55"),
            Color(hex: "#AF52DE")
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    func body(content: Content) -> some View {
        if !active {
            content
        } else if reduceMotion {
            content
                .opacity(0)
                .overlay {
                    Self.staticGradient
                        .allowsHitTesting(false)
                }
                .mask(content)
        } else {
            content
                .opacity(0)
                .overlay {
                    GeometryReader { proxy in
                        let width = proxy.size.width
                        let height = proxy.size.height
                        let gradientWidth = max(width * 2.5, 140)
                        let maxOffset = (gradientWidth - width) * 0.45

                        LinearGradient(
                            colors: Self.colors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: gradientWidth, height: height)
                        .position(x: width / 2, y: height / 2)
                        .offset(x: (phase * 2 - 1) * maxOffset, y: 0)
                    }
                    .allowsHitTesting(false)
                }
                .mask(content)
                .onAppear {
                    guard phase == 0 else { return }
                    withAnimation(
                        .easeInOut(duration: 2.8)
                        .repeatForever(autoreverses: true)
                    ) {
                        phase = 1
                    }
                }
        }
    }
}

extension View {
    fileprivate func scheduledTextGradient(active: Bool) -> some View {
        modifier(ScheduledTextGradientModifier(active: active))
    }
}

