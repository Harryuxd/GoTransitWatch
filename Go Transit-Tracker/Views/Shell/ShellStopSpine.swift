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
    let isEndpoint: Bool
}

struct ShellStopSpine: View {
    let stops: [ShellStopItem]
    var lineColor: Color = ShellTheme.accent

    private let rowHeight: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                HStack(alignment: .center, spacing: 12) {
                    railDot(index: index, isEndpoint: stop.isEndpoint)
                    Text(stop.name)
                        .font(.system(size: 14, weight: stop.isEndpoint ? .semibold : .regular))
                        .foregroundStyle(stop.isEndpoint ? ShellTheme.primaryText : ShellTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 8)
                    if let time = stop.time {
                        Text(time)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ShellTheme.primaryText)
                    }
                }
                .frame(height: rowHeight)
            }
        }
    }

    private func railDot(index: Int, isEndpoint: Bool) -> some View {
        ZStack {
            // Each stop owns the half of the rail above and below its centre.
            // Fixed segment lengths meet precisely at row boundaries; flexible
            // `maxHeight` segments can otherwise collapse inside the row.
            if index > 0 {
                Rectangle()
                    .fill(lineColor.opacity(0.35))
                    .frame(width: 2)
                    .frame(height: rowHeight / 2)
                    .offset(y: -rowHeight / 4)
            }
            if index < stops.count - 1 {
                Rectangle()
                    .fill(lineColor.opacity(0.35))
                    .frame(width: 2)
                    .frame(height: rowHeight / 2)
                    .offset(y: rowHeight / 4)
            }
            Circle()
                .fill(isEndpoint ? lineColor : ShellTheme.sheetBackground)
                .frame(width: isEndpoint ? 11 : 7, height: isEndpoint ? 11 : 7)
                .overlay { Circle().stroke(lineColor, lineWidth: 2) }
        }
        .frame(width: 16, height: rowHeight)
    }
}
