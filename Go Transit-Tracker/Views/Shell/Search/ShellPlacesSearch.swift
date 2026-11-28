//
//  ShellPlacesSearch.swift
//  Go Transit-Tracker
//
//  Trial Search design: one field in a green header that becomes From and To, with
//  favourites, recents, stops and Apple Maps places in one list.
//

import PostHog
import SwiftUI

enum ShellPlacesStyle {
    /// Deep green, and the app's lime in dark mode.
    static let header = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(ShellTheme.accent).resolvedColor(with: traits)
            : UIColor(red: 0, green: 0.42, blue: 0.23, alpha: 1)
    })
    /// Chosen From and To chips.
    static let headerChip = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(ShellTheme.onAccent).resolvedColor(with: traits)
            : UIColor.white.withAlphaComponent(0.18)
    })
    /// Everything on the header: white on green, dark on lime.
    static let headerInk = ShellTheme.onAccent
    /// Standalone icons: black, or the app's lime in dark mode.
    static let ink = Color(uiColor: UIColor { traits in
        UIColor(traits.userInterfaceStyle == .dark ? ShellTheme.accent : ShellTheme.primaryText).resolvedColor(with: traits)
    })
    /// From and To fields: a deeper lime on the lime header, black on the green one.
    static let headerField = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.37, green: 0.54, blue: 0.12, alpha: 0.35)
            : UIColor.black.withAlphaComponent(0.2)
    })
    static let rowTextLeading: CGFloat = 76
    static let headerInset: CGFloat = 16
    static let resultUnderlap: CGFloat = 16
    static let endpointMarkerWidth: CGFloat = 26
    static var endpointMarkerCenter: CGFloat { headerInset + endpointMarkerWidth / 2 }
}

// MARK: - Header

struct ShellPlacesSearchHeader<DateCapsule: View, RouteChip: View>: View {
    @ObservedObject var model: ShellAddRouteModel
    @Environment(\.colorScheme) private var colorScheme
    var focus: FocusState<Bool>.Binding
    let showsSettings: Bool
    let collapsePanel: (() -> Void)?
    let onSubmit: () -> Void
    let onSwap: () -> Void
    let onClose: () -> Void
    let onSettings: () -> Void
    let filtersAreOn: Bool
    let onFilter: () -> Void
    @ViewBuilder let dateCapsule: DateCapsule
    /// The bus or line being searched; opens the list of routes.
    @ViewBuilder let routeChip: RouteChip

    static var dateCapsuleHeight: CGFloat { 44 }
    private var showsResults: Bool { model.step == .result }


    private var isRoute: Bool { model.selectedRoute != nil }

