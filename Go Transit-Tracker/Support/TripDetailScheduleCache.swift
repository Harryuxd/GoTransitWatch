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
