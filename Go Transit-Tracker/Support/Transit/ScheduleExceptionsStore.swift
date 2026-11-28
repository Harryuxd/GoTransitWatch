//
//  ScheduleExceptionsStore.swift
//  Go Transit-Tracker
//
//  Metrolinx `/ServiceUpdate/Exceptions/*` — per-stop skips and trip cancellations
//  while the train still runs. Coalesced fetch + short TTL (same cadence as alerts).
//

import Foundation

/// One trip row from the Exceptions feed.
struct TripScheduleException: Hashable, Sendable {
    let tripNumber: String
    let isTripCancelled: Bool
    /// Train runs but will not stop (`IsStopping` == 0).
    let skippedStopCodes: Set<String>
    /// Stop explicitly marked cancelled in the feed.
    let cancelledStopCodes: Set<String>

    var nonServingStopCodes: Set<String> {
        skippedStopCodes.union(cancelledStopCodes)
    }
}

enum ScheduleExceptionParsing {
    nonisolated static func tripExceptions(from response: ServiceExceptionsResponse) -> [TripScheduleException] {
        parseTrips(from: response.payload)
    }

    nonisolated static func parseTrips(from payload: JSONValue) -> [TripScheduleException] {
        guard let trips = payload.child(forKey: "Trip")?.arrayValue else { return [] }
        return trips.compactMap(parseTrip)
    }