    var body: some View {
        Group {
            switch model.step {
            case .entry: search
            case .place: placeTitle
            default: directions
            }
        }
        .padding(.horizontal, ShellPlacesStyle.headerInset)
        .shellTabHeaderTopPadding()
        .padding(.bottom, 14)
        // Room for the top half of the date capsule; the other half hangs below the green.
        .padding(.bottom, Self.dateCapsuleHeight)
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .background {
            ShellPlacesStyle.header
                .padding(.bottom, Self.dateCapsuleHeight / 2)
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 8) {
                if model.step != .entry {
                    floatingButton("xmark", label: "Clear search", action: onClose)
                }
                if showsResults { Spacer(minLength: 4) }
                dateCapsule
                    .lineLimit(1)
                    .padding(.horizontal, 18)
                    .modifier(floating(Capsule()))
                if showsResults {
                    floatingButton("line.3.horizontal.decrease", label: "Filters", action: onFilter)
                        .overlay(alignment: .topTrailing) {
                            if filtersAreOn {
                                Circle()
                                    .fill(Color("StatusWarningIcon"))
                                    .frame(width: 12, height: 12)
                                    .accessibilityHidden(true)
                            }
                        }
                        .accessibilityValue(filtersAreOn ? Text("On") : Text("Off"))
                }
            }
            .padding(.horizontal, ShellPlacesStyle.headerInset)
        }
        .padding(.bottom, showsResults ? -ShellPlacesStyle.resultUnderlap : 0)
    }

    private func floating<S: Shape>(_ shape: S) -> ShellFloatingHeaderChrome<S> {
        ShellFloatingHeaderChrome(shape: shape, height: Self.dateCapsuleHeight)
    }

    private func floatingButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(ShellPlacesStyle.ink)
                .frame(width: Self.dateCapsuleHeight)
                .modifier(floating(Circle()))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var placeTitle: some View {
        Text(verbatim: model.shownPlace?.name ?? "")
            .font(.title3.weight(.semibold))
            .foregroundStyle(ShellPlacesStyle.headerInk)
            .lineLimit(2)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .shellClearsStatusColumn()
            .postHogMask()
    }

    private var search: some View {
        HStack(spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(ShellPlacesStyle.headerInk.opacity(0.95))
                    .accessibilityHidden(true)
                field("", text: $model.query)
                    .font(.title3.weight(.semibold))
                    .accessibilityLabel("Search buses, trains, routes or addresses")
                    .overlay(alignment: .leading) {
                        if model.query.isEmpty {
                            ShellRotatingSearchPrompt()
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(ShellPlacesStyle.headerInk.opacity(0.95))
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                if !model.query.isEmpty { clearButton { model.query = "" } }
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = true }
            trailingButtons
        }
        .shellClearsStatusColumn()
    }

    private var directions: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let route = model.selectedRoute {
                VStack(spacing: 8) {
                    routeChip
                    Text(verbatim: route.menuTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ShellPlacesStyle.headerInk)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity)
            }
            HStack(spacing: 10) {
                VStack(spacing: 6) {
                    endpointIcon(isCurrentLocation: model.fromIsCurrentLocation, isFrom: true)
                    Capsule().fill(ShellPlacesStyle.headerInk.opacity(0.4)).frame(width: 3)
                    endpointIcon(isCurrentLocation: model.toIsCurrentLocation, isFrom: false)
                }
                .foregroundStyle(ShellPlacesStyle.headerInk)
                .padding(.vertical, 14)
                .frame(width: ShellPlacesStyle.endpointMarkerWidth)
                .accessibilityHidden(true)

                VStack(spacing: 8) {
                    endpoint(isFrom: true)
                    endpoint(isFrom: false)
                }
                if model.step == .result, !isRoute, model.pickedStop == nil {
                    iconButton("arrow.up.arrow.down", label: "Swap departure and destination", action: onSwap)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .shellClearsStatusColumn()
        .postHogMask()
    }

    /// The location arrow only ever means the rider's own location.
    @ViewBuilder
    private func endpointIcon(isCurrentLocation: Bool, isFrom: Bool) -> some View {
        if isCurrentLocation {
            Image(systemName: "location.fill").font(.footnote)
        } else if isFrom {
            Circle().strokeBorder(lineWidth: 3).frame(width: 13, height: 13)
        } else {
            ShellPlaceIcon(symbol: "mappin.circle.fill", height: 18)
        }
    }

    private func isActive(_ isFrom: Bool) -> Bool {
        isFrom ? model.step == .corridorFrom || model.step == .routeBoarding
            : model.step == .corridorTo || model.step == .routeDestination
    }

    @ViewBuilder
    private func endpoint(isFrom: Bool) -> some View {
        let chosen = isFrom ? model.fromTitle : model.toTitle
        let text = isRoute ? $model.routeStopQuery : $model.innerStopQuery
        let prompt = isFrom ? String(localized: "From") : String(localized: "To")
        HStack(spacing: 8) {
            if isActive(isFrom) {
                field(prompt, text: text)
                    .accessibilityLabel(isFrom ? Text("From") : Text("To"))
                    .font(.body.weight(.semibold))
                    .padding(.leading, 8)
                if !text.wrappedValue.isEmpty { clearButton { text.wrappedValue = "" } }
            } else {
                Button { isFrom ? model.editFrom() : model.editTo() } label: {
                    Text(verbatim: chosen ?? prompt)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(chosen == nil ? ShellPlacesStyle.headerInk.opacity(0.75) : .white)
                        .lineLimit(1)
                        .padding(.horizontal, chosen == nil ? 8 : 14)
                        .padding(.vertical, 7)
                        .background(ShellPlacesStyle.headerChip.opacity(chosen == nil ? 0 : 1), in: Capsule())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // A bus's later stops depend on where the rider gets on.
                .disabled(!isFrom && isRoute && model.boardingStop == nil)
                .accessibilityLabel(isFrom ? "From" : "To")
                .accessibilityValue(chosen ?? String(localized: "Choose stop"))
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 48)
        // Pressed into the header: a soft shadow just inside the top and edges.
        .background(Capsule().fill(ShellPlacesStyle.headerField.shadow(.inner(color: .black.opacity(0.5), radius: 4, x: 0, y: 2))))
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField("", text: text, prompt: Text(verbatim: placeholder).foregroundStyle(ShellPlacesStyle.headerInk.opacity(0.75)))
            .postHogMask()
            .foregroundStyle(ShellPlacesStyle.headerInk)
            .tint(ShellPlacesStyle.headerInk)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.words)
            .submitLabel(.search)
            .focused(focus)
            .onSubmit(onSubmit)
    }

    private func clearButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .font(.body)
                .foregroundStyle(ShellPlacesStyle.headerInk.opacity(0.8))
                .frame(width: 32, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear")
    }

    @ViewBuilder
    private var trailingButtons: some View {
        if showsSettings {
            ShellHiddenWhileSettingsOpen { iconButton("gear", label: "Settings", action: onSettings) }
        }
        if let collapsePanel { ShellPanelCollapseButton(action: collapsePanel).environment(\.colorScheme, colorScheme == .dark ? .light : .dark) }
    }

    private func iconButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .foregroundStyle(ShellPlacesStyle.headerInk)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct ShellFloatingHeaderChrome<S: Shape>: ViewModifier {
    let shape: S
    let height: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(height: height)
            .background(ShellTheme.cardBackground, in: shape)
            .overlay { shape.stroke(ShellTheme.cardBorder, lineWidth: 1) }
            .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
    }
}

/// "Search buses", "Search trains", "Search routes", "Search an address". Only the part that differs
/// moves, so "Search" stays put in whichever place the language puts it.
struct ShellRotatingSearchPrompt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0

    private let parts = Self.split([
        String(localized: "Search buses", comment: "Rotating search prompt. Start or end it with the same word as the others."),
        String(localized: "Search trains", comment: "Rotating search prompt. Start or end it with the same word as the others."),
        String(localized: "Search routes", comment: "Rotating search prompt. Start or end it with the same word as the others."),
        String(localized: "Search an address", comment: "Rotating search prompt. Start or end it with the same word as the others."),
    ])

    /// Words shared by every phrase at the start and end, and what's left of each.
    static func split(_ phrases: [String]) -> (prefix: String, middles: [String], suffix: String) {
        // Chinese has no spaces, so compare characters there.
        let spaced = phrases.allSatisfy { $0.contains(" ") }
        let words = phrases.map { phrase in spaced ? phrase.components(separatedBy: " ") : phrase.map(String.init) }
        let joiner = spaced ? " " : ""
        let shortest = (words.map(\.count).min() ?? 1) - 1
        guard let first = words.first, shortest >= 0 else { return ("", phrases, "") }
        var start = 0
        while start < shortest, words.allSatisfy({ $0[start] == first[start] }) { start += 1 }
        var end = 0
        while end < shortest - start, words.allSatisfy({ $0[$0.count - 1 - end] == first[first.count - 1 - end] }) { end += 1 }
        let middles = words.map { $0[start..<($0.count - end)].joined(separator: joiner) }
        return (first.prefix(start).joined(separator: joiner) + (start > 0 ? joiner : ""), middles,
                (end > 0 ? joiner : "") + first.suffix(end).joined(separator: joiner))
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: parts.prefix)
            Text(verbatim: parts.middles[index])
                .id(index)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .move(edge: .top).combined(with: .opacity)
                ))
            Text(verbatim: parts.suffix)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        // Full width, so a longer phrase isn't clipped while it slides in.
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        .clipped()
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.6))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                    index = (index + 1) % parts.middles.count
                }
            }
        }
    }
}

