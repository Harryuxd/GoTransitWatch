//
//  LiveActivityPushConfig.swift
//  Go Transit-Tracker
//
//  Server endpoint + shared secret for ActivityKit push session registration.
//  Set LiveActivityPushBaseURL and LiveActivityPushSecret in the app Info.plist
//  (or Xcode target custom keys) after deploying live-activity-server.
//

import Foundation

nonisolated enum LiveActivityPushConfig {
    /// Default deployment URL — override via Info.plist in production.
    private static let defaultBaseURL = URL(string: "https://go-tracker-live-activity.vercel.app")!

    static var baseURL: URL? {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "LiveActivityPushBaseURL") as? String,
           !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let url = URL(string: raw) {
            return url
        }
        return defaultBaseURL
    }

    private static let placeholderSecrets: Set<String> = [
        "REPLACE_ME_LOCAL_ONLY",
        "$(LIVE_ACTIVITY_PUSH_SECRET)",
    ]

    static var sharedSecret: String? {
        let raw = Bundle.main.object(forInfoDictionaryKey: "LiveActivityPushSecret") as? String
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, !placeholderSecrets.contains(trimmed) else { return nil }
        return trimmed
    }

    /// Human-readable setup hint for the DEBUG trace screen (nil when ready to register).
    static var configurationIssue: String? {
        guard baseURL != nil else {
            return "Set LiveActivityPushBaseURL in Info.plist."
        }
        let raw = Bundle.main.object(forInfoDictionaryKey: "LiveActivityPushSecret") as? String
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty || placeholderSecrets.contains(trimmed) {
            return """
            Copy Config/LocalSecrets.xcconfig.example → LocalSecrets.xcconfig and set LIVE_ACTIVITY_PUSH_SECRET to the same value as Vercel env LIVE_ACTIVITY_PUSH_SECRET.
            """
        }
        return nil
    }

    /// Push registration is optional — Live Activity still starts if the server is unreachable.
    static var isConfigured: Bool {
        baseURL != nil && sharedSecret != nil
    }

    static let bundleIdentifier = "com.harryuxd.gotransittracker"
}
