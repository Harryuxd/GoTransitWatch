import Foundation
import Combine
import WatchKit

/// Loads next departures for one route straight from Metrolinx (no iPhone needed), via the same
/// loader the iOS widgets use.
@MainActor
final class WatchDeparturesModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    /// Free riders see the next two trains, matching the iPhone app's `freeTripLimit`.
    static let freeRowLimit = 2

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var departures: [WidgetDepartureItem] = []
    @Published private(set) var isLimitedToFree = false
    @Published private(set) var lastUpdated: Date?
    /// True when the last refresh failed and the rows on screen are from an earlier successful load.
    @Published private(set) var isStale = false

    /// Last good result per route, so reopening a route (or a failed refresh) still shows trains.
    private static var cache: [String: (items: [WidgetDepartureItem], updated: Date)] = [:]

    let route: WatchRoute
    let timeFormat: AppSettings.TimeFormat
    private let loader = GOTransitWidgetDataLoader(requiresWidgetAccess: false)

    init(route: WatchRoute) {
        self.route = route
        self.timeFormat = loader.timeFormat()
        if let cached = Self.cache[route.id] {
            departures = cached.items
            lastUpdated = cached.updated
            phase = .loaded
        }
    }

    /// `userInitiated` is true for pull-to-refresh, which gets a haptic; automatic refreshes stay silent.
    func refresh(userInitiated: Bool = false) async {
        guard let from = route.fromStation, let to = route.toStation else {
            phase = .failed("Unknown station")
            return
        }
        if departures.isEmpty { phase = .loading }

        let selection = WidgetRouteSelection(fromStation: from, toStation: to, serviceScope: .trainsOnly)
        let snapshot = await loader.loadSnapshot(selection: selection)

        let cutoff = Date().addingTimeInterval(-60)
        if snapshot.errorMessage != nil, snapshot.departures.isEmpty {
            // Network or service failure: keep whatever we last showed rather than replacing it with an error.
            let stillUpcoming = departures.filter { $0.departDate >= cutoff }
            if stillUpcoming.isEmpty {
                departures = []
                phase = .failed("Can't reach GO right now.\nPull down to retry.")
            } else {
                departures = stillUpcoming
                isStale = true
                phase = .loaded
            }
            if userInitiated { WKInterfaceDevice.current().play(.failure) }
            return
        }
        let upcoming = snapshot.departures.filter { $0.departDate >= cutoff && $0.status != .departed }
        let isPro = SharedDefaults.widgetEntitlementSnapshot().isProActive
        isLimitedToFree = !isPro && upcoming.count > Self.freeRowLimit
        departures = isPro ? upcoming : Array(upcoming.prefix(Self.freeRowLimit))
        lastUpdated = snapshot.lastUpdated

        isStale = false
        if departures.isEmpty {
            phase = .failed("No more trains today")
        } else {
            phase = .loaded
            Self.cache[route.id] = (departures, snapshot.lastUpdated)
            if userInitiated { WKInterfaceDevice.current().play(.click) }
        }
    }
}
