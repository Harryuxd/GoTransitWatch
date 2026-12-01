//
//  BusStopSearchContent.swift
//  Go Transit-Tracker
//
//  Buses tab, in place of the stop search sheet: the board turns into a search state
//  listing favourite stops, recent stops and matches as you type. Plus the Favourite
//  Buses board: each starred stop with its next departures.
//

import PostHog
import SwiftUI

/// List rows for the Buses tab's inline stop and route search. Lives inside the board's `List`.
struct BusStopSearchContent: View {
    let query: String
    let onSelect: (GOStation) -> Void
    let onSelectRoute: (String) -> Void

    @EnvironmentObject private var settings: AppSettings
    @State private var results: [GOStopEntry] = []
    @State private var routes: [ShellRouteEntry] = []
    @State private var completedQuery: String?

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Group {
            if trimmedQuery.isEmpty {
                suggestions
            } else if completedQuery != trimmedQuery {
                loadingRows
            } else if results.isEmpty && routes.isEmpty {
                message(String(localized: "No stops or bus routes match “\(trimmedQuery)”", comment: "Empty Buses tab search results. The placeholder is what the rider typed."))
            } else {
                if !routes.isEmpty {
                    sectionHeader(Text("Bus Routes"))
                    ForEach(routes) { routeRow($0) }
                }
                if !results.isEmpty {
                    sectionHeader(Text("Stops"))
                    ForEach(results) { row($0) }
                }
            }
        }
        .task(id: trimmedQuery) { await search(trimmedQuery) }
    }

    // MARK: - Suggestions (empty query)

    @ViewBuilder
    private var suggestions: some View {
        let favorites = Self.entries(for: settings.favoriteBusStopCodes)
        let favoriteIDs = Set(favorites.map(\.id))
        let recents = Self.entries(for: settings.recentBusStopCodes).filter { !favoriteIDs.contains($0.id) }
        if !favorites.isEmpty {
            sectionHeader(Text("Favourite stops"))
            ForEach(favorites) { row($0) }
        }
        if !recents.isEmpty {
            sectionHeader(Text("Recent stops", comment: "Buses tab search: header over stops the rider picked recently."),
                          clear: settings.clearRecentBusStops)
            ForEach(recents) { row($0) }
        }
        if favorites.isEmpty && recents.isEmpty {
            message(String(localized: "Search by stop name or bus route number.",
                           comment: "Buses tab search hint before the rider enters a query."))
        }
    }

    static func entries(for codes: [String]) -> [GOStopEntry] {
        var seen = Set<String>()
        return codes.compactMap { code in
            guard let stop = GOStopSearchCatalog.shared.entry(forCode: code), stop.kind.servesBus,
                  seen.insert(stop.id).inserted else { return nil }
            return stop
        }
    }

    // MARK: - Search

    private func search(_ query: String) async {
        guard !query.isEmpty else { return }
        // Debounce typing; a newer keystroke cancels this task.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let routeCatalog = ShellRouteCatalog.shared
        if routeCatalog.busRoutes.isEmpty { await routeCatalog.refreshIfNeeded() }
        if GOStopSearchCatalog.shared.isEmpty { await GOStopSearchCatalog.shared.refreshIfNeeded() }
        let (stopHits, routeHits) = await Task.detached(priority: .userInitiated) {
            let routeQuery = AppSettings.normalizedBusNumber(query)
            return (GOStopSearchCatalog.shared.search(query: query, mode: .buses, limit: 50),
                    routeCatalog.search(query: routeQuery, limit: 10, kind: .bus))
        }.value
        guard !Task.isCancelled else { return }
        results = stopHits
        routes = routeHits
        completedQuery = query
    }

    // MARK: - Rows

    private func routeRow(_ route: ShellRouteEntry) -> some View {
        Button {
            onSelectRoute(route.code)
        } label: {
            HStack(spacing: 12) {
                JourneyBusRouteBadge(number: route.code, size: 36)
                    .accessibilityHidden(true)
                Text(verbatim: route.menuTitle)
                    .font(.body.weight(.medium))
                    .foregroundStyle(ShellTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("GO bus route \(route.code)") + Text(verbatim: ", \(route.menuTitle)"))
        .accessibilityHint("Opens this bus route in Search")
        .shellScheduleListRowChrome()
    }

    private func row(_ entry: GOStopEntry) -> some View {
        let isFavorite = settings.isFavoriteBusStop(entry.code)
        return HStack(spacing: 8) {
            Button {
                ShellHaptics.selection()
                let station = GOStopSearchCatalog.shared.resolveStation(forCode: entry.code)
                    ?? .transient(code: entry.code, name: entry.name, locationType: entry.type)
                onSelect(station)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: entry.kind.systemImage)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(entry.kind.servesBus && !entry.kind.isRail ? Color("TransitGreen") : ShellTheme.accent)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: entry.name)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(ShellTheme.primaryText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(entry.kind.label)
                            .font(.system(size: 12))
                            .foregroundStyle(ShellTheme.tertiaryText)
                    }
                    Spacer(minLength: 8)
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                ShellHaptics.selection()
                withAnimation(.snappy) { settings.toggleFavoriteBusStop(entry.code) }
            } label: {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .foregroundStyle(isFavorite ? Color("StatusWarningIcon") : ShellTheme.secondaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavorite ? "Remove from favourites" : "Add to favourites")
            .accessibilityValue(Text(verbatim: entry.name))
        }
        .postHogMask()
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .shellScheduleListRowChrome()
    }

    private func sectionHeader(_ title: Text, clear: (() -> Void)? = nil) -> some View {
        HStack {
            title
                .font(.system(size: 12, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(ShellTheme.tertiaryText)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let clear {
                Button("Clear", action: { withAnimation(.snappy) { clear() } })
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ShellTheme.accent)
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .shellScheduleListRowChrome()
    }

    private var loadingRows: some View {
        ForEach(0..<5, id: \.self) { _ in
            HStack(spacing: 12) {
                ShellSkeleton.block(width: 24, height: 24, cornerRadius: 12)
                VStack(alignment: .leading, spacing: 7) {
                    ShellSkeleton.block(width: 168, height: 15)
                    ShellSkeleton.block(width: 86, height: 11, cornerRadius: 4)
                }
                Spacer(minLength: 8)
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 10)
            .shimmering()
            .accessibilityHidden(true)
            .shellScheduleListRowChrome()
        }
    }

    private func message(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(ShellTheme.secondaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .shellScheduleListRowChrome()
    }
}

// MARK: - Favourite Buses board

/// Favourite Buses: each starred stop with its next few departures. Tap a stop for all of them.
struct FavouriteBusStopsBoard: View {
    let now: Date
    let routeFilter: Set<String>?
    let onOpen: (GOStation) -> Void
    let onSearch: () -> Void

    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let stops = BusStopSearchContent.entries(for: settings.favoriteBusStopCodes)
        if stops.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "star")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
                Text("No favourite stops yet", comment: "Favourite Buses board: empty state title.")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text("Search for a stop and tap its star to see its buses here.", comment: "Favourite Buses board: empty state detail.")
                    .font(.system(size: 14))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)
                Button(action: onSearch) {
                    Text("Search stops")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(ShellTheme.fieldBackground, in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(ShellTheme.primaryText)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 32)
            .padding(.vertical, 36)
            .shellScheduleListRowChrome()
        } else {
            ForEach(stops) { entry in
                let station = GOStopSearchCatalog.shared.resolveStation(forCode: entry.code)
                    ?? .transient(code: entry.code, name: entry.name, locationType: entry.type)
                FavouriteBusStopCard(station: station, now: now, routeFilter: routeFilter) { onOpen(station) }
                    .shellScheduleListRowChrome()
            }
        }
    }
}

/// One favourite stop: name, star, and its next three departures today.
private struct FavouriteBusStopCard: View {
    let station: GOStation
    let now: Date
    let routeFilter: Set<String>?
    let onOpen: () -> Void

    @EnvironmentObject private var settings: AppSettings
    @StateObject private var provider = NearbyBusProvider()

    private static let shownCount = 3

    private var request: NearbyBusProvider.StopScheduleRequest {
        .init(stopCode: station.stopCode, route: nil, day: NearbyBusProvider.serviceCalendar.startOfDay(for: now))
    }

    private var upcoming: [(bus: NearbyBus, departure: NearbyBusDeparture)] {
        provider.buses
            .filter { bus in routeFilter.map { $0.contains(AppSettings.normalizedBusNumber(bus.route)) } ?? true }
            .flatMap { bus in bus.departures.filter { $0.date > now }.map { (bus: bus, departure: $0) } }
            .sorted { $0.departure.date < $1.departure.date }
            .prefix(Self.shownCount)
            .map { $0 }
    }

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(verbatim: station.displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
                departures
            }
            .padding(14)
            .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(ShellTheme.cardBorder, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 6)
        .contextMenu {
            Button {
                settings.toggleFavoriteBusStop(station.stopCode)
            } label: {
                Label("Remove from favourites", systemImage: "star.slash")
            }
        }
        .postHogMask()
        .task(id: request) {
            await provider.loadDepartures(from: station, request: request, now: now)
        }
    }

    @ViewBuilder
    private var departures: some View {
        let next = upcoming
        if next.isEmpty && provider.isLoading {
            ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: 10) {
                    ShellSkeleton.block(width: 34, height: 34, cornerRadius: 17)
                    ShellSkeleton.block(width: 150, height: 13)
                    Spacer()
                }
                .shimmering()
            }
            .accessibilityHidden(true)
        } else if next.isEmpty {
            Text(provider.failed ? String(localized: "Schedule unavailable")
                 : String(localized: "No more buses today", comment: "Favourite Buses card: the stop has no departures left today."))
                .font(.system(size: 14))
                .foregroundStyle(ShellTheme.secondaryText)
        } else {
            ForEach(Array(next.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 10) {
                    JourneyBusRouteBadge(number: item.bus.route, size: 34)
                    Text(verbatim: item.bus.destination)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(minutesText(until: item.departure.date))
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .foregroundStyle(item.departure.isLive ? Color("TransitGreen") : ShellTheme.primaryText)
                }
            }
        }
    }

    private func minutesText(until date: Date) -> String {
        let minutes = Int(date.timeIntervalSince(now) / 60)
        if minutes < 60 { return String(localized: "\(max(minutes, 0)) min") }
        return date.formatted(date: .omitted, time: .shortened)
    }
}
