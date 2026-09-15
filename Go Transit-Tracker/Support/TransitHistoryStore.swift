//
//  TransitHistoryStore.swift
//  Go Transit-Tracker
//
//  Durable, rider-confirmed history. This is deliberately separate from the
//  24-hour Tracking list so annual stats never imply that a viewed timetable
//  entry was a completed ride.
//

import Foundation
import CoreLocation
import Combine

struct CompletedTrackedTrip: Codable, Hashable, Identifiable {
    let id: String
    let routeLabel: String
    let fromCode: String
    let toCode: String
    let lineCode: String?
    let lineName: String
    let departureDate: Date
    let arrivalDate: Date
    let completedAt: Date
    let distanceKilometres: Double

    var rideDuration: TimeInterval { arrivalDate.timeIntervalSince(departureDate) }
}

@MainActor
final class TransitHistoryStore: ObservableObject {
    static let shared = TransitHistoryStore()

    @Published private(set) var completedTrips: [CompletedTrackedTrip]
    private let defaults: UserDefaults
    private static let storageKey = "transitHistory.completedTrips.v1"

    init(defaults: UserDefaults = SharedDefaults.userDefaults()) {
        self.defaults = defaults
        completedTrips = Self.load(from: defaults)
    }

    func recordCompleted(payload: TripReminderPayload, completedAt: Date = Date()) {
        guard completedAt >= payload.arrivalDate else { return }
        guard !completedTrips.contains(where: { $0.id == payload.id }) else { return }

        let distance = Self.distanceKilometres(from: payload.fromCode, to: payload.toCode)
        let entry = CompletedTrackedTrip(
            id: payload.id,
            routeLabel: payload.routeLabel,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            lineCode: payload.lineCode,
            lineName: payload.lineName,
            departureDate: payload.departureDate,
            arrivalDate: payload.arrivalDate,
            completedAt: completedAt,
            distanceKilometres: distance
        )
        completedTrips.insert(entry, at: 0)
        persist()
    }

    func trips(in year: Int, calendar: Calendar = .current) -> [CompletedTrackedTrip] {
        completedTrips.filter { calendar.component(.year, from: $0.completedAt) == year }
    }

    func summary(for year: Int, calendar: Calendar = .current) -> TransitHistorySummary {
        TransitHistorySummary(trips: trips(in: year, calendar: calendar))
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(completedTrips) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    private static func load(from defaults: UserDefaults) -> [CompletedTrackedTrip] {
        guard let data = defaults.data(forKey: storageKey),
              let trips = try? JSONDecoder().decode([CompletedTrackedTrip].self, from: data) else {
            return []
        }
        return trips.sorted { $0.completedAt > $1.completedAt }
    }

    private static func distanceKilometres(from fromCode: String, to toCode: String) -> Double {
        guard let from = GOStation.station(forStopCode: fromCode),
              let to = GOStation.station(forStopCode: toCode) else { return 0 }
        let start = CLLocation(latitude: from.latitude, longitude: from.longitude)
        let end = CLLocation(latitude: to.latitude, longitude: to.longitude)
        return start.distance(from: end) / 1_000
    }
}

struct TransitHistorySummary: Equatable {
    let rideCount: Int
    let distanceKilometres: Double
    let rideDuration: TimeInterval
    let stationCount: Int
    let lineCount: Int
    let mostRiddenRoute: String?

    init(trips: [CompletedTrackedTrip]) {
        rideCount = trips.count
        distanceKilometres = trips.reduce(0) { $0 + $1.distanceKilometres }
        rideDuration = trips.reduce(0) { $0 + $1.rideDuration }
        stationCount = Set(trips.flatMap { [$0.fromCode, $0.toCode] }).count
        lineCount = Set(trips.compactMap(\.lineCode)).count
        mostRiddenRoute = Dictionary(grouping: trips, by: \.routeLabel)
            .max { $0.value.count < $1.value.count }?.key
    }
}
