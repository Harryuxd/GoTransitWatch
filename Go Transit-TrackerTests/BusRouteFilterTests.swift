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

    @MainActor func testCircleInkAndDepartureTimeContrastInBothAppearances() {
        let routes = ["11", "21", "29", "31E", "35", "40", "52", "61", "65", "70", "90", "999"]
        for appearance in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: appearance)
            for route in routes {
                let fill = UIColor(BusRouteTint.circleFill(route)).resolvedColor(with: traits)
                let ink = UIColor(BusRouteTint.circleInk(route)).resolvedColor(with: traits)
                XCTAssertGreaterThanOrEqual(BusRouteTint.contrast(fill, ink), 4.5, route)
            }
            let sheet = UIColor(ShellTheme.sheetBackground).resolvedColor(with: traits)
            let time = UIColor(ShellTheme.onTime).resolvedColor(with: traits)
            XCTAssertGreaterThanOrEqual(BusRouteTint.contrast(sheet, time), 4.5)
        }
    }

    @MainActor func testRouteMenuGroupsVariantsAndSortsByNumber() {
        let routes = ["40", "21E", "21A", "21", "9"].map { ShellRouteEntry(code: $0, name: "Name \($0)", kind: .bus, directions: []) }
        XCTAssertEqual(BusRouteFilterMenu.options(from: routes).map(\.code), ["9", "21", "40"])
        XCTAssertTrue(BusRouteFilterMenu.matches("21E", filter: "21"))
        XCTAssertFalse(BusRouteFilterMenu.matches("210", filter: "21"))
        XCTAssertTrue(BusRouteFilterMenu.matches(nil, filter: nil))
    }

    @MainActor func testBusOnlySearchExcludesTrainLines() {
        let catalog = ShellRouteCatalog.shared
        XCTAssertEqual(catalog.search(query: "KI", limit: 1).first?.kind, .train)
        XCTAssertTrue(catalog.search(query: "KI", limit: 10, kind: .bus).allSatisfy { $0.kind == .bus })
    }

    /// Curb stops have no gate, zone or bay: no placeholder or Pro chip, only a real posted label.
    @MainActor func testCurbStopsGetNoGatePlaceholder() {
        XCTAssertNil(ShellPlatformChip.busChipText(ProFeatureGate.lockedPlatformBadge, stopCode: "02483"))
        XCTAssertNil(ShellPlatformChip.busChipText(nil, stopCode: "02483"))
        XCTAssertEqual(ShellPlatformChip.busChipText("Gate 4", stopCode: "02483"), "Gate 4")
        XCTAssertEqual(ShellPlatformChip.busChipText(ProFeatureGate.lockedPlatformBadge, stopCode: "UN"), ProFeatureGate.lockedPlatformBadge)
        XCTAssertEqual(ShellPlatformChip.busChipText("Zone D", stopCode: "SQ"), "Zone D")
    }
}
