//
//  LiveActivityTripUpdater.swift
//  Go Transit-Tracker
//
//  Shared API refresh for reminder + tracking Live Activities.
//  GO: NextService + Schedule/Trip tracks + ServiceataGlance motion.
//  UP Express: GTFS-RT TripUpdates + VehiclePosition (no GO train APIs).
//

import Foundation

enum LiveActivityTripUpdater {
    /// Fresh fields to push into a Live Activity ContentState.
    struct Snapshot: Equatable {
        var departureDate: Date
        var arrivalDate: Date
        var statusLabel: String
        var statusDetail: String?
        var fromPlatformText: String?
        var toPlatformText: String?
        var isInMotion: Bool?
        var atStationCode: String?
        var atStationName: String?
        /// Glance corridor codes used to advance the stop spine.
        var prevStopCode: String?
        var nextStopCode: String?
    }

    /// Fetches NextService + trip tracks + ActiveTrains and merges onto the scheduled payload.
    /// UP Express uses GTFS-RT TripUpdates + VehiclePosition instead of GO APIs.
    static func refresh(payload: TripReminderPayload) async -> Snapshot {
        if (payload.lineCode ?? "").uppercased() == UPExpressBrand.routeID {
            return await refreshUPExpress(payload: payload)
        }

        async let nextPatch = fetchNextServicePatch(for: payload)
        async let trackPatch = fetchTripTrackPatch(for: payload)
        async let glancePatch = fetchActiveTrainPatch(for: payload)
        let (next, tracks, glance) = await (nextPatch, trackPatch, glancePatch)

        var snapshot = Snapshot(
            departureDate: payload.departureDate,
            arrivalDate: payload.arrivalDate,
            statusLabel: payload.statusLabel,
            statusDetail: payload.statusDetail,
            fromPlatformText: payload.platformText,
            toPlatformText: nil,
            isInMotion: nil,
            atStationCode: nil,
            atStationName: nil,
            prevStopCode: nil,
            nextStopCode: nil
        )

        // Trip-schedule tracks are authoritative for from/to platforms when present.
        if let tracks {
            if let from = tracks.fromPlatformText {
                snapshot.fromPlatformText = from
            }
            if let to = tracks.toPlatformText {
                snapshot.toPlatformText = to
            }
        }

        if let next {
            snapshot.departureDate = next.departureDate ?? snapshot.departureDate
            snapshot.arrivalDate = next.arrivalDate ?? snapshot.arrivalDate
            snapshot.statusLabel = next.statusLabel ?? snapshot.statusLabel
            snapshot.statusDetail = next.statusDetail
            // Only apply NextService platform when it came from an exact trip-number match.
            if next.platformFromExactTripMatch, let platform = next.fromPlatformText {
                snapshot.fromPlatformText = platform
            }
        }

        if let glance {
            snapshot.statusLabel = glance.statusLabel ?? snapshot.statusLabel
            if let detail = glance.statusDetail {
                snapshot.statusDetail = detail
            }
            snapshot.isInMotion = glance.isInMotion
            snapshot.atStationCode = glance.atStationCode
            snapshot.atStationName = glance.atStationName
            snapshot.prevStopCode = glance.prevStopCode
            snapshot.nextStopCode = glance.nextStopCode
        }

        return snapshot
    }

    // MARK: - UP Express (GTFS-RT)

