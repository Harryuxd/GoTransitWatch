//
//  BusJourneyLegStore.swift
//  Go Transit-Tracker
//
//  In-memory side channel for multi-leg bus / mixed itinerary breakdowns.
//
//  `TripReminderPayload` is Codable and persisted (shared with widgets and Live
//  Activities), so we don't want to bloat it with per-leg journey geometry that
//  only the trip-detail sheet needs. Instead, when a Routes row is tapped we stash
//  the resolved `JourneyLeg`s here keyed by the trip's *stable* save id, and the
//  detail sheet reads them back to render a dense per-leg "Journey" section.
//
//  The key (`TripPayloadFactory.stableSaveID`) is deterministic from the trip's
//  number / line / corridor / service day, all of which survive the round-trip
//  through `TripReminderPayload`, so the detail sheet reconstructs the same key.
//

import Foundation

@MainActor
final class BusJourneyLegStore {
    static let shared = BusJourneyLegStore()

    private init() {}

    /// Bounded LRU-ish cache — journeys are only interesting for the current session.
    private var legsByID: [String: [GoViewModel.JourneyLeg]] = [:]
    private var order: [String] = []
    private let maxEntries = 64

    func store(_ legs: [GoViewModel.JourneyLeg], forID id: String) {
        guard !legs.isEmpty else { return }
        if legsByID[id] == nil {
            order.append(id)
            if order.count > maxEntries, let evict = order.first {
                order.removeFirst()
                legsByID[evict] = nil
            }
        }
        legsByID[id] = legs
    }

    func legs(forID id: String) -> [GoViewModel.JourneyLeg]? {
        legsByID[id]
    }
}
