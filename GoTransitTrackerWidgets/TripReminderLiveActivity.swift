//
//  TripReminderLiveActivity.swift
//  GoTransitTrackerWidgets
//
//  Live Activity for leave reminders and in-trip train tracking.
//
//  Lock Screen: trip card (codes / times / spine) plus a full-bleed bottom status
//  strip (boarding / next stop / arriving / arrived) with a walk + P# chip.
//  Dynamic Island: trip progress ring + tram (compact leading), time left in-trip (trailing —
//  boarding platform before departure), expanded board + spine.
//  CarPlay / Watch (iOS 18+ small family): a departure-first card before boarding,
//  then a journey card with progress once the train has left the origin.
//

import ActivityKit
import WidgetKit
import SwiftUI
import UIKit

// MARK: - Theme

private enum LiveActivityTheme {
    static let ink = Color("WidgetInk")
    static let lime = Color("WidgetLime")
    static let paper = Color.white
    static let muted = Color.white.opacity(0.58)
    static let platformBadge = Color("BadgeYellow")
    static let delayed = Color(hex: "#FE3C30")
}

// MARK: - Widget

/// Lock Screen + Dynamic Island + CarPlay / Watch (`ActivityFamily.small`, iOS 18+).
struct TripReminderLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        tripReminderLiveActivityConfiguration()
            .supplementalActivityFamilies([.small])
    }
}

/// Shared configuration — presentations branch inside `TripLiveActivityPresentationView`.
private func tripReminderLiveActivityConfiguration() -> ActivityConfiguration<TripReminderActivityAttributes> {
    ActivityConfiguration(for: TripReminderActivityAttributes.self) { context in
        TripLiveActivityPresentationView(
            attributes: context.attributes,
            state: context.state,
            isStale: context.isStale
        )
        .activityBackgroundTint(LiveActivityTheme.ink)
        .activitySystemActionForegroundColor(LiveActivityTheme.lime)
        .widgetURL(liveActivityTripURL(attributes: context.attributes, state: context.state))
    } dynamicIsland: { context in
        let tripURL = liveActivityTripURL(attributes: context.attributes, state: context.state)
        return DynamicIsland {
            // Share the Lock Screen composition below the camera cutout.
            DynamicIslandExpandedRegion(.bottom) {
                LiveActivityExpandedBoard(
                    attributes: context.attributes,
                    state: context.state,
                    isStale: context.isStale
                )
            }
        } compactLeading: {
            LiveActivityIslandWidthReader { isLimitedInWidth in
                LiveActivityCompactLeading(
                    attributes: context.attributes,
                    state: context.state,
                    isStale: context.isStale,
                    isLimitedInWidth: isLimitedInWidth
                )
            }
        } compactTrailing: {
            LiveActivityIslandWidthReader { isLimitedInWidth in
                LiveActivityCompactTrailing(
                    attributes: context.attributes,
                    state: context.state,
                    isStale: context.isStale,
                    isLimitedInWidth: isLimitedInWidth
                )
            }
        } minimal: {
            // Shown when another app's activity shares the Island.
            LiveActivityMinimalTimeLeft(
                attributes: context.attributes,
                state: context.state,
                isStale: context.isStale
            )
        }
        .widgetURL(tripURL)
    }
}

/// Picks Lock Screen vs CarPlay/Watch small layout. `activityFamily` is iOS 18+.
private struct TripLiveActivityPresentationView: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    var isStale = false

    var body: some View {
        if #available(iOS 18.0, *) {
            TripLiveActivityFamilyRouter(attributes: attributes, state: state, isStale: isStale)
        } else {
            TripLiveActivityFullView(attributes: attributes, state: state, isStale: isStale)
        }
    }
}

@available(iOS 18.0, *)
private struct TripLiveActivityFamilyRouter: View {
    @Environment(\.activityFamily) private var activityFamily

    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    var isStale = false

