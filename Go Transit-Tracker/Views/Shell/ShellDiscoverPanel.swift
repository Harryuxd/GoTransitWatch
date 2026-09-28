//
//  ShellDiscoverPanel.swift
//  Go Transit-Tracker
//
//  Optional discover blocks (popular lines, stations, get-started shortcut).
//  Home embeds lines/stations directly; this composes the same pieces elsewhere.
//

import SwiftUI

struct ShellDiscoverPanel: View {
    var onApplyRoute: ((GOStation, GOStation) -> Void)?
    var onSelectFromStation: ((GOStation) -> Void)?
    var currentFromStopCode: String?
    var selectedLineCode: String?

    var showsSearchShortcut: Bool = false
    var includesPopularLines: Bool = true
    var includesPopularStations: Bool = true

    @EnvironmentObject private var navigation: AppShellNavigationModel

    var body: some View {
        Group {
            if showsSearchShortcut {
                Section {
                    Button {
                        navigation.isPresentingSearchTab = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(ShellTheme.primaryText)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Search trains")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(ShellTheme.primaryText)
                                Text("Pick stations or browse popular routes")
                                    .font(.system(size: 12))
                                    .foregroundStyle(ShellTheme.secondaryText)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ShellTheme.tertiaryText)
                        }
                        .padding(.horizontal, ShellTheme.horizontalPadding)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    .shellScheduleListRowChrome()
                    .listRowSeparator(.hidden)
                } header: {
                    discoverSectionHeader("GET STARTED")
                }
            }

            if includesPopularLines {
                Section {
                    ShellPopularLinesStrip(
                        selectedLineCode: selectedLineCode,
                        onApplyRoute: onApplyRoute
                    )
                    .shellScheduleListRowChrome()
                    .listRowSeparator(.hidden)
                } header: {
                    discoverSectionHeader("TRAIN LINES")
                }
            }

            if includesPopularStations {
                Section {
                    ShellPopularStationsStrip(
                        currentFromStopCode: currentFromStopCode,
                        onSelect: { applyPopularStation($0) }
                    )
                    .shellScheduleListRowChrome()
                    .listRowSeparator(.hidden)
                } header: {
                    discoverSectionHeader("POPULAR STATIONS")
                }
            }
        }
    }

    private func applyPopularStation(_ station: GOStation) {
        if station.stopCode == currentFromStopCode { return }
        ShellHaptics.selection()
        onSelectFromStation?(station)
    }

    private func discoverSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .tracking(ShellTheme.sectionLabelTracking)
            .foregroundStyle(ShellTheme.tertiaryText)
            .textCase(nil)
            .padding(.top, 8)
            .padding(.bottom, 4)
    }
}

struct ShellPopularLinesStrip: View {
    var selectedLineCode: String?
    var onApplyRoute: ((GOStation, GOStation) -> Void)?

    private static let unselectedFill = ShellTheme.fieldBackground

    private func isSelected(_ code: String) -> Bool {
        guard let selectedLineCode else { return false }
        let normalized = selectedLineCode.uppercased() == "GT" ? "KI" : selectedLineCode.uppercased()
        return normalized == code.uppercased()
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ShellRouteSearch.popularLineCodes, id: \.self) { code in
                    if let line = GOLine.find(code: code) {
                        lineChip(line: line, code: code)
                    }
                }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 8)
        }
    }

    private func lineChip(line: GOLine, code: String) -> some View {
        let selected = isSelected(code)
        return Button {
            ShellHaptics.selection()
            let pair = ShellRouteSearch.routeForPopularLine(code)
            onApplyRoute?(pair.from, pair.to)
        } label: {
            HStack(spacing: 6) {
                Text(line.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                }
            }
            .foregroundStyle(selected ? Color.white : ShellTheme.secondaryText)
            // Selected chip uses the saturated GO line color as its fill, so white reads on both themes.
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? line.displayColor : Self.unselectedFill)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(line.name) line")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
