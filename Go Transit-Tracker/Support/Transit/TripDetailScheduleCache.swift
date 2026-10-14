//
//  TripDetailScheduleCache.swift
//  Go Transit-Tracker
//
//  In-memory cache of parsed Schedule/Trip stop spines — speeds repeat trip detail opens.
//

import Foundation

actor TripDetailScheduleCache {
    static let shared = TripDetailScheduleCache()

    private struct Entry {
        let stops: [GoViewModel.TimelineStop]
        let fetchedAt: Date
    }

    private var storage: [String: Entry] = [:]
    private var inFlight: [String: Task<[GoViewModel.TimelineStop], Error>] = [:]
    private let ttl: TimeInterval = 15 * 60

    private func key(day: String, tripNumber: String) -> String {
        "\(day)|\(tripNumber.uppercased())"
    }

    func stops(day: String, tripNumber: String) -> [GoViewModel.TimelineStop]? {
        let k = key(day: day, tripNumber: tripNumber)
        guard let entry = storage[k],
              Date().timeIntervalSince(entry.fetchedAt) < ttl else {
            return nil
        }
        return entry.stops
    }

    func store(day: String, tripNumber: String, stops: [GoViewModel.TimelineStop]) {
        let k = key(day: day, tripNumber: tripNumber)
        storage[k] = Entry(stops: stops, fetchedAt: Date())
    }

    /// One network+parse flight per trip/day — prefetch and trip detail share the same task.
    func loadFullSpine(
        day: String,
        tripNumber: String,
        fetchAndParse: @escaping @Sendable () async throws -> [GoViewModel.TimelineStop]
    ) async throws -> [GoViewModel.TimelineStop] {
        if let cached = stops(day: day, tripNumber: tripNumber) {
            return cached
        }

        let k = key(day: day, tripNumber: tripNumber)
        if let existing = inFlight[k] {
            return try await existing.value
        }

        let task = Task<[GoViewModel.TimelineStop], Error> {
            let parsed = try await fetchAndParse()
            await TripDetailScheduleCache.shared.store(day: day, tripNumber: tripNumber, stops: parsed)
            return parsed
        }
        inFlight[k] = task
        defer { inFlight[k] = nil }
        return try await task.value
    }
}

/// Fares are static within a session — cache per corridor so reopening trip
/// detail doesn't refetch `/Fares/{from}/{to}` every time.
actor TripDetailFareCache {
    static let shared = TripDetailFareCache()

    private struct Entry {
        let fare: FareQuote?
        let dual: RouteFareDual?
        let fetchedAt: Date
    }

    private var storage: [String: Entry] = [:]
    private let ttl: TimeInterval = 60 * 60

    private func key(from: String, to: String) -> String {
        "\(from.uppercased())|\(to.uppercased())"
    }

    /// Returns a fresh cache hit; `nil` when a fetch is needed.
    func cached(from: String, to: String) -> (hit: Bool, fare: FareQuote?, dual: RouteFareDual?)? {
        let entry = storage[key(from: from, to: to)]
        guard let entry, Date().timeIntervalSince(entry.fetchedAt) < ttl else { return nil }
        return (true, entry.fare, entry.dual)
    }

    func store(from: String, to: String, fare: FareQuote?, dual: RouteFareDual?) {
        storage[key(from: from, to: to)] = Entry(fare: fare, dual: dual, fetchedAt: Date())
    }
}

enum TripDetailWarmCache {
    /// Start loading trip spine before the detail sheet finishes presenting.
    static func prefetch(selection: TripDetailSelection) {
        guard let tripNumber = selection.trip.tripNumber,
              !tripNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task { @MainActor in
            let viewModel = TripDetailViewModel(
                tripNumber: tripNumber,
                fromStopCode: selection.from.stopCode,
                toStopCode: selection.to.stopCode,
                serviceDate: selection.trip.departDate
            )
            await viewModel.loadTripStops()
        }
    }
}
