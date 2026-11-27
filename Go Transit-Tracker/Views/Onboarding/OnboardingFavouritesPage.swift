import PostHog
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
    /// Side safe-area insets (iPhone Duo's status column). The page spans them; its
    /// content keeps clear of them, except the chip rows, which scroll out to the edge.
    var sideInsets = EdgeInsets()
    @State private var query = ""
    /// Each line's stations, A to Z, built once per catalog change. Filtering and
    /// sorting the whole catalog per line used to run on every keystroke and tap.
    @State private var sortedStationsByLine: [String: [GOStation]] = [:]
    @State private var sortedForCatalogCount = -1

    private var isPad: Bool { usesWideShellLayout(horizontalSizeClass) }

    private static let upExpressLine = GOLine(code: "UP", name: "UP Express", color: "#0075D2", shortName: "UP")
    /// The rail catalog tags UP Express stops with their GO line only; Pearson isn't a GO stop.
    private static let upExpressStopCodes: Set<String> = ["UN", "BL", "WE"]

    private let lines: [GOLine] = GOLine.all + [upExpressLine]

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Every line meets at Union, so it gets its own section instead of a chip under
    /// each line (picking it under Kitchener used to light it up under Barrie too).
    private static let unionCode = GOStation.union.stopCode.uppercased()

    /// Every station served by `line` except Union, ignoring the search query.
    private func allStations(on line: GOLine) -> [GOStation] {
        stationCatalog.stations.filter { station in
            guard station.stopCode.uppercased() != Self.unionCode else { return false }
            return line.code == Self.upExpressLine.code
                ? Self.upExpressStopCodes.contains(station.stopCode)
                : station.lines.contains(line.code)
        }
    }

    private var lineStationCodes: [String: Set<String>] {
        sortedStationsByLine.mapValues { Set($0.map { $0.stopCode.uppercased() }) }
    }

    /// Selects every station on a line that isn't fully picked, or clears a fully picked
    /// line (keeping stops another fully picked line still serves). Line favourites
    /// then follow the stations, so a line completed by another (UP via Kitchener) ticks too.
    private func toggleLine(_ line: GOLine) {
        let updated = OnboardingLineSelection.toggling(
            line.code, lineStations: lineStationCodes, favourites: Set(settings.favoriteStationCodes)
        )
        applyStationFavourites(updated)
    }

    private func toggleStation(_ code: String) {
        var updated = Set(settings.favoriteStationCodes)
        let norm = code.uppercased()
        if updated.contains(norm) { updated.remove(norm) } else { updated.insert(norm) }
        applyStationFavourites(updated)
    }

    /// Writes the new station picks (keeping existing order) and syncs line favourites.
    private func applyStationFavourites(_ updated: Set<String>) {
        let kept = settings.favoriteStationCodes.filter(updated.contains)
        let added = updated.subtracting(kept).sorted()
        settings.favoriteStationCodes = kept + added
        syncLineFavourites()
    }

    /// A line is followed exactly when all of its stations are picked.
    private func syncLineFavourites() {
        let stationsByLine = lineStationCodes
        let favourites = Set(settings.favoriteStationCodes)
        for line in lines {
            guard let codes = stationsByLine[line.code], !codes.isEmpty else { continue }
            let complete = OnboardingLineSelection.state(of: codes, favourites: favourites) == .all
            if complete != settings.isFavoriteLine(line.code) {
                settings.toggleFavoriteLine(line.code)
            }
        }
    }

    private func rebuildSortedStations() {
        let catalogCount = stationCatalog.stations.count
        guard catalogCount != sortedForCatalogCount else { return }
        var result: [String: [GOStation]] = [:]
        for line in lines {
            result[line.code] = Self.sortedAZ(allStations(on: line))
        }
        sortedStationsByLine = result
        sortedForCatalogCount = catalogCount
    }

    private static func sortedAZ(_ stations: [GOStation]) -> [GOStation] {
        stations
            .map { (name: $0.contextMenuName, station: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(\.station)
    }

    /// Search shows each matching station once, A to Z, with no line grouping.
    private var searchResults: [GOStation] {
        var seen = Set<String>()
        let candidates = [GOStation.union] + sortedStationsByLine.values.flatMap { $0 }
        let matches = candidates.filter { station in
            let code = station.stopCode.uppercased()
            guard !seen.contains(code) else { return false }
            guard SearchText.matches(station.name, query: trimmedQuery)
                || station.stopCode.localizedCaseInsensitiveContains(trimmedQuery) else { return false }
            seen.insert(code)
            return true
        }
        return Self.sortedAZ(matches)
    }

    /// Matching feather at the top and bottom of the scrolling list.
    static let edgeFade: CGFloat = 28

    var body: some View {
        let favouriteStations = Set(settings.favoriteStationCodes)

        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header

                searchField

                if !trimmedQuery.isEmpty {
                    Group {
                    let results = searchResults
                    if results.isEmpty {
                        Text("No stations match \u{201C}\(trimmedQuery)\u{201D}")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.paper.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .padding(.top, 8)
                    } else {
                        WrappingChipLayout {
                            ForEach(results, id: \.stopCode) { station in
                                OnboardingFavouriteChip(
                                    title: station.contextMenuName,
                                    color: Color("TransitGreen"),
                                    selected: favouriteStations.contains(station.stopCode.uppercased())
                                ) {
                                    toggleStation(station.stopCode)
                                }
                            }
                        }
                    }
                    }
                    .postHogMask()
                } else {
                    // Wider than the chip rows' own spacing so each line reads as its
                    // own group, even with the chips' floating shadows between them.
                    LazyVStack(alignment: .leading, spacing: 44) {
                        ForEach(lines, id: \.code) { line in
                            lineSection(line, stations: sortedStationsByLine[line.code] ?? [], favourites: favouriteStations)
                        }
                        unionSection(favourites: favouriteStations)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.leading, sideInsets.leading)
            .padding(.trailing, sideInsets.trailing)
            // At rest the header sits below the top fade.
            .padding(.top, Self.edgeFade + 4)
            .padding(.bottom, Self.edgeFade)
            .frame(maxWidth: isPad ? 720 : .infinity)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .onAppear(perform: rebuildSortedStations)
        .onReceive(NotificationCenter.default.publisher(for: StationCatalog.didUpdateNotification)) { _ in
            sortedForCatalogCount = -1
            rebuildSortedStations()
        }
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.edgeFade)
                Color.black
                LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.edgeFade)
            }
        }
        // The list spans the side safe area (supplied as `sideInsets`, padded above).
        .ignoresSafeArea(.container, edges: .horizontal)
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

            Text("Select your stations and lines", comment: "Onboarding: title of the step where riders pick the GO stations and lines they use.")
                .font(.system(size: isPad ? 36 : 28, weight: .bold, design: .rounded))
                .foregroundStyle(Color.paper)
                .multilineTextAlignment(.center)

            Text("Get notified when your trains are delayed.", comment: "Onboarding: subtitle under \"Select your stations and lines\"; the picks drive delay notifications.")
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
                .foregroundStyle(Color.paper.opacity(0.6))

            TextField("", text: $query, prompt: Text("Find your station").foregroundColor(Color.paper.opacity(0.7)))
                .postHogMask()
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

    // MARK: - Union

    private func unionSection(favourites: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Union Station")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper)
                    .accessibilityAddTraits(.isHeader)
                Text("Every line stops here")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.7))
            }
            OnboardingFavouriteChip(
                title: GOStation.union.contextMenuName,
                color: Color("TransitGreen"),
                selected: favourites.contains(Self.unionCode)
            ) {
                toggleStation(Self.unionCode)
            }
        }
    }

    // MARK: - Line sections

    @ViewBuilder
    private func lineSection(_ line: GOLine, stations: [GOStation], favourites: Set<String>) -> some View {
        if !stations.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                lineHeader(line, stations: stations, favourites: favourites)
                chipRows(for: line, stations: stations, favourites: favourites)
            }
        }
    }

    /// Tapping the header (checkbox, badge or name) picks or clears the whole line.
    /// The checkbox shows a dash when only some of the line's stations are picked.
    private func lineHeader(_ line: GOLine, stations: [GOStation], favourites: Set<String>) -> some View {
        let codes = Set(stations.map { $0.stopCode.uppercased() })
        let state = OnboardingLineSelection.state(of: codes, favourites: favourites)
        let pickedCount = codes.intersection(favourites).count
        // The UP Express badge is already the wordmark, so it stands alone at title size.
        let isUPExpress = line.code == Self.upExpressLine.code
        return Button {
            ShellHaptics.selection()
            withAnimation(.snappy(duration: 0.2)) {
                toggleLine(line)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: state.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(state == .none ? Color.paper.opacity(0.45) : line.displayColor)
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
        .accessibilityValue("\(pickedCount) of \(codes.count) stations selected")
        .accessibilityAddTraits(state == .all ? [.isHeader, .isSelected] : .isHeader)
    }

    /// Sideways-scrolling rows. Each row is a consecutive A to Z run (top row first),
    /// so every row reads left to right in order.
    private func chipRows(for line: GOLine, stations: [GOStation], favourites: Set<String>) -> some View {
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
                                selected: favourites.contains(station.stopCode.uppercased())
                            ) {
                                toggleStation(station.stopCode)
                            }
                        }
                    }
                }
            }
            .padding(.leading, 24 + sideInsets.leading)
            .padding(.trailing, 24 + sideInsets.trailing)
        }
        .scrollIndicators(.hidden)
        // Bleed to the screen edges past the 24pt gutter and, on iPhone Duo, under the
        // status column to the edge of the display.
        .padding(.leading, -24 - sideInsets.leading)
        .padding(.trailing, -24 - sideInsets.trailing)
        // Keep the floating chips' shadows from being cut off above and below each row.
        .scrollClipDisabled()
    }
}

