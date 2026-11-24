//
//  ShellStopSearchSheet.swift
//  Go Transit-Tracker
//
//  Type-ahead stop/station search for the Routes From/To fields. Suggestions come
//  from `GOStopSearchCatalog` (all GO stops) filtered by the current service mode:
//  Trains -> rail stations, Buses -> bus stops/terminals (+ combined stations),
//  Both -> everything. Picking a bus terminal (not a train station) is what lets
//  riders plan real bus itineraries.
//

import PostHog
import SwiftUI
import CoreLocation

struct ShellStopSearchSheet: View {
    let title: String
    let mode: RouteServiceMode
    var otherEndpointCode: String? = nil
    let onSelect: (GOStation) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [GOStopEntry] = []
    @State private var isLoadingCatalog = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchField
                Divider().opacity(0.4)
                content
                    .postHogMask(!query.isEmpty)
            }
            .background(ShellTheme.sheetBackground)
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .onAppear { AppAnalytics.logScreenView(.search) }
        .presentationDragIndicator(.visible)
        .task { await prepare() }
        .onChange(of: query) { _, newValue in
            recompute(newValue)
        }
    }

    private var navTitle: String { "\(title) stop" }

    private var placeholder: String {
        switch mode {
        case .trains: return String(localized: "Search stations")
        case .buses:  return String(localized: "Search stops & terminals")
        case .both:   return String(localized: "Search stops & stations")
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
            TextField(placeholder, text: $query)
                .postHogMask()
                .font(.system(size: 16))
                .foregroundStyle(ShellTheme.primaryText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
                .submitLabel(.search)
                .focused($searchFocused)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background(ShellTheme.fieldBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var content: some View {
        if isLoadingCatalog && results.isEmpty {
            loadingState
        } else if results.isEmpty {
            emptyState
        } else {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section {
                        ForEach(results) { row($0) }
                    } header: {
                        Text(mode == .trains ? "Stations" : "Popular stops")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ShellTheme.tertiaryText)
                    }
                } else {
                    ForEach(results) { row($0) }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func row(_ entry: GOStopEntry) -> some View {
        Button {
            select(entry)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: entry.kind.systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(entry.kind.servesBus && !entry.kind.isRail ? Color("TransitGreen") : ShellTheme.accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)
                    Text(entry.kind.label)
                        .font(.system(size: 12))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
                Spacer(minLength: 8)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var loadingState: some View {
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { _ in
                HStack(spacing: 12) {
                    ShellSkeleton.block(width: 24, height: 24, cornerRadius: 12)
                    VStack(alignment: .leading, spacing: 7) {
                        ShellSkeleton.block(width: 168, height: 15)
                        ShellSkeleton.block(width: 86, height: 11, cornerRadius: 4)
                    }
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.vertical, 12)
                .shimmering()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading stops")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "mappin.slash")
                .font(.system(size: 26))
                .foregroundStyle(ShellTheme.tertiaryText)
            Text(query.isEmpty ? "Start typing to search stops" : "No stops match \u{201C}\(query)\u{201D}")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ShellTheme.primaryText)
                .multilineTextAlignment(.center)
            if !query.isEmpty {
                Text(mode == .trains ? "Try a different station name." : "Try a terminal or nearby street name.")
                    .font(.system(size: 13))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Logic

    private func prepare() async {
        if GOStopSearchCatalog.shared.isEmpty {
            isLoadingCatalog = true
            await GOStopSearchCatalog.shared.refreshIfNeeded()
            isLoadingCatalog = false
        }
        recompute(query)
        // Autofocus after present so the keyboard animates in cleanly.
        try? await Task.sleep(for: .milliseconds(250))
        searchFocused = true
    }

    private func recompute(_ text: String) {
        let mode = self.mode
        let other = otherEndpointCode
        Task.detached(priority: .userInitiated) {
            let hits = GOStopSearchCatalog.shared
                .search(query: text, mode: mode, limit: 50)
                .filter { $0.code != other }
            await MainActor.run { self.results = hits }
        }
    }

    private func select(_ entry: GOStopEntry) {
        // Prefer the coord-bearing rail station when the code is a train stop.
        let station = GOStopSearchCatalog.shared.resolveStation(forCode: entry.code)
            ?? .transient(code: entry.code, name: entry.name, locationType: entry.type)
        ShellHaptics.selection()
        onSelect(station)
        dismiss()
    }
}