// MARK: - List

struct ShellPlacesSearchList: View {
    @ObservedObject var model: ShellAddRouteModel
    @ObservedObject var places: PlaceSearchService
    @EnvironmentObject private var settings: AppSettings
    let recentTrips: [ShellRecentSearch]
    let canUseCurrentLocation: Bool
    /// False when the rider hit the paywall instead.
    let gate: () -> Bool
    let onCurrentLocation: () -> Void
    let onPick: (SearchPlace) -> Void
    let onSuggestion: (PlaceSuggestion, ShellPlaceAction) -> Void
    let onDirections: (SearchPlace) -> Void
    let onNearby: (SearchPlace) -> Void

    private var isEntry: Bool { model.step == .entry || model.step == .routeSearch }
    private var query: String { isEntry ? model.query : model.innerStopQuery }
    private var isEmpty: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }
    private var stops: [GOStopEntry] { isEntry ? (isEmpty ? [] : model.stopResults) : model.innerStopResults }

    private func matches(_ place: SearchPlace) -> Bool {
        isEmpty || SearchText.normalized("\(place.name) \(place.address)").contains(SearchText.normalized(query))
    }

    private var favorites: [SearchPlace] { settings.favoritePlaces.filter(matches) }
    private var recents: [SearchPlace] {
        settings.recentPlaces.filter { matches($0) && !settings.isFavoritePlace($0) }.prefix(isEmpty ? 6 : 2).map { $0 }
    }
    private var leadRoutes: [ShellRouteEntry] { isEntry && !isEmpty ? Array(model.routeResults.prefix(2)) : [] }
    private var otherRoutes: [ShellRouteEntry] {
        isEntry ? (isEmpty ? model.routeResults : Array(model.routeResults.dropFirst(2).prefix(6))) : []
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                cards
                if !isEntry, isEmpty, canUseCurrentLocation {
                    ShellPlaceRow(symbol: "location.fill", title: String(localized: "Current location"),
                                  subtitle: String(localized: "Uses the closest GO stop")) { if gate() { onCurrentLocation() } }
                }
                if isEntry, isEmpty { trips }
                section("RECENT", recents.map { .place($0) })
                routes
                if !stops.isEmpty {
                    header(isEmpty ? "POPULAR STOPS" : "STOPS AND STATIONS")
                    ForEach(stops) { stopRow($0) }
                }
                if !isEmpty { mapResults }
                Color.clear.frame(height: ShellTheme.chromeInset)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .background(ShellTheme.sheetBackground)
    }

    // MARK: Cards

    private var cards: some View {
        VStack(spacing: 10) {
            ForEach(favorites.prefix(isEmpty ? 12 : 3)) { place in
                HStack(spacing: 0) {
                    Button { if gate() { onPick(place) } } label: {
                        cardLabel(symbol: "star.fill", title: place.name, subtitle: place.address, ink: ShellTheme.primaryText)
                    }
                    .buttonStyle(.plain)
                    menu(for: place)
                }
                .background(ShellTheme.cardBackground, in: shape)
                .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
                .postHogMask()
            }
            ForEach(leadRoutes) { route in
                Button { if gate() { model.selectRoute(route) } } label: { routeCard(route) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .padding(.top, 10)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    private func cardLabel(symbol: String, title: String, subtitle: String?, ink: Color) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(ShellPlacesStyle.ink)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.headline)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle).font(.subheadline).foregroundStyle(ShellTheme.secondaryText)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
    }

    private func routeCard(_ route: ShellRouteEntry) -> some View {
        let isBus = route.kind == .bus
        let fill = isBus ? GOBusRouteColor.fill(for: route.code) : (GOLine.find(code: route.code)?.displayColor ?? ShellPlacesStyle.header)
        let ink: Color = BusRouteTint.contrast(UIColor(fill).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)), .white) >= 4.5 ? .white : .black
        return HStack(spacing: 16) {
            Group {
                if isBus {
                    Image("BusTab").renderingMode(.template).resizable().scaledToFit().frame(width: 32, height: 32)
                } else {
                    Image("GO_Transit_white").renderingMode(.template).resizable().scaledToFit().frame(width: 34)
                }
            }
            .frame(width: 36)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: isBus ? "\(route.code) · GO Bus" : "\(route.code) · GO Train").font(.headline)
                Text(verbatim: route.menuTitle).font(.subheadline)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
        .frame(minHeight: 64)
        .background(fill, in: shape)
        // The published line colours; their dark versions are too pale for a solid card.
        .environment(\.colorScheme, .light)
        .contentShape(shape)
    }

    // MARK: Sections

    private enum Item: Identifiable {
        case place(SearchPlace)
        var id: String { switch self { case .place(let place): place.id } }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ items: [Item]) -> some View {
        if !items.isEmpty {
            header(title)
            ForEach(items) { item in
                switch item {
                case .place(let place): placeRow(place)
                }
            }
        }
    }

    @ViewBuilder
    private var trips: some View {
        if !recentTrips.isEmpty {
            header("RECENT TRIPS")
            ForEach(recentTrips) { trip in
                ShellPlaceRow(symbol: "clock.arrow.circlepath", title: "\(trip.fromName) \u{2192} \(trip.toName)",
                              subtitle: trip.directionName ?? "") { if gate() { model.startFromRecent(trip) } }
                    .postHogMask()
            }
        }
        if !recentTrips.isEmpty || !recents.isEmpty {
            Button("Clear History") { withAnimation(.easeOut(duration: 0.2)) { settings.clearShellRecentSearches() } }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ShellTheme.accent)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                .padding(.horizontal, ShellTheme.horizontalPadding)
        }
    }

    @ViewBuilder
    private var routes: some View {
        if !otherRoutes.isEmpty {
            header("ROUTES AND LINES")
            ForEach(otherRoutes) { route in
                ShellPlaceRow(title: route.menuTitle, subtitle: route.subtitle, isCompact: true) {
                    if route.kind == .bus { BusRouteCapsule(route: route.code).scaleEffect(0.88) }
                    else { GOLineBadge(lineCode: route.code, logoHeight: 13, fontSize: 13) }
                } action: {
                    if gate() { model.selectRoute(route) }
                } trailing: {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .padding(.trailing, 12)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    @ViewBuilder
    private var mapResults: some View {
        if !places.suggestions.isEmpty {
            header("SEARCH RESULTS")
            ForEach(places.suggestions) { suggestion in
                ShellPlaceRow(symbol: "mappin.circle.fill", title: suggestion.title, subtitle: suggestion.subtitle) {
                    if gate() { onSuggestion(suggestion, .pick) }
                } trailing: {
                    Menu {
                        Button("Get directions", systemImage: "arrow.turn.up.right") { if gate() { onSuggestion(suggestion, .directions) } }
                        Button("Show stops nearby", systemImage: "mappin") { if gate() { onSuggestion(suggestion, .nearby) } }
                        Button("Add to favourites", systemImage: "star.fill") { if gate() { onSuggestion(suggestion, .favorite) } }
                    } label: { ShellMoreDots() }
                    .accessibilityLabel("More")
                }
            }
        } else if places.isSearching {
            header("SEARCH RESULTS")
            ForEach(0..<3, id: \.self) { _ in
                ShellSkeleton.block(width: 220, height: 16)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    .padding(.leading, ShellPlacesStyle.rowTextLeading)
                    .shimmering()
                    .accessibilityHidden(true)
            }
        } else if places.failed {
            note("Couldn't load places. Check your connection and try again.")
        } else if stops.isEmpty, leadRoutes.isEmpty, favorites.isEmpty, recents.isEmpty {
            note("No matches for \u{201C}\(query)\u{201D}")
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(ShellTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(ShellTheme.horizontalPadding)
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(ShellTheme.secondaryText)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 24)
    }

    // MARK: Rows

    private func placeRow(_ place: SearchPlace) -> some View {
        Group {
            if let code = place.stopCode, let entry = GOStopSearchCatalog.shared.entry(forCode: code) {
                stopRow(entry)
            } else {
                ShellPlaceRow(symbol: "mappin.circle.fill", title: place.name, subtitle: place.address) {
                    if gate() { onPick(place) }
                } trailing: { menu(for: place) }
            }
        }
        .postHogMask()
    }

    private func stopRow(_ entry: GOStopEntry) -> some View {
        let place = model.place(for: entry)
        return ShellPlaceRow(title: entry.name, subtitle: entry.kind.label, routes: model.servingRouteCodes(for: entry)) {
            if entry.kind.isRail {
                Image("GO_Transit_white").renderingMode(.template).resizable().scaledToFit().frame(width: 32)
            } else {
                Image("BusTab").renderingMode(.template).resizable().scaledToFit().frame(width: 30, height: 30)
            }
        } action: {
            if gate() { onPick(place) }
        } trailing: {
            menu(for: place)
        }
        .task(id: entry.code) { await model.loadServingRoutes(for: entry) }
    }

    private func menu(for place: SearchPlace) -> some View {
        let isFavorite = settings.isFavoritePlace(place)
        return Menu {
            Button("Get directions", systemImage: "arrow.turn.up.right") { if gate() { onDirections(place) } }
            Button("Show stops nearby", systemImage: "mappin") { if gate() { onNearby(place) } }
            Button(isFavorite ? "Remove from favourites" : "Add to favourites",
                   systemImage: isFavorite ? "star.slash" : "star.fill") {
                guard gate() else { return }
                ShellHaptics.selection()
                settings.toggleFavoritePlace(place)
            }
        } label: { ShellMoreDots() }
        .accessibilityLabel("More")
    }
}

enum ShellPlaceAction { case pick, directions, nearby, favorite }

private struct ShellMoreDots: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.title3.weight(.bold))
            .foregroundStyle(ShellTheme.secondaryText)
            .frame(width: 52, height: 52)
            .contentShape(Rectangle())
    }
}

struct ShellPlaceRow<Icon: View, Trailing: View>: View {
    let title: String
    let subtitle: String
    var routes: [String] = []
    /// Smaller title and subtitle, for route and line rows.
    var isCompact = false
    @ViewBuilder let icon: Icon
    let action: () -> Void
    @ViewBuilder let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 0) {
                    icon
                        .foregroundStyle(ShellPlacesStyle.ink)
                        .frame(width: ShellPlacesStyle.rowTextLeading)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: title)
                            .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                            .foregroundStyle(ShellTheme.primaryText)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        if !routes.isEmpty {
                            ShellServingRoutes(codes: routes)
                        } else if !subtitle.isEmpty {
                            Text(verbatim: subtitle)
                                .font(isCompact ? .footnote : .subheadline)
                                .foregroundStyle(ShellTheme.secondaryText)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 10)
                .frame(minHeight: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            trailing
        }
        .padding(.trailing, 8)
    }
}

