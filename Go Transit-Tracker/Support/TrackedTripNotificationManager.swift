//
//  TrackedTripNotificationManager.swift
//  Go Transit-Tracker
//
//  Dispatches Flighty-styled status update notifications for active tracked trains:
//  - Platform assigned / changed
//  - Delay updates (changes by >= 3 minutes)
//  - Inbound train arrived at origin station
//  - Train departed origin
//  - Train approaching destination (1 stop / ~4 min away)
//

import ActivityKit
import Foundation
import UserNotifications

@MainActor
final class TrackedTripNotificationManager {
    static let shared = TrackedTripNotificationManager()

    private let center = UNUserNotificationCenter.current()

    /// State tracked per active trip session to prevent duplicate notifications.
    struct TripNotificationState: Codable {
        var lastNotifiedPlatform: String?
        var lastNotifiedDelayMinutes: Int?
        var hasNotifiedTrainArrivedAtOrigin: Bool = false
        var hasNotifiedDeparted: Bool = false
        var hasNotifiedApproachingDestination: Bool = false
        var hasNotifiedArrivedDestination: Bool = false
    }

    private var isEvaluating = false
    private let historyKey = "tracking.notificationHistory.v1"
    private var pendingIslandAlert: (title: String, body: String)?
    private var states: [String: TripNotificationState] = [:]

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
    func clearState(for tripID: String) {
        states.removeValue(forKey: tripID)
        persistHistory()
    }

