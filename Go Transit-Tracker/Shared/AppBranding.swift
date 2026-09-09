//
//  AppBranding.swift
//  Go train watch
//
//  Single source of truth for the user-facing app name shown on the Home Screen,
//  in onboarding, settings support emails, legal copy, and permission strings.
//  Lives in Shared/ so the widget extension can compile GOTransitService.swift.
//

import Foundation

enum AppBranding {
    /// App Store / Home Screen display name.
    static let displayName = "Go train watch"

    /// Logger / fallback subsystem when Bundle.main.bundleIdentifier is nil.
    static let loggerSubsystem = "com.harryuxd.gotransittracker"
}
