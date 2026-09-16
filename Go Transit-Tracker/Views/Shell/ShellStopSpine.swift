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

    init(
        id: String,
        name: String,
        time: String?,
        stopDate: Date? = nil,
        isEndpoint: Bool,
        apiPassed: Bool = false
    ) {
        self.id = id
        self.name = name
        self.time = time
        self.stopDate = stopDate
        self.isEndpoint = isEndpoint
        self.apiPassed = apiPassed
    }
}

struct ShellStopSpine: View {
    let stops: [ShellStopItem]
    var lineColor: Color = ShellTheme.accent
    var now: Date = Date()

    private let rowHeight: CGFloat = 30

    var body: some View {
        let progressIndex = lastStopIndexAtOrBeforeNow
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                let passed = hasPassed(stop, index: index, progressIndex: progressIndex)
                HStack(alignment: .center, spacing: 12) {
                    railDot(index: index, stop: stop, passed: passed, progressIndex: progressIndex)
                    Text(stop.name)
                        .font(.system(size: 14, weight: (stop.isEndpoint || passed) ? .semibold : .regular))
                        .foregroundStyle((stop.isEndpoint || passed) ? ShellTheme.primaryText : ShellTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 8)
                    if let time = stop.time {
                        Text(time)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(passed || stop.isEndpoint ? ShellTheme.primaryText : ShellTheme.secondaryText)
                    }
                }
                .frame(height: rowHeight)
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
        if stop.apiPassed { return true }
        if let stopDate = stop.stopDate, stopDate <= now { return true }
        if progressIndex >= 0, index <= progressIndex { return true }
        return false
    }

    private func railDot(index: Int, stop: ShellStopItem, passed: Bool, progressIndex: Int) -> some View {
        let filled = stop.isEndpoint || passed
        let railBelow = index < stops.count - 1 && passed
        let railAbove = index > 0 && hasPassed(stops[index - 1], index: index - 1, progressIndex: progressIndex)
        return ZStack {
            // Each stop owns the half of the rail above and below its centre.
            // Fixed segment lengths meet precisely at row boundaries; flexible
            // `maxHeight` segments can otherwise collapse inside the row.
            if index > 0 {
                Rectangle()
                    .fill(lineColor.opacity(railAbove ? 0.85 : 0.35))
                    .frame(width: 2)
                    .frame(height: rowHeight / 2)
                    .offset(y: -rowHeight / 4)
            }
            if index < stops.count - 1 {
                Rectangle()
                    .fill(lineColor.opacity(railBelow ? 0.85 : 0.35))
                    .frame(width: 2)
                    .frame(height: rowHeight / 2)
                    .offset(y: rowHeight / 4)
            }
            Circle()
                .fill(filled ? lineColor : ShellTheme.sheetBackground)
                .frame(width: filled ? 11 : 7, height: filled ? 11 : 7)
                .overlay { Circle().stroke(lineColor, lineWidth: 2) }
        }
        .frame(width: 16, height: rowHeight)
    }
}
