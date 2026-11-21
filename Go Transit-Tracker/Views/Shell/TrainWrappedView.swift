//
//  TrainWrappedView.swift
//  Go Transit-Tracker
//
//  Rider's recap laid out like Apple Music Replay (Figma "Apple Music Replay",
//  node 763:142): top lines stand in for artists, trips for songs, stations
//  for albums, and GO line badges replace cover art. Built from
//  `TransitHistoryStore`; opens as a large sheet from the shell.
//

import SwiftUI
import Combine

struct TrainWrappedView: View {
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var history: TransitHistoryStore
    @Environment(\.displayScale) private var displayScale

    @State private var selectedYear: Int
    /// 1-based month; nil shows the whole year.
    @State private var selectedMonth: Int?
    @State private var shareImage: Image?
    /// Built once per period / history change rather than on every body pass —
    /// `TransitReplay` groups and sorts the whole ride history.
    @State private var cachedReplay: CachedReplay?
    @State private var monthsWithRides: [Int] = []
    /// Bumped whenever the history gains, loses or enriches a ride.
    @State private var historyRevision = 0

    init(year: Int) {
        self.init(year: year, history: .shared)
    }

    init(year: Int, history: TransitHistoryStore) {
        _selectedYear = State(initialValue: year)
        self.history = history
    }

    private struct CachedReplay {
        let key: ReplayKey
        let replay: TransitReplay
    }

    private struct ReplayKey: Hashable {
        let year: Int
        let month: Int?
        let revision: Int
    }

    private var replayKey: ReplayKey {
        ReplayKey(year: selectedYear, month: selectedMonth, revision: historyRevision)
    }

    private var replay: TransitReplay {
        cachedReplay?.replay ?? TransitReplay(trips: [])
    }

    private func rebuildReplay(for key: ReplayKey) {
        let trips = history.trips(in: key.year, month: key.month)
        cachedReplay = CachedReplay(key: key, replay: TransitReplay(trips: trips))
        monthsWithRides = Set(history.trips(in: key.year).map { Calendar.current.component(.month, from: $0.completedAt) })
            .sorted()
    }

    private var periodName: String {
        guard let selectedMonth else { return String(selectedYear) }
        return Calendar.current.monthSymbols[selectedMonth - 1]
    }

