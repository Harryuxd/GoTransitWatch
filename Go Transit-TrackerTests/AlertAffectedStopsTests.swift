import XCTest
@testable import Go_Transit_Tracker

final class AlertAffectedStopsTests: XCTestCase {
    func testStopCodesResolveToStationNames() {
        let alert = ServiceAlert(code: "ki-west", lines: [AlertLine(code: "KI")],
            stops: [AlertStop(name: nil, code: "KI"), AlertStop(name: "SF", code: "SF"), AlertStop(name: nil, code: "AC")],
            alertTitle: "Kitchener line service west of Georgetown")
        XCTAssertEqual(alert.affectedStopNames, ["Kitchener GO", "Stratford GO", "Acton GO"])
    }

    func testStationNamedAfterTheLineIsNotASecondChip() {
        let alert = ServiceAlert(code: "ki", lines: [AlertLine(code: "KI")],
            stops: [AlertStop(name: "Kitchener GO", code: "KI"), AlertStop(name: nil, code: "AC")],
            alertTitle: "Elevator unavailable")
        XCTAssertEqual(alert.affectedChipLabels, ["Kitchener", "Acton GO"])
        XCTAssertEqual(alert.affectedStopNames, ["Kitchener GO", "Acton GO"], "the detail sheet still lists the stop")
    }

    func testStationChipStaysWhenNoLineIsTagged() {
        let alert = ServiceAlert(code: "station", stops: [AlertStop(name: nil, code: "KI")], alertTitle: "Station notice")
        XCTAssertEqual(alert.affectedChipLabels, ["Kitchener GO"])
    }
}
