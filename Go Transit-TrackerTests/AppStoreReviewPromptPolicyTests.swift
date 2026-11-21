import XCTest
@testable import Go_Transit_Tracker

final class AppStoreReviewPromptPolicyTests: XCTestCase {
    func testTripDetailAndTripSavedAllowedWhenArmed() {
        let state = AppStoreReviewPromptPolicy.State(
            hasPresented: false,
            armedTripIdentity: "save|123|KI|UN-BR|1",
            tripFinishedPending: false
        )
        XCTAssertTrue(
            AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: .tripDetail)
        )
        XCTAssertTrue(
            AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: .tripSaved)
        )
    }

    func testFinishRequiresPendingFlag() {
        let armed = AppStoreReviewPromptPolicy.State(
            hasPresented: false,
            armedTripIdentity: nil,
            tripFinishedPending: false
        )
        XCTAssertFalse(
            AppStoreReviewPromptPolicy.shouldPresent(state: armed, trigger: .tripFinishedWhileActive)
        )

        let pending = AppStoreReviewPromptPolicy.State(
            hasPresented: false,
            armedTripIdentity: nil,
            tripFinishedPending: true
        )
        XCTAssertTrue(
            AppStoreReviewPromptPolicy.shouldPresent(state: pending, trigger: .appActiveAfterFinish)
        )
    }

    func testNeverAfterPresentedInSameVersion() {
        let state = AppStoreReviewPromptPolicy.State(
            hasPresented: true,
            armedTripIdentity: "save|123|KI|UN-BR|1",
            tripFinishedPending: true
        )
        XCTAssertFalse(
            AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: .tripDetail)
        )
    }

    func testPerVersionCooldownAllowsNewVersionAfterCooldown() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let recentPrompt = now.addingTimeInterval(-TimeInterval(10 * 86_400))
        let oldPrompt = now.addingTimeInterval(-TimeInterval(65 * 86_400))

        let sameVersion = AppStoreReviewPromptPolicy.State(
            hasPresented: true,
            armedTripIdentity: "save|123|KI|UN-BR|1",
            tripFinishedPending: false,
            lastPresentedVersion: "1.1",
            lastPresentedAt: oldPrompt,
            currentVersion: "1.1",
            now: now
        )
        XCTAssertFalse(
            AppStoreReviewPromptPolicy.shouldPresent(state: sameVersion, trigger: .tripSaved)
        )

        let newVersionWithinCooldown = AppStoreReviewPromptPolicy.State(
            hasPresented: true,
            armedTripIdentity: "save|123|KI|UN-BR|1",
            tripFinishedPending: false,
            lastPresentedVersion: "1.0",
            lastPresentedAt: recentPrompt,
            currentVersion: "1.1",
            now: now
        )
        XCTAssertFalse(
            AppStoreReviewPromptPolicy.shouldPresent(state: newVersionWithinCooldown, trigger: .tripSaved)
        )

        let newVersionPastCooldown = AppStoreReviewPromptPolicy.State(
            hasPresented: true,
            armedTripIdentity: "save|123|KI|UN-BR|1",
            tripFinishedPending: false,
            lastPresentedVersion: "1.0",
            lastPresentedAt: oldPrompt,
            currentVersion: "1.1",
            now: now
        )
        XCTAssertTrue(
            AppStoreReviewPromptPolicy.shouldPresent(state: newVersionPastCooldown, trigger: .tripSaved)
        )
    }

    func testRepeatCommuterAndReminderAndShareTriggers() {
        let twoDays = AppStoreReviewPromptPolicy.State(
            hasPresented: false,
            armedTripIdentity: nil,
            tripFinishedPending: false,
            activeCommuteDayCount: 2
        )
        XCTAssertFalse(
            AppStoreReviewPromptPolicy.shouldPresent(state: twoDays, trigger: .repeatCommuter)
        )
        XCTAssertTrue(
            AppStoreReviewPromptPolicy.shouldPresent(state: twoDays, trigger: .reminderCreated)
        )
        XCTAssertTrue(
            AppStoreReviewPromptPolicy.shouldPresent(state: twoDays, trigger: .tripShared)
        )

        let threeDays = AppStoreReviewPromptPolicy.State(
            hasPresented: false,
            armedTripIdentity: nil,
            tripFinishedPending: false,
            activeCommuteDayCount: 3
        )
        XCTAssertTrue(
            AppStoreReviewPromptPolicy.shouldPresent(state: threeDays, trigger: .repeatCommuter)
        )
    }

    func testBrowsingTriggersRespectVersionAndCooldown() {
        let fresh = AppStoreReviewPromptPolicy.State(
            hasPresented: false,
            armedTripIdentity: nil,
            tripFinishedPending: false,
            currentVersion: "1.2"
        )
        let alreadyThisVersion = AppStoreReviewPromptPolicy.State(
            hasPresented: true,
            armedTripIdentity: nil,
            tripFinishedPending: false,
            lastPresentedVersion: "1.2",
            lastPresentedAt: Date(),
            currentVersion: "1.2"
        )
        for trigger in [AppStoreReviewPromptPolicy.Trigger.routeChanged, .searchCompleted, .stationDetailViewed] {
            XCTAssertTrue(AppStoreReviewPromptPolicy.shouldPresent(state: fresh, trigger: trigger))
            XCTAssertFalse(AppStoreReviewPromptPolicy.shouldPresent(state: alreadyThisVersion, trigger: trigger))
        }
    }

    func testTriggerAnalyticsNames() {
        XCTAssertEqual(AppStoreReviewPromptPolicy.Trigger.routeChanged.analyticsName, "route_changed")
        XCTAssertEqual(AppStoreReviewPromptPolicy.Trigger.searchCompleted.analyticsName, "search_completed")
        XCTAssertEqual(AppStoreReviewPromptPolicy.Trigger.stationDetailViewed.analyticsName, "station_detail_viewed")
    }
}
