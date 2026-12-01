//
//  LiveActivityContentStateBuilder.swift
//  Go Transit-Tracker
//
//  Builds TripReminderActivityAttributes.ContentState from a live API snapshot
//  and trip payload. Shared by TrainTrackingManager, ReminderManager, and the
//  ActivityKit push registration client so local + server paths stay aligned.
//

import Foundation

enum LiveActivityContentStateBuilder {
    /// Ranks concurrent Live Activities from this app by urgency so ActivityKit's
    /// Dynamic Island / Smart Stack ordering reflects what's happening soonest for
    /// the rider, instead of defaulting to "most recently updated" (every
    /// `ActivityContent` here left `relevanceScore` at its 0 default before this).
    /// Before departure, rank by time-to-boarding; once departed, the rider's
    /// attention shifts to arrival, so rank by time-to-arrival instead. Sooner
    /// events score higher. A 0.05 floor keeps a far-off trip from losing to
    /// unrelated system Live Activities entirely.
    static func relevanceScore(departureDate: Date, arrivalDate: Date, now: Date = Date()) -> Double {
        let target = now >= departureDate ? arrivalDate : departureDate
        let secondsAway = target.timeIntervalSince(now)
        let horizon: TimeInterval = 2 * 60 * 60
        let normalized = 1 - min(1, max(0, secondsAway / horizon))
        return max(0.05, normalized)
    }

    /// Combined trips use their whole saved schedule. A first-train push cannot
    /// represent a later train or bus, and could end the activity at the transfer.
    static func isMultiLegJourney(payload: TripReminderPayload) -> Bool {
        let legs = BusJourneyLegStore.shared.legs(forID: payload.id) ?? []
        return legs.count > 1
    }

    /// Push updates are safe when the server will keep the saved timetable
    /// (`isScheduledOnlyTrip`: mode bus, or any numeric bus-stop code). A rail-only
    /// transfer stays local so a first-train refresh cannot end the card at the transfer.
    static func registersPushUpdates(payload: TripReminderPayload) -> Bool {
        guard isMultiLegJourney(payload: payload) else { return true }
        if payload.mode == "bus" { return true }
        return payload.resolvedStopCodes.contains { code in
            let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.count >= 3 && trimmed.allSatisfy(\.isNumber)
        }
    }

    /// Copy the saved itinerary into stable ActivityAttributes; push updates cannot
    /// remove names or colors when the app is suspended.
    static func journeyLegs(payload: TripReminderPayload) -> [TripLiveActivityJourneyLeg]? {
        let legs = BusJourneyLegStore.shared.legs(forID: payload.id) ?? []
        guard payload.mode == "bus" || legs.count > 1 || legs.contains(where: { $0.mode == .bus }) else { return nil }
        if legs.isEmpty {
            return [TripLiveActivityJourneyLeg(route: payload.lineCode ?? "GO", mode: payload.mode,
                colorHex: GOBusRouteColor.fillHex(for: payload.lineCode ?? "GO"),
                stopCodes: [payload.fromCode, payload.toCode], stopNames: [payload.fromName, payload.toName],
                stopTimes: [payload.departureDate, payload.arrivalDate], hasKnownStoppingPattern: false)]
        }
        func name(_ supplied: String?, code: String, fallback: String) -> String {
            let text = supplied?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !text.isEmpty && text.caseInsensitiveCompare(code) != .orderedSame { return text }
            return GOStopSearchCatalog.shared.entry(forCode: code)?.name
                ?? GOStation.station(forStopCode: code)?.displayName ?? fallback
        }
        let metadata = legs.map { leg in
            let route = leg.lineCode ?? "GO"
            return TripLiveActivityJourneyLeg(route: route, mode: leg.mode == .bus ? "bus" : "train",
                colorHex: leg.mode == .bus ? GOBusRouteColor.fillHex(for: route) : (GOLine.find(code: route)?.color ?? "00853F"),
                stopCodes: [leg.boardStopCode ?? payload.fromCode] + leg.intermediateStops.map(\.code) + [leg.alightStopCode ?? payload.toCode],
                stopNames: [name(leg.boardStopName, code: leg.boardStopCode ?? payload.fromCode, fallback: payload.fromName)]
                    + leg.intermediateStops.map { name($0.name, code: $0.code, fallback: "Bus stop") }
                    + [name(leg.alightStopName, code: leg.alightStopCode ?? payload.toCode, fallback: payload.toName)],
                stopTimes: [leg.departDate] + leg.intermediateStops.map(\.time) + [leg.arriveDate])
        }
        // Leave space for ContentState and the ordinary ActivityAttributes fields.
        // Long local-bus patterns can otherwise exceed ActivityKit's 4 KB limit.
        let codesSize = (try? JSONEncoder().encode(payload.resolvedStopCodes).count) ?? 0
        let budget = max(600, 2600 - codesSize)
        if ((try? JSONEncoder().encode(metadata).count) ?? Int.max) <= budget { return metadata }
        let compactNames = metadata.map { leg in
            TripLiveActivityJourneyLeg(route: leg.route, mode: leg.mode, colorHex: leg.colorHex,
                stopCodes: leg.stopCodes, stopNames: leg.stopNames.indices.map {
                    $0 == 0 || $0 == leg.stopNames.count - 1 ? leg.stopNames[$0] : ""
                }, stopTimes: leg.stopTimes, hasKnownStoppingPattern: leg.hasKnownStoppingPattern)
        }
        if ((try? JSONEncoder().encode(compactNames).count) ?? Int.max) <= budget { return compactNames }
        return metadata.map { leg in
            TripLiveActivityJourneyLeg(route: leg.route, mode: leg.mode, colorHex: leg.colorHex,
                stopCodes: [leg.stopCodes.first ?? "", leg.stopCodes.last ?? ""],
                stopNames: [leg.boardingName, leg.alightingName], stopTimes: [leg.departure, leg.arrival],
                hasKnownStoppingPattern: false)
        }
    }

