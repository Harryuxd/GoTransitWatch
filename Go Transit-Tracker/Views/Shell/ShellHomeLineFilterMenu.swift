//
//  ShellHomeLineFilterMenu.swift
//  Go Transit-Tracker
//
//  Home line scope: “All lines” (default) or one GO corridor. Scopes From/To menus.
//

import SwiftUI

struct ShellHomeLineFilterMenu: View, Equatable {
    private static let allLinesTag = "ALL"

    let selectedLineCode: String?
    let onSelectAll: () -> Void
    let onSelectLine: (GOLine) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.selectedLineCode == rhs.selectedLineCode
    }

    private var selectedLine: GOLine? {
        GOLine.find(code: selectedLineCode)
    }

    private var lineLabel: String {
        selectedLine?.name ?? "All lines"
    }

    var body: some View {
        Menu {
            Picker("", selection: Binding(
                get: { selectedLineCode ?? Self.allLinesTag },
                set: { newValue in
                    if newValue == Self.allLinesTag {
                        onSelectAll()
                    } else if let line = GOLine.find(code: newValue) {
                        onSelectLine(line)
                    }
                }
            )) {
                Text("All lines").tag(Self.allLinesTag)
                ForEach(GOLine.all, id: \.code) { line in
                    Text(line.name).tag(line.code)
                }
            }
            .labelsHidden()
        } label: {
            HStack(spacing: 8) {
                if let selectedLineCode {
                    GOLineBadge(lineCode: selectedLineCode, logoHeight: 12, fontSize: 12)
                }
                Text(lineLabel)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1) }
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Train line")
        .accessibilityValue(lineLabel)
    }
}
