import XCTest
@testable import Go_Transit_Tracker

final class AppStoreReviewPromptPolicyTests: XCTestCase {
    func testTripDetailAllowedWhenArmed() {
        let state = AppStoreReviewPromptPolicy.State(
            hasPresented: false,
            armedTripIdentity: "save|123|KI|UN-BR|1",
            tripFinishedPending: false
        )
        XCTAssertTrue(
            AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: .tripDetail)
        )
    }

    func testFinishRequiresPendingFlag() {
        let armed = AppStoreReviewPromptPolicy.State(
            hasPresented: false,
            armedTripIdentity: "save|123|KI|UN-BR|1",
            tripFinishedPending: false
        )
        XCTAssertFalse(
            AppStoreReviewPromptPolicy.shouldPresent(state: armed, trigger: .tripFinishedWhileActive)
        )

        let pending = AppStoreReviewPromptPolicy.State(
            hasPresented: false,
            armedTripIdentity: "save|123|KI|UN-BR|1",
            tripFinishedPending: true
        )
        XCTAssertTrue(
            AppStoreReviewPromptPolicy.shouldPresent(state: pending, trigger: .appActiveAfterFinish)
        )
    }

    func testNeverAfterPresented() {
        let state = AppStoreReviewPromptPolicy.State(
            hasPresented: true,
            armedTripIdentity: "save|123|KI|UN-BR|1",
            tripFinishedPending: true
        )
        XCTAssertFalse(
            AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: .tripDetail)
        )
    }
}
