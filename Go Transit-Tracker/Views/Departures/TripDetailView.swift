import SwiftUI

enum StopTimelineAppearance {
    /// Dark trip detail / expandable cards on ink.
    case darkInk
    /// V2 white sheet — line-colored connected spine.
    case shellLight
}

struct StopTimelineRow: View {
    let name: String
    let time: String
    var scheduledTime: String? = nil
    var actualTime: String? = nil
    let passed: Bool
    let isApproaching: Bool
    let topSegmentActive: Bool
    let bottomSegmentActive: Bool
    let lineColor: Color
    let isFirst: Bool
    let isLast: Bool
    var appearance: StopTimelineAppearance = .darkInk
    @State private var isPulsing = false

    private var isEndpoint: Bool { isFirst || isLast }
    private var showsDualTimes: Bool {
        guard let scheduledTime, let actualTime else { return false }
        return scheduledTime != actualTime
    }

    private func spineSegmentColor(active: Bool) -> Color {
        switch appearance {
        case .darkInk:
            return Color.paper.opacity(active ? 1 : 0.25)
        case .shellLight:
            return lineColor.opacity(active ? 1 : 0.28)
        }
    }

    private var dotFill: Color {
        switch appearance {
        case .darkInk:
            return passed ? Color.paper : Color.clear
        case .shellLight:
            return passed ? lineColor : ShellTheme.sheetBackground
        }
    }

    private var dotDiameter: CGFloat {
        if isApproaching { return 12 }
        return isEndpoint ? 14 : 10
    }

    private var dotStroke: Color {
        switch appearance {
        case .darkInk: return Color.paper
        case .shellLight: return lineColor
        }
    }

    private var nameColor: Color {
        switch appearance {
        case .darkInk:
            return Color.paper.opacity(isApproaching ? 1 : (passed ? 0.85 : 0.55))
        case .shellLight:
            if isApproaching { return ShellTheme.primaryText }
            return passed ? ShellTheme.primaryText.opacity(0.9) : ShellTheme.secondaryText
        }
    }

    private var timeColor: Color {
        switch appearance {
        case .darkInk:
            return Color.paper.opacity(passed ? 0.85 : (isApproaching ? 0.95 : 0.55))
        case .shellLight:
            if isApproaching { return ShellTheme.primaryText }
            return passed ? ShellTheme.primaryText.opacity(0.8) : ShellTheme.secondaryText
        }
    }

    private var nameWeight: Font.Weight {
        if isApproaching || isEndpoint { return .semibold }
        return passed ? .medium : .regular
    }

    private var liveTimeColor: Color {
        switch appearance {
        case .darkInk: return Color.orange
        case .shellLight: return ShellTheme.late
        }
    }

    /// Fixed rail column height for the dot — pulse overlays must not stretch the spine.
    private let dotSlotHeight: CGFloat = 20

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? Color.clear : spineSegmentColor(active: topSegmentActive))
                    .frame(width: 2, height: 16)

                Color.clear
                    .frame(width: 44, height: dotSlotHeight)
                    .overlay {
                        VStack(spacing: 0) {
                            if !isFirst {
                                Rectangle()
                                    .fill(spineSegmentColor(active: topSegmentActive))
                                    .frame(width: 2, height: dotSlotHeight / 2)
                            }
                            if !isLast {
                                Rectangle()
                                    .fill(spineSegmentColor(active: bottomSegmentActive))
                                    .frame(width: 2, height: dotSlotHeight / 2)
                            }
                        }
                    }
                    .overlay {
                        Circle()
                            .fill(dotFill)
                            .frame(width: dotDiameter, height: dotDiameter)
                            .overlay(Circle().stroke(dotStroke, lineWidth: 2))
                            .overlay {
                                if isApproaching {
                                    Circle()
                                        .stroke(lineColor.opacity(isPulsing ? 0.5 : 0.22), lineWidth: 2)
                                        .frame(width: 24, height: 24)
                                        .scaleEffect(isPulsing ? 1.14 : 0.94)
                                }
                            }
                    }

                Rectangle()
                    .fill(isLast ? Color.clear : spineSegmentColor(active: bottomSegmentActive))
                    .frame(width: 2)
                    .frame(minHeight: 24)
            }
            .frame(width: 44)

            HStack(alignment: .top) {
                Text(name)
                    .font(.system(size: isEndpoint ? 15 : 14, weight: nameWeight))
                    .foregroundStyle(nameColor)
                Spacer(minLength: 8)
                if showsDualTimes, let scheduledTime, let actualTime {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(scheduledTime)
                            .font(.system(size: 12, weight: .medium, design: .default))
                            .foregroundStyle(
                                appearance == .darkInk
                                    ? Color.paper.opacity(0.4)
                                    : ShellTheme.tertiaryText
                            )
                            .strikethrough(
                                true,
                                color: appearance == .darkInk
                                    ? Color.paper.opacity(0.35)
                                    : ShellTheme.tertiaryText.opacity(0.7)
                            )
                        Text(actualTime)
                            .font(.system(size: 13, weight: .semibold, design: .default))
                            .foregroundStyle(liveTimeColor)
                    }
                } else {
                    Text(time)
                        .font(.system(size: 13, weight: .medium, design: .default))
                        .foregroundStyle(timeColor)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 8)
            .padding(.trailing, appearance == .darkInk ? 16 : 0)
        }
        .onAppear { updateApproachingPulse(active: isApproaching) }
        .onChange(of: isApproaching) { _, active in
            updateApproachingPulse(active: active)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isApproaching ? "\(name), next stop" : name)
    }

    private func updateApproachingPulse(active: Bool) {
        if active {
            isPulsing = false
            withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                isPulsing = false
            }
        }
    }
}
