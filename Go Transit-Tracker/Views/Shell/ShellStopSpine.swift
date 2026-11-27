//
//  ShellStopSpine.swift
//  Go Transit-Tracker
//
//  Compact vertical stop list revealed when a trip row is expanded (like the
//  classic UI's expandable trip card). Stops sit inside a solid route-colored rail.
//

import SwiftUI

/// Shared rail geometry for Routes and the trip itinerary.
struct ShellStopRail: View {
    static let width: CGFloat = 20
    static let columnWidth = width + 2
    static let dotDiameter: CGFloat = 12
    /// Distance from the center of an end dot to the tip of the rail.
    static let endInset = dotDiameter / 2 + 6
    static let labelSpacing: CGFloat = 12

    let fill: AnyShapeStyle
    let height: CGFloat

    var body: some View {
        Capsule()
            .fill(fill)
            .frame(width: Self.width, height: height)
    }
}

struct ShellStopItem: Identifiable {
    let id: String
    let name: String
    let time: String?
    /// Clock used to mark intermediates passed (recomputed as `now` advances).
    let stopDate: Date?
    let isEndpoint: Bool
    /// Metrolinx “passed” when available from trip stops API.
    let apiPassed: Bool
    /// Schedule exception: train runs but will not stop here.
    let isNotStopping: Bool
    /// Leg color for multi-leg journeys (the spine's `lineColor` otherwise).
    var tint: Color? = nil
    /// Same-stop change: the rail blends to the next leg's color across this dot.
    var isTransfer = false
    /// Boarding platform for this stop in a multi-leg trip detail.
    var platformText: String? = nil
    var isBusPlatform = false

    init(
        id: String,
        name: String,
        time: String?,
        stopDate: Date? = nil,
        isEndpoint: Bool,
        apiPassed: Bool = false,
        isNotStopping: Bool = false
    ) {
        self.id = id
        self.name = name
        self.time = time
        self.stopDate = stopDate
        self.isEndpoint = isEndpoint
        self.apiPassed = apiPassed
        self.isNotStopping = isNotStopping
    }
}

struct ShellStopSpine: View {
    let stops: [ShellStopItem]
    var lineColor: Color = ShellTheme.accent
    var now: Date = Date()
    var boardingDetail: AnyView? = nil
    /// When set, each stop row is tappable (e.g. trip detail opens the station).
    var onSelectStop: ((Int) -> Void)? = nil
    /// Trip details: larger text and rows that grow with Dynamic Type.
    var isProminent = false
    @State private var boardingDetailHeight: CGFloat = 0
    private let rowHeight: CGFloat = 30
    private var nameFont: Font { isProminent ? .body : .system(size: 14) }
    private var timeFont: Font { isProminent ? .callout.weight(.semibold) : .system(size: 13, weight: .semibold) }
    private var noteFont: Font { isProminent ? .footnote.weight(.semibold) : .system(size: 11, weight: .semibold) }

    var body: some View {
        if isProminent { wrappingBody } else { compactBody }
    }

    // MARK: Trip details

    /// Names wrap, so each row draws its own piece of the rail at whatever height it ends up.
    @ScaledMetric(relativeTo: .body) private var firstLineCenter: CGFloat = 11
    private let rowPadding: CGFloat = 8

