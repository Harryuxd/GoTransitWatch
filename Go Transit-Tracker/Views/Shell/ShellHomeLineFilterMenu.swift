//
//  ShellHomeLineFilterMenu.swift
//  Go Transit-Tracker
//
//  Home line scope: “All lines” (default) or one GO corridor. Scopes From/To menus.
//  Native contextual menu with coloured GO line circles — the circles are
//  pre-rendered `UIImage`s (via `RouteMenuBadgeRenderer`, shared with the Search
//  Add Route flow) because native `Menu` rows force live SwiftUI shapes / template
//  SF Symbols to a monochrome tint and would otherwise drop the line colours.
//

import SwiftUI

struct ShellHomeLineFilterMenu: View, Equatable {
    let selectedLineCode: String?
    var allowsCompactLabel = false
    let onSelectAll: () -> Void
    let onSelectLine: (GOLine) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.selectedLineCode == rhs.selectedLineCode && lhs.allowsCompactLabel == rhs.allowsCompactLabel
    }

    private var selectedLine: GOLine? {
        GOLine.find(code: selectedLineCode)
    }

    private var lineLabel: String {
        selectedLine?.name ?? "All lines"
    }

    var body: some View {
        Menu {
            Section("Train Lines") {
                Button {
                    onSelectAll()
                } label: {
                    Label {
                        if selectedLineCode == nil {
                            Text("✓  All lines").bold()
                        } else {
                            Text("All lines")
                        }
                    } icon: {
                        Image(systemName: "circle.grid.2x2")
                    }
                }

                ForEach(GOLine.all, id: \.code) { line in
                    let isSelected = selectedLineCode?.uppercased() == line.code.uppercased()
                    Button {
                        onSelectLine(line)
                    } label: {
                        Label {
                            if isSelected {
                                Text("✓  \(line.name)").bold()
                            } else {
                                Text(line.name)
                            }
                        } icon: {
                            Image(uiImage: RouteMenuBadgeRenderer.trainIcon(forLineCode: line.code))
                        }
                    }
                }
            }
        } label: {
            ViewThatFits(in: .horizontal) {
                selectorLabel(showName: true)
                if allowsCompactLabel, selectedLine != nil {
                    selectorLabel(showName: false)
                }
            }
            .fixedSize(horizontal: !allowsCompactLabel, vertical: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Train line")
        .accessibilityValue(lineLabel)
    }

    private func selectorLabel(showName: Bool) -> some View {
        HStack(spacing: 8) {
            if let selectedLine {
                GOLineBadge(lineCode: selectedLine.code, logoHeight: 13, fontSize: 13)
            }
            if showName {
                Text(lineLabel)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1) }
        .fixedSize(horizontal: true, vertical: false)
    }

}
