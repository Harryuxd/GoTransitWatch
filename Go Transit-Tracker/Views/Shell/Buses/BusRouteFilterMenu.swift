//
//  BusRouteFilterMenu.swift
//  Go Transit-Tracker
//
//  Buses' version of Routes' line menu, with favourites and a nearby view.
//  A popover rather than a native menu: native menus shrink wide badges, and jump
//  back to the top whenever the board behind them refreshes.
//

import PostHog
import SwiftUI

struct BusRouteFilterMenu: View, Equatable {
    struct Option: Equatable, Identifiable {
        let code: String
        let name: String
        var id: String { code }
    }

    let options: [Option]
    let selected: String?
    let showsNearby: Bool
    let favoriteNumbers: [String]
    var favorites: [ShellFavoriteRouteItem] = []
    var currentFavoriteID: String?
    /// Free riders see a lock; picking one opens the paywall.
    var favoritesLocked = false
    let onSelect: (String?) -> Void
    let onShowNearby: () -> Void
    let onToggleFavoriteNumber: (String) -> Void
    var onSelectFavorite: (ShellFavoriteRouteItem) -> Void = { _ in }
    var onEditFavorites: () -> Void = {}
    @State private var isOpen = false

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.options == rhs.options && lhs.selected == rhs.selected && lhs.favorites == rhs.favorites
            && lhs.showsNearby == rhs.showsNearby && lhs.favoriteNumbers == rhs.favoriteNumbers
            && lhs.currentFavoriteID == rhs.currentFavoriteID && lhs.favoritesLocked == rhs.favoritesLocked
    }

    private var defaultName: String {
        showsNearby
            ? String(localized: "bus_filter.nearby", defaultValue: "Nearby buses")
            : String(localized: "All buses")
    }

    /// One option per bus number; "21A" and "21E" are both "21".
    static func options(from routes: [ShellRouteEntry]) -> [Option] {
        var names: [String: String] = [:]
        for route in routes where route.kind == .bus {
            let digits = String(route.code.prefix { $0.isNumber })
            let base = digits.isEmpty ? route.code : digits
            if names[base] == nil || route.code == base { names[base] = route.menuTitle }
        }
        return names.map { Option(code: $0.key, name: $0.value) }
            .sorted { $0.code.localizedStandardCompare($1.code) == .orderedAscending }
    }

    static func matches(_ route: String?, filter: String?) -> Bool {
        guard let filter else { return true }
        guard let route else { return false }
        let digits = String(route.prefix { $0.isNumber })
        return (digits.isEmpty ? route : digits) == filter
    }

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 8) {
                if let selected {
                    BusRouteCapsule(route: selected)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                } else {
                    Text(verbatim: defaultName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
            .frame(minHeight: 22)
            .padding(.horizontal, 14)
            .padding(.vertical, selected == nil ? 10 : 7)
            .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1) }
            .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Bus route")
        .accessibilityValue(selected ?? defaultName)
        .popover(isPresented: $isOpen) {
            BusRoutePicker(
                options: options, selected: selected,
                defaultName: defaultName, showsNearby: showsNearby, favoriteNumbers: favoriteNumbers,
                favorites: favorites, currentFavoriteID: currentFavoriteID, favoritesLocked: favoritesLocked,
                onSelect: { code in
                    isOpen = false
                    onSelect(code)
                },
                onShowNearby: {
                    isOpen = false
                    onShowNearby()
                },
                onToggleFavoriteNumber: onToggleFavoriteNumber,
                onSelectFavorite: { route in dismissThen { onSelectFavorite(route) } },
                onEditFavorites: { dismissThen(onEditFavorites) }
            )
            .presentationCompactAdaptation(.popover)
            .appPreferredColorScheme()
        }
    }

    /// A sheet can't open until the popover has gone.
    private func dismissThen(_ action: @escaping () -> Void) {
        isOpen = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            action()
        }
    }
}

