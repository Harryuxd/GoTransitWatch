//
//  ShellHomeLineFilterMenu.swift
//  Go Transit-Tracker
//
//  Home line scope: “All lines” (default) or one GO corridor. Scopes From/To menus.
//  Native contextual menu with coloured GO line circles — the circles are
//  pre-rendered `UIImage`s (via `RouteMenuBadgeRenderer`, shared with the Search
//  Add Route flow) because native `Menu` rows force live SwiftUI shapes / template
//  SF Symbols to a monochrome tint and would otherwise drop the line colours.
//

import SwiftUI

/// A saved from/to pair shown as a quick pick at the top of the line menu.
struct ShellFavoriteRouteItem: Equatable, Identifiable {
    let from: GOStation
    let to: GOStation
    var id: String { "\(from.stopCode)|\(to.stopCode)" }
    /// Station codes keep long names (Durham College Oshawa) to one line.
    var title: String { "\(from.stopCode) – \(to.stopCode)" }
    var spokenTitle: String { "\(from.widgetShortName) to \(to.widgetShortName)" }
    var lineName: String? {
        GOLine.find(code: GORouteLineAlignment.effectiveLine(from: from, to: to, selectedLineCode: nil))?.name
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    /// Resolves stored "FROM|TO" keys, skipping any that no longer map to stations.
    static func items(
        from keys: [String],
        resolve: (String) -> GOStation? = { GOStation.station(forStopCode: $0) }
    ) -> [ShellFavoriteRouteItem] {
        keys.compactMap { key in
            let parts = key.components(separatedBy: "|")
            guard parts.count >= 2,
                  let from = resolve(parts[0]),
                  let to = resolve(parts[1]),
                  from.stopCode != to.stopCode else { return nil }
            return ShellFavoriteRouteItem(from: from, to: to)
        }
    }

    static func busItems(from keys: [String]) -> [ShellFavoriteRouteItem] {
        items(from: keys) { GOStopSearchCatalog.shared.resolveStation(forCode: $0) }
    }

    var busTitle: String { "\(from.contextMenuName) – \(to.contextMenuName)" }
}

struct ShellHomeLineFilterMenu: View, Equatable {
    let selectedLineCode: String?
    var allowsCompactLabel = false
    var favoriteRoutes: [ShellFavoriteRouteItem] = []
    var currentRouteID: String?
    var onSelectFavorite: ((ShellFavoriteRouteItem) -> Void)?
    var onEditFavorites: (() -> Void)?
    /// Set for free riders: favourites show a lock and open the paywall instead.
    var onUnlockFavorites: (() -> Void)?
    /// Set on Routes only: lists UP Express after the GO lines.
    var isUPExpressSelected = false
    var onSelectUPExpress: (() -> Void)?
    let onSelectAll: () -> Void
    let onSelectLine: (GOLine) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.selectedLineCode == rhs.selectedLineCode
            && lhs.isUPExpressSelected == rhs.isUPExpressSelected
            && (lhs.onSelectUPExpress == nil) == (rhs.onSelectUPExpress == nil)
            && lhs.allowsCompactLabel == rhs.allowsCompactLabel
            && lhs.favoriteRoutes == rhs.favoriteRoutes
            && lhs.currentRouteID == rhs.currentRouteID
            && (lhs.onUnlockFavorites == nil) == (rhs.onUnlockFavorites == nil)
    }

    /// Only one row carries the check: a matching favourite wins over the line scope.
    private var selectedFavoriteID: String? {
        guard !isUPExpressSelected, onSelectFavorite != nil, let currentRouteID,
              favoriteRoutes.contains(where: { $0.id == currentRouteID }) else { return nil }
        return currentRouteID
    }

    /// Native menus drop images inside titles and tint template icons, so the
    /// selected row swaps its icon slot for the pre-rendered coloured check.
    /// Native menus drop images after a title, so the selected row uses a
    /// plain ✓ character to keep the mark on the right.
    private func checkedTitle(_ title: String) -> Text {
        Text("\(title)  ✓").bold()
    }

    private var selectedLine: GOLine? {
        isUPExpressSelected ? nil : GOLine.find(code: selectedLineCode)
    }

    private var lineLabel: String {
        if isUPExpressSelected { return UPExpressBrand.displayName }
        return selectedLine?.name ?? String(localized: "All lines")
    }

