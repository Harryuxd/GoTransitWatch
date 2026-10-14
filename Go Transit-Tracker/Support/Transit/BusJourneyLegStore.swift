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
            if order.count > maxEntries, let evict = order.first {
                order.removeFirst()
                legsByID[evict] = nil
            }
        }
        legsByID[id] = legs
        if let data = try? JSONEncoder().encode(legsByID) {
            defaults.set(data, forKey: storageKey)
        }
    }

    func legs(forID id: String) -> [GoViewModel.JourneyLeg]? {
        legsByID[id]
    }
}
