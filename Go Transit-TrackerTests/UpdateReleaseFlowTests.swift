import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class UpdateReleaseFlowTests: XCTestCase {
    private func withDefaults(_ test: (UserDefaults) -> Void) {
        let suite = "UpdateReleaseFlowTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        test(defaults)
    }

    func testReturningRiderResumesEachUnfinishedStage() {
        withDefaults { defaults in
            defaults.set(true, forKey: "tips.routesSpotlightSeen.v1")
            XCTAssertEqual(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults, isUITesting: false), .buses)
            UpdateReleaseFlow.complete(.buses, defaults: defaults)
            XCTAssertEqual(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults, isUITesting: false), .whatsNew)
            UpdateReleaseFlow.complete(.whatsNew, defaults: defaults)
            XCTAssertNil(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults, isUITesting: false))
            // Completing update screens must never complete either contextual tour.
            XCTAssertFalse(defaults.bool(forKey: AppSettings.routesSpotlightSeenKey))
            XCTAssertFalse(defaults.bool(forKey: UpdateReleaseFlow.busesTourKey))
        }
    }

    func testFreshInstallSkipsReleaseScreens() {
        withDefaults { defaults in
            XCTAssertNil(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: false, defaults: defaults, isUITesting: false))
            UpdateReleaseFlow.markFreshInstall(defaults: defaults)
            XCTAssertNil(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults, isUITesting: false))
        }
    }

    func testPreviouslySeenNotesStillRequireBusPicker() {
        withDefaults { defaults in
            WhatsNewRelease.markSeen(defaults)
            XCTAssertEqual(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults, isUITesting: false), .buses)
            UpdateReleaseFlow.complete(.buses, defaults: defaults)
            XCTAssertNil(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults, isUITesting: false))
        }
    }

    func testLegacyTestFlightVersionDoesNotHideCurrentReleaseNotes() {
        withDefaults { defaults in
            defaults.set("1.3", forKey: "whatsNew.lastSeenVersion")
            UpdateReleaseFlow.complete(.buses, defaults: defaults)
            XCTAssertEqual(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults,
                                                         isUITesting: false), .whatsNew)
            UpdateReleaseFlow.complete(.whatsNew, defaults: defaults)
            XCTAssertNil(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults,
                                                       isUITesting: false))
        }
    }

    func testRevisedNotesDoNotRepeatTheBusPicker() {
        withDefaults { defaults in
            UpdateReleaseFlow.complete(.buses, defaults: defaults)
            defaults.set("1.3.update-introduction.v1", forKey: WhatsNewRelease.lastSeenKey)
            XCTAssertEqual(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults,
                                                         isUITesting: false), .whatsNew)
            UpdateReleaseFlow.complete(.whatsNew, defaults: defaults)
            XCTAssertNil(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults,
                                                       isUITesting: false))
        }
    }

    func testTourTargetsAreDisjoint() {
        XCTAssertTrue(ShellSpotlightStep.busSteps.isDisjoint(with: ShellSpotlightStep.routeSteps))
        XCTAssertEqual(ShellSpotlightStep.busSteps.count, 4)
    }

    func testNormalUITestsSkipReleaseScreens() {
        withDefaults { defaults in
            XCTAssertNil(UpdateReleaseFlow.pendingStage(hasCompletedOnboarding: true, defaults: defaults, isUITesting: true))
        }
    }
}
