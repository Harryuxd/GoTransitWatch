//
//  LiveActivityContentStatePushPolicy.swift
//  Go Transit-Tracker
//
//  Mirrors live-activity-server/lib/push-policy.ts — skip Live Activity UI updates
//  when rider-visible state is unchanged (Apple: update only when content changes).
//

import Foundation

enum LiveActivityContentStatePushPolicy {
    /// Server clocks can drift from the device; ignore displayed timestamps this far ahead of now.
    static let observedAtClockSkewTolerance: TimeInterval = 60

    /// True when the card already shows data fetched after `fetchStartedAt`, typically a
    /// server push that landed while the app's own fetch was in flight.
    static func isSupersededByDisplayed(
        fetchStartedAt: Date,
        displayed: TripReminderActivityAttributes.ContentState?,
        now: Date = Date()
    ) -> Bool {
        guard let displayedAt = displayed?.observedAt else { return false }
        return displayedAt > fetchStartedAt
            && displayedAt <= now.addingTimeInterval(observedAtClockSkewTolerance)
    }

    /// True when `next` differs from `previous` on fields that affect the Live Activity UI.
    static func hasMeaningfulChange(
        previous: TripReminderActivityAttributes.ContentState?,
        next: TripReminderActivityAttributes.ContentState
    ) -> Bool {
        guard let previous else { return true }
        return diffContentState(previous: previous, next: next)
    }

    private static func diffContentState(
        previous: TripReminderActivityAttributes.ContentState,
        next: TripReminderActivityAttributes.ContentState
    ) -> Bool {
        if previous.statusLabel != next.statusLabel { return true }
        if previous.statusDetail != next.statusDetail { return true }
        if previous.departureDate != next.departureDate { return true }
        if previous.arrivalDate != next.arrivalDate { return true }
        if previous.fromPlatformText != next.fromPlatformText { return true }
        if previous.toPlatformText != next.toPlatformText { return true }
        if previous.stopPlatforms != next.stopPlatforms { return true }
        if previous.isInMotion != next.isInMotion { return true }
        if previous.atStationCode != next.atStationCode { return true }
        if previous.atStationName != next.atStationName { return true }
        if previous.prevStopCode != next.prevStopCode { return true }
        if previous.nextStopCode != next.nextStopCode { return true }
        if previous.lastPassedIndex != next.lastPassedIndex { return true }
        if previous.stopTimes != next.stopTimes { return true }
        if !distanceEqual(previous.trainDistanceToOriginKm, next.trainDistanceToOriginKm) { return true }
        return false
    }

    /// Match server: ignore sub‑1 km GPS distance jitter.
    private static func distanceEqual(_ a: Double?, _ b: Double?) -> Bool {
        switch (a, b) {
        case (nil, nil):
            return true
        case let (lhs?, rhs?):
            if lhs.isNaN && rhs.isNaN { return true }
            return abs(lhs - rhs) < 1
        default:
            return false
        }
    }
}