private struct BusRoutePicker: View {
    let options: [BusRouteFilterMenu.Option]
    let selected: String?
    let defaultName: String
    let showsNearby: Bool
    let favoriteNumbers: [String]
    let favorites: [ShellFavoriteRouteItem]
    let currentFavoriteID: String?
    let favoritesLocked: Bool
    let onSelect: (String?) -> Void
    let onShowNearby: () -> Void
    let onToggleFavoriteNumber: (String) -> Void
    let onSelectFavorite: (ShellFavoriteRouteItem) -> Void
    let onEditFavorites: () -> Void

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(ShellTheme.secondaryText)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var favoriteRows: some View {
        header("Favourite Routes")
        if favorites.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("No favourites yet").foregroundStyle(ShellTheme.primaryText)
                Text("Tap the star on Buses to save one.").foregroundStyle(ShellTheme.secondaryText)
            }
            .font(.subheadline)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
        } else {
            ForEach(favorites) { route in
                actionRow(favoritesLocked ? "lock.fill" : "star.fill", Text(verbatim: route.busTitle),
                          isSelected: route.id == currentFavoriteID) { onSelectFavorite(route) }
            }
            actionRow(favoritesLocked ? "lock.fill" : "pencil", Text("Edit Favourites"), isSelected: false, action: onEditFavorites)
        }
    }

    private func actionRow(_ symbol: String, _ title: Text, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.body)
                    .foregroundStyle(symbol == "star.fill" ? Color("StatusWarningIcon") : ShellTheme.primaryText)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                title
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(ShellTheme.primaryText)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !showsNearby {
                        actionRow("location", Text(verbatim: String(localized: "bus_filter.nearby", defaultValue: "Nearby buses")),
                                  isSelected: false, action: onShowNearby)
                        Divider().padding(.vertical, 6)
                    }
                    if !favoriteNumbers.isEmpty {
                        header("Favourite buses")
                        ForEach(favoriteNumbers, id: \.self) { number in
                            row(code: number, name: options.first { $0.code == number }?.name ?? number)
                                .id(number)
                        }
                        Divider().padding(.vertical, 6)
                    }
                    if currentFavoriteID != nil || !favorites.isEmpty {
                        favoriteRows
                            .postHogMask()
                        Divider().padding(.vertical, 6)
                    }
                    header("Bus Routes")
                    row(code: nil, name: defaultName)
                    ForEach(options.filter { !favoriteNumbers.contains($0.code) }) { option in
                        row(code: option.code, name: option.name).id(option.code)
                    }
                }
                .padding(.vertical, 10)
            }
            .onAppear {
                if let selected { proxy.scrollTo(selected, anchor: .center) }
            }
        }
        .frame(width: 310)
        .frame(maxHeight: 520)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func row(code: String?, name: String) -> some View {
        HStack(spacing: 0) {
            selectRow(code: code, name: name)
            if let code {
                let isFavorite = favoriteNumbers.contains(code)
                Button {
                    onToggleFavoriteNumber(code)
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(isFavorite ? Color("StatusWarningIcon") : ShellTheme.secondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isFavorite ? "Remove from favourites" : "Add to favourites")
                .accessibilityValue(Text("GO bus route \(code)"))
                .padding(.trailing, 8)
            }
        }
    }

    private func selectRow(code: String?, name: String) -> some View {
        Button { onSelect(code) } label: {
            HStack(spacing: 12) {
                Group {
                    if let code {
                        BusRouteCapsule(route: code)
                    } else {
                        Image(systemName: showsNearby ? "location" : "circle.grid.2x2").font(.title3)
                    }
                }
                .frame(minWidth: 76, alignment: .leading)
                Text(verbatim: name)
                    .font(.subheadline.weight(code == selected ? .semibold : .regular))
                    .foregroundStyle(ShellTheme.primaryText)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if code == selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .accessibilityHidden(true)
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, code == nil ? 18 : 0)
            .padding(.vertical, 8)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(code.map { Text("GO bus route \($0)") + Text(verbatim: ", \(name)") } ?? Text(verbatim: name))
        .accessibilityAddTraits(code == selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// GO logo and bus number in the route's colour.
struct BusRouteCapsule: View {
    let route: String
    @ScaledMetric(relativeTo: .body) private var logoHeight: CGFloat = 10

    var body: some View {
        HStack(spacing: 5) {
            Image("GO_Transit_white")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: logoHeight)
            Text(verbatim: route)
                .font(.system(.body, weight: .heavy))
        }
        .foregroundStyle(BusRouteTint.onFill(route))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(GOBusRouteColor.fill(for: route), in: Capsule())
        .fixedSize()
        .accessibilityHidden(true)
    }
}

enum BusRouteTint {
    /// Text on top of the route colour that stays readable.
    static func onFill(_ route: String) -> Color {
        contrast(UIColor(hex: GOBusRouteColor.fillHex(for: route)), .white) >= 4.5 ? .white : .black
    }

    /// The route colour, lightened on dark surfaces until a shape in it can be seen.
    static func logo(_ route: String) -> Color {
        Color(uiColor: UIColor { logoColor(route, $0) })
    }

    /// Text on top of `logo`.
    static func logoInk(_ route: String) -> Color {
        Color(uiColor: UIColor { traits in
            let fill = logoColor(route, traits)
            return contrast(fill, .white) >= contrast(fill, .black) || contrast(fill, .white) >= 4.5 ? .white : .black
        })
    }

    private static func logoColor(_ route: String, _ traits: UITraitCollection) -> UIColor {
            let base = UIColor(hex: GOBusRouteColor.fillHex(for: route))
            guard traits.userInterfaceStyle == .dark else { return base }
            let surface = UIColor(ShellTheme.cardBackground).resolvedColor(with: traits)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            base.getRed(&r, green: &g, blue: &b, alpha: &a)
            for step in stride(from: CGFloat(0), through: 1, by: 0.05) {
                let mixed = UIColor(red: r + (1 - r) * step, green: g + (1 - g) * step, blue: b + (1 - b) * step, alpha: 1)
                if contrast(mixed, surface) >= 3 { return mixed }
            }
            return .white
    }

    /// Darken the route color for white marks or text on top.
    static func tile(_ route: String, minimumContrast: Double = 3) -> Color {
        let base = UIColor(hex: GOBusRouteColor.fillHex(for: route))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 0
        base.getRed(&r, green: &g, blue: &b, alpha: &alpha)
        for step in stride(from: CGFloat(0), through: 1, by: 0.05) {
            let mixed = UIColor(red: r * (1 - step), green: g * (1 - step), blue: b * (1 - step), alpha: 1)
            if contrast(mixed, .white) >= minimumContrast { return Color(uiColor: mixed) }
        }
        return .black
    }

    static func contrast(_ a: UIColor, _ b: UIColor) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private static func luminance(_ color: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func channel(_ value: CGFloat) -> Double {
            value <= 0.03928 ? Double(value) / 12.92 : pow((Double(value) + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }
}