    nonisolated private static func parseTrip(_ value: JSONValue) -> TripScheduleException? {
        guard let object = value.objectValue else { return nil }
        let tripValue = JSONValue.object(object)
        let tripNumber = tripValue.string(forKeys: ["TripNumber", "Number"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !tripNumber.isEmpty else { return nil }

        let isTripCancelled = tripValue.child(forKey: "IsCancelled")?.boolValue == true

        let stopValues: [JSONValue] = {
            guard let raw = tripValue.child(forKey: "Stop") else { return [] }
            if let array = raw.arrayValue { return array }
            if raw.objectValue != nil { return [raw] }
            return []
        }()

        var skipped = Set<String>()
        var cancelled = Set<String>()
        for stopValue in stopValues {
            guard let stopObject = stopValue.objectValue else { continue }
            let stop = JSONValue.object(stopObject)
            let code = stop.string(forKeys: ["Code", "StopCode", "LocationCode"])?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased() ?? ""
            guard !code.isEmpty else { continue }

            let isStopping = stop.child(forKey: "IsStopping")?.boolValue ?? true
            let isStopCancelled = stop.child(forKey: "IsCancelled")?.boolValue ?? false
            if isStopCancelled {
                cancelled.insert(code)
            }
            if !isStopping {
                skipped.insert(code)
            }
        }

        return TripScheduleException(
            tripNumber: tripNumber,
            isTripCancelled: isTripCancelled,
            skippedStopCodes: skipped,
            cancelledStopCodes: cancelled
        )
    }
}

enum ScheduleExceptionMatcher {
    static func exception(
        forTripNumber tripNumber: String,
        in exceptions: [TripScheduleException]
    ) -> TripScheduleException? {
        let needle = tripNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        return exceptions.first {
            LiveActivityTripUpdater.tripNumbersMatch($0.tripNumber, needle)
        }
    }

    /// Skipped / non-serving stops on the rider's corridor (inclusive from → to).
    static func nonServingStopsOnCorridor(
        stopCodes: [String],
        fromCode: String,
        toCode: String,
        exception: TripScheduleException
    ) -> [String] {
        guard !exception.isTripCancelled else { return [] }
        let affected = exception.nonServingStopCodes
        guard !affected.isEmpty else { return [] }

        guard let fromIndex = indexOfPassengerStop(fromCode, in: stopCodes),
              let toIndex = indexOfPassengerStop(toCode, in: stopCodes) else {
            return []
        }
        let lower = min(fromIndex, toIndex)
        let upper = max(fromIndex, toIndex)
        let segment = stopCodes[lower...upper]
        return segment.filter { code in
            affected.contains { LiveActivityStopProgress.passengerCodesMatch($0, code) }
        }
    }

    /// GO's Exceptions feed covers today's service and trip numbers repeat every day,
    /// so a cancellation only applies to a trip departing within this window of now.
    static let cancellationWindow: TimeInterval = 12 * 3600

    /// True when GO lists this train trip as cancelled (trip 3230 on 2026-11-27 showed
    /// "On Time" because nothing read `IsCancelled`).
    static func isCancelled(
        tripNumber: String?,
        departure: Date,
        in exceptions: [TripScheduleException],
        now: Date = Date()
    ) -> Bool {
        guard let tripNumber, abs(departure.timeIntervalSince(now)) < cancellationWindow,
              let exception = exception(forTripNumber: tripNumber, in: exceptions) else { return false }
        return exception.isTripCancelled
    }

    private static func indexOfPassengerStop(_ code: String, in stopCodes: [String]) -> Int? {
        stopCodes.firstIndex { LiveActivityStopProgress.passengerCodesMatch(code, $0) }
    }

    @MainActor
    static func displayName(forStopCode code: String) -> String {
        GOStation.station(forStopCode: code)?.routeHeadlineName
            ?? GOStation.compactGlanceStationName(GOStation.displayName(forStopCode: code))
    }
}

@MainActor
final class ScheduleExceptionsCache {
    private var cached: [TripScheduleException] = []
    private var loadedAt: Date?
    private var inFlight: Task<[TripScheduleException], Error>?

    static let freshTTL: TimeInterval = TransitDataCache.alertsFreshTTL

    func ensureLoaded(
        forceRefresh: Bool = false,
        loader: @escaping @MainActor @Sendable () async throws -> [TripScheduleException] = {
            let response = try await GOTransitService.shared.getExceptions(mode: "Train")
            return ScheduleExceptionParsing.tripExceptions(from: response)
        }
    ) async {
        if !forceRefresh,
           let loadedAt,
           Date().timeIntervalSince(loadedAt) < Self.freshTTL {
            return
        }

        if let inFlight {
            _ = try? await inFlight.value
            return
        }

        let task = Task<[TripScheduleException], Error> {
            try await loader()
        }
        inFlight = task
        defer { inFlight = nil }

        do {
            cached = try await task.value
            loadedAt = Date()
        } catch {
            // Keep the last good snapshot when refresh fails offline.
        }
    }

    func allExceptions() -> [TripScheduleException] {
        cached
    }

    func exception(forTripNumber tripNumber: String) -> TripScheduleException? {
        ScheduleExceptionMatcher.exception(forTripNumber: tripNumber, in: cached)
    }

    #if DEBUG
    func replaceForTesting(_ exceptions: [TripScheduleException]) {
        cached = exceptions
        loadedAt = Date()
    }

    func resetForTesting() {
        cached = []
        loadedAt = nil
        inFlight = nil
    }
    #endif
}

@MainActor
enum ScheduleExceptionsStore {
    private static let cache = ScheduleExceptionsCache()
    static let freshTTL = ScheduleExceptionsCache.freshTTL

    static func ensureLoaded(forceRefresh: Bool = false) async {
        await cache.ensureLoaded(forceRefresh: forceRefresh)
    }

    static func allExceptions() -> [TripScheduleException] {
        cache.allExceptions()
    }

    static func exception(forTripNumber tripNumber: String) -> TripScheduleException? {
        cache.exception(forTripNumber: tripNumber)
    }

    static func isTripCancelled(tripNumber: String?, departure: Date, now: Date = Date()) -> Bool {
        ScheduleExceptionMatcher.isCancelled(
            tripNumber: tripNumber, departure: departure, in: cache.allExceptions(), now: now
        )
    }

    #if DEBUG
    static func replaceForTesting(_ exceptions: [TripScheduleException]) {
        cache.replaceForTesting(exceptions)
    }

    static func resetForTesting() {
        cache.resetForTesting()
    }
    #endif
}
