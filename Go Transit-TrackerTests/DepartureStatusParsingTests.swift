import XCTest
@testable import Go_Transit_Tracker

final class DepartureStatusParsingTests: XCTestCase {
    func testDepartureStatus_000() {
        XCTAssertEqual(DepartureStatus(fromString: "on time"), .onTime)
    }

    func testDepartureStatus_001() {
        XCTAssertEqual(DepartureStatus(fromString: "D"), .delayed)
    }

    func testDepartureStatus_002() {
        XCTAssertEqual(DepartureStatus(fromString: "M"), .onTime)
    }

    func testDepartureStatus_003() {
        XCTAssertEqual(DepartureStatus(fromString: "X"), .departed)
    }

    func testDepartureStatus_004() {
        XCTAssertEqual(DepartureStatus(fromString: "cancelled"), .cancelled)
    }

    func testDepartureStatus_005() {
        XCTAssertEqual(DepartureStatus(fromString: "boarding"), .boarding)
    }

    func testDepartureStatus_006() {
        XCTAssertEqual(DepartureStatus(fromString: "early"), .early)
    }

    func testDepartureStatus_007() {
        XCTAssertEqual(DepartureStatus(fromString: "late train"), .delayed)
    }

    func testDepartureStatus_008() {
        XCTAssertEqual(DepartureStatus(fromString: ""), .scheduled)
    }

    func testDepartureStatus_009() {
        XCTAssertEqual(DepartureStatus(fromString: "S"), .onTime)
    }

    func testDepartureStatus_010() {
        XCTAssertEqual(DepartureStatus(fromString: "C"), .cancelled)
    }

    func testDepartureStatus_011() {
        XCTAssertEqual(DepartureStatus(fromString: "B"), .boarding)
    }

    func testDepartureStatus_012() {
        XCTAssertEqual(DepartureStatus(fromString: "E"), .early)
    }

    func testDepartureStatus_013() {
        XCTAssertEqual(DepartureStatus(fromString: "modified"), .onTime)
    }

    func testDepartureStatus_014() {
        XCTAssertEqual(DepartureStatus(fromString: "on-time"), .onTime)
    }

    func testDepartureStatus_015() {
        XCTAssertEqual(DepartureStatus(fromString: "DELAYED"), .delayed)
    }

    func testDepartureStatus_016() {
        XCTAssertEqual(DepartureStatus(fromString: "  departed  "), .departed)
    }

    func testDepartureStatus_017() {
        XCTAssertEqual(DepartureStatus(fromString: "random"), .scheduled)
    }

    func testDepartureStatus_018() {
        XCTAssertEqual(DepartureStatus(fromString: "slightly early"), .early)
    }

    func testDepartureStatus_019() {
        XCTAssertEqual(DepartureStatus(fromString: "running late"), .delayed)
    }

}
