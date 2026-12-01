//
//  LiveActivityTripUpdater.swift
//  Go Transit-Tracker
//
//  Shared API refresh for reminder + tracking Live Activities.
//  GO: NextService + Schedule/Trip tracks + ServiceataGlance motion.
//  UP Express: GTFS-RT TripUpdates + VehiclePosition (no GO train APIs).
//
//  Session cache: last Snapshot + Schedule/Trip timetable (2 min) so 15s polls
//  keep the corridor/platforms if a glance call misses, without refetching the
//  whole trip every tick.
//
//  ETA rule: DelaySeconds / NextService computed times are always applied to
//  *timetable* corridor times from Schedule/Trip (fallback: payload). Never add
//  delay onto already-live departure/arrival values seeded from the board.
//

import Foundation
import CoreLocation

enum LiveActivityTripUpdater {
    /// Fresh fields to push into a Live Activity ContentState.
    struct Snapshot: Equatable {
        var departureDate: Date
        var arrivalDate: Date
        var statusLabel: String
        var statusDetail: String?
        var fromPlatformText: String?
        var toPlatformText: String?
        /// Canonical stop code → platform label for every Schedule/Trip stop.
        var stopPlatforms: [String: String]
        var isInMotion: Bool?
        var atStationCode: String?
        var atStationName: String?
        /// Glance corridor codes used to advance the stop spine.
        var prevStopCode: String?
        var nextStopCode: String?
        /// From→to passenger stops from Schedule/Trip. Empty when the fetch failed.
        /// Live-board tracking often seeds only `[from, to]` — this fills the real corridor.
        var corridorStopCodes: [String]
        /// Timetable time per `corridorStopCodes` entry; empty when unknown.
        var corridorStopTimes: [Date] = []
        var trainLatitude: Double?
        var trainLongitude: Double?
        var trainDistanceToOriginKm: Double?
        var trainDistanceToDestinationKm: Double? = nil
        /// True when Metrolinx has no record of this trip for the service day (absent from
        /// Schedule/Trip *and* the live feeds) — a "ghost train" we can't confirm is running.
        var isUnverifiedGhost: Bool = false
        /// Retained when only cached timetable/live data is available.
        var lastLiveUpdateAt: Date? = nil
        /// GO has assigned the origin platform (not just scheduled). Sticky once true.
        var fromPlatformConfirmed: Bool = false
        /// Schedule/Trip timetable departure from the origin; nil when only the payload's
        /// (possibly live-adjusted) time is known.
        var scheduledDepartureDate: Date? = nil
    }

    /// No bus GPS feed is available here. Keep the whole saved journey and make
    /// schedule-only status explicit rather than matching a bus number to a train.
    /// The timetable is the observation: a nil `lastLiveUpdateAt` marks a card stale
    /// inside 25 minutes of departure, and a stale card stays off the Island until a
    /// later push. Buses and mixed trips have no glance feed to supply that date.
    static func scheduledJourneySnapshot(payload: TripReminderPayload, now: Date = Date()) -> Snapshot {
        let legs = BusJourneyLegStore.shared.legs(forID: payload.id) ?? []
        let served = TripPayloadFactory.servedStopCodes(legs: legs)
        let codes = served.count >= 2 ? served : payload.resolvedStopCodes
        let times: [Date] = legs.count == 1
            ? ([legs[0].departDate] + legs[0].intermediateStops.map(\.time) + [legs[0].arriveDate]).compactMap { $0 }
            : []
        let alignedTimes = times.count == codes.count ? times : []
        return Snapshot(departureDate: legs.first?.departDate ?? payload.departureDate,
            arrivalDate: legs.last?.arriveDate ?? payload.arrivalDate,
            statusLabel: DepartureStatus.trackingUnavailable.label, statusDetail: "Scheduled times",
            fromPlatformText: payload.platformText, toPlatformText: nil, stopPlatforms: [:],
            isInMotion: nil, atStationCode: nil, atStationName: nil,
            prevStopCode: nil, nextStopCode: nil, corridorStopCodes: codes,
            corridorStopTimes: alignedTimes,
            lastLiveUpdateAt: now)
    }

    /// Backfills intermediate stops from the GTFS timetable when a bus trip was saved
    /// before its full stop spine was available in `BusJourneyLegStore`.
    static func hydrateBusLegsIfNeeded(payload: TripReminderPayload) async {
        guard payload.mode == "bus" else { return }
        let existing = await MainActor.run { BusJourneyLegStore.shared.legs(forID: payload.id) }
        if let existing, !existing.isEmpty,
           let first = existing.first,
           !first.intermediateStops.isEmpty,
           first.intermediateStops.contains(where: { $0.time != nil }) {
            return
        }
        let rawNumber = payload.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        async let catalog: Void = GOStopSearchCatalog.shared.refreshIfNeeded()
        let trips = (try? await GOBusGTFSSchedule.shared.trips(on: payload.departureDate)) ?? []
        await catalog
        let normFrom = NearbyBusPlanner.normalizedCode(payload.fromCode)
        let normTo = NearbyBusPlanner.normalizedCode(payload.toCode)
        let matchedTrip = trips.first(where: { candidate in
            let number = candidate.number.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawNumber.isEmpty, (number == rawNumber || number.hasSuffix("-\(rawNumber)")) else { return false }
            guard let line = payload.lineCode?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty else { return true }
            return BusRouteFilterMenu.matches(candidate.lineCode, filter: line)
                || candidate.lineCode.caseInsensitiveCompare(line) == .orderedSame
        }) ?? trips.first(where: { candidate in
            guard let line = payload.lineCode?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty,
                  (BusRouteFilterMenu.matches(candidate.lineCode, filter: line)
                   || candidate.lineCode.caseInsensitiveCompare(line) == .orderedSame) else { return false }
            guard let fromIdx = candidate.stops.firstIndex(where: { NearbyBusPlanner.normalizedCode($0.code) == normFrom }),
                  let depart = NearbyBusPlanner.date(of: candidate.stops[fromIdx]) else { return false }
            return abs(depart.timeIntervalSince(payload.departureDate)) <= 90
        })
        guard let trip = matchedTrip else { return }
        let fromIndex = trip.stops.firstIndex { NearbyBusPlanner.normalizedCode($0.code) == normFrom } ?? 0
        let toIndex: Int = {
            if !payload.toCode.uppercased().hasPrefix("BUS"),
               let idx = trip.stops.indices.last(where: { $0 > fromIndex && NearbyBusPlanner.normalizedCode(trip.stops[$0].code) == normTo }) {
                return idx
            }
            return trip.stops.count - 1
        }()
        guard fromIndex < toIndex else { return }
        let slice = Array(trip.stops[fromIndex...toIndex])
        let dated = slice.compactMap { stop -> (code: String, name: String, time: Date)? in
            guard let time = NearbyBusPlanner.date(of: stop) else { return nil }
            let resolved = RouteStopsProvider.name(forStopCode: stop.code)
            return (stop.code, resolved, time)
        }
        guard dated.count >= 2 else { return }
        let first = dated[0]
        let last = dated[dated.count - 1]
        let leg = GoViewModel.JourneyLeg(
            mode: .bus,
            lineCode: payload.lineCode ?? trip.lineCode,
            lineName: payload.lineName,
            tripNumber: payload.tripNumber ?? trip.number,
            boardStopCode: first.code,
            boardStopName: first.name != first.code ? first.name : payload.fromName,
            alightStopCode: last.code,
            alightStopName: last.name != last.code ? last.name : payload.toName,
            departDate: first.time,
            arriveDate: last.time,
            intermediateStops: dated.dropFirst().dropLast().map {
                .init(code: $0.code, name: $0.name, time: $0.time, isMajor: false)
            }
        )
        await MainActor.run {
            BusJourneyLegStore.shared.store([leg], forID: payload.id)
        }
    }

