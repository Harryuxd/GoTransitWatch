import Foundation

/// Everything the Apple Watch app needs from the iPhone, sent as one WatchConnectivity application context.
/// Compiled into both the iOS app and the watch app so the two ends cannot drift apart.
nonisolated struct WatchSyncPayload: Codable, Equatable {
    static let contextKey = "watchSyncPayload.v1"
    /// Application context should stay small; the watch only shows a handful of trips anyway.
    static let maxSavedTrips = 8
    static let maxRoutes = 8

    var savedTrips: [TripReminderPayload]
    var favoriteRouteKeys: [String]
    var recentRouteKeys: [String]
    var lastFromStopCode: String?
    var lastToStopCode: String?
    var timeFormatRaw: String
    var entitlement: WidgetEntitlementSnapshot

    func encodedContext() throws -> [String: Any] {
        [Self.contextKey: try JSONEncoder().encode(self)]
    }

    static func decode(context: [String: Any]) -> WatchSyncPayload? {
        guard let data = context[contextKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchSyncPayload.self, from: data)
    }

    /// From/to stop-code pairs in the order the watch should list them: last-used route, favourites,
    /// recents, then corridors of saved trips. Duplicates and identical endpoints are dropped.
    var routeCodePairs: [(from: String, to: String)] {
        var pairs: [(from: String, to: String)] = []
        var seen = Set<String>()
        func add(_ from: String?, _ to: String?) {
            guard let from, let to, !from.isEmpty, !to.isEmpty, from != to else { return }
            guard seen.insert("\(from)|\(to)").inserted else { return }
            pairs.append((from, to))
        }
        add(lastFromStopCode, lastToStopCode)
        for key in favoriteRouteKeys + recentRouteKeys {
            let parts = key.components(separatedBy: "|")
            if parts.count >= 2 { add(parts[0], parts[1]) }
        }
        for trip in savedTrips { add(trip.fromCode, trip.toCode) }
        return Array(pairs.prefix(Self.maxRoutes))
    }
}
