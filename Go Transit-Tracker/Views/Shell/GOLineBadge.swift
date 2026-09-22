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

    var body: some View {
        Group {
            if isUPExpress {
                upExpressBadge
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
        if let line { return "\(line.name) line" }
        return "GO line"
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

    private var textSize: CGFloat {
        if large { return 14 }
        if listRow { return 12 }
        return style == .outlined ? 12 : 11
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
        Self.presentation(for: platformText)
    }

    var body: some View {
        Group {
            switch style {
            case .filled:
                filledChip(
                    label: presentation.label,
                    isKnown: presentation.isKnown,
                    isLocked: presentation.isLocked
                )
            case .outlined where presentation.isKnown:
                Text(presentation.label)
                    .font(.system(size: textSize, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(outlineInk)
                    .padding(.horizontal, hPadding)
                    .padding(.vertical, vPadding)
                    .background {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(outlineInk, lineWidth: 1.5)
                    }
            default:
                filledChip(
                    label: presentation.label,
                    isKnown: false,
                    isLocked: presentation.isLocked
                )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(presentation.accessibilityLabel)
    }

    private func filledChip(label: String, isKnown: Bool, isLocked: Bool = false) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "figure.walk")
                .font(.system(size: iconSize, weight: .bold))
            if isLocked {
                Text("Platform")
                    .font(.system(size: textSize, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "lock.fill")
                    .font(.system(size: textSize, weight: .bold))
            } else {
                Text(label)
                    .font(.system(size: textSize, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(listRow || large ? 1.0 : 0.75)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .foregroundStyle(isKnown ? Color.black : ShellTheme.secondaryText)
        .padding(.horizontal, hPadding)
        .padding(.vertical, vPadding)
        .background(isKnown ? Self.fill : Self.pendingFill, in: Capsule())
    }

    private struct PlatformChipPresentation {
        let label: String
        let isKnown: Bool
        /// Pro-gated for free riders — render a lock glyph in place of the number.
        var isLocked: Bool = false
        let accessibilityLabel: String
    }

    private static func presentation(for raw: String?) -> PlatformChipPresentation {
        if let label = displayLabel(raw) {
            return PlatformChipPresentation(
                label: label,
                isKnown: true,
                accessibilityLabel: label
            )
        }

        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.caseInsensitiveCompare(ProFeatureGate.lockedPlatformBadge) == .orderedSame {
            return PlatformChipPresentation(
                label: ProFeatureGate.lockedPlatformBadge,
                isKnown: false,
                isLocked: true,
                accessibilityLabel: "Platform numbers require GO Train Watch Pro"
            )
        }

        return PlatformChipPresentation(
            label: "Platform —",
            isKnown: false,
            accessibilityLabel: "Platform not available yet"
        )
    }

    /// e.g. `5` → `Platform 5`, `5 & 6` → `Platform 5 | 6`, unknown → nil.
    static func displayLabel(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == "—" || trimmed == "--" || trimmed == "Platform --" {
            return nil
        }
        if trimmed.caseInsensitiveCompare(ProFeatureGate.lockedPlatformBadge) == .orderedSame {
            return nil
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
        if tokens.count >= 2 {
            return "Platform " + tokens.prefix(3).joined(separator: " | ")
        }
        if first.lowercased().hasPrefix("platform ") {
            return first
        }
        return "Platform \(first)"
    }

    private static func stripLeadingPlatformLetter(_ value: String) -> String {
        if value.lowercased().hasPrefix("platform ") {
            return String(value.dropFirst(9)).trimmingCharacters(in: .whitespaces)
        }
        guard value.count > 1, value.uppercased().hasPrefix("P"),
              value.dropFirst().first?.isNumber == true else {
            return value
        }
        return String(value.dropFirst())
    }
}
