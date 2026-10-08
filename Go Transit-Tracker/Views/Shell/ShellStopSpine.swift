//
//  ShellStopSpine.swift
//  Go Transit-Tracker
//
//  Compact vertical stop list revealed when a trip row is expanded (like the
//  classic UI's expandable trip card). Endpoints get filled dots + times;
//  intermediate stops are hollow dots connected by a hairline rail.
//

import SwiftUI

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
    @State private var boardingDetailHeight: CGFloat = 0

    private let rowHeight: CGFloat = 30

    var body: some View {
        let progressIndex = lastStopIndexAtOrBeforeNow
        let railHeight = max(14, CGFloat(max(0, stops.count - 1)) * rowHeight + 14 + boardingDetailHeight)
        ZStack(alignment: .leading) {
            Capsule()
                .fill(lineColor)
                .frame(width: 14, height: railHeight)
                .frame(width: 16, alignment: .center)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                    let passed = hasPassed(stop, index: index, progressIndex: progressIndex)
                    HStack(alignment: .center, spacing: 12) {
                        railDot(stop: stop, passed: passed)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(GOStation.compactGlanceStationName(stop.name))
                            .accessibilityLabel(stop.name)
                            .font(.system(size: 14, weight: passed ? .semibold : (stop.isEndpoint ? .semibold : .regular)))
                            .foregroundStyle(stopNameColor(stop: stop, passed: passed))
                            .strikethrough(stop.isNotStopping, color: ShellTheme.late.opacity(0.85))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if stop.isNotStopping {
                            Text("Not stopping")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ShellTheme.late)
                        }
                    }
                    Spacer(minLength: 8)
                    if let time = stop.time {
                        Text(time)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(stop.isNotStopping ? ShellTheme.late.opacity(0.75) : (passed ? ShellTheme.primaryText : ShellTheme.secondaryText))
                            .strikethrough(stop.isNotStopping, color: ShellTheme.late.opacity(0.6))
                    }
                    }
                    .frame(minHeight: rowHeight)
                    if index == 0, let boardingDetail {
                        boardingDetail
                            .padding(.leading, 28)
                            .padding(.vertical, 10)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { boardingDetailHeight = $0 }
                    }
                }
            }
        }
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
                .frame(width: 10, height: 10)
                .overlay {
                    if passed && !stop.isNotStopping {
                        Circle()
                            .fill(lineColor)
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
        .frame(width: 16, height: rowHeight)
    }
}
