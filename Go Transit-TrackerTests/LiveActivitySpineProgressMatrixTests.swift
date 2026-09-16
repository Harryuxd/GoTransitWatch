import XCTest
@testable import Go_Transit_Tracker

final class LiveActivitySpineProgressMatrixTests: XCTestCase {
    func testSpine_000_at_union_before_depart() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "UN", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_001_at_et_mid_corridor() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "ET", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, 0)
    }

    func testSpine_002_at_br_destination() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "BR", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, 1)
    }

    func testSpine_003_prev_union_passed() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "UN", nextStopCode: nil)
        XCTAssertEqual(result, 0)
    }

    func testSpine_004_prev_et_passed() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "ET", nextStopCode: nil)
        XCTAssertEqual(result, 1)
    }

    func testSpine_005_next_et_with_prev_union() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "UN", nextStopCode: "ET")
        XCTAssertEqual(result, 0)
    }

    func testSpine_006_next_br_without_prev_chain() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: nil, nextStopCode: "BR")
        XCTAssertEqual(result, -1)
    }

    func testSpine_007_track_code_scot_unknown() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "SCOT", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_008_track_code_king_unknown() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "KING", nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_009_empty_stops_unknown() {
        let codes: [String] = []
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "UN", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_010_single_stop_at() {
        let codes = ["UN"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "UN", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_011_danf_alias_danforth() {
        let codes = ["DA", "KI"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "DANF", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_012_next_et_prev_not_adjacent() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "UN", nextStopCode: "BR")
        // Prev=UN matches before Next=BR is validated — not a trusted Next-only jump.
        XCTAssertEqual(result, 0)
    }

    func testSpine_013_at_first_of_four() {
        let codes = ["UN", "ET", "BR", "KI"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "UN", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_014_at_second_of_four() {
        let codes = ["UN", "ET", "BR", "KI"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "ET", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, 0)
    }

    func testSpine_015_prev_third_of_four() {
        let codes = ["UN", "ET", "BR", "KI"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "BR", nextStopCode: nil)
        XCTAssertEqual(result, 2)
    }

    func testSpine_016_next_third_prev_second() {
        let codes = ["UN", "ET", "BR", "KI"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "ET", nextStopCode: "BR")
        XCTAssertEqual(result, 1)
    }

    func testSpine_017_whitespace_at_code() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "  un  ", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_018_case_insensitive_at() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "un", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_019_nil_glance_unknown() {
        let codes = ["UN", "ET", "BR"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_020_lakeshore_at_UN() {
        let codes = ["UN", "EX", "MI", "OA", "AL"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "UN", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, -1)
    }

    func testSpine_021_lakeshore_at_EX() {
        let codes = ["UN", "EX", "MI", "OA", "AL"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "EX", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, 0)
    }

    func testSpine_022_lakeshore_at_MI() {
        let codes = ["UN", "EX", "MI", "OA", "AL"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "MI", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, 1)
    }

    func testSpine_023_lakeshore_at_OA() {
        let codes = ["UN", "EX", "MI", "OA", "AL"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "OA", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, 2)
    }

    func testSpine_024_lakeshore_at_AL() {
        let codes = ["UN", "EX", "MI", "OA", "AL"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: "AL", prevStopCode: nil, nextStopCode: nil)
        XCTAssertEqual(result, 3)
    }

    func testSpine_025_lakeshore_prev_UN() {
        let codes = ["UN", "EX", "MI", "OA", "AL"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "UN", nextStopCode: nil)
        XCTAssertEqual(result, 0)
    }

    func testSpine_026_lakeshore_prev_EX() {
        let codes = ["UN", "EX", "MI", "OA", "AL"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "EX", nextStopCode: nil)
        XCTAssertEqual(result, 1)
    }

    func testSpine_027_lakeshore_prev_MI() {
        let codes = ["UN", "EX", "MI", "OA", "AL"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "MI", nextStopCode: nil)
        XCTAssertEqual(result, 2)
    }

    func testSpine_028_lakeshore_prev_OA() {
        let codes = ["UN", "EX", "MI", "OA", "AL"]
        let result = LiveActivityStopProgress.lastPassedIndex(stopCodes: codes, atStationCode: nil, prevStopCode: "OA", nextStopCode: nil)
        XCTAssertEqual(result, 3)
    }

}
