//
//  GOAssistantQuota.swift
//  Go Transit-Tracker
//
//  Monthly cloud Ask GO limits for GO Train Watch Pro. Protects a fixed Gemini
//  API budget (~$20/mo) alongside the server’s global Redis cap. On-device
//  Apple Intelligence does not consume this quota.
//

import Foundation

enum GOAssistantQuota {
    /// Cloud (Pro) questions allowed per calendar month (America/Toronto).
    /// Keeps per-rider usage fair under a shared Gemini spend budget.
    static let monthlyCloudLimit = 40

    private static let countKey = "assistant.cloud.monthlyCount.v2"
    private static let monthKey = "assistant.cloud.monthStamp.v2"

    // Legacy daily keys — cleared once so old counters don’t confuse Settings UI.
    private static let legacyCountKey = "assistant.cloud.dailyCount.v1"
    private static let legacyDayKey = "assistant.cloud.dayStamp.v1"

    private static var defaults: UserDefaults {
        SharedDefaults.userDefaults()
    }

    private static var monthStamp: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: Date())
    }

    static func remainingCloudQueries() -> Int {
        resetIfNewMonth()
        let used = defaults.integer(forKey: countKey)
        return max(0, monthlyCloudLimit - used)
    }

    static func canUseCloud() -> Bool {
        remainingCloudQueries() > 0
    }

    @discardableResult
    static func consumeCloudQuery() -> Bool {
        resetIfNewMonth()
        let used = defaults.integer(forKey: countKey)
        guard used < monthlyCloudLimit else { return false }
        defaults.set(used + 1, forKey: countKey)
        return true
    }

    private static func resetIfNewMonth() {
        // One-time cleanup of daily quota keys from earlier Ask GO builds.
        if defaults.object(forKey: legacyCountKey) != nil {
            defaults.removeObject(forKey: legacyCountKey)
            defaults.removeObject(forKey: legacyDayKey)
        }

        let stamp = monthStamp
        if defaults.string(forKey: monthKey) != stamp {
            defaults.set(stamp, forKey: monthKey)
            defaults.set(0, forKey: countKey)
        }
    }
}