/// Favourite pick chip: a white capsule floating on a soft shadow when off; when on,
/// filled with the line colour and pressed into the page with an inner shadow.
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
            .frame(minHeight: 44)
            .background {
                if selected {
                    Capsule()
                        .fill(
                            color
                                .shadow(.inner(color: .black.opacity(0.35), radius: 3, x: 0, y: 2))
                        )
                } else {
                    Capsule()
                        .fill(Color(uiColor: .systemBackground))
                        .shadow(color: .black.opacity(0.10), radius: 6, x: 0, y: 2)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Whether none, some or all of a line's stations are picked in onboarding.
enum OnboardingLineSelection: Equatable {
    case none, partial, all

    var symbolName: String {
        switch self {
        case .none: return "circle"
        case .partial: return "minus.circle.fill"
        case .all: return "checkmark.circle.fill"
        }
    }

    static func state(of lineStations: Set<String>, favourites: Set<String>) -> Self {
        let picked = lineStations.intersection(favourites).count
        if lineStations.isEmpty || picked == 0 { return .none }
        return picked == lineStations.count ? .all : .partial
    }

    /// The station picks after tapping `line`'s header: a line that isn't fully picked
    /// gets every station; a fully picked line is cleared, except stops that another
    /// fully picked line still serves.
    static func toggling(_ line: String, lineStations: [String: Set<String>], favourites: Set<String>) -> Set<String> {
        let codes = lineStations[line] ?? []
        guard state(of: codes, favourites: favourites) == .all else {
            return favourites.union(codes)
        }
        let stillServed = lineStations
            .filter { $0.key != line && state(of: $0.value, favourites: favourites) == .all }
            .values
            .reduce(into: Set<String>()) { $0.formUnion($1) }
        return favourites.subtracting(codes.subtracting(stillServed))
    }
}
