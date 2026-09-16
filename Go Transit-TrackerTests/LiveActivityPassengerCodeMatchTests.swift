import XCTest
@testable import Go_Transit_Tracker

final class LiveActivityPassengerCodeMatchTests: XCTestCase {
    func testPassengerMatch_000() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("UN", "UN"), true)
    }

    func testPassengerMatch_001() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("un", "UN"), true)
    }

    func testPassengerMatch_002() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("  UN ", "UN"), true)
    }

    func testPassengerMatch_003() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("SCOT", "UN"), false)
    }

    func testPassengerMatch_004() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("KING", "ET"), false)
    }

    func testPassengerMatch_005() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("", "UN"), false)
    }

    func testPassengerMatch_006() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch(nil, "UN"), false)
    }

    func testPassengerMatch_007() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("DANF", "DA"), true)
    }

    func testPassengerMatch_008() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("DA", "DANF"), true)
    }

    func testPassengerMatch_009() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("BR", "BR"), true)
    }

    func testPassengerMatch_010() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("BR", "UN"), false)
    }

    func testPassengerMatch_011() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("UN", "UN"), true)
    }

    func testPassengerMatch_012() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("UN", "BR"), false)
    }

    func testPassengerMatch_013() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("UN", "ET"), false)
    }

    func testPassengerMatch_014() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("UN", "OA"), false)
    }

    func testPassengerMatch_015() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("UN", "AL"), false)
    }

    func testPassengerMatch_016() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("UN", "KI"), false)
    }

    func testPassengerMatch_017() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("UN", "ML"), false)
    }

    func testPassengerMatch_018() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("UN", "LI"), false)
    }

    func testPassengerMatch_019() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("BR", "UN"), false)
    }

    func testPassengerMatch_020() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("BR", "BR"), true)
    }

    func testPassengerMatch_021() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("BR", "ET"), false)
    }

    func testPassengerMatch_022() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("BR", "OA"), false)
    }

    func testPassengerMatch_023() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("BR", "AL"), false)
    }

    func testPassengerMatch_024() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("BR", "KI"), false)
    }

    func testPassengerMatch_025() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("BR", "ML"), false)
    }

    func testPassengerMatch_026() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("BR", "LI"), false)
    }

    func testPassengerMatch_027() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ET", "UN"), false)
    }

    func testPassengerMatch_028() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ET", "BR"), false)
    }

    func testPassengerMatch_029() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ET", "ET"), true)
    }

    func testPassengerMatch_030() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ET", "OA"), false)
    }

    func testPassengerMatch_031() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ET", "AL"), false)
    }

    func testPassengerMatch_032() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ET", "KI"), false)
    }

    func testPassengerMatch_033() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ET", "ML"), false)
    }

    func testPassengerMatch_034() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ET", "LI"), false)
    }

    func testPassengerMatch_035() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("OA", "UN"), false)
    }

    func testPassengerMatch_036() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("OA", "BR"), false)
    }

    func testPassengerMatch_037() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("OA", "ET"), false)
    }

    func testPassengerMatch_038() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("OA", "OA"), true)
    }

    func testPassengerMatch_039() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("OA", "AL"), false)
    }

    func testPassengerMatch_040() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("OA", "KI"), false)
    }

    func testPassengerMatch_041() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("OA", "ML"), false)
    }

    func testPassengerMatch_042() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("OA", "LI"), false)
    }

    func testPassengerMatch_043() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("AL", "UN"), false)
    }

    func testPassengerMatch_044() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("AL", "BR"), false)
    }

    func testPassengerMatch_045() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("AL", "ET"), false)
    }

    func testPassengerMatch_046() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("AL", "OA"), false)
    }

    func testPassengerMatch_047() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("AL", "AL"), true)
    }

    func testPassengerMatch_048() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("AL", "KI"), false)
    }

    func testPassengerMatch_049() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("AL", "ML"), false)
    }

    func testPassengerMatch_050() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("AL", "LI"), false)
    }

    func testPassengerMatch_051() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("KI", "UN"), false)
    }

    func testPassengerMatch_052() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("KI", "BR"), false)
    }

    func testPassengerMatch_053() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("KI", "ET"), false)
    }

    func testPassengerMatch_054() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("KI", "OA"), false)
    }

    func testPassengerMatch_055() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("KI", "AL"), false)
    }

    func testPassengerMatch_056() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("KI", "KI"), true)
    }

    func testPassengerMatch_057() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("KI", "ML"), false)
    }

    func testPassengerMatch_058() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("KI", "LI"), false)
    }

    func testPassengerMatch_059() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ML", "UN"), false)
    }

    func testPassengerMatch_060() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ML", "BR"), false)
    }

    func testPassengerMatch_061() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ML", "ET"), false)
    }

    func testPassengerMatch_062() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ML", "OA"), false)
    }

    func testPassengerMatch_063() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ML", "AL"), false)
    }

    func testPassengerMatch_064() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ML", "KI"), false)
    }

    func testPassengerMatch_065() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ML", "ML"), true)
    }

    func testPassengerMatch_066() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("ML", "LI"), false)
    }

    func testPassengerMatch_067() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("LI", "UN"), false)
    }

    func testPassengerMatch_068() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("LI", "BR"), false)
    }

    func testPassengerMatch_069() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("LI", "ET"), false)
    }

    func testPassengerMatch_070() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("LI", "OA"), false)
    }

    func testPassengerMatch_071() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("LI", "AL"), false)
    }

    func testPassengerMatch_072() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("LI", "KI"), false)
    }

    func testPassengerMatch_073() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("LI", "ML"), false)
    }

    func testPassengerMatch_074() {
        XCTAssertEqual(LiveActivityStopProgress.passengerCodesMatch("LI", "LI"), true)
    }

}
