import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class StationAmenitySourceTests: XCTestCase {
    private func westHarbourHTML() throws -> String {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "west_harbour_station_page", withExtension: "json", subdirectory: "TestFixtures")
            ?? bundle.url(forResource: "west_harbour_station_page", withExtension: "json"))
        let json = try String(contentsOf: url, encoding: .utf8)
        return "<script id=\"__NEXT_DATA__\" type=\"application/json\">\(json)</script>"
    }

    func testCanonicalStationURLAvoidsTheEmptyLegacyAlias() {
        XCTAssertEqual(GOStationPageService.pageURL(stopCode: " WR ")?.absoluteString,
                       "https://www.gotransit.com/en/find-a-station/wr/station-details")
        XCTAssertNil(GOStationPageService.pageURL(stopCode: " "))
    }

    func testWestHarbourMergesElevenPublishedFacilitiesWithoutDuplicateBikeOrWashroomRows() throws {
        let snapshot = try GOStationPageServiceActor.parseSnapshot(html: westHarbourHTML(), stopCode: "WR", pageURL: GOStationPageService.pageURL(stopCode: "WR")!.absoluteString)
        XCTAssertEqual(snapshot.info?.code, "WR")
        XCTAssertEqual(snapshot.parkingLots.first?.spotCount, 46)
        XCTAssertEqual(snapshot.facilityFlags.count, 11)
        let chips = GOStopAmenitiesCatalog.mergedAmenityChips(stopCode: "WR", stationPage: snapshot)
        XCTAssertEqual(chips.count, 11)
        for key in ["HasElevator", "HasHeatedShelter", "HasWifi", "HasWaitingRoom", "HasReservedParking"] {
            XCTAssertTrue(chips.contains { $0.id == "go.\(key)" }, key)
        }
        XCTAssertEqual(chips.filter { $0.id == "gtfs.washroom" || $0.id == "go.HasPublicWashroom" }.count, 1)
        XCTAssertEqual(chips.filter { $0.id == "gtfs.bike_rack" || $0.id == "go.HasBikeRack" }.count, 1)
    }

    func testLoadingShellAndWrongStationCannotBecomeSuccessfulEmptySnapshots() throws {
        let html = "<script id=\"__NEXT_DATA__\" type=\"application/json\">{\"props\":{\"pageProps\":{}},\"isFallback\":true}</script>"
        XCTAssertThrowsError(try GOStationPageServiceActor.parseSnapshot(html: html, stopCode: "WR", pageURL: "https://www.gotransit.com"))
        XCTAssertThrowsError(try GOStationPageServiceActor.parseSnapshot(html: westHarbourHTML(), stopCode: "BR", pageURL: "https://www.gotransit.com"))
    }
}
