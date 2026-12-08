import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class ServiceAlertsInboxFilterTests: XCTestCase {
    private let kitchener = ServiceAlert(code: "ki", lines: [AlertLine(code: "KI")], alertTitle: "Kitchener line adjustments")
    private let lakeshoreWest = ServiceAlert(code: "lw", lines: [AlertLine(code: "LW")], alertTitle: "Lakeshore West delays")
    private let actonElevator = ServiceAlert(code: "ac", stops: [AlertStop(name: "Acton GO", code: "AC")], alertTitle: "Elevator maintenance at Acton GO")
    private let unionStop = ServiceAlert(code: "un", stops: [AlertStop(name: "Union Station", code: "UN")], alertTitle: "Union concourse closure")

    private var all: [ServiceAlert] { [kitchener, lakeshoreWest, actonElevator, unionStop] }

    func testStorageRoundTripsEveryFilterAndRejectsJunk() {
        let filters: [ServiceAlertsInboxFilter] = [.all, .favourites, .line("LW"), .station("UN"), .route(from: "UN", to: "OA")]
        for filter in filters {
            XCTAssertEqual(ServiceAlertsInboxFilter(storageValue: filter.storageValue), filter)
        }
        XCTAssertEqual(ServiceAlertsInboxFilter(storageValue: "line:"), .all)
        XCTAssertEqual(ServiceAlertsInboxFilter(storageValue: "route:UN"), .all)
        XCTAssertEqual(ServiceAlertsInboxFilter(storageValue: "nonsense"), .all)
    }

    func testLineAndStationFiltersKeepOnlyMatchingAlerts() {
        let none = ServiceAlertFavourites()
        XCTAssertEqual(ServiceAlertsInboxFilter.all.filter(all, favourites: none).map(\.id), ["ki", "lw", "ac", "un"])
        XCTAssertEqual(ServiceAlertsInboxFilter.line("LW").filter(all, favourites: none).map(\.id), ["lw"])
        XCTAssertEqual(ServiceAlertsInboxFilter.station("AC").filter(all, favourites: none).map(\.id), ["ac"])
    }

    func testLineFilterIgnoresLinesOnlyNamedInTheText() {
        let oakvilleNotice = ServiceAlert(code: "oa", lines: [AlertLine(code: "LW")], stops: [AlertStop(name: "Oakville GO", code: "OA")],
            alertTitle: "Station improvements underway at Oakville GO",
            alertDescription: "Customers transferring from the Milton line should allow extra time.")
        let none = ServiceAlertFavourites()
        XCTAssertTrue(ServiceAlertsInboxFilter.line("MI").filter([oakvilleNotice], favourites: none).isEmpty)
        XCTAssertEqual(ServiceAlertsInboxFilter.line("LW").filter([oakvilleNotice], favourites: none).map(\.id), ["oa"])
        XCTAssertEqual(ServiceAlertsInboxFilter.lineOptions(for: [oakvilleNotice]).map(\.code), ["LW"])
        // GO's legacy GT code is the Kitchener line.
        let georgetown = ServiceAlert(code: "gt", lines: [AlertLine(code: "GT")], alertTitle: "Kitchener adjustments")
        XCTAssertEqual(ServiceAlertsInboxFilter.line("KI").filter([georgetown], favourites: none).map(\.id), ["gt"])
    }

    func testFavouritesMatchFollowedLinesAndStations() {
        let favourites = ServiceAlertFavourites(lineCodes: ["KI"], stationCodes: ["UN"])
        XCTAssertEqual(ServiceAlertsInboxFilter.favourites.filter(all, favourites: favourites).map(\.id), ["ki", "un"])
        XCTAssertTrue(ServiceAlertsInboxFilter.favourites.filter(all, favourites: ServiceAlertFavourites()).isEmpty)
    }

    func testFilteringSectionsDropsEmptySections() {
        let sections = [
            AlertsSection(id: "recent", title: "Recent", alerts: [kitchener, actonElevator]),
            AlertsSection(id: "earlier", title: "Earlier", alerts: [lakeshoreWest]),
        ]
        let filtered = ServiceAlertsInboxFilter.line("KI").filter(sections, favourites: ServiceAlertFavourites())
        XCTAssertEqual(filtered.map(\.id), ["recent"])
        XCTAssertEqual(filtered.first?.alerts.map(\.id), ["ki"])
    }

    func testLineOptionsComeFromCurrentAlertsInLineOrder() {
        XCTAssertEqual(ServiceAlertsInboxFilter.lineOptions(for: all).map(\.code), ["LW", "KI"])
    }

    func testStationOptionsPutFavouritesFirstThenSortByName() {
        let stations = [
            "AC": GOStation(stopCode: "AC", name: "Acton GO", latitude: 0, longitude: 0, lines: ["KI"]),
            "UN": GOStation(stopCode: "UN", name: "Union Station", latitude: 0, longitude: 0, lines: ["LW", "KI"]),
        ]
        let resolve: (String) -> GOStation? = { stations[$0] }
        XCTAssertEqual(ServiceAlertsInboxFilter.stationOptions(for: all, favouriteStationCodes: [], resolve: resolve).map(\.stopCode), ["AC", "UN"])
        XCTAssertEqual(ServiceAlertsInboxFilter.stationOptions(for: all, favouriteStationCodes: ["UN"], resolve: resolve).map(\.stopCode), ["UN", "AC"])
    }

    func testClosuresFollowTheLineFilter() {
        XCTAssertTrue(ServiceAlertsInboxFilter.line("LW").includesClosure(onLine: "LW", favourites: ServiceAlertFavourites()))
        XCTAssertFalse(ServiceAlertsInboxFilter.line("LW").includesClosure(onLine: "KI", favourites: ServiceAlertFavourites()))
        XCTAssertTrue(ServiceAlertsInboxFilter.favourites.includesClosure(onLine: "KI", favourites: ServiceAlertFavourites(lineCodes: ["KI"])))
    }
}