    /// A network-free first frame lets Activity.request run during the Add action.
    static func initialSnapshot(payload: TripReminderPayload) -> Snapshot {
        if let cached = cachedSnapshot(for: payload.id) { return cached }
        if usesScheduledJourney(payload) {
            return scheduledJourneySnapshot(payload: payload)
        }
        return Snapshot(departureDate: payload.departureDate, arrivalDate: payload.arrivalDate,
            statusLabel: payload.statusLabel, statusDetail: payload.statusDetail,
            fromPlatformText: payload.platformText, toPlatformText: nil, stopPlatforms: [:],
            isInMotion: nil, atStationCode: nil, atStationName: nil,
            prevStopCode: nil, nextStopCode: nil, corridorStopCodes: payload.resolvedStopCodes)
    }

    /// Buses and any saved connection follow the timetable. A single train uses the live feeds.
    static func usesScheduledJourney(_ payload: TripReminderPayload) -> Bool {
        let legs = BusJourneyLegStore.shared.legs(forID: payload.id) ?? []
        return payload.mode == "bus" || legs.count > 1
    }

    // MARK: - Session cache

    /// Schedule/Trip is a static timetable (scheduled times, platforms, corridor spine);
    /// live delay + position come from the 15s ServiceataGlance feed, so we can reuse the
    /// schedule far longer than the poll cadence. 10 min ≈ 5× fewer Schedule/Trip fetches
    /// per tracked trip with no impact on live status. (was 2 min)
    private static let tripScheduleCacheTTL: TimeInterval = 10 * 60
    private static let cacheLock = NSLock()
    private static var tripScheduleCache: [String: CachedTripTracks] = [:]
    private static var snapshotCache: [String: Snapshot] = [:]

    private struct CachedTripTracks {
        let patch: TripTrackPatch
        let fetchedAt: Date
    }

