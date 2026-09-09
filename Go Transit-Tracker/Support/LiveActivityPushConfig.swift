//
//  LiveActivityPushConfig.swift
//  Go Transit-Tracker
//
//  Server endpoint + shared secret for ActivityKit push session registration.
//  Set LiveActivityPushBaseURL and LiveActivityPushSecret in the app Info.plist
//  (or Xcode target custom keys) after deploying live-activity-server.
//

import Foundation

enum LiveActivityPushConfig {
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

    static var sharedSecret: String? {
        let raw = Bundle.main.object(forInfoDictionaryKey: "LiveActivityPushSecret") as? String
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Push registration is optional — Live Activity still starts if the server is unreachable.
    static var isConfigured: Bool {
        baseURL != nil && sharedSecret != nil
    }

    static let bundleIdentifier = "com.harryuxd.gotransittracker"
}
