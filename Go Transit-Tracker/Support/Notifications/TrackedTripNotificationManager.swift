//
//  TrackedTripNotificationManager.swift
//  Go Transit-Tracker
//
//  Dispatches status update notifications for active tracked trains:
//  - Platform assigned / changed
//  - Delay updates (changes by >= 3 minutes)
//  - Inbound train arrived at origin station
//  - Train departed origin
//  - Train approaching destination (1 stop / ~4 min away)
//

import ActivityKit
import Foundation
@preconcurrency import UserNotifications
import CoreLocation

@MainActor
final class TrackedTripNotificationManager {
    static let shared = TrackedTripNotificationManager()

    private let center = UNUserNotificationCenter.current()
    private var cancelledTripIDs = Set<String>()
    /// Trips whose push session has a device token, so the server sends the boarding banner.
    private var serverBannerTripIDs = Set<String>()
    private var arrivalRequests: [String: ArrivalWelcomeFingerprint] = [:]

    struct ArrivalWelcomeFingerprint: Equatable {
        let title: String
        let body: String
        let fireSecond: Int

        init(title: String, body: String, fireDate: Date) {
            self.title = title
            self.body = body
            self.fireSecond = Int(fireDate.timeIntervalSince1970.rounded(.down))
        }
    }

    private func cancelArrivalWelcome(for tripID: String) {
        arrivalRequests.removeValue(forKey: tripID)
        NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: ["track-\(tripID)-arrival_welcome"])
    }

    static let announcementSound = UNNotificationSound(named: UNNotificationSoundName("announcement-chime.caf"))

    /// The chime is reserved for the moments a rider must act: the train is about to
    /// leave, it's late, or their stop is next. Everything else uses the system sound.
    static func usesChime(_ type: String) -> Bool {
        ["leave_soon", "arrived_origin", "delay_update", "approaching_dest", "get_off"].contains(type)
    }

    /// GO re-predicts a late train's delay every minute. Before departure either direction is
    /// actionable; on board only a materially worse arrival is. Mirrors the server's `shouldAlertDelay`.
    static func shouldAlertDelay(_ delay: Int, lastAlerted: Int?, departed: Bool) -> Bool {
        guard let lastAlerted else { return true }
        return departed ? delay - lastAlerted >= 10 : abs(delay - lastAlerted) >= 5
    }

    /// Saved trips can carry a bare "20"; live feeds send "Platform 20". A title needs the word
    /// ("20 Assigned" says nothing), so add it only when the text doesn't start with one.
    static func platformTitleLabel(_ platform: String, isBus: Bool) -> String {
        let startsWithWord = platform.range(of: "^\\p{L}{2,}", options: .regularExpression) != nil
        guard !startsWithWord else { return platform }
        return isBus ? String(localized: "Gate \(platform)") : String(localized: "Platform \(platform)")
    }

    static func sound(for type: String) -> UNNotificationSound {
        usesChime(type) ? announcementSound : .default
    }

    /// State tracked per active trip session to prevent duplicate notifications.
    struct TripNotificationState: Codable {
        var lastNotifiedPlatform: String?
        var lastNotifiedDelayMinutes: Int?
        var hasNotifiedTrainArrivedAtOrigin: Bool = false
        var hasNotifiedDeparted: Bool = false
        var hasNotifiedApproachingDestination: Bool = false
        var hasNotifiedArrivedDestination: Bool = false
        var hasNotifiedUnverified: Bool = false
        var notifiedApproachingStops: Set<String> = []
        var notifiedArrivedStops: Set<String> = []
        var notifiedSkippedStopCodes: Set<String> = []
        var hasSeededServiceAlertBaselines = false
        var serviceAlertBaselines: [String: String] = [:]
        var lastServiceAlertPushAt: Date?
        var lastServiceAlertPushFingerprints: [String] = []
        /// When the pre-armed "Train Departed" fallback is due. Once this passes it has fired,
        /// so a re-predicted departure must not arm it again.
        var departedFallbackFireDate: Date?
        var hasSeenTrainAwayFromOrigin = false

        private enum CodingKeys: String, CodingKey {
            case lastNotifiedPlatform
            case lastNotifiedDelayMinutes
            case hasNotifiedTrainArrivedAtOrigin
            case hasNotifiedDeparted
            case hasNotifiedApproachingDestination
            case hasNotifiedArrivedDestination
            case hasNotifiedUnverified
            case notifiedApproachingStops
            case notifiedArrivedStops
            case notifiedSkippedStopCodes
            case hasSeededServiceAlertBaselines
            case serviceAlertBaselines
            case lastServiceAlertPushAt
            case lastServiceAlertPushFingerprints
            case notifiedAlertIDs
            case departedFallbackFireDate
            case hasSeenTrainAwayFromOrigin
        }

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            lastNotifiedPlatform = try container.decodeIfPresent(String.self, forKey: .lastNotifiedPlatform)
            lastNotifiedDelayMinutes = try container.decodeIfPresent(Int.self, forKey: .lastNotifiedDelayMinutes)
            hasNotifiedTrainArrivedAtOrigin = try container.decodeIfPresent(Bool.self, forKey: .hasNotifiedTrainArrivedAtOrigin) ?? false
            hasNotifiedDeparted = try container.decodeIfPresent(Bool.self, forKey: .hasNotifiedDeparted) ?? false
            hasNotifiedApproachingDestination = try container.decodeIfPresent(Bool.self, forKey: .hasNotifiedApproachingDestination) ?? false
            hasNotifiedArrivedDestination = try container.decodeIfPresent(Bool.self, forKey: .hasNotifiedArrivedDestination) ?? false
            hasNotifiedUnverified = try container.decodeIfPresent(Bool.self, forKey: .hasNotifiedUnverified) ?? false
            notifiedApproachingStops = try container.decodeIfPresent(Set<String>.self, forKey: .notifiedApproachingStops) ?? []
            notifiedArrivedStops = try container.decodeIfPresent(Set<String>.self, forKey: .notifiedArrivedStops) ?? []
            notifiedSkippedStopCodes = try container.decodeIfPresent(Set<String>.self, forKey: .notifiedSkippedStopCodes) ?? []
            hasSeededServiceAlertBaselines = try container.decodeIfPresent(Bool.self, forKey: .hasSeededServiceAlertBaselines) ?? false
            serviceAlertBaselines = try container.decodeIfPresent([String: String].self, forKey: .serviceAlertBaselines) ?? [:]
            lastServiceAlertPushAt = try container.decodeIfPresent(Date.self, forKey: .lastServiceAlertPushAt)
            lastServiceAlertPushFingerprints = try container.decodeIfPresent([String].self, forKey: .lastServiceAlertPushFingerprints) ?? []
            _ = try container.decodeIfPresent(Set<String>.self, forKey: .notifiedAlertIDs)
            departedFallbackFireDate = try container.decodeIfPresent(Date.self, forKey: .departedFallbackFireDate)
            hasSeenTrainAwayFromOrigin = try container.decodeIfPresent(Bool.self, forKey: .hasSeenTrainAwayFromOrigin) ?? false
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(lastNotifiedPlatform, forKey: .lastNotifiedPlatform)
            try container.encodeIfPresent(lastNotifiedDelayMinutes, forKey: .lastNotifiedDelayMinutes)
            try container.encode(hasNotifiedTrainArrivedAtOrigin, forKey: .hasNotifiedTrainArrivedAtOrigin)
            try container.encode(hasNotifiedDeparted, forKey: .hasNotifiedDeparted)
            try container.encode(hasNotifiedApproachingDestination, forKey: .hasNotifiedApproachingDestination)
            try container.encode(hasNotifiedArrivedDestination, forKey: .hasNotifiedArrivedDestination)
            try container.encode(hasNotifiedUnverified, forKey: .hasNotifiedUnverified)
            try container.encode(notifiedApproachingStops, forKey: .notifiedApproachingStops)
            try container.encode(notifiedArrivedStops, forKey: .notifiedArrivedStops)
            try container.encode(notifiedSkippedStopCodes, forKey: .notifiedSkippedStopCodes)
            try container.encode(hasSeededServiceAlertBaselines, forKey: .hasSeededServiceAlertBaselines)
            try container.encode(serviceAlertBaselines, forKey: .serviceAlertBaselines)
            try container.encodeIfPresent(lastServiceAlertPushAt, forKey: .lastServiceAlertPushAt)
            try container.encode(lastServiceAlertPushFingerprints, forKey: .lastServiceAlertPushFingerprints)
            try container.encodeIfPresent(departedFallbackFireDate, forKey: .departedFallbackFireDate)
            try container.encode(hasSeenTrainAwayFromOrigin, forKey: .hasSeenTrainAwayFromOrigin)
        }

        func serviceAlertSessionState() -> ServiceAlertPushPolicy.SessionState {
            ServiceAlertPushPolicy.SessionState(
                hasSeededBaselines: hasSeededServiceAlertBaselines,
                baselines: serviceAlertBaselines,
                lastPushAt: lastServiceAlertPushAt,
                lastPushFingerprints: Set(lastServiceAlertPushFingerprints)
            )
        }

        mutating func applyServiceAlertSessionState(_ session: ServiceAlertPushPolicy.SessionState) {
            hasSeededServiceAlertBaselines = session.hasSeededBaselines
            serviceAlertBaselines = session.baselines
            lastServiceAlertPushAt = session.lastPushAt
            lastServiceAlertPushFingerprints = Array(session.lastPushFingerprints)
        }
    }

    private var isEvaluating = false
    private let historyKey = "tracking.notificationHistory.v1"
    private var pendingIslandAlert: (title: String, body: String, type: String)?
    private var states: [String: TripNotificationState] = [:]

    struct StopNotificationHistory: Encodable, Sendable {
        let approachingStops: [String]
        let arrivedStops: [String]
        /// The app already posted the boarding banner; the server must not send its own.
        let boarded: Bool
    }

    func stopNotificationHistory(for tripID: String) -> StopNotificationHistory {
        let state = states[tripID] ?? TripNotificationState()
        return StopNotificationHistory(
            approachingStops: Array(state.notifiedApproachingStops),
            arrivedStops: Array(state.notifiedArrivedStops),
            boarded: state.hasNotifiedTrainArrivedAtOrigin
        )
    }

    private init() {
        if let data = SharedDefaults.userDefaults().data(forKey: historyKey) {
            states = (try? JSONDecoder().decode([String: TripNotificationState].self, from: data)) ?? [:]
        }
    }

    private func persistHistory() {
        if let data = try? JSONEncoder().encode(states) {
            SharedDefaults.userDefaults().set(data, forKey: historyKey)
        }
    }

    /// Clean up state when a tracked session ends.
    func allowNotifications(for tripID: String) {
        cancelledTripIDs.remove(tripID)
    }

    func markServerSendsBanners(for tripID: String) {
        serverBannerTripIDs.insert(tripID)
    }

    func clearState(for tripID: String) async {
        cancelledTripIDs.insert(tripID)
        serverBannerTripIDs.remove(tripID)
        states.removeValue(forKey: tripID)
        arrivalRequests.removeValue(forKey: tripID)
        persistHistory()
        NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [
            "track-\(tripID)-arrival_welcome",
            "track-\(tripID)-arrived_dest",
            "track-\(tripID)-sched-leave_soon",
            "track-\(tripID)-sched-departed",
            "track-\(tripID)-sched-approaching_dest",
            "track-\(tripID)-sched-arrived_dest"
        ])
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        let ids = (pending + delivered.map(\.request)).filter {
            $0.identifier.hasPrefix("track-") && $0.content.userInfo["tripID"] as? String == tripID
        }.map(\.identifier)
        NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Repair reminders left behind by older builds after their saved row was deleted.
    func removeOrphanedNotifications(savedTripIDs: Set<String>) async {
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        let requests = pending + delivered.map(\.request)
        let orphanIDs = Set(requests.compactMap { request -> String? in
            guard request.identifier.hasPrefix("track-"),
                  let tripID = request.content.userInfo["tripID"] as? String,
                  !savedTripIDs.contains(tripID) else { return nil }
            return tripID
        })
        for tripID in orphanIDs { await clearState(for: tripID) }
    }

    /// Evaluates a fresh live snapshot against the previous state and fires notifications if warranted.
    func evaluate(
        snapshot: LiveActivityTripUpdater.Snapshot,
        payload: TripReminderPayload,
        state: TripReminderActivityAttributes.ContentState
    ) async {
        guard !cancelledTripIDs.contains(payload.id), EntitlementManager.shared.hasAccess(to: .tracking), !isEvaluating else { return }
        isEvaluating = true
        defer { isEvaluating = false }

        pendingIslandAlert = nil
        var tripState = states[payload.id] ?? TripNotificationState()
        let now = Date()
        if let firedAt = tripState.departedFallbackFireDate, firedAt <= now {
            tripState.hasNotifiedDeparted = true
        }
        // Identifiers of notifications iOS already delivered (including any
        // pre-armed fallback milestones that fired while the app was closed).
        // Used below to avoid double-posting a live twin on reopen.
        let deliveredIDs = Set(await center.deliveredNotifications().map { $0.request.identifier })
        let fromCode = payload.fromCode.uppercased()
        let toCode = payload.toCode.uppercased()

        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = AppSettings.shared.timeFormat.dateFormat

        let depTimeStr = timeFormatter.string(from: snapshot.departureDate)
        let arrTimeStr = timeFormatter.string(from: snapshot.arrivalDate)

        if snapshot.statusDetail == "Scheduled times" {
            // Preserve milestone history on reopen so a delivered calendar alert
            // is not armed again as a new near-term departure notification.
            if deliveredIDs.contains("track-\(payload.id)-sched-departed") { tripState.hasNotifiedDeparted = true }
            if deliveredIDs.contains("track-\(payload.id)-sched-approaching_dest") { tripState.hasNotifiedApproachingDestination = true }
            if deliveredIDs.contains("track-\(payload.id)-sched-arrived_dest") { tripState.hasNotifiedArrivedDestination = true }
            states[payload.id] = tripState
            persistHistory()
            scheduleFallbackMilestones(payload: payload, snapshot: snapshot, tripState: tripState)
            return
        }

        // 0. Unverified / ghost train — Metrolinx has no record of this trip for the service
        // day (absent from Schedule/Trip and every live feed). Warn once so a rider doesn't
        // head to the station for a train that may not be running, then skip the per-event
        // checks below (platform/delay/progress are meaningless with no data). Copy is hedged
        // on purpose: we can't prove it's cancelled, only that GO isn't reporting it.
        if snapshot.isUnverifiedGhost {
            if !tripState.hasNotifiedUnverified {
                tripState.hasNotifiedUnverified = true
                let originName = GOStation.station(forStopCode: fromCode)?.contextMenuName ?? payload.fromName
                await postNotification(
                    tripID: payload.id,
                    type: "unverified",
                    title: payload.mode == "bus"
                        ? String(localized: "Can't confirm your bus", comment: "Notification title when GO Transit is not reporting the tracked bus")
                        : String(localized: "Can't confirm your train", comment: "Notification title when GO Transit is not reporting the tracked train"),
                    body: String(localized: "GO isn't reporting the \(payload.lineName) \(depTimeStr) from \(originName) to \(payload.toName) right now. It may be cancelled or running off-schedule. Check GO Transit before you head out.", comment: "Notification body warning the rider that a trip cannot be confirmed. Do not translate the line name or station names. Keep 'GO Transit' untranslated."),
                    payload: payload
                )
            }
            states[payload.id] = tripState
            persistHistory()
            return
        }
        // Trip reappeared in the feeds — re-arm the warning for any future disappearance.
        tripState.hasNotifiedUnverified = false

        let isDeparted = snapshot.statusLabel.localizedCaseInsensitiveContains("departed")
            || state.hasPassedBoardingOrigin(fromCode: fromCode, toCode: toCode)

        // 1. Platform Assigned or Changed (Pre-departure or at origin)
        if let platform = snapshot.fromPlatformText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !platform.isEmpty,
           !isDeparted {
            if tripState.lastNotifiedPlatform == nil {
                tripState.lastNotifiedPlatform = platform
                await postNotification(
                    tripID: payload.id,
                    type: "platform_assigned",
                    title: String(localized: "\(Self.platformTitleLabel(platform, isBus: payload.mode == "bus")) Assigned", comment: "Notification title when a platform or gate is assigned, e.g. 'Platform 5 Assigned'"),
                    body: String(localized: "\(payload.lineName) to \(payload.toName)\nDeparts from \(payload.fromName) at \(depTimeStr).", comment: "Notification body for a platform assignment. Do not translate the line name or station names."),
                    payload: payload
                )
            } else if let previous = tripState.lastNotifiedPlatform,
                      !LiveActivityTripUpdater.samePlatforms(previous, platform) {
                tripState.lastNotifiedPlatform = platform
                await postNotification(
                    tripID: payload.id,
                    type: "platform_changed",
                    title: payload.mode == "bus"
                        ? String(localized: "Gate Changed: \(platform)", comment: "Notification title when a bus gate changes, e.g. 'Gate Changed: 12'")
                        : String(localized: "Platform Changed: \(platform)", comment: "Notification title when a train platform changes, e.g. 'Platform Changed: 5'"),
                    body: String(localized: "Changed from \(previous) at \(payload.fromName).\nDeparts at \(depTimeStr) to \(payload.toName).", comment: "Notification body for a platform/gate change. Do not translate station names."),
                    payload: payload
                )
            }
        }

        // 2. Significant Delay Update (>= 3 min difference from scheduled or previous notice)
        let isDelayed = snapshot.statusLabel.localizedCaseInsensitiveContains("delay")
            || (snapshot.statusDetail?.hasPrefix("+") == true)
            || DepartureStatus(fromString: snapshot.statusLabel) == .delayed

        let currentDelayMinutes: Int? = {
            guard isDelayed else { return nil }
            if let detail = snapshot.statusDetail?.trimmingCharacters(in: .whitespacesAndNewlines),
               detail.hasPrefix("+") {
                let digits = detail.dropFirst().filter(\.isNumber)
                if let mins = Int(digits), mins >= 3 {
                    return mins
                }
            }
            let diff = Int(snapshot.arrivalDate.timeIntervalSince(payload.arrivalDate)) / 60
            return diff >= 3 ? diff : nil
        }()

        if let currentDelayMinutes, !tripState.hasNotifiedArrivedDestination {
            if Self.shouldAlertDelay(currentDelayMinutes, lastAlerted: tripState.lastNotifiedDelayMinutes, departed: isDeparted) {
                tripState.lastNotifiedDelayMinutes = currentDelayMinutes
                let lateSuffix = String(localized: "\(currentDelayMinutes) min late", comment: "Suffix showing how many minutes late, e.g. '5 min late'")
                let title = String(localized: "Delayed \(currentDelayMinutes) min", comment: "Notification title for a delay update, e.g. 'Delayed 5 min'")
                let body: String
                if !isDeparted {
                    body = String(localized: "New Departure: \(fromCode) \(depTimeStr) (\(lateSuffix))\nNew Arrival: \(toCode) \(arrTimeStr) (\(lateSuffix))", comment: "Notification body for a delay update before departure. Do not translate the station codes.")
                } else {
                    body = String(localized: "New Arrival: \(toCode) \(arrTimeStr) (\(lateSuffix))", comment: "Notification body for a delay update after departure. Do not translate the station code.")
                }

                await postNotification(
                    tripID: payload.id,
                    type: "delay_update",
                    title: title,
                    body: body,
                    payload: payload
                )
            }
        }

        // 3. Inbound Train Arrived at Origin (Pre-departure)
        let trainAtOrigin = LiveActivityStopProgress.passengerCodesMatch(snapshot.atStationCode, fromCode)
            || snapshot.statusLabel == DepartureStatus.boarding.label
        if !trainAtOrigin, !isDeparted { tripState.hasSeenTrainAwayFromOrigin = true }
        if !tripState.hasNotifiedTrainArrivedAtOrigin,
           !isDeparted {
            let atOrigin = trainAtOrigin
            // The server's "Train Arrived" banner would land a poll later as a second copy.
            if atOrigin, serverBannerTripIDs.contains(payload.id) {
                tripState.hasNotifiedTrainArrivedAtOrigin = true
            } else if atOrigin {
                tripState.hasNotifiedTrainArrivedAtOrigin = true
                let minutesUntilDeparture = max(0, Int(ceil(snapshot.departureDate.timeIntervalSince(now) / 60)))
                let title: String
                let originName = GOStation.station(forStopCode: fromCode)?.contextMenuName ?? payload.fromName
                // "Arrived" only when we watched it pull in; a train already at the platform
                // when tracking starts is simply boarding.
                let baseTitle: String
                if payload.mode == "bus" {
                    baseTitle = tripState.hasSeenTrainAwayFromOrigin
                        ? String(localized: "Bus Arrived at \(originName)", comment: "Notification title when the bus has arrived at the origin station. Do not translate the station name.")
                        : String(localized: "Bus Boarding at \(originName)", comment: "Notification title when the bus is boarding at the origin station. Do not translate the station name.")
                } else {
                    baseTitle = tripState.hasSeenTrainAwayFromOrigin
                        ? String(localized: "Train Arrived at \(originName)", comment: "Notification title when the train has arrived at the origin station. Do not translate the station name.")
                        : String(localized: "Train Boarding at \(originName)", comment: "Notification title when the train is boarding at the origin station. Do not translate the station name.")
                }
                if let detail = snapshot.statusDetail, !detail.isEmpty {
                    title = "\(baseTitle) (\(detail))"
                } else {
                    title = baseTitle
                }

                let body: String
                if snapshot.departureDate.timeIntervalSince(now) > OriginBoardingState.departsNowSeconds {
                    body = String(localized: "Preparing for boarding at \(originName).\nExpected departure in \(minutesUntilDeparture) min.", comment: "Notification body while preparing to board at the origin station. Do not translate the station name.")
                } else {
                    body = String(localized: "Now boarding at \(originName).\nDeparts now.", comment: "Notification body when boarding is underway at the origin station. Do not translate the station name.")
                }

                await postNotification(
                    tripID: payload.id,
                    type: "arrived_origin",
                    title: title,
                    body: body,
                    payload: payload
                )
            }
        }

        // 4. Train Departed Origin
        if !tripState.hasNotifiedDeparted,
           isDeparted {
            tripState.hasNotifiedDeparted = true
            // A pre-armed fallback may have already fired this milestone while the
            // app was closed — drop any still-pending twin and skip the live post
            // if iOS already delivered it, so the rider doesn't get a duplicate.
            let fallbackID = "track-\(payload.id)-sched-departed"
            NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [fallbackID])
            if !deliveredIDs.contains(fallbackID) {
                let title = TripNotificationCopy.departureTitle(for: payload)
                let toStationName = GOStation.station(forStopCode: toCode)?.contextMenuName ?? payload.toName
                let body = String(localized: "En route to \(toStationName).\nEstimated arrival at \(arrTimeStr).", comment: "Notification body after departure showing destination and estimated arrival. Do not translate the station name.")

                await postNotification(
                    tripID: payload.id,
                    type: "departed",
                    title: title,
                    body: body,
                    payload: payload
                )
            }
        }

        // 5. Intermediate Stop-by-Stop Progress (Approaching and Reached each intermediate passenger stop)
        let corridorStops = state.stopCodes.isEmpty ? (payload.stopCodes ?? snapshot.corridorStopCodes) : state.stopCodes
        if (tripState.hasNotifiedDeparted || isDeparted || now >= snapshot.departureDate), !corridorStops.isEmpty {
            // Find intermediate passenger stops strictly between origin and destination
            let intermediateStops: [String] = {
                guard let fromIdx = corridorStops.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, fromCode) }),
                      let toIdx = corridorStops.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, toCode) }) else {
                    return corridorStops.filter {
                        !LiveActivityStopProgress.passengerCodesMatch($0, fromCode) &&
                        !LiveActivityStopProgress.passengerCodesMatch($0, toCode)
                    }
                }
                let lower = min(fromIdx, toIdx)
                let upper = max(fromIdx, toIdx)
                guard upper > lower + 1 else { return [] }
                return Array(corridorStops[(lower + 1)..<upper])
            }()

            // Helper to validate and resolve a passenger station (filtering out track interlockings like PAWE, BATHE, STWE)
            func resolvePassengerStation(code: String?) -> (canonicalCode: String, name: String)? {
                guard let raw = code?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                    return nil
                }
                guard let matchedStop = intermediateStops.first(where: { LiveActivityStopProgress.passengerCodesMatch($0, raw) }) else {
                    return nil
                }
                if let station = GOStation.station(forStopCode: matchedStop) {
                    let name = station.contextMenuName
                    if !GOStation.looksLikeInternalGlanceCode(name), !name.isEmpty {
                        return (matchedStop, name)
                    }
                }
                if let up = UPStation.bundledDefaults.first(where: { $0.stopID == matchedStop }) {
                    return (matchedStop, up.shortName)
                }
                return nil
            }

            let stopNotifications = state.intermediateStopNotificationCodes(fromCode: fromCode, toCode: toCode, now: now)
            // Resolve missing / stale Glance fields using the passenger spine.
            if let nextCode = stopNotifications.approaching,
               let (canonicalStop, stopName) = resolvePassengerStation(code: nextCode) {
                if !tripState.notifiedApproachingStops.contains(canonicalStop) {
                    tripState.notifiedApproachingStops.insert(canonicalStop)
                    await postNotification(
                        tripID: payload.id,
                        type: "approaching_stop",
                        title: String(localized: "Approaching \(stopName)", comment: "Notification title when approaching an intermediate stop. Do not translate the stop name."),
                        body: String(localized: "Next stop on the \(payload.lineName).", comment: "Notification body naming the GO line of the next stop. Do not translate the line name."),
                        payload: payload
                    )
                }
            }
        }

        // 6. Approaching Destination
        let stopCount = state.stopCodes.count
        if !tripState.hasNotifiedApproachingDestination,
           !tripState.hasNotifiedArrivedDestination,
           (tripState.hasNotifiedDeparted || isDeparted || now >= snapshot.departureDate),
           stopCount >= 2 {
            let isOneStopAway = state.lastPassedIndex == stopCount - 2
            let isNextDest = snapshot.nextStopCode != nil && LiveActivityStopProgress.passengerCodesMatch(snapshot.nextStopCode, toCode)
            let secondsUntilArrival = snapshot.arrivalDate.timeIntervalSince(now)
            // Fire "Approaching" when 1 stop away or en route to destination, but only if within 12 minutes and more than 3 minutes out (otherwise the 3m Welcome notification handles it)
            let isWithinApproachingWindow = secondsUntilArrival <= 12 * 60 && secondsUntilArrival > 3 * 60

            if snapshot.arrivalDate > now && isWithinApproachingWindow && (isOneStopAway || isNextDest || secondsUntilArrival <= 6 * 60) {
                tripState.hasNotifiedApproachingDestination = true
                // Drop any still-pending fallback twin; skip the live post if the
                // pre-armed one already fired while the app was closed.
                let fallbackID = "track-\(payload.id)-sched-approaching_dest"
                NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [fallbackID])
                if !deliveredIDs.contains(fallbackID) {
                    let destName = GOStation.station(forStopCode: toCode)?.contextMenuName ?? payload.toName
                    let minutesUntilArrival = max(1, Int(ceil(snapshot.arrivalDate.timeIntervalSince(now) / 60)))
                    let title = String(localized: "Approaching \(destName)", comment: "Notification title when approaching the destination station. Do not translate the station name.")
                    let bodyText: String
                    if let destPlatform = snapshot.toPlatformText ?? snapshot.stopPlatforms[toCode], !destPlatform.isEmpty {
                        bodyText = String(localized: "Next stop is your destination (\(destPlatform)).\nArriving in ~\(minutesUntilArrival) min.", comment: "Notification body when the destination is the next stop, with platform. Do not translate the platform value.")
                    } else {
                        bodyText = String(localized: "Next stop is your destination.\nArriving in ~\(minutesUntilArrival) min.", comment: "Notification body when the destination is the next stop")
                    }

                    await postNotification(
                        tripID: payload.id,
                        type: "approaching_dest",
                        title: title,
                        body: bodyText,
                        payload: payload
                    )
                }
            }
        }

        // 7. Welcome to Destination (Welcome + PRESTO / Card Tap-Off Reminder)
        // Dispatches when train is within 1.5 km of destination (or arrived).
        // Also pre-schedules in UNUserNotificationCenter so it reliably fires on time when the device is locked in pocket.
        if !tripState.hasNotifiedArrivedDestination {
            let hasDepartedOrPassedTime = tripState.hasNotifiedDeparted || isDeparted || now >= snapshot.departureDate
            let destStation = GOStation.station(forStopCode: toCode)
            let destName = destStation?.contextMenuName ?? payload.toName

            // Staleness guard: if arrival time was > 90 seconds ago, suppress late notification!
            if now > snapshot.arrivalDate.addingTimeInterval(90) {
                // Trip already arrived in the past; mark notified and clean up any pending requests
                tripState.hasNotifiedArrivedDestination = true
                cancelArrivalWelcome(for: payload.id)
                let lateSecs = Int(now.timeIntervalSince(snapshot.arrivalDate))
                DiagnosticsStore.shared.append(
                    category: .app,
                    level: .info,
                    message: "Suppressed stale arrival alert (>90s past arrival: \(lateSecs)s late)",
                    trip: payload.tripNumber
                )
            } else {
                let (shouldTrigger, isAlreadyArrived) = Self.shouldTriggerArrivalWelcome(
                    hasNotifiedArrivedDestination: tripState.hasNotifiedArrivedDestination,
                    hasDepartedOrPassedTime: hasDepartedOrPassedTime,
                    trainLatitude: snapshot.trainLatitude,
                    trainLongitude: snapshot.trainLongitude,
                    toCode: toCode,
                    atStationCode: snapshot.atStationCode,
                    statusLabel: snapshot.statusLabel,
                    lastPassedIndex: state.lastPassedIndex,
                    stopCodesCount: state.stopCodes.count,
                    arrivalDate: snapshot.arrivalDate,
                    now: now
                )

                // Weather badge (e.g. "☀️ 19°" or "🌙 15°")
                var weatherBadge: String? = nil
                if let lat = destStation?.latitude, let lon = destStation?.longitude {
                    let weather = await StationWeatherService.shared.fetchWeather(latitude: lat, longitude: lon, stationCode: toCode)
                    weatherBadge = weather?.badgeText
                }

                if shouldTrigger {
                    tripState.hasNotifiedArrivedDestination = true
                    tripState.hasNotifiedApproachingDestination = true
                    cancelArrivalWelcome(for: payload.id)

                    let title: String
                    if let weatherBadge {
                        title = String(localized: "Welcome to \(destName)! \(weatherBadge)", comment: "Arrival notification title with a weather badge. Do not translate the station name or the weather badge.")
                    } else {
                        title = String(localized: "Welcome to \(destName)!", comment: "Arrival notification title. Do not translate the station name.")
                    }

                    // Delay / Early / On-time calculation
                    let diffSeconds = Int(snapshot.arrivalDate.timeIntervalSince(payload.arrivalDate))
                    let diffMins = max(1, Int(round(Double(abs(diffSeconds)) / 60.0)))
                    let timingNote: String
                    if diffSeconds >= 120 {
                        timingNote = String(localized: "(\(diffMins) min late)", comment: "Arrival timing note showing minutes late, e.g. '(5 min late)'")
                    } else if diffSeconds <= -120 {
                        timingNote = String(localized: "(\(diffMins) min early)", comment: "Arrival timing note showing minutes early, e.g. '(5 min early)'")
                    } else {
                        timingNote = String(localized: "(On time)", comment: "Arrival timing note when the trip is on time")
                    }

                    let rawPlatform = (snapshot.toPlatformText ?? snapshot.stopPlatforms[toCode])?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let placePhrase: String?
                    if let rawPlatform, !rawPlatform.isEmpty {
                        if rawPlatform.localizedCaseInsensitiveContains("platform") {
                            placePhrase = rawPlatform
                        } else if payload.mode == "bus" {
                            placePhrase = String(localized: "Gate \(rawPlatform)", comment: "Bus gate label, e.g. 'Gate 12'")
                        } else {
                            placePhrase = String(localized: "Platform \(rawPlatform)", comment: "Train platform label, e.g. 'Platform 5'")
                        }
                    } else {
                        placePhrase = nil
                    }

                    let body: String
                    if let placePhrase {
                        body = isAlreadyArrived
                            ? String(localized: "Arrived on \(placePhrase) at \(arrTimeStr) \(timingNote). Remember to tap off your PRESTO or card!", comment: "Arrival notification body after arriving at a platform/gate. Keep 'PRESTO' untranslated.")
                            : String(localized: "Arriving on \(placePhrase) at \(arrTimeStr) \(timingNote). Remember to tap off your PRESTO or card!", comment: "Arrival notification body while arriving at a platform/gate. Keep 'PRESTO' untranslated.")
                    } else {
                        body = isAlreadyArrived
                            ? String(localized: "Arrived at \(arrTimeStr) \(timingNote). Remember to tap off your PRESTO or card!", comment: "Arrival notification body after arriving, no platform. Keep 'PRESTO' untranslated.")
                            : String(localized: "Arriving at \(arrTimeStr) \(timingNote). Remember to tap off your PRESTO or card!", comment: "Arrival notification body while arriving, no platform. Keep 'PRESTO' untranslated.")
                    }

                    await postNotification(
                        tripID: payload.id,
                        type: "arrived_dest",
                        title: title,
                        body: body,
                        payload: payload
                    )
                } else {
                    // Pre-schedule arrival welcome notification in system notification center
                    // so it fires right on time even if the phone is locked in the rider's pocket for the entire ride.
                    // Pre-schedule whenever tracking is active, targeting ~45 seconds before arrival.
                    let leadTime: TimeInterval = 45
                    let fireDate = snapshot.arrivalDate.addingTimeInterval(-leadTime)
                    if fireDate.timeIntervalSince(now) > 5 {
                        scheduleArrivalWelcomeNotification(
                            payload: payload,
                            snapshot: snapshot,
                            toCode: toCode,
                            fireDate: fireDate,
                            arrTimeStr: arrTimeStr,
                            weatherBadge: weatherBadge
                        )
                    }
                }
            }
        }

        // 8. Service alerts — seed standing notices on track start; push only on change (digest by default).
        await processServiceAlertNotifications(
            payload: payload,
            tripState: &tripState
        )

        await processStopSkipNotifications(
            payload: payload,
            stopCodes: state.stopCodes,
            tripState: &tripState
        )

        // Pre-arm time-anchored milestones so they still reach a rider whose app is
        // fully closed, even if the Live Activity push server isn't currently
        // polling. iOS fires calendar-triggered notifications without the app running.
        scheduleFallbackMilestones(payload: payload, snapshot: snapshot, tripState: tripState)

        states[payload.id] = tripState
        persistHistory()
        if let alert = pendingIslandAlert {
            pendingIslandAlert = nil
            for activity in Activity<TripReminderActivityAttributes>.activities
            where activity.attributes.sessionID == "track-\(payload.id)" {
                // A configured push session owns attention alerts, including in the
                // background. Keep this path for devices without push registration.
                if LiveActivityPushConfig.isConfigured && activity.pushToken != nil { continue }
                // Alert updates must preserve the same live-data freshness deadline.
                await activity.update(
                    ActivityContent(
                        state: state,
                        staleDate: LiveActivityClockPolicy.staleDate(
                departure: state.departureDate, arrival: state.arrivalDate, observedAt: snapshot.lastLiveUpdateAt),
                        relevanceScore: LiveActivityContentStateBuilder.relevanceScore(
                            departureDate: state.departureDate,
                            arrivalDate: state.arrivalDate
                        )
                    ),
                    alertConfiguration: AlertConfiguration(
                        title: "\(alert.title)", body: "\(alert.body)",
                        sound: Self.usesChime(alert.type) ? .named("announcement-chime.caf") : .default
                    )
                )
            }
        }
    }

    /// Fired once, right when a trip is added to My Trips (any trip — free or
    /// Pro, bus or train, tracked or not): if there are already-active service
    /// alerts on this corridor, tell the rider right away instead of staying
    /// silent until something *changes* about one of them. Seeds the same
    /// baseline bookkeeping `processServiceAlertNotifications` uses so the
    /// Live-Activity poll path (Pro-only) doesn't re-notify about these same
    /// alerts the moment tracking starts.
    /// Heads-up when Metrolinx marks stops as not served on a saved trip.
    func notifyNewSavedTripStopSkips(for payload: TripReminderPayload) async {
        guard TripNotificationPreferences.current.serviceAlerts else { return }
        let authStatus = await center.notificationSettings().authorizationStatus
        guard authStatus == .authorized || authStatus == .provisional || authStatus == .ephemeral else {
            return
        }

        await ScheduleExceptionsStore.ensureLoaded(forceRefresh: false)
        var tripState = states[payload.id] ?? TripNotificationState()
        let spine = payload.stopCodes ?? [payload.fromCode, payload.toCode]
        await processStopSkipNotifications(
            payload: payload,
            stopCodes: spine,
            tripState: &tripState
        )
        states[payload.id] = tripState
        persistHistory()
    }

    func notifyNewSavedTripServiceAlerts(for payload: TripReminderPayload) async {
        guard TripNotificationPreferences.current.serviceAlerts else { return }
        let authStatus = await center.notificationSettings().authorizationStatus
        guard authStatus == .authorized || authStatus == .provisional || authStatus == .ephemeral else {
            return
        }

        var tripState = states[payload.id] ?? TripNotificationState()
        guard !tripState.hasSeededServiceAlertBaselines else { return }

        await AlertsFeed.ensureLoaded(forceRefresh: false)
        let matching = ServiceAlertPushPolicy.matchingAlerts(
            from: AlertsFeed.shared.allAlerts,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            tripNumber: payload.tripNumber
        )

        var session = tripState.serviceAlertSessionState()
        ServiceAlertPushPolicy.seedBaselinesIfNeeded(matching: matching, session: &session)

        if !matching.isEmpty,
           let plan = ServiceAlertPushPolicy.buildPushPlan(
               eligible: matching,
               deliveryMode: .summary,
               tripNumber: payload.tripNumber
           ) {
            let alertIDs = plan.alerts.map(\.id).joined(separator: ",")
            await postNotification(
                tripID: payload.id,
                type: "service_alert",
                title: plan.title,
                body: plan.body,
                payload: payload,
                alertID: plan.primaryAlertID,
                serviceAlertDigest: plan.isDigest,
                serviceAlertIDs: alertIDs,
                focusTripServiceAlerts: plan.isDigest,
                timeSensitive: plan.requiresTimeSensitive
            )
            ServiceAlertPushAckStore.recordNotifications(for: plan.alerts)
            ServiceAlertPushPolicy.applyBaselinesAfterPush(plan: plan, session: &session)
        }

        tripState.applyServiceAlertSessionState(session)
        states[payload.id] = tripState
        persistHistory()
    }

    /// Re-check for *new* service alerts on a saved-but-not-actively-tracked trip.
    /// `notifyNewSavedTripServiceAlerts` above only ever fires once (the immediate
    /// heads-up at save time, then seeds a baseline and goes quiet forever) — free
    /// riders who save a trip without Pro live tracking never got notified about an
    /// alert that popped up *after* they saved. This reuses the same ongoing
    /// eligibility/rate-limit logic the Pro live-tracking path already relies on
    /// (`processServiceAlertNotifications`), just driven by a periodic re-check
    /// instead of a tracking poll. Safe to call repeatedly / from the background task.
    func notifyOngoingSavedTripServiceAlerts(for payload: TripReminderPayload) async {
        guard TripNotificationPreferences.current.serviceAlerts else { return }
        let authStatus = await center.notificationSettings().authorizationStatus
        guard authStatus == .authorized || authStatus == .provisional || authStatus == .ephemeral else {
            return
        }

        await AlertsFeed.ensureLoaded(forceRefresh: false)
        var tripState = states[payload.id] ?? TripNotificationState()
        await processServiceAlertNotifications(payload: payload, tripState: &tripState)
        states[payload.id] = tripState
        persistHistory()
    }

    private func processStopSkipNotifications(
        payload: TripReminderPayload,
        stopCodes: [String],
        tripState: inout TripNotificationState
    ) async {
        guard payload.mode != "bus" else { return }
        guard let tripNumber = payload.tripNumber, !tripNumber.isEmpty else { return }
        guard let exception = ScheduleExceptionsStore.exception(forTripNumber: tripNumber) else { return }

        let affected = ScheduleExceptionMatcher.nonServingStopsOnCorridor(
            stopCodes: stopCodes,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            exception: exception
        )
        guard !affected.isEmpty else { return }

        let newlyAffected = affected.filter { !tripState.notifiedSkippedStopCodes.contains($0.uppercased()) }
        guard !newlyAffected.isEmpty else { return }

        let boardingSkipped = newlyAffected.contains { LiveActivityStopProgress.passengerCodesMatch(payload.fromCode, $0) }
        let destinationSkipped = newlyAffected.contains { LiveActivityStopProgress.passengerCodesMatch(payload.toCode, $0) }

        let title: String
        let body: String
        if boardingSkipped {
            let stopName = ScheduleExceptionMatcher.displayName(forStopCode: payload.fromCode)
            title = String(localized: "Your stop won’t be served", comment: "Notification title when the rider's boarding stop is being skipped")
            body = String(localized: "Train \(tripNumber) isn’t stopping at \(stopName). Check GO before you leave for the station.", comment: "Notification body when the boarding stop is skipped. Do not translate the train number or stop name. Keep 'GO' untranslated.")
        } else if destinationSkipped {
            let stopName = ScheduleExceptionMatcher.displayName(forStopCode: payload.toCode)
            title = String(localized: "Destination stop skipped", comment: "Notification title when the rider's destination stop is being skipped")
            body = String(localized: "Train \(tripNumber) won’t stop at \(stopName). You may need a different trip to get there.", comment: "Notification body when the destination stop is skipped. Do not translate the train number or stop name.")
        } else {
            let names = newlyAffected.map { ScheduleExceptionMatcher.displayName(forStopCode: $0) }.prefix(2).joined(separator: ", ")
            title = String(localized: "Stops skipped on your train", comment: "Notification title when one or more intermediate stops are skipped")
            body = String(localized: "Train \(tripNumber) is running but won’t stop at \(names). Open the trip for the full list.", comment: "Notification body when intermediate stops are skipped. Do not translate the train number or stop names.")
        }

        let timeSensitive = boardingSkipped || destinationSkipped
        await postNotification(
            tripID: payload.id,
            type: "stop_skip",
            title: title,
            body: body,
            payload: payload,
            timeSensitive: timeSensitive
        )

        for code in affected {
            tripState.notifiedSkippedStopCodes.insert(code.uppercased())
        }
    }

    private func processServiceAlertNotifications(
        payload: TripReminderPayload,
        tripState: inout TripNotificationState
    ) async {
        let matching = ServiceAlertPushPolicy.matchingAlerts(
            from: AlertsFeed.shared.allAlerts,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            tripNumber: payload.tripNumber
        )

        var session = tripState.serviceAlertSessionState()
        ServiceAlertPushPolicy.seedBaselinesIfNeeded(matching: matching, session: &session)

        let feedChanged = ServiceAlertFeedRevision.keysFromLastRefresh()
        let eligible = ServiceAlertPushPolicy.eligibleAlerts(
            matching: matching,
            session: session,
            feedChangedKeys: feedChanged
        )
        guard !eligible.isEmpty else {
            tripState.applyServiceAlertSessionState(session)
            return
        }

        if ServiceAlertPushPolicy.shouldApplyRateLimit(eligible: eligible, session: session) {
            tripState.applyServiceAlertSessionState(session)
            return
        }

        let deliveryMode = TripNotificationPreferences.current.serviceAlertDelivery
        guard let plan = ServiceAlertPushPolicy.buildPushPlan(
            eligible: eligible,
            deliveryMode: deliveryMode,
            tripNumber: payload.tripNumber
        ) else {
            tripState.applyServiceAlertSessionState(session)
            return
        }

        let alertIDs = plan.alerts.map(\.id).joined(separator: ",")
        await postNotification(
            tripID: payload.id,
            type: "service_alert",
            title: plan.title,
            body: plan.body,
            payload: payload,
            alertID: plan.primaryAlertID,
            serviceAlertDigest: plan.isDigest,
            serviceAlertIDs: alertIDs,
            focusTripServiceAlerts: plan.isDigest,
            timeSensitive: plan.requiresTimeSensitive
        )

        ServiceAlertPushAckStore.recordNotifications(for: plan.alerts)
        ServiceAlertPushPolicy.applyBaselinesAfterPush(plan: plan, session: &session)
        tripState.applyServiceAlertSessionState(session)
    }

    @discardableResult
    private func postNotification(
        tripID: String,
        type: String,
        title: String,
        body: String,
        payload: TripReminderPayload,
        alertID: String? = nil,
        serviceAlertDigest: Bool = false,
        serviceAlertIDs: String? = nil,
        focusTripServiceAlerts: Bool = false,
        timeSensitive: Bool = true,
        ignorePreferences: Bool = false
    ) async -> Bool {
        guard !cancelledTripIDs.contains(tripID),
              ignorePreferences || TripNotificationPreferences.current.allows(type) else { return false }

        // Send attention alert to Dynamic Island / Live Activity if active
        // The Island expands only as the train nears a stop; everything else stays a banner.
        let islandEvents = ["approaching_dest", "approaching_stop", "reached_stop"]
        if islandEvents.contains(type) {
            if pendingIslandAlert == nil { pendingIslandAlert = (title, body, type) }
        }

        let content = UNMutableNotificationContent()
        content.badge = 1
        content.title = title
        content.body = body
        content.sound = Self.sound(for: type)
        content.categoryIdentifier = ReminderNotificationCategory.trackedTrip
        if type == "service_alert", !timeSensitive {
            content.interruptionLevel = .active
            content.relevanceScore = 0.6
        } else {
            content.interruptionLevel = .timeSensitive
            content.relevanceScore = 1.0
        }
        var info: [String: Any] = [
            "tripID": tripID,
            "type": type,
            "fromCode": payload.fromCode,
            "toCode": payload.toCode,
            "tripNumber": payload.tripNumber ?? "",
            "lineCode": payload.lineCode ?? "",
            "lineName": payload.lineName,
            "departDate": payload.departureDate.timeIntervalSince1970,
            "arrivalDate": payload.arrivalDate.timeIntervalSince1970,
            "platformText": payload.platformText ?? ""
        ]
        if let alertID {
            info["alertID"] = alertID
        }
        if serviceAlertDigest {
            info["serviceAlertDigest"] = true
        }
        if let serviceAlertIDs, !serviceAlertIDs.isEmpty {
            info["serviceAlertIDs"] = serviceAlertIDs
        }
        if focusTripServiceAlerts {
            info["focusTripServiceAlerts"] = true
        }
        content.userInfo = info

        if type == "arrived_dest" {
            arrivalRequests.removeValue(forKey: tripID)
            NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [
                "track-\(tripID)-arrival_welcome",
                "track-\(tripID)-sched-departed",
                "track-\(tripID)-sched-approaching_dest"
            ])
        }

        let identifier: String
        if type == "arrived_dest" {
            // Deterministic identifier replaces any pending arrival welcome alert seamlessly
            identifier = "track-\(tripID)-arrival_welcome"
        } else {
            identifier = "track-\(tripID)-\(type)-\(UUID().uuidString.prefix(6))"
        }

        // Pass trigger: nil to deliver immediately to the display system.
        // UNTimeIntervalNotificationTrigger(0.1) causes iOS background timer coalescing to delay alerts by 5-15m.
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)

        do {
            try await NotificationBadgeCoordinator.shared.add(request)
            guard !cancelledTripIDs.contains(tripID) else {
                NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [identifier])
                center.removeDeliveredNotifications(withIdentifiers: [identifier])
                return false
            }
            DiagnosticsStore.shared.append(
                category: .app,
                level: .info,
                message: "Immediate notification posted [\(type)]: \(title)",
                trip: payload.tripNumber
            )
            return true
        } catch {
            DiagnosticsStore.shared.append(
                category: .app,
                level: .error,
                message: "Notification post failed [\(type)]: \(error.localizedDescription)",
                trip: payload.tripNumber
            )
            #if DEBUG
            print("[TrackedTripNotificationManager] Failed to post notification: \(error.localizedDescription)")
            #endif
            return false
        }
    }

    /// Distance from destination station to trigger the Welcome & Tap-off notification (1.5 km).
    nonisolated static let welcomeNotificationDistanceThresholdMeters: CLLocationDistance = 1500

    /// Evaluates whether the "Welcome to Destination" tap-off notification should trigger.
    /// Prefers live train GPS distance (triggers within 1.5 km or upon arrival).
    /// Falls back to scheduled arrival time only if live train GPS coordinates are unavailable.
    nonisolated static func shouldTriggerArrivalWelcome(
        hasNotifiedArrivedDestination: Bool,
        hasDepartedOrPassedTime: Bool,
        trainLatitude: Double?,
        trainLongitude: Double?,
        toCode: String,
        atStationCode: String?,
        statusLabel: String,
        lastPassedIndex: Int,
        stopCodesCount: Int,
        arrivalDate: Date,
        now: Date,
        distanceThresholdMeters: CLLocationDistance = welcomeNotificationDistanceThresholdMeters
    ) -> (shouldTrigger: Bool, isAlreadyArrived: Bool) {
        guard !hasNotifiedArrivedDestination, hasDepartedOrPassedTime else {
            return (false, false)
        }

        // Staleness guard: if more than 90 seconds have elapsed since arrival,
        // suppress firing an outdated arrival alert.
        if now > arrivalDate.addingTimeInterval(90) {
            return (false, true)
        }

        let isAtDestStation = atStationCode != nil && LiveActivityStopProgress.passengerCodesMatch(atStationCode, toCode)
        let isArrivedStatus = statusLabel.localizedCaseInsensitiveContains("arrived")
        let isAtLastStop = lastPassedIndex >= 0 && stopCodesCount > 0 && lastPassedIndex == stopCodesCount - 1

        let trainDistanceMeters: CLLocationDistance? = {
            guard let tLat = trainLatitude, let tLon = trainLongitude,
                  let dest = GOStation.station(forStopCode: toCode) else { return nil }
            let trainLoc = CLLocation(latitude: tLat, longitude: tLon)
            let destLoc = CLLocation(latitude: dest.latitude, longitude: dest.longitude)
            return trainLoc.distance(from: destLoc)
        }()

        let hasTrainCoordinates = trainDistanceMeters != nil
        let isWithinDistanceThreshold = trainDistanceMeters.map { $0 <= distanceThresholdMeters } ?? false
        let isCloseToPlatformStop = trainDistanceMeters.map { $0 <= 300 } ?? false

        let secondsUntilArrival = arrivalDate.timeIntervalSince(now)

        // Fall back to time-based arrival ONLY if train GPS coordinates are unavailable from the API
        let isTimeBasedFallback: Bool = {
            guard !hasTrainCoordinates else { return false }
            return (secondsUntilArrival <= 180 && secondsUntilArrival > -600) || now >= arrivalDate
        }()

        let shouldTrigger = isWithinDistanceThreshold || isAtDestStation || isArrivedStatus || isAtLastStop || isTimeBasedFallback

        let isAlreadyArrived = isArrivedStatus || isAtDestStation || (isAtLastStop && isCloseToPlatformStop) || now >= arrivalDate

        return (shouldTrigger, isAlreadyArrived)
    }

    /// Re-arms calendar milestone notifications from the latest Metrolinx snapshot.
    /// Call when saving a trip or backgrounding so "Train Departed" still fires
    /// without reopening the app (delay alerts still need a live poll).
    func refreshScheduledMilestones(for payload: TripReminderPayload) async {
        guard EntitlementManager.shared.hasAccess(to: .tracking) else { return }
        let snapshot = await LiveActivityTripUpdater.refresh(payload: payload)
        let tripState = states[payload.id] ?? TripNotificationState()
        scheduleFallbackMilestones(payload: payload, snapshot: snapshot, tripState: tripState)
    }

    /// Pre-arms time-anchored milestone notifications (Departed, Approaching
    /// destination) with calendar triggers so iOS delivers them while the app is
    /// fully closed — even when the Live Activity push server is unreachable or not
    /// polling. The live `evaluate()` path removes / dedupes a pre-armed twin before
    /// posting its real-time version (and checks `deliveredNotifications()` on
    /// reopen), so riders never get doubles. Re-called on every refresh: each add
    /// with the same identifier replaces the prior pending request, keeping the
    /// fire times aligned with the latest live-adjusted schedule.
    private func scheduleFallbackMilestones(
        payload: TripReminderPayload,
        snapshot: LiveActivityTripUpdater.Snapshot,
        tripState: TripNotificationState
    ) {
        let now = Date()
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = AppSettings.shared.timeFormat.dateFormat

        let toCode = payload.toCode.uppercased()

        // Leave soon — 15 minutes before the board-by time, not GO's shrinking delay
        // prediction (trip 3860). Skipped when the rider set their own reminder for this trip.
        let leaveSoonID = "track-\(payload.id)-sched-leave_soon"
        let boardBy = DepartureBoardBy.date(
            scheduled: snapshot.scheduledDepartureDate ?? payload.departureDate,
            predicted: snapshot.departureDate
        )
        let leaveSoonFireDate = boardBy.addingTimeInterval(-15 * 60)
        let hasOwnReminder = ReminderManager.shared.pendingReminders.contains { $0.payload.id == payload.id }
        if TripNotificationPreferences.current.allows("leave_soon"),
           !hasOwnReminder,
           leaveSoonFireDate.timeIntervalSince(now) > 30 {
            let platform = snapshot.fromPlatformText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = platform.isEmpty || platform == "--"
                ? String(localized: "Leaves in 15 minutes", comment: "Scheduled reminder title 15 minutes before departure")
                : String(localized: "Leaves in 15 minutes from Platform \(platform)", comment: "Scheduled reminder title 15 minutes before departure, with platform. Do not translate the platform value.")
            scheduleMilestone(
                identifier: leaveSoonID,
                type: "leave_soon",
                title: title,
                body: String(localized: "\(payload.fromName) → \(payload.toName) at \(timeFormatter.string(from: boardBy)).", comment: "Scheduled reminder body with origin, destination, and departure time. Do not translate the station names."),
                fireDate: leaveSoonFireDate,
                payload: payload
            )
        } else {
            NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [leaveSoonID])
        }

        // Departed — fires at the (live-adjusted) departure time, at most once. A late train
        // re-predicted a few minutes out on every poll used to re-arm it after each fire, so
        // riders got "Train Departed" over and over while it sat at the platform (Nov 13, 5325).
        let departedID = "track-\(payload.id)-sched-departed"
        var departedState = states[payload.id] ?? tripState
        if let firedAt = departedState.departedFallbackFireDate, firedAt <= now {
            departedState.hasNotifiedDeparted = true
        }
        if !departedState.hasNotifiedDeparted,
           TripNotificationPreferences.current.allows("departed") {
            let secondsUntil = snapshot.departureDate.timeIntervalSince(now)
            let toStationName = GOStation.station(forStopCode: toCode)?.contextMenuName ?? payload.toName
            let arrTimeStr = timeFormatter.string(from: snapshot.arrivalDate)
            // Never drop the pending request in the last 30s before departure — that
            // was cancelling the only closed-app path and riders only saw "Train
            // Departed" after reopening. Arm a near-term trigger instead.
            let fireDate: Date? = secondsUntil > 1
                ? snapshot.departureDate
                : (secondsUntil > -20 * 60 && now < snapshot.arrivalDate
                    ? max(snapshot.departureDate, now.addingTimeInterval(2)) : nil)
            if let fireDate {
                scheduleMilestone(
                    identifier: departedID,
                    type: "departed",
                    title: TripNotificationCopy.departureTitle(for: payload, scheduled: true),
                    body: payload.mode == "bus"
                        ? String(localized: "Scheduled departure from \(payload.fromName). Planned arrival at \(toStationName) at \(arrTimeStr).", comment: "Scheduled departure notification body for a bus. Do not translate station names.")
                        : String(localized: "En route to \(toStationName).\nEstimated arrival at \(arrTimeStr).", comment: "Scheduled departure notification body for a train. Do not translate the station name."),
                    fireDate: fireDate,
                    payload: payload
                )
                departedState.departedFallbackFireDate = fireDate
            } else {
                NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [departedID])
            }
        } else {
            NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [departedID])
        }
        if !cancelledTripIDs.contains(payload.id) {
            states[payload.id] = departedState
            persistHistory()
        }

        // Bus and multi-leg journeys: "get off next" before each alighting stop and a
        // transfer prompt between legs. Their final "get off" replaces the generic
        // approaching-destination alert below.
        let hasLegAlerts = snapshot.statusDetail == "Scheduled times"
            && scheduleJourneyLegAlerts(payload: payload, tripState: tripState, now: now, timeFormatter: timeFormatter)

        // Approaching destination — fires ~5 minutes before arrival.
        let approachingID = "track-\(payload.id)-sched-approaching_dest"
        let approachingFireDate = snapshot.arrivalDate.addingTimeInterval(-5 * 60)
        if !hasLegAlerts,
           !tripState.hasNotifiedApproachingDestination,
           !tripState.hasNotifiedArrivedDestination,
           TripNotificationPreferences.current.allows("approaching_dest"),
           approachingFireDate.timeIntervalSince(now) > 30 {
            let destName = GOStation.station(forStopCode: toCode)?.contextMenuName ?? payload.toName
            scheduleMilestone(
                identifier: approachingID,
                type: "approaching_dest",
                title: String(localized: "Approaching \(destName)", comment: "Notification title when approaching the destination station. Do not translate the station name."),
                body: payload.mode == "bus"
                    ? String(localized: "Your trip is scheduled to arrive in about 5 minutes.", comment: "Scheduled approaching-destination body for a bus trip")
                    : String(localized: "Your stop is coming up next.", comment: "Scheduled approaching-destination body for a train trip"),
                fireDate: approachingFireDate,
                payload: payload
            )
        } else {
            NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [approachingID])
        }
        let scheduledArrivalID = "track-\(payload.id)-sched-arrived_dest"
        if snapshot.statusDetail == "Scheduled times", snapshot.arrivalDate > now, !tripState.hasNotifiedArrivedDestination,
           TripNotificationPreferences.current.allows("arrived_dest") {
            scheduleMilestone(identifier: scheduledArrivalID, type: "arrived_dest",
                title: String(localized: "Scheduled Arrival: \(payload.toName)", comment: "Scheduled arrival notification title. Do not translate the station name."),
                body: String(localized: "Your trip is scheduled to arrive now. Remember to tap off your PRESTO or card!", comment: "Scheduled arrival notification body. Keep 'PRESTO' untranslated."),
                fireDate: snapshot.arrivalDate, payload: payload)
        } else {
            NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [scheduledArrivalID])
        }

    }

    /// Pre-arms `JourneyLegAlertPlanner` alerts from the saved legs. Returns whether
    /// the trip has leg alerts (even if all of them already fired).
    private func scheduleJourneyLegAlerts(
        payload: TripReminderPayload,
        tripState: TripNotificationState,
        now: Date,
        timeFormatter: DateFormatter
    ) -> Bool {
        let legs = BusJourneyLegStore.shared.legs(forID: payload.id) ?? []
        guard !legs.isEmpty else { return false }
        let alerts = JourneyLegAlertPlanner.alerts(
            legs: legs,
            destinationName: GOStation.station(forStopCode: payload.toCode)?.contextMenuName ?? payload.toName,
            formatTime: { timeFormatter.string(from: $0) }
        )
        guard !alerts.isEmpty else { return false }
        for alert in alerts {
            let identifier = "track-\(payload.id)-sched-\(alert.key)"
            if !tripState.hasNotifiedArrivedDestination,
               TripNotificationPreferences.current.allows(alert.type),
               alert.fireDate.timeIntervalSince(now) > 5 {
                scheduleMilestone(identifier: identifier, type: alert.type, title: alert.title,
                                  body: alert.body, fireDate: alert.fireDate, payload: payload)
            } else {
                NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [identifier])
            }
        }
        return true
    }

    /// Adds a single calendar-triggered milestone notification. Re-adding with the
    /// same identifier replaces any prior pending request.
    private func scheduleMilestone(
        identifier: String,
        type: String,
        title: String,
        body: String,
        fireDate: Date,
        payload: TripReminderPayload
    ) {
        guard !cancelledTripIDs.contains(payload.id) else { return }
        let content = UNMutableNotificationContent()
        content.badge = 1
        content.title = title
        content.body = body
        content.sound = Self.sound(for: type)
        content.categoryIdentifier = ReminderNotificationCategory.trackedTrip
        content.interruptionLevel = .timeSensitive
        content.relevanceScore = 1.0
        content.userInfo = [
            "tripID": payload.id,
            "type": type,
            "fallback": true,
            "fromCode": payload.fromCode,
            "toCode": payload.toCode,
            "tripNumber": payload.tripNumber ?? "",
            "lineCode": payload.lineCode ?? "",
            "lineName": payload.lineName,
            "departDate": payload.departureDate.timeIntervalSince1970,
            "arrivalDate": payload.arrivalDate.timeIntervalSince1970,
            "platformText": payload.platformText ?? ""
        ]

        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        NotificationBadgeCoordinator.shared.add(request) { [self] error in
            Task { @MainActor in
                if self.cancelledTripIDs.contains(payload.id) {
                    NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [identifier])
                }
            }
            if let error {
                #if DEBUG
                print("[TrackedTripNotificationManager] Failed to pre-arm \(type): \(error.localizedDescription)")
                #endif
            }
        }
    }

    /// Pre-schedules a backup notification in system notification center so device triggers when screen is locked.
    private func scheduleArrivalWelcomeNotification(
        payload: TripReminderPayload,
        snapshot: LiveActivityTripUpdater.Snapshot,
        toCode: String,
        fireDate: Date,
        arrTimeStr: String,
        weatherBadge: String? = nil
    ) {
        guard !cancelledTripIDs.contains(payload.id), TripNotificationPreferences.current.allows("arrived_dest") else {
            cancelArrivalWelcome(for: payload.id)
            return
        }
        let destStation = GOStation.station(forStopCode: toCode)
        let destName = destStation?.contextMenuName ?? payload.toName
        let title: String
        if let weatherBadge {
            title = String(localized: "Welcome to \(destName)! \(weatherBadge)", comment: "Arrival notification title with a weather badge. Do not translate the station name or the weather badge.")
        } else {
            title = String(localized: "Welcome to \(destName)!", comment: "Arrival notification title. Do not translate the station name.")
        }

        let diffSeconds = Int(snapshot.arrivalDate.timeIntervalSince(payload.arrivalDate))
        let diffMins = max(1, Int(round(Double(abs(diffSeconds)) / 60.0)))
        let timingNote: String
        if diffSeconds >= 120 {
            timingNote = String(localized: "(\(diffMins) min late)", comment: "Arrival timing note showing minutes late, e.g. '(5 min late)'")
        } else if diffSeconds <= -120 {
            timingNote = String(localized: "(\(diffMins) min early)", comment: "Arrival timing note showing minutes early, e.g. '(5 min early)'")
        } else {
            timingNote = String(localized: "(On time)", comment: "Arrival timing note when the trip is on time")
        }

        let rawPlatform = (snapshot.toPlatformText ?? snapshot.stopPlatforms[toCode])?.trimmingCharacters(in: .whitespacesAndNewlines)
        let placePhrase: String?
        if let rawPlatform, !rawPlatform.isEmpty {
            if rawPlatform.localizedCaseInsensitiveContains("platform") {
                placePhrase = rawPlatform
            } else if payload.mode == "bus" {
                placePhrase = String(localized: "Gate \(rawPlatform)", comment: "Bus gate label, e.g. 'Gate 12'")
            } else {
                placePhrase = String(localized: "Platform \(rawPlatform)", comment: "Train platform label, e.g. 'Platform 5'")
            }
        } else {
            placePhrase = nil
        }

        let body: String
        if let placePhrase {
            body = String(localized: "Arriving on \(placePhrase) at \(arrTimeStr) \(timingNote). Remember to tap off your PRESTO or card!", comment: "Arrival notification body with platform/gate. Keep 'PRESTO' untranslated.")
        } else {
            body = String(localized: "Arriving at \(arrTimeStr) \(timingNote). Remember to tap off your PRESTO or card!", comment: "Arrival notification body without platform. Keep 'PRESTO' untranslated.")
        }

        let fingerprint = ArrivalWelcomeFingerprint(title: title, body: body, fireDate: fireDate)
        guard arrivalRequests[payload.id] != fingerprint else { return }
        arrivalRequests[payload.id] = fingerprint

        let content = UNMutableNotificationContent()
        content.badge = 1
        content.title = title
        content.body = body
        content.sound = Self.sound(for: "arrived_dest")
        content.categoryIdentifier = ReminderNotificationCategory.trackedTrip
        content.interruptionLevel = .timeSensitive
        content.relevanceScore = 1.0

        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let identifier = "track-\(payload.id)-arrival_welcome"
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: trigger
        )
        NotificationBadgeCoordinator.shared.add(request) { [self] error in
            Task { @MainActor in
                if self.cancelledTripIDs.contains(payload.id) {
                    NotificationBadgeCoordinator.shared.removePendingNotificationRequests(withIdentifiers: [identifier])
                }
            }
            if let error {
                Task { @MainActor [weak self] in
                    if self?.arrivalRequests[payload.id] == fingerprint {
                        self?.arrivalRequests.removeValue(forKey: payload.id)
                    }
                }
                #if DEBUG
                print("[TrackedTripNotificationManager] Failed to pre-schedule arrival: \(error.localizedDescription)")
                #endif
            } else {
                let timeStr = fireDate.formatted(date: .omitted, time: .standard)
                DiagnosticsStore.shared.append(
                    category: .app,
                    level: .info,
                    message: "Pre-scheduled arrival welcome for \(timeStr)",
                    trip: payload.tripNumber
                )
            }
        }
    }

    #if DEBUG
    /// Settings → Live Activity phases: fire a production-shaped sample notification.
    /// Returns nil on success, or a user-visible error string.
    func sendDebugTrackedTripNotification(_ sample: TrackedTripDebugNotification) async -> String? {
        if let authIssue = await ensureNotificationAuthorizationForDebug() {
            return authIssue
        }

        let payload = LiveActivityDebugFixture.debugTripPayload()
        let tripID = payload.id

        if sample == .arrivalWelcome {
            return await sendDebugArrivalWelcomeNotification(payload: payload, stationCode: "UN")
        }

        let copy = sample.notificationCopy(payload: payload)
        let posted = await postNotification(
            tripID: tripID,
            type: sample.notificationType,
            title: copy.title,
            body: copy.body,
            payload: payload,
            alertID: sample == .serviceAlert ? "debug-alert-1" : nil,
            timeSensitive: true,
            ignorePreferences: true
        )
        return posted ? nil : String(localized: "Couldn't post the notification. Check Diagnostics for details.", comment: "Error shown when a debug notification fails to post")
    }

    @available(*, deprecated, message: "Use sendDebugTrackedTripNotification(.arrivalWelcome)")
    func sendTestArrivalNotification(stationCode: String = "UN") async {
        _ = await sendDebugTrackedTripNotification(.arrivalWelcome)
    }

    private func ensureNotificationAuthorizationForDebug() async -> String? {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return nil
        case .notDetermined:
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            return granted ? nil : String(localized: "Notification permission denied. Allow alerts in the system prompt, then try again.", comment: "Error shown when notification permission is denied during a debug test")
        case .denied:
            return String(localized: "Notifications are off for GO transit watch. Enable them in Settings → Notifications.", comment: "Error shown when notifications are disabled. Keep 'GO transit watch' and 'Settings → Notifications' untranslated as they are the app name and iOS path.")
        @unknown default:
            return String(localized: "Notifications aren't available right now.", comment: "Error shown when notifications are unavailable")
        }
    }

    private func sendDebugArrivalWelcomeNotification(
        payload: TripReminderPayload,
        stationCode: String
    ) async -> String? {
        let station = GOStation.station(forStopCode: stationCode)
        let stationName = station?.contextMenuName ?? "Union Station"
        let lat = station?.latitude ?? 43.6452
        let lon = station?.longitude ?? -79.3806
        let weather = await StationWeatherService.shared.fetchWeather(
            latitude: lat,
            longitude: lon,
            stationCode: stationCode
        )
        let hour = Calendar.current.component(.hour, from: Date())
        let isNight = hour >= 20 || hour < 6
        let fallbackSuffix = isNight ? " 🌙 15°" : " ☀️ 19°"
        let weatherSuffix = weather.map { " \($0.badgeText)" } ?? fallbackSuffix
        let title = String(localized: "Welcome to \(stationName)!\(weatherSuffix)", comment: "Debug arrival notification title. Do not translate the station name or the weather badge.")
        let body = String(localized: "Arrived on Platform 5 at 8:14 AM (2m early). Remember to tap off your PRESTO or card!", comment: "Debug arrival notification body sample. Keep 'PRESTO' untranslated.")

        let posted = await postNotification(
            tripID: payload.id,
            type: "arrived_dest",
            title: title,
            body: body,
            payload: payload,
            ignorePreferences: true
        )
        return posted ? nil : String(localized: "Couldn't post the arrival notification. Check Diagnostics for details.", comment: "Error shown when a debug arrival notification fails to post")
    }
    #endif
}
