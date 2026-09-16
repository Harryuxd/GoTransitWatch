import XCTest
@testable import Go_Transit_Tracker

final class OriginBoardingStateTests: XCTestCase {
    func testStoppedAtOrigin_requiresExplicitNotInMotion() {
        XCTAssertTrue(OriginBoardingState.isStoppedAtOrigin(fromCode: "UN", atStationCode: "UN", isInMotion: false))
        XCTAssertFalse(OriginBoardingState.isStoppedAtOrigin(fromCode: "UN", atStationCode: "UN", isInMotion: nil))
        XCTAssertFalse(OriginBoardingState.isStoppedAtOrigin(fromCode: "UN", atStationCode: "UN", isInMotion: true))
    }

    func testDepartsSecondaryPhrase_soon() {
        let now = Date(timeIntervalSince1970: 1_000_000_000)
        let depart = now.addingTimeInterval(60)
        XCTAssertEqual(OriginBoardingState.departsSecondaryPhrase(until: depart, now: now), "Departs shortly")
    }

    func testDepartsSecondaryPhrase_countdown() {
        let now = Date(timeIntervalSince1970: 1_000_000_000)
        let depart = now.addingTimeInterval(600)
        XCTAssertTrue(OriginBoardingState.departsSecondaryPhrase(until: depart, now: now).hasPrefix("Departs in "))
    }

    func testShouldSurfaceDelayUI_falseWhileBoardingAtOrigin() {
        XCTAssertFalse(
            OriginBoardingState.shouldSurfaceDelayUI(
                statusLabel: "Delayed",
                statusDetail: "+5m",
                fromCode: "UN",
                atStationCode: "UN",
                isInMotion: false,
                hasLeftOrigin: false
            )
        )
    }

    func testShouldSurfaceDelayUI_trueWhenDelayedEnRoute() {
        XCTAssertTrue(
            OriginBoardingState.shouldSurfaceDelayUI(
                statusLabel: "Delayed",
                statusDetail: "+5m",
                fromCode: "UN",
                atStationCode: "ET",
                isInMotion: true,
                hasLeftOrigin: true
            )
        )
    }
}
