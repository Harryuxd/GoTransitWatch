import Foundation
import Combine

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

    let route: WatchRoute
    let timeFormat: AppSettings.TimeFormat
    private let loader = GOTransitWidgetDataLoader(requiresWidgetAccess: false)

    init(route: WatchRoute) {
        self.route = route
        self.timeFormat = loader.timeFormat()
    }

    func refresh() async {
        guard let from = route.fromStation, let to = route.toStation else {
            phase = .failed("Unknown station")
            return
        }
        if departures.isEmpty { phase = .loading }

        let selection = WidgetRouteSelection(fromStation: from, toStation: to, serviceScope: .trainsOnly)
        let snapshot = await loader.loadSnapshot(selection: selection)

        let cutoff = Date().addingTimeInterval(-60)
        let upcoming = snapshot.departures.filter { $0.departDate >= cutoff && $0.status != .departed }
        let isPro = SharedDefaults.widgetEntitlementSnapshot().isProActive
        isLimitedToFree = !isPro && upcoming.count > Self.freeRowLimit
        departures = isPro ? upcoming : Array(upcoming.prefix(Self.freeRowLimit))
        lastUpdated = snapshot.lastUpdated

        if departures.isEmpty {
            phase = .failed(snapshot.errorMessage ?? "No more trains today")
        } else {
            phase = .loaded
        }
    }
}
