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
            Image(systemName: "ellipsis")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .overlay { Circle().strokeBorder(ShellTheme.cardBorder, lineWidth: 1) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Bus routes and favourites")
        .popover(isPresented: $isOpen) {
            BusRoutePicker(
                options: options, selected: selected,
                showsNearby: showsNearby, favoriteNumbers: favoriteNumbers,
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
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !showsNearby {
                    actionRow("location", Text(verbatim: String(localized: "bus_filter.nearby", defaultValue: "Nearby buses")),
                              isSelected: false, action: onShowNearby)
                }
                if !favoriteNumbers.isEmpty {
                    Divider().padding(.vertical, 6)
                    header("Favourite buses")
                    BusRouteCircleStrip(
                        routes: favoriteNumbers.map { number in
                            options.first { $0.code == number } ?? .init(code: number, name: number)
                        },
                        selected: selected,
                        favoriteNumbers: favoriteNumbers,
                        onSelect: { onSelect($0) },
                        onToggleFavoriteNumber: onToggleFavoriteNumber
                    )
                }
                Divider().padding(.vertical, 6)
                favoriteRows
                    .postHogMask()
            }
            .padding(.vertical, 10)
        }
        .frame(width: 310)
        .frame(maxHeight: 520)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

struct BusRouteCircleStrip: View {
    private static let badgeSize: CGFloat = 64
    private static let selectionInset: CGFloat = 3
    private static let verticalInset: CGFloat = 3

    let routes: [BusRouteFilterMenu.Option]
    let selected: String?
    let favoriteNumbers: [String]
    let onSelect: (String) -> Void
    let onToggleFavoriteNumber: (String) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(routes) { option in
                        routeCircle(option)
                            .id(option.code)
                    }
                }
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.vertical, Self.verticalInset)
                .contentShape(Rectangle())
                .gesture(BusRouteStripPan())
            }
            .frame(height: Self.badgeSize + 2 * (Self.selectionInset + Self.verticalInset))
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .onChange(of: selected, initial: true) { _, code in
                if let code, routes.contains(where: { $0.code == code }) {
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(code, anchor: .center) }
                }
            }
        }
    }

    private func routeCircle(_ option: BusRouteFilterMenu.Option) -> some View {
        let isSelected = option.code == selected
        let isFavorite = favoriteNumbers.contains(option.code)
        let favoriteTitle: LocalizedStringKey = isFavorite ? "Remove from favourites" : "Add to favourites"

        return Button { onSelect(option.code) } label: {
            JourneyBusRouteBadge(number: option.code, size: Self.badgeSize)
                .padding(Self.selectionInset)
                .overlay {
                    if isSelected {
                        Circle().strokeBorder(ShellTheme.primaryText, lineWidth: 2)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        BusRouteSelectionCheckmark()
                            .offset(x: 2, y: -2)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("GO bus route \(option.code)") + Text(verbatim: ", \(option.name)"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: Text(favoriteTitle)) { onToggleFavoriteNumber(option.code) }
        .contextMenu {
            Button { onToggleFavoriteNumber(option.code) } label: {
                Label(favoriteTitle, systemImage: isFavorite ? "star.slash" : "star")
            }
        }
    }
}

struct BusRouteSelectionCheckmark: View {
    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 22, weight: .bold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(Color.white, Color("TransitGreen"))
            .background(Circle().fill(Color(uiColor: .systemBackground)).padding(1))
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// Keeps drags that start in the strip with its horizontal scroll view.
private struct BusRouteStripPan: UIGestureRecognizerRepresentable {
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator
        return pan
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.y) > abs(velocity.x)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard other is UIPanGestureRecognizer,
                  let strip = gestureRecognizer.view, let container = other.view,
                  strip.isDescendant(of: container) else { return false }
            return other !== scrollPan(for: strip)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard let strip = gestureRecognizer.view else { return false }
            return other === scrollPan(for: strip)
        }

        private func scrollPan(for view: UIView) -> UIPanGestureRecognizer? {
            sequence(first: view, next: { $0.superview })
                .compactMap { ($0 as? UIScrollView)?.panGestureRecognizer }
                .first
        }
    }
}

/// GO logo and bus number in the route's colour.
struct BusRouteCapsule: View {
    let route: String
    @ScaledMetric(relativeTo: .body) private var logoHeight: CGFloat = 10
    @Environment(\.usesSearchBusBadgeColors) private var usesSearchBusBadgeColors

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
        .foregroundStyle(usesSearchBusBadgeColors ? BusRouteTint.searchInk(route) : BusRouteTint.onFill(route))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(usesSearchBusBadgeColors ? BusRouteTint.searchFill(route) : GOBusRouteColor.fill(for: route), in: Capsule())
        .fixedSize()
        .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    @Entry var usesSearchBusBadgeColors = false
}

enum BusRouteTint {
    /// Text on top of the route colour that stays readable.
    static func onFill(_ route: String) -> Color {
        contrastingInk(on: UIColor(hex: GOBusRouteColor.fillHex(for: route)))
    }

    /// The deeper fill used by the original Trip Details circles.
    static func circleFill(_ route: String) -> Color {
        GOBusRouteColor.fill(for: route).mix(with: .black, by: 0.25)
    }

    static func circleInk(_ route: String) -> Color {
        contrastingInk(on: UIColor(circleFill(route)))
    }

    static func searchInk(_ route: String) -> Color {
        GOBusRouteColor.usesOrangeFill(for: route) ? .white : onFill(route)
    }

    /// Search uses the deeper circle tint for the orange routes to support white labels.
    static func searchFill(_ route: String) -> Color {
        GOBusRouteColor.usesOrangeFill(for: route) ? whiteTextFill(route) : GOBusRouteColor.fill(for: route)
    }

    /// Keep the route hue while ensuring white text is readable.
    static func whiteTextFill(_ route: String) -> Color {
        let fill = GOBusRouteColor.fill(for: route)
        if contrast(UIColor(fill), .white) >= 4.5 { return fill }
        for amount in stride(from: 0.25, through: 0.95, by: 0.05) {
            let darker = fill.mix(with: .black, by: amount)
            if contrast(UIColor(darker), .white) >= 4.5 { return darker }
        }
        return .black
    }

    private static func contrastingInk(on fill: UIColor) -> Color {
        contrast(fill, .white) >= 4.5 ? .white : .black
    }

    /// The route colour, lightened on dark surfaces until a shape in it can be seen.
    static func logo(_ route: String) -> Color {
        Color(uiColor: UIColor { logoColor(route, $0) })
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

extension View {
    func busRouteCircle(_ route: String) -> some View {
        modifier(BusRouteCircleStyle(route: route))
    }
}

private struct BusRouteCircleStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let route: String

    func body(content: Content) -> some View {
        content
            .foregroundStyle(BusRouteTint.circleInk(route))
            .background(BusRouteTint.circleFill(route), in: Circle())
            .overlay {
                let opacity = colorScheme == .dark ? 0.68 : 0.35
                Circle().strokeBorder(.white.opacity(contrast == .increased ? max(opacity, 0.85) : opacity))
            }
    }
}