extension ShellPlaceRow where Icon == AnyView, Trailing == EmptyView {
    init(symbol: String, title: String, subtitle: String, action: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, icon: { AnyView(ShellPlaceIcon(symbol: symbol)) },
                  action: action, trailing: { EmptyView() })
    }
}

extension ShellPlaceRow where Trailing == EmptyView {
    init(title: String, subtitle: String, @ViewBuilder icon: () -> Icon, action: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, icon: icon, action: action, trailing: { EmptyView() })
    }
}

extension ShellPlaceRow where Icon == AnyView {
    init(symbol: String, title: String, subtitle: String, action: @escaping () -> Void, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, subtitle: subtitle, icon: { AnyView(ShellPlaceIcon(symbol: symbol)) },
                  action: action, trailing: trailing)
    }
}

/// Line squares, then bus numbers in circles, one line with a "+" when there are more.
private struct ShellServingRoutes: View {
    let codes: [String]
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 32

    private var lines: [String] { codes.filter { GOLine.find(code: $0) != nil || $0 == UPExpressBrand.routeID } }
    private var buses: [String] { codes.filter { !lines.contains($0) } }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(lines.count, buses.count)
            row(lines.count, min(5, buses.count))
            row(min(4, lines.count), min(3, buses.count))
            row(min(2, lines.count), min(2, buses.count))
            row(min(1, lines.count), min(1, buses.count))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: codes.joined(separator: ", ")))
    }

    private func row(_ lineCount: Int, _ busCount: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(lines.prefix(lineCount), id: \.self) { code in
                Text(verbatim: code)
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .frame(minWidth: size, minHeight: size)
                    .background(GOLine.find(code: code)?.displayColor ?? Color("TransitGreen"), in: RoundedRectangle(cornerRadius: 4))
                    .environment(\.colorScheme, .light)
            }
            if lineCount < lines.count { plus }
            ForEach(buses.prefix(busCount), id: \.self) { code in
                Text(verbatim: code)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(BusRouteTint.logoInk(code))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 3)
                    .frame(width: size, height: size)
                    .background(BusRouteTint.logo(code), in: Circle())
            }
            if busCount < buses.count { plus }
        }
        .fixedSize()
    }

    private var plus: some View {
        Image(systemName: "plus")
            .font(.footnote.weight(.heavy))
            .foregroundStyle(ShellTheme.secondaryText)
            .frame(width: size, height: size)
            .background(ShellTheme.fieldBackground, in: Circle())
    }
}

