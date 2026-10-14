import SwiftUI

//
//  OnboardingFavouritesPage.swift
//  Go Transit-Tracker
//
//  Lets the rider pick favourite GO lines and stations during onboarding. Choices
//  persist to AppSettings (favoriteLineCodes / favoriteStationCodes) and drive
//  favourite-based service-alert notifications (see FavouriteAlertNotifier).
//

struct OnboardingFavouritesPage: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var stationCatalog: StationCatalog

    @State private var query = ""

    private let lines: [GOLine] = GOLine.all + [
        GOLine(code: "UP", name: "UP Express", color: "#0075D2", shortName: "UP")
    ]

    private var filteredStations: [GOStation] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = stationCatalog.stations
        guard !trimmed.isEmpty else {
            let favs = all.filter { settings.isFavoriteStation($0.stopCode) }
            let others = all.filter { !settings.isFavoriteStation($0.stopCode) }
            return favs + others
        }
        return all.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
                || $0.stopCode.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header

                linesSection

                stationsSection
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(Color.clear)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What should we watch?")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(Color.paper)

            Text("We'll alert you about delays on the lines and stations you pick.")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Lines

    private var linesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Lines")

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 128), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(lines, id: \.code) { line in
                    ShellSelectableLineChip(
                        line: line,
                        selected: settings.isFavoriteLine(line.code),
                        unselectedFill: Color.paper.opacity(0.08),
                        unselectedForeground: Color.paper.opacity(0.72)
                    ) {
                        withAnimation(.snappy(duration: 0.2)) {
                            settings.toggleFavoriteLine(line.code)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Stations

    private var stationsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Stations")

            searchField

            VStack(spacing: 8) {
                ForEach(filteredStations.prefix(40), id: \.stopCode) { station in
                    stationRow(station)
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.5))

            TextField("", text: $query, prompt: Text("Search stations").foregroundColor(Color.paper.opacity(0.45)))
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
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.paper.opacity(0.06))
        )
    }

    private func stationRow(_ station: GOStation) -> some View {
        let selected = settings.isFavoriteStation(station.stopCode)
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                settings.toggleFavoriteStation(station.stopCode)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "tram.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.paper.opacity(0.55))
                    .frame(width: 24)

                Text(station.name)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.paper)
                    .lineLimit(1)

                Spacer(minLength: 0)

                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(selected ? Color.lime : Color.paper.opacity(0.3))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selected ? Color.lime.opacity(0.22) : Color.paper.opacity(0.05))
            )
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .tracking(1.2)
            .foregroundStyle(Color.paper.opacity(0.5))
    }
}