    /// Live Activity refresh for UP: TripUpdates for times/delay, VehiclePosition for motion.
    private static func refreshUPExpress(payload: TripReminderPayload) async -> Snapshot {
        var snapshot = Snapshot(
            departureDate: payload.departureDate,
            arrivalDate: payload.arrivalDate,
            statusLabel: payload.statusLabel,
            statusDetail: payload.statusDetail,
            fromPlatformText: nil,
            toPlatformText: nil,
            isInMotion: nil,
            atStationCode: nil,
            atStationName: nil,
            prevStopCode: nil,
            nextStopCode: nil
        )

        async let tripUpdatesFeed = fetchUPTripUpdates()
        async let vehicleFeed = fetchUPVehiclePositions()
        let (updates, vehicles) = await (tripUpdatesFeed, vehicleFeed)

        if let overlay = matchUPTripOverlay(in: updates, payload: payload) {
            if overlay.isCancelled {
                snapshot.statusLabel = DepartureStatus.cancelled.label
                snapshot.statusDetail = nil
            } else {
                let fromLive = overlay.predictedDepartByStop[payload.fromCode]
                let toLive = overlay.predictedDepartByStop[payload.toCode]
                if let fromLive {
                    let shift = fromLive.timeIntervalSince(payload.departureDate)
                    snapshot.departureDate = fromLive
                    snapshot.arrivalDate = toLive
                        ?? payload.arrivalDate.addingTimeInterval(max(0, shift))
                } else if let toLive {
                    snapshot.arrivalDate = toLive
                }

                if overlay.delaySeconds >= 60 {
                    let minutes = max(1, Int((Double(overlay.delaySeconds) / 60.0).rounded()))
                    snapshot.statusLabel = DepartureStatus.delayed.label
                    snapshot.statusDetail = "+\(minutes)m"
                } else if overlay.delaySeconds <= -60 {
                    snapshot.statusLabel = DepartureStatus.early.label
                    snapshot.statusDetail = nil
                } else if snapshot.departureDate < Date() {
                    snapshot.statusLabel = DepartureStatus.departed.label
                    snapshot.statusDetail = nil
                } else {
                    snapshot.statusLabel = DepartureStatus.onTime.label
                    snapshot.statusDetail = nil
                }
            }
        }

        if let motion = matchUPVehicleMotion(in: vehicles, payload: payload) {
            snapshot.isInMotion = motion.isInMotion
            snapshot.atStationCode = motion.atStationCode
            snapshot.atStationName = motion.atStationName
            snapshot.prevStopCode = motion.prevStopCode
            snapshot.nextStopCode = motion.nextStopCode
        }

        return snapshot
    }

    private static func fetchUPTripUpdates() async -> UPGtfsRealtimeFeed? {
        do {
            return try await UPExpressService.shared.fetchTripUpdates()
        } catch {
            #if DEBUG
            print("[LiveActivityTripUpdater] UP TripUpdates failed: \(error.localizedDescription)")
            #endif
            return nil
        }
    }

    private static func fetchUPVehiclePositions() async -> UPGtfsRealtimeFeed? {
        do {
            return try await UPExpressService.shared.fetchVehiclePositions()
        } catch {
            #if DEBUG
            print("[LiveActivityTripUpdater] UP VehiclePosition failed: \(error.localizedDescription)")
            #endif
            return nil
        }
    }

    private static func matchUPTripOverlay(
        in feed: UPGtfsRealtimeFeed?,
        payload: TripReminderPayload
    ) -> UPLiveTripOverlay? {
        guard let feed else { return nil }
        let overlays = UPExpressService.shared.overlays(from: feed)
        if let tripNumber = payload.tripNumber {
            if let exact = overlays[tripNumber] { return exact }
            let matches = overlays.filter { key, _ in
                UPExpressService.tripIDsMatch(key, tripNumber)
            }
            if matches.count == 1 { return matches.first?.value }
        }
        return nil
    }

    private struct UPVehicleMotion {
        var isInMotion: Bool?
        var atStationCode: String?
        var atStationName: String?
        var prevStopCode: String?
        var nextStopCode: String?
    }

    private static func matchUPVehicleMotion(
        in feed: UPGtfsRealtimeFeed?,
        payload: TripReminderPayload
    ) -> UPVehicleMotion? {
        guard let feed, let tripNumber = payload.tripNumber else { return nil }
        let entities = feed.entity ?? []
        guard let vehicle = entities.compactMap(\.vehicle).first(where: { entity in
            UPExpressService.tripIDsMatch(entity.trip?.tripID, tripNumber)
        }) else {
            return nil
        }

        let status = (vehicle.currentStatus ?? "").uppercased()
        let stopID = vehicle.stopID?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let stopCodes = payload.resolvedStopCodes.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        }

