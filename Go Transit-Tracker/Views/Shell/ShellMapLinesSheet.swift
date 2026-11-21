//
//  ShellMapLinesSheet.swift
//  Go Transit-Tracker
//
//  Line picker for the persistent V2 map. Riders switch between "My Trips
//  lines" (only what they ride) and "All lines" (whole GO network), or toggle
//  individual lines (which drops into a custom selection).
//

import SwiftUI

struct ShellMapLinesSheet: View {
    @ObservedObject var controller: ShellMapController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    modeRow(
                        title: "My Trips lines",
                        subtitle: "Only the lines you ride",
                        icon: "train.side.front.car",
                        mode: .myTrains
                    )
                    modeRow(
                        title: "All lines",
                        subtitle: "The whole GO network",
                        icon: "map",
                        mode: .all
                    )
                }

                Section("LINES") {
                    ForEach(GOLine.all, id: \.code) { line in
                        Button { controller.toggleLine(line.code) } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(line.displayColor)
                                    .frame(width: 12, height: 12)
                                Text(line.name)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(ShellTheme.primaryText)
                                Spacer()
                                if controller.visibleLineCodes.contains(line.code) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(ShellTheme.accent)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ShellTheme.sheetBackground)
            .navigationTitle("Map Lines")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .fontWeight(.semibold)
                        .tint(ShellTheme.accent)
                }
            }
        }
        .fontDesign(.rounded)
    }

    private func modeRow(title: String, subtitle: String, icon: String, mode: ShellMapLineMode) -> some View {
        Button { controller.lineMode = mode } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ShellTheme.accent)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                    Text(LocalizedStringKey(subtitle))
                        .font(.system(size: 12))
                        .foregroundStyle(ShellTheme.secondaryText)
                }
                Spacer()
                if controller.lineMode == mode {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(ShellTheme.accent)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
