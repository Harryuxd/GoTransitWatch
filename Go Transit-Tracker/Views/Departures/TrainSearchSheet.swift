//
//  TrainSearchSheet.swift
//  Go Transit-Tracker
//

import SwiftUI

struct TrainSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @State private var query = ""

    private var matchingStations: [GOStation] {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }
        return GOStation.all.filter {
            $0.displayName.localizedCaseInsensitiveContains(normalized) ||
                $0.stopCode.localizedCaseInsensitiveContains(normalized)
        }.prefix(12).map { $0 }
    }

    private struct RouteSuggestion: Identifiable {
        let from: GOStation
        let to: GOStation
        var id: String { "\(from.stopCode)|\(to.stopCode)" }
    }

    private var recentRoutes: [RouteSuggestion] {
        settings.recentRouteKeys.compactMap(route).prefix(5).map {
            RouteSuggestion(from: $0.0, to: $0.1)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    Section("SUGGESTIONS") {
                        ForEach(recentRoutes) { suggestion in
                            Button { openRoute(suggestion.from, suggestion.to) } label: {
                                Label("\(suggestion.from.displayName) to \(suggestion.to.displayName)", systemImage: "arrow.right")
                            }
                        }
                        ForEach(settings.favoriteRouteKeys.compactMap(route).prefix(4).map {
                            RouteSuggestion(from: $0.0, to: $0.1)
                        }) { suggestion in
                            Button { openRoute(suggestion.from, suggestion.to) } label: {
                                Label("\(suggestion.from.displayName) to \(suggestion.to.displayName)", systemImage: "star")
                            }
                        }
                    }

                    Section("MORE") {
                        moreRow("Find by route", symbol: "arrow.triangle.swap") { navigation.focusSchedule(); dismiss() }
                        moreRow("Find by train number", symbol: "number") { query = "Trip " }
                        moreRow("Browse stations", symbol: "building.2") { query = " " }
                        moreRow("Commute routines", symbol: "calendar") { navigation.selectedSection = .settings; dismiss() }
                    }
                } else {
                    Section("STATIONS") {
                        ForEach(matchingStations, id: \.stopCode) { station in
                            Button {
                                settings.lastFromStopCode = station.stopCode
                                navigation.focusSchedule()
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(station.displayName)
                                    Text(station.stopCode)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Station, route, or train number")
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func moreRow(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
        }
    }

    private func route(_ key: String) -> (GOStation, GOStation)? {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2,
              let from = GOStation.station(forStopCode: parts[0]),
              let to = GOStation.station(forStopCode: parts[1]) else { return nil }
        return (from, to)
    }

    private func openRoute(_ from: GOStation, _ to: GOStation) {
        navigation.openRoute(fromCode: from.stopCode, toCode: to.stopCode, settings: settings)
        dismiss()
    }
}
