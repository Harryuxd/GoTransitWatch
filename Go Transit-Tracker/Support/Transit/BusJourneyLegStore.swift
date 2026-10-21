//
//  BusJourneyLegStore.swift
//  Go Transit-Tracker
//
//  Persisted side channel for multi-leg bus / mixed itinerary breakdowns.
//
//  Persist per-leg stop names and times separately from the widget payload so
//  saved bus and mixed journeys retain their transfer details after relaunch.
//  Keys use the trip's stable save id.
//

import Foundation

@MainActor
final class BusJourneyLegStore {
    static let shared = BusJourneyLegStore()

    private let defaults: UserDefaults
    private let storageKey = "savedTripJourneyLegs.v1"

    init(defaults: UserDefaults = SharedDefaults.userDefaults()) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([String: [GoViewModel.JourneyLeg]].self, from: data) {
            legsByID = saved
            order = saved.keys.sorted()
        }
    }

    /// Bounded LRU-ish cache — journeys are bounded across app launches.
    private var legsByID: [String: [GoViewModel.JourneyLeg]] = [:]
    private var order: [String] = []
    private let maxEntries = 64

    func store(_ legs: [GoViewModel.JourneyLeg], forID id: String) {
        guard !legs.isEmpty else { return }
        if legsByID[id] == nil {
            order.append(id)
        }
        legsByID[id] = legs
        // Search results share this cache with saved/tracked journeys. Browsing
        // must never evict the legs needed to keep an active journey intact.
        let saved = defaults.data(forKey: SharedDefaults.savedTrainsKey)
            .flatMap { try? JSONDecoder().decode([TripReminderPayload].self, from: $0) } ?? []
        let pinned = Set(saved.map(\.id)).union([id])
        while order.count > maxEntries,
              let index = order.firstIndex(where: { !pinned.contains($0) }) {
            legsByID[order.remove(at: index)] = nil
        }
        if let data = try? JSONEncoder().encode(legsByID) {
            defaults.set(data, forKey: storageKey)
        }
    }

    func legs(forID id: String) -> [GoViewModel.JourneyLeg]? {
        legsByID[id]
    }
}
