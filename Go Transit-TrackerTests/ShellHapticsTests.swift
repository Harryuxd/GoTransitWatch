//
//  ShellHapticsTests.swift
//  Go Transit-TrackerTests
//
//  Tests for centralized tactile feedback and settings persistence.
//

import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class ShellHapticsTests: XCTestCase {
    private var originalSetting: Bool?

    override func setUp() {
        super.setUp()
        originalSetting = SharedDefaults.userDefaults().object(forKey: "settings.hapticsEnabled") as? Bool
    }

    override func tearDown() {
        if let original = originalSetting {
            SharedDefaults.userDefaults().set(original, forKey: "settings.hapticsEnabled")
        } else {
            SharedDefaults.userDefaults().removeObject(forKey: "settings.hapticsEnabled")
        }
        super.tearDown()
    }

    func testHapticsDefaultIsEnabled() {
        SharedDefaults.userDefaults().removeObject(forKey: "settings.hapticsEnabled")
        XCTAssertTrue(ShellHaptics.isEnabled, "Haptics should default to enabled")
    }

    func testAppSettingsHapticsToggleUpdatesSharedDefaults() {
        let settings = AppSettings()
        settings.hapticsEnabled = false
        XCTAssertFalse(ShellHaptics.isEnabled, "Haptics should be disabled after updating AppSettings")
        XCTAssertFalse(SharedDefaults.userDefaults().bool(forKey: "settings.hapticsEnabled"))

        settings.hapticsEnabled = true
        XCTAssertTrue(ShellHaptics.isEnabled, "Haptics should be enabled after updating AppSettings")
        XCTAssertTrue(SharedDefaults.userDefaults().bool(forKey: "settings.hapticsEnabled"))
    }

    func testHapticsMethodsExecuteSafelyWhenEnabled() {
        SharedDefaults.userDefaults().set(true, forKey: "settings.hapticsEnabled")

        ShellHaptics.lightImpact()
        ShellHaptics.mediumImpact()
        ShellHaptics.heavyImpact()
        ShellHaptics.rigidImpact()
        ShellHaptics.softImpact()
        ShellHaptics.selection()
        ShellHaptics.success()
        ShellHaptics.warning()
        ShellHaptics.error()
        ShellHaptics.swap()
        ShellHaptics.trainAdded()
        ShellHaptics.trainRemoved()
        ShellHaptics.liveActivityStarted()
        ShellHaptics.liveActivityStopped()
        ShellHaptics.refreshCompleted()
    }

    func testHapticsMethodsExecuteSafelyWhenDisabled() {
        SharedDefaults.userDefaults().set(false, forKey: "settings.hapticsEnabled")

        ShellHaptics.lightImpact()
        ShellHaptics.mediumImpact()
        ShellHaptics.heavyImpact()
        ShellHaptics.rigidImpact()
        ShellHaptics.softImpact()
        ShellHaptics.selection()
        ShellHaptics.success()
        ShellHaptics.warning()
        ShellHaptics.error()
        ShellHaptics.swap()
        ShellHaptics.trainAdded()
        ShellHaptics.trainRemoved()
        ShellHaptics.liveActivityStarted()
        ShellHaptics.liveActivityStopped()
        ShellHaptics.refreshCompleted()
    }
}
