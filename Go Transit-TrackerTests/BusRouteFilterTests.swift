import XCTest
import SwiftUI
@testable import Go_Transit_Tracker

final class BusRouteFilterTests: XCTestCase {
    @MainActor func testTextOnEveryRouteColourIsReadable() {
        for route in ["11", "21", "30", "40", "90", "999"] {
            let fill = UIColor(hex: GOBusRouteColor.fillHex(for: route))
            let text: UIColor = BusRouteTint.onFill(route) == .white ? .white : .black
            XCTAssertGreaterThanOrEqual(BusRouteTint.contrast(fill, text), 4.5, route)
        }
    }

    @MainActor func testRouteMenuGroupsVariantsAndSortsByNumber() {
        let routes = ["40", "21E", "21A", "21", "9"].map { ShellRouteEntry(code: $0, name: "Name \($0)", kind: .bus, directions: []) }
        XCTAssertEqual(BusRouteFilterMenu.options(from: routes).map(\.code), ["9", "21", "40"])
        XCTAssertTrue(BusRouteFilterMenu.matches("21E", filter: "21"))
        XCTAssertFalse(BusRouteFilterMenu.matches("210", filter: "21"))
        XCTAssertTrue(BusRouteFilterMenu.matches(nil, filter: nil))
    }
}
