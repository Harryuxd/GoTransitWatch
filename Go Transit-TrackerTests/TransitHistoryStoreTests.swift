import XCTest
@testable import Go_Transit_Tracker

final class TransitHistoryStoreTests: XCTestCase {
    /// Entries saved before the richer snapshot fields existed must still decode —
    /// the new fields should come back nil/false rather than throwing.
    func testCompletedTrackedTrip_decodesLegacyPayloadWithoutSnapshotFields() throws {
        let legacyJSON = """
        {
            "id": "trip-123",
            "routeLabel": "Union \u{2192} Pearson",
            "fromCode": "UN",
            "toCode": "PA",
            "lineCode": "UP",
            "lineName": "UP Express",
            "departureDate": 780000000,
            "arrivalDate": 780001800,
            "completedAt": 780002000,
            "distanceKilometres": 23.4
        }
        """
        let data = Data(legacyJSON.utf8)
        let decoded = try JSONDecoder().decode(CompletedTrackedTrip.self, from: data)

        XCTAssertEqual(decoded.id, "trip-123")
        XCTAssertNil(decoded.fromName)
        XCTAssertNil(decoded.toName)
        XCTAssertNil(decoded.tripNumber)
        XCTAssertNil(decoded.platformText)
        XCTAssertNil(decoded.statusLabel)
        XCTAssertNil(decoded.statusDetail)
        XCTAssertNil(decoded.mode)
        XCTAssertFalse(decoded.isExpress)
        XCTAssertNil(decoded.stopCodes)
    }

    /// Round-trips the richer snapshot fields a current save would include —
    /// this is the "last known details" Trip History reopens with.
    func testCompletedTrackedTrip_roundTripsSnapshotFields() throws {
        let entry = CompletedTrackedTrip(
            id: "trip-456",
            routeLabel: "Union \u{2192} Pearson",
            fromCode: "UN",
            toCode: "PA",
            lineCode: "UP",
            lineName: "UP Express",
            departureDate: Date(timeIntervalSince1970: 780000000),
            arrivalDate: Date(timeIntervalSince1970: 780001800),
            completedAt: Date(timeIntervalSince1970: 780002000),
            distanceKilometres: 23.4,
            fromName: "Union Station",
            toName: "Pearson Airport",
            tripNumber: "20260825-4028",
            platformText: ProFeatureGate.noPlatformInfoBadge,
            statusLabel: "Arrived",
            statusDetail: "5m late",
            mode: "train",
            isExpress: false,
            stopCodes: ["UN", "BL", "MD", "WE", "PA"]
        )

        let data = try JSONEncoder().encode(entry)
        let decoded = try JSONDecoder().decode(CompletedTrackedTrip.self, from: data)

        XCTAssertEqual(decoded, entry)
        XCTAssertEqual(decoded.platformText, ProFeatureGate.noPlatformInfoBadge)
        XCTAssertEqual(decoded.statusDetail, "5m late")
        XCTAssertEqual(decoded.stopCodes, ["UN", "BL", "MD", "WE", "PA"])
    }
}