    private var wrappingBody: some View {
        let progressIndex = lastStopIndexAtOrBeforeNow
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                let passed = hasPassed(stop, index: index, progressIndex: progressIndex)
                HStack(alignment: .top, spacing: ShellStopRail.labelSpacing) {
                    railPiece(index: index, stop: stop, passed: passed)
                    VStack(alignment: .leading, spacing: 0) {
                        stopLine(stop, passed: passed)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                guard let onSelectStop else { return }
                                ShellHaptics.selection()
                                onSelectStop(index)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(onSelectStop != nil ? .isButton : [])
                            .accessibilityHint(onSelectStop != nil ? "Opens station details" : "")
                        if index == 0, let boardingDetail {
                            boardingDetail.padding(.top, 12).padding(.bottom, 4)
                        }
                    }
                    .padding(.vertical, rowPadding)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func stopLine(_ stop: ShellStopItem, passed: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(GOStation.compactGlanceStationName(stop.name))
                    .accessibilityLabel(stop.name)
                    .font(nameFont.weight(passed || stop.isEndpoint ? .semibold : .regular))
                    .foregroundStyle(stopNameColor(stop: stop, passed: passed))
                    .strikethrough(stop.isNotStopping, color: ShellTheme.late.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                if let platform = stop.platformText {
                    ShellPlatformChip(platformText: platform, isBus: stop.isBusPlatform).fixedSize()
                }
                if stop.isNotStopping {
                    Text("Not stopping").font(noteFont).foregroundStyle(ShellTheme.late)
                }
            }
            Spacer(minLength: 8)
            if let time = stop.time {
                Text(time)
                    .font(timeFont)
                    .foregroundStyle(stop.isNotStopping ? ShellTheme.late.opacity(0.75) : (passed ? ShellTheme.primaryText : ShellTheme.secondaryText))
                    .strikethrough(stop.isNotStopping, color: ShellTheme.late.opacity(0.6))
                    .fixedSize()
            }
            if onSelectStop != nil {
                Image(systemName: "chevron.right")
                    .font(noteFont)
                    .foregroundStyle(ShellTheme.tertiaryText)
                    .accessibilityHidden(true)
            }
        }
    }

    /// Rail into the dot from above, the dot on the first line, rail on down to the next row.
    private func railPiece(index: Int, stop: ShellStopItem, passed: Bool) -> some View {
        let color = stop.tint ?? lineColor
        let next = index + 1 < stops.count ? (stops[index + 1].tint ?? lineColor) : color
        let isFirst = index == 0, isLast = index == stops.count - 1
        let radius = ShellStopRail.width / 2
        let capExtension = ShellStopRail.endInset - radius
        let topCap = isFirst ? capExtension : 0
        let bottomCap = isLast ? capExtension : 0
        return VStack(spacing: 0) {
            Rectangle().fill(isFirst ? Color.clear : color)
                .frame(height: max(0, rowPadding + firstLineCenter - radius - topCap))
            ZStack {
                UnevenRoundedRectangle(topLeadingRadius: isFirst ? radius : 0, bottomLeadingRadius: isLast ? radius : 0,
                                       bottomTrailingRadius: isLast ? radius : 0, topTrailingRadius: isFirst ? radius : 0)
                    .fill(color)
                railDot(stop: stop, passed: passed)
                    .padding(.top, topCap)
                    .padding(.bottom, bottomCap)
            }
            .frame(height: ShellStopRail.width + topCap + bottomCap)
            Rectangle()
                .fill(isLast ? AnyShapeStyle(Color.clear)
                      : stop.isTransfer && next != color ? AnyShapeStyle(LinearGradient(colors: [color, next], startPoint: .top, endPoint: .bottom))
                      : AnyShapeStyle(color))
                .frame(maxHeight: .infinity)
        }
        .frame(width: ShellStopRail.width)
        .frame(width: ShellStopRail.columnWidth)
    }

    // MARK: Lists

    private var compactBody: some View {
        let progressIndex = lastStopIndexAtOrBeforeNow
        let railHeight = CGFloat(max(0, stops.count - 1)) * rowHeight + 2 * ShellStopRail.endInset + boardingDetailHeight
        return ZStack(alignment: .leading) {
            ShellStopRail(fill: railFill(railHeight: railHeight), height: railHeight)
                .frame(width: ShellStopRail.columnWidth, alignment: .center)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                    let passed = hasPassed(stop, index: index, progressIndex: progressIndex)
                    HStack(alignment: .center, spacing: ShellStopRail.labelSpacing) {
                        railDot(stop: stop, passed: passed)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                        Text(GOStation.compactGlanceStationName(stop.name))
                            .accessibilityLabel(stop.name)
                            .font(nameFont.weight(passed ? .semibold : (stop.isEndpoint ? .semibold : .regular)))
                            .foregroundStyle(stopNameColor(stop: stop, passed: passed))
                            .strikethrough(stop.isNotStopping, color: ShellTheme.late.opacity(0.85))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if let platform = stop.platformText {
                            ShellPlatformChip(platformText: platform, isBus: stop.isBusPlatform)
                                .fixedSize()
                        }
                        }
                        if stop.isNotStopping {
                            Text("Not stopping")
                                .font(noteFont)
                                .foregroundStyle(ShellTheme.late)
                        }
                    }
                    Spacer(minLength: 8)
                    if let time = stop.time {
                        Text(time)
                            .font(timeFont)
                            .foregroundStyle(stop.isNotStopping ? ShellTheme.late.opacity(0.75) : (passed ? ShellTheme.primaryText : ShellTheme.secondaryText))
                            .strikethrough(stop.isNotStopping, color: ShellTheme.late.opacity(0.6))
                    }
                    if onSelectStop != nil {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ShellTheme.tertiaryText)
                            .accessibilityHidden(true)
                    }
                    }
                    .frame(minHeight: rowHeight)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard let onSelectStop else { return }
                        ShellHaptics.selection()
                        onSelectStop(index)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(onSelectStop != nil ? .isButton : [])
                    .accessibilityHint(onSelectStop != nil ? "Opens station details" : "")
                    if index == 0, let boardingDetail {
                        boardingDetail
                            .padding(.leading, ShellStopRail.columnWidth + ShellStopRail.labelSpacing)
                            .padding(.vertical, 10)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { boardingDetailHeight = $0 }
                    }
                }
            }
        }
    }

    /// One color, or for multi-leg journeys a blend between leg colors: across the
    /// dot for a same-stop change, across the gap for a walk to another stop.
    private func railFill(railHeight: CGFloat) -> AnyShapeStyle {
        guard stops.contains(where: { $0.tint != nil }), railHeight > 0 else { return AnyShapeStyle(lineColor) }
        // Match the gradient to the dot centers, including the rounded end caps.
        func y(_ index: Int) -> CGFloat {
            ShellStopRail.endInset + CGFloat(index) * rowHeight + (index > 0 ? boardingDetailHeight : 0)
        }
        func location(_ value: CGFloat) -> CGFloat { min(1, max(0, value / railHeight)) }
        var gradientStops: [Gradient.Stop] = []
        for index in stops.indices {
            let color = stops[index].tint ?? lineColor
            let next = index + 1 < stops.count ? (stops[index + 1].tint ?? lineColor) : color
            if stops[index].isTransfer, next != color {
                let half = rowHeight * 0.45
                gradientStops.append(.init(color: color, location: location(y(index) - half)))
                gradientStops.append(.init(color: next, location: location(y(index) + half)))
            } else {
                gradientStops.append(.init(color: color, location: location(y(index))))
            }
        }
        return AnyShapeStyle(LinearGradient(stops: gradientStops, startPoint: .top, endPoint: .bottom))
    }

    /// Latest stop whose clock is at or before `now` — earlier stops count as passed too.
    private var lastStopIndexAtOrBeforeNow: Int {
        stops.indices.last { index in
            guard let date = stops[index].stopDate else { return stops[index].apiPassed }
            return date <= now
        } ?? -1
    }

    private func hasPassed(_ stop: ShellStopItem, index: Int, progressIndex: Int) -> Bool {
        if stop.isNotStopping { return false }
        if stop.apiPassed { return true }
        if let stopDate = stop.stopDate, stopDate <= now { return true }
        if progressIndex >= 0, index <= progressIndex { return true }
        return false
    }

    private func stopNameColor(stop: ShellStopItem, passed: Bool) -> Color {
        if stop.isNotStopping { return ShellTheme.late }
        return passed ? ShellTheme.primaryText : ShellTheme.secondaryText
    }

    private func railDot(stop: ShellStopItem, passed: Bool) -> some View {
        return ZStack {
            Circle()
                .fill(stop.isNotStopping ? ShellTheme.late : .white)
                .frame(width: ShellStopRail.dotDiameter, height: ShellStopRail.dotDiameter)
                .overlay {
                    if passed && !stop.isNotStopping {
                        Circle()
                            .fill(stop.tint ?? lineColor)
                            .frame(width: 4, height: 4)
                    }
                }
                .overlay {
                    if stop.isNotStopping {
                        Image(systemName: "xmark")
                            .font(.system(size: 6, weight: .black))
                            .foregroundStyle(.white)
                    }
                }
        }
        .frame(width: isProminent ? ShellStopRail.width : ShellStopRail.columnWidth,
               height: isProminent ? ShellStopRail.width : rowHeight)
    }
}