    /// Evaluates a fresh live snapshot against the previous state and fires Flighty-styled notifications if warranted.
    func evaluate(
        snapshot: LiveActivityTripUpdater.Snapshot,
        payload: TripReminderPayload,
        state: TripReminderActivityAttributes.ContentState
    ) async {
        guard EntitlementManager.shared.hasAccess(to: .tracking), !isEvaluating else { return }
        isEvaluating = true
        defer { isEvaluating = false }

        pendingIslandAlert = nil
        var tripState = states[payload.id] ?? TripNotificationState()
        let now = Date()
        let fromCode = payload.fromCode.uppercased()
        let toCode = payload.toCode.uppercased()

        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_CA_POSIX")
        timeFormatter.dateFormat = AppSettings.shared.timeFormat.dateFormat

        let depTimeStr = timeFormatter.string(from: snapshot.departureDate)
        let arrTimeStr = timeFormatter.string(from: snapshot.arrivalDate)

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
                    title: "\(platform) Assigned",
                    body: "\(payload.lineName) to \(payload.toName)\nDeparts from \(payload.fromName) at \(depTimeStr).",
                    payload: payload
                )
            } else if let previous = tripState.lastNotifiedPlatform, previous != platform {
                tripState.lastNotifiedPlatform = platform
                await postNotification(
                    tripID: payload.id,
                    type: "platform_changed",
                    title: "Platform Changed: \(platform)",
                    body: "Changed from \(previous) at \(payload.fromName).\nDeparts at \(depTimeStr) to \(payload.toName).",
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

        if let currentDelayMinutes {
            let lastDelay = tripState.lastNotifiedDelayMinutes ?? 0
            // Fire if delay wasn't notified yet or increased/decreased by at least 3 minutes
            if tripState.lastNotifiedDelayMinutes == nil || abs(currentDelayMinutes - lastDelay) >= 3 {
                tripState.lastNotifiedDelayMinutes = currentDelayMinutes
                let lateSuffix = "\(currentDelayMinutes)m late"
                let title = "Delayed \(currentDelayMinutes)m"
                let body: String
                if !isDeparted {
                    body = "New Departure: \(fromCode) \(depTimeStr) (\(lateSuffix))\nNew Arrival: \(toCode) \(arrTimeStr) (\(lateSuffix))"
                } else {
                    body = "New Arrival: \(toCode) \(arrTimeStr) (\(lateSuffix))"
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
        if !tripState.hasNotifiedTrainArrivedAtOrigin,
           !isDeparted {
            let atOrigin = LiveActivityStopProgress.passengerCodesMatch(snapshot.atStationCode, fromCode)
                || snapshot.statusLabel == DepartureStatus.boarding.label
            if atOrigin {
                tripState.hasNotifiedTrainArrivedAtOrigin = true
                let minutesUntilDeparture = max(0, Int(ceil(snapshot.departureDate.timeIntervalSince(now) / 60)))
                let title: String
                let originName = GOStation.station(forStopCode: fromCode)?.contextMenuName ?? payload.fromName
                if let detail = snapshot.statusDetail, !detail.isEmpty {
                    title = "Train Arrived at \(originName) (\(detail))"
                } else {
                    title = "Train Arrived at \(originName)"
                }

                let body: String
                if minutesUntilDeparture > 0 {
                    body = "Preparing for boarding at \(originName).\nExpected departure in \(minutesUntilDeparture)m."
                } else {
                    body = "Now boarding at \(originName).\nDeparts shortly."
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
            let title = "Train Departed"
            let toStationName = GOStation.station(forStopCode: toCode)?.contextMenuName ?? payload.toName
            let body = "En route to \(toStationName).\nEstimated arrival at \(arrTimeStr)."

            await postNotification(
                tripID: payload.id,
                type: "departed",
                title: title,
                body: body,
                payload: payload
            )
        }

        // 5. Approaching Destination
        let stopCount = state.stopCodes.count
        if !tripState.hasNotifiedApproachingDestination,
           tripState.hasNotifiedDeparted,
           stopCount >= 2 {
            let isOneStopAway = state.lastPassedIndex == stopCount - 2
            let isCloseByTime = snapshot.arrivalDate.timeIntervalSince(now) <= 5 * 60 && snapshot.arrivalDate.timeIntervalSince(now) > 0

            if snapshot.arrivalDate > now && (isOneStopAway || isCloseByTime) {
                tripState.hasNotifiedApproachingDestination = true
                let destName = GOStation.station(forStopCode: toCode)?.contextMenuName ?? payload.toName
                let minutesUntilArrival = max(1, Int(ceil(snapshot.arrivalDate.timeIntervalSince(now) / 60)))
                let title = "Approaching \(destName)"
                let bodyText: String
                if let destPlatform = snapshot.toPlatformText ?? snapshot.stopPlatforms[toCode], !destPlatform.isEmpty {
                    bodyText = "Next stop is your destination (\(destPlatform)).\nArriving in ~\(minutesUntilArrival)m."
                } else {
                    bodyText = "Next stop is your destination.\nArriving in ~\(minutesUntilArrival)m."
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

        // 6. Arrived at Destination (Welcome + PRESTO / Card Tap-Off Reminder)
        if !tripState.hasNotifiedArrivedDestination,
           tripState.hasNotifiedDeparted {
            let isAtLastStop = state.lastPassedIndex >= 0 && state.lastPassedIndex == state.stopCodes.count - 1
            let isAtDestStation = snapshot.atStationCode != nil && LiveActivityStopProgress.passengerCodesMatch(snapshot.atStationCode, toCode)
            let isPastScheduledArrival = now >= snapshot.arrivalDate && snapshot.isInMotion == false
            let isArrivedStatus = snapshot.statusLabel.localizedCaseInsensitiveContains("arrived")

            if isAtLastStop || isAtDestStation || isPastScheduledArrival || isArrivedStatus {
                tripState.hasNotifiedArrivedDestination = true
                let destStation = GOStation.station(forStopCode: toCode)
                let destName = destStation?.contextMenuName ?? payload.toName

                // Weather badge (e.g. "☀️ 19°" or "🌙 15°")
                var weatherBadge: String? = nil
                if let lat = destStation?.latitude, let lon = destStation?.longitude {
                    let weather = await StationWeatherService.shared.fetchWeather(latitude: lat, longitude: lon, stationCode: toCode)
                    weatherBadge = weather?.badgeText
                }

                let title: String
                if let weatherBadge {
                    title = "Welcome to \(destName)! \(weatherBadge)"
                } else {
                    title = "Welcome to \(destName)!"
                }

                // Delay / Early / On-time calculation
                let diffSeconds = Int(snapshot.arrivalDate.timeIntervalSince(payload.arrivalDate))
                let diffMins = max(1, Int(round(Double(abs(diffSeconds)) / 60.0)))
                let timingNote: String
                if diffSeconds >= 120 {
                    timingNote = "(\(diffMins)m late)"
                } else if diffSeconds <= -120 {
                    timingNote = "(\(diffMins)m early)"
                } else {
                    timingNote = "(On time)"
                }

                let platformText = snapshot.toPlatformText ?? snapshot.stopPlatforms[toCode]
                let platformPrefix: String
                if let platformText = platformText?.trimmingCharacters(in: .whitespacesAndNewlines), !platformText.isEmpty {
                    if platformText.localizedCaseInsensitiveContains("platform") {
                        platformPrefix = "on \(platformText) "
                    } else {
                        platformPrefix = "on Platform \(platformText) "
                    }
                } else {
                    platformPrefix = ""
                }

                let body = "Arrived \(platformPrefix)at \(arrTimeStr) \(timingNote). Remember to tap off your PRESTO or card!"

                await postNotification(
                    tripID: payload.id,
                    type: "arrived_dest",
                    title: title,
                    body: body,
                    payload: payload
                )
            }
        }

        states[payload.id] = tripState
        persistHistory()
        if let alert = pendingIslandAlert {
            pendingIslandAlert = nil
            for activity in Activity<TripReminderActivityAttributes>.activities
            where activity.attributes.sessionID == "track-\(payload.id)" {
                // A configured push session owns attention alerts, including in the
                // background. Keep this path for devices without push registration.
                if LiveActivityPushConfig.isConfigured && activity.pushToken != nil { continue }
                await activity.update(
                    ActivityContent(state: state, staleDate: min(snapshot.arrivalDate, Date().addingTimeInterval(120))),
                    alertConfiguration: AlertConfiguration(
                        title: "\(alert.title)", body: "\(alert.body)", sound: .default
                    )
                )
            }
        }
    }

    private func postNotification(
        tripID: String,
        type: String,
        title: String,
        body: String,
        payload: TripReminderPayload
    ) async {
        guard TripNotificationPreferences.current.allows(type) else { return }
        let islandEvents = ["platform_changed", "delay_update", "arrived_origin", "approaching_dest"]
        if islandEvents.contains(type), Activity<TripReminderActivityAttributes>.activities.contains(where: {
            $0.attributes.sessionID == "track-\(tripID)"
        }) {
            // One attention update per snapshot; do not also send a duplicate banner.
            if pendingIslandAlert == nil { pendingIslandAlert = (title, body) }
            return
        }
        if type == "arrived_dest" {
            if pendingIslandAlert == nil { pendingIslandAlert = (title, body) }
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = ReminderNotificationCategory.trackedTrip
        content.interruptionLevel = .timeSensitive
        content.relevanceScore = 1.0
        content.userInfo = [
            "tripID": tripID,
            "fromCode": payload.fromCode,
            "toCode": payload.toCode,
            "tripNumber": payload.tripNumber ?? "",
            "lineCode": payload.lineCode ?? "",
            "lineName": payload.lineName,
            "departDate": payload.departureDate.timeIntervalSince1970,
            "arrivalDate": payload.arrivalDate.timeIntervalSince1970,
            "platformText": payload.platformText ?? ""
        ]

        let identifier = "track-\(tripID)-\(type)"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        do {
            try await center.add(request)
        } catch {
            #if DEBUG
            print("[TrackedTripNotificationManager] Failed to post notification: \(error.localizedDescription)")
            #endif
        }
    }

    #if DEBUG
    /// Dispatches an immediate sample Arrival + Tap-Off notification for visual verification.
    func sendTestArrivalNotification(stationCode: String = "UN") async {
        let station = GOStation.station(forStopCode: stationCode)
        let stationName = station?.contextMenuName ?? "Union Station"
        let lat = station?.latitude ?? 43.6452
        let lon = station?.longitude ?? -79.3806
        let weather = await StationWeatherService.shared.fetchWeather(latitude: lat, longitude: lon, stationCode: stationCode)
        let isNight = Calendar.current.component(.hour, from: Date()) >= 20 || Calendar.current.component(.hour, from: Date()) < 6
        let fallbackSuffix = isNight ? " 🌙 15°" : " ☀️ 19°"
        let weatherSuffix = weather != nil ? " \(weather!.badgeText)" : fallbackSuffix
        let title = "Welcome to \(stationName)!\(weatherSuffix)"
        let body = "Arrived on Platform 5 at 8:14 AM (2m early). Remember to tap off your PRESTO or card!"

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = ReminderNotificationCategory.trackedTrip
        content.interruptionLevel = .timeSensitive

        let request = UNNotificationRequest(identifier: "test-arrival-\(UUID().uuidString)", content: content, trigger: nil)
        try? await center.add(request)
    }
    #endif
}