    var body: some View {
        let replay = replay
        let isReady = cachedReplay != nil
        ZStack {
            WrappedBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    monthTabs
                    WrappedHero(minutes: replay.totalMinutes, periodName: periodName)
                        .padding(.horizontal, WrappedMetrics.gutter)
                        .padding(.top, 56)
                        .padding(.bottom, 44)

                    if !isReady {
                        WrappedSectionsSkeleton()
                    } else if replay.isEmpty {
                        emptyState
                    } else {
                        sections(replay)
                    }
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .environment(\.colorScheme, .dark)
        .animation(.smooth(duration: 0.3), value: selectedMonth)
        .animation(.smooth(duration: 0.3), value: selectedYear)
        .onAppear {
            AppAnalytics.logEvent(.wrappedOpened(year: selectedYear, rideCount: history.trips(in: selectedYear).count))
        }
        .onReceive(history.$completedTrips.dropFirst()) { _ in
            historyRevision &+= 1
        }
        .task(id: replayKey) {
            let key = replayKey
            // Let the sheet (or month switch) paint before grouping the history.
            await Task.yield()
            guard !Task.isCancelled else { return }
            rebuildReplay(for: key)
        }
        .task(id: ReplayKey(year: selectedYear, month: selectedMonth, revision: 0)) {
            await history.enrichDistances(forIDs: history.trips(in: selectedYear, month: selectedMonth).map(\.id))
        }
        .task(id: cachedReplay?.key) {
            // The share card is rasterised on the main thread; do it once the
            // sheet has settled, not during its slide-up or a month switch.
            guard cachedReplay != nil else { return }
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            renderShareImage(replay)
        }
    }

    // MARK: Header (763:1283)

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Same pattern as the Routes "Today ⌄" date label.
            yearMenu

            HStack(spacing: 12) {
                Text("Wrapped")
                    .font(.system(size: 34, weight: .bold))
                    .tracking(0.39)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    if let shareImage, !replay.isEmpty {
                        ShareLink(
                            item: shareImage,
                            preview: SharePreview("My \(periodName) on GO", image: shareImage)
                        ) {
                            WrappedHeaderIcon(symbol: "square.and.arrow.up")
                        }
                        .simultaneousGesture(TapGesture().onEnded {
                            AppAnalytics.logEvent(.wrappedShareTapped(period: analyticsPeriod))
                        })
                        .accessibilityLabel("Share image")
                    }
                    Button { navigation.clearOverlays() } label: {
                        WrappedHeaderIcon(symbol: "xmark")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close Wrapped")
                }
                .padding(.trailing, -10)
            }
        }
        .padding(.horizontal, WrappedMetrics.gutter)
        .padding(.top, 24)
        .padding(.bottom, 12)
    }

    /// Years since the rider first opened the app, newest first.
    private var availableYears: [Int] {
        history.availableYears(since: EntitlementManager.shared.firstLaunchDate)
    }

    private var yearMenu: some View {
        Menu {
            Picker("Year", selection: $selectedYear) {
                ForEach(availableYears, id: \.self) { year in
                    Text(String(year)).tag(year)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(String(selectedYear))
                    .font(.system(size: 16, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(WrappedMetrics.secondaryText)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Year")
        .accessibilityValue(String(selectedYear))
        .onChange(of: selectedYear) { _, year in
            selectedMonth = nil
            AppAnalytics.logEvent(.wrappedPeriodChanged(year: year, period: "all"))
        }
    }

    // MARK: Month tabs (763:1335)

    private var monthTabs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 16) {
                monthTab(title: "All", month: nil)
                ForEach(monthsWithRides, id: \.self) { month in
                    monthTab(title: Calendar.current.shortMonthSymbols[month - 1], month: month)
                }
            }
            .padding(.vertical, 8)
        }
        .contentMargins(.horizontal, WrappedMetrics.gutter - 12, for: .scrollContent)
        .scrollIndicators(.hidden)
    }

    private func monthTab(title: String, month: Int?) -> some View {
        let isSelected = selectedMonth == month
        return Button {
            guard selectedMonth != month else { return }
            selectedMonth = month
            AppAnalytics.logEvent(.wrappedPeriodChanged(year: selectedYear, period: analyticsPeriod))
        } label: {
            Text(LocalizedStringKey(title))
                .font(.system(size: 17, weight: .semibold))
                .tracking(-0.43)
                .foregroundStyle(isSelected ? WrappedMetrics.primaryText : WrappedMetrics.dimText)
                // 40pt visual gap between tabs (Figma), split into the hit area.
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Sections

    @ViewBuilder
    private func sections(_ replay: TransitReplay) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WrappedSectionHeader(title: "Your Trips by Type")
            HStack(spacing: 12) {
                if replay.busOnlyRides > 0 { modeCount(replay.busOnlyRides, label: "Bus only", symbol: "bus.fill") }
                if replay.trainOnlyRides > 0 { modeCount(replay.trainOnlyRides, label: "Train only", symbol: "tram.fill") }
                if replay.mixedRides > 0 { modeCount(replay.mixedRides, label: "Combined", symbol: "arrow.triangle.swap") }
            }
            .padding(.horizontal, WrappedMetrics.gutter)
            .padding(.top, 14).padding(.bottom, 24)
            if !replay.topLines.isEmpty {
                WrappedSectionHeader(title: replay.routesTitle)
                carousel(spacing: 10) {
                    ForEach(Array(replay.topLines.prefix(10).enumerated()), id: \.element.id) { index, line in
                        WrappedLineCard(rank: index + 1, line: line)
                    }
                }
                .padding(.top, 14)
                .padding(.bottom, 24)
            }

            if !replay.topTrips.isEmpty {
                WrappedSectionHeader(title: "Your Top Trips")
                WrappedTripGrid(trips: Array(replay.topTrips.prefix(12)), onSelect: openRoute)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
            }

            if !replay.topStations.isEmpty {
                WrappedSectionHeader(title: replay.placesTitle)
                carousel(spacing: 10) {
                    ForEach(Array(replay.topStations.prefix(10).enumerated()), id: \.element.id) { index, station in
                        WrappedStationTile(rank: index + 1, station: station)
                    }
                }
                .padding(.top, 14)
                .padding(.bottom, 24)
            }

            if !replay.milestones.isEmpty {
                WrappedSectionHeader(title: "Your Milestones")
                carousel(spacing: 10) {
                    ForEach(replay.milestones) { milestone in
                        WrappedMilestoneCard(milestone: milestone)
                    }
                }
                .padding(.top, 14)
            }
        }
    }

    private func modeCount(_ count: Int, label: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
            Text(count.formatted()).font(.system(size: 28, weight: .bold, design: .rounded))
            Text(LocalizedStringKey(label)).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(WrappedMetrics.primaryText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(WrappedMetrics.cardFill, in: RoundedRectangle(cornerRadius: WrappedMetrics.cornerRadius))
        .accessibilityElement(children: .combine)
    }

    /// Closes Wrapped and lands on Routes with this trip's stops selected.
    /// `all`, or the lowercase month abbreviation (`jan`, `feb`, …) for analytics.
    private var analyticsPeriod: String {
        guard let selectedMonth else { return "all" }
        // Fixed English keys so PostHog values don't vary with the rider's language.
        return ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"][selectedMonth - 1]
    }

    private func openRoute(rank: Int, trip: TransitReplay.TripStat) {
        AppAnalytics.logEvent(.wrappedTripTapped(rank: rank))
        ShellHaptics.selection()
        navigation.clearOverlays()
        navigation.openRoute(fromCode: trip.fromCode, toCode: trip.toCode, settings: settings)
    }

    private func carousel<Content: View>(spacing: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: spacing) { content() }
                .scrollTargetLayout()
        }
        .contentMargins(.horizontal, WrappedMetrics.gutter, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your \(periodName) recap is waiting")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(WrappedMetrics.primaryText)
            Text("Save bus or train trips and complete rides to build your recap. Every journey adds to your routes, trips, stops, and stations.")
                .font(.system(size: 15))
                .foregroundStyle(WrappedMetrics.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(WrappedMetrics.cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, WrappedMetrics.gutter)
    }

    // MARK: Share

    @MainActor
    private func renderShareImage(_ replay: TransitReplay) {
        guard !replay.isEmpty else { shareImage = nil; return }
        let card = WrappedShareCard(year: selectedYear, periodName: periodName, replay: replay)
            .environment(\.colorScheme, .dark)
            .fontDesign(.rounded)
        let renderer = ImageRenderer(content: card)
        renderer.scale = displayScale
        shareImage = renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// Placeholder for the recap sections while the history is grouped.
private struct WrappedSectionsSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 180, height: 20)
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: WrappedMetrics.cornerRadius, style: .continuous)
                            .fill(WrappedMetrics.cardFill)
                            .frame(height: 112)
                    }
                }
                .padding(.bottom, 14)
            }
        }
        .padding(.horizontal, WrappedMetrics.gutter)
        .shimmering()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading recap")
    }
}