    /// Prefer Schedule/Trip corridor over the live-board `[from, to]` fallback (trip 1017).
    static func preferredStopCodes(payloadCodes: [String], scheduleCodes: [String]) -> [String] {
        let payload = payloadCodes.filter { !$0.isEmpty }
        let schedule = scheduleCodes.filter { !$0.isEmpty }
        if schedule.count > payload.count { return schedule }
        if payload.count >= 2 { return payload }
        if schedule.count >= 2 { return schedule }
        return payload
    }

    /// In-trip tracking board state (Dynamic Island + Lock Screen).
    static func trackingState(
        snapshot: LiveActivityTripUpdater.Snapshot,
        payload: TripReminderPayload,
        previousLastPassedIndex: Int = -1
    ) -> TripReminderActivityAttributes.ContentState {
        let stopCodes = preferredStopCodes(
            payloadCodes: payload.resolvedStopCodes,
            scheduleCodes: snapshot.corridorStopCodes
        )
        let stopTimes = alignedStopTimes(
            stopCodes: stopCodes,
            corridorCodes: snapshot.corridorStopCodes,
            corridorTimes: snapshot.corridorStopTimes
        )
        let glanceProgress = LiveActivityStopProgress.spineProgress(
            stopCodes: stopCodes,
            atStationCode: snapshot.atStationCode,
            prevStopCode: snapshot.prevStopCode,
            nextStopCode: snapshot.nextStopCode
        )
        var lastPassed: Int
        var glanceMatchedPassengerStop: Bool
        switch glanceProgress {
        case .unknown:
            lastPassed = -1
            glanceMatchedPassengerStop = false
        case .matched(let index):
            lastPassed = index
            glanceMatchedPassengerStop = true
        }

        let fromIndex = stopCodes.firstIndex(where: {
            LiveActivityStopProgress.passengerCodesMatch($0, payload.fromCode)
        })
        let hasLeft = (fromIndex != nil) && hasEvidenceLeftBoardingOrigin(
            stopCodes: stopCodes,
            fromIndex: fromIndex!,
            fromCode: payload.fromCode,
            atStationCode: snapshot.atStationCode,
            prevStopCode: snapshot.prevStopCode,
            isInMotion: snapshot.isInMotion,
            departureDate: snapshot.departureDate,
            trainDistanceToOriginKm: snapshot.trainDistanceToOriginKm,
            statusLabel: snapshot.statusLabel,
            statusDetail: snapshot.statusDetail,
            previousLastPassedIndex: previousLastPassedIndex
        )

        // At origin means nothing has been passed — don't keep a dest-as-Next jump (1017).
        // But if the train has left origin, it has passed origin (station 0).
        if LiveActivityStopProgress.passengerCodesMatch(snapshot.atStationCode, payload.fromCode) {
            if !hasLeft {
                lastPassed = -1
                glanceMatchedPassengerStop = true
            } else if let fromIdx = fromIndex {
                lastPassed = max(lastPassed, fromIdx)
                glanceMatchedPassengerStop = true
            }
        }

        if snapshot.statusLabel.localizedCaseInsensitiveContains("arrived")
            || LiveActivityStopProgress.passengerCodesMatch(snapshot.atStationCode, payload.toCode)
            || Date() >= snapshot.arrivalDate {
            lastPassed = max(lastPassed, stopCodes.count - 1)
            glanceMatchedPassengerStop = true
        }

        // Trip 1037 flap: glance briefly publishes Next=Appleby while still pre-board at Union,
        // which advances lastPassed and flips the strip to “Next stop Appleby” for ~15s.
        // Until we have real leave evidence, never let the spine past the boarding stop.
        if let fromIndex {
            if !hasLeft {
                lastPassed = min(lastPassed, fromIndex - 1)
                if lastPassed < 0 {
                    glanceMatchedPassengerStop = true
                }
            } else {
                lastPassed = max(lastPassed, fromIndex)
            }
        }

        lastPassed = monotonicLastPassedIndex(
            computed: lastPassed,
            previous: previousLastPassedIndex,
            stopCount: stopCodes.count,
            stopTimes: stopTimes,
            departureDate: snapshot.departureDate,
            arrivalDate: snapshot.arrivalDate,
            glanceMatchedPassengerStop: glanceMatchedPassengerStop,
            hasLeftOrigin: hasLeft
        )

        // Re-clamp after monotonic floor — a stale previous Appleby jump must not stick.
        if let fromIndex {
            if !hasLeft {
                lastPassed = min(lastPassed, fromIndex - 1)
            } else {
                lastPassed = max(lastPassed, fromIndex)
                // A train GO reports stopped at a stop is still there, whatever the
                // timetable floor says (Nov 13 QA: 1605 at Clarkson showed Next Oakville).
                if snapshot.isInMotion == false,
                   let at = snapshot.atStationCode,
                   let atIndex = stopCodes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, at) }),
                   atIndex > fromIndex, atIndex < stopCodes.count - 1 {
                    lastPassed = min(lastPassed, atIndex - 1)
                }
            }
        }

        let arrivedStatus = normalizedTrackingStatusLabel(snapshot: snapshot)

        var state = TripReminderActivityAttributes.ContentState.tracking(
            routeLabel: payload.routeLabel,
            departureDate: snapshot.departureDate,
            arrivalDate: snapshot.arrivalDate,
            lineName: payload.lineName,
            lineCode: payload.lineCode,
            statusLabel: arrivedStatus,
            statusDetail: arrivedStatus == "Arrived" ? nil : snapshot.statusDetail,
            fromPlatformText: snapshot.fromPlatformText,
            toPlatformText: snapshot.toPlatformText,
            isInMotion: snapshot.isInMotion,
            atStationCode: snapshot.atStationCode,
            atStationName: snapshot.atStationName,
            prevStopCode: snapshot.prevStopCode,
            nextStopCode: snapshot.nextStopCode,
            stopCodes: stopCodes,
            lastPassedIndex: lastPassed,
            stopPlatforms: snapshot.stopPlatforms,
            trainLatitude: snapshot.trainLatitude,
            trainLongitude: snapshot.trainLongitude,
            trainDistanceToOriginKm: snapshot.trainDistanceToOriginKm
        )
        state.fromPlatformConfirmed = snapshot.fromPlatformConfirmed
        state.stopTimes = stopTimes

        // App-logic decision trail: the exact inputs → resolved next stop. This is
        // the smoking-gun line for wrong-next-stop bugs (e.g. trip 3818 surfacing a
        // skipped express stop). `next` is what riders actually see.
        let resolvedNext = state.nextPassengerStopCode(fromCode: payload.fromCode, toCode: payload.toCode)
        DiagLog.app(
            "LA next-stop resolved",
            trip: payload.tripNumber,
            detail: [
                "next": resolvedNext ?? "--",
                "spineIdx": "\(lastPassed)",
                "glancePrev": snapshot.prevStopCode ?? "--",
                "glanceNext": snapshot.nextStopCode ?? "--",
                "spine": stopCodes.joined(separator: ">"),
                "corridorSrc": snapshot.corridorStopCodes.count >= 2 ? "schedule" : "payload"
            ]
        )

        let departed = hasLeft || DepartureStatus(fromString: arrivedStatus) == .departed
            || arrivedStatus == "Arrived"
        return state.withBoardByCountdown(scheduledDeparture: snapshot.scheduledDepartureDate ?? payload.departureDate, hasLeftOrigin: departed)
    }

    /// Strong signals the train has left the rider’s boarding stop — not glance `Next` alone.
    private static func hasEvidenceLeftBoardingOrigin(
        stopCodes: [String],
        fromIndex: Int,
        fromCode: String,
        atStationCode: String?,
        prevStopCode: String?,
        isInMotion: Bool?,
        departureDate: Date,
        trainDistanceToOriginKm: Double?,
        statusLabel: String? = nil,
        statusDetail: String? = nil,
        previousLastPassedIndex: Int = -1,
        now: Date = Date()
    ) -> Bool {
        if DepartureStatus(fromString: statusLabel) == .departed {
            return true
        }
        // Trains don't reverse: a between-stations "Delayed" poll must not undo a proven departure.
        if previousLastPassedIndex >= fromIndex {
            return true
        }

        // GO keeps At=origin with isInMotion=true while a late train dwells at the platform
        // (Nov 13 QA: 1007 at Union, 1110 at Clarkson, 9029 at Pickering). Only trust motion at
        // the origin once the departure is clearly overdue.
        if LiveActivityStopProgress.passengerCodesMatch(atStationCode, fromCode),
           now < departureDate.addingTimeInterval(
               TripReminderActivityAttributes.ContentState.originDwellGrace(statusDetail: statusDetail)
           ) {
            return false
        }

        let isPreDeparture = now < departureDate.addingTimeInterval(-60)

        // Pre-departure: if train is at or approaching origin, it has NOT left yet.
        if isPreDeparture {
            if LiveActivityStopProgress.passengerCodesMatch(atStationCode, fromCode) {
                return false
            }
            if OriginBoardingState.isStoppedAtOrigin(
                fromCode: fromCode,
                atStationCode: atStationCode,
                isInMotion: isInMotion
            ) {
                return false
            }
            if let km = trainDistanceToOriginKm,
               km > TripReminderActivityAttributes.ContentState.trainAtOriginDistanceThresholdKm {
                return false
            }
        }

        if let at = atStationCode,
           let atIndex = stopCodes.firstIndex(where: {
               LiveActivityStopProgress.passengerCodesMatch($0, at)
           }) {
            if atIndex > fromIndex { return true }
            if atIndex < fromIndex { return false }
            if isPreDeparture { return false }
            // Confirmed still at the origin stop, past the departure window, and not
            // reported moving: trust the live position over the clock below — a long
            // boarding dwell during an escalating delay is not evidence of departure
            // (3982: NextService kept re-predicting departure a few minutes out every
            // poll, so the clock alone would otherwise flip this to "Departed" while
            // the train was still confirmed sitting at the platform). A confirmed
            // `isInMotion == true` still falls through to the motion/clock heuristic
            // below (handles stale GPS snap-to-stop, e.g. trip 1017).
            if isInMotion != true { return false }
        }

        // Before departure time, motion at origin is arriving/positioning for boarding, not departure.
        if isPreDeparture {
            return false
        }

        // Past departure time: Left the boarding platform when in motion and rolling away from origin.
        if isInMotion == true,
           LiveActivityStopProgress.passengerCodesMatch(prevStopCode, fromCode),
           !LiveActivityStopProgress.passengerCodesMatch(atStationCode, fromCode) {
            return true
        }

        // Motion or distance alone can't tell a train approaching the stop from one leaving it
        // (Nov 13 QA: 6316, 9021, 7421, 3022 a minute short of the stop at departure time),
        // so the clock needs the dwell grace. Prev=origin above still catches a real leave.
        let graceEnded = now >= departureDate.addingTimeInterval(TripReminderActivityAttributes.ContentState.originDwellGraceSeconds)
        if isInMotion == true, graceEnded {
            return true
        }
        if let km = trainDistanceToOriginKm, km > 0.8, graceEnded {
            return true
        }

        return false
    }

    /// Keep progress when glance drops the trip or only publishes track codes.
    /// Trust a real passenger-stop match even if it is earlier than a prior false prefix match.
    private static func monotonicLastPassedIndex(
        computed: Int,
        previous: Int,
        stopCount: Int,
        stopTimes: [Date]?,
        departureDate: Date,
        arrivalDate: Date,
        glanceMatchedPassengerStop: Bool,
        hasLeftOrigin: Bool,
        now: Date = Date()
    ) -> Int {
        var result = computed
        if !glanceMatchedPassengerStop, stopCount >= 2, previous >= 0 {
            result = max(previous, result)
        }

        if hasLeftOrigin, stopCount >= 2 {
            let floor = timeProgressFloor(
                stopCount: stopCount,
                stopTimes: stopTimes,
                departureDate: departureDate,
                arrivalDate: arrivalDate,
                now: now
            )
            result = max(result, floor)
        }

        return result
    }

    /// Timetable times for `stopCodes`, or nil unless every stop has one.
    static func alignedStopTimes(stopCodes: [String], corridorCodes: [String], corridorTimes: [Date]) -> [Date]? {
        guard stopCodes.count >= 2, corridorCodes.count == corridorTimes.count else { return nil }
        let times = stopCodes.compactMap { code -> Date? in
            guard let index = corridorCodes.firstIndex(where: {
                LiveActivityStopProgress.passengerCodesMatch($0, code)
            }) else { return nil }
            return corridorTimes[index]
        }
        return times.count == stopCodes.count ? times : nil
    }

    /// Timetable-based floor for passed stations when glance is absent, dropped, or lagging.
    static func timeProgressFloor(
        stopCount: Int,
        stopTimes: [Date]? = nil,
        departureDate: Date,
        arrivalDate: Date,
        now: Date = Date()
    ) -> Int {
        guard stopCount >= 2 else { return -1 }
        let total = arrivalDate.timeIntervalSince(departureDate)
        guard total > 60 else { return -1 }
        let elapsed = now.timeIntervalSince(departureDate)
        guard elapsed > 0 else { return -1 }
        if now >= arrivalDate {
            return stopCount - 1
        }
        if let stopTimes, stopTimes.count == stopCount,
           let floor = TripReminderActivityAttributes.ContentState.scheduledStopFloorIndex(
               stopTimes: stopTimes, arrivalDate: arrivalDate, now: now
           ) {
            return floor
        }
        let fraction = min(max(elapsed / total, 0.0), 0.99)
        let floorIdx = Int(floor(fraction * Double(stopCount - 1)))
        return min(max(floorIdx, 0), stopCount - 2)
    }

    /// Leave-soon reminder board state.
    static func reminderState(
        snapshot: LiveActivityTripUpdater.Snapshot,
        payload: TripReminderPayload
    ) -> TripReminderActivityAttributes.ContentState {
        let stopCodes = preferredStopCodes(
            payloadCodes: payload.resolvedStopCodes,
            scheduleCodes: snapshot.corridorStopCodes
        )
        let lastPassed = LiveActivityStopProgress.lastPassedIndex(
            stopCodes: stopCodes,
            atStationCode: snapshot.atStationCode,
            prevStopCode: snapshot.prevStopCode,
            nextStopCode: snapshot.nextStopCode
        )

        return TripReminderActivityAttributes.ContentState.reminder(
            routeLabel: payload.routeLabel,
            departureDate: snapshot.departureDate,
            arrivalDate: snapshot.arrivalDate,
            lineName: payload.lineName,
            lineCode: payload.lineCode,
            statusLabel: snapshot.statusLabel,
            statusDetail: snapshot.statusDetail,
            fromPlatformText: snapshot.fromPlatformText,
            toPlatformText: snapshot.toPlatformText,
            stopPlatforms: snapshot.stopPlatforms,
            stopCodes: stopCodes,
            lastPassedIndex: lastPassed
        ).withBoardByCountdown(scheduledDeparture: snapshot.scheduledDepartureDate ?? payload.departureDate, hasLeftOrigin: false)
    }

    /// Lock Screen / Island read `statusLabel` for platform chips.
    private static func normalizedTrackingStatusLabel(snapshot: LiveActivityTripUpdater.Snapshot) -> String {
        return snapshot.statusLabel
    }
}