    var body: some View {
        Menu {
            if let onSelectFavorite {
                Section("Favourite Routes") {
                    if let onUnlockFavorites, favoriteRoutes.isEmpty {
                        Button(action: onUnlockFavorites) {
                            Label {
                                Text("Favourite routes")
                                Text("Save routes for quick access")
                            } icon: {
                                Image(systemName: "lock.fill")
                            }
                        }
                    } else if favoriteRoutes.isEmpty {
                        Button {} label: {
                            Text("No favourites yet")
                            Text("Tap the star on Routes to save one")
                        }
                        .disabled(true)
                    } else {
                        ForEach(favoriteRoutes) { route in
                            Button {
                                if let onUnlockFavorites { onUnlockFavorites() } else { onSelectFavorite(route) }
                            } label: {
                                // Star marks a saved route; free riders see a lock instead.
                                Image(systemName: onUnlockFavorites != nil ? "lock.fill" : "star.fill")
                                Group {
                                    if route.id == selectedFavoriteID {
                                        checkedTitle(route.title)
                                    } else {
                                        Text(route.title)
                                    }
                                }
                                .accessibilityLabel(route.spokenTitle)
                                if let lineName = route.lineName {
                                    Text(lineName)
                                }
                            }
                        }
                        if let onEditFavorites {
                            Button(action: onUnlockFavorites ?? onEditFavorites) {
                                Label("Edit Favourites", systemImage: onUnlockFavorites == nil ? "pencil" : "lock.fill")
                            }
                        }
                    }
                }
            }
            Section("Train Lines") {
                Button {
                    onSelectAll()
                } label: {
                    Label {
                        if selectedLineCode == nil, selectedFavoriteID == nil, !isUPExpressSelected {
                            checkedTitle("All lines")
                        } else {
                            Text("All lines")
                        }
                    } icon: {
                        Image(systemName: "circle.grid.2x2")
                    }
                }

                ForEach(GOLine.all, id: \.code) { line in
                    let isSelected = selectedFavoriteID == nil && !isUPExpressSelected
                        && selectedLineCode?.uppercased() == line.code.uppercased()
                    Button {
                        onSelectLine(line)
                    } label: {
                        Label {
                            if isSelected {
                                checkedTitle(line.name)
                            } else {
                                Text(line.name)
                            }
                        } icon: {
                            Image(uiImage: RouteMenuBadgeRenderer.trainIcon(forLineCode: line.code))
                        }
                    }
                }

                if let onSelectUPExpress {
                    Button(action: onSelectUPExpress) {
                        Label {
                            if isUPExpressSelected {
                                checkedTitle(UPExpressBrand.displayName)
                            } else {
                                Text(verbatim: UPExpressBrand.displayName)
                            }
                        } icon: {
                            Image(systemName: "airplane.departure")
                        }
                    }
                }
            }
        } label: {
            ViewThatFits(in: .horizontal) {
                selectorLabel(showName: true)
                if allowsCompactLabel, selectedLine != nil {
                    selectorLabel(showName: false)
                }
            }
            .fixedSize(horizontal: !allowsCompactLabel, vertical: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Train line")
        .accessibilityValue(lineLabel)
    }

    private func selectorLabel(showName: Bool) -> some View {
        HStack(spacing: 8) {
            if let selectedLine {
                GOLineBadge(lineCode: selectedLine.code, logoHeight: 13, fontSize: 13)
            }
            if showName {
                Text(lineLabel)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1) }
        .fixedSize(horizontal: true, vertical: false)
    }

}


// MARK: - Favourite routes editor

/// Reorder (drag) and remove (swipe or minus) saved routes. Order here is the
/// order of the line menu's Favourite Routes section.
struct ShellFavoriteRoutesEditor: View {
    @EnvironmentObject private var settings: AppSettings
    /// Buses' saved stop pairs instead of Routes' station pairs.
    var editsBuses = false

    private var routes: [ShellFavoriteRouteItem] {
        editsBuses ? ShellFavoriteRouteItem.busItems(from: settings.favoriteBusRouteKeys)
            : ShellFavoriteRouteItem.items(from: settings.favoriteRouteKeys)
    }

    private var keys: [String] {
        get { editsBuses ? settings.favoriteBusRouteKeys : settings.favoriteRouteKeys }
        nonmutating set {
            if editsBuses { settings.favoriteBusRouteKeys = newValue } else { settings.favoriteRouteKeys = newValue }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if routes.isEmpty {
                    ContentUnavailableView(
                        "No Favourite Routes",
                        systemImage: "star",
                        description: editsBuses ? Text("Tap the star on Buses to save one.") : Text("Tap the star on Routes to save one.")
                    )
                } else {
                    List {
                        Section {
                            ForEach(routes) { route in
                                row(route)
                                    .listRowBackground(ShellTheme.sheetBackground)
                                    .listSectionSeparator(.hidden, edges: .all)
                            }
                            .onMove(perform: move)
                            .onDelete(perform: delete)

                            (editsBuses ? Text("Drag to change the order in the bus menu.") : Text("Drag to change the order in the line menu."))
                                .font(.footnote)
                                .foregroundStyle(ShellTheme.secondaryText)
                                .listRowBackground(ShellTheme.sheetBackground)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .environment(\.editMode, .constant(.active))
                }
            }
            .background(ShellTheme.sheetBackground)
            .navigationTitle("Favourite Routes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(ShellTheme.sheetBackground, for: .navigationBar)
        }
        .presentationBackground(ShellTheme.sheetBackground)
    }

    private func row(_ route: ShellFavoriteRouteItem) -> some View {
        HStack(spacing: 12) {
            if editsBuses {
                Image("BusTab").resizable().scaledToFit().frame(width: 22, height: 22).accessibilityHidden(true)
            } else if let line = GOLine.find(code: GORouteLineAlignment.effectiveLine(from: route.from, to: route.to, selectedLineCode: nil)) {
                Image(uiImage: RouteMenuBadgeRenderer.trainIcon(forLineCode: line.code))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: editsBuses ? route.busTitle : "\(route.from.widgetShortName) – \(route.to.widgetShortName)")
                    .font(.body.weight(.semibold))
                if !editsBuses {
                Text([route.title, route.lineName].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // Edit the stored keys directly so unresolvable keys keep their place.
    private func move(from source: IndexSet, to destination: Int) {
        var visible = routes.map(\.id)
        visible.move(fromOffsets: source, toOffset: destination)
        let hidden = keys.filter { !visible.contains($0) }
        keys = visible + hidden
        ShellHaptics.selection()
    }

    private func delete(at offsets: IndexSet) {
        let removed = Set(offsets.map { routes[$0].id })
        keys.removeAll { removed.contains($0) }
        for _ in removed { AppAnalytics.logEvent(.favoriteRouteToggled(saved: false)) }
    }
}