// MARK: - Metrics

private enum WrappedMetrics {
    static let gutter: CGFloat = 25
    static let cornerRadius: CGFloat = 14
    static let primaryText = Color.white.opacity(0.92)
    static let secondaryText = Color.white.opacity(0.7)
    static let dimText = Color.white.opacity(0.55)
    static let cardFill = Color.white.opacity(0.1)

    /// Tile colour standing in for album art: the line colour, UP blue, or the
    /// bus route's GO-assigned colour.
    static func tileColor(for lineCode: String?) -> Color {
        let code = GOLine.normalizedCode(lineCode)
        if let line = GOLine.find(code: code) { return line.displayColor }
        if code.first?.isNumber == true { return GOBusRouteColor.fill(for: code) }
        return Color("TransitGreen")
    }
}

// MARK: - Building blocks

private struct WrappedBackground: View {
    var body: some View {
        LinearGradient(
            colors: [Color("WrappedDeepGreen"), Color("MapLocationGreen"), Color("BrandGreen")],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

/// Bare header glyph (share / close) — no fill, 44pt hit target.
private struct WrappedHeaderIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(WrappedMetrics.primaryText)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

/// "You rode for 3,778 minutes in January." — 763:162.
private struct WrappedHero: View {
    let minutes: Int
    let periodName: String

    var body: some View {
        (
            Text("You rode for ").foregroundStyle(WrappedMetrics.dimText)
            + Text(minutes.formatted()).foregroundStyle(WrappedMetrics.primaryText)
            + Text(minutes == 1 ? " minute" : " minutes").foregroundStyle(WrappedMetrics.primaryText)
            + Text(" in ").foregroundStyle(WrappedMetrics.dimText)
            + Text(periodName).foregroundStyle(WrappedMetrics.primaryText)
            + Text(".").foregroundStyle(WrappedMetrics.dimText)
        )
        .font(.system(size: 34, weight: .bold))
        .tracking(0.39)
        .lineSpacing(0)
        .contentTransition(.numericText())
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct WrappedSectionHeader: View {
    let title: String

    var body: some View {
        HStack(spacing: 4) {
            Text(LocalizedStringKey(title))
                .font(.system(size: 17, weight: .bold))
                .tracking(-0.43)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(WrappedMetrics.dimText)
        }
        .foregroundStyle(WrappedMetrics.primaryText)
        .padding(.horizontal, WrappedMetrics.gutter)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Line-coloured square standing in for cover art, with the white line badge centred.
private struct WrappedBadgeArt: View {
    let lineCode: String?
    var cornerRadius: CGFloat
    var logoHeight: CGFloat
    var fontSize: CGFloat

    var body: some View {
        let color = WrappedMetrics.tileColor(for: lineCode)
        ZStack {
            LinearGradient(
                colors: [color.mix(with: .white, by: 0.12), color, color.mix(with: .black, by: 0.3)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if lineCode?.first?.isNumber == true {
                VStack(spacing: 6) {
                    Image(systemName: "bus.fill").font(.system(size: logoHeight, weight: .semibold))
                    Text(lineCode ?? "GO").font(.system(size: fontSize, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .foregroundStyle(.white)
            } else {
                GOLineBadge(lineCode: lineCode, logoHeight: logoHeight, fontSize: fontSize, layout: .stacked, tint: .white)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
        }
    }
}

/// "Your Top Artists" card — 763:237. 200 × 267.
private struct WrappedLineCard: View {
    let rank: Int
    let line: TransitReplay.LineStat

    var body: some View {
        WrappedBadgeArt(lineCode: line.lineCode, cornerRadius: WrappedMetrics.cornerRadius, logoHeight: 52, fontSize: 40)
            .overlay(alignment: .top) {
                // Keeps the rank legible without greying the badge below it.
                LinearGradient(colors: [.black.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 90)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 90)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topLeading) {
                Text("\(rank)")
                    .font(.system(size: 45, weight: .bold))
                    .foregroundStyle(WrappedMetrics.primaryText)
                    .padding(.leading, 18)
                    .padding(.top, 10)
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 1) {
                    Text(line.name)
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(-0.23)
                    Text("\(line.minutes.formatted()) minutes")
                        .font(.system(size: 13))
                }
                .foregroundStyle(WrappedMetrics.primaryText)
                .lineLimit(1)
                .padding(.horizontal, 22)
                .padding(.bottom, 14)
            }
            .clipShape(RoundedRectangle(cornerRadius: WrappedMetrics.cornerRadius, style: .continuous))
            .frame(width: 200, height: 267)
            .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Number \(rank), \(line.name) line, \(line.minutes) minutes")
    }
}

/// "Your Top Songs" grid — 763:426. Four rows per column, columns page horizontally.
private struct WrappedTripGrid: View {
    let trips: [TransitReplay.TripStat]
    let onSelect: (_ rank: Int, _ trip: TransitReplay.TripStat) -> Void

    private static let rowsPerColumn = 4

    private var columns: [[(rank: Int, trip: TransitReplay.TripStat)]] {
        let ranked = trips.enumerated().map { (rank: $0.offset + 1, trip: $0.element) }
        return stride(from: 0, to: ranked.count, by: Self.rowsPerColumn).map {
            Array(ranked[$0..<min($0 + Self.rowsPerColumn, ranked.count)])
        }
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                    VStack(spacing: 0) {
                        ForEach(Array(column.enumerated()), id: \.element.trip.id) { index, item in
                            Button { onSelect(item.rank, item.trip) } label: {
                                WrappedTripRow(rank: item.rank, trip: item.trip, showsDivider: index < column.count - 1)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows departures for this trip on Routes")
                        }
                    }
                    .containerRelativeFrame(.horizontal) { width, _ in
                        columns.count > 1 ? width - WrappedMetrics.gutter * 2 - 30 : width - WrappedMetrics.gutter * 2
                    }
                    .padding(.trailing, 20)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, WrappedMetrics.gutter, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }
}

private struct WrappedTripRow: View {
    let rank: Int
    let trip: TransitReplay.TripStat
    let showsDivider: Bool

    var body: some View {
        HStack(spacing: 14) {
            WrappedBadgeArt(lineCode: trip.lineCode, cornerRadius: 5, logoHeight: 11, fontSize: 10)
                .frame(width: 40, height: 40)
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("\(rank)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WrappedMetrics.primaryText)
                    .frame(minWidth: 8, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(trip.fromName) → \(trip.toName)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WrappedMetrics.primaryText)
                    Text("\(trip.lineName) · \(trip.rides) \(trip.rides == 1 ? "ride" : "rides")")
                        .font(.system(size: 13))
                        .foregroundStyle(WrappedMetrics.dimText)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if showsDivider {
                    Rectangle().fill(.white.opacity(0.15)).frame(height: 0.5)
                }
            }
        }
        .frame(height: 55)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Number \(rank), \(trip.fromName) to \(trip.toName), \(trip.lineName), \(trip.rides) rides")
    }
}

/// "Your Top Albums" tile — 763:863. 144 × 144 art with caption below.
private struct WrappedStationTile: View {
    let rank: Int
    let station: TransitReplay.StationStat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WrappedBadgeArt(lineCode: station.lineCode, cornerRadius: 8, logoHeight: 30, fontSize: 22)
                .frame(width: 144, height: 144)
            Text("\(rank)")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(WrappedMetrics.primaryText)
                .padding(.top, 6)
            Text(station.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WrappedMetrics.primaryText)
            Text(station.lineName)
                .font(.system(size: 13))
                .foregroundStyle(WrappedMetrics.secondaryText)
            Text("\(station.visits) \(station.visits == 1 ? "visit" : "visits")")
                .font(.system(size: 13))
                .foregroundStyle(WrappedMetrics.secondaryText)
        }
        .lineLimit(1)
        .frame(width: 144, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Number \(rank), \(station.name), \(station.visits) visits")
    }
}

/// "Your Milestones" card — 763:1094.
private struct WrappedMilestoneCard: View {
    let milestone: TransitReplay.Milestone

    private var ringColors: [Color] {
        switch milestone.kind {
        case .minutes: return [Color("BrandGreen"), .yellow, Color("LakeshoreEastLine"), Color("BrandGreen")]
        case .kilometres: return [Color("RichmondHillLine"), Color("BarrieLine"), .mint, Color("RichmondHillLine")]
        case .rides: return [Color("MiltonLine"), .yellow, Color("LakeshoreWestLine"), Color("MiltonLine")]
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(.black.opacity(0.35))
                Circle()
                    .strokeBorder(AngularGradient(colors: ringColors, center: .center), lineWidth: 12)
                    .shadow(color: ringColors[0].opacity(0.6), radius: 10)
                Text(milestone.threshold.formatted())
                    .font(.system(size: milestone.threshold >= 10_000 ? 28 : 34, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(colors: [.white, ringColors[1]], startPoint: .top, endPoint: .bottom)
                    )
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 20)
            }
            .frame(width: 140, height: 140)
            .padding(.top, 44)

            Spacer(minLength: 0)

            Text(milestone.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WrappedMetrics.primaryText)
            Text("Reached \(milestone.reachedOn.formatted(.dateTime.month(.wide).day()))")
                .font(.system(size: 13))
                .foregroundStyle(WrappedMetrics.secondaryText)
                .padding(.top, 2)
                .padding(.bottom, 16)
        }
        .lineLimit(1)
        .frame(width: 200, height: 266)
        .background(WrappedMetrics.cardFill, in: RoundedRectangle(cornerRadius: WrappedMetrics.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: WrappedMetrics.cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(milestone.title): \(milestone.threshold), reached \(milestone.reachedOn.formatted(date: .long, time: .omitted))")
    }
}

// MARK: - Share image

/// Static, scroll-free composition rendered with `ImageRenderer` for sharing.
private struct WrappedShareCard: View {
    let year: Int
    let periodName: String
    let replay: TransitReplay

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image("GO_Transit_white")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 18)
                Text("Wrapped \(String(year))")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, WrappedMetrics.gutter)
            .padding(.top, 32)

            WrappedHero(minutes: replay.totalMinutes, periodName: periodName)
                .padding(.horizontal, WrappedMetrics.gutter)
                .padding(.vertical, 28)

            if !replay.topLines.isEmpty {
                WrappedSectionHeader(title: replay.routesTitle)
                HStack(spacing: 10) {
                    ForEach(Array(replay.topLines.prefix(2).enumerated()), id: \.element.id) { index, line in
                        WrappedLineCard(rank: index + 1, line: line)
                            .scaleEffect(0.835, anchor: .topLeading)
                            .frame(width: 167, height: 223, alignment: .topLeading)
                    }
                }
                .padding(.horizontal, WrappedMetrics.gutter)
                .padding(.top, 14)
                .padding(.bottom, 24)
            }

            if !replay.topTrips.isEmpty {
                WrappedSectionHeader(title: "Top Trips")
                VStack(spacing: 0) {
                    let trips = Array(replay.topTrips.prefix(4))
                    ForEach(Array(trips.enumerated()), id: \.element.id) { index, trip in
                        WrappedTripRow(rank: index + 1, trip: trip, showsDivider: index < trips.count - 1)
                    }
                }
                .padding(.horizontal, WrappedMetrics.gutter)
                .padding(.top, 8)
            }
        }
        .padding(.bottom, 32)
        .frame(width: 394, alignment: .leading)
        .background(WrappedBackground())
    }
}

#if DEBUG
#Preview {
    let calendar = Calendar.current
    let year = calendar.component(.year, from: Date())
    let samples: [(String, String, String, Int)] = [
        ("OA", "UN", "LW", 34), ("UN", "OA", "LW", 31), ("BU", "UN", "LW", 8),
        ("UN", "PIN", "LE", 6), ("ML", "UN", "MI", 5), ("UN", "BE", "KI", 4),
        ("UN", "AU", "BR", 3), ("UN", "UI", "RH", 2), ("UN", "WE", "UP", 2),
    ]
    var trips: [CompletedTrackedTrip] = []
    var index = 0
    for (from, to, line, count) in samples {
        for ride in 0..<count {
            index += 1
            let month = 1 + (ride % 3)
            let day = 1 + (index % 27)
            let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 8))!
            trips.append(CompletedTrackedTrip(
                id: "preview-\(index)", routeLabel: "\(from) → \(to)", fromCode: from, toCode: to,
                lineCode: line, lineName: GOLine.find(code: line)?.name ?? line,
                departureDate: date, arrivalDate: date.addingTimeInterval(38 * 60), completedAt: date.addingTimeInterval(38 * 60),
                distanceKilometres: 32
            ))
        }
    }
    return TrainWrappedView(year: year, history: .preview(trips: trips))
        .environmentObject(AppShellNavigationModel())
        .environmentObject(AppSettings())
        .fontDesign(.rounded)
}
#endif
