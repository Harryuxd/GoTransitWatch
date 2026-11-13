import SwiftUI

//
//  OnboardingFavouritesPage.swift
//  Go Transit-Tracker
//
//  Lets the rider pick favourite GO lines and stations during onboarding. Choices
//  persist to AppSettings (favoriteLineCodes / favoriteStationCodes) and drive
//  favourite-based service-alert notifications (see FavouriteAlertNotifier).
//
//  Stations are grouped under the line(s) that serve them, A to Z, so riders who
//  don't know their line name can still find it from their station.
//

struct OnboardingFavouritesPage: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var stationCatalog: StationCatalog

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var query = ""

    private var isPad: Bool { usesWideShellLayout(horizontalSizeClass) }

    private static let upExpressLine = GOLine(code: "UP", name: "UP Express", color: "#0075D2", shortName: "UP")
    /// The rail catalog tags UP Express stops with their GO line only; Pearson isn't a GO stop.
    private static let upExpressStopCodes: Set<String> = ["UN", "BL", "WE"]

    private let lines: [GOLine] = GOLine.all + [upExpressLine]

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Every station served by `line`, ignoring the search query.
    private func allStations(on line: GOLine) -> [GOStation] {
        stationCatalog.stations.filter { station in
            line.code == Self.upExpressLine.code
                ? Self.upExpressStopCodes.contains(station.stopCode)
                : station.lines.contains(line.code)
        }
    }

    /// Following a line follows all of its stations; unfollowing it drops the stations no
    /// other followed line still serves (so shared stops like Union stay selected).
    private func toggleLine(_ line: GOLine) {
        let wasSelected = settings.isFavoriteLine(line.code)
        settings.toggleFavoriteLine(line.code)
        let lineStations = allStations(on: line)
        if wasSelected {
            let otherLines = lines.filter { $0.code != line.code && settings.isFavoriteLine($0.code) }
            let stillServed = Set(otherLines.flatMap { allStations(on: $0).map(\.stopCode) })
            for station in lineStations
            where settings.isFavoriteStation(station.stopCode) && !stillServed.contains(station.stopCode) {
                settings.toggleFavoriteStation(station.stopCode)
            }
        } else {
            for station in lineStations where !settings.isFavoriteStation(station.stopCode) {
                settings.toggleFavoriteStation(station.stopCode)
            }
        }
    }

    private func stations(on line: GOLine) -> [GOStation] {
        allStations(on: line)
            .filter { station in
                trimmedQuery.isEmpty
                    || SearchText.matches(station.name, query: trimmedQuery)
                    || station.stopCode.localizedCaseInsensitiveContains(trimmedQuery)
            }
            .sorted { $0.contextMenuName.localizedStandardCompare($1.contextMenuName) == .orderedAscending }
    }

    private func lineMatchesQuery(_ line: GOLine) -> Bool {
        trimmedQuery.isEmpty || SearchText.matches(line.name, query: trimmedQuery)
    }

    /// Matching feather at the top and bottom of the scrolling list.
    static let edgeFade: CGFloat = 28

    var body: some View {
        let sections = lines.compactMap { line -> (line: GOLine, stations: [GOStation])? in
            let matches = stations(on: line)
            guard lineMatchesQuery(line) || !matches.isEmpty else { return nil }
            return (line, matches)
        }

        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header

                searchField

                if sections.isEmpty {
                    Text("No stations match \u{201C}\(trimmedQuery)\u{201D}")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.paper.opacity(0.55))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                } else {
                    ForEach(sections, id: \.line.code) { section in
                        lineSection(section.line, stations: section.stations)
                    }
                }
            }
            .padding(.horizontal, 24)
            // At rest the header sits below the top fade.
            .padding(.top, Self.edgeFade + 4)
            .padding(.bottom, Self.edgeFade)
            .frame(maxWidth: isPad ? 720 : .infinity)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.edgeFade)
                Color.black
                LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.edgeFade)
            }
        }
        .background(Color.clear)
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image("GO_Transit_white")
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: 34)
                .foregroundStyle(Color("TransitGreen"))
                .accessibilityHidden(true)
                .padding(.bottom, 4)

            Text("Your stations & lines")
                .font(.system(size: isPad ? 36 : 28, weight: .bold, design: .rounded))
                .foregroundStyle(Color.paper)
                .multilineTextAlignment(.center)

            Text("Get delay alerts for what you ride. Each station sits under the lines that stop there.")
                .font(.system(size: isPad ? 18 : 15, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.7))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.5))

            TextField("", text: $query, prompt: Text("Find your station").foregroundColor(Color.paper.opacity(0.45)))
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.paper.opacity(0.4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.paper.opacity(0.06))
        )
    }

    // MARK: - Line sections

    private func lineSection(_ line: GOLine, stations: [GOStation]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            lineHeader(line)
            chipRows(for: line, stations: stations)
        }
    }

    /// Tapping the header (checkbox, badge or name) follows the whole line.
    private func lineHeader(_ line: GOLine) -> some View {
        let selected = settings.isFavoriteLine(line.code)
        // The UP Express badge is already the wordmark, so it stands alone at title size.
        let isUPExpress = line.code == Self.upExpressLine.code
        return Button {
            ShellHaptics.selection()
            withAnimation(.snappy(duration: 0.2)) {
                toggleLine(line)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(selected ? line.displayColor : Color.paper.opacity(0.3))
                    .contentTransition(.symbolEffect(.replace))
                GOLineBadge(lineCode: line.code, logoHeight: isUPExpress ? 24 : 16, fontSize: 15)
                if !isUPExpress {
                    Text(line.name)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.paper)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Whole \(line.name) line")
        .accessibilityAddTraits(selected ? [.isHeader, .isSelected] : .isHeader)
    }

    /// Sideways-scrolling rows. Each row is a consecutive A to Z run (top row first),
    /// so every row reads left to right in order.
    private func chipRows(for line: GOLine, stations: [GOStation]) -> some View {
        let rowCount = min(stations.count, stations.count > 10 ? 3 : 2)
        let perRow = rowCount > 0 ? Int((Double(stations.count) / Double(rowCount)).rounded(.up)) : 0
        let rows = stride(from: 0, to: stations.count, by: max(perRow, 1)).map {
            Array(stations[$0..<min($0 + perRow, stations.count)])
        }

        return ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rows.indices, id: \.self) { row in
                    HStack(spacing: 8) {
                        ForEach(rows[row], id: \.stopCode) { station in
                            OnboardingFavouriteChip(
                                title: station.contextMenuName,
                                color: line.displayColor,
                                selected: settings.isFavoriteStation(station.stopCode)
                            ) {
                                settings.toggleFavoriteStation(station.stopCode)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
        }
        .scrollIndicators(.hidden)
        // Bleed to the screen edges like the rest of the page's 24pt gutter.
        .padding(.horizontal, -24)
    }
}

/// Favourite pick chip: bordered when off, filled with the line colour when on.
private struct OnboardingFavouriteChip: View {
    let title: String
    let color: Color
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            ShellHaptics.selection()
            withAnimation(.snappy(duration: 0.2)) {
                action()
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                }
            }
            .foregroundStyle(selected ? Color.white : Color.paper)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Capsule().fill(selected ? color : Color.clear))
            .overlay(Capsule().strokeBorder(selected ? color : Color.paper.opacity(0.18), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
