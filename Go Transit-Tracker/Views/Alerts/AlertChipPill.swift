//
//  AlertChipPill.swift
//  Go Transit-Tracker
//
//  Coloured train line badge and station chip for alert lists and alert sheets.
//

import SwiftUI

struct AlertChipPill: View {
    let label: String
    var isDarkBackground: Bool = true

    private var matchedLine: GOLine? {
        GOLine.match(text: label)
    }

    var body: some View {
        if let line = matchedLine {
            linePill(line: line)
        } else {
            stationPill
        }
    }

    private func linePill(line: GOLine) -> some View {
        HStack(spacing: 5) {
            if line.code == "UP" {
                ShellUPExpressLogo(height: 11, tint: line.displayColor)
            } else {
                Image("GO_Transit_white")
                    .renderingMode(.template)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 10)
                    .foregroundStyle(line.displayColor)
            }

            Text(line.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(line.displayColor)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(line.displayColor.opacity(0.15), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(line.displayColor.opacity(0.35), lineWidth: 1)
        )
    }

    private var stationPill: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(isDarkBackground ? Color.paper : ShellTheme.primaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isDarkBackground ? Color.paper.opacity(0.12) : ShellTheme.fieldBackground, in: Capsule())
    }
}