// MARK: - Place page

/// GO stops closest to a place.
struct ShellPlaceStopsList: View {
    let place: SearchPlace
    let stops: [PlaceStop]
    let isLoading: Bool
    let onDirections: () -> Void
    let onStop: (PlaceStop) -> Void
    let routes: (GOStopEntry) -> [String]
    let load: (GOStopEntry) async -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: place.name).font(.title3.weight(.bold)).foregroundStyle(ShellTheme.primaryText)
                    if !place.address.isEmpty {
                        Text(verbatim: place.address).font(.subheadline).foregroundStyle(ShellTheme.secondaryText)
                    }
                    Button(action: onDirections) {
                        Label("Get directions", systemImage: "arrow.turn.up.right")
                            .font(.headline)
                            .foregroundStyle(ShellTheme.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(ShellTheme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 12)
                }
                .padding(16)
                Text("CLOSEST GO STOPS")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .padding(.horizontal, 16)
                    .accessibilityAddTraits(.isHeader)
                if stops.isEmpty, !isLoading {
                    Text("No GO stops near this place.")
                        .font(.subheadline)
                        .foregroundStyle(ShellTheme.secondaryText)
                        .padding(16)
                }
                ForEach(stops) { stop in
                    ShellPlaceRow(title: stop.entry.name, subtitle: "", routes: routes(stop.entry)) {
                        Image(systemName: stop.entry.kind.systemImage).font(.title3)
                    } action: { onStop(stop) } trailing: {
                        Text(verbatim: GOStopProximity.text(forDistance: stop.distance))
                            .font(.caption)
                            .foregroundStyle(ShellTheme.secondaryText)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 84)
                            .padding(.trailing, 8)
                    }
                    .accessibilityHint("Plans a trip from this stop")
                    .task(id: stop.entry.code) { await load(stop.entry) }
                }
                Color.clear.frame(height: ShellTheme.chromeInset)
            }
        }
        .background(ShellTheme.sheetBackground)
    }
}

/// SF Symbols has no plain filled map pin.
struct ShellPlaceIcon: View {
    let symbol: String
    var height: CGFloat = 30

    var body: some View {
        if symbol == "mappin.circle.fill" {
            ShellPinShape().fill(style: FillStyle(eoFill: true)).frame(width: height * 0.8, height: height)
        } else {
            Image(systemName: symbol).font(.title2)
        }
    }
}

private struct ShellPinShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.width / 2
        let c = CGPoint(x: rect.midX, y: rect.minY + r)
        var path = Path()
        path.addArc(center: c, radius: r, startAngle: .degrees(155), endAngle: .degrees(25), clockwise: false)
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: c.x + r * 0.75, y: rect.minY + rect.height * 0.8))
        path.addQuadCurve(to: CGPoint(x: c.x + r * cos(.pi * 155 / 180), y: c.y + r * sin(.pi * 155 / 180)),
                          control: CGPoint(x: c.x - r * 0.75, y: rect.minY + rect.height * 0.8))
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: c.x - r * 0.33, y: c.y - r * 0.33, width: r * 0.66, height: r * 0.66))
        return path
    }
}