    var body: some View {
        switch activityFamily {
        case .small:
            // CarPlay Dashboard + Watch Smart Stack — designed card, not Island stitch.
            TripLiveActivitySmallFamilyView(attributes: attributes, state: state)
        default:
            TripLiveActivityFullView(attributes: attributes, state: state, isStale: isStale)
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

// MARK: - Lock Screen

private func liveActivityLuminance(_ fill: Color) -> CGFloat {
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
    UIColor(fill).getRed(&red, green: &green, blue: &blue, alpha: nil)
    func linear(_ channel: CGFloat) -> CGFloat {
        channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
}

/// The circular route mark used in Trip Details, sized for each Live Activity slot.
private struct LiveActivityBusRouteBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let route: String
    let tint: Color
    let size: CGFloat

    private var fill: Color { tint.mix(with: .black, by: 0.25) }

    var body: some View {
        let fill = fill
        let ink: Color = 1.05 / (liveActivityLuminance(fill) + 0.05) >= 4.5 ? .white : .black
        let rimOpacity = contrast == .increased ? 0.85 : (colorScheme == .dark ? 0.68 : 0.35)
        VStack(spacing: size < 30 ? 1 : 2) {
            liveActivityGOLogoImage(height: size * 0.19, tint: ink)
            Text(verbatim: route)
                .font(.system(size: size * 0.37, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, size < 30 ? 2 : 4)
        }
        .foregroundStyle(ink)
        .frame(width: size, height: size)
        .background(fill, in: Circle())
        .overlay { Circle().strokeBorder(.white.opacity(rimOpacity)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Bus \(route)", comment: "Accessibility label for a bus leg. Do not translate the route code."))
    }
}

/// Bus and multi-leg journeys (Union transfers, train + bus), in the style of
/// Transit's lock-screen card: the card takes the color of the leg you're on
/// or about to board, a headline says what to do next, and a bar shows each
/// leg with a location marker at your scheduled position. GO's bus feed has no
/// live GPS and transfers follow one train number, so positions are timetable-based.
private struct LiveActivityBusJourneyCard: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    let legs: [TripLiveActivityJourneyLeg]
    var expandedIsland = false
    var isStale = false

    var body: some View {
        let scheduleAnchor = legs.first?.departure ?? state.departureDate
        TimelineView(LiveActivityMinuteSchedule(anchor: scheduleAnchor)) { timeline in
            if let guidance = TripLiveActivityJourneyProgress.guidance(legs: legs, now: timeline.date) {
                let leg = legs[guidance.legIndex]
                let tint = Color(hex: leg.colorHex)
                VStack(alignment: .leading, spacing: expandedIsland ? 8 : 10) {
                    if !expandedIsland {
                        LiveActivityBrandHeader(compact: false, centered: true)
                            .frame(maxWidth: .infinity)
                    }
                    HStack(alignment: .center, spacing: 12) {
                        routeBadge(leg)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(headline(guidance))
                                .font(.system(size: expandedIsland ? 19 : 22, weight: .heavy, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                            Text(subtitle(guidance, leg: leg, now: timeline.date))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(LiveActivityTheme.paper.opacity(0.85))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(LiveActivityTheme.paper)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    LiveActivityJourneyLegBar(legs: legs, guidance: guidance, now: timeline.date,
                                              onLegColor: !expandedIsland)
                        .accessibilityLabel("Scheduled journey progress")
                    bottomRow(guidance, leg: leg, now: timeline.date)
                }
                .padding(.horizontal, expandedIsland ? 6 : 18)
                .padding(.top, expandedIsland ? 4 : 12)
                .padding(.bottom, expandedIsland ? 4 : 16)
                .frame(maxWidth: .infinity, maxHeight: expandedIsland ? nil : .infinity, alignment: .top)
                .background {
                    if !expandedIsland {
                        ZStack {
                            tint
                            LinearGradient(colors: [.white.opacity(0.10), .black.opacity(0.22)],
                                           startPoint: .top, endPoint: .bottom)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func routeBadge(_ leg: TripLiveActivityJourneyLeg) -> some View {
        if leg.mode == "bus" {
            LiveActivityBusRouteBadge(route: leg.route, tint: Color(hex: leg.colorHex),
                                     size: expandedIsland ? 36 : 42)
        } else {
            HStack(spacing: 5) {
                liveActivityGOLogoImage(height: 14)
                Text(leg.route)
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(LiveActivityTheme.paper)
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(expandedIsland ? Color(hex: leg.colorHex) : .white.opacity(0.22),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityLabel(String(localized: "Train \(leg.route)", comment: "Accessibility label for a train leg. Do not translate the route code."))
        }
    }

    private var isCancelled: Bool { state.statusLabel.localizedCaseInsensitiveContains("cancel") }

    private func headline(_ guidance: TripLiveActivityJourneyProgress.Guidance) -> String {
        if isCancelled { return String(localized: "Trip cancelled", comment: "Live Activity headline when the trip is cancelled") }
        let leg = legs[guidance.legIndex]
        switch guidance.phase {
        case .boarding: return String(localized: "Board at \(compactStationName(leg.boardingName))", comment: "Live Activity headline telling the rider where to board. Do not translate the station name.")
        case .transfer: return String(localized: "Change at \(compactStationName(leg.boardingName))", comment: "Live Activity headline telling the rider where to transfer. Do not translate the station name.")
        case .arrived: return String(localized: "Arrived", comment: "Live Activity headline when the trip has arrived")
        case .riding:
            // Riding reads like the train board: destination up top, "Arrive at …" below,
            // and "Next stop / N stops left" in the bottom row.
            let destination = liveActivityHeadlineStationName(leg.alightingName)
            return String(localized: "to \(destination)", comment: "Live Activity headline while riding toward the destination, e.g. 'to Milton GO'. Do not translate the station name.")
        }
    }

    private func subtitle(_ guidance: TripLiveActivityJourneyProgress.Guidance, leg: TripLiveActivityJourneyLeg, now: Date) -> String {
        let vehicle = leg.mode == "bus"
            ? String(localized: "Bus \(leg.route)", comment: "Live Activity vehicle label for a bus. Do not translate the route code.")
            : String(localized: "\(GOLine.find(code: leg.route)?.name ?? leg.route) train", comment: "Live Activity vehicle label for a train, e.g. 'Lakeshore West train'. Do not translate the line name.")
        switch guidance.phase {
        case .boarding:
            return String(localized: "\(vehicle) to \(compactStationName(leg.alightingName))", comment: "Live Activity boarding subtitle: vehicle and destination. Do not translate station or vehicle names.")
        case .transfer:
            let time = leg.departure.map { String(localized: " at \(liveActivityClockTimeString($0))", comment: "Time suffix appended to a vehicle label, e.g. ' at 4:57 PM'") } ?? ""
            return "\(vehicle)\(time)"
        case .riding:
            // Second line mirrors the train's riding left label: the arrive time.
            let arrival = legs.last?.arrival ?? state.arrivalDate
            if arrival.timeIntervalSince(now) <= 60 {
                return String(localized: "Arriving now", comment: "Live Activity subtitle when arrival is within a minute")
            }
            return String(localized: "Arrive at \(liveActivityClockTimeString(arrival))", comment: "Live Activity subtitle showing scheduled arrival time while riding, e.g. 'Arrive at 4:57 PM'")
        case .arrived:
            return compactStationName(attributes.toName)
        }
    }

    private func boardingPlatformText(for leg: TripLiveActivityJourneyLeg, legIndex: Int) -> String? {
        let raw: String? = legIndex == 0
            ? (state.fromPlatformText ?? LiveActivityStopProgress.platformText(in: state.stopPlatforms, forStopCode: leg.stopCodes.first))
            : LiveActivityStopProgress.platformText(in: state.stopPlatforms, forStopCode: leg.stopCodes.first)
        return liveActivityBoardingPlatformDisplayLabel(raw, isBus: leg.mode == "bus")
    }

    /// "N stops left" / "1 stop left" for the riding bottom row (mirrors the train strip helper).
    private func stopsLeftText(_ count: Int) -> String {
        if count == 1 {
            return String(localized: "1 stop left", comment: "Live Activity value when one stop remains, singular of 'N stops left'")
        }
        return String(localized: "\(count) stops left", comment: "Live Activity secondary text with number of stops remaining, e.g. '3 stops left'")
    }

    /// Before departure: "Departs in 16 min" on the left and gate/platform/zone on the right (blank if none).
    /// Riding (train-style): "Next stop <station>" on the left and "<N> stops left" on the right, no countdown.
    /// Arrived: "Arrived at 4:57 PM".
    private func bottomRow(_ guidance: TripLiveActivityJourneyProgress.Guidance, leg: TripLiveActivityJourneyLeg,
                           now: Date) -> some View {
        let arrival = legs.last?.arrival ?? state.arrivalDate
        let labels = bottomRowLabels(guidance, leg: leg, now: now, arrival: arrival)
        return HStack {
            labels.left
                .monospacedDigit()
            Spacer(minLength: 8)
            if let right = labels.right, !isCancelled {
                right
                    .monospacedDigit()
                    .layoutPriority(1)
            }
        }
        .font(.system(size: expandedIsland ? 14 : 16, weight: .heavy, design: .rounded))
        .foregroundStyle(LiveActivityTheme.paper)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    /// Left/right labels for the bottom row. Riding returns an emphasized "Next stop <station>"
    /// left label and a "N stops left" right label (train style); when stop guidance is missing
    /// (endpoints-only bus) it keeps "Arrive at <time>" on the left and no right-hand value.
    private func bottomRowLabels(_ guidance: TripLiveActivityJourneyProgress.Guidance,
                                 leg: TripLiveActivityJourneyLeg, now: Date, arrival: Date) -> (left: Text, right: Text?) {
        switch guidance.phase {
        case .arrived:
            return (Text(String(localized: "Arrived at \(liveActivityClockTimeString(arrival))", comment: "Live Activity bottom row showing arrival time, e.g. 'Arrived at 4:57 PM'")), nil)
        case .boarding, .transfer:
            let departDate = leg.departure ?? state.departureDate
            let left = Text(OriginBoardingState.departsSecondaryPhrase(until: departDate, now: now))
            let right = boardingPlatformText(for: leg, legIndex: guidance.legIndex).map { Text($0) }
            return (left, right)
        case .riding:
            if let stops = guidance.remainingStops, let next = guidance.nextStopName {
                let compactNext = compactStationName(next)
                if !compactNext.isEmpty, compactNext.caseInsensitiveCompare("Bus stop") != .orderedSame {
                    let left = Text(String(localized: "Next stop ", comment: "Live Activity banner prefix before the next station name. Keep the trailing space."))
                        .fontWeight(.semibold)
                        + Text(compactNext).fontWeight(.heavy)
                    return (left, Text(stopsLeftText(stops)))
                }
            }
            // Endpoints-only bus: no live stop guidance — keep the arrive time, blank right side.
            if arrival.timeIntervalSince(now) <= 60 {
                return (Text(String(localized: "Arriving now", comment: "Live Activity bottom row when arrival is within a minute")), nil)
            }
            return (Text(String(localized: "Arrive at \(liveActivityClockTimeString(arrival))", comment: "Live Activity bottom row showing scheduled arrival time, e.g. 'Arrive at 4:57 PM'")), nil)
        }
    }
}

/// One capsule per leg (sized by ride time), a dot at each change and small caps
/// at either end, with a white location marker at the scheduled position. The
/// current leg is drawn translucent white on its own color; others keep theirs.
private struct LiveActivityJourneyLegBar: View {
    private let colors: [Color]
    private let durations: [TimeInterval]
    private let activeIndex: Int
    private let phase: TripLiveActivityJourneyProgress.Phase
    private let progress: CGFloat
    private let cardTint: Color?
    private let barHeight: CGFloat
    private let markerSize = LiveActivityProgressArrow.size
    private let capWidth: CGFloat = 8
    private let dotSize: CGFloat = 8
    private let gap: CGFloat = 5
    private let destinationHeight: CGFloat = 18
    private var destinationWidth: CGFloat { destinationHeight * 0.8 }
    private var destinationGap: CGFloat { markerSize / 2 + 3 }

    init(legs: [TripLiveActivityJourneyLeg], guidance: TripLiveActivityJourneyProgress.Guidance,
         now: Date, onLegColor: Bool) {
        colors = legs.map { Color(hex: $0.colorHex) }
        durations = legs.map { leg in
            guard let departure = leg.departure, let arrival = leg.arrival else { return 1 }
            return max(60, arrival.timeIntervalSince(departure))
        }
        activeIndex = guidance.legIndex
        phase = guidance.phase
        let leg = legs[guidance.legIndex]
        if let departure = leg.departure, let arrival = leg.arrival, arrival > departure {
            progress = CGFloat(min(1, max(0, now.timeIntervalSince(departure) / arrival.timeIntervalSince(departure))))
        } else {
            progress = 0
        }
        cardTint = onLegColor ? Color(hex: leg.colorHex) : nil
        barHeight = 14
    }

    private func contrastingFill(_ color: Color) -> Color {
        // Check both ends of the card gradient so the fill stays visible as its
        // position moves. The expanded Island uses a solid dark surface.
        let backgrounds = cardTint.map {
            [liveActivityLuminance($0.mix(with: .white, by: 0.10)),
             liveActivityLuminance($0.mix(with: .black, by: 0.22))]
        } ?? [liveActivityLuminance(LiveActivityTheme.ink)]

        func contrast(_ candidate: Color) -> CGFloat {
            let foreground = liveActivityLuminance(candidate)
            return backgrounds.map {
                (max(foreground, $0) + 0.05) / (min(foreground, $0) + 0.05)
            }.min() ?? 1
        }

        guard contrast(color) < 3 else { return color }
        let lighten = contrast(.white) >= contrast(.black)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        guard UIColor(color).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil) else {
            return color
        }

        func adjustedFill(by amount: CGFloat) -> Color {
            let adjustedBrightness = lighten ? brightness + (1 - brightness) * amount : brightness * (1 - amount)
            // Limit desaturation so the route color stays recognizable.
            let adjustedSaturation = lighten ? saturation * (1 - 0.28 * amount) : saturation
            return Color(uiColor: UIColor(hue: hue, saturation: adjustedSaturation, brightness: adjustedBrightness, alpha: 1))
        }

        var lower: CGFloat = 0
        var upper: CGFloat = 1
        for _ in 0..<8 {
            let midpoint = (lower + upper) / 2
            if contrast(adjustedFill(by: midpoint)) >= 3 {
                upper = midpoint
            } else {
                lower = midpoint
            }
        }
        return adjustedFill(by: upper)
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = segments(width: geometry.size.width)
            let midY = geometry.size.height / 2
            ZStack(alignment: .topLeading) {
                Capsule().fill(.white.opacity(0.3))
                    .frame(width: capWidth, height: barHeight)
                    .position(x: capWidth / 2, y: midY)
                ForEach(colors.indices, id: \.self) { index in
                    let segment = layout[index]
                    legCapsule(index, width: segment.width)
                        .position(x: segment.x + segment.width / 2, y: midY)
                    if index + 1 < colors.count {
                        Circle().fill(.white.opacity(0.3))
                            .frame(width: dotSize, height: dotSize)
                            .position(x: segment.x + segment.width + gap + dotSize / 2, y: midY)
                    }
                }
                TransitDestinationPin()
                    .fill(.white.opacity(0.9), style: FillStyle(eoFill: true))
                    .frame(width: destinationWidth, height: destinationHeight)
                    .position(x: geometry.size.width - destinationWidth / 2, y: midY)
                LiveActivityProgressArrow(tint: colors[activeIndex])
                    .position(x: markerX(layout: layout, width: geometry.size.width), y: midY)
            }
        }
        .frame(height: markerSize)
        .accessibilityElement(children: .ignore)
    }

    private func legCapsule(_ index: Int, width: CGFloat) -> some View {
        let own = colors[index]
        let current = index == activeIndex
        let sameAsCard = cardTint == own
        let track: Color = current || sameAsCard
            ? .white.opacity(cardTint == nil ? 0.34 : 0.42)
            : contrastingFill(own)
        return ZStack(alignment: .leading) {
            Capsule().fill(track)
            if current && progress > 0 {
                let fill: Color = cardTint == nil ? contrastingFill(own) : .white.opacity(0.85)
                Capsule().fill(fill)
                    .frame(width: max(0, width * progress))
            }
        }
        .frame(width: width, height: barHeight)
    }

    /// Leg capsules share the width left after caps, dots and gaps, by ride time.
    private func segments(width: CGFloat) -> [(x: CGFloat, width: CGFloat)] {
        let transfers = CGFloat(colors.count - 1)
        let fixed = capWidth + gap + transfers * (dotSize + 2 * gap)
            + destinationGap + destinationWidth
        let available = max(0, width - fixed - CGFloat(colors.count) * barHeight)
        let total = durations.reduce(0, +)
        var x = capWidth + gap
        return durations.map { duration in
            let segmentWidth = barHeight + available * CGFloat(duration / total)
            defer { x += segmentWidth + gap + dotSize + gap }
            return (x, segmentWidth)
        }
    }

    private func markerX(layout: [(x: CGFloat, width: CGFloat)], width: CGFloat) -> CGFloat {
        let half = markerSize / 2
        let segment = layout[activeIndex]
        let x: CGFloat
        switch phase {
        case .boarding: x = segment.x
        case .transfer: x = segment.x - gap - dotSize / 2 // the change dot before this leg
        case .riding: x = segment.x + segment.width * progress
        case .arrived: x = width - destinationWidth - destinationGap
        }
        return min(width - destinationWidth - destinationGap, max(half, x))
    }
}

private struct LiveActivityProgressArrow: View {
    static let size: CGFloat = 26
    let tint: Color

    var body: some View {
        ZStack {
            Circle().fill(LiveActivityTheme.paper)
            Circle().fill(tint.opacity(0.18)).padding(3)
            Image(systemName: "location.north.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
                .rotationEffect(.degrees(90))
        }
        .frame(width: Self.size, height: Self.size)
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        .accessibilityHidden(true)
    }
}

private struct TripLiveActivityFullView: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    var isStale = false
    var expandedIsland = false

    private var journeyLegs: [TripLiveActivityJourneyLeg]? {
        if let legs = attributes.journeyLegs, !legs.isEmpty {
            if legs.count == 1, !legs[0].hasKnownStoppingPattern,
               state.stopCodes.count > 2, let times = state.stopTimes, times.count == state.stopCodes.count {
                let first = legs[0]
                let names = state.stopCodes.enumerated().map { index, code in
                    if index == 0 { return first.boardingName }
                    if index == state.stopCodes.count - 1 { return first.alightingName }
                    return GOStation.station(forStopCode: code)?.displayName ?? ""
                }
                return [TripLiveActivityJourneyLeg(
                    route: first.route, mode: first.mode, colorHex: first.colorHex,
                    stopCodes: state.stopCodes, stopNames: names,
                    stopTimes: times.map { Optional($0) }, hasKnownStoppingPattern: true
                )]
            }
            return legs
        }
        guard attributes.isBus else { return nil }
        let hasStatePattern = state.stopCodes.count > 2 && state.stopTimes?.count == state.stopCodes.count
        let codes = hasStatePattern ? state.stopCodes : [attributes.fromCode, attributes.toCode]
        let times: [Date?] = hasStatePattern ? (state.stopTimes ?? []).map { Optional($0) } : [state.departureDate, state.arrivalDate]
        let names = codes.enumerated().map { index, code in
            if index == 0 { return attributes.fromName }
            if index == codes.count - 1 { return attributes.toName }
            return GOStation.station(forStopCode: code)?.displayName ?? ""
        }
        return [TripLiveActivityJourneyLeg(route: state.lineCode ?? attributes.lineCode ?? "GO", mode: "bus", colorHex: "00853F",
            stopCodes: codes, stopNames: names,
            stopTimes: times, hasKnownStoppingPattern: hasStatePattern)]
    }

    private var lineAccent: Color {
        Color(hex: journeyLegs?.first?.colorHex ?? GOLine.find(code: state.lineCode ?? attributes.lineCode)?.color ?? "#00853F")
    }

    private var isDelayed: Bool {
        liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode)
    }

    var body: some View {
        Group {
            if state.kind == .tracking {
                // Journeys draw their own leg-colored card with a status row, unless the trip
                // opts into the train split layout (dark board + lime bar) via preferSplitBanner.
                if let legs = journeyLegs, state.preferSplitBanner != true {
                    LiveActivityBusJourneyCard(attributes: attributes, state: state, legs: legs, expandedIsland: expandedIsland, isStale: isStale)
                        .clipShape(RoundedRectangle(cornerRadius: expandedIsland ? 0 : 24, style: .continuous))
                } else {
                // Split: dark trip card on top, colored status band flush below.
                // Clip card+strip+background together so lime fills the bottom rounded corners.
                VStack(spacing: 0) {
                    LiveActivityTripCardView(
                        attributes: attributes,
                        state: state,
                        isStale: isStale,
                        lineAccent: lineAccent,
                        expandedIsland: expandedIsland
                    )
                    .frame(maxHeight: expandedIsland ? nil : .infinity)

                    if !expandedIsland {
                        LiveActivityStatusStrip(
                            state: state,
                            isStale: isStale,
                            fromCode: attributes.fromCode,
                            toCode: attributes.toCode,
                            fromName: attributes.fromName,
                            toName: attributes.toName,
                            expandedIsland: false
                        )
                        .overlay(alignment: .top) {
                            LiveActivityTrainJourneyBar(attributes: attributes, state: state, lineAccent: lineAccent)
                                .offset(y: -LiveActivityProgressArrow.size / 2)
                        }
                    } else {
                        LiveActivityTrainJourneyBar(attributes: attributes, state: state, lineAccent: lineAccent)
                            .padding(.horizontal, 6)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: expandedIsland ? nil : .infinity)
                .background {
                    if !expandedIsland {
                    ZStack {
                        LiveActivityTheme.ink
                        RadialGradient(
                            colors: [
                                (isDelayed ? LiveActivityTheme.delayed : lineAccent).opacity(isDelayed ? 0.28 : 0.34),
                                .clear
                            ],
                            center: .center,
                            startRadius: 8,
                            endRadius: 180
                        )
                    }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: expandedIsland ? 0 : 24, style: .continuous))
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    LiveActivityBrandHeader(compact: false, centered: true)
                        .frame(maxWidth: .infinity)

                    LiveActivityHeaderRow(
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
                .frame(maxWidth: .infinity, maxHeight: expandedIsland ? nil : .infinity, alignment: .leading)
                .background {
                    if !expandedIsland {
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
        }
    }
}

// MARK: - CarPlay / Watch small family

/// Layout metrics for the CarPlay / Watch small-family card (~168×72 pt Dashboard slot).
/// Tuned so arc endpoint circles sit *above* UN/AL (not on top of them), and so
/// next-stop + countdown stay readable at Dashboard distance.
private enum LiveActivitySmallFamilyMetrics {
    /// Endpoint circle diameter on the journey arc.
    static let endpointCircleSize: CGFloat = 12
    /// SF Symbol inside the endpoint circle — ~55% of `endpointCircleSize`.
    static var endpointIconSize: CGFloat { endpointCircleSize * 0.55 }
    static let arcStrokeWidth: CGFloat = 3.5
    static let arcTrackOpacity: Double = 0.35
    /// Tall enough that endpoint circles stay inside the arc frame (no bleed onto codes).
    static let arcHeight: CGFloat = 18
    /// Gap under the arc so UN/AL clear the endpoint circles.
    static let arcBottomClearance: CGFloat = 3

    /// Card chrome — matches Figma padding on 19:158.
    static let cardPaddingH: CGFloat = 8
    static let cardPaddingTop: CGFloat = 4
    static let cardPaddingBottom: CGFloat = 5
    static let columnSpacing: CGFloat = 4

    /// Brand row — GO mark + “GO transit watch”.
    static let brandLogoHeight: CGFloat = 6
    static let brandTextSize: CGFloat = 6

    /// Three-column trip row — codes + times sized for CarPlay glanceability.
    static let stationCodeSize: CGFloat = 15
    static let timeSize: CGFloat = 10
    static let statusSize: CGFloat = 5
    static let centerLabelSize: CGFloat = 7
    /// Sentence-case “Next stop Exhibition” under the countdown (not all-caps shout).
    static let nextStopSize: CGFloat = 9
    static let countdownValueSize: CGFloat = 13
    static let platformPillTextSize: CGFloat = 8
    static let platformPillIconSize: CGFloat = 7
    /// Nudge the platform chip toward the journey arc (above DEPARTS/BOARDING).
    static let platformPillLift: CGFloat = 4
    /// Thin bar above the countdown — progress on the current leg only.
    static let nextStopProgressHeight: CGFloat = 3

    /// Pre-departure CarPlay card — designed for the Dashboard slot at a glance.
    static let preDepartureHeaderSize: CGFloat = 9.5
    static let preDepartureTimeSize: CGFloat = 17
    static let preDepartureRouteSize: CGFloat = 11.5
    static let preDepartureCountdownSize: CGFloat = 11
    static let preDepartureStatusSize: CGFloat = 9
    static let preDeparturePlatformSize: CGFloat = 24

    static var stationCodeFont: Font {
        .system(size: stationCodeSize, weight: .bold, design: .rounded)
    }
    static var timeFont: Font { .system(size: timeSize, weight: .semibold) }
    static var statusFont: Font { .system(size: statusSize, weight: .semibold) }
    static var centerLabelFont: Font { .system(size: centerLabelSize, weight: .medium) }
    static var nextStopFont: Font {
        .system(size: nextStopSize, weight: .semibold, design: .rounded)
    }
    static var countdownValueFont: Font {
        .system(size: countdownValueSize, weight: .semibold)
    }
    static var trainDistanceFont: Font {
        .system(size: nextStopSize, weight: .semibold, design: .rounded)
    }
}

/// GO Transit mark + app name — Lock Screen (center) + CarPlay / Watch (leading).
private struct LiveActivityBrandHeader: View {
    /// CarPlay / Watch uses tighter typography; Lock Screen uses the regular size.
    var compact: Bool = false
    var centered: Bool = false
    var lineCode: String? = nil
    var lineName: String? = nil

    /// CarPlay / Watch — Figma brand row (logo + title both 5pt).
    private var logoHeight: CGFloat {
        compact ? (liveActivityIsUPExpress(lineCode: lineCode, lineName: lineName) ? 7.5 : LiveActivitySmallFamilyMetrics.brandLogoHeight) : 10
    }
    private var textSize: CGFloat {
        compact ? LiveActivitySmallFamilyMetrics.brandTextSize : 10
    }

    var body: some View {
        HStack(spacing: compact ? 3 : 5) {
            liveActivityLineLogoImage(lineCode: lineCode, lineName: lineName, height: logoHeight, tint: LiveActivityTheme.paper)

            Text(AppBranding.displayName)
                .font(.system(size: textSize, weight: .semibold, design: .rounded))
                .foregroundStyle(LiveActivityTheme.muted.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: centered ? .infinity : nil, alignment: centered ? .center : .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(AppBranding.displayName), \(liveActivityIsUPExpress(lineCode: lineCode, lineName: lineName) ? "UP Express" : "GO Transit")")
    }
}

private func liveActivityIsUPExpress(lineCode: String?, lineName: String? = nil) -> Bool {
    if let code = lineCode?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), code == "UP" {
        return true
    }
    if let name = lineName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), name.contains("up express") {
        return true
    }
    return false
}

/// Loads the widget’s GO mark, with optional template ink for route badges.
/// Falls back to “GO” if the image is missing at runtime.
@ViewBuilder
private func liveActivityGOLogoImage(height: CGFloat, tint: Color? = nil) -> some View {
    if let uiImage = UIImage(named: "WidgetGOTransitWhite") {
        Image(uiImage: uiImage)
            .renderingMode(tint == nil ? .original : .template)
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .foregroundStyle(tint ?? LiveActivityTheme.paper)
            .accessibilityHidden(true)
    } else {
        Text("GO")
            .font(.system(size: height * 0.85, weight: .black, design: .rounded))
            .foregroundStyle(tint ?? LiveActivityTheme.paper)
            .accessibilityHidden(true)
    }
}

/// Tinted variant for route identity on the compact CarPlay card.
@ViewBuilder
private func liveActivityLineLogoImage(lineCode: String? = nil, lineName: String? = nil, height: CGFloat, tint: Color) -> some View {
    let isUP = liveActivityIsUPExpress(lineCode: lineCode, lineName: lineName)
    if isUP {
        if let uiImage = UIImage(named: "WidgetUPExpressLogo") {
            Image(uiImage: uiImage)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: height)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
        } else {
            Text("UP")
                .font(.system(size: height * 0.85, weight: .black, design: .rounded))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
        }
    } else {
        if let uiImage = UIImage(named: "WidgetGOTransitWhite") {
            Image(uiImage: uiImage)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: height)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
        } else {
            Text("GO")
                .font(.system(size: height * 0.85, weight: .black, design: .rounded))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
        }
    }
}

/// CarPlay / Watch commute mode — driving to platform vs on-board corridor.
private enum LiveActivitySmallFamilyCommuteMode: Equatable {
    case cancelled
    case reminder
    case approachingOrigin
    case atOriginPreDeparture
    case onBoard
    case arriving
    case arrived
}

private func liveActivitySmallFamilyCommuteMode(
    state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes,
    now: Date
) -> LiveActivitySmallFamilyCommuteMode {
    let statusLower = state.statusLabel.lowercased()
    if statusLower.contains("cancel")
        || DepartureStatus(fromString: state.statusLabel) == .cancelled {
        return .cancelled
    }
    if state.kind == .reminder { return .reminder }
    if liveActivityEffectivelyArrived(state: state, toCode: attributes.toCode, now: now, isStale: false) {
        return .arrived
    }

    // Bus and multi-leg trips have no live "left the stop" signal (GO's bus feed has
    // no GPS), so without this they sat on "Departs now" for the whole ride.
    if liveActivityIsScheduleTrackedJourney(attributes),
       now >= state.departureDate.addingTimeInterval(60) {
        return state.arrivalDate.timeIntervalSince(now) <= 120 ? .arriving : .onBoard
    }

    let hasLeft = liveActivityHasLeftOrigin(
        state: state,
        fromCode: attributes.fromCode,
        toCode: attributes.toCode,
        now: now
    )
    if hasLeft {
        if liveActivityIsApproachingDestination(
            state: state,
            toCode: attributes.toCode,
            fromCode: attributes.fromCode,
            now: now
        ) {
            return .arriving
        }
        return .onBoard
    }

    if liveActivitySmallFamilyIsBoardingAtOrigin(
        state: state,
        fromCode: attributes.fromCode,
        toCode: attributes.toCode,
        now: now
    ) {
        return .atOriginPreDeparture
    }

    // CarPlay-first: while driving to the station, default to approach layout
    // (train location + dep countdown) unless the train is already boarding.
    return .approachingOrigin
}

/// Bus and multi-leg (transfer) trips: progress follows the timetable, leg by leg.
private func liveActivityIsScheduleTrackedJourney(_ attributes: TripReminderActivityAttributes) -> Bool {
    attributes.isBus || !(attributes.journeyLegs ?? []).isEmpty
}

/// Flight-style journey card for CarPlay Dashboard and the Watch Smart Stack.
///
/// Origin / dest columns show code + time only (no Departed / On Time under times).
/// On board, the center is station name → leg progress bar → countdown.
/// The top arc remains whole-journey progress (UN → destination); endpoint circles
/// clear the station codes below.
///
/// Without this view / `.supplementalActivityFamilies([.small])`, CarPlay stitches
/// compact Island leading + trailing instead.
private struct TripLiveActivitySmallFamilyView: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState

    /// Official GO line hex (Lakeshore West burgundy, Kitchener green, …).
    private var lineAccent: Color {
        Color(hex: GOLine.find(code: state.lineCode ?? attributes.lineCode)?.color ?? "#00853F")
    }

    private var originPlatformLabel: String? {
        guard liveActivityHasKnownPlatform(state.fromPlatformText) else { return nil }
        return liveActivityCompactPlatformLabel(state.fromPlatformText)
    }

    /// The platform tile intentionally uses its number only: the yellow tile already
    /// establishes its meaning and `P8` wastes the few pixels CarPlay gives us.
    /// Ignore malformed feed values such as "LATE" rather than presenting them as a
    /// platform — a wrong platform is worse than no tile.
    private var originPlatformNumber: String? {
        guard liveActivityHasKnownPlatform(state.fromPlatformText) else { return nil }
        let compact = liveActivityCompactPlatformLabel(state.fromPlatformText)
        guard compact != "P–" else { return nil }

        let parts = compact
            .split(separator: "|")
            .map { part -> String in
                var s = part.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if s.hasPrefix("P") {
                    s = String(s.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return s
            }
            .filter { !$0.isEmpty && $0.contains(where: \.isNumber) }

        if parts.count >= 2 {
            return "\(parts[0])/\(parts[1])"
        } else if let single = parts.first {
            return single
        }
        return nil
    }

    private var preDepartureLineName: String {
        if let line = GOLine.find(code: state.lineCode ?? attributes.lineCode) {
            return line.name
        }
        let name = state.lineName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? attributes.lineName : name
    }

    private var destinationPlatformLabel: String? {
        let raw = state.toPlatformText ?? state.destinationPlatformText(fromCode: attributes.fromCode, toCode: attributes.toCode)
        guard let text = raw, liveActivityHasKnownPlatform(text) else { return nil }
        let compact = liveActivityCompactPlatformLabel(text)
        guard compact != "P–" else { return nil }

        let parts = compact
            .split(separator: "|")
            .map { part -> String in
                var s = part.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if s.hasPrefix("P") {
                    s = String(s.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return s
            }
            .filter { !$0.isEmpty && $0.contains(where: \.isNumber) }

        if parts.count >= 2 {
            return "\(parts[0])/\(parts[1])"
        } else if let single = parts.first {
            return single
        }
        return nil
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let now = timeline.date
            let mode = liveActivitySmallFamilyCommuteMode(
                state: state,
                attributes: attributes,
                now: now
            )
            let center = liveActivitySmallFamilyCenterPhase(
                state: state,
                attributes: attributes,
                now: now,
                commuteMode: mode
            )

            Group {
                if mode == .approachingOrigin
                    || mode == .atOriginPreDeparture
                    || mode == .reminder {
                    // Before boarding, people using CarPlay are trying to catch a train.
                    // The departure clock and platform are more useful than the eventual
                    // destination or a route-progress arc.
                    smallPreDepartureCard(mode: mode, now: now)
                } else if mode == .arriving || mode == .arrived || center.isArrived {
                    smallArrivalCard(mode: mode, now: now)
                } else {
                    let isJourney = liveActivityIsScheduleTrackedJourney(attributes)
                    VStack(spacing: 2) {
                        if isJourney {
                            smallJourneyLegRow(now: now)
                                .padding(.bottom, 1)
                        } else {
                            LiveActivityBrandHeader(
                                compact: true,
                                centered: true,
                                lineCode: state.lineCode ?? attributes.lineCode,
                                lineName: state.lineName.isEmpty ? attributes.lineName : state.lineName
                            )
                                .padding(.bottom, 1)
                        }

                        // Keep arc endpoints clear of UN / AL in the columns below.
                        Group {
                            if isJourney {
                                smallJourneyArc(now: now)
                            } else {
                                smallFamilyTopRow(mode: mode, now: now)
                            }
                        }
                            .padding(.bottom, LiveActivitySmallFamilyMetrics.arcBottomClearance)

                        switch mode {
                        case .onBoard where isJourney:
                            HStack(alignment: .bottom, spacing: LiveActivitySmallFamilyMetrics.columnSpacing) {
                                smallOriginColumn(departed: true)
                                smallJourneyOnBoardCenterColumn(now: now)
                                smallDestinationColumn()
                            }
                        case .onBoard:
                            smallOnBoardColumns(center: center, now: now)
                        default:
                            smallFlightColumns(center: center, now: now)
                        }
                    }
                    .padding(.horizontal, LiveActivitySmallFamilyMetrics.cardPaddingH)
                    .padding(.top, LiveActivitySmallFamilyMetrics.cardPaddingTop)
                    .padding(.bottom, LiveActivitySmallFamilyMetrics.cardPaddingBottom)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background { smallBackground }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// The leg the rider is on or about to board: buses and transfers carry legs; a
    /// plain bus trip gets one synthesized from its route.
    private func smallFamilyCurrentLeg(now: Date) -> TripLiveActivityJourneyLeg? {
        if let legs = attributes.journeyLegs, !legs.isEmpty {
            let index = TripLiveActivityJourneyProgress.guidance(legs: legs, now: now)?.legIndex ?? 0
            return legs[min(max(index, 0), legs.count - 1)]
        }
        guard attributes.isBus else { return nil }
        return TripLiveActivityJourneyLeg(route: state.lineCode ?? attributes.lineCode ?? "GO", mode: "bus",
                                          colorHex: "00853F", stopCodes: [attributes.fromCode, attributes.toCode],
                                          stopNames: [attributes.fromName, attributes.toName],
                                          stopTimes: [state.departureDate, state.arrivalDate])
    }

    @ViewBuilder
    private func smallFamilyHeaderBar(now: Date) -> some View {
        if let leg = smallFamilyCurrentLeg(now: now), leg.mode == "bus" {
            // Bus leg: the GO bus circle (route number in its colour) and where this bus goes.
            HStack(spacing: 6) {
                LiveActivityBusRouteBadge(route: leg.route, tint: Color(hex: leg.colorHex), size: 24)
                Text(verbatim: "→ \(liveActivityReadableStationName(compactStationName(leg.alightingName)))")
                    .font(.system(size: LiveActivitySmallFamilyMetrics.preDepartureRouteSize, weight: .bold, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.paper.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .frame(height: 29)
            .padding(.horizontal, 8)
        } else {
            smallFamilyTrainHeaderBar(lineCode: smallFamilyCurrentLeg(now: now)?.route)
        }
    }

    /// Train leg: the GO mark in the line colour, the line name and the station codes.
    private func smallFamilyTrainHeaderBar(lineCode legLine: String?) -> some View {
        let code = legLine ?? state.lineCode ?? attributes.lineCode
        let name = legLine.flatMap { GOLine.find(code: $0)?.name } ?? preDepartureLineName
        return HStack(spacing: 4) {
            liveActivityLineLogoImage(
                lineCode: code,
                lineName: state.lineName.isEmpty ? attributes.lineName : state.lineName,
                height: 10,
                tint: Color(hex: GOLine.find(code: code)?.color ?? "#00853F")
            )

            Text(name)
                .font(.system(size: LiveActivitySmallFamilyMetrics.preDepartureHeaderSize, weight: .semibold, design: .rounded))
                .foregroundStyle(LiveActivityTheme.paper.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Spacer(minLength: 6)

            Text(verbatim: liveActivityRouteCodesLabel(attributes))
                .font(.system(size: LiveActivitySmallFamilyMetrics.preDepartureRouteSize, weight: .bold, design: .rounded))
                .foregroundStyle(LiveActivityTheme.paper.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
        }
        .frame(height: 29)
        .padding(.horizontal, 8)
    }

    private func smallArrivalPlatformChip(_ platform: String) -> some View {
        let value = attributes.isBus ? platform.replacingOccurrences(of: "P", with: "G") : platform
        return Text(String(localized: "Platform \(value)", comment: "Live Activity platform label, e.g. 'Platform 5'. Do not translate the platform value."))
            .font(.system(
                size: LiveActivitySmallFamilyMetrics.platformPillTextSize + 2,
                weight: .bold,
                design: .rounded
            ))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(Color.black)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(LiveActivityTheme.platformBadge, in: Capsule())
    }

    /// Arrival composition matching pre-departure card UI without the arch:
    /// brand + route header, thin divider, then "Arrived at [Station]" in big text
    /// with the platform chip centered underneath.
    private func smallArrivalCard(
        mode: LiveActivitySmallFamilyCommuteMode,
        now: Date
    ) -> some View {
        let destName: String = {
            let compact = compactStationName(attributes.toName)
            return compact.isEmpty ? attributes.toCode.uppercased() : liveActivityReadableStationName(compact)
        }()
        let isArrived = (mode == .arrived)
        let headline = isArrived
            ? String(localized: "Arrived at \(destName)", comment: "Live Activity arrival card headline when arrived. Do not translate the station name.")
            : String(localized: "Arriving at \(destName)", comment: "Live Activity arrival card headline when arriving. Do not translate the station name.")

        return VStack(spacing: 0) {
            smallFamilyHeaderBar(now: now)

            Rectangle()
                .fill(LiveActivityTheme.paper.opacity(0.22))
                .frame(height: 1)

            VStack(spacing: 3) {
                Text(headline)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.paper)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                if let platform = destinationPlatformLabel {
                    smallArrivalPlatformChip(platform)
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .background(LiveActivityTheme.ink.opacity(0.76))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(headline)\(destinationPlatformLabel.map { ", Platform \($0)" } ?? "")")
    }

    /// Flight-style pre-departure composition: service + status, then the one thing
    /// a rider needs while chasing the train — its departure time and platform.
    private func smallPreDepartureCard(
        mode: LiveActivitySmallFamilyCommuteMode,
        now: Date
    ) -> some View {
        let status = liveActivityPreDepartureStatus(
            state: state,
            attributes: attributes,
            mode: mode
        )

        return VStack(spacing: 0) {
            smallFamilyHeaderBar(now: now)

            Rectangle()
                .fill(LiveActivityTheme.paper.opacity(0.22))
                .frame(height: 1)

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Group {
                        if state.departureDate.timeIntervalSince(now) <= OriginBoardingState.departsNowSeconds {
                            Text("Departs now")
                        } else {
                            Text("in ") + Text(.currentDate, format: LiveActivityClockPolicy.minutesCountdown(until: state.departureDate))
                        }
                    }
                        .font(.system(size: LiveActivitySmallFamilyMetrics.preDepartureCountdownSize, weight: .medium, design: .rounded))
                        .foregroundStyle(LiveActivityTheme.paper.opacity(0.72))
                        .monospacedDigit()
                        .lineLimit(1)

                    Text(state.departureDate, format: liveActivitySmallFamilyTimeFormat)
                        .font(.system(size: LiveActivitySmallFamilyMetrics.preDepartureTimeSize, weight: .medium, design: .rounded))
                        .foregroundStyle(liveActivityDepartTimeColor(state, attributes: attributes))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        // The rounded `1` has extra left-side bearing. This keeps
                        // the visible clock edge aligned with the countdown above.
                        .offset(x: -1)
                }

                Spacer(minLength: 6)

                VStack(alignment: .center, spacing: 2) {
                    Text(status)
                        .font(.system(size: LiveActivitySmallFamilyMetrics.preDepartureStatusSize, weight: .semibold, design: .rounded))
                        .foregroundStyle(liveActivityPreDepartureStatusColor(state, attributes: attributes))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    if let platform = originPlatformNumber {
                        smallPreDeparturePlatformSquare(platform)
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .background(LiveActivityTheme.ink.opacity(0.76))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(preDepartureLineName), \(status), \(attributes.fromName) to \(attributes.toName), departs at \(liveActivityClockTimeString(state.departureDate))\(originPlatformNumber.map { ", platform \($0)" } ?? "")")
    }

    /// Keeps the platform visible without spending a whole row on a capsule.
    private func smallPreDeparturePlatformSquare(_ platform: String) -> some View {
        let isDual = platform.contains("/")
        return Text(platform)
            .font(.system(size: isDual ? 10.5 : 13, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.black)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, isDual ? 4 : 0)
            .frame(minWidth: LiveActivitySmallFamilyMetrics.preDeparturePlatformSize)
            .frame(height: LiveActivitySmallFamilyMetrics.preDeparturePlatformSize)
            .background(LiveActivityTheme.platformBadge, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityLabel("Platform \(platform)")
    }

    @ViewBuilder
    private func smallFamilyTopRow(
        mode: LiveActivitySmallFamilyCommuteMode,
        now: Date
    ) -> some View {
        // Always keep the journey arc on CarPlay — on-board briefly used stop dashes,
        // which read as “arc removed” in the Dashboard slot.
        switch mode {
        case .approachingOrigin, .atOriginPreDeparture:
            let hasDeparted = liveActivityHasLeftOrigin(
                state: state,
                fromCode: attributes.fromCode,
                toCode: attributes.toCode,
                now: now
            )
            LiveActivitySmallFamilyJourneyArc(
                start: state.departureDate,
                end: state.arrivalDate,
                now: now,
                accent: lineAccent,
                stopCodes: liveActivitySpineStopCodes(
                    state: state,
                    fromCode: attributes.fromCode,
                    toCode: attributes.toCode
                ),
                lastPassedIndex: state.effectiveLastPassedIndex(fromCode: attributes.fromCode, toCode: attributes.toCode, now: now),
                hasDepartedOrigin: hasDeparted,
                // Before departure, keep the route arc static. The live
                // approach estimate must not look like trip progress.
                trainAlongArc: nil, vehicleSymbol: attributes.vehicleSymbol
            )
            .frame(height: LiveActivitySmallFamilyMetrics.arcHeight)
        default:
            let hasDeparted = liveActivityHasLeftOrigin(
                state: state,
                fromCode: attributes.fromCode,
                toCode: attributes.toCode,
                now: now
            )
            LiveActivitySmallFamilyJourneyArc(
                start: state.departureDate,
                end: state.arrivalDate,
                now: now,
                accent: lineAccent,
                stopCodes: liveActivitySpineStopCodes(
                    state: state,
                    fromCode: attributes.fromCode,
                    toCode: attributes.toCode
                ),
                lastPassedIndex: state.effectiveLastPassedIndex(fromCode: attributes.fromCode, toCode: attributes.toCode, now: now),
                hasDepartedOrigin: hasDeparted, vehicleSymbol: attributes.vehicleSymbol
            )
            .frame(height: LiveActivitySmallFamilyMetrics.arcHeight)
        }
    }

    /// Bus / transfer trips: the arc fills on the timetable, with a dot at each transfer.
    private func smallJourneyArc(now: Date) -> some View {
        let start = state.departureDate
        let total = max(state.arrivalDate.timeIntervalSince(start), 60)
        let legs = attributes.journeyLegs ?? []
        let marks: [CGFloat] = legs.dropLast().compactMap { leg in
            guard let arrival = leg.arrival else { return nil }
            return CGFloat(min(max(arrival.timeIntervalSince(start) / total, 0.08), 0.92))
        }
        return LiveActivitySmallFamilyJourneyArc(
            start: start,
            end: state.arrivalDate,
            now: now,
            accent: lineAccent,
            hasDepartedOrigin: now >= start,
            vehicleSymbol: attributes.vehicleSymbol,
            transferMarks: marks
        )
        .frame(height: LiveActivitySmallFamilyMetrics.arcHeight)
    }

    /// Bus / transfer trips on the arc card: the current leg (bus route or GO line) and
    /// where it goes, in the brand row's slot.
    private func smallJourneyLegRow(now: Date) -> some View {
        let leg = smallFamilyCurrentLeg(now: now)
        let tint = Color(hex: leg?.colorHex ?? "00853F")
        let isBus = leg?.mode == "bus"
        let route = leg?.route ?? (state.lineCode ?? attributes.lineCode ?? "")
        let label = isBus ? route : (GOLine.find(code: route)?.code ?? route)
        let destination = liveActivityReadableStationName(compactStationName(leg?.alightingName ?? attributes.toName))
        return HStack(spacing: 3) {
            HStack(spacing: 2) {
                liveActivityGOLogoImage(height: 5, tint: .white)
                Text(verbatim: label)
                    .font(.system(size: 7, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)
            .frame(height: 10)
            .background(tint.mix(with: .black, by: 0.25), in: Capsule())

            Text(verbatim: "→ \(destination)")
                .font(.system(size: 7, weight: .semibold, design: .rounded))
                .foregroundStyle(LiveActivityTheme.paper.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .combine)
    }

    /// Bus / transfer trips on board: next stop (or where to change) and progress on this leg.
    private func smallJourneyOnBoardCenterColumn(now: Date) -> some View {
        let legs = attributes.journeyLegs ?? []
        let guidance = legs.isEmpty ? nil : TripLiveActivityJourneyProgress.guidance(legs: legs, now: now)
        let leg = guidance.map { legs[min(max($0.legIndex, 0), legs.count - 1)] }
        let isLastLeg = guidance.map { $0.legIndex >= legs.count - 1 } ?? true
        let label: String
        var progress: CGFloat? = nil
        if let guidance, let leg, guidance.phase == .transfer {
            label = String(localized: "Change at \(liveActivityReadableStationName(compactStationName(leg.boardingName)))")
        } else {
            let from = leg?.departure ?? state.departureDate
            let to = leg?.arrival ?? state.arrivalDate
            progress = CGFloat(min(max(now.timeIntervalSince(from) / max(to.timeIntervalSince(from), 60), 0), 1))
            if let next = guidance?.nextStopName, !next.isEmpty {
                label = liveActivityReadableStationName(compactStationName(next))
            } else if !isLastLeg, let leg {
                label = String(localized: "Change at \(liveActivityReadableStationName(compactStationName(leg.alightingName)))")
            } else {
                label = liveActivityReadableStationName(compactStationName(attributes.toName))
            }
        }
        return VStack(spacing: 2) {
            Text(verbatim: label)
                .font(LiveActivitySmallFamilyMetrics.nextStopFont)
                .foregroundStyle(LiveActivityTheme.paper.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let progress {
                LiveActivitySmallFamilyNextStopProgressBar(progress: progress)
                    .frame(height: LiveActivitySmallFamilyMetrics.nextStopProgressHeight)
                    .padding(.horizontal, 2)
            }
        }
        .multilineTextAlignment(.center)
        .frame(minWidth: 52, maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Yellow departure platform chip — walk icon + P# (matches in-app `ShellPlatformChip`).
    @ViewBuilder
    private func smallFamilyDeparturePlatformPill(show: Bool) -> some View {
        if show, let platform = originPlatformLabel {
            HStack(spacing: 3) {
                Image(systemName: "figure.walk")
                    .font(.system(
                        size: LiveActivitySmallFamilyMetrics.platformPillIconSize,
                        weight: .bold
                    ))
                Text(platform)
                    .font(.system(
                        size: LiveActivitySmallFamilyMetrics.platformPillTextSize,
                        weight: .heavy,
                        design: .rounded
                    ))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(Color.black)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(LiveActivityTheme.platformBadge, in: Capsule())
            .offset(y: -LiveActivitySmallFamilyMetrics.platformPillLift)
            .accessibilityLabel("Platform \(platform)")
        }
    }

    /// Muted phase label + white countdown value (Figma 19:158).
    private func smallFamilyCountdownBlock(
        center: LiveActivitySmallFamilyCenterPhase,
        now: Date,
        showDeparturePlatform: Bool = false
    ) -> some View {
        VStack(spacing: 1) {
            smallFamilyDeparturePlatformPill(show: showDeparturePlatform)

            Text(center.label)
                .font(LiveActivitySmallFamilyMetrics.centerLabelFont)
                .foregroundStyle(LiveActivityTheme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            if center.showCountdown {
                liveActivityTimerText(until: center.targetDate, now: now)
                    .font(LiveActivitySmallFamilyMetrics.countdownValueFont)
                    .foregroundStyle(LiveActivityTheme.paper)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .multilineTextAlignment(.center)
        .frame(minWidth: 56, maxWidth: .infinity)
    }

    /// Train at platform — platform pill + dep countdown (Union-style boarding).
    private func smallBoardingColumns(
        center: LiveActivitySmallFamilyCenterPhase,
        now: Date
    ) -> some View {
        HStack(alignment: .bottom, spacing: LiveActivitySmallFamilyMetrics.columnSpacing) {
            smallOriginColumn(departed: false)
            smallCenterColumn(center: center, now: now)
            smallDestinationColumn()
        }
    }

    /// Yellow destination arrival platform chip — tram icon + P# (matches in-app arrival badge).
    @ViewBuilder
    private func smallFamilyDestinationPlatformPill(show: Bool) -> some View {
        if show, let platform = destinationPlatformLabel {
            HStack(spacing: 2) {
                Image(systemName: attributes.vehicleSymbol)
                    .font(.system(
                        size: LiveActivitySmallFamilyMetrics.platformPillIconSize,
                        weight: .bold
                    ))
                Text(platform)
                    .font(.system(
                        size: LiveActivitySmallFamilyMetrics.platformPillTextSize,
                        weight: .heavy,
                        design: .rounded
                    ))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .foregroundStyle(Color.black)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(LiveActivityTheme.platformBadge, in: Capsule())
            .offset(y: -LiveActivitySmallFamilyMetrics.platformPillLift)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Platform \(platform)")
        }
    }

    private func smallArrivedColumns() -> some View {
        let destName: String = {
            let compact = compactStationName(attributes.toName)
            return compact.isEmpty ? attributes.toCode : liveActivityReadableStationName(compact)
        }()

        return HStack(alignment: .bottom, spacing: LiveActivitySmallFamilyMetrics.columnSpacing) {
            smallOriginColumn(departed: true)
            VStack(spacing: 2) {
                Text(destName)
                    .font(LiveActivitySmallFamilyMetrics.nextStopFont)
                    .foregroundStyle(LiveActivityTheme.paper.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
                Text("Arrived")
                    .font(.system(size: LiveActivitySmallFamilyMetrics.countdownValueSize - 1, weight: .semibold))
                    .foregroundStyle(LiveActivityTheme.lime)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(minWidth: 52, maxWidth: .infinity)
            .multilineTextAlignment(.center)
            smallDestinationColumn(showPlatform: true)
                .layoutPriority(1)
        }
    }

    /// Standard flight columns — leave reminder or generic pre-departure.
    private func smallFlightColumns(
        center: LiveActivitySmallFamilyCenterPhase,
        now: Date
    ) -> some View {
        HStack(alignment: .bottom, spacing: LiveActivitySmallFamilyMetrics.columnSpacing) {
            smallOriginColumn(departed: false)
            smallCenterColumn(center: center, now: now)
            smallDestinationColumn()
        }
    }

    /// Driving to station — train distance in center, dep platform left, Union arr right.
    private func smallApproachingOriginColumns(
        center: LiveActivitySmallFamilyCenterPhase,
        now: Date
    ) -> some View {
        HStack(alignment: .bottom, spacing: LiveActivitySmallFamilyMetrics.columnSpacing) {
            smallOriginColumn(departed: false)
            smallApproachCenterColumn(center: center, now: now)
            smallDestinationColumn()
        }
    }

    /// On board — next stop name, leg progress bar, minutes/seconds to that stop.
    private func smallOnBoardColumns(
        center: LiveActivitySmallFamilyCenterPhase,
        now: Date
    ) -> some View {
        HStack(alignment: .bottom, spacing: LiveActivitySmallFamilyMetrics.columnSpacing) {
            smallOriginColumn(departed: true)
            smallOnBoardCenterColumn(center: center, now: now)
            smallDestinationColumn()
        }
    }

    /// Origin stop code + scheduled departure (no Departed / Boarding under the time).
    private func smallOriginColumn(departed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: liveActivityShortStopLabel(code: attributes.fromCode, name: attributes.fromName))
                .font(LiveActivitySmallFamilyMetrics.stationCodeFont)
                .foregroundStyle(departed ? LiveActivityTheme.muted : LiveActivityTheme.paper)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(state.departureDate, format: liveActivitySmallFamilyTimeFormat)
                .font(LiveActivitySmallFamilyMetrics.timeFont)
                .foregroundStyle(departed ? LiveActivityTheme.muted.opacity(0.85) : liveActivityIslandTimeColor(state, attributes: attributes))
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(departed ? 0.38 : 1.0)
    }

    /// Driving to station — dep platform + countdown (no train-location status line).
    private func smallApproachCenterColumn(
        center: LiveActivitySmallFamilyCenterPhase,
        now: Date
    ) -> some View {
        smallFamilyCountdownBlock(
            center: center,
            now: now,
            showDeparturePlatform: true
        )
    }

    /// Station name → leg progress → countdown (arc above is whole trip).
    private func smallOnBoardCenterColumn(
        center: LiveActivitySmallFamilyCenterPhase,
        now: Date
    ) -> some View {
        let nextLabel = liveActivityNextStopDisplayLabel(
            state: state,
            fromCode: attributes.fromCode,
            toCode: attributes.toCode,
            stopNames: liveActivityStopNames(attributes)
        )
        let legProgress = liveActivityNextStopLegProgress(
            state: state,
            fromCode: attributes.fromCode,
            toCode: attributes.toCode,
            now: now
        )
        let hideLegProgressBar = liveActivityPassengerCorridorIsNonstop(
            state: state,
            fromCode: attributes.fromCode,
            toCode: attributes.toCode
        )


        return VStack(spacing: 2) {
            Text(nextLabel.map(liveActivityReadableStationName) ?? "Station")
                .font(LiveActivitySmallFamilyMetrics.nextStopFont)
                .foregroundStyle(LiveActivityTheme.paper.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)

            if !hideLegProgressBar {
                LiveActivitySmallFamilyNextStopProgressBar(progress: legProgress)
                    .frame(height: LiveActivitySmallFamilyMetrics.nextStopProgressHeight)
                    .padding(.horizontal, 2)
            }

            // No countdown under the bar: next-stop ETAs drift, so a ticking timer reads
            // as falsely precise while driving. The bar alone conveys progress.
        }
        .multilineTextAlignment(.center)
        .frame(minWidth: 52, maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func onBoardCenterAccessibilityLabel(
        nextLabel: String?,
        countdown: String
    ) -> String {
        "\(countdown), \(liveActivityCarPlayNextStopPhrase(nextLabel))"
    }

    /// Phase-aware countdown — DEPARTS IN / ARRIVES IN / ARRIVED / LEAVE IN.
    private func smallCenterColumn(
        center: LiveActivitySmallFamilyCenterPhase,
        now: Date
    ) -> some View {
        smallFamilyCountdownBlock(
            center: center,
            now: now,
            showDeparturePlatform: true
        )
    }

    /// Destination stop code + arrival time only (no On Time / status under the time).
    private func smallDestinationColumn(showPlatform: Bool = false) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            HStack(spacing: 4) {
                Text(verbatim: liveActivityShortStopLabel(code: attributes.toCode, name: attributes.toName))
                    .font(LiveActivitySmallFamilyMetrics.stationCodeFont)
                    .foregroundStyle(LiveActivityTheme.paper)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                smallFamilyDestinationPlatformPill(show: showPlatform)
            }

            Text(state.arrivalDate, format: liveActivitySmallFamilyTimeFormat)
                .font(LiveActivitySmallFamilyMetrics.timeFont)
                .foregroundStyle(liveActivityIslandTimeColor(state, attributes: attributes))
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// Soft line wash — corridor color without competing with the journey columns.
    private var smallBackground: some View {
        ZStack {
            LiveActivityTheme.ink
            RadialGradient(
                colors: [lineAccent.opacity(0.5), lineAccent.opacity(0.12), .clear],
                center: .topTrailing,
                startRadius: 4,
                endRadius: 120
            )
        }
    }
}

/// Center label + countdown target for the small-family flight card.
private struct LiveActivitySmallFamilyCenterPhase {
    let label: String
    let targetDate: Date
    let showCountdown: Bool
    var countdownColor: Color?
    /// Semantic flag so callers can branch without comparing the localized `label`.
    var isArrived: Bool = false
}

/// Uppercase center copy and countdown target — reuses origin/arrival journey helpers.
private func liveActivitySmallFamilyCenterPhase(
    state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes,
    now: Date,
    commuteMode: LiveActivitySmallFamilyCommuteMode? = nil
) -> LiveActivitySmallFamilyCenterPhase {
    let statusLower = state.statusLabel.lowercased()
    if statusLower.contains("cancel")
        || DepartureStatus(fromString: state.statusLabel) == .cancelled {
        return LiveActivitySmallFamilyCenterPhase(
            label: String(localized: "CANCELLED", comment: "Live Activity small family center label when the trip is cancelled"),
            targetDate: state.departureDate,
            showCountdown: false,
            countdownColor: LiveActivityTheme.delayed
        )
    }

    if state.kind == .reminder {
        return LiveActivitySmallFamilyCenterPhase(
            label: String(localized: "LEAVE IN", comment: "Live Activity small family center label above a countdown to when the rider should leave"),
            targetDate: state.departureDate,
            showCountdown: true
        )
    }

    if commuteMode == .arrived
        || liveActivityEffectivelyArrived(state: state, toCode: attributes.toCode, now: now, isStale: false) {
        return LiveActivitySmallFamilyCenterPhase(
            label: String(localized: "Arrived", comment: "Live Activity small family center label when the trip has arrived"),
            targetDate: state.arrivalDate,
            showCountdown: false,
            isArrived: true
        )
    }

    if statusLower.contains("unavailable")
        || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable {
        return LiveActivitySmallFamilyCenterPhase(
            label: String(localized: "SCHEDULED", comment: "Live Activity small family center label when only scheduled times are available"),
            targetDate: state.arrivalDate,
            showCountdown: false
        )
    }

    let hasLeft = liveActivityHasLeftOrigin(
        state: state,
        fromCode: attributes.fromCode,
        toCode: attributes.toCode,
        now: now
    )
    if hasLeft || commuteMode == .onBoard {
        return LiveActivitySmallFamilyCenterPhase(
            label: String(localized: "ARRIVES IN", comment: "Live Activity small family center label above a countdown to arrival"),
            targetDate: liveActivityNextStopArrivalDate(
                state: state,
                fromCode: attributes.fromCode,
                toCode: attributes.toCode
            ),
            showCountdown: true
        )
    }

    if liveActivitySmallFamilyIsBoardingAtOrigin(
        state: state,
        fromCode: attributes.fromCode,
        toCode: attributes.toCode,
        now: now
    ) || commuteMode == .atOriginPreDeparture {
        return LiveActivitySmallFamilyCenterPhase(
            label: String(localized: "BOARDING", comment: "Live Activity small family center label when the train is boarding"),
            targetDate: state.departureDate,
            showCountdown: true
        )
    }

    return LiveActivitySmallFamilyCenterPhase(
        label: String(localized: "DEPARTS IN", comment: "Live Activity small family center label above a countdown to departure"),
        targetDate: state.departureDate,
        showCountdown: true
    )
}

/// Train at the corridor origin before wheels-up — glance stopped at FROM and/or Metrolinx “Boarding”.
private func liveActivitySmallFamilyIsBoardingAtOrigin(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    now: Date
) -> Bool {
    let hasLeft = liveActivityHasLeftOrigin(
        state: state,
        fromCode: fromCode,
        toCode: toCode,
        now: now
    )
    guard !hasLeft else { return false }

    if OriginBoardingState.isBoardingAtOrigin(
        fromCode: fromCode,
        atStationCode: state.atStationCode,
        isInMotion: state.isInMotion,
        hasLeftOrigin: false,
        statusLabel: state.statusLabel
    ) {
        return true
    }

    let status = state.statusLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if status == "b" || status == "boarding" { return true }
    if status.contains("early"),
       OriginBoardingState.passengerCodesMatch(state.atStationCode, fromCode),
       state.isInMotion == false {
        return true
    }
    return false
}

/// Compact clock for CarPlay / Watch columns (`7:05AM` style).
private var liveActivitySmallFamilyTimeFormat: Date.FormatStyle {
    .dateTime.hour(.defaultDigits(amPM: .abbreviated)).minute()
}

/// Semicircle journey arc — departure (arrow) and destination (tram) endpoints,
/// solid white progress fill, and an optional white location marker for the train.
private struct LiveActivitySmallFamilyJourneyArc: View {
    let start: Date
    let end: Date
    let now: Date
    let accent: Color
    var stopCodes: [String] = []
    var lastPassedIndex: Int = -1
    /// False until the train has left the rider's boarding stop — arc stays empty (train dot only).
    var hasDepartedOrigin: Bool = true
    /// When set, draws a moving location marker along the arc (commute approach phase).
    var trainAlongArc: CGFloat? = nil
    var vehicleSymbol: String = "tram.fill"
    /// Where each transfer happens along the arc (0…1), drawn as dots.
    var transferMarks: [CGFloat] = []

    /// White stroke length — trip progress only after leaving the boarding stop.
    /// Pre-boarding: empty arc; optional `trainAlongArc` dot shows upstream train only.
    private var progressFill: CGFloat {
        LiveActivityStopProgress.journeyArcProgress(
            start: start,
            end: end,
            now: now,
            stopCodes: stopCodes,
            lastPassedIndex: lastPassedIndex,
            hasDepartedOrigin: hasDepartedOrigin,
            trainAlongArc: trainAlongArc
        )
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let dotSize = LiveActivitySmallFamilyMetrics.endpointCircleSize
            let inset: CGFloat = 2
            // Center endpoints inside the frame so circles don’t bleed onto UN/AL below.
            let endpointY = height - (dotSize / 2)
            let leftPoint = CGPoint(x: inset + dotSize / 2, y: endpointY)
            let rightPoint = CGPoint(x: width - inset - dotSize / 2, y: endpointY)
            let controlPoint = CGPoint(x: width / 2, y: -6)
            let arc = LiveActivitySmallFamilyArcShape(
                from: leftPoint,
                to: rightPoint,
                control: controlPoint
            )
            let trackColor = LiveActivityTheme.paper.opacity(LiveActivitySmallFamilyMetrics.arcTrackOpacity)
            let progressColor = LiveActivityTheme.paper

            ZStack {
                arc
                    .stroke(
                        trackColor,
                        style: StrokeStyle(
                            lineWidth: LiveActivitySmallFamilyMetrics.arcStrokeWidth,
                            lineCap: .round
                        )
                    )

                // Trip progress (after departure); pre-boarding stays gray track + optional train dot.
                arc
                    .trim(from: 0, to: progressFill)
                    .stroke(
                        progressColor,
                        style: StrokeStyle(
                            lineWidth: LiveActivitySmallFamilyMetrics.arcStrokeWidth,
                            lineCap: .round
                        )
                    )

                ForEach(Array(transferMarks.enumerated()), id: \.offset) { _, mark in
                    let reached = progressFill >= mark
                    Circle()
                        .fill(reached ? progressColor : LiveActivityTheme.ink)
                        .frame(width: 8, height: 8)
                        .overlay { Circle().strokeBorder(progressColor, lineWidth: 1.5) }
                        .position(arc.point(at: mark))
                }

                smallFamilyArcEndpoint(
                    systemName: "arrow.up.forward",
                    at: leftPoint,
                    size: dotSize,
                    fill: progressColor
                )
                smallFamilyArcEndpoint(
                    systemName: vehicleSymbol,
                    at: rightPoint,
                    size: dotSize,
                    fill: progressColor
                )

                if let trainAlongArc {
                    let trainPoint = arc.point(at: trainAlongArc)
                    Circle()
                        .fill(LiveActivityTheme.paper)
                        .frame(width: 8, height: 8)
                        .overlay {
                            Image(systemName: "location.fill")
                                .font(.system(size: 5, weight: .bold))
                                .foregroundStyle(LiveActivityTheme.ink)
                        }
                        .position(trainPoint)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Endpoint circle — white fill with dark SF Symbol.
    private func smallFamilyArcEndpoint(
        systemName: String,
        at point: CGPoint,
        size: CGFloat,
        fill: Color
    ) -> some View {
        Circle()
            .fill(fill)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: systemName)
                    .font(.system(size: LiveActivitySmallFamilyMetrics.endpointIconSize, weight: .bold))
                    .foregroundStyle(LiveActivityTheme.ink)
            }
            .position(point)
    }
}

/// Quadratic arc between origin and destination endpoints (CarPlay small family).
private struct LiveActivitySmallFamilyArcShape: Shape {
    let from: CGPoint
    let to: CGPoint
    let control: CGPoint

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: from)
        path.addQuadCurve(to: to, control: control)
        return path
    }

    /// Point along the quadratic curve at parameter `t` (0 = origin, 1 = destination).
    func point(at t: CGFloat) -> CGPoint {
        let clamped = min(max(t, 0), 1)
        let oneMinus = 1 - clamped
        let x = oneMinus * oneMinus * from.x
            + 2 * oneMinus * clamped * control.x
            + clamped * clamped * to.x
        let y = oneMinus * oneMinus * from.y
            + 2 * oneMinus * clamped * control.y
            + clamped * clamped * to.y
        return CGPoint(x: x, y: y)
    }
}

/// Mirrors the Trips list card: line rail, codes + times, platform, countdown, ride summary.
private struct LiveActivityTripCardView: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    var isStale = false
    let lineAccent: Color
    var expandedIsland = false

    var body: some View {
        HStack(spacing: 0) {
            if !expandedIsland {
                Rectangle()
                    .fill(isDelayedStatus ? LiveActivityTheme.delayed : lineAccent)
                    .frame(width: 6)
                    .opacity(hasLeftOrigin ? 0.35 : 1.0)
            }

            VStack(spacing: expandedIsland ? 4 : 11) {
                if !expandedIsland {
                    LiveActivityBrandHeader(compact: false, centered: true)
                }
            HStack(alignment: .top, spacing: expandedIsland ? 6 : 8) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(attributes.isBus || attributes.journeyLegs != nil ? attributes.fromName : attributes.fromCode.uppercased())
                        .font(.system(size: stationAndClockFontSize, weight: .semibold))
                        .foregroundStyle(LiveActivityTheme.paper)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    Text(liveActivityClockTimeString(state.departureDate))
                        .font(.system(size: stationAndClockFontSize, weight: .medium))
                        .foregroundStyle(originDepartTimeColor)
                        .monospacedDigit()
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    }
                    if !hasLeftOrigin,
                       let fromPlatform = state.fromPlatformText,
                       liveActivityHasKnownPlatform(fromPlatform) {
                        // Boarding: platform only — strip already says “Boarding at …”.
                        if isBoardingAtOrigin {
                            Text(liveActivityCompactPlatformLabel(fromPlatform))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(originPlatformUnderTimeColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        } else {
                            (Text(liveActivityCompactPlatformLabel(fromPlatform))
                                .foregroundStyle(originPlatformUnderTimeColor)
                             + Text(" · \(originStatusUnderTimeLabel)")
                                .foregroundStyle(originStatusUnderTimeColor))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    } else {
                        Text(originStatusUnderTimeLabel)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(originStatusUnderTimeColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .frame(minWidth: 64, alignment: .leading)
                .layoutPriority(1)
                .opacity(hasLeftOrigin ? 0.35 : 1.0)

                LiveActivityTripCardCenter(
                    state: state,
                    compact: true,
                    fromCode: attributes.fromCode,
                    toCode: attributes.toCode,
                    fromName: attributes.fromName,
                    toName: attributes.toName,
                    showsBrandInCenter: false,
                    usesDots: true, vehicleSymbol: attributes.vehicleSymbol
                )
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)

                VStack(alignment: .trailing, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(liveActivityClockTimeString(state.arrivalDate))
                            .font(.system(size: stationAndClockFontSize, weight: .medium))
                            .foregroundStyle(destinationArriveTimeColor)
                            .monospacedDigit()
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Text(attributes.isBus || attributes.journeyLegs != nil ? attributes.toName : attributes.toCode.uppercased())
                            .font(.system(size: stationAndClockFontSize, weight: .semibold))
                            .foregroundStyle(LiveActivityTheme.paper)
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                    }
                    if shouldShowDestinationPlatform,
                       let destPlatform = state.destinationPlatformText(
                        fromCode: attributes.fromCode,
                        toCode: attributes.toCode
                    ),
                    liveActivityHasKnownPlatform(destPlatform) {
                        (Text(liveActivityCompactPlatformLabel(destPlatform))
                            .foregroundStyle(LiveActivityTheme.paper)
                         + Text(" · \(destinationStatusUnderTimeLabel)")
                            .foregroundStyle(destinationStatusUnderTimeColor))
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityLabel(String(localized: "Arrival platform \(liveActivityCompactPlatformLabel(destPlatform)), \(destinationStatusUnderTimeLabel)", comment: "Accessibility label for the arrival platform and status. Do not translate the platform value."))
                    } else {
                        Text(destinationStatusUnderTimeLabel)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(destinationStatusUnderTimeColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .frame(minWidth: 64, alignment: .trailing)
                .layoutPriority(1)
            }
            }
            .padding(.horizontal, expandedIsland ? 6 : 12)
            .padding(.top, expandedIsland ? 0 : 12)
            .padding(.bottom, expandedIsland ? 4 : 17)
        }
    }

    private var stationAndClockFontSize: CGFloat {
        expandedIsland ? 19 : 20
    }

    /// Destination platform only before leave, when approaching, or after arrival — not mid-corridor.
    private var shouldShowDestinationPlatform: Bool {
        liveActivityShouldShowDestinationPlatform(
            state: state,
            attributes: attributes,
            hasLeftOrigin: hasLeftOrigin,
            hasArrived: hasArrived
        )
    }

    /// True once the train has left the FROM stop — origin delay is no longer the story.
    private var hasLeftOrigin: Bool {
        liveActivityHasLeftOrigin(state: state, fromCode: attributes.fromCode, toCode: attributes.toCode)
    }

    private var hasArrived: Bool {
        liveActivityIsStoppedAtDestination(state: state, toCode: attributes.toCode)
            || state.statusLabel.localizedCaseInsensitiveContains("arrived")
    }

    private var isUnavailableStatus: Bool {
        let lower = state.statusLabel.lowercased()
        return lower.contains("unavailable")
            || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable
    }

    private var isDelayedStatus: Bool {
        liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode)
    }

    private var isCancelledStatus: Bool {
        let lower = state.statusLabel.lowercased()
        return lower.contains("cancel")
            || DepartureStatus(fromString: state.statusLabel) == .cancelled
    }

    private var isBoardingAtOrigin: Bool {
        OriginBoardingState.isBoardingAtOrigin(
            fromCode: attributes.fromCode,
            atStationCode: state.atStationCode,
            isInMotion: state.isInMotion,
            hasLeftOrigin: hasLeftOrigin,
            statusLabel: state.statusLabel
        )
    }

    /// Platform under origin time — white matching destination platform.
    private var originPlatformUnderTimeColor: Color {
        LiveActivityTheme.paper
    }

    private var originDepartTimeColor: Color {
        if hasLeftOrigin { return LiveActivityTheme.muted }
        if isCancelledStatus || isDelayedStatus { return LiveActivityTheme.delayed }
        if isUnavailableStatus { return LiveActivityTheme.muted }
        return liveActivityDepartTimeColor(state, attributes: attributes)
    }

    private var originStatusUnderTimeLabel: String {
        if isCancelledStatus { return String(localized: "Cancelled", comment: "Departure status: trip is cancelled") }
        if isUnavailableStatus { return String(localized: "Scheduled", comment: "Departure status shown under a clock time when live tracking is unavailable") }
        if hasLeftOrigin { return String(localized: "Departed", comment: "Departure status: train has already left") }
        if isBoardingAtOrigin {
            return String(localized: "Boarding", comment: "Departure status: train is boarding now")
        }
        if isDelayedStatus {
            if let detail = state.statusDetail?.trimmingCharacters(in: .whitespacesAndNewlines), !detail.isEmpty {
                return liveActivityFormatDelayDetail(detail)
            }
            return String(localized: "Delayed", comment: "Departure status: train is behind schedule")
        }
        return liveActivityStatusUnderTimeLabel(state)
    }

    private var originStatusUnderTimeColor: Color {
        if isCancelledStatus { return LiveActivityTheme.delayed }
        if hasLeftOrigin || isUnavailableStatus { return LiveActivityTheme.muted.opacity(0.85) }
        if isBoardingAtOrigin {
            return LiveActivityTheme.lime.opacity(0.9)
        }
        if isDelayedStatus { return LiveActivityTheme.delayed }
        return liveActivityStatusUnderTimeColor(state, attributes: attributes)
    }

    private var isDestinationDelayed: Bool {
        isDelayedStatus || liveActivityIsDestinationDelayed(state: state, attributes: attributes)
    }

    private var destinationArriveTimeColor: Color {
        if isCancelledStatus { return LiveActivityTheme.delayed }
        if hasArrived || isUnavailableStatus { return LiveActivityTheme.muted }
        if isDestinationDelayed {
            return LiveActivityTheme.delayed
        }
        return liveActivityDepartTimeColor(state, attributes: attributes)
    }

    private var destinationStatusUnderTimeLabel: String {
        let now = Date()
        if liveActivityEffectivelyArrived(
            state: state,
            toCode: attributes.toCode,
            now: now,
            isStale: isStale
        ) {
            return String(localized: "Arrived", comment: "Live Activity status when the trip has arrived")
        }
        if isCancelledStatus { return String(localized: "Cancelled", comment: "Departure status: trip is cancelled") }
        if hasArrived { return String(localized: "Arrived", comment: "Live Activity status when the trip has arrived") }
        if isUnavailableStatus { return String(localized: "Scheduled", comment: "Departure status shown under a clock time when live tracking is unavailable") }
        if isStale { return String(localized: "Estimated", comment: "Live Activity arrival status when the feed is stale") }
        if !LiveActivityStopProgress.passengerCodesMatch(state.atStationCode, attributes.toCode) && now >= state.arrivalDate {
            return String(localized: "Last estimate", comment: "Live Activity arrival status when past ETA without destination arrival")
        }
        if isDelayedStatus {
            if let detail = state.statusDetail?.trimmingCharacters(in: .whitespacesAndNewlines), !detail.isEmpty {
                return liveActivityFormatDelayDetail(detail)
            }
            return String(localized: "Delayed", comment: "Departure status: train is behind schedule")
        }
        return liveActivityDestinationStatusLabel(state: state, attributes: attributes)
    }

    private var destinationStatusUnderTimeColor: Color {
        if isCancelledStatus { return LiveActivityTheme.delayed }
        if isStale { return LiveActivityTheme.muted.opacity(0.85) }
        if isDelayedStatus { return LiveActivityTheme.delayed }
        if isUnavailableStatus { return LiveActivityTheme.muted.opacity(0.85) }
        return liveActivityDestinationStatusUnderTimeColor(state: state, attributes: attributes)
    }
}

private struct LiveActivityTripCardCenter: View {
    let state: TripReminderActivityAttributes.ContentState
    let compact: Bool
    var fromCode: String = ""
    var toCode: String = ""
    var fromName: String = ""
    var toName: String = ""
    /// Lock Screen: brand + spine + route caption stacked in the center column.
    var showsBrandInCenter: Bool = false
    var usesDots: Bool = false
    var vehicleSymbol: String = "tram.fill"

    var body: some View {
        // Platform + next-stop copy live on the bottom status strip — center keeps
        // brand, stop spine, and route caption (top → bottom).
        VStack(spacing: compact ? 4 : 6) {
            if !compact && showsBrandInCenter {
                LiveActivityBrandHeader(compact: false, centered: true)
            }

            LiveActivityStopSpine(
                stopCodes: spineStopCodes,
                lastPassedIndex: effectiveLastPassedIndex,
                compact: compact,
                isInMotion: state.isInMotion,
                departureDate: state.departureDate,
                arrivalDate: state.arrivalDate,
                vehicleSymbol: vehicleSymbol, usesDots: usesDots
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

    private var effectiveLastPassedIndex: Int {
        state.effectiveLastPassedIndex(fromCode: fromCode, toCode: toCode, now: Date())
    }

    /// "Union – Brampton" under the stop spine dashes.
    private var routeEndpointsCaption: String {
        liveActivityRouteEndpointsCaption(
            fromCode: fromCode,
            toCode: toCode,
            fromName: fromName,
            toName: toName
        )
    }

    private var spineStopCodes: [String] {
        liveActivitySpineStopCodes(state: state, fromCode: fromCode, toCode: toCode)
    }
}

/// Full-width status band under the tracking trip card.
/// Left: optional leading icon + primary/secondary; right: walk+P# chip or plain `--`.
private struct LiveActivityStatusStrip: View {
    let state: TripReminderActivityAttributes.ContentState
    var isStale = false
    let fromCode: String
    let toCode: String
    let fromName: String
    let toName: String
    /// Tighter padding for CarPlay / Watch small family; copy and colors stay the same.
    var compact: Bool = false
    var expandedIsland = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let original = liveActivityBannerContent(
                state: state,
                fromCode: fromCode,
                toCode: toCode,
                fromName: fromName,
                toName: toName,
                now: timeline.date,
                isStale: isStale
            )
            let content = original
            HStack(alignment: .center, spacing: 12) {
                if content.leadingIcon != .none {
                    Group {
                        switch content.leadingIcon {
                        case .none:
                            EmptyView()
                        case .arrivedCheckmark:
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(content.usesDelayedBarColor ? LiveActivityTheme.delayed : LiveActivityTheme.ink)
                                .accessibilityHidden(true)
                        case .cancelledWarning:
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(LiveActivityTheme.delayed)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(width: 28, alignment: .leading)
                }

                stripCenterCopy(content, now: timeline.date)
                    .frame(maxWidth: .infinity)

                Group {
                    switch content.platformStyle {
                    case .chip(let platformText):
                        LiveActivityStatusStripPlatformChip(
                            platformText: platformText,
                            usesBadgeColors: content.usesDelayedBarColor || content.lightTextOnDarkBar,
                            compact: compact,
                            expandedIsland: expandedIsland
                        )
                    case .plainDashes:
                        // Same ink as the arrival checkmark — no box, no walk icon.
                        Text("––")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .foregroundStyle(content.usesDelayedBarColor ? LiveActivityTheme.paper.opacity(0.5) : LiveActivityTheme.ink)
                            .accessibilityLabel(String(localized: "Platform unknown", comment: "Accessibility label when the platform is unknown"))
                    }
                }
                // Match leading icon width on arrived so station + “Arrived” centers in the strip.
                .frame(minWidth: content.centersArrivedLayout ? 28 : 0, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, expandedIsland ? 6 : (compact ? 8 : 13))
            .frame(maxWidth: .infinity)
            .background(content.barColor)
            .overlay(alignment: .top) {
                if content.usesDelayedBarColor && !expandedIsland {
                    Rectangle()
                        .fill(LiveActivityTheme.paper.opacity(0.12))
                        .frame(height: 0.5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: expandedIsland ? 16 : 0, style: .continuous))
        }
    }

    /// Driver-sized strip type when `compact` (CarPlay / Watch); Lock Screen stays 16 / 13.
    private var stripPrimarySize: CGFloat { expandedIsland ? 14 : (compact ? 18 : 16) }
    private var stripSecondarySize: CGFloat { expandedIsland ? 11 : (compact ? 14 : 13) }

    /// Default: left-aligned status. Arrived: station centered with “Arrived” under it.
    @ViewBuilder
    private func stripCenterCopy(_ content: LiveActivityBannerContent, now: Date) -> some View {
        let isDelayedBar = content.usesDelayedBarColor
        if content.centersArrivedLayout {
            VStack(spacing: 2) {
                Text(content.primary)
                    .font(.system(size: stripPrimarySize, weight: .heavy))
                    .foregroundStyle(isDelayedBar ? LiveActivityTheme.paper : LiveActivityTheme.ink)
                    .lineLimit(1)
                Text(content.secondary ?? "Arrived")
                    .font(.system(size: stripSecondarySize, weight: .semibold))
                    .foregroundStyle(isDelayedBar ? LiveActivityTheme.paper.opacity(0.85) : LiveActivityTheme.ink.opacity(0.92))
                    .lineLimit(1)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                stripPrimaryText(content, now: now)
                if let secondary = content.secondary, !secondary.isEmpty {
                    Text(secondary)
                        .font(.system(size: stripSecondarySize, weight: .semibold))
                        .foregroundStyle(content.lightTextOnDarkBar
                            ? LiveActivityTheme.muted
                            : (isDelayedBar ? LiveActivityTheme.paper.opacity(0.88) : LiveActivityTheme.ink.opacity(0.92)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// “Next stop ” + bold station name when `emphasizedStation` is set.
    @ViewBuilder
    private func stripPrimaryText(_ content: LiveActivityBannerContent, now: Date) -> some View {
        let primaryColor = content.lightTextOnDarkBar
            ? LiveActivityTheme.paper
            : (content.usesDelayedBarColor ? LiveActivityTheme.delayed : LiveActivityTheme.ink)
        if let target = content.countdownTargetDate {
            (
                Text(content.primary)
                    .font(.system(size: stripPrimarySize, weight: .semibold))
                // Minutes only ("18 minutes", "1 hour, 5 minutes"), stopping at 0: a stale
                // activity isn't re-rendered, and an offset would count back up after the
                // train left ("Departure in 19 minutes").
                + Text(.currentDate, format: LiveActivityClockPolicy.minutesCountdown(until: target, now: now))
                    .font(.system(size: stripPrimarySize, weight: .heavy))
            )
            .foregroundStyle(primaryColor)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        } else if let station = content.emphasizedStation, !station.isEmpty {
            (
                Text(content.primary)
                    .font(.system(size: stripPrimarySize, weight: .semibold))
                + Text(station)
                    .font(.system(size: stripPrimarySize, weight: .heavy))
            )
            .foregroundStyle(primaryColor)
            .lineLimit(1)
        } else {
            Text(content.primary)
                .font(.system(size: stripPrimarySize, weight: .semibold))
                .foregroundStyle(primaryColor)
                .lineLimit(1)
        }
    }
}

/// Walk + P# in a rounded square — colors adapt to lime vs delay-orange / dark bars.
private struct LiveActivityStatusStripPlatformChip: View {
    let platformText: String?
    /// Delay-orange or dark (stale, scheduled-only) bar → yellow badge with black type;
    /// lime bar → ink chip (same as strip label) + white type.
    let usesBadgeColors: Bool
    var compact: Bool = false
    var expandedIsland: Bool = false

    private var hasKnown: Bool {
        liveActivityHasKnownPlatform(platformText)
    }

    private var label: String {
        hasKnown ? liveActivityCompactPlatformLabel(platformText) : "--"
    }

    /// Lime strip: match “Departure in …” label color (ink). Orange/dark: yellow badge.
    private var certainty: PlatformCertainty {
        hasKnown ? PlatformCertainty(token: platformText) : .confirmed
    }

    private var fill: Color {
        guard certainty == .confirmed else { return .clear }
        if usesBadgeColors {
            return hasKnown ? LiveActivityTheme.platformBadge : Color.black.opacity(0.55)
        }
        return LiveActivityTheme.ink.opacity(hasKnown ? 1 : 0.55)
    }

    private var contentColor: Color {
        guard certainty == .confirmed else { return usesBadgeColors ? LiveActivityTheme.paper : LiveActivityTheme.ink }
        if usesBadgeColors {
            return hasKnown ? LiveActivityTheme.ink : LiveActivityTheme.paper.opacity(0.75)
        }
        return LiveActivityTheme.paper.opacity(hasKnown ? 1 : 0.75)
    }

    private var isDual: Bool {
        label.contains("|") || label.contains("&")
    }

    private var iconSize: CGFloat {
        (compact || expandedIsland) ? 13 : 15
    }

    private var textSize: CGFloat {
        if compact || expandedIsland {
            return isDual ? 12 : 13
        }
        return isDual ? 14 : 16
    }

    private var paddingH: CGFloat {
        (compact || expandedIsland) ? 8 : (isDual ? 10 : 12)
    }

    private var paddingV: CGFloat {
        (compact || expandedIsland) ? 6 : 8
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: certainty.symbolName)
                .font(.system(size: iconSize, weight: .bold))
            Text(label)
                .font(.system(size: textSize, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(contentColor)
        .padding(.horizontal, paddingH)
        .padding(.vertical, paddingV)
        .background(fill, in: RoundedRectangle(cornerRadius: (compact || expandedIsland) ? 8 : 10, style: .continuous))
        .overlay {
            if certainty != .confirmed {
                RoundedRectangle(cornerRadius: (compact || expandedIsland) ? 8 : 10, style: .continuous)
                    .strokeBorder(contentColor, style: StrokeStyle(lineWidth: 1.5, dash: certainty == .likely ? [4, 3] : []))
            }
        }
        .accessibilityLabel(certainty != .confirmed ? liveActivityUnconfirmedPlatformLabel(label, certainty: certainty) : hasKnown ? String(localized: "Platform \(label)", comment: "Accessibility label for a known platform. Do not translate the platform value.") : String(localized: "Platform unknown", comment: "Accessibility label when the platform is unknown"))
    }
}

/// Station label for Live Activity headlines — prefer a readable name over a code (KE → Kennedy).
/// Resolves a stop code to a real passenger-station name, or `nil` when the code
/// is unknown / an internal track segment. Unlike `liveActivityStopDisplayLabel`
/// it never echoes the raw code back, so bad copy like "en route from WICE" can't leak.
private func liveActivityResolvedStationName(code: String?) -> String? {
    guard let code else { return nil }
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
    return nil
}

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
    let lineName: String
    let kind: TripLiveActivityKind

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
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

/// Dynamic Island leading header: trip number or route label.
private struct LiveActivityExpandedLeadingHeader: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState

    private var lineName: String {
        state.lineName.isEmpty ? attributes.lineName : state.lineName
    }

    private var tripNumber: String? {
        let trip = attributes.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trip?.isEmpty == false) ? trip : nil
    }

    var body: some View {
        HStack(spacing: 6) {
            if let tripNumber {
                Text(tripNumber)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else if !lineName.isEmpty {
                Text(lineName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LiveActivityTheme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else {
                Text(liveActivityExpandedHeaderLabel(attributes: attributes, state: state))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LiveActivityTheme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }
}

// MARK: - Route Row

private struct LiveActivityRouteRow: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    let compact: Bool

    var body: some View {
        let hasLeft = liveActivityHasLeftOrigin(state: state, fromCode: attributes.fromCode, toCode: attributes.toCode)
        HStack(alignment: .top, spacing: compact ? 6 : 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(attributes.isBus || attributes.journeyLegs != nil ? attributes.fromName : attributes.fromCode.uppercased())
                    .font(.system(size: compact ? 16 : 22, weight: .bold, design: .rounded))
                    .foregroundStyle(hasLeft ? LiveActivityTheme.muted : LiveActivityTheme.paper)
                Text(compactStationName(attributes.fromName))
                    .font(.system(size: compact ? 9 : 11, weight: .medium))
                    .foregroundStyle(LiveActivityTheme.muted)
                    .lineLimit(1)
                if state.kind == .tracking {
                    Text(state.departureDate, format: .dateTime.hour().minute())
                        .font(.system(size: compact ? 11 : 13, weight: .bold, design: .rounded))
                        .foregroundStyle(hasLeft ? LiveActivityTheme.muted : (liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode) ? LiveActivityTheme.delayed : LiveActivityTheme.lime))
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
            .opacity(hasLeft ? 0.38 : 1.0)

            LiveActivityRouteConnector(
                stopCodes: spineStopCodes,
                lastPassedIndex: state.effectiveLastPassedIndex(fromCode: attributes.fromCode, toCode: attributes.toCode, now: Date()),
                centerTime: state.kind == .tracking ? nil : state.arrivalDate,
                centerDurationUntil: state.kind == .tracking ? state.arrivalDate : nil,
                compact: compact,
                isInMotion: state.isInMotion,
                departureDate: state.departureDate,
                arrivalDate: state.arrivalDate, vehicleSymbol: attributes.vehicleSymbol
            )
            .frame(maxWidth: .infinity)

            VStack(alignment: .trailing, spacing: 2) {
                Text(attributes.isBus || attributes.journeyLegs != nil ? attributes.toName : attributes.toCode.uppercased())
                    .font(.system(size: compact ? 16 : 22, weight: .bold, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.paper)
                Text(compactStationName(attributes.toName))
                    .font(.system(size: compact ? 9 : 11, weight: .medium))
                    .foregroundStyle(LiveActivityTheme.muted)
                    .lineLimit(1)
                if state.kind == .tracking {
                    Text(state.arrivalDate, format: .dateTime.hour().minute())
                        .font(.system(size: compact ? 11 : 13, weight: .bold, design: .rounded))
                        .foregroundStyle(liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode) ? LiveActivityTheme.delayed : LiveActivityTheme.lime)
                        .monospacedDigit()
                }
                if let toPlatform = nonEmptyPlatform(state.toPlatformText) {
                    // Arrival platform — white (vs yellow departure) so it's clearly the dest.
                    Text(platformLabel(toPlatform))
                        .font(.system(size: compact ? 9 : 11, weight: .semibold))
                        .foregroundStyle(LiveActivityTheme.paper)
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
        var trimmed = raw
            .replacingOccurrences(of: "Platform ", with: "Plat ")
            .replacingOccurrences(of: "Scheduled platform ", with: "Plat ")
            .replacingOccurrences(of: "Predicted platform ", with: "Plat ")
            .replacingOccurrences(of: "Track ", with: "Plat ")
        // Strip trailing "· Scheduled" / "· Predicted" / "· was N" qualifiers so
        // the column label reads "Plat 2" instead of "Plat 2 · Scheduled".
        if let dotRange = trimmed.range(of: "·") {
            trimmed = String(trimmed[..<dotRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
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
    var isInMotion: Bool? = nil
    var departureDate: Date? = nil
    var arrivalDate: Date? = nil
    var vehicleSymbol: String = "tram.fill"

    var body: some View {
        VStack(spacing: compact ? 2 : 4) {
            if let centerDurationUntil {
                liveActivityTimerText(until: centerDurationUntil, now: Date())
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
                compact: compact,
                isInMotion: isInMotion,
                departureDate: departureDate,
                arrivalDate: arrivalDate, vehicleSymbol: vehicleSymbol
            )
        }
    }
}

/// Horizontal dash progress between stops — dim until passed, full white after.
/// The leg to the next stop gently pulses while en route.
private struct LiveActivityStopSpine: View {
    let stopCodes: [String]
    let lastPassedIndex: Int
    let compact: Bool
    var isInMotion: Bool? = nil
    var departureDate: Date? = nil
    var arrivalDate: Date? = nil
    var vehicleSymbol: String = "tram.fill"
    var usesDots = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var codes: [String] {
        stopCodes.isEmpty ? ["•", "•"] : stopCodes
    }

    private var segmentCount: Int {
        max(codes.count - 1, 1)
    }

    private var dashHeight: CGFloat { compact ? 3 : 4 }
    private var dashSpacing: CGFloat { compact ? 3 : 4 }
    private static let upcomingOpacity: Double = 0.28

    /// Segment index for the leg leading to the next stop (matches `liveActivityNextStopDisplayLabel`).
    private var activeSegmentIndex: Int? {
        guard segmentCount > 0 else { return nil }
        // Dots represent stations. Until the boarding origin has been passed,
        // there is no active next station to highlight (even if departure is late).
        if usesDots && lastPassedIndex < 0 { return nil }
        let now = Date()
        if let arrivalDate, now >= arrivalDate { return nil }

        let nextStopIndex: Int
        if lastPassedIndex >= 0 {
            nextStopIndex = lastPassedIndex + 1
        } else {
            nextStopIndex = min(1, codes.count - 1)
        }
        guard nextStopIndex < codes.count else { return nil }
        let segment = nextStopIndex - 1
        guard segment >= 0, segment < segmentCount else { return nil }
        return segment
    }

    private func journeyProgress(at now: Date) -> Double {
        if let arrivalDate, now >= arrivalDate { return 1.0 }
        guard let departureDate, let arrivalDate else {
            if lastPassedIndex >= 0 {
                return min(0.9, Double(lastPassedIndex + 1) / Double(max(codes.count, 2)))
            }
            return 0.0
        }
        if now < departureDate && lastPassedIndex < 0 { return 0.0 }
        let total = arrivalDate.timeIntervalSince(departureDate)
        guard total > 0 else { return 0.0 }
        let timeRatio = max(0, min(1, now.timeIntervalSince(departureDate) / total))
        if codes.count >= 2 && lastPassedIndex >= 0 {
            let stopRatio = Double(lastPassedIndex + 1) / Double(codes.count)
            return max(timeRatio, stopRatio * 0.9)
        }
        return timeRatio
    }

    private var sideDots: Int {
        let intermediateCount = max(0, codes.count - 2)
        if intermediateCount <= 4 {
            return 2
        } else if intermediateCount <= 6 {
            return 3
        } else if intermediateCount <= 8 {
            return 4
        } else {
            return 5
        }
    }

    private func dotOpacity(
        dotIndex: Int,
        totalDots: Int,
        progress: Double,
        pulse: Double,
        animate: Bool
    ) -> Double {
        let intermediateCount = max(0, codes.count - 2)
        let isPassed: Bool
        let isNext: Bool

        let hasDepartedOrigin = lastPassedIndex >= 0 || (progress > 0.05 && isInMotion != false)

        if intermediateCount == totalDots && codes.count >= 2 {
            let stopIndex = dotIndex + 1
            let hopThreshold = Double(stopIndex) / Double(codes.count - 1)
            isPassed = (lastPassedIndex >= stopIndex) || (progress >= hopThreshold)
            let isNextStop = hasDepartedOrigin && (lastPassedIndex == dotIndex)
            let isNextByProgress = hasDepartedOrigin && !isPassed && (progress >= Double(dotIndex) / Double(codes.count - 1))
            isNext = !isPassed && (isNextStop || isNextByProgress)
        } else {
            let step = 1.0 / Double(totalDots + 1)
            let threshold = Double(dotIndex + 1) * step
            let prevThreshold = Double(dotIndex) * step

            let stopRatio = (codes.count > 1 && lastPassedIndex >= 0)
                ? Double(lastPassedIndex + 1) / Double(codes.count)
                : 0.0
            let effectiveProgress = max(progress, stopRatio)

            isPassed = effectiveProgress >= threshold
            isNext = hasDepartedOrigin && !isPassed && (effectiveProgress >= prevThreshold || dotIndex == 0)
        }

        if isPassed {
            return 0.92
        }
        if isNext && animate {
            return 0.28 + pulse * 0.45
        }
        return 0.28
    }

    private func tramOpacity(progress: Double, pulse: Double, animate: Bool) -> Double {
        if progress >= 1.0 { return 0.95 }
        let isPastMidpoint: Bool
        if codes.count >= 2 && lastPassedIndex >= 0 {
            isPastMidpoint = lastPassedIndex >= sideDots || progress >= 0.42
        } else {
            isPastMidpoint = progress >= 0.42
        }
        let isMidway = progress >= 0.38 && progress < 0.62
        if isMidway && animate {
            return 0.55 + pulse * 0.4
        }
        if isPastMidpoint { return 0.95 }
        return 0.55
    }

    private func shouldPulse(at date: Date) -> Bool {
        guard activeSegmentIndex != nil else { return false }
        if let arrivalDate, date >= arrivalDate { return false }
        if let departureDate {
            return date >= departureDate.addingTimeInterval(-90)
        }
        return isInMotion != false
    }

    /// 0…1 breathing curve for the active dash (~1.4s period).
    private func pulseAmount(at date: Date) -> Double {
        let period = 1.4
        let t = date.timeIntervalSinceReferenceDate
        return (sin(t * 2 * .pi / period) + 1) / 2
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: false)) { timeline in
            let pulse = pulseAmount(at: timeline.date)
            let animate = shouldPulse(at: timeline.date) && !reduceMotion

            if usesDots {
                let p = journeyProgress(at: timeline.date)
                let count = sideDots
                let total = count * 2
                HStack(spacing: 6) {
                    // Left dots
                    HStack(spacing: 5) {
                        ForEach(0..<count, id: \.self) { dotIdx in
                            Circle()
                                .fill(LiveActivityTheme.paper.opacity(dotOpacity(dotIndex: dotIdx, totalDots: total, progress: p, pulse: pulse, animate: animate)))
                                .frame(width: 4.5, height: 4.5)
                        }
                    }

                    // Symmetrical Center Train Icon
                    Image(systemName: vehicleSymbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LiveActivityTheme.paper.opacity(tramOpacity(progress: p, pulse: pulse, animate: animate)))
                        .frame(width: 16)

                    // Right dots
                    HStack(spacing: 5) {
                        ForEach(0..<count, id: \.self) { rightIdx in
                            let dotIdx = count + rightIdx
                            Circle()
                                .fill(LiveActivityTheme.paper.opacity(dotOpacity(dotIndex: dotIdx, totalDots: total, progress: p, pulse: pulse, animate: animate)))
                                .frame(width: 4.5, height: 4.5)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .frame(height: 20)
            } else {
            HStack(spacing: dashSpacing) {
                ForEach(0..<segmentCount, id: \.self) { index in
                    let passed = index <= lastPassedIndex
                    let isActive = index == activeSegmentIndex
                    let opacity = dashOpacity(passed: passed, isActive: isActive, pulse: pulse, animate: animate)
                    let heightScale: CGFloat = (isActive && animate) ? CGFloat(1 + pulse * 0.45) : 1

                    Capsule()
                        .fill(LiveActivityTheme.paper.opacity(opacity))
                        .frame(height: dashHeight * heightScale)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private func dashOpacity(passed: Bool, isActive: Bool, pulse: Double, animate: Bool) -> Double {
        if isActive {
            if animate {
                return 0.55 + pulse * 0.45
            }
            return 0.85
        }
        return passed ? 1 : Self.upcomingOpacity
    }

    private var accessibilityLabel: String {
        let total = PassengerStopCount.total(in: codes)
        guard lastPassedIndex > 0 else {
            return "\(total) stops, none passed yet"
        }
        let passed = min(lastPassedIndex, total)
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
            liveActivityTimerText(until: state.departureDate, now: Date())
                .font(.system(size: 15, weight: .black, design: .rounded))
                .foregroundStyle(LiveActivityTheme.lime)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Progress

/// Draws the thin train progress line at the edge of the status strip.
private struct LiveActivityTrainJourneyBar: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    let lineAccent: Color

    private var fromCode: String { attributes.fromCode }
    private var toCode: String { attributes.toCode }
    private var fromName: String { attributes.fromName }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let now = timeline.date
            let hasLeft = liveActivityHasLeftOrigin(state: state, fromCode: fromCode, toCode: toCode, now: now)
            let isApproaching = state.shouldShowTrainApproachProgressLine(
                fromCode: fromCode, toCode: toCode, hasLeftOrigin: hasLeft
            )
            let arrived = liveActivityIsStoppedAtDestination(state: state, toCode: toCode)
                || state.statusLabel.localizedCaseInsensitiveContains("arrived")
            let isLate = liveActivityIsDelayed(state, fromCode: fromCode, toCode: toCode, now: now)
                || (hasLeft && liveActivityIsDestinationDelayed(state: state, attributes: attributes))
            let accent = isLate ? LiveActivityTheme.delayed : lineAccent
            let progress: CGFloat = if arrived {
                1
            } else if isApproaching {
                state.trainApproachProgressLineFill(fromCode: fromCode, toCode: toCode)
            } else if hasLeft {
                liveActivityCompactJourneyProgress(attributes: attributes, state: state, now: now)
            } else {
                0
            }

            GeometryReader { proxy in
                let width = proxy.size.width
                let markerRadius = LiveActivityProgressArrow.size / 2
                let inset = min(markerRadius + 5, width / 2)
                let markerX = min(max(inset, width * progress), width - inset)
                ZStack {
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(LiveActivityTheme.paper.opacity(0.14))
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [accent.opacity(0.55), accent],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: min(width, max(4, width * progress)))
                    }
                    .frame(height: 3)
                    LiveActivityProgressArrow(tint: accent)
                        .position(x: markerX, y: proxy.size.height / 2)
                }
            }
            .frame(height: LiveActivityProgressArrow.size)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isApproaching
                ? liveActivityTrainApproachProgressAccessibilityLabel(fill: progress)
                : liveActivityCompactLeadingAccessibility(attributes: attributes, state: state, now: now, progress: progress))
        }
    }

    private func liveActivityTrainApproachProgressAccessibilityLabel(fill: CGFloat) -> String {
        let percent = Int((fill * 100).rounded())
        let boarding = compactStationName(fromName)
        if let km = state.trainDistanceToOriginLabel() {
            return String(localized: "\(km) to \(boarding), \(percent) percent of approach", comment: "Accessibility label describing distance to the boarding station and approach progress. Do not translate the station name.")
        }
        if let fallback = state.trainApproachingOriginFallbackLabel(
            fromCode: fromCode,
            toCode: toCode
        ) {
            let phrase = liveActivityApproachFallbackDisplay(
                fallback,
                boardingStation: boarding
            )
            return String(localized: "\(phrase), \(percent) percent of approach", comment: "Accessibility label describing the train's approach phrase and approach progress")
        }
        return String(localized: "Approaching \(boarding), \(percent) percent of approach", comment: "Accessibility label describing approach toward the boarding station. Do not translate the station name.")
    }
}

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

/// Widget-local twin of Trips `InterwovenPathMark` (widgets target can’t see AppTheme).
private struct LiveActivityInterwovenPathMark: View {
    var body: some View {
        Canvas { context, size in
            let stroke = max(2.5, size.height * 0.22)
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
            context.stroke(
                lower,
                with: .color(LiveActivityTheme.lime),
                style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round)
            )
            context.stroke(
                upper,
                with: .color(LiveActivityTheme.paper),
                style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round)
            )
        }
        .accessibilityHidden(true)
    }
}

/// Fires on the exact minute boundaries counted from `anchor` so ActivityKit's
/// flipbook covers a full hour of minute ticks rather than exhausting its frame budget on 1s ticks.
private struct LiveActivityMinuteSchedule: TimelineSchedule {
    let anchor: Date

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        let offset = startDate.timeIntervalSince(anchor)
        var nextBoundary = anchor.addingTimeInterval(((offset / 60).rounded(.down) + 1) * 60)
        if nextBoundary <= startDate {
            nextBoundary = startDate.addingTimeInterval(60)
        }
        var emittedStart = false
        return AnyIterator {
            if !emittedStart {
                emittedStart = true
                return startDate
            }
            defer { nextBoundary = nextBoundary.addingTimeInterval(60) }
            return nextBoundary
        }
    }
}

/// A system-updated timer that always proposes a compact width to the Island.
private struct LiveActivityCompactCountdownLabel: View {
    let target: Date
    let now: Date
    let nowWithin: TimeInterval
    var isStale = false
    var isLimitedInWidth = false
    var alignment: Alignment = .trailing
    var destinationName: String = ""
    var isDeparture = false
    var isMinimal = false
    var tint = LiveActivityTheme.paper

    private var primaryColor: Color {
        isStale ? LiveActivityTheme.muted : tint
    }

    @Environment(\.locale) private var locale

    private func countdownFont(showsHours: Bool) -> Font {
        let size: CGFloat = if isLimitedInWidth {
            12
        } else if isMinimal {
            showsHours && isStale ? 12 : 15
        } else {
            showsHours && isStale ? 17 : 19
        }
        if locale.language.languageCode?.identifier == "en" {
            // The font has bold tabular digits and regular lowercase letters,
            // so the system can keep rendering the countdown as one live Text.
            return .custom("GOCountdown-Regular", fixedSize: size)
        }
        return .system(size: size, weight: .bold, design: .rounded)
    }

    var body: some View {
        let seconds = target.timeIntervalSince(now)
        // The system timer rounds up, so 59 minutes plus a fraction already needs the hours layout.
        let showsHours = seconds > 59 * 60
        let isMainIsland = !isMinimal && !isLimitedInWidth
        let width: CGFloat = if isMinimal {
            showsHours ? 48 : 40
        } else if isLimitedInWidth {
            28
        } else if showsHours {
            // The clamped stale timer can require more room for its localized units.
            isStale ? 64 : 59
        } else {
            47
        }

        Group {
            if seconds <= nowWithin {
                Text("Now")
            } else {
                countdownText(showsHours: showsHours)
                    .textVariant(.sizeDependent)
                    .font(countdownFont(showsHours: showsHours))
                    .environment(\.locale, LiveActivityClockPolicy.compactCountdownLocale(locale))
            }
        }
        .font(.system(size: isLimitedInWidth ? 11 : (isMinimal ? 13 : 17), weight: .bold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(primaryColor)
        .lineLimit(1)
        // A lower scale lets a short value like 1h 5m pick a long spelling
        // and squeeze it in. Keep fresh main-Island hours near full size.
        .minimumScaleFactor(isMainIsland && showsHours && !isStale ? 0.8 : 0.6)
        .frame(width: isMinimal ? nil : width, height: isMainIsland ? 24 : nil, alignment: alignment)
        .frame(maxWidth: isMinimal ? width : nil, alignment: alignment)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private func countdownText(showsHours: Bool) -> Text {
        if !isLimitedInWidth && showsHours && !isStale {
            // A timer can shorten a two-field value to "1:30". Offset retains the
            // units. Use it only for fresh data, then fall back to a clamped timer.
            return Text(.currentDate, format: .offset(
                to: target.addingTimeInterval(59),
                allowedFields: [.hour, .minute],
                maxFieldCount: 2,
                sign: .never
            ))
        }

        return Text(.currentDate, format: LiveActivityClockPolicy.minutesCountdown(
            until: target,
            now: now,
            maxFieldCount: showsHours && !isLimitedInWidth ? 2 : 1,
            showsHours: showsHours
        ))
    }

    private var accessibilityText: String {
        if isDeparture {
            return isStale
                ? String(localized: "Scheduled to depart at \(target.formatted(date: .omitted, time: .shortened)), live update unavailable", comment: "Accessibility label for the departure time when the live update is unavailable")
                : String(localized: "Departs at \(target.formatted(date: .omitted, time: .shortened))", comment: "Accessibility label for the departure time")
        }
        let label = LiveActivityCompactTrailing.remainingLabel(until: target, now: now)
        return isStale
            ? String(localized: "Time remaining to \(destinationName): \(label), based on last live update", comment: "Accessibility label for the countdown, with a note that it is based on the last live update. Do not translate the station name.")
            : String(localized: "Time remaining to \(destinationName): \(label)", comment: "Accessibility label for the countdown to the destination. Do not translate the station name.")
    }
}

/// Compact Island trailing: keep the boarding platform/gate before departure when known,
/// otherwise show the compact countdown.
private struct LiveActivityCompactTrailing: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    var isStale = false
    var isLimitedInWidth = false

    var body: some View {
        let scheduleAnchor = attributes.journeyLegs?.first?.departure ?? state.departureDate
        TimelineView(LiveActivityMinuteSchedule(anchor: scheduleAnchor)) { timeline in
            let now = timeline.date
            if let legs = attributes.journeyLegs, !legs.isEmpty {
                let arrival = legs.last?.arrival ?? state.arrivalDate
                if now < state.departureDate,
                   !liveActivityHasLeftOrigin(state: state, fromCode: attributes.fromCode, toCode: attributes.toCode, now: now) {
                    if boardsBus, let label = liveActivityBusBoardingLabel(state.fromPlatformText, narrow: isLimitedInWidth) {
                        LiveActivityBusBoardingPill(label: label, isLimitedInWidth: isLimitedInWidth)
                    } else if !boardsBus, liveActivityHasKnownPlatform(state.fromPlatformText) {
                        LiveActivityPlatformPill(platformText: state.fromPlatformText, role: .departure,
                                                 isBus: false, isLimitedInWidth: isLimitedInWidth)
                    } else {
                        LiveActivityCompactCountdownLabel(
                            target: legs.first?.departure ?? state.departureDate,
                            now: now,
                            nowWithin: OriginBoardingState.departsNowSeconds,
                            isStale: isStale,
                            isLimitedInWidth: isLimitedInWidth,
                            alignment: .trailing,
                            destinationName: attributes.toName,
                            isDeparture: true
                        )
                    }
                } else if let guidance = TripLiveActivityJourneyProgress.guidance(legs: legs, now: now),
                          guidance.phase == .transfer,
                          let nextDep = legs[guidance.legIndex].departure,
                          now < nextDep {
                    LiveActivityCompactCountdownLabel(
                        target: nextDep,
                        now: now,
                        nowWithin: OriginBoardingState.departsNowSeconds,
                        isStale: isStale,
                        isLimitedInWidth: isLimitedInWidth,
                        alignment: .trailing,
                        destinationName: legs[guidance.legIndex].alightingName,
                        isDeparture: true
                    )
                } else if now < arrival {
                    LiveActivityCompactCountdownLabel(
                        target: arrival,
                        now: now,
                        nowWithin: 60,
                        isStale: isStale,
                        isLimitedInWidth: isLimitedInWidth,
                        alignment: .trailing,
                        destinationName: attributes.toName,
                        isDeparture: false
                    )
                } else {
                    LiveActivityCompactProgressRing(attributes: attributes, state: state, now: now, isStale: isStale)
                }
            } else if liveActivityHasLeftOrigin(state: state, fromCode: attributes.fromCode,
                                         toCode: attributes.toCode, now: now) {
                LiveActivityCompactCountdownLabel(
                    target: state.arrivalDate,
                    now: now,
                    nowWithin: 60,
                    isStale: isStale,
                    isLimitedInWidth: isLimitedInWidth,
                    alignment: .trailing,
                    destinationName: attributes.toName,
                    isDeparture: false
                )
            } else {
                let display = liveActivityDisplayedPlatform(state: state,
                                                          fromCode: attributes.fromCode,
                                                          toCode: attributes.toCode,
                                                          now: now)
                if boardsBus, let label = liveActivityBusBoardingLabel(display.text, narrow: isLimitedInWidth) {
                    LiveActivityBusBoardingPill(label: label, isLimitedInWidth: isLimitedInWidth)
                } else if boardsBus {
                    // The leading side already counts down for these.
                    LiveActivityBusRouteBadge(route: state.lineCode ?? attributes.lineCode ?? "GO",
                                              tint: Color(hex: "00853F"), size: 22)
                } else {
                    LiveActivityPlatformPill(platformText: display.text, role: display.role,
                                             isBus: attributes.isBus, isLimitedInWidth: isLimitedInWidth)
                }
            }
        }
    }

    /// The first vehicle is a bus, so there is a gate (if any) rather than a platform.
    private var boardsBus: Bool {
        attributes.journeyLegs?.first.map { $0.mode == "bus" } ?? attributes.isBus
    }

    static func remainingLabel(until arrival: Date, now: Date, narrow: Bool = false) -> String {
        let seconds = arrival.timeIntervalSince(now)
        guard seconds > 0 else { return String(localized: "Now", comment: "Live Activity countdown value when the event is happening now") }
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 60 { return narrow ? "\(minutes)m" : "\(minutes)min" }
        let hours = minutes / 60
        let remainder = minutes % 60
        if remainder == 0 { return "\(hours)h" }
        return narrow ? "\(hours)h\(remainder)m" : "\(hours)h \(remainder)m"
    }
}

private struct LiveActivityCompactLeading: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    var isStale = false
    var isLimitedInWidth = false

    var body: some View {
        TimelineView(LiveActivityMinuteSchedule(anchor: state.expectedDepartureDate)) { timeline in
            let now = timeline.date
            let progress = liveActivityCompactJourneyProgress(
                attributes: attributes,
                state: state,
                now: now
            )
            let a11y = liveActivityCompactLeadingAccessibility(
                attributes: attributes,
                state: state,
                now: now,
                progress: progress
            )
            if attributes.journeyLegs == nil,
               now < state.expectedDepartureDate,
               !liveActivityHasLeftOrigin(
                   state: state,
                   fromCode: attributes.fromCode,
                   toCode: attributes.toCode,
                   now: now
               ) {
                LiveActivityCompactCountdownLabel(
                    target: state.expectedDepartureDate,
                    now: now,
                    nowWithin: OriginBoardingState.departsNowSeconds,
                    isStale: isStale,
                    isLimitedInWidth: isLimitedInWidth,
                    alignment: isLimitedInWidth ? .center : .leading,
                    isDeparture: true
                )
            } else if let legs = attributes.journeyLegs,
               let guidance = TripLiveActivityJourneyProgress.guidance(legs: legs, now: now) {
                let leg = legs[guidance.legIndex]
                if leg.mode == "bus" {
                    LiveActivityBusRouteBadge(route: leg.route, tint: Color(hex: leg.colorHex), size: 22)
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "tram.fill")
                        Text(leg.route)
                    }
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(hex: leg.colorHex))
                    .accessibilityLabel("\(leg.mode) \(leg.route), scheduled journey")
                }
            } else {
                LiveActivityCompactProgressRing(attributes: attributes, state: state, now: now,
                                                isStale: isStale, progress: progress, accessibility: a11y)
                    // Leading region clips aggressively; give the ring a hair of air on the inside edge.
                    .padding(.trailing, 2)
            }
        }
    }
}

/// Whole-journey arc around the vehicle glyph, shared by both compact sides.
private struct LiveActivityCompactProgressRing: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    let now: Date
    var isStale = false
    var progress: CGFloat? = nil
    var accessibility: String? = nil

    /// Stroke sits on an inset path so half the line width isn't clipped by the Island.
    private let ringOuterSize: CGFloat = 20
    private let ringLine: CGFloat = 2
    private var ringInnerSize: CGFloat { ringOuterSize - ringLine }

    var body: some View {
        let value = progress ?? liveActivityCompactJourneyProgress(attributes: attributes, state: state, now: now)
        let a11y = accessibility ?? liveActivityCompactLeadingAccessibility(
            attributes: attributes, state: state, now: now, progress: value)
        ZStack {
            Circle()
                .stroke(LiveActivityTheme.paper.opacity(0.22), lineWidth: ringLine)
                .frame(width: ringInnerSize, height: ringInnerSize)
            Circle()
                .trim(from: 0, to: value)
                .stroke(
                    LiveActivityTheme.lime,
                    style: StrokeStyle(lineWidth: ringLine, lineCap: .round)
                )
                .frame(width: ringInnerSize, height: ringInnerSize)
                .rotationEffect(.degrees(-90))
            Image(systemName: attributes.vehicleSymbol)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(LiveActivityTheme.paper)
        }
        .frame(width: ringOuterSize, height: ringOuterSize)
        .opacity(isStale ? 0.55 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isStale ? "\(a11y), live update unavailable" : a11y)
    }
}

/// Full boarding label for the Lock Screen bottom-right slot ("Zone D · Gate 13", "Zone D", "Gate 4", "Platform 5"), or nil when unknown.
func liveActivityBoardingPlatformDisplayLabel(_ raw: String?, isBus: Bool) -> String? {
    guard let raw else { return nil }
    let trimmed = PlatformCertainty.stripMarkers(raw).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if trimmed == "-" || trimmed == "--" || trimmed == "–" || trimmed == "—"
        || trimmed.caseInsensitiveCompare("Platform --") == .orderedSame
        || trimmed.caseInsensitiveCompare("Platform —") == .orderedSame
        || trimmed.caseInsensitiveCompare("Gate --") == .orderedSame
        || trimmed.caseInsensitiveCompare("Gate —") == .orderedSame
        || trimmed.caseInsensitiveCompare("Zone --") == .orderedSame
        || trimmed.caseInsensitiveCompare("No platform info") == .orderedSame
        || trimmed.caseInsensitiveCompare("Locked") == .orderedSame {
        return nil
    }

    if isBus {
        var zone: String?
        var gate: String?
        var bay: String?
        for part in trimmed.split(whereSeparator: { $0 == "·" || $0 == "|" || $0 == "," }) {
            let piece = part.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = piece.lowercased()
            if lower.hasPrefix("zone ") {
                let value = String(piece.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty, value != "-", value != "--", value != "–" { zone = value }
            } else if lower.hasPrefix("gate ") {
                let value = String(piece.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty, value != "-", value != "--", value != "–" { gate = value }
            } else if lower.hasPrefix("bay ") {
                let value = String(piece.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty, value != "-", value != "--", value != "–" { bay = value }
            } else if !piece.isEmpty, piece.allSatisfy(\.isNumber) {
                gate = piece
            }
        }
        var parts: [String] = []
        if let zone {
            parts.append(String(localized: "Zone \(zone)", comment: "Union bus boarding zone, e.g. Zone A. The letter is posted on the terminal board."))
        }
        if let gate {
            parts.append(String(localized: "Gate \(gate)", comment: "Accessibility label for a bus gate in the Dynamic Island. Do not translate the gate number."))
        } else if let bay {
            parts.append("Bay \(bay)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    guard liveActivityHasKnownPlatform(trimmed) else { return nil }
    let compact = liveActivityCompactPlatformLabel(trimmed)
    let number = compact.components(separatedBy: " | ")
        .map { $0.hasPrefix("P") ? String($0.dropFirst()) : $0 }
        .joined(separator: " | ")
    return String(localized: "Platform \(number)", comment: "Accessibility label for a platform. Do not translate the platform value.")
}

/// "G13" when GO posts a gate, "Zone D" (narrow "ZD") when it only posts a zone, else nil.
/// Accepts the app's "Zone D · Gate 13", "Gate 13", "Zone D", or a bare gate number.
func liveActivityBusBoardingLabel(_ raw: String?, narrow: Bool = false) -> String? {
    guard let raw else { return nil }
    var zone: String?
    var gate: String?
    for part in raw.split(whereSeparator: { $0 == "·" || $0 == "|" || $0 == "," }) {
        let piece = part.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = piece.lowercased()
        if lower.hasPrefix("zone ") {
            zone = String(piece.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        } else if lower.hasPrefix("gate ") {
            gate = String(piece.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        } else if lower.hasPrefix("bay ") {
            gate = String(piece.dropFirst(4)).trimmingCharacters(in: .whitespaces)
        } else if !piece.isEmpty, piece.allSatisfy(\.isNumber) {
            gate = piece
        }
    }
    if let gate, !gate.isEmpty, gate != "-", gate != "–", gate != "--" { return "G\(gate)" }
    if let zone, !zone.isEmpty, zone != "-", zone != "–", zone != "--" { return narrow ? "Z\(zone)" : "Zone \(zone)" }
    return nil
}

/// Yellow boarding pill for a bus gate or zone, the same look as a train platform.
private struct LiveActivityBusBoardingPill: View {
    let label: String
    var isLimitedInWidth = false

    var body: some View {
        Group {
            if isLimitedInWidth {
                Text(label)
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 24, height: 22)
                    .frame(width: 28, height: 28)
                    .background(LiveActivityTheme.platformBadge, in: Circle())
            } else {
                HStack(spacing: 3) {
                    Image(systemName: "figure.walk")
                        .font(.system(size: 9, weight: .bold))
                    Text(label)
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(LiveActivityTheme.platformBadge, in: Capsule())
            }
        }
        .foregroundStyle(Color.black)
        .accessibilityLabel(label.hasPrefix("G")
            ? String(localized: "Gate \(String(label.dropFirst()))", comment: "Accessibility label for a bus gate in the Dynamic Island. Do not translate the gate number.")
            : label)
    }
}

/// The detached Island shows time remaining, including minutes for trips over an hour away.
private struct LiveActivityMinimalTimeLeft: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    var isStale = false

    var body: some View {
        TimelineView(LiveActivityMinuteSchedule(anchor: state.expectedDepartureDate)) { timeline in
            let now = timeline.date
            let departed = now >= state.expectedDepartureDate || liveActivityHasLeftOrigin(
                state: state,
                fromCode: attributes.fromCode,
                toCode: attributes.toCode,
                now: now
            )
            let target = departed ? state.arrivalDate : state.expectedDepartureDate
            if target.timeIntervalSince(now) >= -60 {
                LiveActivityCompactCountdownLabel(
                    target: target,
                    now: now,
                    nowWithin: departed ? 60 : OriginBoardingState.departsNowSeconds,
                    isStale: isStale,
                    alignment: .center,
                    destinationName: attributes.toName,
                    isDeparture: !departed,
                    isMinimal: true,
                    tint: state.resolvedStatusKey == .early
                        ? LiveActivityTheme.lime
                        : LiveActivityTheme.paper
                )
            } else {
                Image(systemName: attributes.vehicleSymbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(LiveActivityTheme.paper)
            }
        }
    }
}

/// 0…1 journey fill for the compact ring — time-based with stop spine when live.
private func liveActivityCompactJourneyProgress(
    attributes: TripReminderActivityAttributes,
    state: TripReminderActivityAttributes.ContentState,
    now: Date
) -> CGFloat {
    let departure = state.departureDate
    let arrival = state.arrivalDate
    if now >= arrival { return 1 }
    let lastPassed = state.effectiveLastPassedIndex(
        fromCode: attributes.fromCode,
        toCode: attributes.toCode,
        now: now
    )
    let codes = liveActivitySpineStopCodes(
        state: state,
        fromCode: attributes.fromCode,
        toCode: attributes.toCode
    )
    if now < departure, lastPassed < 0 { return 0 }
    let total = max(arrival.timeIntervalSince(departure), 60)
    let timeRatio = max(0, min(1, now.timeIntervalSince(departure) / total))
    if codes.count >= 2, lastPassed >= 0 {
        let stopRatio = Double(lastPassed + 1) / Double(codes.count)
        return CGFloat(max(timeRatio, stopRatio * 0.9))
    }
    return CGFloat(timeRatio)
}

private func liveActivityCompactLeadingAccessibility(
    attributes: TripReminderActivityAttributes,
    state: TripReminderActivityAttributes.ContentState,
    now: Date,
    progress: CGFloat
) -> String {
    let pct = Int((progress * 100).rounded())
    let dest = compactStationName(attributes.toName)
    if progress >= 0.98 {
        return String(localized: "Arrived at \(dest)", comment: "Accessibility label when the trip has arrived. Do not translate the station name.")
    }
    let remaining = liveActivityFormatCountdown(until: state.arrivalDate, now: now)
    return String(localized: "Trip \(pct) percent complete, \(remaining) until \(dest)", comment: "Accessibility label describing trip progress and time remaining to the destination. Do not translate the station name.")
}

// MARK: - Platform pill (compact trailing + expanded bottom)

enum LiveActivityPlatformRole {
    /// Origin board platform — yellow walk pill.
    case departure
    /// Destination arrival platform — white fill, black text.
    case arrival
}

/// Which platform the Island/LA should show: origin until leave, then the station ahead;
/// switches to destination platform when arriving or heading equals destination.
private func liveActivityDisplayedPlatform(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    now: Date = Date()
) -> (text: String?, role: LiveActivityPlatformRole) {
    let hasLeft = liveActivityHasLeftOrigin(state: state, fromCode: fromCode, toCode: toCode, now: now)
    let phase = liveActivityJourneyPhase(
        state: state,
        fromCode: fromCode,
        toCode: toCode,
        fromName: "",
        toName: "",
        now: now
    )

    let preferDestination: Bool = {
        switch phase {
        case .arriving, .arrived:
            return true
        default:
            let heading = state.headingStopCode(fromCode: fromCode, toCode: toCode, now: now)
            return LiveActivityStopProgress.passengerCodesMatch(heading, toCode)
        }
    }()

    if preferDestination,
       let dest = state.destinationPlatformText(fromCode: fromCode, toCode: toCode),
       liveActivityHasKnownPlatform(dest) {
        return (dest, .arrival)
    }

    let text = state.headingPlatformText(fromCode: fromCode, toCode: toCode, now: now)
    if hasLeft {
        return (text, .arrival)
    }
    return (liveActivityMarkedOriginPlatform(text, state: state), .departure)
}

/// Origin platform with its certainty marker. The server's timetable platforms carry no marker,
/// so an explicit "not confirmed" makes them scheduled.
private func liveActivityMarkedOriginPlatform(
    _ text: String?,
    state: TripReminderActivityAttributes.ContentState
) -> String? {
    guard let text, liveActivityHasKnownPlatform(text) else { return text }
    if state.fromPlatformConfirmed == true { return PlatformCertainty.stripMarkers(text) }
    return state.fromPlatformConfirmed == false ? PlatformCertainty.mark(text, as: .scheduled) : text
}

private func liveActivityUnconfirmedPlatformLabel(_ label: String, certainty: PlatformCertainty) -> String {
    let platform = String(localized: "Platform \(label)", comment: "Accessibility label for a platform. Do not translate the platform value.")
    return certainty == .likely
        ? String(localized: "\(platform), likely, not confirmed", comment: "VoiceOver label for a platform the app guesses from past days. The value is e.g. 'Platform 5'.")
        : String(localized: "\(platform), scheduled, not confirmed", comment: "VoiceOver label for a platform from GO's timetable. The value is e.g. 'Platform 5'.")
}

private func liveActivityHeadingChip(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String
) -> LiveActivityStripPlatformStyle {
    var text = state.headingPlatformText(fromCode: fromCode, toCode: toCode)
    if LiveActivityStopProgress.passengerCodesMatch(state.headingStopCode(fromCode: fromCode, toCode: toCode), fromCode) {
        text = liveActivityMarkedOriginPlatform(text, state: state)
    }
    return .chip(liveActivityHasKnownPlatform(text) ? text : nil)
}

/// Destination arrival platform for the bottom strip — keep P# after trip ends.
private func liveActivityDestinationPlatformChip(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String
) -> LiveActivityStripPlatformStyle {
    if let dest = state.destinationPlatformText(fromCode: fromCode, toCode: toCode),
       liveActivityHasKnownPlatform(dest) {
        return .chip(dest)
    }
    if let to = state.toPlatformText, liveActivityHasKnownPlatform(to) {
        return .chip(to)
    }
    return .chip(nil)
}

/// True once the train has physically left the FROM stop.
/// Glance `At=UN` after the clock (trip 1017) is still at origin — don't call that Departed.
private func liveActivityHasLeftOrigin(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String = "",
    toCode: String = "",
    now: Date = Date()
) -> Bool {
    let origin = fromCode.isEmpty ? (state.stopCodes.first ?? "") : fromCode
    let dest = toCode.isEmpty ? (state.stopCodes.last ?? "") : toCode
    guard !origin.isEmpty else {
        return DepartureStatus(fromString: state.statusLabel) == .departed
    }
    return state.hasPassedBoardingOrigin(fromCode: origin, toCode: dest, now: now)
}

// MARK: - Journey phase + bottom status banner

/// Treat the trip as complete for UI when glance confirms, status says arrived, or the clock has passed grace.
private func liveActivityEffectivelyArrived(
    state: TripReminderActivityAttributes.ContentState,
    toCode: String,
    now: Date,
    isStale: Bool
) -> Bool {
    if liveActivityIsStoppedAtDestination(state: state, toCode: toCode) {
        return true
    }
    if state.statusLabel.localizedCaseInsensitiveContains("arrived") {
        return true
    }
    if state.arrivalDate > state.departureDate && now >= state.arrivalDate {
        return true
    }
    return false
}

/// A stopped live position at the passenger's destination is an authoritative
/// early arrival, even when the scheduled ETA has not elapsed yet.
private func liveActivityIsStoppedAtDestination(
    state: TripReminderActivityAttributes.ContentState,
    toCode: String
) -> Bool {
    LiveActivityStopProgress.passengerCodesMatch(state.atStationCode, toCode)
        && state.isInMotion != true
}

/// Shared trip phase for the card center headline and the bottom status strip.
private enum LiveActivityJourneyPhase: Equatable {
    case trainApproachingOrigin(distanceLabel: String?, fallbackLabel: String?)
    case boardingAtOrigin(station: String, departureDate: Date)
    /// Boarding ended — train has left the rider’s origin (never “Arrived at” that stop).
    case justDepartedOrigin(station: String)
    case preDeparture(Date)
    case trackingUnavailable(scheduledArrival: Date)
    case atStation(String)
    case nextStop(String)
    case arriving(String)
    case arrived
    case enRouteFallback
}

/// Stop codes for the progress spine — prefer live glance list, else from→to endpoints.
private func liveActivitySpineStopCodes(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String
) -> [String] {
    if state.stopCodes.count >= 2 { return state.stopCodes }
    let endpoints = [fromCode, toCode].filter { !$0.isEmpty }
    return endpoints.count >= 2 ? endpoints : state.stopCodes
}

/// True when the rider's from→to slice has no intermediate passenger stops (e.g. Bramalea → Brampton).
private func liveActivityPassengerCorridorIsNonstop(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String
) -> Bool {
    let codes = liveActivitySpineStopCodes(state: state, fromCode: fromCode, toCode: toCode)
    guard codes.count >= 2 else { return true }
    guard let fromIdx = codes.firstIndex(where: {
        LiveActivityStopProgress.passengerCodesMatch($0, fromCode)
    }),
          let toIdx = codes.firstIndex(where: {
              LiveActivityStopProgress.passengerCodesMatch($0, toCode)
          }) else {
        return codes.count == 2
    }
    return abs(toIdx - fromIdx) <= 1
}

/// Readable label for the next stop after `lastPassedIndex` (or origin once departed).
private func liveActivityNextStopDisplayLabel(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    now: Date = Date(),
    stopNames: [String: String] = [:]
) -> String? {
    guard let code = state.nextPassengerStopCode(fromCode: fromCode, toCode: toCode, now: now) else {
        return nil
    }
    return liveActivityStopDisplayLabel(code: code, name: stopNames[code])
}

/// Stop names the trip carries, by code. The widget only knows rail stations, so a
/// bus stop such as 00341 would otherwise show as its number.
private func liveActivityStopNames(_ attributes: TripReminderActivityAttributes) -> [String: String] {
    var names: [String: String] = [:]
    for leg in attributes.journeyLegs ?? [] {
        for (code, name) in zip(leg.stopCodes, leg.stopNames) where !name.isEmpty {
            names[code] = name
        }
    }
    if !attributes.fromName.isEmpty { names[attributes.fromCode] = attributes.fromName }
    if !attributes.toName.isEmpty { names[attributes.toCode] = attributes.toName }
    return names
}

/// "UN → AL" for stations; bus stop numbers mean nothing to riders, so buses get "→ Milton".
private func liveActivityRouteCodesLabel(_ attributes: TripReminderActivityAttributes) -> String {
    let codes = [attributes.fromCode, attributes.toCode]
    if codes.allSatisfy({ !$0.isEmpty && !$0.allSatisfy(\.isNumber) }) {
        return "\(attributes.fromCode.uppercased()) → \(attributes.toCode.uppercased())"
    }
    let destination = compactStationName(attributes.toName)
    return destination.isEmpty ? "" : "→ \(liveActivityReadableStationName(destination))"
}

/// Countdown target for “ARRIVES IN” — next stop ETA when en route, destination when that is next.
private func liveActivityNextStopArrivalDate(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    now: Date = Date()
) -> Date {
    guard let nextCode = state.nextPassengerStopCode(fromCode: fromCode, toCode: toCode, now: now) else {
        return state.arrivalDate
    }
    return state.estimatedArrivalDate(forStopCode: nextCode, fromCode: fromCode, toCode: toCode)
}

/// Stops still ahead including destination (nil when the spine isn't known).
private func liveActivityStopsRemaining(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    now: Date = Date()
) -> Int? {
    guard liveActivityHasLeftOrigin(
        state: state,
        fromCode: fromCode,
        toCode: toCode,
        now: now
    ) else { return nil }

    let codes = liveActivitySpineStopCodes(state: state, fromCode: fromCode, toCode: toCode)
    guard codes.count >= 2 else { return nil }
    let passed = state.effectiveLastPassedIndex(fromCode: fromCode, toCode: toCode, now: now)
    let remaining = PassengerStopCount.remaining(orderedStopCount: codes.count, lastPassedIndex: passed)
    return remaining > 0 ? remaining : nil
}

/// What the tracking UI should emphasize given departure vs live glance progress.
private func liveActivityJourneyPhase(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    fromName: String,
    toName: String,
    now: Date
) -> LiveActivityJourneyPhase {
    // Trip complete — never keep advertising a mid-route next stop.
    if liveActivityIsStoppedAtDestination(state: state, toCode: toCode)
        || state.statusLabel.localizedCaseInsensitiveContains("arrived")
        || now >= state.arrivalDate {
        return .arrived
    }

    let statusLower = state.statusLabel.lowercased()
    let isCancelled = statusLower.contains("cancel")
        || DepartureStatus(fromString: state.statusLabel) == .cancelled
    let isUnavailable = statusLower.contains("unavailable")
        || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable

    let hasLeft = liveActivityHasLeftOrigin(state: state, fromCode: fromCode, toCode: toCode, now: now)
    let originLabel = liveActivityStopDisplayLabel(code: fromCode, name: fromName)
        ?? compactStationName(fromName)
    let originName = originLabel.isEmpty ? fromCode.uppercased() : originLabel

    if isUnavailable || (!isCancelled && now >= state.expectedDepartureDate && !hasLeft && state.isInMotion == nil && state.atStationCode == nil) {
        return .trackingUnavailable(scheduledArrival: state.arrivalDate)
    }

    if OriginBoardingState.isBoardingAtOrigin(
        fromCode: fromCode,
        atStationCode: state.atStationCode,
        isInMotion: state.isInMotion,
        hasLeftOrigin: hasLeft,
        statusLabel: state.statusLabel
    ) {
        return .boardingAtOrigin(station: originName, departureDate: state.departureDate)
    }

    // Glance At=origin — never treat as upstream approach (GPS can lag km away).
    if !hasLeft,
       LiveActivityStopProgress.passengerCodesMatch(state.atStationCode, fromCode) {
        // A late train dwelling past its departure is still boarding; GO flags it "in motion"
        // while doors are open, and the bare countdown would read "Likely departed" (5325).
        if now >= state.departureDate {
            return .boardingAtOrigin(station: originName, departureDate: state.departureDate)
        }
        return .preDeparture(state.departureDate)
    }

    if !hasLeft {
        let distanceLabel = state.trainDistanceToOriginLabel()
        let fallbackLabel = state.trainApproachingOriginFallbackLabel(
            fromCode: fromCode,
            toCode: toCode
        )
        if distanceLabel != nil || fallbackLabel != nil {
            return .trainApproachingOrigin(
                distanceLabel: distanceLabel,
                fallbackLabel: fallbackLabel
            )
        }
    }

    // Leave reminders — schedule countdown until the train has left origin.
    if !hasLeft {
        return .preDeparture(state.departureDate)
    }

    // One stop out from destination — surface Arriving instead of Next Stop.
    if liveActivityIsApproachingDestination(
        state: state,
        toCode: toCode,
        fromCode: fromCode,
        now: now
    ) {
        let label = liveActivityStopDisplayLabel(code: toCode, name: toName)
            ?? compactStationName(toName)
        return .arriving(label.isEmpty ? toCode.uppercased() : label)
    }

    // Glance often keeps At=origin + stopped for a few minutes after Departed.
    // Riders boarded there — never show “Arrived at {origin}”. Prefer Next stop once rolling.
    if LiveActivityStopProgress.passengerCodesMatch(state.atStationCode, fromCode) {
        if state.isInMotion == true,
           let nextLabel = liveActivityNextStopDisplayLabel(
            state: state,
            fromCode: fromCode,
            toCode: toCode,
            now: now
           ),
           !LiveActivityStopProgress.passengerCodesMatch(
            state.nextPassengerStopCode(fromCode: fromCode, toCode: toCode, now: now),
            fromCode
           ) {
            return .nextStop(nextLabel)
        }
        return .justDepartedOrigin(station: originName)
    }

    // Stopped at a mid-route station — surface where you are (not the boarding origin).
    if state.isInMotion == false,
       let atLabel = liveActivityStopDisplayLabel(
        code: state.atStationCode,
        name: state.atStationName
       ) {
        return .atStation(atLabel)
    }

    if let nextLabel = liveActivityNextStopDisplayLabel(
        state: state,
        fromCode: fromCode,
        toCode: toCode,
        now: now
    ) {
        return .nextStop(nextLabel)
    }

    return .enRouteFallback
}

/// Copy + colors for the full-bleed bottom status strip (no ContentState model changes).
private struct LiveActivityBannerContent {
    let barColor: Color
    /// Prefix / full primary line. When `emphasizedStation` is set, this is the prefix only (e.g. "Next stop ").
    let primary: String
    /// Station name rendered bold after `primary` (next stop / at / arriving).
    let emphasizedStation: String?
    let secondary: String?
    /// True when the bar uses delay orange — chip becomes black + white type.
    let usesDelayedBarColor: Bool
    let leadingIcon: LiveActivityStripLeadingIcon
    let platformStyle: LiveActivityStripPlatformStyle
    /// Arrived: center station name with “Arrived” underneath.
    let centersArrivedLayout: Bool
    var countdownTargetDate: Date? = nil
    /// Dark (ink) bar that isn't the delayed state: draw copy in white so it stays visible.
    var lightTextOnDarkBar = false
}

private enum LiveActivityStripLeadingIcon {
    case none
    case arrivedCheckmark
    case cancelledWarning
}

private enum LiveActivityStripPlatformStyle {
    /// Walk + P# rounded square (or unknown platform chip).
    case chip(String?)
    /// Plain `--` in strip ink — no fill, no walk icon (cancelled only).
    case plainDashes
}

/// Subtext on bottom status strip pre-departure (e.g. "Inbound train is 8.5 km away", "Inbound train at Malton", "Inbound train on schedule").
private func liveActivityInboundTrainStatusSubtext(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    fromName: String,
    distanceLabel: String? = nil,
    fallbackLabel: String? = nil,
    isDelayed: Bool
) -> String? {
    if DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable
        || state.statusLabel.localizedCaseInsensitiveContains("unavailable") {
        return state.statusDetail == "Scheduled times"
            ? String(localized: "Scheduled times", comment: "Live Activity subtext when only scheduled (non-live) times are available")
            : String(localized: "Live tracking unavailable", comment: "Live Activity subtext when real-time tracking is unavailable")
    }

    let boardingStation = compactStationName(fromName)
    let dist = distanceLabel ?? state.trainDistanceToOriginLabel()
    let fallback = fallbackLabel ?? state.trainApproachingOriginFallbackLabel(fromCode: fromCode, toCode: toCode)

    if let dist {
        let base = String(localized: "Inbound train is \(dist) away", comment: "Live Activity subtext showing the inbound train's distance, e.g. 'Inbound train is 8.5 km away'")
        return isDelayed ? String(localized: "\(base) · Delayed", comment: "Live Activity subtext with a delayed suffix appended") : base
    }

    if let fallback {
        let approach = liveActivityApproachFallbackDisplay(fallback, boardingStation: boardingStation)
        let base = String(localized: "Inbound train \(approach)", comment: "Live Activity subtext describing the inbound train's approach, e.g. 'Inbound train at Malton'. Do not translate the station name.")
        return isDelayed ? String(localized: "\(base) · Delayed", comment: "Live Activity subtext with a delayed suffix appended") : base
    }

    if let at = state.atStationName, !at.isEmpty,
       !LiveActivityStopProgress.passengerCodesMatch(state.atStationCode, fromCode) {
        let base = String(localized: "Inbound train at \(at)", comment: "Live Activity subtext showing where the inbound train currently is. Do not translate the station name.")
        return isDelayed ? String(localized: "\(base) · Delayed", comment: "Live Activity subtext with a delayed suffix appended") : base
    }

    if let prev = state.prevStopCode, !prev.isEmpty,
       !LiveActivityStopProgress.passengerCodesMatch(prev, fromCode),
       let prevName = liveActivityResolvedStationName(code: prev) {
        // Only name the origin when the code maps to a real passenger station.
        // Internal track/segment codes (e.g. "WICE") must never surface as copy.
        let base = String(localized: "Inbound train en route from \(prevName)", comment: "Live Activity subtext showing where the inbound train departed from. Do not translate the station name.")
        return isDelayed ? String(localized: "\(base) · Delayed", comment: "Live Activity subtext with a delayed suffix appended") : base
    }

    if isDelayed {
        let detail = state.statusDetail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !detail.isEmpty {
            return String(localized: "Inbound train delayed \(detail)", comment: "Live Activity subtext showing the inbound train is delayed with a detail value")
        }
        return String(localized: "Inbound train delayed", comment: "Live Activity subtext when the inbound train is delayed")
    }

    if Date() >= state.expectedDepartureDate {
        return String(localized: "Live tracking unavailable", comment: "Live Activity subtext when real-time tracking is unavailable")
    }

    return String(localized: "Inbound train on schedule", comment: "Live Activity subtext when the inbound train is on schedule")
}

private func liveActivityBannerContent(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    fromName: String,
    toName: String,
    now: Date,
    isStale: Bool = false
) -> LiveActivityBannerContent {
    let statusLower = state.statusLabel.lowercased()
    let isCancelled = statusLower.contains("cancel")
        || DepartureStatus(fromString: state.statusLabel) == .cancelled
    let isUnavailable = statusLower.contains("unavailable")
        || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable
    if isCancelled {
        return LiveActivityBannerContent(
            barColor: LiveActivityTheme.delayed,
            primary: String(localized: "Train has been cancelled", comment: "Live Activity banner primary text when the train is cancelled"),
            emphasizedStation: nil,
            secondary: nil,
            usesDelayedBarColor: false,
            leadingIcon: .cancelledWarning,
            platformStyle: .plainDashes,
            centersArrivedLayout: false
        )
    }

    let confirmedAtDestination = LiveActivityStopProgress.passengerCodesMatch(state.atStationCode, toCode)
        && state.isInMotion != true
    let effectivelyArrived = liveActivityEffectivelyArrived(
        state: state,
        toCode: toCode,
        now: now,
        isStale: isStale
    )
    if !isUnavailable && isStale && !confirmedAtDestination && !effectivelyArrived {
        // Failsafe: a stale live feed must never freeze the countdown. Keep ticking
        // against the known schedule (departure/arrival time) until a fresh live
        // update arrives — a static "Last estimate" timestamp doesn't move and is
        // useless to someone actively watching a countdown.
        let hasLeft = liveActivityHasLeftOrigin(state: state, fromCode: fromCode, toCode: toCode, now: now)
        let target = hasLeft ? state.arrivalDate : state.staleDepartureTarget(now: now)
        let seconds = target.timeIntervalSince(now)
        let primary: String
        let countdownTarget: Date?
        if seconds > (hasLeft ? 60 : OriginBoardingState.departsNowSeconds) {
            primary = hasLeft
                ? String(localized: "Arriving in ", comment: "Live Activity banner prefix before a countdown timer, e.g. 'Arriving in 5 min'. Keep the trailing space.")
                : String(localized: "Departure in ", comment: "Live Activity banner prefix before a countdown timer, e.g. 'Departure in 5 min'. Keep the trailing space.")
            countdownTarget = target
        } else {
            primary = hasLeft
                ? String(localized: "Arriving shortly", comment: "Live Activity banner primary text when arrival is imminent")
                : String(localized: "Departs now", comment: "Live Activity banner primary text when departure is imminent")
            countdownTarget = nil
        }
        // Same calm look as the scheduled-times state: a short signal drop shouldn't read as "tracking stopped".
        let secondary = state.observedAt.map { String(localized: "Estimated from last update at \(liveActivityClockTimeString($0))", comment: "Live Activity banner secondary text noting the last live update time") }
            ?? String(localized: "Estimated from GO's latest times", comment: "Live Activity banner secondary text when estimating from schedule. Keep 'GO' untranslated.")
        return LiveActivityBannerContent(
            barColor: LiveActivityTheme.ink,
            primary: primary,
            emphasizedStation: nil,
            secondary: secondary,
            usesDelayedBarColor: false,
            leadingIcon: .none,
            platformStyle: liveActivityHeadingChip(state: state, fromCode: fromCode, toCode: toCode),
            centersArrivedLayout: false,
            countdownTargetDate: countdownTarget,
            lightTextOnDarkBar: true
        )
    }

    let isDelayed = liveActivityIsDelayed(state, fromCode: fromCode, toCode: toCode, now: now)
    let stripBgColor = isDelayed ? LiveActivityTheme.ink : LiveActivityTheme.lime

    let phase = liveActivityJourneyPhase(
        state: state,
        fromCode: fromCode,
        toCode: toCode,
        fromName: fromName,
        toName: toName,
        now: now
    )

    switch phase {
    case .trackingUnavailable(let scheduledArrival):
        // No live data: count down against the timetable, before and after departure.
        let beforeDeparture = now < state.departureDate
        let target = beforeDeparture ? state.departureDate : scheduledArrival
        let hasTime = target.timeIntervalSince(now) > (beforeDeparture ? OriginBoardingState.departsNowSeconds : 60)
        let primary = beforeDeparture
            ? (hasTime ? String(localized: "Departure in ", comment: "Live Activity banner prefix before a countdown timer, e.g. 'Departure in 5 min'. Keep the trailing space.") : String(localized: "Departs now", comment: "Live Activity banner primary text when departure is imminent"))
            : (hasTime ? String(localized: "Scheduled arrival in ", comment: "Live Activity banner prefix before a countdown timer, e.g. 'Scheduled arrival in 5 min'. Keep the trailing space.") : String(localized: "Arriving shortly", comment: "Live Activity banner primary text when arrival is imminent"))
        return LiveActivityBannerContent(
            barColor: LiveActivityTheme.ink,
            primary: primary,
            emphasizedStation: nil,
            secondary: String(localized: "Scheduled times, no live data from GO", comment: "Live Activity banner secondary text when only scheduled times are known. Keep 'GO' untranslated."),
            usesDelayedBarColor: false,
            leadingIcon: .none,
            platformStyle: liveActivityHeadingChip(state: state, fromCode: fromCode, toCode: toCode),
            centersArrivedLayout: false,
            countdownTargetDate: hasTime ? target : nil,
            lightTextOnDarkBar: true
        )

    case .trainApproachingOrigin(let distanceLabel, let fallbackLabel):
        let seconds = state.departureDate.timeIntervalSince(now)
        let primary: String
        let countdownTarget: Date?
        if seconds <= 0 {
            // Still on its way to the rider's stop; the secondary line shows how far.
            primary = String(localized: "Running late", comment: "Live Activity banner primary text when the inbound train is behind schedule")
            countdownTarget = nil
        } else if seconds <= OriginBoardingState.departsNowSeconds {
            primary = String(localized: "Departs now", comment: "Live Activity banner primary text when departure is imminent")
            countdownTarget = nil
        } else {
            primary = String(localized: "Departure in ", comment: "Live Activity banner prefix before a countdown timer, e.g. 'Departure in 5 min'. Keep the trailing space.")
            countdownTarget = state.departureDate
        }
        let secondary = liveActivityInboundTrainStatusSubtext(
            state: state,
            fromCode: fromCode,
            toCode: toCode,
            fromName: fromName,
            distanceLabel: distanceLabel,
            fallbackLabel: fallbackLabel,
            isDelayed: isDelayed
        )
        return LiveActivityBannerContent(
            barColor: stripBgColor,
            primary: primary,
            emphasizedStation: nil,
            secondary: secondary,
            usesDelayedBarColor: isDelayed,
            leadingIcon: .none,
            platformStyle: liveActivityHeadingChip(state: state, fromCode: fromCode, toCode: toCode),
            centersArrivedLayout: false,
            countdownTargetDate: countdownTarget
        )

    case .boardingAtOrigin(let station, let departureDate):
        let secondary = OriginBoardingState.departsSecondaryPhrase(until: departureDate, now: now)
        return LiveActivityBannerContent(
            barColor: stripBgColor,
            primary: String(localized: "Boarding at ", comment: "Live Activity banner prefix before the boarding station name. Keep the trailing space."),
            emphasizedStation: station,
            secondary: secondary,
            usesDelayedBarColor: isDelayed,
            leadingIcon: .none,
            platformStyle: liveActivityHeadingChip(state: state, fromCode: fromCode, toCode: toCode),
            centersArrivedLayout: false
        )

    case .justDepartedOrigin(let station):
        return LiveActivityBannerContent(
            barColor: stripBgColor,
            primary: String(localized: "Train departed ", comment: "Live Activity banner prefix before the departed station name. Keep the trailing space."),
            emphasizedStation: station,
            secondary: liveActivityStripSecondary(
                state: state,
                fromCode: fromCode,
                toCode: toCode,
                now: now
            ),
            usesDelayedBarColor: isDelayed,
            leadingIcon: .none,
            platformStyle: liveActivityHeadingChip(state: state, fromCode: fromCode, toCode: toCode),
            centersArrivedLayout: false
        )

    case .preDeparture(let target):
        let seconds = target.timeIntervalSince(now)
        let primary: String
        let countdownTarget: Date?
        // Mirrors the 2-minute dwell grace: until then the train may still be at the platform.
        if seconds <= -OriginBoardingState.departsNowSeconds {
            // A train GO shows at the platform reads "Boarding" instead, so past the dwell grace
            // with no position the train has almost always gone and GO hasn't confirmed it.
            primary = String(localized: "Likely departed", comment: "Live Activity banner primary text when the train has probably departed but GO hasn't confirmed")
            countdownTarget = nil
        } else if seconds <= OriginBoardingState.departsNowSeconds {
            primary = String(localized: "Departs now", comment: "Live Activity banner primary text when departure is imminent")
            countdownTarget = nil
        } else {
            primary = String(localized: "Departure in ", comment: "Live Activity banner prefix before a countdown timer, e.g. 'Departure in 5 min'. Keep the trailing space.")
            countdownTarget = target
        }
        let secondary = liveActivityInboundTrainStatusSubtext(
            state: state,
            fromCode: fromCode,
            toCode: toCode,
            fromName: fromName,
            distanceLabel: nil,
            fallbackLabel: nil,
            isDelayed: isDelayed
        )
        return LiveActivityBannerContent(
            barColor: stripBgColor,
            primary: primary,
            emphasizedStation: nil,
            secondary: secondary,
            usesDelayedBarColor: isDelayed,
            leadingIcon: .none,
            platformStyle: liveActivityHeadingChip(state: state, fromCode: fromCode, toCode: toCode),
            centersArrivedLayout: false,
            countdownTargetDate: countdownTarget
        )

    case .atStation(let label):
        return LiveActivityBannerContent(
            barColor: stripBgColor,
            primary: String(localized: "Arrived at ", comment: "Live Activity banner prefix before the current station name. Keep the trailing space."),
            emphasizedStation: label,
            secondary: liveActivityStripSecondary(
                state: state,
                fromCode: fromCode,
                toCode: toCode,
                now: now
            ),
            usesDelayedBarColor: isDelayed,
            leadingIcon: .none,
            platformStyle: liveActivityHeadingChip(state: state, fromCode: fromCode, toCode: toCode),
            centersArrivedLayout: false
        )

    case .nextStop(let label):
        return LiveActivityBannerContent(
            barColor: stripBgColor,
            primary: String(localized: "Next stop ", comment: "Live Activity banner prefix before the next station name. Keep the trailing space."),
            emphasizedStation: label,
            secondary: liveActivityStripSecondary(
                state: state,
                fromCode: fromCode,
                toCode: toCode,
                now: now
            ),
            usesDelayedBarColor: isDelayed,
            leadingIcon: .none,
            platformStyle: liveActivityHeadingChip(state: state, fromCode: fromCode, toCode: toCode),
            centersArrivedLayout: false
        )

    case .arriving(let label):
        return LiveActivityBannerContent(
            barColor: stripBgColor,
            primary: String(localized: "Arriving at ", comment: "Live Activity banner prefix before the destination station name. Keep the trailing space."),
            emphasizedStation: label,
            secondary: nil,
            usesDelayedBarColor: isDelayed,
            leadingIcon: .none,
            platformStyle: liveActivityDestinationPlatformChip(
                state: state,
                fromCode: fromCode,
                toCode: toCode
            ),
            centersArrivedLayout: false
        )

    case .arrived:
        let dest = liveActivityStopDisplayLabel(code: toCode, name: toName)
            ?? compactStationName(toName)
        let station = dest.isEmpty ? toCode.uppercased() : dest
        return LiveActivityBannerContent(
            barColor: LiveActivityTheme.lime,
            primary: station.isEmpty ? String(localized: "Destination", comment: "Live Activity banner primary text fallback when the destination station name is unknown") : station,
            emphasizedStation: nil,
            secondary: String(localized: "Arrived", comment: "Live Activity banner secondary text when the trip has arrived"),
            usesDelayedBarColor: false,
            leadingIcon: .arrivedCheckmark,
            platformStyle: liveActivityDestinationPlatformChip(
                state: state,
                fromCode: fromCode,
                toCode: toCode
            ),
            centersArrivedLayout: true
        )

    case .enRouteFallback:
        let seconds = state.arrivalDate.timeIntervalSince(now)
        let primary: String
        let countdownTarget: Date?
        if seconds <= 0 {
            primary = String(localized: "Arrived", comment: "Live Activity banner primary text when the trip has arrived")
            countdownTarget = nil
        } else if seconds <= 120 {
            primary = String(localized: "Arriving shortly", comment: "Live Activity banner primary text when arrival is imminent")
            countdownTarget = nil
        } else {
            primary = String(localized: "Arrives in ", comment: "Live Activity banner prefix before a countdown timer, e.g. 'Arrives in 5 min'. Keep the trailing space.")
            countdownTarget = state.arrivalDate
        }
        return LiveActivityBannerContent(
            barColor: stripBgColor,
            primary: primary,
            emphasizedStation: nil,
            secondary: liveActivityStripSecondary(
                state: state,
                fromCode: fromCode,
                toCode: toCode,
                now: now
            ),
            usesDelayedBarColor: isDelayed,
            leadingIcon: .none,
            platformStyle: liveActivityHeadingChip(state: state, fromCode: fromCode, toCode: toCode),
            centersArrivedLayout: false,
            countdownTargetDate: countdownTarget
        )
    }
}

/// Optional “N stops left” under next-stop / en-route banner copy.
private func liveActivityStopsLeftSecondary(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String
) -> String? {
    guard let remaining = liveActivityStopsRemaining(
        state: state,
        fromCode: fromCode,
        toCode: toCode
    ) else { return nil }
    return String(localized: "\(remaining) stops left", comment: "Live Activity secondary text with number of stops remaining, e.g. '3 stops left'")
}

/// Secondary strip hint for destination platform when it differs from the heading chip.
private func liveActivityArrivalPlatformSecondary(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    now: Date = Date()
) -> String? {
    guard liveActivityHasLeftOrigin(state: state, fromCode: fromCode, toCode: toCode, now: now) else { return nil }
    guard let dest = state.destinationPlatformText(fromCode: fromCode, toCode: toCode),
          liveActivityHasKnownPlatform(dest) else {
        return nil
    }
    let destLabel = liveActivityCompactPlatformLabel(dest)
    if let heading = state.headingPlatformText(fromCode: fromCode, toCode: toCode, now: now),
       liveActivityHasKnownPlatform(heading),
       liveActivityCompactPlatformLabel(heading) == destLabel {
        return nil
    }
    let platform = destLabel.components(separatedBy: " | ")
        .map { $0.hasPrefix("P") ? String($0.dropFirst()) : $0 }
        .joined(separator: " | ")
    return String(localized: "Arriving in platform \(platform)", comment: "Live Activity status strip showing the train’s destination platform, e.g. 'Arriving in platform 2'. Do not translate the platform value.")
}

/// Strip secondary: destination platform hint when known, else stops remaining.
private func liveActivityStripSecondary(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    now: Date = Date()
) -> String? {
    if let arrive = liveActivityArrivalPlatformSecondary(
        state: state,
        fromCode: fromCode,
        toCode: toCode,
        now: now
    ) {
        return arrive
    }
    return liveActivityStopsLeftSecondary(state: state, fromCode: fromCode, toCode: toCode)
}

/// The compact Island can become a narrow vertical stack on Duo. Read the
/// system's constraint inside the region, rather than inferring a device model.
private struct LiveActivityIslandWidthReader<Content: View>: View {
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        if #available(iOS 27.0, *) {
            WidthReader(content: content)
        } else {
            content(false)
        }
    }

    @available(iOS 27.0, *)
    private struct WidthReader: View {
        @Environment(\.isDynamicIslandLimitedInWidth) private var isLimitedInWidth
        var content: (Bool) -> Content

        var body: some View { content(isLimitedInWidth) }
    }
}

/// Platform badge — yellow for departure, white for arrival.
private struct LiveActivityPlatformPill: View {
    let platformText: String?
    var role: LiveActivityPlatformRole = .departure
    var compact: Bool = true
    var isBus: Bool = false
    var isLimitedInWidth = false

    private var label: String {
        let compact = liveActivityCompactPlatformLabel(platformText)
        return isBus ? compact.replacingOccurrences(of: "P", with: "G") : compact
    }

    private var isKnown: Bool {
        liveActivityHasKnownPlatform(platformText)
    }

    private var narrowLabel: String {
        let platforms = label.components(separatedBy: " | ")
        guard platforms.count > 1 else { return label }
        return platforms.map { platform in
            platform.hasPrefix(isBus ? "G" : "P") ? String(platform.dropFirst()) : platform
        }.joined(separator: "/")
    }

    /// Yellow means confirmed, so the timetable's and our own guesses are outlined instead.
    private var certainty: PlatformCertainty {
        role == .departure && isKnown && !isBus ? PlatformCertainty(token: platformText) : .confirmed
    }

    private var outline: StrokeStyle {
        StrokeStyle(lineWidth: 1.2, dash: certainty == .likely ? [3, 2.5] : [])
    }

    private var fill: Color {
        guard certainty == .confirmed else { return .clear }
        switch role {
        case .departure:
            return LiveActivityTheme.platformBadge.opacity(isKnown ? 1 : 0.72)
        case .arrival:
            return LiveActivityTheme.paper.opacity(isKnown ? 1 : 0.55)
        }
    }

    var body: some View {
        Group {
            if isLimitedInWidth {
                // Keep the entire platform value within the 28-point compact
                // region. Shared platforms use numbers only, e.g. 9/10.
                Text(narrowLabel)
                    .font(.system(size: narrowLabel.contains("/") ? 10 : 11, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .allowsTightening(true)
                    .frame(width: 24, height: 22)
                    .frame(width: 28, height: 28)
                    .background(fill, in: Circle())
                    .overlay { if certainty != .confirmed { Circle().strokeBorder(LiveActivityTheme.paper, style: outline) } }
            } else {
                HStack(spacing: 3) {
                    Image(systemName: certainty.symbolName)
                        .font(.system(size: compact ? 9 : 10, weight: .bold))
                    Text(label)
                        .font(.system(size: compact ? 11 : 12, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                }
                .padding(.horizontal, compact ? 7 : 8)
                .padding(.vertical, compact ? 3 : 4)
                .background(fill, in: Capsule())
                .overlay { if certainty != .confirmed { Capsule().strokeBorder(LiveActivityTheme.paper, style: outline) } }
            }
        }
        .foregroundStyle(certainty == .confirmed ? Color.black.opacity(isKnown ? 1 : 0.55) : LiveActivityTheme.paper)
        .accessibilityLabel(
            certainty != .confirmed
                ? liveActivityUnconfirmedPlatformLabel(label, certainty: certainty)
                : isKnown
                ? (role == .arrival
                    ? String(localized: "Arrival platform \(label)", comment: "Accessibility label for the arrival platform. Do not translate the platform value.")
                    : String(localized: "Platform \(label)", comment: "Accessibility label for a platform. Do not translate the platform value."))
                : String(localized: "Platform unknown", comment: "Accessibility label when the platform is unknown")
        )
    }
}

// MARK: - Expanded Dynamic Island

/// Full-width expanded body: origin | stop spine | dest, divider, then status + platform pill.
/// Lives in `.bottom` because leading/trailing DI slots clip multi-column content.
private struct LiveActivityExpandedBoard: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState
    var isStale = false

    var body: some View {
        Group {
                TripLiveActivityFullView(
            attributes: attributes,
            state: state,
            isStale: isStale,
            expandedIsland: true
                )
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }
}

/// Origin code + depart time + status, with a yellow platform badge pre-departure (no trip header — that sits in `.leading`).
private struct LiveActivityExpandedOriginColumn: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState

    private var hasLeftOrigin: Bool {
        liveActivityHasLeftOrigin(state: state, fromCode: attributes.fromCode, toCode: attributes.toCode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(attributes.isBus || attributes.journeyLegs != nil ? attributes.fromName : attributes.fromCode.uppercased())
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(hasLeftOrigin ? LiveActivityTheme.muted : LiveActivityTheme.paper)
                Text(state.departureDate, format: .dateTime.hour().minute())
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(hasLeftOrigin ? LiveActivityTheme.muted : liveActivityIslandTimeColor(state, attributes: attributes))
                    .monospacedDigit()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            Text(hasLeftOrigin ? String(localized: "Departed", comment: "Live Activity status when the train has left the origin") : liveActivityStatusUnderTimeLabel(state))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(hasLeftOrigin ? LiveActivityTheme.muted.opacity(0.85) : liveActivityStatusUnderTimeColor(state, attributes: attributes))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            if !hasLeftOrigin,
               let fromPlatform = state.fromPlatformText,
               liveActivityHasKnownPlatform(fromPlatform) {
                Text(liveActivityCompactPlatformLabel(fromPlatform))
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.paper)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(hasLeftOrigin ? 0.38 : 1.0)
    }
}

/// Arrive time + dest code + status (crisscross mark sits in `.trailing`).
private struct LiveActivityExpandedDestinationColumn: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(state.arrivalDate, format: .dateTime.hour().minute())
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(liveActivityIslandTimeColor(state, attributes: attributes))
                    .monospacedDigit()
                Text(attributes.isBus || attributes.journeyLegs != nil ? attributes.toName : attributes.toCode.uppercased())
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(LiveActivityTheme.paper)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            if liveActivityShouldShowDestinationPlatform(
                state: state,
                attributes: attributes,
                hasLeftOrigin: liveActivityHasLeftOrigin(state: state, fromCode: attributes.fromCode, toCode: attributes.toCode),
                hasArrived: Date() >= state.arrivalDate
            ),
            let destPlatform = state.destinationPlatformText(
                fromCode: attributes.fromCode,
                toCode: attributes.toCode
            ),
            liveActivityHasKnownPlatform(destPlatform) {
                (Text(liveActivityCompactPlatformLabel(destPlatform))
                    .foregroundStyle(LiveActivityTheme.paper)
                 + Text(" · \(liveActivityDestinationStatusLabel(state: state, attributes: attributes))")
                    .foregroundStyle(liveActivityDestinationStatusUnderTimeColor(state: state, attributes: attributes)))
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityLabel(
                        String(localized: "Arrival platform \(liveActivityCompactPlatformLabel(destPlatform)), \(liveActivityDestinationStatusLabel(state: state, attributes: attributes))", comment: "Accessibility label for the arrival platform and status. Do not translate the platform value.")
                    )
            } else {
                Text(liveActivityDestinationStatusLabel(state: state, attributes: attributes))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(liveActivityDestinationStatusUnderTimeColor(state: state, attributes: attributes))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// Bottom bar: contextual status copy + platform pill.
/// Status text color tracks the pill fill (yellow departure / white arrival).
private struct LiveActivityExpandedStatusBar: View {
    let attributes: TripReminderActivityAttributes
    let state: TripReminderActivityAttributes.ContentState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let display = liveActivityDisplayedPlatform(
                state: state,
                fromCode: attributes.fromCode,
                toCode: attributes.toCode,
                now: timeline.date
            )
            HStack(alignment: .center, spacing: 8) {
                Text(liveActivityExpandedStatusMessage(
                    attributes: attributes,
                    state: state,
                    now: timeline.date
                ))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(statusColor(for: display.role))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

                Spacer(minLength: 4)

                LiveActivityPlatformPill(
                    platformText: display.text,
                    role: display.role,
                    compact: false, isBus: attributes.isBus
                )
            }
        }
    }

    /// Same fill language as `LiveActivityPlatformPill` so “Departure in …” matches the chip.
    private func statusColor(for role: LiveActivityPlatformRole) -> Color {
        switch role {
        case .departure:
            return LiveActivityTheme.platformBadge
        case .arrival:
            return LiveActivityTheme.paper
        }
    }
}

// MARK: - Helpers

/// Compact island / CarPlay countdown — `2:58h` / `36m`, fits the leading slot.
private func liveActivityCompactCountdownLabel(until date: Date, now: Date) -> String {
    let seconds = date.timeIntervalSince(now)
    // Never show "0m" — under a minute (or due) reads as Now.
    if seconds <= 60 { return String(localized: "Now", comment: "Live Activity countdown value when the event is happening now") }
    let totalMinutes = max(1, Int(round(seconds / 60)))
    let hours = totalMinutes / 60
    let minutes = totalMinutes % 60
    if hours == 0 {
        return "\(totalMinutes)m"
    } else if minutes == 0 {
        return "\(hours)h"
    }
    return String(format: "%d:%02dh", hours, minutes)
}

/// Unified countdown for Lock Screen banner and status strip: `15 min` / `1h` / `1h 05 min`.
private func liveActivityFormatCountdown(until date: Date, now: Date) -> String {
    let seconds = date.timeIntervalSince(now)
    if seconds <= 60 { return String(localized: "Now", comment: "Live Activity countdown value when the event is happening now") }
    let totalMinutes = max(1, Int(round(seconds / 60)))
    let hours = totalMinutes / 60
    let minutes = totalMinutes % 60
    if hours == 0 {
        return "\(totalMinutes) min"
    } else if minutes == 0 {
        return "\(hours)h"
    } else {
        return String(format: "%dh %02d min", hours, minutes)
    }
}

/// CarPlay on-board ETA to the next stop.
///
/// ≥60s → `4min`. Under a minute we drive whole seconds ourselves from
/// `TimelineView`’s `now` (no system `.timer` / `timerInterval`) so the card
/// keeps ticking while the train is still rolling in.
///
/// When the interpolated ETA elapses, we hold at `0sec` until glance confirms
/// the train is actually at that stop (slow / stopped short of the platform) —
/// only then flip to “Arriving”.
private func liveActivityNextStopCountdownLabel(
    until date: Date,
    now: Date,
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String
) -> String {
    let remaining = date.timeIntervalSince(now)

    if remaining >= 60 {
        let minutes = max(1, Int(ceil(remaining / 60)))
        return "\(minutes)min"
    }

    // Sub-minute: manual whole-second countdown from the Live Activity clock.
    if remaining > 0 {
        let wholeSeconds = max(1, Int(ceil(remaining)))
        return "\(wholeSeconds)sec"
    }

    // ETA hit zero — double-check glance before claiming arrival at this stop.
    // Hold at 0sec while the train is still rolling in late; after a short grace,
    // accept the clock so we don’t stick forever if glance goes quiet.
    let secondsPast = -remaining
    let isDestination = state.nextPassengerStopCode(fromCode: fromCode, toCode: toCode, now: now) == nil
        || LiveActivityStopProgress.passengerCodesMatch(
            state.nextPassengerStopCode(fromCode: fromCode, toCode: toCode, now: now),
            toCode
        )
    if isDestination && (now >= date || liveActivityIsStoppedAtDestination(state: state, toCode: toCode)) {
        return String(localized: "Arrived", comment: "CarPlay next-stop countdown when arrived at the destination")
    }

    if liveActivityIsConfirmedAtNextStop(
        state: state,
        fromCode: fromCode,
        toCode: toCode,
        now: now
    ) || secondsPast >= 90 {
        return isDestination
            ? String(localized: "Arrived", comment: "CarPlay next-stop countdown when arrived")
            : String(localized: "Arriving", comment: "CarPlay next-stop countdown when arriving")
    }
    return "0sec"
}

/// True when ServiceataGlance says we’re at (or have just cleared) the next passenger stop.
/// Used so CarPlay doesn’t flash “Arriving” while the train is still creeping in late.
private func liveActivityIsConfirmedAtNextStop(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    now: Date
) -> Bool {
    guard let nextCode = state.nextPassengerStopCode(
        fromCode: fromCode,
        toCode: toCode,
        now: now
    ) else {
        return liveActivityIsStoppedAtDestination(state: state, toCode: toCode)
    }

    // Sitting at / dwelling at the next stop.
    if LiveActivityStopProgress.passengerCodesMatch(state.atStationCode, nextCode) {
        return true
    }

    // Glance already advanced past that stop (Prev = next, or lastPassed caught up).
    if LiveActivityStopProgress.passengerCodesMatch(state.prevStopCode, nextCode) {
        return true
    }

    let codes = liveActivitySpineStopCodes(state: state, fromCode: fromCode, toCode: toCode)
    if let nextIndex = codes.firstIndex(where: {
        LiveActivityStopProgress.passengerCodesMatch($0, nextCode)
    }),
       state.lastPassedIndex >= nextIndex {
        return true
    }

    // Final destination — require glance At=dest when known.
    if LiveActivityStopProgress.passengerCodesMatch(nextCode, toCode) {
        return liveActivityIsStoppedAtDestination(state: state, toCode: toCode)
    }

    return false
}

/// 0…1 progress along the current corridor leg (last passed stop → next stop).
/// Whole-trip progress stays on the curved arc above.
/// Caps shy of 1.0 until glance confirms arrival so a late train doesn’t look “done”.
private func liveActivityNextStopLegProgress(
    state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    now: Date
) -> CGFloat {
    let codes = liveActivitySpineStopCodes(state: state, fromCode: fromCode, toCode: toCode)
    let nextArrival = liveActivityNextStopArrivalDate(
        state: state,
        fromCode: fromCode,
        toCode: toCode
    )
    let confirmed = liveActivityIsConfirmedAtNextStop(
        state: state,
        fromCode: fromCode,
        toCode: toCode,
        now: now
    )

    let legStart: Date
    if let nextCode = state.nextPassengerStopCode(fromCode: fromCode, toCode: toCode, now: now),
       codes.count >= 2,
       let nextIndex = codes.firstIndex(where: {
           LiveActivityStopProgress.passengerCodesMatch($0, nextCode)
       }),
       nextIndex > 0 {
        let previousCode = codes[nextIndex - 1]
        if LiveActivityStopProgress.passengerCodesMatch(previousCode, fromCode) {
            legStart = state.departureDate
        } else {
            legStart = state.estimatedArrivalDate(
                forStopCode: previousCode,
                fromCode: fromCode,
                toCode: toCode
            )
        }
    } else if state.lastPassedIndex >= 0,
              state.lastPassedIndex < codes.count {
        let previousCode = codes[state.lastPassedIndex]
        if LiveActivityStopProgress.passengerCodesMatch(previousCode, fromCode) {
            legStart = state.departureDate
        } else {
            legStart = state.estimatedArrivalDate(
                forStopCode: previousCode,
                fromCode: fromCode,
                toCode: toCode
            )
        }
    } else {
        legStart = state.departureDate
    }

    let total = nextArrival.timeIntervalSince(legStart)
    guard total > 1 else {
        return confirmed || now >= nextArrival ? 1 : 0
    }
    let elapsed = now.timeIntervalSince(legStart)
    let raw = CGFloat(min(max(elapsed / total, 0), 1))
    if confirmed || now.timeIntervalSince(nextArrival) >= 90 {
        return raw
    }
    // Hold just shy of full until glance says we’re there (late / creeping in).
    return min(raw, 0.97)
}

/// Thin fill bar under the countdown — current leg only.
private struct LiveActivitySmallFamilyNextStopProgressBar: View {
    let progress: CGFloat

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LiveActivityTheme.paper.opacity(0.22))
                Capsule()
                    .fill(LiveActivityTheme.paper)
                    .frame(width: max(geo.size.width * min(max(progress, 0), 1), progress > 0 ? 2 : 0))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Sentence-case “Next stop Exhibition” for CarPlay — never all-caps shout.
private func liveActivityCarPlayNextStopPhrase(_ label: String?) -> String {
    guard let label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return String(localized: "Next stop", comment: "CarPlay label when the next stop name is unknown")
    }
    return String(localized: "Next stop \(liveActivityReadableStationName(label))", comment: "CarPlay label naming the next stop, e.g. 'Next stop Exhibition'. Do not translate the station name.")
}

/// Title-cases ALL-CAPS glance/station strings; leaves mixed-case names alone.
private func liveActivityReadableStationName(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return trimmed }
    let letters = trimmed.filter(\.isLetter)
    let isAllCaps = !letters.isEmpty && letters.allSatisfy(\.isUppercase)
    guard isAllCaps else { return trimmed }
    return trimmed
        .lowercased()
        .split(separator: " ")
        .map { part -> String in
            guard let first = part.first else { return "" }
            return String(first).uppercased() + part.dropFirst()
        }
        .joined(separator: " ")
}

/// Ordered stop codes for the island/lock-screen spine.
private func liveActivitySpineStopCodes(
    attributes: TripReminderActivityAttributes,
    state: TripReminderActivityAttributes.ContentState
) -> [String] {
    if state.stopCodes.count >= 2 { return state.stopCodes }
    let endpoints = [attributes.fromCode, attributes.toCode].filter { !$0.isEmpty }
    return endpoints.count >= 2 ? endpoints : state.stopCodes
}

/// Fill the whole spine once the clock says we've arrived (glance often freezes at -1).
private func liveActivityEffectiveLastPassedIndex(
    state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes,
    now: Date = Date()
) -> Int {
    state.effectiveLastPassedIndex(fromCode: attributes.fromCode, toCode: attributes.toCode, now: now)
}

/// Left header: trip number when present, otherwise line code / short name.
private func liveActivityExpandedHeaderLabel(
    attributes: TripReminderActivityAttributes,
    state: TripReminderActivityAttributes.ContentState
) -> String {
    if let trip = attributes.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
       !trip.isEmpty {
        if let code = state.lineCode ?? attributes.lineCode, !code.isEmpty {
            return "\(code.uppercased()) \(trip)"
        }
        return trip
    }
    if let code = state.lineCode ?? attributes.lineCode, !code.isEmpty {
        return code.uppercased()
    }
    let name = state.lineName.isEmpty ? attributes.lineName : state.lineName
    return String(name.prefix(12))
}

private func liveActivityHasKnownPlatform(_ raw: String?) -> Bool {
    guard let raw else { return false }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return false }
    let compact = liveActivityCompactPlatformLabel(trimmed)
    return compact != "P–"
}

/// Normalize platform copy into compact `P2` / `P5 | P6` / `P12` / `P–`.
/// Dual platforms from Union ("5 & 6") must stay visible — not collapse to `P–`.
private func liveActivityCompactPlatformLabel(_ raw: String?) -> String {
    guard let raw else { return "P–" }
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return "P–" }

    let prefixes = [
        "Scheduled platform ", "Scheduled Platform ",
        "Predicted platform ", "Predicted Platform ",
        "Platform ", "Plat ", "Track ", "P ", "Gate ", "G "
    ]
    for prefix in prefixes {
        if text.lowercased().hasPrefix(prefix.lowercased()) {
            text = String(text.dropFirst(prefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
    }

    if text == "-" || text == "--" || text == "–" || text == "—" {
        return "P–"
    }

    // Drop "· was N" / "· Scheduled" / "· Predicted" suffixes before compacting.
    // Otherwise "2 · Scheduled" glues into the ugly "P2SCHEDULED".
    if let dotRange = text.range(of: "·") {
        text = String(text[..<dotRange.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if let wasRange = text.range(of: " was ", options: .caseInsensitive) {
        text = String(text[..<wasRange.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    for suffix in [" Scheduled", " Predicted"] {
        if text.lowercased().hasSuffix(suffix.lowercased()) {
            text = String(text.dropLast(suffix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    let tokens = liveActivityPlatformTokens(from: text)
    if tokens.count >= 2 {
        // Dual/multi: Platform 5 & 6 → P5 | P6
        return tokens.prefix(3).map { "P\($0)" }.joined(separator: " | ")
    }
    if tokens.count == 1 {
        let token = tokens[0]
        return token.hasPrefix("P") ? token : "P\(token)"
    }

    if text.uppercased().hasPrefix("P"),
       text.dropFirst().allSatisfy({ $0.isNumber || $0 == "-" || $0 == "–" }) {
        return text.uppercased().replacingOccurrences(of: "-", with: "–")
    }

    if text.allSatisfy(\.isNumber) {
        return "P\(text)"
    }

    // Short tokens like "2A"
    if text.count <= 4 {
        return text.uppercased().hasPrefix("P") ? text.uppercased() : "P\(text.uppercased())"
    }

    return "P–"
}

/// Pulls platform numbers/letters out of strings like `5 & 6`, `5/6`, `5 and 6`, `12`.
private func liveActivityPlatformTokens(from raw: String) -> [String] {
    let normalized = raw
        .replacingOccurrences(of: " and ", with: "&", options: .caseInsensitive)
        .replacingOccurrences(of: "/", with: "&")
        .replacingOccurrences(of: ",", with: "&")
        .replacingOccurrences(of: "|", with: "&")

    return normalized
        .split(separator: "&", omittingEmptySubsequences: true)
        .map { fragment -> String in
            fragment
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
                .filter { $0.isNumber || ($0 >= "A" && $0 <= "Z") }
        }
        .map { token in
            token.hasPrefix("P") ? String(token.dropFirst()) : token
        }
        .filter { token in
            !token.isEmpty && token.contains(where: \.isNumber)
        }
}

/// True when glance or the stop spine says the train is at / heading to the destination.
///
/// Important: never return true while still at the origin. A two-stop corridor
/// (`[UN, AL]`) previously flipped to “Arriving” as soon as `lastPassedIndex == -1`
/// forced `nextIndex` onto the destination — trip 1013’s LA bug.
private func liveActivityIsApproachingDestination(
    state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes,
    now: Date = Date()
) -> Bool {
    liveActivityIsApproachingDestination(
        state: state,
        toCode: attributes.toCode,
        fromCode: attributes.fromCode,
        now: now
    )
}

private func liveActivityIsApproachingDestination(
    state: TripReminderActivityAttributes.ContentState,
    toCode: String,
    fromCode: String = "",
    now: Date = Date()
) -> Bool {
    let destination = toCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    guard !destination.isEmpty else { return false }

    let passedIndex = state.effectiveLastPassedIndex(fromCode: fromCode, toCode: destination, now: now)
    // Still sitting at / before the origin — destination is not “Arriving”.
    if passedIndex < 0 {
        return false
    }

    if liveActivityStopCodesMatch(state.atStationCode, destination) {
        return true
    }

    // Stopped at an intermediate station — rider is AT that station, not arriving at destination.
    if state.isInMotion == false,
       let at = state.atStationCode,
       !liveActivityStopCodesMatch(at, destination) {
        return false
    }

    var codes = state.stopCodes.filter { !$0.isEmpty }
    if codes.count < 2, !fromCode.isEmpty, !toCode.isEmpty {
        codes = [fromCode, toCode]
    }
    guard codes.count >= 2 else { return false }

    // Next spine stop is dest. A 2-stop `[UN, AL]` seed flips here as soon as
    // Union is passed — that's the whole trip (1017). Require a close ETA.
    let nextIndex = passedIndex + 1
    if nextIndex >= 0,
       nextIndex < codes.count,
       liveActivityStopCodesMatch(codes[nextIndex], destination) {
        return liveActivityIsWithinArrivingWindow(arrivalDate: state.arrivalDate, now: now)
    }

    return false
}

/// “Arriving at …” is the last few minutes, not the entire last leg.
private func liveActivityIsWithinArrivingWindow(
    arrivalDate: Date,
    now: Date = Date()
) -> Bool {
    let delta = arrivalDate.timeIntervalSince(now)
    return delta <= 12 * 60 && delta >= -5 * 60
}

/// Formats delay detail into localized "9 min late" or "Delayed".
private func liveActivityFormatDelayDetail(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
        return String(localized: "Delayed", comment: "Departure status: train is behind schedule")
    }
    let digits = trimmed.lowercased()
        .replacingOccurrences(of: "delayed", with: "")
        .replacingOccurrences(of: "late", with: "")
        .replacingOccurrences(of: "+", with: "")
        .replacingOccurrences(of: "min", with: "")
        .replacingOccurrences(of: "m", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if let mins = Int(digits), mins > 0 {
        return String(localized: "\(mins) min late", comment: "Suffix showing how many minutes late a trip is, e.g. '9 min late'")
    }
    return String(localized: "Delayed", comment: "Departure status: train is behind schedule")
}

private func liveActivityIsDelayed(
    _ state: TripReminderActivityAttributes.ContentState,
    fromCode: String,
    toCode: String,
    now: Date = Date()
) -> Bool {
    let hasLeft = liveActivityHasLeftOrigin(state: state, fromCode: fromCode, toCode: toCode, now: now)
    return OriginBoardingState.shouldSurfaceDelayUI(
        statusLabel: state.statusLabel,
        statusDetail: state.statusDetail,
        fromCode: fromCode,
        atStationCode: state.atStationCode,
        isInMotion: state.isInMotion,
        hasLeftOrigin: hasLeft
    )
}

private func liveActivityStopCodesMatch(_ lhs: String?, _ rhs: String) -> Bool {
    LiveActivityStopProgress.passengerCodesMatch(lhs, rhs)
}

/// Destination-side status — never mirror origin "Departed".
private func liveActivityDestinationStatusUnderTimeColor(
    state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes
) -> Color {
    let lower = state.statusLabel.lowercased()
    if lower.contains("cancel") || DepartureStatus(fromString: state.statusLabel) == .cancelled {
        return LiveActivityTheme.delayed
    }
    if lower.contains("unavailable") || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable {
        return LiveActivityTheme.muted.opacity(0.85)
    }
    if liveActivityIsStoppedAtDestination(state: state, toCode: attributes.toCode)
        || state.statusLabel.localizedCaseInsensitiveContains("arrived")
        || Date() >= state.arrivalDate {
        return LiveActivityTheme.muted.opacity(0.85)
    }
    if liveActivityIsDestinationDelayed(state: state, attributes: attributes)
        || liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode) {
        return LiveActivityTheme.delayed
    }
    if liveActivityIsApproachingDestination(state: state, attributes: attributes) {
        return LiveActivityTheme.lime.opacity(0.9)
    }
    return liveActivityDestinationStatusColor(state, attributes: attributes)
}

private func liveActivityIsDestinationDelayed(
    state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes
) -> Bool {
    let key = state.resolvedStatusKey
    let lower = state.statusLabel.lowercased()
    let detail = state.statusDetail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return key == .delayed
        || DepartureStatus(fromString: state.statusLabel) == .delayed
        || lower.contains("delay")
        || lower.contains("late")
        || detail.hasPrefix("+")
        || detail.lowercased().contains("delay")
        || detail.lowercased().contains("late")
}

private func liveActivityDestinationStatusLabel(
    state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes
) -> String {
    let key = state.resolvedStatusKey
    let lower = state.statusLabel.lowercased()
    if key == .cancelled || lower.contains("cancel")
        || DepartureStatus(fromString: state.statusLabel) == .cancelled {
        return String(localized: "Cancelled", comment: "Departure status: trip is cancelled")
    }
    if key == .arrived
        || liveActivityIsStoppedAtDestination(state: state, toCode: attributes.toCode)
        || state.statusLabel.localizedCaseInsensitiveContains("arrived")
        || Date() >= state.arrivalDate {
        return String(localized: "Arrived", comment: "Live Activity status when the trip has arrived")
    }
    if liveActivityIsApproachingDestination(state: state, attributes: attributes) {
        return String(localized: "Arriving", comment: "Live Activity status when approaching the destination")
    }
    let status = DepartureStatus(fromString: state.statusLabel)
    if key == .trackingUnavailable || status == .trackingUnavailable || lower.contains("unavailable") {
        return String(localized: "Scheduled", comment: "Departure status shown under a clock time when live tracking is unavailable")
    }
    if liveActivityIsDestinationDelayed(state: state, attributes: attributes) {
        return String(localized: "Delayed", comment: "Departure status: train is behind schedule")
    }
    let detail = state.statusDetail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !detail.isEmpty, key == .early || status == .early || detail.hasPrefix("−") || detail.hasPrefix("-") {
        return DepartureStatus.early.statusUnderTimeLabel(detail: detail)
    }
    if key == .scheduled || status == .scheduled {
        return String(localized: "Scheduled", comment: "Departure status shown under a clock time when live tracking is unavailable")
    }
    return String(localized: "On Time", comment: "Departure status: train is running on schedule")
}

private func liveActivityDestinationStatusColor(
    _ state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes
) -> Color {
    let lower = state.statusLabel.lowercased()
    if lower.contains("cancel") {
        return LiveActivityTheme.delayed
    }
    if liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode) {
        return LiveActivityTheme.delayed
    }
    if lower.contains("unavailable") || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable {
        return LiveActivityTheme.muted.opacity(0.85)
    }
    if lower.contains("early") {
        return LiveActivityTheme.lime.opacity(0.9)
    }
    if lower.contains("on time") || lower.contains("on-time") || lower.contains("ontime") || lower == "s" {
        return LiveActivityTheme.lime.opacity(0.9)
    }
    return LiveActivityTheme.muted.opacity(0.85)
}

private func liveActivityShouldShowDestinationPlatform(
    state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes,
    hasLeftOrigin: Bool,
    hasArrived: Bool,
    now: Date = Date()
) -> Bool {
    if hasArrived { return true }
    if liveActivityIsApproachingDestination(state: state, attributes: attributes) { return true }
    if !hasLeftOrigin { return true }
    return false
}

private func liveActivityDestinationUnderLabel(
    attributes: TripReminderActivityAttributes,
    state: TripReminderActivityAttributes.ContentState
) -> String {
    liveActivityDestinationStatusLabel(state: state, attributes: attributes)
}

/// Bottom-bar headline (“Departure in …”).
private func liveActivityExpandedStatusMessage(
    attributes: TripReminderActivityAttributes,
    state: TripReminderActivityAttributes.ContentState,
    now: Date
) -> String {
    if liveActivityIsStoppedAtDestination(state: state, toCode: attributes.toCode)
        || state.statusLabel.localizedCaseInsensitiveContains("arrived") {
        let status = liveActivityStatusUnderTimeLabel(state)
        let key = state.resolvedStatusKey
        if key == .early || key == .delayed
            || status.localizedCaseInsensitiveContains("early")
            || status.localizedCaseInsensitiveContains("late")
            || status.localizedCaseInsensitiveContains("delay") {
            return String(localized: "Arrived · \(status)", comment: "Dynamic Island status: arrived, with an early/late detail appended")
        }
        return String(localized: "Arrived", comment: "Dynamic Island status when the trip has arrived")
    }

    if state.statusLabel.localizedCaseInsensitiveContains("unavailable")
        || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable {
        return String(localized: "Live tracking unavailable", comment: "Dynamic Island status when real-time tracking is unavailable")
    }

    if !liveActivityHasLeftOrigin(
        state: state,
        fromCode: attributes.fromCode,
        toCode: attributes.toCode,
        now: now
    ) {
        let dwellingPastDeparture = now >= state.departureDate
            && LiveActivityStopProgress.passengerCodesMatch(state.atStationCode, attributes.fromCode)
        if dwellingPastDeparture || OriginBoardingState.isBoardingAtOrigin(
            fromCode: attributes.fromCode,
            atStationCode: state.atStationCode,
            isInMotion: state.isInMotion,
            hasLeftOrigin: false,
            statusLabel: state.statusLabel
        ) {
            let originLabel = liveActivityStopDisplayLabel(
                code: attributes.fromCode,
                name: attributes.fromName
            ) ?? compactStationName(attributes.fromName)
            let station = originLabel.isEmpty ? attributes.fromCode.uppercased() : originLabel
            let departs = OriginBoardingState.departsSecondaryPhrase(
                until: state.departureDate,
                now: now
            )
            return String(localized: "Boarding at \(station) · \(departs)", comment: "Dynamic Island status while boarding at the origin, with a departure phrase. Do not translate the station name.")
        }

        if state.kind == .tracking {
            if let km = state.trainDistanceToOriginLabel() {
                let from = compactStationName(attributes.fromName)
                return String(localized: "\(km) to \(from)", comment: "Dynamic Island status showing distance to the boarding station, e.g. '8.5 km to Union'. Do not translate the station name.")
            }
            if let fallback = state.trainApproachingOriginFallbackLabel(
                fromCode: attributes.fromCode,
                toCode: attributes.toCode
            ) {
                return liveActivityApproachFallbackDisplay(
                    fallback,
                    boardingStation: compactStationName(attributes.fromName)
                )
            }
        }

        // Leave reminder — schedule countdown until departure.
        let seconds = state.departureDate.timeIntervalSince(now)
        if seconds <= -OriginBoardingState.departsNowSeconds {
            return String(localized: "Likely departed", comment: "Dynamic Island status when the train has probably departed")
        }
        if seconds <= OriginBoardingState.departsNowSeconds {
            return String(localized: "Departs now", comment: "Dynamic Island status when departure is imminent")
        }
        let phrase = liveActivityCountdownPhrase(until: state.departureDate, now: now)
        return String(localized: "Departure in \(phrase)", comment: "Dynamic Island status showing time until departure, e.g. 'Departure in 5 min'")
    }

    if liveActivityIsApproachingDestination(state: state, attributes: attributes) {
        if let destLabel = liveActivityStopDisplayLabel(
            code: attributes.toCode,
            name: attributes.toName
        ) {
            return String(localized: "Arriving at \(destLabel)", comment: "Dynamic Island status while approaching the destination. Do not translate the station name.")
        }
        return String(localized: "Arriving", comment: "Dynamic Island status while approaching the destination")
    }

    // En route — never “Arrived at” the boarding origin after departure.
    if LiveActivityStopProgress.passengerCodesMatch(state.atStationCode, attributes.fromCode) {
        if state.isInMotion == true,
           let nextLabel = liveActivityNextStopDisplayLabel(
            state: state,
            fromCode: attributes.fromCode,
            toCode: attributes.toCode,
            stopNames: liveActivityStopNames(attributes)
           ),
           !LiveActivityStopProgress.passengerCodesMatch(
            state.nextPassengerStopCode(
                fromCode: attributes.fromCode,
                toCode: attributes.toCode
            ),
            attributes.fromCode
           ) {
            return String(localized: "Next stop \(nextLabel)", comment: "Dynamic Island status showing the next stop. Do not translate the station name.")
        }
        let originLabel = liveActivityStopDisplayLabel(
            code: attributes.fromCode,
            name: attributes.fromName
        ) ?? compactStationName(attributes.fromName)
        let station = originLabel.isEmpty ? attributes.fromCode.uppercased() : originLabel
        return String(localized: "Train departed \(station)", comment: "Dynamic Island status after the train left the origin. Do not translate the station name.")
    }

    if state.isInMotion == false,
       let atLabel = liveActivityStopDisplayLabel(
           code: state.atStationCode,
           name: state.atStationName
       ) {
            return String(localized: "Arrived at \(atLabel)", comment: "Dynamic Island status when stopped at an intermediate station. Do not translate the station name.")
    }

    if let nextLabel = liveActivityNextStopDisplayLabel(
        state: state,
        fromCode: attributes.fromCode,
        toCode: attributes.toCode,
        stopNames: liveActivityStopNames(attributes)
    ) {
        return String(localized: "Next Stop \(nextLabel)", comment: "Dynamic Island status showing the next stop. Do not translate the station name.")
    }

    return String(localized: "On the way", comment: "Dynamic Island status fallback while en route")
}

/// Formats glance fallback tokens for the approach strip (no “Train ·” prefix).
/// - "AT MALTON" → "At Malton"
/// - "2 STOPS AWAY" → "2 stops from Brampton"
private func liveActivityApproachFallbackDisplay(
    _ raw: String,
    boardingStation: String
) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let upper = trimmed.uppercased()

    if upper.hasPrefix("AT ") {
        let rest = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        let station = rest
            .split(separator: " ")
            .map { part -> String in
                guard let first = part.first else { return "" }
                return String(first).uppercased() + part.dropFirst().lowercased()
            }
            .joined(separator: " ")
        return station.isEmpty
            ? String(localized: "At station", comment: "Live Activity approach display when the inbound train is at an unnamed station")
            : String(localized: "At \(station)", comment: "Live Activity approach display when the inbound train is at a named station. Do not translate the station name.")
    }

    if upper == "1 STOP AWAY" {
        return String(localized: "1 stop from \(boardingStation)", comment: "Live Activity approach display: one stop from the boarding station. Do not translate the station name.")
    }

    let parts = upper.split(separator: " ")
    if parts.count >= 3,
       let count = Int(parts[0]),
       parts[1] == "STOPS",
       parts[2] == "AWAY" {
        return String(localized: "\(count) stops from \(boardingStation)", comment: "Live Activity approach display: N stops from the boarding station. Do not translate the station name.")
    }

    return trimmed
}

/// Two-to-four letter label for the CarPlay columns, which fit only a few characters.
/// GO stations use their code (UN, NI); bus stops get initials ("York Mills Bus
/// Terminal" → YM) or, for a single word, its first three letters.
private func liveActivityShortStopLabel(code: String, name: String) -> String {
    let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if (2...3).contains(trimmed.count), trimmed.allSatisfy(\.isLetter) { return trimmed }
    if let station = GOStation.station(forStopCode: code)?.stopCode.uppercased(),
       (2...3).contains(station.count), station.allSatisfy(\.isLetter) {
        return station
    }
    let skip: Set<String> = ["BUS", "TERMINAL", "GO", "STATION", "STOP", "PARK", "&", "RIDE", "@", "AT", "THE", "OF"]
    let words = compactStationName(name)
        .components(separatedBy: CharacterSet.alphanumerics.inverted)
        .filter { !$0.isEmpty && !skip.contains($0.uppercased()) }
    if words.count >= 2 {
        return String(words.prefix(3).compactMap(\.first)).uppercased()
    }
    if let word = words.first { return String(word.prefix(3)).uppercased() }
    return trimmed.isEmpty ? name : trimmed
}

private func compactStationName(_ name: String) -> String {
    name
        .replacingOccurrences(of: " Station", with: "")
        .replacingOccurrences(of: " Innovation District", with: "")
        .replacingOccurrences(of: " GO", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Keeps "GO" so the headline reads "to Milton GO"; drops the long suffixes.
private func liveActivityHeadlineStationName(_ name: String) -> String {
    name
        .replacingOccurrences(of: " Station", with: "")
        .replacingOccurrences(of: " Innovation District", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func liveActivityPlatformCapsule(_ raw: String?) -> String {
    guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return String(localized: "Platform --", comment: "Live Activity placeholder for an unknown platform")
    }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.lowercased().hasPrefix("platform")
        || trimmed.lowercased().hasPrefix("scheduled")
        || trimmed.lowercased().hasPrefix("predicted") {
        return trimmed
    }
    return String(localized: "Platform \(trimmed)", comment: "Live Activity platform label, e.g. 'Platform 5'. Do not translate the platform value.")
}

private func liveActivityClockTimeString(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}

private func liveActivityCountdownPhrase(until date: Date, now: Date) -> String {
    let seconds = date.timeIntervalSince(now)
    if seconds <= 0 { return String(localized: "Departed", comment: "Live Activity countdown phrase when the train has departed") }
    let totalMinutes = max(1, Int(ceil(seconds / 60)))
    let hours = totalMinutes / 60
    let minutes = totalMinutes % 60
    if hours == 0 {
        return String(localized: "\(totalMinutes) min", comment: "Short duration in minutes, e.g. '5 min'")
    }
    if minutes == 0 {
        return String(localized: "\(hours) hr", comment: "Short duration in whole hours, e.g. '2 hr'")
    }
    return String(localized: "\(hours) hr \(minutes) min", comment: "Short duration in hours and minutes, e.g. '1 hr 20 min'")
}

private func liveActivityRideDurationText(from departure: Date, to arrival: Date) -> String {
    let minutes = max(1, Int(ceil(arrival.timeIntervalSince(departure) / 60)))
    let hours = minutes / 60
    let rem = minutes % 60
    if hours == 0 {
        return String(localized: "\(minutes) mins", comment: "Ride duration in minutes, e.g. '45 mins'")
    }
    if rem == 0 {
        return String(localized: "\(hours) hr", comment: "Ride duration in whole hours, e.g. '2 hr'")
    }
    return String(localized: "\(hours) hr \(rem) mins", comment: "Ride duration in hours and minutes, e.g. '1 hr 20 mins'")
}

private func liveActivityRideSummary(from departure: Date, to arrival: Date) -> String {
    String(localized: "Ride · \(liveActivityRideDurationText(from: departure, to: arrival))", comment: "Live Activity footer ride summary, e.g. 'Ride · 45 mins'")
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

/// How long before departure a missing live fix starts to look like a problem.
private let liveActivityLiveDataExpectedLead: TimeInterval = 15 * 60

private func liveActivityDepartTimeColor(
    _ state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes
) -> Color {
    if liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode) {
        return LiveActivityTheme.delayed
    }
    let lower = state.statusLabel.lowercased()
    if lower.contains("cancel") {
        return LiveActivityTheme.delayed
    }
    // No live position is normal well before departure (GO buses rarely report until
    // close to it): only grey out once a live fix should exist, so a newly added trip
    // doesn't look disconnected.
    if lower.contains("unavailable") || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable,
       state.departureDate.timeIntervalSinceNow < liveActivityLiveDataExpectedLead {
        return LiveActivityTheme.muted.opacity(0.85)
    }
    return LiveActivityTheme.lime
}

/// CarPlay's pre-departure header needs one short, truthful service status.
/// It deliberately avoids destination-derived wording because the rider is still
/// deciding whether they can make the departure platform.
private func liveActivityPreDepartureStatus(
    state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes,
    mode: LiveActivitySmallFamilyCommuteMode
) -> String {
    let raw = state.statusLabel.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = raw.lowercased()

    if mode == .atOriginPreDeparture || lower == "boarding" || lower == "b" {
        return String(localized: "Boarding", comment: "CarPlay pre-departure status: boarding now")
    }
    if lower.contains("cancel") || DepartureStatus(fromString: raw) == .cancelled {
        return String(localized: "Cancelled", comment: "CarPlay pre-departure status: cancelled")
    }
    if liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode) {
        return String(localized: "Delayed", comment: "CarPlay pre-departure status: delayed")
    }
    if lower.contains("unavailable") || DepartureStatus(fromString: raw) == .trackingUnavailable {
        return String(localized: "Scheduled", comment: "CarPlay pre-departure status: scheduled")
    }
    if raw.isEmpty || DepartureStatus(fromString: raw) == .scheduled {
        return String(localized: "Scheduled", comment: "CarPlay pre-departure status: scheduled")
    }
    return String(localized: "On Time", comment: "CarPlay pre-departure status: on time")
}

private func liveActivityPreDepartureStatusColor(
    _ state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes
) -> Color {
    let lower = state.statusLabel.lowercased()
    if lower.contains("cancel") || DepartureStatus(fromString: state.statusLabel) == .cancelled {
        return LiveActivityTheme.delayed
    }
    if liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode) {
        return LiveActivityTheme.delayed
    }
    // No live position is normal well before departure (GO buses rarely report until
    // close to it): only grey out once a live fix should exist, so a newly added trip
    // doesn't look disconnected.
    if lower.contains("unavailable") || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable,
       state.departureDate.timeIntervalSinceNow < liveActivityLiveDataExpectedLead {
        return LiveActivityTheme.muted.opacity(0.85)
    }
    return LiveActivityTheme.paper.opacity(0.9)
}

private func liveActivityStatusUnderTimeColor(
    _ state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes
) -> Color {
    let lower = state.statusLabel.lowercased()
    if lower.contains("cancel") {
        return LiveActivityTheme.delayed
    }
    if liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode) {
        return LiveActivityTheme.delayed
    }
    if lower.contains("unavailable") || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable {
        return LiveActivityTheme.muted.opacity(0.85)
    }
    if lower.contains("early") {
        return LiveActivityTheme.lime.opacity(0.9)
    }
    if lower.contains("on time") || lower.contains("on-time") || lower.contains("ontime") || lower == "s" {
        return LiveActivityTheme.lime.opacity(0.9)
    }
    return LiveActivityTheme.muted.opacity(0.85)
}

/// Island clock times: red when delayed, red when cancelled, else lime.
private func liveActivityIslandTimeColor(
    _ state: TripReminderActivityAttributes.ContentState,
    attributes: TripReminderActivityAttributes
) -> Color {
    if liveActivityIsDelayed(state, fromCode: attributes.fromCode, toCode: attributes.toCode) {
        return LiveActivityTheme.delayed
    }
    let lower = state.statusLabel.lowercased()
    if lower.contains("cancel") {
        return LiveActivityTheme.delayed
    }
    if lower.contains("unavailable") || DepartureStatus(fromString: state.statusLabel) == .trackingUnavailable {
        return LiveActivityTheme.muted.opacity(0.85)
    }
    return LiveActivityTheme.lime
}

private func liveActivityStatusUnderTimeLabel(_ state: TripReminderActivityAttributes.ContentState) -> String {
    if state.resolvedStatusKey == .delayed {
        return String(localized: "Delayed", comment: "Departure status: train is behind schedule")
    }
    let status = DepartureStatus(fromString: state.statusLabel)
    // Live Activity: never append “· +2m” — strip / under-time just say Delayed.
    if status == .delayed {
        return String(localized: "Delayed", comment: "Departure status: train is behind schedule")
    }
    return status.statusUnderTimeLabel(detail: state.statusDetail)
}

#if DEBUG
// MARK: - Xcode Previews (canvas — no train wait)

private enum LiveActivityPreviewData {
    static let attributes = TripReminderActivityAttributes(
        sessionID: "preview-la",
        kind: .tracking,
        routeLabel: "Union → Brampton",
        fromCode: "UN",
        toCode: "BR",
        fromName: "Union Station",
        toName: "Brampton",
        lineName: "Kitchener",
        lineCode: "KI",
        tripNumber: "9999",
        fireDate: Date()
    )

    /// Separate corridor so CarPlay previews can show Lakeshore West burgundy vs Kitchener green.
    static let lakeshoreWest = TripReminderActivityAttributes(
        sessionID: "preview-la-lw",
        kind: .tracking,
        routeLabel: "Union → Aldershot",
        fromCode: "UN",
        toCode: "AL",
        fromName: "Union Station",
        toName: "Aldershot",
        lineName: "Lakeshore West",
        lineCode: "LW",
        tripNumber: "1017",
        fireDate: Date()
    )

    /// Morning commute — driving to Brampton, train still upstream.
    static let bramptonMorning = TripReminderActivityAttributes(
        sessionID: "preview-la-br-am",
        kind: .tracking,
        routeLabel: "Brampton → Union",
        fromCode: "BR",
        toCode: "UN",
        fromName: "Brampton",
        toName: "Union Station",
        lineName: "Kitchener",
        lineCode: "KI",
        tripNumber: "3432",
        fireDate: Date()
    )

    static let stopCodes = ["UN", "BL", "WR", "BR"]
    static let brStopCodes = ["BR", "BL", "UN"]

    static func state(
        departureOffset: TimeInterval,
        arrivalOffset: TimeInterval,
        statusLabel: String = "On Time",
        statusDetail: String? = nil,
        fromPlatform: String? = "5",
        toPlatform: String? = "3",
        isInMotion: Bool? = true,
        atCode: String? = nil,
        atName: String? = nil,
        prevCode: String? = nil,
        nextCode: String? = nil,
        lastPassed: Int = -1,
        attributes: TripReminderActivityAttributes = Self.attributes,
        stopCodes: [String] = Self.stopCodes,
        trainDistanceToOriginKm: Double? = nil
    ) -> TripReminderActivityAttributes.ContentState {
        .tracking(
            routeLabel: attributes.routeLabel,
            departureDate: Date().addingTimeInterval(departureOffset),
            arrivalDate: Date().addingTimeInterval(arrivalOffset),
            lineName: attributes.lineName,
            lineCode: attributes.lineCode,
            statusLabel: statusLabel,
            statusDetail: statusDetail,
            fromPlatformText: fromPlatform,
            toPlatformText: toPlatform,
            isInMotion: isInMotion,
            atStationCode: atCode,
            atStationName: atName,
            prevStopCode: prevCode,
            nextStopCode: nextCode,
            stopCodes: stopCodes,
            lastPassedIndex: lastPassed,
            stopPlatforms: [
                "UN": "Platform 5",
                "BL": "Platform 2",
                "WR": "Platform 4",
                "BR": "Platform 3"
            ],
            trainDistanceToOriginKm: trainDistanceToOriginKm
        )
    }

    static func reminderState(
        departureOffset: TimeInterval,
        arrivalOffset: TimeInterval,
        fromPlatform: String? = "5",
        attributes: TripReminderActivityAttributes = Self.attributes
    ) -> TripReminderActivityAttributes.ContentState {
        .reminder(
            routeLabel: attributes.routeLabel,
            departureDate: Date().addingTimeInterval(departureOffset),
            arrivalDate: Date().addingTimeInterval(arrivalOffset),
            lineName: attributes.lineName,
            lineCode: attributes.lineCode,
            statusLabel: "On Time",
            statusDetail: nil,
            fromPlatformText: fromPlatform,
            toPlatformText: nil
        )
    }
}

#Preview("LA · Pre-departure") {
    TripLiveActivityFullView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: 8 * 60,
            arrivalOffset: 55 * 60,
            fromPlatform: "5 & 6",
            isInMotion: nil,
            lastPassed: -1
        )
    )
    .frame(height: 160)
}

#Preview("LA · Boarding at origin") {
    TripLiveActivityFullView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: 5 * 60,
            arrivalOffset: 52 * 60,
            statusLabel: "Boarding",
            fromPlatform: "5 & 6",
            isInMotion: false,
            atCode: "UN",
            atName: "Union Station",
            lastPassed: -1
        )
    )
    .frame(height: 160)
}

#Preview("LA · Delayed") {
    TripLiveActivityFullView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: 12 * 60,
            arrivalOffset: 60 * 60,
            statusLabel: "Delayed",
            statusDetail: "+2m",
            isInMotion: false,
            atCode: "UN",
            atName: "Union Station",
            lastPassed: -1
        )
    )
    .frame(height: 160)
}

#Preview("LA · Next stop") {
    TripLiveActivityFullView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: -10 * 60,
            arrivalOffset: 40 * 60,
            lastPassed: 0
        )
    )
    .frame(height: 160)
}

#Preview("LA · En route · dual platform") {
    TripLiveActivityFullView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: -20 * 60,
            arrivalOffset: 35 * 60,
            fromPlatform: "13",
            toPlatform: "3",
            lastPassed: 0,
            stopCodes: ["UN", "KE", "BR"]
        )
    )
    .frame(height: 160)
}

#Preview("LA · Trip 9130 · Rouge Hill") {
    TripLiveActivityFullView(
        attributes: TripReminderActivityAttributes(
            sessionID: "preview-trip-9130",
            kind: .tracking,
            routeLabel: "Union → Oshawa",
            fromCode: "UN",
            toCode: "OS",
            fromName: "Union Station",
            toName: "Oshawa GO",
            lineName: "Lakeshore East",
            lineCode: "LE",
            tripNumber: "9130",
            fireDate: Date()
        ),
        state: LiveActivityPreviewData.state(
            departureOffset: -35 * 60,
            arrivalOffset: 28 * 60,
            statusLabel: "Delayed",
            statusDetail: "12 min delay",
            fromPlatform: "9 & 10",
            toPlatform: "1",
            isInMotion: true,
            lastPassed: 4,
            stopCodes: ["UN", "DA", "SC", "EG", "GU", "RO", "PI", "AJ", "WH", "OS"]
        )
    )
    .frame(height: 160)
}

#Preview("Island · En route · dual platform") {
    LiveActivityExpandedBoard(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: -20 * 60,
            arrivalOffset: 35 * 60,
            toPlatform: "3",
            lastPassed: 0,
            stopCodes: ["UN", "KE", "BR"]
        )
    )
    .frame(width: 340)
    .background(Color.black)
}

#Preview("LA · Arriving") {
    TripLiveActivityFullView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: -45 * 60,
            arrivalOffset: 4 * 60,
            toPlatform: "2",
            lastPassed: 2
        )
    )
    .frame(height: 160)
}

#Preview("LA · Arrived") {
    TripLiveActivityFullView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: -55 * 60,
            arrivalOffset: -2 * 60,
            isInMotion: false,
            atCode: "BR",
            atName: "Brampton",
            lastPassed: 3
        )
    )
    .frame(height: 160)
}

#Preview("LA · Cancelled") {
    TripLiveActivityFullView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: 15 * 60,
            arrivalOffset: 70 * 60,
            statusLabel: "Cancelled",
            toPlatform: nil,
            isInMotion: false,
            lastPassed: -1
        )
    )
    .frame(height: 160)
}

/// Matches a typical CarPlay Dashboard right-stack Live Activity slot (~narrow + short).
private let carPlayDashboardPreviewSize = CGSize(width: 168, height: 72)

#Preview("CarPlay · Next stop") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: -10 * 60,
            arrivalOffset: 40 * 60,
            lastPassed: 0
        )
    )
    .frame(width: carPlayDashboardPreviewSize.width, height: carPlayDashboardPreviewSize.height)
}

#Preview("CarPlay · BR morning · train 8 km") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.bramptonMorning,
        state: LiveActivityPreviewData.state(
            departureOffset: 13 * 60,
            arrivalOffset: 55 * 60,
            fromPlatform: "2",
            toPlatform: "8",
            isInMotion: true,
            atCode: "ML",
            atName: "Malton",
            prevCode: "BE",
            nextCode: "BR",
            lastPassed: -1,
            attributes: LiveActivityPreviewData.bramptonMorning,
            stopCodes: LiveActivityPreviewData.brStopCodes,
            trainDistanceToOriginKm: 8.2
        )
    )
    .frame(width: carPlayDashboardPreviewSize.width, height: carPlayDashboardPreviewSize.height)
}

#Preview("CarPlay · BR · boarding P2") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.bramptonMorning,
        state: LiveActivityPreviewData.state(
            departureOffset: 5 * 60,
            arrivalOffset: 47 * 60,
            statusLabel: "Boarding",
            fromPlatform: "2",
            toPlatform: "8",
            isInMotion: false,
            atCode: "BR",
            atName: "Brampton",
            lastPassed: -1,
            attributes: LiveActivityPreviewData.bramptonMorning,
            stopCodes: LiveActivityPreviewData.brStopCodes,
            trainDistanceToOriginKm: 0
        )
    )
    .frame(width: carPlayDashboardPreviewSize.width, height: carPlayDashboardPreviewSize.height)
}

#Preview("CarPlay · BR · en route · no GPS") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.bramptonMorning,
        state: LiveActivityPreviewData.state(
            departureOffset: 12 * 60,
            arrivalOffset: 54 * 60,
            fromPlatform: "2",
            toPlatform: "8",
            isInMotion: true,
            lastPassed: -1,
            attributes: LiveActivityPreviewData.bramptonMorning,
            stopCodes: LiveActivityPreviewData.brStopCodes
        )
    )
    .frame(width: carPlayDashboardPreviewSize.width, height: carPlayDashboardPreviewSize.height)
}

#Preview("CarPlay · BR→UN en route · spine") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.bramptonMorning,
        state: LiveActivityPreviewData.state(
            departureOffset: -8 * 60,
            arrivalOffset: 34 * 60,
            fromPlatform: "2",
            toPlatform: "8",
            isInMotion: true,
            lastPassed: 0,
            attributes: LiveActivityPreviewData.bramptonMorning,
            stopCodes: LiveActivityPreviewData.brStopCodes
        )
    )
    .frame(width: carPlayDashboardPreviewSize.width, height: carPlayDashboardPreviewSize.height)
}

#Preview("CarPlay · Boarding") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: 5 * 60,
            arrivalOffset: 52 * 60,
            statusLabel: "Boarding",
            fromPlatform: "13",
            isInMotion: false,
            atCode: "UN",
            atName: "Union Station",
            lastPassed: -1
        )
    )
    .frame(width: carPlayDashboardPreviewSize.width, height: carPlayDashboardPreviewSize.height)
}

#Preview("CarPlay · Approaching") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: -45 * 60,
            arrivalOffset: 4 * 60,
            toPlatform: "3",
            lastPassed: 2
        )
    )
    .frame(width: carPlayDashboardPreviewSize.width, height: carPlayDashboardPreviewSize.height)
}

#Preview("CarPlay · Lakeshore West") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.lakeshoreWest,
        state: LiveActivityPreviewData.state(
            departureOffset: -8 * 60,
            arrivalOffset: 28 * 60,
            fromPlatform: "5",
            lastPassed: 0,
            attributes: LiveActivityPreviewData.lakeshoreWest,
            stopCodes: ["UN", "EX", "PO", "CL", "AL"]
        )
    )
    .frame(width: carPlayDashboardPreviewSize.width, height: carPlayDashboardPreviewSize.height)
}

#Preview("CarPlay · Arrived") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: -55 * 60,
            arrivalOffset: -2 * 60,
            toPlatform: "1",
            isInMotion: false,
            atCode: "BR",
            atName: "Brampton",
            lastPassed: 3
        )
    )
    .frame(width: carPlayDashboardPreviewSize.width, height: carPlayDashboardPreviewSize.height)
}

#Preview("CarPlay · Leave reminder") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.reminderState(
            departureOffset: 18 * 60,
            arrivalOffset: 65 * 60,
            fromPlatform: "13"
        )
    )
    .frame(width: carPlayDashboardPreviewSize.width, height: carPlayDashboardPreviewSize.height)
}

#Preview("Watch · Next stop") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: -10 * 60,
            arrivalOffset: 40 * 60,
            lastPassed: 0
        )
    )
    .frame(width: 184, height: 72)
}

#Preview("Watch · Boarding") {
    TripLiveActivitySmallFamilyView(
        attributes: LiveActivityPreviewData.attributes,
        state: LiveActivityPreviewData.state(
            departureOffset: 5 * 60,
            arrivalOffset: 52 * 60,
            statusLabel: "Boarding",
            fromPlatform: "13",
            isInMotion: false,
            atCode: "UN",
            atName: "Union Station",
            lastPassed: -1
        )
    )
    .frame(width: 184, height: 72)
}
#endif

#if DEBUG
private enum BusJourneyPreviewData {
    static func make(transfer: Bool = false) -> (TripReminderActivityAttributes, TripReminderActivityAttributes.ContentState) {
        let now = Date()
        let first = TripLiveActivityJourneyLeg(route: "15", mode: "bus", colorHex: "98002E",
            stopCodes: ["02617", "02616", "02614", "02612", "02609", "02608", "00310"],
            stopNames: ["Brantford Bus Terminal", "Colborne St. E. @ Park Ave.", "Colborne St. E. @ James Ave.",
                        "Colborne St. E. @ Puleston St.", "Colborne St. E. @ Wayne Gretzky Pkwy.", "Colborne St. E. @ Garden Ave.", "McMaster University"],
            stopTimes: (0..<7).map { now.addingTimeInterval(Double($0 * 180) - (transfer ? 1200 : 30)) })
        let second = TripLiveActivityJourneyLeg(route: "47D", mode: "bus",
            colorHex: "A21984", stopCodes: ["00310", "02778", "00132"],
            stopNames: ["McMaster University", "Dundas St. @ Hwy. 407 Park & Ride", "Square One"],
            stopTimes: [now.addingTimeInterval(transfer ? 60 : 1200), now.addingTimeInterval(1500), now.addingTimeInterval(1800)])
        let legs = [first, second]
        let attributes = TripReminderActivityAttributes(sessionID: "preview-bus", kind: .tracking,
            routeLabel: "Brantford → Square One", fromCode: "02617", toCode: "00132",
            fromName: "Brantford Bus Terminal", toName: "Square One", lineName: "15", lineCode: "15",
            tripNumber: "15570", fireDate: now, mode: "bus", journeyLegs: legs)
        let state = TripReminderActivityAttributes.ContentState.tracking(routeLabel: attributes.routeLabel,
            departureDate: first.departure!, arrivalDate: second.arrival!, lineName: "15", lineCode: "15",
            statusLabel: "Tracking unavailable", statusDetail: "Scheduled times", fromPlatformText: "Gate 4",
            isInMotion: nil, atStationCode: nil, atStationName: nil)
        return (attributes, state)
    }
}

#Preview("Bus · Six stops to transfer") {
    let (attributes, state) = BusJourneyPreviewData.make()
    TripLiveActivityFullView(attributes: attributes, state: state)
        .frame(width: 380, height: 160)
}

#Preview("CarPlay · Bus · riding to transfer") {
    let (attributes, state) = BusJourneyPreviewData.make()
    TripLiveActivitySmallFamilyView(attributes: attributes, state: state)
        .frame(width: 168, height: 72)
}

#Preview("Bus · Transfer to 47D") {
    let (attributes, state) = BusJourneyPreviewData.make(transfer: true)
    TripLiveActivityFullView(attributes: attributes, state: state)
        .frame(width: 380, height: 160)
}
#endif


private func liveActivityTimerText(until target: Date, now: Date) -> Text {
    Text(timerInterval: LiveActivityClockPolicy.timerInterval(until: target, now: now),
         countsDown: true, showsHours: true)
}
