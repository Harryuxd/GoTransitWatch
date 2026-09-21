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

    func testDepartureStatus_trackingUnavailable() {
        XCTAssertEqual(DepartureStatus(fromString: "live tracking unavailable"), .trackingUnavailable)
        XCTAssertEqual(DepartureStatus(fromString: "tracking unavailable"), .trackingUnavailable)
        XCTAssertEqual(DepartureStatus(fromString: "unavailable"), .trackingUnavailable)
        XCTAssertEqual(DepartureStatus.trackingUnavailable.label, "Live tracking unavailable")
        XCTAssertEqual(DepartureStatus.trackingUnavailable.statusUnderTimeLabel(detail: nil), "Scheduled")
    }

    func testStationDefaultPlatforms_BramptonToUnion() {
        // Brampton GO to Union Station -> Platform 2 · Scheduled
        let platform = StationDefaultPlatforms.defaultPlatform(
            fromStop: "BR",
            toStop: "UN",
            lineCode: "KI"
        )
        XCTAssertEqual(platform, "2 · Scheduled")

        // Brampton GO away from Union (e.g. to Mount Pleasant) -> Platform 1 · Scheduled
        let westboundPlatform = StationDefaultPlatforms.defaultPlatform(
            fromStop: "BR",
            toStop: "MO",
            lineCode: "KI"
        )
        XCTAssertEqual(westboundPlatform, "1 · Scheduled")
    }

    func testStationDefaultPlatforms_DisplayLabelFormatting() {
        // Raw "2 · Scheduled" should produce "Platform 2 · Scheduled"
        XCTAssertEqual(ShellPlatformChip.displayLabel("2 · Scheduled"), "Platform 2 · Scheduled")

        // Already prefixed "Platform 2 · Scheduled" must never duplicate prefix
        XCTAssertEqual(ShellPlatformChip.displayLabel("Platform 2 · Scheduled"), "Platform 2 · Scheduled")

        // ProFeatureGate platform detail value
        let detail = ProFeatureGate.platformDetailValue(
            platform: "2 · Scheduled",
            likelyPlatform: nil,
            hasPlatformAccess: true
        )
        XCTAssertEqual(detail, "2 · Scheduled")
    }

    func testStationDefaultPlatforms_OtherStations() {
        // Port Credit to Union
        XCTAssertEqual(StationDefaultPlatforms.defaultPlatform(fromStop: "PO", toStop: "UN", lineCode: "LW"), "2 · Scheduled")
        // Exhibition to Union (Track 1 is eastbound)
        XCTAssertEqual(StationDefaultPlatforms.defaultPlatform(fromStop: "EX", toStop: "UN", lineCode: "LW"), "1 · Scheduled")
        // Exhibition away from Union (Track 2 is westbound)
        XCTAssertEqual(StationDefaultPlatforms.defaultPlatform(fromStop: "EX", toStop: "LO", lineCode: "LW"), "2 · Scheduled")
    }
}
