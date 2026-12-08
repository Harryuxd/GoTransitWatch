import XCTest
@testable import Go_Transit_Tracker

final class AppStoreReviewPromptPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A rider who first used the app a week ago and has opened it on 3 days.
    private func established(
        hasPresented: Bool = false,
        armedTripIdentity: String? = nil,
        tripFinishedPending: Bool = false,
        lastPresentedVersion: String? = nil,
        lastPresentedAt: Date? = nil,
        currentVersion: String? = nil,
        activeDays: Int = 3,
        firstSeenDaysAgo: Double? = 7,
        hasProAccess: Bool = true
    ) -> AppStoreReviewPromptPolicy.State {
        AppStoreReviewPromptPolicy.State(
            hasPresented: hasPresented,
            armedTripIdentity: armedTripIdentity,
            tripFinishedPending: tripFinishedPending,
            lastPresentedVersion: lastPresentedVersion,
            lastPresentedAt: lastPresentedAt,
            currentVersion: currentVersion,
            now: now,
            activeCommuteDayCount: activeDays,
            firstSeenAt: firstSeenDaysAgo.map { now.addingTimeInterval(-$0 * 86_400) },
            hasProAccess: hasProAccess
        )
    }

    func testTripDetailAndTripSavedAllowedWhenArmed() {
        let state = established(armedTripIdentity: "save|123|KI|UN-BR|1")
        XCTAssertTrue(AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: .tripDetail))
        XCTAssertTrue(AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: .tripSaved))
    }

    func testFinishRequiresPendingFlag() {
        XCTAssertFalse(
            AppStoreReviewPromptPolicy.shouldPresent(state: established(), trigger: .tripFinishedWhileActive)
        )
        XCTAssertTrue(
            AppStoreReviewPromptPolicy.shouldPresent(state: established(tripFinishedPending: true), trigger: .appActiveAfterFinish)
        )
    }

    func testNeverAfterPresentedInSameVersion() {
        let state = established(
            hasPresented: true,
            armedTripIdentity: "save|123|KI|UN-BR|1",
            tripFinishedPending: true
        )
        XCTAssertFalse(AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: .tripDetail))
    }

    func testPerVersionCooldownAllowsNewVersionAfterCooldown() {
        let recentPrompt = now.addingTimeInterval(-TimeInterval(10 * 86_400))
        let oldPrompt = now.addingTimeInterval(-TimeInterval(65 * 86_400))
        let armed = "save|123|KI|UN-BR|1"

        let sameVersion = established(hasPresented: true, armedTripIdentity: armed,
                                      lastPresentedVersion: "1.1", lastPresentedAt: oldPrompt,
                                      currentVersion: "1.1", firstSeenDaysAgo: 90)
        XCTAssertFalse(AppStoreReviewPromptPolicy.shouldPresent(state: sameVersion, trigger: .tripSaved))

        let newVersionWithinCooldown = established(hasPresented: true, armedTripIdentity: armed,
                                                   lastPresentedVersion: "1.0", lastPresentedAt: recentPrompt,
                                                   currentVersion: "1.1", firstSeenDaysAgo: 90)
        XCTAssertFalse(AppStoreReviewPromptPolicy.shouldPresent(state: newVersionWithinCooldown, trigger: .tripSaved))

        let newVersionPastCooldown = established(hasPresented: true, armedTripIdentity: armed,
                                                 lastPresentedVersion: "1.0", lastPresentedAt: oldPrompt,
                                                 currentVersion: "1.1", firstSeenDaysAgo: 90)
        XCTAssertTrue(AppStoreReviewPromptPolicy.shouldPresent(state: newVersionPastCooldown, trigger: .tripSaved))
    }

    func testRepeatCommuterAndReminderAndShareTriggers() {
        let twoDays = established(activeDays: 2)
        XCTAssertFalse(AppStoreReviewPromptPolicy.shouldPresent(state: twoDays, trigger: .repeatCommuter))
        XCTAssertTrue(AppStoreReviewPromptPolicy.shouldPresent(state: twoDays, trigger: .reminderCreated))
        XCTAssertTrue(AppStoreReviewPromptPolicy.shouldPresent(state: twoDays, trigger: .tripShared))

        XCTAssertTrue(AppStoreReviewPromptPolicy.shouldPresent(state: established(activeDays: 3), trigger: .repeatCommuter))
    }

    /// The Dec 2026 regression: riders were asked seconds after onboarding.
    func testNewRidersAreNeverPrompted() {
        let allTriggers: [AppStoreReviewPromptPolicy.Trigger] = [
            .tripDetail, .tripSaved, .tripFinishedWhileActive, .appActiveAfterFinish,
            .repeatCommuter, .reminderCreated, .tripShared,
        ]
        let firstSession = established(armedTripIdentity: "save|1", tripFinishedPending: true,
                                       activeDays: 1, firstSeenDaysAgo: 0)
        let oneActiveDayLongAgo = established(armedTripIdentity: "save|1", tripFinishedPending: true,
                                              activeDays: 1, firstSeenDaysAgo: 30)
        let manyDaysButInstalledYesterday = established(armedTripIdentity: "save|1", tripFinishedPending: true,
                                                        activeDays: 5, firstSeenDaysAgo: 1)
        let unknownFirstSeen = established(armedTripIdentity: "save|1", tripFinishedPending: true,
                                           activeDays: 5, firstSeenDaysAgo: nil)
        for state in [firstSession, oneActiveDayLongAgo, manyDaysButInstalledYesterday, unknownFirstSeen] {
            for trigger in allTriggers {
                XCTAssertFalse(AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: trigger), "\(trigger)")
            }
        }
    }

    func testFreeTierRidersAreNeverPrompted() {
        let allTriggers: [AppStoreReviewPromptPolicy.Trigger] = [
            .tripDetail, .tripSaved, .tripFinishedWhileActive, .appActiveAfterFinish,
            .repeatCommuter, .reminderCreated, .tripShared,
        ]
        let freeVeteran = established(armedTripIdentity: "save|1", tripFinishedPending: true,
                                      activeDays: 20, firstSeenDaysAgo: 60, hasProAccess: false)
        for trigger in allTriggers {
            XCTAssertFalse(AppStoreReviewPromptPolicy.shouldPresent(state: freeVeteran, trigger: trigger), "\(trigger)")
        }
    }

    func testOnlyGoodTripsArmTheFinishPrompt() {
        XCTAssertTrue(AppStoreReviewPromptPolicy.finishedTripIsPromptWorthy(statusLabel: "On Time"))
        XCTAssertFalse(AppStoreReviewPromptPolicy.finishedTripIsPromptWorthy(statusLabel: "Delayed"))
        XCTAssertFalse(AppStoreReviewPromptPolicy.finishedTripIsPromptWorthy(statusLabel: "Cancelled"))
    }

    func testTriggerAnalyticsNames() {
        XCTAssertEqual(AppStoreReviewPromptPolicy.Trigger.tripFinishedWhileActive.analyticsName, "trip_finished_while_active")
        XCTAssertEqual(AppStoreReviewPromptPolicy.Trigger.repeatCommuter.analyticsName, "repeat_commuter")
    }
}
