//
//  ShellSearchView.swift
//  Go Transit-Tracker
//
//  Full-screen light search overlay for the V2 shell (opens above the tab bar).
//  Suggestions are train-centric: recent routes, favorites, Union departures,
//  UP Express, and line pills; the More section links commute routines, browse
//  by line, and train-number search. Selecting a route opens Trips and closes.
//

import SwiftUI

struct ShellSearchView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @State private var query = ""

    private struct RouteSuggestion: Identifiable {
        let from: GOStation
        let to: GOStation
        var id: String { "\(from.stopCode)|\(to.stopCode)" }
    }

    private var matchingStations: [GOStation] {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }
        return GOStation.all.filter {
            $0.displayName.localizedCaseInsensitiveContains(normalized) ||
                $0.stopCode.localizedCaseInsensitiveContains(normalized)
        }.prefix(14).map { $0 }
    }

    private var recentRoutes: [RouteSuggestion] {
        settings.recentRouteKeys.compactMap(route).prefix(5).map {
            RouteSuggestion(from: $0.0, to: $0.1)
        }
    }

    private var favoriteRoutes: [RouteSuggestion] {
        settings.favoriteRouteKeys.compactMap(route).prefix(4).map {
            RouteSuggestion(from: $0.0, to: $0.1)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    quickAccessSection
                    if !recentRoutes.isEmpty { recentSection }
                    if !favoriteRoutes.isEmpty { favoritesSection }
                    linesSection
                    moreSection
                } else {
                    stationResultsSection
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ShellTheme.sheetSecondaryBackground.ignoresSafeArea())
            .searchable(text: $query, prompt: "Station, route, or train number")
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismissSearch() }
                        .fontWeight(.semibold)
                }
            }
        }
        .environment(\.colorScheme, .light)
    }

    // MARK: - Sections

    private var quickAccessSection: some View {
        Section("QUICK ACCESS") {
            Button {
                dismissSearch()
                navigation.focusUnion()
            } label: {
                Label("Union departures", systemImage: "building.columns")
            }
            Button {
                dismissSearch()
                navigation.selectedSection = .trips
                NotificationCenter.default.post(name: .shellOpenUPExpress, object: nil)
            } label: {
                Label("UP Express", systemImage: "airplane.departure")
            }
        }
    }

    private var recentSection: some View {
        Section("RECENT") {
            ForEach(recentRoutes) { suggestion in
                Button { openRoute(suggestion.from, suggestion.to) } label: {
                    Label("\(suggestion.from.displayName) to \(suggestion.to.displayName)", systemImage: "clock.arrow.circlepath")
                }
            }
        }
    }

    private var favoritesSection: some View {
        Section("FAVORITES") {
            ForEach(favoriteRoutes) { suggestion in
                Button { openRoute(suggestion.from, suggestion.to) } label: {
                    Label("\(suggestion.from.displayName) to \(suggestion.to.displayName)", systemImage: "star.fill")
                }
            }
        }
    }

    private var linesSection: some View {
        Section("LINES") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(GOLine.all, id: \.code) { line in
                        Text(line.shortName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(hex: line.color), in: Capsule())
                    }
                }
                .padding(.vertical, 4)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        }
    }

    private var moreSection: some View {
        Section("MORE") {
            Button {
                dismissSearch()
                navigation.selectedSection = .trips
            } label: {
                Label("Find by route", systemImage: "arrow.triangle.swap")
            }
            Button { query = "Trip " } label: {
                Label("Find by train number", systemImage: "number")
            }
            Button { query = " " } label: {
                Label("Browse all stations", systemImage: "building.2")
            }
            Button {
                dismissSearch()
                navigation.selectedSection = .settings
            } label: {
                Label("Commute routines", systemImage: "calendar")
            }
        }
    }

    private var stationResultsSection: some View {
        Section("STATIONS") {
            ForEach(matchingStations, id: \.stopCode) { station in
                Button {
                    settings.lastFromStopCode = station.stopCode
                    dismissSearch()
                    navigation.selectedSection = .trips
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(station.displayName)
                            .foregroundStyle(ShellTheme.primaryText)
                        Text(station.stopCode)
                            .font(.caption)
                            .foregroundStyle(ShellTheme.secondaryText)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func dismissSearch() {
        navigation.isPresentingSearchTab = false
    }

    private func openRoute(_ from: GOStation, _ to: GOStation) {
        navigation.openRoute(fromCode: from.stopCode, toCode: to.stopCode, settings: settings)
        dismissSearch()
    }

    private func route(_ key: String) -> (GOStation, GOStation)? {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2,
              let from = GOStation.station(forStopCode: parts[0]),
              let to = GOStation.station(forStopCode: parts[1]) else { return nil }
        return (from, to)
    }
}

extension Notification.Name {
    /// Posted from search to ask the Trips tab to open the UP Express sheet.
    static let shellOpenUPExpress = Notification.Name("shell.openUPExpress")
}
