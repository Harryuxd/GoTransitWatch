//
//  TripSchedulePlatformLookup.swift
//  Go Transit-Tracker
//
//  Authoritative origin platform from Metrolinx Schedule/Trip (same source as
//  trip detail spine and Live Activity refresh). Routes board uses this when
//  NextService / Journey rows lack a displayable platform.
//

import Foundation

enum TripSchedulePlatformLookup {
    private static let cacheTTL: TimeInterval = 10 * 60
    private static var cache: [String: CachedEntry] = [:]

    private struct CachedEntry {
        let token: String?
        let fetchedAt: Date
    }

    /// Normalized platform token for the boarding stop (`"5"`, etc.), suitable for `GoTrip.platform`.
    static func originPlatformToken(
        tripNumber: String,
        departDate: Date,
        fromStopCode: String,
        service: GOTransitService
    ) async -> String? {
        let trimmedNumber = tripNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNumber.isEmpty else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"

        for day in scheduleDayKeys(for: departDate, formatter: formatter) {
            let cacheKey = "\(day)|\(LiveActivityTripUpdater.normalizeTripNumber(trimmedNumber).uppercased())|\(fromStopCode.uppercased())"
            if let entry = cache[cacheKey], Date().timeIntervalSince(entry.fetchedAt) < cacheTTL {
                if let token = entry.token { return token }
                continue
            }

            guard let data = try? await service.getTripSchedule(date: day, tripNumber: trimmedNumber),
                  let token = originPlatformToken(from: data, fromStopCode: fromStopCode) else {
                cache[cacheKey] = CachedEntry(token: nil, fetchedAt: Date())
                continue
            }
            cache[cacheKey] = CachedEntry(token: token, fetchedAt: Date())
            return token
        }
        return nil
    }

    private static func scheduleDayKeys(for departDate: Date, formatter: DateFormatter) -> [String] {
        var keys = [formatter.string(from: departDate)]
        let hour = Calendar.current.component(.hour, from: departDate)
        if hour < 4,
           let previous = Calendar.current.date(byAdding: .day, value: -1, to: departDate) {
            keys.append(formatter.string(from: previous))
        }
        return keys
    }

    private static func originPlatformToken(from data: Data, fromStopCode: String) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let stops = findTripStopDictionaries(in: object)
        guard !stops.isEmpty else { return nil }

        let target = GOStation.canonicalStopCode(for: fromStopCode) ?? fromStopCode.uppercased()
        for stop in stops {
            let code = stringValue(["Code", "StopCode"], in: stop) ?? ""
            let canonical = GOStation.canonicalStopCode(for: code) ?? code.uppercased()
            guard canonical == target else { continue }
            return trackPlatformToken(from: stop)
        }
        return nil
    }

    private static func trackPlatformToken(from stop: [String: Any]) -> String? {
        let track = stop["Track"] as? [String: Any]
        let actual = stringValue(["Actual"], in: track ?? [:])
        let scheduled = stringValue(["Scheduled"], in: track ?? [:])
        let actualNorm = TripService.normalizedPlatform(actual)
        let scheduledNorm = TripService.normalizedPlatform(scheduled)
        if let actualNorm, let scheduledNorm, actualNorm != scheduledNorm {
            return actualNorm
        }
        if let scheduledNorm {
            return "\(scheduledNorm) · Scheduled"
        }
        return actualNorm
    }

    private static func findTripStopDictionaries(in object: Any) -> [[String: Any]] {
        if let dictionary = object as? [String: Any] {
            if let trips = dictionary["Trips"] as? [[String: Any]] {
                return trips.flatMap { findTripStopDictionaries(in: $0) }
            }
            if let trip = dictionary["Trips"] as? [String: Any] {
                return findTripStopDictionaries(in: trip)
            }
            if let stops = dictionary["Stops"] as? [[String: Any]] {
                return stops
            }
            if let stopsContainer = dictionary["Stops"] as? [String: Any],
               let stops = stopsContainer["Stop"] as? [[String: Any]] {
                return stops
            }
            if let stops = dictionary["Stop"] as? [[String: Any]] {
                return stops
            }
        }
        if let trips = object as? [[String: Any]] {
            return trips.flatMap { findTripStopDictionaries(in: $0) }
        }
        return []
    }

    private static func stringValue(_ keys: [String], in dictionary: [String: Any]) -> String? {
        for key in keys {
            if let value = dictionary[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if let value = dictionary[key] as? Int {
                return String(value)
            }
        }
        return nil
    }
}
