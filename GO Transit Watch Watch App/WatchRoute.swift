import Foundation
import Combine

/// A from → to corridor shown on the watch. Stored by stop code so it is cheap to persist and to sync later.
struct WatchRoute: Codable, Hashable, Identifiable {
    let fromCode: String
    let toCode: String

    var id: String { "\(fromCode)|\(toCode)" }
    var fromStation: GOStation? { GOStation.station(forStopCode: fromCode) }
    var toStation: GOStation? { GOStation.station(forStopCode: toCode) }
    var reversed: WatchRoute { WatchRoute(fromCode: toCode, toCode: fromCode) }

    var fromName: String { fromStation?.displayName ?? fromCode }
    var toName: String { toStation?.displayName ?? toCode }
    var shortTitle: String { "\(fromCode) → \(toCode)" }
}

/// Routes the watch knows about. Phase 2 seeds this from the shared default corridor (Union ↔ Kitchener);
/// Phase 3 replaces the seed with the favourites the iPhone syncs over WatchConnectivity.
@MainActor
final class WatchRoutesStore: ObservableObject {
    @Published private(set) var routes: [WatchRoute]

    private static let storageKey = "watch.routes.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([WatchRoute].self, from: data),
           !saved.isEmpty {
            routes = saved
        } else {
            let selection = GOTransitWidgetDataLoader(requiresWidgetAccess: false).defaultSelection()
            let primary = WatchRoute(fromCode: selection.fromStation.stopCode, toCode: selection.toStation.stopCode)
            routes = [primary, primary.reversed]
        }
    }

    /// Adopts the iPhone's last route, favourites, recents and saved-trip corridors, in that order.
    func apply(_ payload: WatchSyncPayload) {
        replace(with: payload.routeCodePairs.map { WatchRoute(fromCode: $0.from, toCode: $0.to) })
    }

    func replace(with newRoutes: [WatchRoute]) {
        guard !newRoutes.isEmpty else { return }
        routes = newRoutes
        if let data = try? JSONEncoder().encode(newRoutes) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
