//
//  AppBranding.swift
//  GO transit watch
//
//  Single source of truth for the user-facing app name shown on the Home Screen,
//  in onboarding, settings support emails, legal copy, and permission strings.
//  Lives in Shared/ so the widget extension can compile GOTransitService.swift.
//

import Foundation

enum AppBranding {
    /// App Store / Home Screen display name.
    static let displayName = "GO transit watch"

    /// Logger / fallback subsystem when Bundle.main.bundleIdentifier is nil.
    static let loggerSubsystem = "com.harryuxd.gotransittracker"

    /// The marketing app version (e.g. "1.0").
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    /// The build number (e.g. "15").
    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    /// Formatted version and build (e.g. "1.0 (15)").
    static var versionAndBuild: String {
        "\(appVersion) (\(buildNumber))"
    }
}

