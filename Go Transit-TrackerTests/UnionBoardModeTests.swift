import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class UnionBoardModeTests: XCTestCase {
    func testOpensOnTrainsAndDoesNotStartArrivals() async {
        let model = makeModel()
        var loads = 0
        model.loadUnionBuses = {
            loads += 1
            return []
        }
        XCTAssertEqual(model.boardMode, .trains)
        XCTAssertEqual(model.boardDirection, .departures)
        await model.updateBoardMode(.trains)
        XCTAssertEqual(loads, 0)
        XCTAssertEqual(model.boardDirection, .departures)
    }

    func testBusSwitchKeepsTheTrainServiceDay() async {
        let model = makeModel()
        let day = Calendar.current.date(byAdding: .day, value: 3, to: Date())!
        model.selectedServiceDate = Calendar.current.startOfDay(for: day)
        model.loadUnionBuses = { return [sample] }
        await model.updateBoardMode(.buses)
        XCTAssertEqual(model.boardMode, .buses)
        XCTAssertEqual(model.boardDirection, .departures)
        XCTAssertTrue(Calendar.current.isDate(model.selectedServiceDate, inSameDayAs: day))
        XCTAssertEqual(model.busDepartures.map(\.lineCode), ["21"])
        XCTAssertNil(model.error)
    }

    func testFailedRefreshKeepsTheLastBusRows() async {
        let model = makeModel()
        var attempt = 0
        model.loadUnionBuses = {
            attempt += 1
            if attempt == 1 { return [sample] }
            throw UnionBusDeparturesError(statusCode: 403)
        }
        await model.updateBoardMode(.buses)
        await model.loadBusBoard(forceRefresh: true)
        XCTAssertEqual(model.busDepartures.map(\.tripNumber), ["21271"])
        XCTAssertNil(model.error)
        XCTAssertFalse(model.isLoading)
    }

    func testFirstBusLoadFailureShowsAnError() async {
        let model = makeModel()
        model.loadUnionBuses = { throw UnionBusDeparturesError(statusCode: 500) }
        await model.updateBoardMode(.buses)
        XCTAssertTrue(model.busDepartures.isEmpty)
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.isLoading)
    }

    func testUnionBoardCatalogHasSwitchAndZoneStrings() throws {
        let catalog = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Go Transit-Tracker/Resources/Localizable.xcstrings")
        let data = try Data(contentsOf: catalog)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let strings = json?["strings"] as? [String: Any]
        let keys = ["All routes", "Trains", "Buses", "Zone %@", "Gate %@", "No upcoming buses", "Trains or buses"]
        let locales = ["fr-CA", "zh-Hans", "zh-Hant", "pa", "es-MX", "hi"]
        for key in keys {
            let entry = strings?[key] as? [String: Any]
            XCTAssertNotNil(entry, key)
            let locs = entry?["localizations"] as? [String: Any] ?? [:]
            for locale in locales {
                XCTAssertNotNil(locs[locale], "\(key) missing \(locale)")
            }
        }
        let union = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("memory.md"))
        XCTAssertTrue(union.contains("**Trains/Buses** switch"))
        XCTAssertTrue(union.contains("unionDepartures"))
        XCTAssertTrue(union.contains("**Last updated:** 2026-12-01"))
    }

    func testRouteMenuUsesTheBusNumberMatcher() {
        let choices = UnionViewModel.busRouteChoices(from: [
            UnionBusDeparture(lineCode: "16", service: "Hamilton", tripNumber: "1", scheduledTime: "10:30", zone: "A", gate: nil),
            UnionBusDeparture(lineCode: "21", service: "Oakville", tripNumber: "2", scheduledTime: "09:55", zone: "D", gate: "13"),
            UnionBusDeparture(lineCode: "21A", service: "Oakville", tripNumber: "3", scheduledTime: "11:10", zone: nil, gate: nil)
        ])
        XCTAssertEqual(choices, ["16", "21"])
        let shown = ["16", "21", "21A"].filter { BusRouteFilterMenu.matches($0, filter: "21") }
        XCTAssertEqual(shown, ["21", "21A"])
    }

    private func makeModel() -> UnionViewModel {
        let defaults = UserDefaults(suiteName: "union-board-\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        settings.autoRefreshDepartures = false
        let model = UnionViewModel(
            service: GOTransitService(baseURL: "https://example.invalid", apiKey: "test"),
            settings: settings
        )
        model.attachBusTimetable = { rows in rows }
        return model
    }
}

private let sample = UnionBusDeparture(
    lineCode: "21",
    service: "Toronto/Oakville",
    tripNumber: "21271",
    scheduledTime: "09:55",
    zone: "D",
    gate: "13"
)
