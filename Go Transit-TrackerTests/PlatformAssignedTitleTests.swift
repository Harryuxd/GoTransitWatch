import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class PlatformAssignedTitleTests: XCTestCase {
    func testBareNumbersGetTheWord() {
        XCTAssertEqual(TrackedTripNotificationManager.platformTitleLabel("20", isBus: false), "Platform 20")
        XCTAssertEqual(TrackedTripNotificationManager.platformTitleLabel("7/8", isBus: false), "Platform 7/8")
        XCTAssertEqual(TrackedTripNotificationManager.platformTitleLabel("5A", isBus: false), "Platform 5A")
        XCTAssertEqual(TrackedTripNotificationManager.platformTitleLabel("12", isBus: true), "Gate 12")
    }

    func testLabelledTextIsNotDoubled() {
        for text in ["Platform 20", "Gate 12", "Zone A", "Bay 3"] {
            XCTAssertEqual(TrackedTripNotificationManager.platformTitleLabel(text, isBus: false), text)
        }
    }
}