    /// Drop timetable + last snapshot when this trip’s Live Activity ends.
    static func clearSessionCache(tripID: String? = nil) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let tripID {
            snapshotCache.removeValue(forKey: tripID)
            tripScheduleCache = tripScheduleCache.filter { !$0.key.hasPrefix("\(tripID)|") }
        } else {
            snapshotCache.removeAll()
            tripScheduleCache.removeAll()
        }
    }

    private static func scheduleCacheKey(for payload: TripReminderPayload) -> String? {
        let trip = payload.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trip.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let day = formatter.string(from: payload.departureDate)
        return "\(payload.id)|\(trip)|\(day)|\(payload.fromCode)|\(payload.toCode)"
    }

    private static func cachedTripTracks(for key: String, allowStale: Bool) -> TripTrackPatch? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let entry = tripScheduleCache[key] else { return nil }
        if allowStale { return entry.patch }
        let age = Date().timeIntervalSince(entry.fetchedAt)
        return age < tripScheduleCacheTTL ? entry.patch : nil
    }

    private static func storeTripTracks(_ patch: TripTrackPatch, for key: String) {
        cacheLock.lock()
        tripScheduleCache[key] = CachedTripTracks(patch: patch, fetchedAt: Date())
        cacheLock.unlock()
    }

    private static func cachedSnapshot(for tripID: String) -> Snapshot? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return snapshotCache[tripID]
    }

    private static func storeSnapshot(_ snapshot: Snapshot, for tripID: String) {
        cacheLock.lock()
        snapshotCache[tripID] = snapshot
        cacheLock.unlock()
    }

    /// Fetches NextService + trip tracks + ActiveTrains and merges onto the scheduled payload.
    /// UP Express uses GTFS-RT TripUpdates + VehiclePosition instead of GO APIs.
    static func refresh(payload: TripReminderPayload) async -> Snapshot {
        // Multi-leg journeys (bus, mixed, or a Union train transfer) follow scheduled times.
        if usesScheduledJourney(payload) {
            await hydrateBusLegsIfNeeded(payload: payload)
            return scheduledJourneySnapshot(payload: payload)
        }
        if (payload.lineCode ?? "").uppercased() == UPExpressBrand.routeID {
            return await refreshUPExpress(payload: payload)
        }

        // Origin NextService is only *applied* pre-departure (live origin departure/platform).
        // Once the train has left origin, live delay + position come from ServiceataGlance,
        // so polling Stop/NextService/<origin> every 15s for the whole ride is pure waste.
        // Gate it: keep fetching around departure, then stop once the glance feed shows the
        // train in motion past origin. `nearOrigin` keeps a safety window for late departures.
        let gateNow = Date()
        let nearOrigin = gateNow < payload.departureDate.addingTimeInterval(120)
        let cachedForGate = cachedSnapshot(for: payload.id)
        let hasLeftOrigin = (cachedForGate?.isInMotion == true)
            && ((cachedForGate?.prevStopCode?.isEmpty == false)
                || (cachedForGate?.atStationCode?.isEmpty == false))
        let shouldFetchNextService = nearOrigin || !hasLeftOrigin

        async let nextResult: (patch: NextServicePatch?, responded: Bool) = {
            guard shouldFetchNextService else { return (nil, false) }
            return await fetchNextServicePatch(for: payload)
        }()
        async let trackLookup = fetchTripTrackLookup(for: payload)
        async let glancePatch = fetchActiveTrainPatch(for: payload)
        async let unionBoard: String? = {
            guard shouldFetchNextService else { return nil }
            return await fetchUnionBoardPlatform(for: payload)
        }()
        let (nextServiceResult, trackResult, glance, unionPlatform) = await (nextResult, trackLookup, glancePatch, unionBoard)
        let next = nextServiceResult.patch
        let tracks = trackResult.patch

        // Reuse last successful board so a missed glance / tracks fetch doesn't blank the Island.
        var snapshot = cachedSnapshot(for: payload.id) ?? Snapshot(
            departureDate: payload.departureDate,
            arrivalDate: payload.arrivalDate,
            statusLabel: payload.statusLabel,
            statusDetail: payload.statusDetail,
            fromPlatformText: payload.platformText,
            toPlatformText: nil,
            stopPlatforms: [:],
            isInMotion: nil,
            atStationCode: nil,
            atStationName: nil,
            prevStopCode: nil,
            nextStopCode: nil,
            corridorStopCodes: []
        )

        // Trip-schedule tracks are authoritative for platforms + timetable baselines.
        // Reset clocks from Schedule/Trip so a live-seeded payload cannot compound delay.
        // A timetable/NextService refresh cannot certify a cached train position.
        // Before departure the origin board is the live source; a train that hasn't started
        // its run yet has no glance position, which is not a feed failure.
        let originBoardIsLive = nextServiceResult.responded && !hasLeftOrigin && gateNow < payload.departureDate
        if glance != nil || originBoardIsLive { snapshot.lastLiveUpdateAt = Date() }

        if let tracks {
            if let from = tracks.fromPlatformText {
                snapshot.fromPlatformText = preferredPlatformText(
                    existing: snapshot.fromPlatformText,
                    incoming: from
                )
            }
            if tracks.fromPlatformIsActual { snapshot.fromPlatformConfirmed = true }
            if let to = tracks.toPlatformText {
                snapshot.toPlatformText = preferredPlatformText(
                    existing: snapshot.toPlatformText,
                    incoming: to
                )
            }
            if !tracks.stopPlatforms.isEmpty {
                mergeStopPlatforms(&snapshot.stopPlatforms, with: tracks.stopPlatforms)
                if let from = snapshot.fromPlatformText {
                    snapshot.stopPlatforms[payload.fromCode.uppercased()] = from
                }
            }
            if tracks.corridorStopCodes.count >= 2 {
                if tracks.corridorStopCodes.count >= snapshot.corridorStopCodes.count {
                    snapshot.corridorStopCodes = tracks.corridorStopCodes
                    snapshot.corridorStopTimes = tracks.corridorStopTimes
                }
            }
            if let scheduledDep = tracks.scheduledDeparture {
                snapshot.departureDate = scheduledDep
            }
            if let scheduledArr = tracks.scheduledArrival {
                snapshot.arrivalDate = scheduledArr
            }
            // Per-stop Computed is applied after NextService + glance (glance delay wins).
        }

        let now = Date()
        /// Timetable baselines — Schedule/Trip wins over payload (payload may already be live).
        let scheduledDeparture = tracks?.scheduledDeparture ?? payload.departureDate
        snapshot.scheduledDepartureDate = tracks?.scheduledDeparture
        let scheduledArrival = tracks?.scheduledArrival ?? payload.arrivalDate
        let hasComputedArrival = tracks?.computedArrival != nil
        // A late train is still approaching the boarding stop after its timetable time
        // (trip 3760: 4 min behind a freight, flagged "Departed" while short of Brampton).
        let liveDeparture = Self.expectedDeparture(
            scheduled: scheduledDeparture,
            glanceDelaySeconds: glance?.delaySeconds,
            nextServiceDeparture: next?.departureDate
        )
        let provenDeparted = DepartureStatus(fromString: cachedForGate?.statusLabel) == .departed
            || Self.glanceIsPastOrigin(
                glance,
                corridor: snapshot.corridorStopCodes.count >= 2 ? snapshot.corridorStopCodes : payload.resolvedStopCodes,
                fromCode: payload.fromCode
            )
        let preDeparture = !provenDeparted && liveDeparture > now.addingTimeInterval(-90)
        // Keep the late departure the rider actually got, not the timetable time.
        if provenDeparted,
           let cachedDeparture = cachedForGate?.departureDate,
           cachedDeparture > scheduledDeparture,
           cachedDeparture <= scheduledDeparture.addingTimeInterval(45 * 60) {
            snapshot.departureDate = cachedDeparture
        }

        if let next {
            // Origin NextService is only trustworthy before / right around departure.
            // After leave it can match the wrong trip and blow up destination ETA (e.g. 7:40 PM).
            if preDeparture {
                if let nextDep = next.departureDate {
                    snapshot.departureDate = nextDep
                    // Shift destination from *scheduled* arrival by the same live offset —
                    // never relative to a payload that already includes delay.
                    if !hasComputedArrival {
                        let shift = nextDep.timeIntervalSince(scheduledDeparture)
                        snapshot.arrivalDate = scheduledArrival.addingTimeInterval(max(0, shift))
                    }
                }
                snapshot.statusLabel = next.statusLabel ?? snapshot.statusLabel
                snapshot.statusDetail = next.statusDetail
            } else if next.statusLabel == DepartureStatus.delayed.label,
                      let detail = next.statusDetail {
                snapshot.statusDetail = detail
                snapshot.statusLabel = DepartureStatus.delayed.label
            } else if let label = next.statusLabel {
                snapshot.statusLabel = label
                snapshot.statusDetail = nil
            }
            // Only apply NextService platform when it came from an exact trip-number match.
            if next.platformFromExactTripMatch, let platform = next.fromPlatformText {
                snapshot.fromPlatformText = preferredPlatformText(
                    existing: snapshot.fromPlatformText,
                    incoming: platform
                )
                if next.platformIsActual { snapshot.fromPlatformConfirmed = true }
            }
        }

        // The Union board is the only feed that publishes shared platforms ("5 & 6", trip 3625);
        // Schedule/Trip and NextService name one of them.
        if let unionPlatform {
            snapshot.fromPlatformText = preferredPlatformText(
                existing: snapshot.fromPlatformText,
                incoming: unionPlatform
            )
            snapshot.fromPlatformConfirmed = true
        }

        if let glance {
            snapshot.isInMotion = glance.isInMotion
            let validStops = snapshot.corridorStopCodes.count >= 2 ? snapshot.corridorStopCodes : payload.resolvedStopCodes
            if let at = glance.atStationCode?.trimmingCharacters(in: .whitespacesAndNewlines), !at.isEmpty {
                if validStops.contains(where: { LiveActivityStopProgress.passengerCodesMatch($0, at) }) {
                    snapshot.atStationCode = at
                    snapshot.atStationName = glance.atStationName
                }
            }
            if let prev = glance.prevStopCode?.trimmingCharacters(in: .whitespacesAndNewlines), !prev.isEmpty {
                if validStops.contains(where: { LiveActivityStopProgress.passengerCodesMatch($0, prev) }) {
                    snapshot.prevStopCode = prev
                }
            }
            if let next = glance.nextStopCode?.trimmingCharacters(in: .whitespacesAndNewlines), !next.isEmpty {
                if validStops.contains(where: { LiveActivityStopProgress.passengerCodesMatch($0, next) }) {
                    snapshot.nextStopCode = next
                }
            }
            if let lat = glance.trainLatitude, let lon = glance.trainLongitude,
               abs(lat) > 0.01, abs(lon) > 0.01 {
                snapshot.trainLatitude = lat
                snapshot.trainLongitude = lon
            }

            let atDestination = Self.stopCodesMatch(glance.atStationCode, payload.toCode)

            if atDestination && glance.isInMotion != true {
                snapshot.statusLabel = "Arrived"
                snapshot.statusDetail = nil
                snapshot.isInMotion = false
            } else if let delaySeconds = glance.delaySeconds, delaySeconds >= 60 {
                // Trip-level delay from ServiceataGlance — always shift timetable baselines
                // (matches trip detail; per-stop Computed "E" must not contradict +DelaySeconds).
                let minutes = max(1, Int((Double(delaySeconds) / 60.0).rounded()))
                snapshot.arrivalDate = scheduledArrival.addingTimeInterval(TimeInterval(delaySeconds))
                if preDeparture {
                    snapshot.departureDate = scheduledDeparture.addingTimeInterval(TimeInterval(delaySeconds))
                    snapshot.statusLabel = DepartureStatus.delayed.label
                    snapshot.statusDetail = "+\(minutes)m"
                } else {
                    // En route: delay belongs on the destination clock.
                    let leftOrigin = glanceHasEvidenceLeftOrigin(
                        snapshot: snapshot, fromCode: payload.fromCode, departure: liveDeparture
                    )
                    if !leftOrigin {
                        snapshot.departureDate = liveDeparture
                    }
                    snapshot.statusLabel = leftOrigin ? DepartureStatus.departed.label : DepartureStatus.delayed.label
                    snapshot.statusDetail = "+\(minutes)m"
                }
            } else if let delaySeconds = glance.delaySeconds, delaySeconds < 60 {
                // Origin trains staging or boarding early — timetable baseline holds.
                snapshot.arrivalDate = scheduledArrival
                if preDeparture {
                    // Origin trains do not depart earlier than scheduled departure time;
                    // early arrival at the platform is for boarding, not early departure.
                    snapshot.departureDate = scheduledDeparture
                    snapshot.statusLabel = DepartureStatus.onTime.label
                    snapshot.statusDetail = nil
                } else {
                    let leftOrigin = glanceHasEvidenceLeftOrigin(snapshot: snapshot, fromCode: payload.fromCode, departure: liveDeparture)
                    snapshot.statusLabel = leftOrigin ? DepartureStatus.departed.label : DepartureStatus.onTime.label
                    snapshot.statusDetail = nil
                }
                // Sub-minute noise — clear a stale Delayed from NextService "M"/rounding.
                snapshot.arrivalDate = scheduledArrival
                if preDeparture {
                    if next?.departureDate == nil {
                        snapshot.departureDate = scheduledDeparture
                    }
                    snapshot.statusLabel = DepartureStatus.onTime.label
                    snapshot.statusDetail = nil
                } else {
                    let leftOrigin = glanceHasEvidenceLeftOrigin(snapshot: snapshot, fromCode: payload.fromCode, departure: liveDeparture)
                    snapshot.statusLabel = leftOrigin ? DepartureStatus.departed.label : DepartureStatus.onTime.label
                    snapshot.statusDetail = nil
                }
            } else if let status = glance.statusLabel, !status.isEmpty,
                      preDeparture {
                // Pre-departure glance status only — don't overwrite en-route Departed with stale Delayed.
                snapshot.statusLabel = status
                if let detail = glance.statusDetail {
                    snapshot.statusDetail = detail
                }
            } else if scheduledDeparture <= now {
                let leftOrigin = glanceHasEvidenceLeftOrigin(snapshot: snapshot, fromCode: payload.fromCode, departure: liveDeparture)
                if leftOrigin {
                    snapshot.statusLabel = DepartureStatus.departed.label
                    if glance.statusDetail == nil {
                        snapshot.statusDetail = nil
                    }
                }
            }
        }

        // Neither NextService nor ActiveTrains knows this trip → no live confirmation.
        //   • Post-departure with no live feed → tracking unavailable (original rule).
        //   • The trip is ALSO absent from the static Schedule/Trip timetable for this
        //     service day → Metrolinx has no such trip. This is the "ghost train" case:
        //     never show a confident countdown/platform, even before departure, so a rider
        //     doesn't head to the station for a train that isn't running. Absence from the
        //     live feeds alone is normal well ahead of departure, so we require the schedule
        //     to be *cleanly* absent (empty 200, not a fetch error) before crying wolf.
        if glance == nil && next == nil {
            let isCancelled = snapshot.statusLabel.localizedCaseInsensitiveContains("cancel")
                || DepartureStatus(fromString: snapshot.statusLabel) == .cancelled
            let scheduleAbsent = trackResult.isAbsentForDay
            if !isCancelled && (scheduleAbsent || !preDeparture) {
                snapshot.statusLabel = DepartureStatus.trackingUnavailable.label
                snapshot.statusDetail = nil
                snapshot.isInMotion = nil
                snapshot.atStationCode = nil
                snapshot.atStationName = nil
                if scheduleAbsent {
                    snapshot.isUnverifiedGhost = true
                    // Smoking-gun diagnostic: a tracked trip that exists in no Metrolinx feed.
                    DiagLog.app(
                        "Trip unverified — absent from Schedule/Trip and live feeds",
                        level: .warn,
                        trip: payload.tripNumber,
                        detail: [
                            "from": payload.fromCode,
                            "to": payload.toCode,
                            "preDeparture": preDeparture ? "1" : "0"
                        ]
                    )
                }
            }
        }

        // Per-stop Computed only when we already know the trip is late — never shift an
        // On Time countdown from a noisy Schedule/Trip Computed field (trip 1637).
        let glanceDelaySignificant = glance?.delaySeconds.map { abs($0) >= 60 } ?? false
        if !glanceDelaySignificant, let tracks {
            let showsDelay = DepartureStatus(fromString: snapshot.statusLabel) == .delayed
                || (snapshot.statusDetail?.contains("+") == true)
            if showsDelay {
                if let computedDep = tracks.computedDeparture {
                    snapshot.departureDate = computedDep
                }
                if let computedArr = tracks.computedArrival {
                    snapshot.arrivalDate = computedArr
                }
            }
        }

        if preDeparture,
           DepartureStatus(fromString: snapshot.statusLabel) != .departed,
           OriginBoardingState.isStoppedAtOrigin(
               fromCode: payload.fromCode,
               atStationCode: snapshot.atStationCode,
               isInMotion: snapshot.isInMotion
           ) {
            snapshot.statusLabel = DepartureStatus.boarding.label
            snapshot.statusDetail = nil
        } else if DepartureStatus(fromString: snapshot.statusLabel) == .boarding,
                  !OriginBoardingState.isStoppedAtOrigin(
                      fromCode: payload.fromCode,
                      atStationCode: snapshot.atStationCode,
                      isInMotion: snapshot.isInMotion
                  ) {
            // Stale NextService “Boarding” without glance At=origin — don’t keep advertising it.
            let leftOrigin = glanceHasEvidenceLeftOrigin(snapshot: snapshot, fromCode: payload.fromCode, departure: liveDeparture)
            snapshot.statusLabel = leftOrigin
                ? DepartureStatus.departed.label
                : DepartureStatus.onTime.label
            snapshot.statusDetail = nil
        }

        // A cancelled train parked at the origin keeps a glance row (7428 at Union), and GO drops
        // the board row minutes later; neither puts the trip back into service. Mirrors the server.
        let glanceShowsRunning = glance?.isInMotion == true
            && !LiveActivityStopProgress.passengerCodesMatch(glance?.atStationCode, payload.fromCode)
        // GO's Exceptions feed (cached for the alerts TTL) lists cancellations the board drops.
        await ScheduleExceptionsStore.ensureLoaded()
        let boardCancelled = DepartureStatus(fromString: next?.statusLabel) == .cancelled
            || ScheduleExceptionsStore.isTripCancelled(tripNumber: payload.tripNumber, departure: payload.departureDate)
        let wasCancelled = DepartureStatus(fromString: cachedForGate?.statusLabel) == .cancelled
        if !provenDeparted,
           boardCancelled || (next == nil && wasCancelled && !glanceShowsRunning) {
            snapshot.statusLabel = DepartureStatus.cancelled.label
            snapshot.statusDetail = nil
        }

        snapshot.arrivalDate = TransitDateParser.sanitizeArrivalDate(
            departureDate: snapshot.departureDate,
            arrivalDate: snapshot.arrivalDate
        )

        applyTrainDistanceToOrigin(snapshot: &snapshot, fromCode: payload.fromCode, preDeparture: preDeparture)
        applyTrainDistanceToDestination(snapshot: &snapshot, toCode: payload.toCode)
        applyClockArrivedIfNeeded(snapshot: &snapshot, toCode: payload.toCode)
        applyScheduledPlatformFallback(snapshot: &snapshot, payload: payload)

        storeSnapshot(snapshot, for: payload.id)
        return snapshot
    }

    /// Corridor scheduled track + pattern prediction when live feeds have no origin platform yet.
    private static func applyScheduledPlatformFallback(snapshot: inout Snapshot, payload: TripReminderPayload) {
        let existing = snapshot.fromPlatformText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard existing.isEmpty else { return }
        guard let text = ProFeatureGate.platformTextForPayload(
            platform: nil,
            likelyPlatform: nil,
            hasPlatformAccess: true,
            fromStop: payload.fromCode,
            toStop: payload.toCode,
            lineCode: payload.lineCode,
            destination: payload.toCode
        ) else {
            return
        }
        snapshot.fromPlatformText = platformLabel(text) ?? text
    }

    /// Mark arrived only when physically confirmed at the destination station.
    /// Never claim Arrived solely on wall clock elapsed.
    private static func applyClockArrivedIfNeeded(snapshot: inout Snapshot, toCode: String) {
        guard Self.stopCodesMatch(snapshot.atStationCode, toCode) && snapshot.isInMotion != true else { return }
        let lower = snapshot.statusLabel.lowercased()
        if lower.contains("cancel") { return }
        snapshot.statusLabel = "Arrived"
        snapshot.statusDetail = nil
        snapshot.isInMotion = false
    }

    /// `departure` is the live expected departure — a late train rolling toward the
    /// boarding stop after its timetable time has not left it.
    private static func glanceHasEvidenceLeftOrigin(
        snapshot: Snapshot,
        fromCode: String,
        departure: Date
    ) -> Bool {
        let codes = snapshot.corridorStopCodes
        if let fromIndex = codes.firstIndex(where: { stopCodesMatch($0, fromCode) }),
           let at = snapshot.atStationCode,
           let atIndex = codes.firstIndex(where: { stopCodesMatch($0, at) }),
           atIndex > fromIndex {
            return true
        }
        if snapshot.isInMotion == true,
           stopCodesMatch(snapshot.prevStopCode, fromCode),
           !stopCodesMatch(snapshot.atStationCode, fromCode) {
            return true
        }
        if snapshot.isInMotion == true,
           Date() >= departure.addingTimeInterval(-30) {
            return true
        }
        if let km = snapshot.trainDistanceToOriginKm, km > 0.8,
           Date() >= departure.addingTimeInterval(-60) {
            return true
        }
        return false
    }

    /// Timetable departure moved by the live delay (glance ≥ 1 min, or a later NextService
    /// prediction). Never earlier than the timetable — trains don't leave origin early.
    static func expectedDeparture(
        scheduled: Date,
        glanceDelaySeconds: Int?,
        nextServiceDeparture: Date?
    ) -> Date {
        var expected = scheduled
        if let delay = glanceDelaySeconds, delay >= 60 {
            expected = max(expected, scheduled.addingTimeInterval(TimeInterval(delay)))
        }
        // NextService can match the wrong trip after leave; ignore absurd predictions.
        if let next = nextServiceDeparture,
           next.timeIntervalSince(scheduled) <= 45 * 60 {
            expected = max(expected, next)
        }
        return expected
    }

    /// GO places the train at or beyond a stop after the boarding stop.
    private static func glanceIsPastOrigin(
        _ glance: ActiveTrainPatch?,
        corridor: [String],
        fromCode: String
    ) -> Bool {
        guard let glance,
              let fromIndex = corridor.firstIndex(where: { stopCodesMatch($0, fromCode) }) else {
            return false
        }
        func index(of code: String?) -> Int? {
            guard let code = code?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty else { return nil }
            return corridor.firstIndex(where: { stopCodesMatch($0, code) })
        }
        if let at = index(of: glance.atStationCode), at > fromIndex { return true }
        if let prev = index(of: glance.prevStopCode), prev > fromIndex { return true }
        if glance.isInMotion == true,
           let prev = index(of: glance.prevStopCode), prev == fromIndex,
           !stopCodesMatch(glance.atStationCode, fromCode) {
            return true
        }
        return false
    }

    // MARK: - UP Express (GTFS-RT)

    /// Live Activity refresh for UP: TripUpdates for times/delay, VehiclePosition for motion.
    private static func refreshUPExpress(payload: TripReminderPayload) async -> Snapshot {
        var snapshot = cachedSnapshot(for: payload.id) ?? Snapshot(
            departureDate: payload.departureDate,
            arrivalDate: payload.arrivalDate,
            statusLabel: payload.statusLabel,
            statusDetail: payload.statusDetail,
            fromPlatformText: nil,
            toPlatformText: nil,
            stopPlatforms: [:],
            isInMotion: nil,
            atStationCode: nil,
            atStationName: nil,
            prevStopCode: nil,
            nextStopCode: nil,
            corridorStopCodes: payload.resolvedStopCodes
        )

        async let tripUpdatesFeed = fetchUPTripUpdates()
        async let vehicleFeed = fetchUPVehiclePositions()
        let (updates, vehicles) = await (tripUpdatesFeed, vehicleFeed)

        let overlay = matchUPTripOverlay(in: updates, payload: payload)
        if let overlay {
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

        let motion = matchUPVehicleMotion(in: vehicles, payload: payload)
        if overlay != nil || motion != nil { snapshot.lastLiveUpdateAt = Date() }
        if let motion {
            snapshot.isInMotion = motion.isInMotion
            snapshot.atStationCode = motion.atStationCode
            snapshot.atStationName = motion.atStationName
            snapshot.prevStopCode = motion.prevStopCode
            snapshot.nextStopCode = motion.nextStopCode
        }

        if overlay == nil && motion == nil {
            let isCancelled = snapshot.statusLabel.localizedCaseInsensitiveContains("cancel")
                || DepartureStatus(fromString: snapshot.statusLabel) == .cancelled
            if snapshot.departureDate <= Date() && !isCancelled {
                snapshot.statusLabel = DepartureStatus.trackingUnavailable.label
                snapshot.statusDetail = nil
                snapshot.isInMotion = nil
                snapshot.atStationCode = nil
                snapshot.atStationName = nil
            }
        }

        applyClockArrivedIfNeeded(snapshot: &snapshot, toCode: payload.toCode)
        storeSnapshot(snapshot, for: payload.id)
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
        let overlays = UPExpressService.overlays(from: feed)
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
            if let matched = stopCodes.first(where: { LiveActivityStopProgress.passengerCodesMatch($0, stopID) }) {
                motion.atStationCode = matched
                motion.atStationName = stationName(forUPStopCode: matched)
            }
        } else if let stopID, !stopID.isEmpty {
            // IN_TRANSIT_TO / INCOMING_AT — approaching `stop_id`.
            motion.isInMotion = true
            if let matched = stopCodes.first(where: { LiveActivityStopProgress.passengerCodesMatch($0, stopID) }) {
                motion.nextStopCode = matched
                if let index = stopCodes.firstIndex(of: matched), index > 0 {
                    motion.prevStopCode = stopCodes[index - 1]
                }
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

    nonisolated static func normalizeTripNumber(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.drop(while: { $0 == "0" })
        return stripped.isEmpty ? "0" : String(stripped)
    }

    static func matchActiveTrain(in trains: [ActiveTrain], payload: TripReminderPayload) -> ActiveTrain? {
        if let tripNumber = payload.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
           !tripNumber.isEmpty {
            // Exact trip only — fuzzy line/origin matching can attach a different
            // train (e.g. one at Danforth) when this trip briefly leaves the feed.
            return trains.first(where: { tripNumbersMatch($0.tripNumber, tripNumber) })
        }

        // Motion fallback only when no trip number was seeded.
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
        if trimmed.lowercased().hasPrefix("platform")
            || trimmed.lowercased().hasPrefix("gate ")
            || trimmed.lowercased().hasPrefix("bay ")
            || trimmed.lowercased().hasPrefix("zone ")
            || trimmed.lowercased().hasPrefix("scheduled")
            || trimmed.lowercased().hasPrefix("predicted") {
            return trimmed
        }
        return "Platform \(trimmed)"
    }

    /// Keep per-stop platforms from earlier refreshes — Schedule/Trip re-fetches can be partial.
    private static func mergeStopPlatforms(
        _ existing: inout [String: String],
        with incoming: [String: String]
    ) {
        for (key, value) in incoming {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            existing[key] = value
        }
    }

    /// Keep dual platforms ("5 & 6") when a refresh only returns one of those numbers.
    /// Still accept a real reassignment (e.g. dual → a platform outside that pair).
    static func preferredPlatformText(existing: String?, incoming: String?) -> String? {
        guard let incoming = platformLabel(incoming) ?? incoming?.trimmingCharacters(in: .whitespacesAndNewlines),
              !incoming.isEmpty else {
            return existing
        }
        guard let existing, !existing.isEmpty else { return incoming }

        let existingTokens = platformNumberTokens(in: existing)
        let incomingTokens = platformNumberTokens(in: incoming)

        let moreCertain = PlatformCertainty(token: incoming) > PlatformCertainty(token: existing)
        if existingTokens.count >= 2, incomingTokens.count == 1,
           existingTokens.contains(incomingTokens[0]) {
            return existing
        }
        // Same platforms in another spelling ("Platform 7 & 8" vs Union board "7/8").
        if !existingTokens.isEmpty, Set(existingTokens) == Set(incomingTokens) {
            return moreCertain ? incoming : existing
        }
        return incoming
    }

    /// True when two labels name the same platforms, however GO spelled them.
    static func samePlatforms(_ lhs: String, _ rhs: String) -> Bool {
        let left = Set(platformNumberTokens(in: lhs))
        return !left.isEmpty ? left == Set(platformNumberTokens(in: rhs)) : lhs == rhs
    }

    private static func platformNumberTokens(in raw: String) -> [String] {
        let stripped = PlatformCertainty.stripMarkers(raw)
            .replacingOccurrences(of: "Scheduled platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Predicted platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Plat ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " and ", with: "&", options: .caseInsensitive)
            .replacingOccurrences(of: "/", with: "&")
            .replacingOccurrences(of: ",", with: "&")

        return stripped
            .split(separator: "&", omittingEmptySubsequences: true)
            .map { fragment in
                fragment
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .uppercased()
                    .filter { $0.isNumber || ($0 >= "A" && $0 <= "Z") }
            }
            .map { token in
                token.hasPrefix("P") ? String(token.dropFirst()) : token
            }
            .filter { !$0.isEmpty && $0.contains(where: \.isNumber) }
    }

    // MARK: - Patches

    private struct NextServicePatch {
        /// Live origin departure from NextService Computed/Estimated (pre-departure only).
        var departureDate: Date?
        var statusLabel: String?
        var statusDetail: String?
        var fromPlatformText: String?
        var platformFromExactTripMatch: Bool = false
        /// NextService reported an ActualPlatform, not just ScheduledPlatform.
        var platformIsActual: Bool = false
    }

    /// Platforms + Scheduled/Computed corridor times from Schedule/Trip.
    /// Also carries the from→to stop list so Live Activities aren't stuck on `[UN, AL]`.
    private struct TripTrackPatch {
        var fromPlatformText: String?
        /// Origin stop has Track.Actual, not just Track.Scheduled.
        var fromPlatformIsActual = false
        var toPlatformText: String?
        var stopPlatforms: [String: String] = [:]
        var corridorStopCodes: [String] = []
        var corridorStopTimes: [Date] = []
        var scheduledDeparture: Date?
        var scheduledArrival: Date?
        var computedDeparture: Date?
        var computedArrival: Date?
    }

    private struct ActiveTrainPatch {
        var statusLabel: String?
        var statusDetail: String?
        /// Raw delay from ServiceataGlance for ETA shifts (seconds).
        var delaySeconds: Int?
        var isInMotion: Bool?
        var atStationCode: String?
        var atStationName: String?
        var prevStopCode: String?
        var nextStopCode: String?
        var trainLatitude: Double?
        var trainLongitude: Double?
    }

    /// Flat NextService rows carry seconds (20:00:00 → 20:00:54); under a minute is not a delay.
    static func nextServiceDelayMinutes(scheduled: Date?, computed: Date?) -> Int? {
        guard let scheduled, let computed else { return nil }
        let seconds = computed.timeIntervalSince(scheduled)
        return seconds >= 60 ? Int(round(seconds / 60)) : nil
    }

    /// `responded` is true whenever Metrolinx answered, even if this trip isn't listed yet.
    private static func fetchNextServicePatch(
        for payload: TripReminderPayload
    ) async -> (patch: NextServicePatch?, responded: Bool) {
        do {
            let response = try await GOTransitService.shared.getNextService(stopCode: payload.fromCode)
            let matchResult = findNextServiceTrip(in: response, matching: payload)
            guard let match = matchResult.trip else { return (nil, true) }

            let now = Date()
            let scheduledDate = dateFromTransitTime(
                match.scheduledDepartureTime ?? match.scheduledTime,
                reference: payload.departureDate
            )
            let computedDate = dateFromTransitTime(
                match.computedDepartureTime ?? match.estimatedTime,
                reference: payload.departureDate
            )

            let delayMinutes = Self.nextServiceDelayMinutes(scheduled: scheduledDate, computed: computedDate)

            var patch = NextServicePatch(platformFromExactTripMatch: matchResult.exactTripNumberMatch)

            // Only treat as Delayed when the clock delta is a full minute+.
            // Status "M" alone means Modified (RT applied), not late — 3817 was ~27s
            // off schedule and was incorrectly painted Delayed on the Live Activity.
            // Arrival is applied in refresh() from Schedule/Trip scheduledArrival + shift —
            // never by adding shift onto a possibly-live payload.arrivalDate.
            if let delayMinutes, delayMinutes > 0, let computedDate {
                patch.departureDate = computedDate
                patch.statusLabel = DepartureStatus.delayed.label
                patch.statusDetail = "+\(delayMinutes)m"
            } else if let status = match.status, !status.isEmpty {
                let parsed = DepartureStatus(fromString: status)
                // Explicit Delayed/Cancelled/etc. from letter codes; "M" → On Time above.
                if parsed == .delayed {
                    // Letter "D" without a usable minute delta — still surface Delayed,
                    // but don't invent a +Nm chip.
                    patch.statusLabel = parsed.label
                    patch.statusDetail = nil
                } else if parsed == .cancelled || parsed == .boarding || parsed == .departed || parsed == .early {
                    patch.statusLabel = parsed.label
                    patch.statusDetail = nil
                } else {
                    patch.statusLabel = DepartureStatus.onTime.label
                    patch.statusDetail = nil
                }
            } else if payload.departureDate < now {
                patch.statusLabel = DepartureStatus.departed.label
            }

            // Never take platform from a fuzzy “closest trip” match — that caused
            // wrong platforms (e.g. another LE train’s 12 while 9138 was still 11).
            if matchResult.exactTripNumberMatch,
               let platform = match.resolvedPlatform,
               !platform.isEmpty {
                patch.fromPlatformText = platformLabel(platform)
                patch.platformIsActual = TripService.normalizedPlatform(match.actualPlatform) != nil
            }

            return (patch, true)
        } catch {
            #if DEBUG
            print("[LiveActivityTripUpdater] NextService failed: \(error.localizedDescription)")
            #endif
            return (nil, false)
        }
    }

    /// Outcome of a Schedule/Trip lookup — lets callers tell a genuine "no such trip today"
    /// (a valid HTTP 200 with an empty body) apart from a transient fetch failure. The former
    /// is the "ghost train" signal; the latter must never trigger a false unverified state.
    private enum ScheduleLookup {
        case found(TripTrackPatch)
        /// Metrolinx returned a valid response with no stops for this trip + service day.
        case absentForDay
        /// Fetch threw or produced no usable answer (network/API error).
        case failed

        var patch: TripTrackPatch? {
            if case .found(let patch) = self { return patch }
            return nil
        }

        var isAbsentForDay: Bool {
            if case .absentForDay = self { return true }
            return false
        }
    }

    /// Schedule/Trip tracks for departure + arrival stops (same source trip detail uses).
    /// Cached per trip+day for the Live Activity session so 15s polls don't refetch the timetable.
    private static func fetchTripTrackLookup(for payload: TripReminderPayload) async -> ScheduleLookup {
        guard let cacheKey = scheduleCacheKey(for: payload) else {
            return .failed
        }
        if let fresh = cachedTripTracks(for: cacheKey, allowStale: false) {
            return .found(fresh)
        }

        guard let tripNumber = payload.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
              !tripNumber.isEmpty else {
            if let stale = cachedTripTracks(for: cacheKey, allowStale: true) { return .found(stale) }
            return .failed
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let day = formatter.string(from: payload.departureDate)

        func buildPatch(from data: Data) -> TripTrackPatch? {
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }

            let stops = findTripStopDictionaries(in: object)
            guard !stops.isEmpty else { return nil }

            var patch = TripTrackPatch()
            let orderedStops = (try? TripDetailScheduleStopParser.parse(from: data, referenceDate: payload.departureDate)) ?? []
            patch.corridorStopCodes = corridorStopCodes(
                from: orderedStops.map(\.code),
                fromCode: payload.fromCode,
                toCode: payload.toCode
            )
            let corridorTimes = patch.corridorStopCodes.compactMap { code in
                orderedStops.first(where: { stopCodesMatch($0.code, code) }).map { $0.scheduledTime ?? $0.time }
            }
            if corridorTimes.count == patch.corridorStopCodes.count {
                patch.corridorStopTimes = corridorTimes
            }
            for stop in stops {
                let code = stringValue(["Code", "StopCode"], in: stop) ?? ""
                if let label = trackPlatformLabel(from: stop), !code.isEmpty {
                    let key = GOStation.canonicalStopCode(for: code) ?? code.uppercased()
                    patch.stopPlatforms[key] = label
                }

                if stopCodesMatch(code, payload.fromCode) {
                    if let label = trackPlatformLabel(from: stop) {
                        patch.fromPlatformText = label
                    }
                    let track = stop["Track"] as? [String: Any] ?? [:]
                    patch.fromPlatformIsActual = normalizedPlatform(stringValue(["Actual"], in: track)) != nil
                    let times = tripOriginDepartureTimes(from: stop, reference: payload.departureDate)
                    patch.scheduledDeparture = times.scheduled ?? patch.scheduledDeparture
                    // Distinct computed only when it meaningfully differs from schedule.
                    if let scheduled = times.scheduled, let computed = times.computed,
                       abs(computed.timeIntervalSince(scheduled)) >= 45 {
                        patch.computedDeparture = computed
                    } else if times.scheduled == nil {
                        patch.computedDeparture = times.computed ?? patch.computedDeparture
                    }
                } else if stopCodesMatch(code, payload.toCode) {
                    if let label = trackPlatformLabel(from: stop) {
                        patch.toPlatformText = label
                    }
                    let times = tripDestinationArrivalTimes(from: stop, reference: payload.departureDate)
                    patch.scheduledArrival = times.scheduled ?? patch.scheduledArrival
                    if let scheduled = times.scheduled, let computed = times.computed,
                       abs(computed.timeIntervalSince(scheduled)) >= 45 {
                        patch.computedArrival = computed
                    } else if times.scheduled == nil {
                        patch.computedArrival = times.computed ?? patch.computedArrival
                    }
                }
            }
            return patch
        }

        // Track how the schedule endpoint responded so callers can tell "no such trip today"
        // (valid empty 200) from a transient fetch failure (throw / network).
        var resolvedPatch: TripTrackPatch?
        var sawValidEmptyResponse = false
        var sawFetchFailure = false

        func attempt(day: String) async {
            do {
                let data = try await GOTransitService.shared.getTripSchedule(date: day, tripNumber: tripNumber)
                if let patch = buildPatch(from: data) {
                    resolvedPatch = patch
                } else {
                    sawValidEmptyResponse = true
                }
            } catch {
                sawFetchFailure = true
            }
        }

        await attempt(day: day)

        // Operational service day fallback for early-morning trips (00:00 to 04:00)
        if resolvedPatch == nil {
            let hour = Calendar.current.component(.hour, from: payload.departureDate)
            if hour < 4,
               let prevDate = Calendar.current.date(byAdding: .day, value: -1, to: payload.departureDate) {
                await attempt(day: formatter.string(from: prevDate))
            }
        }

        if let resolvedPatch {
            var validated = resolvedPatch
            if let dep = validated.scheduledDeparture, let arr = validated.scheduledArrival {
                validated.scheduledArrival = TransitDateParser.sanitizeArrivalDate(departureDate: dep, arrivalDate: arr)
            }
            storeTripTracks(validated, for: cacheKey)
            return .found(validated)
        }

        // Prefer a schedule captured earlier this session over any "absent" claim — a
        // mid-session empty response is a transient miss, not proof the trip vanished.
        if let stale = cachedTripTracks(for: cacheKey, allowStale: true) {
            return .found(stale)
        }

        // Only call a trip "absent" when Metrolinx gave a clean empty answer and never errored.
        if sawValidEmptyResponse && !sawFetchFailure {
            return .absentForDay
        }
        return .failed
    }

    /// Origin row — departure clock only (never an arrival field on the FROM stop).
    static func tripOriginDepartureTimes(
        from stop: [String: Any],
        reference: Date
    ) -> (scheduled: Date?, computed: Date?) {
        let departureContainer = stop["DepartureTime"] as? [String: Any]
        let scheduledRaw = stringValue(["Scheduled"], in: departureContainer ?? [:])
            ?? stringValue(["ScheduledTime", "sortingTime", "SortingTime", "Time"], in: stop)
        let computedRaw = stringValue(["Computed"], in: departureContainer ?? [:])
            ?? stringValue(["ComputedTime", "EstimatedTime", "ActualTime"], in: stop)
        return (
            dateFromTransitTime(scheduledRaw, reference: reference, isArrival: false),
            dateFromTransitTime(computedRaw, reference: reference, isArrival: false)
        )
    }

    /// Destination row — arrival clock first; terminal stops may only publish DepartureTime.
    static func tripDestinationArrivalTimes(
        from stop: [String: Any],
        reference: Date
    ) -> (scheduled: Date?, computed: Date?) {
        let arrivalContainer = stop["ArrivalTime"] as? [String: Any]
        let departureContainer = stop["DepartureTime"] as? [String: Any]
        let scheduledRaw = stringValue(["Scheduled"], in: arrivalContainer ?? [:])
            ?? stringValue(["Scheduled"], in: departureContainer ?? [:])
            ?? stringValue(["ScheduledTime", "sortingTime", "SortingTime", "Time"], in: stop)
        let computedRaw = stringValue(["Computed"], in: arrivalContainer ?? [:])
            ?? stringValue(["Computed"], in: departureContainer ?? [:])
            ?? stringValue(["ComputedTime", "EstimatedTime", "ActualTime"], in: stop)
        return (
            dateFromTransitTime(scheduledRaw, reference: reference, isArrival: true),
            dateFromTransitTime(computedRaw, reference: reference, isArrival: true)
        )
    }

    /// Assigned Union platform for this exact trip ("Platform 5 & 6"), nil when not posted.
    private static func fetchUnionBoardPlatform(for payload: TripReminderPayload) async -> String? {
        guard stopCodesMatch(payload.fromCode, "UN"),
              let tripNumber = payload.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
              !tripNumber.isEmpty,
              let response = try? await GOTransitService.shared.getUnionDepartures() else {
            return nil
        }
        let platforms = GoViewModel.extractUnionPlatforms(from: response)
        let key = normalizeTripNumber(tripNumber).uppercased()
        return platformLabel(platforms[key])
    }

    private static func fetchActiveTrainPatch(for payload: TripReminderPayload) async -> ActiveTrainPatch? {
        do {
            let response = try await GOTransitService.shared.getActiveTrains()
            guard let train = matchActiveTrain(in: response.activeTrains, payload: payload),
                  LiveTrainPlausibility.isUsable(train) else {
                return nil
            }

            var patch = ActiveTrainPatch(
                isInMotion: train.isInMotion,
                atStationCode: train.atStationCode,
                atStationName: train.atStationCode.flatMap {
                    GOStation.station(forStopCode: $0)?.displayName
                },
                prevStopCode: train.prevStopCode,
                nextStopCode: train.nextStopCode,
                trainLatitude: train.latitude,
                trainLongitude: train.longitude
            )
            patch.delaySeconds = train.delaySeconds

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

    /// Ordered passenger stops between FROM and TO from a Schedule/Trip stop list.
    private static func corridorStopCodes(
        from stopCodes: [String],
        fromCode: String,
        toCode: String
    ) -> [String] {
        var codes: [String] = []
        var seen = Set<String>()
        for raw in stopCodes {
            let key = GOStationStopCodes.canonical(for: raw)?.uppercased() ?? raw.uppercased()
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            codes.append(key)
        }
        guard let start = codes.firstIndex(where: { stopCodesMatch($0, fromCode) }),
              let end = codes.lastIndex(where: { stopCodesMatch($0, toCode) }),
              start <= end else {
            return []
        }
        return Array(codes[start...end])
    }

    private static func stopCodesMatch(_ lhs: String?, _ rhs: String) -> Bool {
        guard let lhs else { return false }
        let a = lhs.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let b = rhs.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        if let ca = GOStation.canonicalStopCode(for: a),
           let cb = GOStation.canonicalStopCode(for: b) {
            return ca == cb
        }
        return a.hasPrefix(b) || b.hasPrefix(a)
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
        if let scheduledNorm {
            return platformLabel(ProFeatureGate.platformChipRawText(
                platform: nil,
                likelyPlatform: scheduledNorm,
                hasPlatformAccess: true
            ))
        }
        return platformLabel(actualNorm ?? scheduledNorm)
    }

    private static func normalizedPlatform(_ value: String?) -> String? {
        TripService.normalizedPlatform(value)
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

    /// Every caller passes the trip's departure as `reference`, so the parsed clock is snapped
    /// onto that trip's day. Without it, an after-midnight "24:17" from the previous service
    /// day reads as tomorrow night and gets saved back into the trip.
    private static func dateFromTransitTime(_ raw: String?, reference: Date, isArrival: Bool = false) -> Date? {
        TransitDateParser.parseTransitDateWithReference(raw, reference: reference, isArrival: isArrival)
            .map { TransitDateParser.snapToTripDay($0, anchor: reference, isArrival: isArrival) }
    }

    /// Precompute train → boarding-station distance for commute-phase CarPlay UI.
    private static func applyTrainDistanceToOrigin(
        snapshot: inout Snapshot,
        fromCode: String,
        preDeparture: Bool
    ) {
        if OriginBoardingState.isStoppedAtOrigin(
            fromCode: fromCode,
            atStationCode: snapshot.atStationCode,
            isInMotion: snapshot.isInMotion
        ) {
            snapshot.trainDistanceToOriginKm = 0
            return
        }

        guard let lat = snapshot.trainLatitude,
              let lon = snapshot.trainLongitude,
              let station = GOStation.station(forStopCode: fromCode) else {
            return
        }

        let trainLocation = CLLocation(latitude: lat, longitude: lon)
        let originLocation = CLLocation(latitude: station.latitude, longitude: station.longitude)
        let meters = trainLocation.distance(from: originLocation)
        snapshot.trainDistanceToOriginKm = max(0, meters / 1_000)
    }

    /// Precompute train → destination-station distance for arrival & welcome triggers.
    private static func applyTrainDistanceToDestination(
        snapshot: inout Snapshot,
        toCode: String
    ) {
        guard let lat = snapshot.trainLatitude,
              let lon = snapshot.trainLongitude,
              let station = GOStation.station(forStopCode: toCode) else {
            return
        }

        let trainLocation = CLLocation(latitude: lat, longitude: lon)
        let destLocation = CLLocation(latitude: station.latitude, longitude: station.longitude)
        let meters = trainLocation.distance(from: destLocation)
        snapshot.trainDistanceToDestinationKm = max(0, meters / 1_000)
    }
}