        var motion = UPVehicleMotion()
        if status == "STOPPED_AT", let stopID, !stopID.isEmpty {
            motion.isInMotion = false
            motion.atStationCode = stopID
            motion.atStationName = stationName(forUPStopCode: stopID)
        } else if let stopID, !stopID.isEmpty {
            // IN_TRANSIT_TO / INCOMING_AT — approaching `stop_id`.
            motion.isInMotion = true
            motion.nextStopCode = stopID
            if let index = stopCodes.firstIndex(of: stopID), index > 0 {
                motion.prevStopCode = stopCodes[index - 1]
            }
        } else if let speed = vehicle.position?.speed {
            motion.isInMotion = speed > 0.5
        }

        return motion
    }

    private static func stationName(forUPStopCode code: String) -> String? {
        if let up = UPStation.bundledDefaults.first(where: { $0.stopID == code }) {
            return up.shortName
        }
        return GOStation.station(forStopCode: code)?.displayName
    }

    /// Trip numbers in schedule vs glance often differ by leading zeros.
    static func tripNumbersMatch(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return false }
        let a = lhs.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = rhs.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a.caseInsensitiveCompare(b) == .orderedSame { return true }
        return normalizeTripNumber(a).caseInsensitiveCompare(normalizeTripNumber(b)) == .orderedSame
    }

    static func normalizeTripNumber(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.drop(while: { $0 == "0" })
        return stripped.isEmpty ? "0" : String(stripped)
    }

    static func matchActiveTrain(in trains: [ActiveTrain], payload: TripReminderPayload) -> ActiveTrain? {
        if let tripNumber = payload.tripNumber,
           let match = trains.first(where: { tripNumbersMatch($0.tripNumber, tripNumber) }) {
            return match
        }

        // Motion fallback only — never used for platform assignment.
        return trains.first { train in
            let lineOK = (train.lineCode ?? "").uppercased() == (payload.lineCode ?? "").uppercased()
            guard lineOK else { return false }
            let origin = (train.originCode ?? train.firstStopCode ?? "").uppercased()
            let dest = (train.destinationCode ?? train.lastStopCode ?? "").uppercased()
            let from = payload.fromCode.uppercased()
            let to = payload.toCode.uppercased()
            return origin.contains(from) || dest.contains(to) || origin == from || dest == to
        }
    }

    static func platformLabel(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("platform") || trimmed.lowercased().hasPrefix("predicted") {
            return trimmed
        }
        return "Platform \(trimmed)"
    }

    // MARK: - Patches

    private struct NextServicePatch {
        var departureDate: Date?
        var arrivalDate: Date?
        var statusLabel: String?
        var statusDetail: String?
        var fromPlatformText: String?
        var platformFromExactTripMatch: Bool = false
    }

    private struct TripTrackPatch {
        var fromPlatformText: String?
        var toPlatformText: String?
    }

    private struct ActiveTrainPatch {
        var statusLabel: String?
        var statusDetail: String?
        var isInMotion: Bool?
        var atStationCode: String?
        var atStationName: String?
        var prevStopCode: String?
        var nextStopCode: String?
    }

    private static func fetchNextServicePatch(for payload: TripReminderPayload) async -> NextServicePatch? {
        do {
            let response = try await GOTransitService.shared.getNextService(stopCode: payload.fromCode)
            let matchResult = findNextServiceTrip(in: response, matching: payload)
            guard let match = matchResult.trip else { return nil }

            let now = Date()
            let scheduledDate = dateFromTransitTime(
                match.scheduledDepartureTime ?? match.scheduledTime,
                reference: payload.departureDate
            )
            let computedDate = dateFromTransitTime(
                match.computedDepartureTime ?? match.estimatedTime,
                reference: payload.departureDate
            )

            let delayMinutes: Int? = {
                guard let scheduledDate, let computedDate else { return nil }
                return Int(round(computedDate.timeIntervalSince(scheduledDate) / 60))
            }()

            var patch = NextServicePatch(platformFromExactTripMatch: matchResult.exactTripNumberMatch)

            if let delayMinutes, delayMinutes > 0, let computedDate {
                let shift = computedDate.timeIntervalSince(payload.departureDate)
                patch.departureDate = computedDate
                patch.arrivalDate = payload.arrivalDate.addingTimeInterval(max(0, shift))
                patch.statusLabel = DepartureStatus.delayed.label
                patch.statusDetail = "+\(delayMinutes)m"
            } else if let status = match.status, !status.isEmpty {
                let parsed = DepartureStatus(fromString: status)
                patch.statusLabel = parsed.label
                patch.statusDetail = nil
            } else if payload.departureDate < now {
                patch.statusLabel = DepartureStatus.departed.label
            }

            // Never take platform from a fuzzy “closest trip” match — that caused
            // wrong platforms (e.g. another LE train’s 12 while 9138 was still 11).
            if matchResult.exactTripNumberMatch,
               let platform = match.resolvedPlatform,
               !platform.isEmpty {
                patch.fromPlatformText = platformLabel(platform)
            }

            return patch
        } catch {
            #if DEBUG
            print("[LiveActivityTripUpdater] NextService failed: \(error.localizedDescription)")
            #endif
            return nil
        }
    }

    /// Schedule/Trip tracks for departure + arrival stops (same source trip detail uses).
    private static func fetchTripTrackPatch(for payload: TripReminderPayload) async -> TripTrackPatch? {
        guard let tripNumber = payload.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
              !tripNumber.isEmpty else {
            return nil
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let day = formatter.string(from: payload.departureDate)

        do {
            let data = try await GOTransitService.shared.getTripSchedule(date: day, tripNumber: tripNumber)
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }

            let stops = findTripStopDictionaries(in: object)
            let fromCode = payload.fromCode.uppercased()
            let toCode = payload.toCode.uppercased()

            var patch = TripTrackPatch()
            for stop in stops {
                let code = (stringValue(["Code", "StopCode"], in: stop) ?? "").uppercased()
                guard let label = trackPlatformLabel(from: stop) else { continue }
                if code == fromCode {
                    patch.fromPlatformText = label
                } else if code == toCode {
                    patch.toPlatformText = label
                }
            }
            return patch
        } catch {
            #if DEBUG
            print("[LiveActivityTripUpdater] Trip schedule failed: \(error.localizedDescription)")
            #endif
            return nil
        }
    }

    private static func fetchActiveTrainPatch(for payload: TripReminderPayload) async -> ActiveTrainPatch? {
        do {
            let response = try await GOTransitService.shared.getActiveTrains()
            guard let train = matchActiveTrain(in: response.activeTrains, payload: payload) else {
                return nil
            }

            var patch = ActiveTrainPatch(
                isInMotion: train.isInMotion,
                atStationCode: train.atStationCode,
                atStationName: train.atStationCode.flatMap {
                    GOStation.station(forStopCode: $0)?.displayName
                },
                prevStopCode: train.prevStopCode,
                nextStopCode: train.nextStopCode
            )

            if let status = train.status?.trimmingCharacters(in: .whitespacesAndNewlines), !status.isEmpty {
                patch.statusLabel = status
            }
            if let detail = delayDetail(from: train.delaySeconds) {
                patch.statusDetail = detail
                if (train.delaySeconds ?? 0) > 60 {
                    patch.statusLabel = DepartureStatus.delayed.label
                }
            }

            return patch
        } catch {
            #if DEBUG
            print("[LiveActivityTripUpdater] ActiveTrains failed: \(error.localizedDescription)")
            #endif
            return nil
        }
    }

    private struct NextServiceMatch {
        let trip: TripService?
        let exactTripNumberMatch: Bool
    }

    private static func findNextServiceTrip(
        in response: NextServiceResponse,
        matching payload: TripReminderPayload
    ) -> NextServiceMatch {
        let lines = response.nextService?.lines ?? []
        let allTrips = lines.flatMap(\.extractedTrips)

        if let tripNumber = payload.tripNumber,
           let exact = allTrips.first(where: { tripNumbersMatch($0.tripNumber, tripNumber) }) {
            return NextServiceMatch(trip: exact, exactTripNumberMatch: true)
        }

        // No fuzzy platform source when a trip number was expected but missing from the feed.
        if let tripNumber = payload.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
           !tripNumber.isEmpty {
            return NextServiceMatch(trip: nil, exactTripNumberMatch: false)
        }

        let lineCode = (payload.lineCode ?? "").uppercased()
        let candidates: [TripService] = lines.flatMap { line -> [TripService] in
            let code = (line.lineCode ?? "").uppercased()
            guard lineCode.isEmpty || code == lineCode else { return [] }
            return line.extractedTrips
        }

        let closest = candidates.min { lhs, rhs in
            let lDate = dateFromTransitTime(
                lhs.computedDepartureTime ?? lhs.scheduledDepartureTime ?? lhs.scheduledTime,
                reference: payload.departureDate
            ) ?? .distantFuture
            let rDate = dateFromTransitTime(
                rhs.computedDepartureTime ?? rhs.scheduledDepartureTime ?? rhs.scheduledTime,
                reference: payload.departureDate
            ) ?? .distantFuture
            return abs(lDate.timeIntervalSince(payload.departureDate))
                < abs(rDate.timeIntervalSince(payload.departureDate))
        }
        return NextServiceMatch(trip: closest, exactTripNumberMatch: false)
    }

    private static func trackPlatformLabel(from stop: [String: Any]) -> String? {
        let track = stop["Track"] as? [String: Any]
        let actual = stringValue(["Actual"], in: track ?? [:])
        let scheduled = stringValue(["Scheduled"], in: track ?? [:])
        let actualNorm = normalizedPlatform(actual)
        let scheduledNorm = normalizedPlatform(scheduled)
        if let actualNorm, let scheduledNorm, actualNorm != scheduledNorm {
            return platformLabel("\(actualNorm) · was \(scheduledNorm)")
        }
        return platformLabel(actualNorm ?? scheduledNorm)
    }

    private static func normalizedPlatform(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "-" { return nil }
        return trimmed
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
        if let array = object as? [[String: Any]] {
            return array.flatMap { findTripStopDictionaries(in: $0) }
        }
        return []
    }

    private static func stringValue(_ keys: [String], in dict: [String: Any]) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty { return value }
            if let value = dict[key] as? NSNumber { return value.stringValue }
        }
        return nil
    }

    private static func delayDetail(from delaySeconds: Int?) -> String? {
        guard let delaySeconds, delaySeconds > 60 else { return nil }
        let minutes = Int(round(Double(delaySeconds) / 60))
        return "+\(minutes)m"
    }

    /// Builds a Date on the same calendar day as `reference` from "HH:mm" / "HH:mm:ss".
    private static func dateFromTransitTime(_ raw: String?, reference: Date) -> Date? {
        guard let raw, !raw.isEmpty, let time = raw.transitDate() else { return nil }
        let calendar = Calendar.current
        let day = calendar.dateComponents([.year, .month, .day], from: reference)
        let clock = calendar.dateComponents([.hour, .minute, .second], from: time)
        var parts = DateComponents()
        parts.year = day.year
        parts.month = day.month
        parts.day = day.day
        parts.hour = clock.hour
        parts.minute = clock.minute
        parts.second = clock.second ?? 0
        return calendar.date(from: parts)
    }
}
