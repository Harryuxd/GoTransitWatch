import XCTest
@testable import Go_Transit_Tracker

/// Coming back to Search re-applies the same route and day; that must keep the
/// loaded board instead of clearing it and loading again.
@MainActor
final class SearchReturnTests: XCTestCase {
    func testSameRouteAndDayKeepTheBoard() throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "SearchReturn-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(settings: settings, persistsRouteSelection: false)
        let ajax = try XCTUnwrap(GOStation.station(forStopCode: "AJ"))
        model.fromStation = .union
        model.toStation = ajax
        let depart = Date().addingTimeInterval(3600)
        model.trips = [GoViewModel.GoTrip(
            tripNumber: "9024", lineCode: "LE", lineName: "Lakeshore East", departDate: depart,
            arrivalDate: depart.addingTimeInterval(2940), duration: "49 min", platform: nil, likelyPlatform: nil,
            likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil, status: .scheduled, statusDetail: nil,
            mode: .train, timelineStops: nil
        )]
        model.isLoading = false

        model.setSelectedServiceDate(model.selectedServiceDate)
        model.selectRoute(from: .union, to: ajax)

        XCTAssertEqual(model.trips.map(\.tripNumber), ["9024"], "The board is kept")
        XCTAssertFalse(model.isLoading, "No skeleton or reload")
    }
}
