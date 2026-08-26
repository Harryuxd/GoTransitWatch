//
//  TripReminderLiveActivity.swift
//  GoTransitTrackerWidgets
//
//  Flighty-inspired Live Activity for leave reminders and in-trip train tracking.
//  Route midsection uses a horizontal stop spine (filled circles for passed stops)
//  instead of the old ---- tram ---- dotted connector.
//

import ActivityKit
import WidgetKit
import SwiftUI
import UIKit

// MARK: - Theme

private enum LiveActivityTheme {
    static let ink = Color(hex: "#231F20")
    static let lime = Color(hex: "#B6DC79")
    static let paper = Color.white
    static let muted = Color.white.opacity(0.58)
    static let platformBadge = Color(hex: "#F5C518")
    static let delayed = Color(hex: "#FF6B4A")
}

// MARK: - Widget

struct TripReminderLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripReminderActivityAttributes.self) { context in
            TripLiveActivityLockScreenView(
                attributes: context.attributes,
                state: context.state
            )
            .activityBackgroundTint(LiveActivityTheme.ink)
            .activitySystemActionForegroundColor(LiveActivityTheme.lime)
            .widgetURL(liveActivityTripURL(attributes: context.attributes, state: context.state))
        } dynamicIsland: { context in
            let isTracking = context.state.kind == .tracking
            let tripURL = liveActivityTripURL(attributes: context.attributes, state: context.state)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    islandLink(tripURL) {
                        if isTracking {
                            Text(context.attributes.fromCode.uppercased())
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(LiveActivityTheme.paper)
                        } else {
                            LiveActivityLineBadge(
                                lineCode: context.state.lineCode,
                                lineName: context.state.lineName
                            )
                        }
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    islandLink(tripURL) {
                        if isTracking {
                            LiveActivityTripCardCenter(
                                state: context.state,
                                compact: true,
                                fromCode: context.attributes.fromCode,
                                toCode: context.attributes.toCode,
                                fromName: context.attributes.fromName,
                                toName: context.attributes.toName
                            )
                        } else {
                            LiveActivityRouteRow(
                                attributes: context.attributes,
                                state: context.state,
                                compact: true
                            )
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    islandLink(tripURL) {
                        if isTracking {
                            Text(context.attributes.toCode.uppercased())
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(LiveActivityTheme.paper)
                        } else {
                            Text(context.state.departureDate, style: .timer)
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(LiveActivityTheme.lime)
                                .monospacedDigit()
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    islandLink(tripURL) {
                        if isTracking {
                            HStack {
                                Text(context.state.departureDate, format: .dateTime.hour().minute())
                                Spacer()
                                Text(liveActivityRouteEndpointsCaption(
                                    fromCode: context.attributes.fromCode,
                                    toCode: context.attributes.toCode,
                                    fromName: context.attributes.fromName,
                                    toName: context.attributes.toName
                                ))
                                Spacer()
                                Text(context.state.arrivalDate, format: .dateTime.hour().minute())
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(LiveActivityTheme.muted)
                            .monospacedDigit()
                        } else {
                            LiveActivityFooterRow(state: context.state)
                        }
                    }
                }
            } compactLeading: {
                islandLink(tripURL) {
                    LiveActivityCompactLeading(
                        lineCode: context.state.lineCode,
                        isInMotion: context.state.isInMotion
                    )
                }
            } compactTrailing: {
                islandLink(tripURL) {
                    Text(
                        isTracking ? context.state.arrivalDate : context.state.departureDate,
                        style: .timer
                    )
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.lime)
                    .monospacedDigit()
                    .frame(maxWidth: 54)
                }
            } minimal: {
                islandLink(tripURL) {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(LiveActivityTheme.lime)
                }
            }
        }
    }
}

/// Deep link to this activity’s trip detail in the main app.
private func liveActivityTripURL(
    attributes: TripReminderActivityAttributes,
    state: TripReminderActivityAttributes.ContentState
) -> URL? {
    SharedDefaults.tripDetailURL(
        from: attributes.fromCode,
        to: attributes.toCode,
        tripNumber: attributes.tripNumber,
        departDate: state.departureDate,
        arrivalDate: state.arrivalDate,
        lineCode: state.lineCode ?? attributes.lineCode,
        lineName: state.lineName.isEmpty ? attributes.lineName : state.lineName,
        platformText: state.fromPlatformText
    )
}

@ViewBuilder
private func islandLink<Content: View>(_ url: URL?, @ViewBuilder content: () -> Content) -> some View {
    if let url {
        Link(destination: url) {
            content()
        }
    } else {
        content()
    }
}

// MARK: - Lock Screen

private struct TripLiveActivityLockScreenView: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState

    private var lineAccent: Color {
        Color(hex: GOLine.find(code: state.lineCode)?.color ?? "#00853F")
    }

    var body: some View {
        Group {
            if state.kind == .tracking {
                LiveActivityTripCardView(
                    attributes: attributes,
                    state: state,
                    lineAccent: lineAccent
                )
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    LiveActivityHeaderRow(
                        lineCode: state.lineCode,
                        lineName: state.lineName,
                        kind: state.kind
                    )

                    LiveActivityRouteRow(
                        attributes: attributes,
                        state: state,
                        compact: false
                    )

                    LiveActivityTripProgress(
                        start: attributes.fireDate,
                        end: state.departureDate,
                        accent: lineAccent
                    )

                    LiveActivityFooterRow(state: state)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            ZStack {
                LiveActivityTheme.ink
                RadialGradient(
                    colors: [lineAccent.opacity(0.34), .clear],
                    center: .center,
                    startRadius: 8,
                    endRadius: 180
                )
            }
        }
    }
}

/// Mirrors the Trips list card: line rail, codes + times, platform, countdown, ride summary.
private struct LiveActivityTripCardView: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    let lineAccent: Color

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(lineAccent)
                .frame(width: 6)

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(attributes.fromCode.uppercased())
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(LiveActivityTheme.paper)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    Text(state.departureDate, format: .dateTime.hour().minute())
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(originDepartTimeColor)
                        .monospacedDigit()
                    Text(originStatusUnderTimeLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(originStatusUnderTimeColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(minWidth: 64, alignment: .leading)

                LiveActivityTripCardCenter(
                    state: state,
                    compact: false,
                    fromCode: attributes.fromCode,
                    toCode: attributes.toCode,
                    fromName: attributes.fromName,
                    toName: attributes.toName
                )
                    .frame(maxWidth: .infinity)

                VStack(alignment: .trailing, spacing: 4) {
                    Text(attributes.toCode.uppercased())
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(LiveActivityTheme.paper)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    Text(state.arrivalDate, format: .dateTime.hour().minute())
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(destinationArriveTimeColor)
                        .monospacedDigit()
                    Text(destinationStatusUnderTimeLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(destinationStatusUnderTimeColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(minWidth: 64, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
        }
    }

    /// True once the train has left the FROM stop — origin delay is no longer the story.
    /// `lastPassedIndex >= 0` means origin (index 0) has been left behind; still sitting at
    /// origin keeps `lastPassedIndex == -1` even when glance reports `At=UN`.
    private var hasLeftOrigin: Bool {
        if state.lastPassedIndex >= 0 { return true }
        return Date() >= state.departureDate
    }

    private var hasArrived: Bool {
        Date() >= state.arrivalDate
    }

    private var originDepartTimeColor: Color {
        hasLeftOrigin ? LiveActivityTheme.muted : liveActivityDepartTimeColor(state)
    }

    private var originStatusUnderTimeLabel: String {
        if hasLeftOrigin { return "Departed" }
        return liveActivityStatusUnderTimeLabel(state)
    }

    private var originStatusUnderTimeColor: Color {
        if hasLeftOrigin { return LiveActivityTheme.muted.opacity(0.85) }
        return liveActivityStatusUnderTimeColor(state)
    }

    private var destinationArriveTimeColor: Color {
        hasArrived ? LiveActivityTheme.muted : liveActivityDepartTimeColor(state)
    }

    private var destinationStatusUnderTimeLabel: String {
        if hasArrived { return "Arrived" }
        return liveActivityStatusUnderTimeLabel(state)
    }

    private var destinationStatusUnderTimeColor: Color {
        if hasArrived { return LiveActivityTheme.muted.opacity(0.85) }
        return liveActivityStatusUnderTimeColor(state)
    }
}

private struct LiveActivityTripCardCenter: View {
    let state: TripReminderActivityAttributes.ContentState
    let compact: Bool
    var fromCode: String = ""
    var toCode: String = ""
    var fromName: String = ""
    var toName: String = ""

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let phase = onTrainPhase(now: timeline.date)
            VStack(spacing: compact ? 4 : 6) {
                // Platform only matters before you leave — hide once en route.
                if case .preDeparture = phase {
                    Text(liveActivityPlatformCapsule(state.fromPlatformText))
                        .font(.system(size: compact ? 9 : 10, weight: .semibold))
                        .foregroundStyle(LiveActivityTheme.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(LiveActivityTheme.lime, in: Capsule())
                        .lineLimit(1)
                }

                // Pre-departure: leave countdown. On train: next/at stop (arrival
                // countdown is redundant with ride duration + right-side arrive time).
                switch phase {
                case .preDeparture(let target):
                    Text(liveActivityCountdownPhrase(until: target, now: timeline.date))
                        .font(.system(size: compact ? 14 : 20, weight: .light))
                        .foregroundStyle(LiveActivityTheme.lime)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                case .atStation(let label):
                    onTrainHeadline(eyebrow: "AT", title: label, compact: compact)
                case .nextStop(let label):
                    onTrainHeadline(eyebrow: "NEXT STOP", title: label, compact: compact)
                case .enRouteFallback:
                    Text("On the way")
                        .font(.system(size: compact ? 14 : 20, weight: .light))
                        .foregroundStyle(LiveActivityTheme.lime)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                LiveActivityStopSpine(
                    stopCodes: spineStopCodes,
                    lastPassedIndex: state.lastPassedIndex,
                    compact: compact
                )

                if !compact {
                    Text(routeEndpointsCaption)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(LiveActivityTheme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        }
    }

    @ViewBuilder
    private func onTrainHeadline(eyebrow: String, title: String, compact: Bool) -> some View {
        VStack(spacing: 2) {
            Text(eyebrow)
                .font(.system(size: compact ? 8 : 9, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(LiveActivityTheme.muted)
            Text(title)
                .font(.system(size: compact ? 14 : 20, weight: .light))
                .foregroundStyle(LiveActivityTheme.lime)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    /// What the center should emphasize given departure vs live glance progress.
    private enum OnTrainPhase {
        case preDeparture(Date)
        case atStation(String)
        case nextStop(String)
        case enRouteFallback
    }

    private func onTrainPhase(now: Date) -> OnTrainPhase {
        if now < state.departureDate {
            return .preDeparture(state.departureDate)
        }

        // Stopped at a station — surface where you are.
        if state.isInMotion == false,
           let atLabel = liveActivityStopDisplayLabel(
            code: state.atStationCode,
            name: state.atStationName
           ) {
            return .atStation(atLabel)
        }

        if let nextLabel = nextStopDisplayLabel {
            return .nextStop(nextLabel)
        }

        return .enRouteFallback
    }

    private var nextStopDisplayLabel: String? {
        let codes = spineStopCodes
        guard !codes.isEmpty else { return nil }

        let nextIndex: Int
        if state.lastPassedIndex >= 0 {
            nextIndex = state.lastPassedIndex + 1
        } else {
            // No progress yet after departure — treat origin as current, next is index 1.
            nextIndex = min(1, codes.count - 1)
        }
        guard nextIndex < codes.count else {
            // Past last stop — show destination.
            return liveActivityStopDisplayLabel(code: codes.last, name: nil)
        }
        return liveActivityStopDisplayLabel(code: codes[nextIndex], name: nil)
    }

    /// "Union – Brampton" under the stop spine.
    private var routeEndpointsCaption: String {
        liveActivityRouteEndpointsCaption(
            fromCode: fromCode,
            toCode: toCode,
            fromName: fromName,
            toName: toName
        )
    }

    private var spineStopCodes: [String] {
        if state.stopCodes.count >= 2 { return state.stopCodes }
        let endpoints = [fromCode, toCode].filter { !$0.isEmpty }
        return endpoints.count >= 2 ? endpoints : state.stopCodes
    }
}

/// Station label for Live Activity headlines — prefer a readable name over a code (KE → Kennedy).
private func liveActivityStopDisplayLabel(code: String?, name: String?) -> String? {
    if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        let compact = compactStationName(name)
        // Ignore name fields that are just the stop code repeated.
        if let code {
            let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
            if compact.caseInsensitiveCompare(trimmed) != .orderedSame {
                return compact
            }
        } else if !compact.isEmpty {
            return compact
        }
    }
    if let code {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let station = GOStation.station(forStopCode: trimmed) {
            return compactStationName(station.displayName)
        }
        if let bundled = GOStation.bundled.first(where: {
            $0.stopCode.caseInsensitiveCompare(trimmed) == .orderedSame
                || GOStation.canonicalStopCode(for: trimmed) == $0.stopCode
        }) {
            return compactStationName(bundled.displayName)
        }
        return trimmed.uppercased()
    }
    return nil
}

// MARK: - Header

private struct LiveActivityHeaderRow: View {
    let lineCode: String?
    let lineName: String
    let kind: TripLiveActivityKind

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            LiveActivityLineBadge(lineCode: lineCode, lineName: lineName)

            Text(lineName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LiveActivityTheme.muted)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(kind == .tracking ? "TRACKING" : "GO RIDER")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(LiveActivityTheme.muted)
                .tracking(0.6)
        }
    }
}

private struct LiveActivityLineBadge: View {
    let lineCode: String?
    let lineName: String

    private var accent: Color {
        Color(hex: GOLine.find(code: lineCode)?.color ?? "#00853F")
    }

    private var label: String {
        if let code = lineCode, !code.isEmpty { return code }
        return String(lineName.prefix(2)).uppercased()
    }

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .black, design: .rounded))
            .foregroundStyle(LiveActivityTheme.paper)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

// MARK: - Route Row

private struct LiveActivityRouteRow: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    let compact: Bool

    var body: some View {
        HStack(alignment: .top, spacing: compact ? 6 : 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(attributes.fromCode.uppercased())
                    .font(.system(size: compact ? 16 : 22, weight: .bold, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.paper)
                Text(compactStationName(attributes.fromName))
                    .font(.system(size: compact ? 9 : 11, weight: .medium))
                    .foregroundStyle(LiveActivityTheme.muted)
                    .lineLimit(1)
                if state.kind == .tracking {
                    Text(state.departureDate, format: .dateTime.hour().minute())
                        .font(.system(size: compact ? 11 : 13, weight: .bold, design: .rounded))
                        .foregroundStyle(LiveActivityTheme.lime)
                        .monospacedDigit()
                }
                if let fromPlatform = nonEmptyPlatform(state.fromPlatformText) {
                    Text(platformLabel(fromPlatform))
                        .font(.system(size: compact ? 9 : 11, weight: .semibold))
                        .foregroundStyle(LiveActivityTheme.platformBadge)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: compact ? 44 : 64, alignment: .leading)

            LiveActivityRouteConnector(
                stopCodes: spineStopCodes,
                lastPassedIndex: state.lastPassedIndex,
                centerTime: state.kind == .tracking ? nil : state.arrivalDate,
                centerDurationUntil: state.kind == .tracking ? state.arrivalDate : nil,
                compact: compact
            )
            .frame(maxWidth: .infinity)

            VStack(alignment: .trailing, spacing: 2) {
                Text(attributes.toCode.uppercased())
                    .font(.system(size: compact ? 16 : 22, weight: .bold, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.paper)
                Text(compactStationName(attributes.toName))
                    .font(.system(size: compact ? 9 : 11, weight: .medium))
                    .foregroundStyle(LiveActivityTheme.muted)
                    .lineLimit(1)
                if state.kind == .tracking {
                    Text(state.arrivalDate, format: .dateTime.hour().minute())
                        .font(.system(size: compact ? 11 : 13, weight: .bold, design: .rounded))
                        .foregroundStyle(LiveActivityTheme.lime)
                        .monospacedDigit()
                }
                if let toPlatform = nonEmptyPlatform(state.toPlatformText) {
                    Text(platformLabel(toPlatform))
                        .font(.system(size: compact ? 9 : 11, weight: .semibold))
                        .foregroundStyle(LiveActivityTheme.platformBadge)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: compact ? 44 : 64, alignment: .trailing)
        }
    }

    private var spineStopCodes: [String] {
        if state.stopCodes.count >= 2 { return state.stopCodes }
        return [attributes.fromCode, attributes.toCode]
    }

    private func nonEmptyPlatform(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func platformLabel(_ raw: String) -> String {
        let trimmed = raw
            .replacingOccurrences(of: "Platform ", with: "Plat ")
            .replacingOccurrences(of: "Predicted platform ", with: "Plat ")
            .replacingOccurrences(of: "Track ", with: "Plat ")
        if trimmed.lowercased().hasPrefix("plat") { return trimmed }
        return "Plat \(trimmed)"
    }
}

/// Timer / clock above a horizontal stop spine (replaces ---- tram ----).
private struct LiveActivityRouteConnector: View {
    let stopCodes: [String]
    let lastPassedIndex: Int
    let centerTime: Date?
    let centerDurationUntil: Date?
    let compact: Bool

    var body: some View {
        VStack(spacing: compact ? 2 : 4) {
            if let centerDurationUntil {
                Text(centerDurationUntil, style: .timer)
                    .font(.system(size: compact ? 11 : 13, weight: .black, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.lime)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else if let centerTime {
                Text(centerTime, format: .dateTime.hour().minute())
                    .font(.system(size: compact ? 11 : 13, weight: .black, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.lime)
                    .monospacedDigit()
                    .lineLimit(1)
            }

            LiveActivityStopSpine(
                stopCodes: stopCodes,
                lastPassedIndex: lastPassedIndex,
                compact: compact
            )
        }
    }
}

/// Horizontal circle-and-line stop progress — no station labels; fill when passed.
private struct LiveActivityStopSpine: View {
    let stopCodes: [String]
    let lastPassedIndex: Int
    let compact: Bool

    private var codes: [String] {
        stopCodes.isEmpty ? ["•", "•"] : stopCodes
    }

    private var endpointSize: CGFloat { compact ? 7 : 9 }
    private var midSize: CGFloat { compact ? 5 : 6 }
    private var lineHeight: CGFloat { 2 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(codes.enumerated()), id: \.offset) { index, _ in
                let passed = index <= lastPassedIndex
                let isEndpoint = index == 0 || index == codes.count - 1
                let size = isEndpoint ? endpointSize : midSize

                Circle()
                    .fill(passed ? LiveActivityTheme.paper : Color.clear)
                    .frame(width: size, height: size)
                    .overlay(
                        Circle()
                            .stroke(LiveActivityTheme.paper, lineWidth: compact ? 1 : 1.5)
                    )

                if index < codes.count - 1 {
                    let segmentActive = index <= lastPassedIndex
                    Rectangle()
                        .fill(LiveActivityTheme.paper.opacity(segmentActive ? 1 : 0.25))
                        .frame(height: lineHeight)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        let total = codes.count
        guard lastPassedIndex >= 0 else {
            return "\(total) stops, none passed yet"
        }
        let passed = min(lastPassedIndex + 1, total)
        return "\(passed) of \(total) stops passed"
    }
}

// MARK: - Footer

private struct LiveActivityFooterRow: View {
    let state: TripReminderActivityAttributes.ContentState

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("Departure in")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LiveActivityTheme.muted)
            Text(state.departureDate, style: .timer)
                .font(.system(size: 15, weight: .black, design: .rounded))
                .foregroundStyle(LiveActivityTheme.lime)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Progress

private struct LiveActivityTripProgress: View {
    let start: Date
    let end: Date
    let accent: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let progress = tripProgress(at: timeline.date)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(LiveActivityTheme.paper.opacity(0.12))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accent.opacity(0.85), LiveActivityTheme.lime],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(8, proxy.size.width * progress))
                }
            }
            .frame(height: 4)
        }
    }

    private func tripProgress(at date: Date) -> CGFloat {
        let total = max(end.timeIntervalSince(start), 60)
        let remaining = max(end.timeIntervalSince(date), 0)
        let elapsed = total - remaining
        return CGFloat(min(max(elapsed / total, 0), 1))
    }
}

// MARK: - Compact Leading

private struct LiveActivityCompactLeading: View {
    let lineCode: String?
    let isInMotion: Bool?

    private var accent: Color {
        Color(hex: GOLine.find(code: lineCode)?.color ?? "#00853F")
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(LiveActivityTheme.lime.opacity(0.35), lineWidth: 2)
                .frame(width: 22, height: 22)
            Circle()
                .trim(from: 0, to: isInMotion == false ? 0.12 : 0.72)
                .stroke(LiveActivityTheme.lime, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 22, height: 22)
            Image(systemName: "tram.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(accent)
        }
    }
}

// MARK: - Helpers

private func compactStationName(_ name: String) -> String {
    name
        .replacingOccurrences(of: " Station", with: "")
        .replacingOccurrences(of: " Innovation District", with: "")
        .replacingOccurrences(of: " GO", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func liveActivityPlatformCapsule(_ raw: String?) -> String {
    guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return "Platform --"
    }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.lowercased().hasPrefix("platform") || trimmed.lowercased().hasPrefix("predicted") {
        return trimmed
    }
    return "Platform \(trimmed)"
}

private func liveActivityCountdownPhrase(until date: Date, now: Date) -> String {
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

private func liveActivityRideDurationText(from departure: Date, to arrival: Date) -> String {
    let minutes = max(1, Int(ceil(arrival.timeIntervalSince(departure) / 60)))
    let hours = minutes / 60
    let rem = minutes % 60
    if hours == 0 {
        return minutes == 1 ? "1 min" : "\(minutes) mins"
    }
    if rem == 0 {
        return hours == 1 ? "1 hr" : "\(hours) hr"
    }
    return "\(hours) hr \(rem) mins"
}

private func liveActivityRideSummary(from departure: Date, to arrival: Date) -> String {
    "Ride · \(liveActivityRideDurationText(from: departure, to: arrival))"
}

/// Compact route label for the Live Activity footer: "Union – Brampton".
private func liveActivityRouteEndpointsCaption(
    fromCode: String,
    toCode: String,
    fromName: String,
    toName: String
) -> String {
    let from = liveActivityStopDisplayLabel(code: fromCode, name: fromName)
        ?? compactStationName(fromName)
    let to = liveActivityStopDisplayLabel(code: toCode, name: toName)
        ?? compactStationName(toName)
    let left = from.isEmpty ? fromCode.uppercased() : from
    let right = to.isEmpty ? toCode.uppercased() : to
    guard !left.isEmpty || !right.isEmpty else { return "" }
    return "\(left) – \(right)"
}

private func liveActivityDepartTimeColor(_ state: TripReminderActivityAttributes.ContentState) -> Color {
    let lower = state.statusLabel.lowercased()
    if lower.contains("delay") || lower.contains("late") {
        return Color(hex: "#FFB020")
    }
    if lower.contains("cancel") {
        return Color(hex: "#FF6B4A")
    }
    return LiveActivityTheme.muted
}

private func liveActivityStatusUnderTimeColor(_ state: TripReminderActivityAttributes.ContentState) -> Color {
    let lower = state.statusLabel.lowercased()
    if lower.contains("delay") || lower.contains("late") {
        return Color(hex: "#FFB020")
    }
    if lower.contains("cancel") {
        return Color(hex: "#FF6B4A")
    }
    if lower.contains("early") {
        return LiveActivityTheme.lime.opacity(0.9)
    }
    return LiveActivityTheme.muted.opacity(0.85)
}

private func liveActivityStatusUnderTimeLabel(_ state: TripReminderActivityAttributes.ContentState) -> String {
    let status = DepartureStatus(fromString: state.statusLabel)
    return status.statusUnderTimeLabel(detail: state.statusDetail)
}
