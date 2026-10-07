import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class TripShareLinkTests: XCTestCase {
    private func link(_ query: String = "") -> URL {
        URL(string: "https://gotrainwatch.ca/trip?v=1&from=UN&to=OA&depart=1790025300&arrive=1790027820&mode=bus&trip=1234&line=LW" + query)!
    }

    func testSharedLinkPreservesDepartureAndModeWithoutPlatform() throws {
        let pending = try XCTUnwrap(TripShareLink.pendingTrip(from: link()))
        XCTAssertEqual(pending.fromCode, "UN")
        XCTAssertEqual(pending.toCode, "OA")
        XCTAssertEqual(pending.departDate.timeIntervalSince1970, 1790025300)
        XCTAssertEqual(pending.tripNumber, "1234")
        XCTAssertEqual(pending.serviceMode, "bus")
        XCTAssertNil(pending.platformText)
    }

    func testGeneratedLinkRoundTripsAndDoesNotSharePlatform() throws {
        let from = GOStation.bundled.first { $0.stopCode == "UN" }!
        let to = GOStation.bundled.first { $0.stopCode == "OA" }!
        let pending = try XCTUnwrap(TripShareLink.pendingTrip(from: link()))
        let selection = PendingTripDeepLinkPresentation.tripDetailSelection(from: pending, fromStation: from, toStation: to)
        let shared = TripShareLink.url(from: from, to: to, trip: selection.trip, depart: pending.departDate, arrive: pending.arrivalDate)
        let decoded = try XCTUnwrap(TripShareLink.pendingTrip(from: shared))
        XCTAssertEqual(decoded, pending)
        XCTAssertTrue(decoded.isSharedTrip)
        XCTAssertEqual(selection.trip.status, .trackingUnavailable)
        XCTAssertEqual(selection.trip.mode, .bus)
        XCTAssertFalse(shared.absoluteString.contains("platform="))
    }

    func testLegacyVercelHostStillDecodes() {
        let legacy = link().absoluteString.replacingOccurrences(of: "https://gotrainwatch.ca", with: "https://legal-site-azure.vercel.app")
        XCTAssertNotNil(TripShareLink.pendingTrip(from: URL(string: legacy)!))
    }

    func testRejectsDuplicateFieldsAndUntrustedHosts() {
        XCTAssertNil(TripShareLink.pendingTrip(from: link("&from=KI")))
        for replacement in ["https://evil.example/trip", "http://gotrainwatch.ca/trip", "https://gotrainwatch.ca/other"] {
            let raw = link().absoluteString.replacingOccurrences(of: "https://gotrainwatch.ca/trip", with: replacement)
            XCTAssertNil(TripShareLink.pendingTrip(from: URL(string: raw)!))
        }
    }

    func testRejectsInvalidDatesVersionAndMode() {
        for (old, new) in [("v=1", "v=2"), ("depart=1790025300", "depart=nan"), ("depart=1790025300", "depart=inf"), ("arrive=1790027820", "arrive=1790025200"), ("mode=bus", "mode=plane")] {
            XCTAssertNil(TripShareLink.pendingTrip(from: URL(string: link().absoluteString.replacingOccurrences(of: old, with: new))!))
        }
    }

    func testBrowserOpenButtonUsesSameValidatedPayload() {
        for scheme in ["gotransitwatch", "gotransittracker"] {
            let custom = URL(string: link().absoluteString.replacingOccurrences(of: "https://gotrainwatch.ca/trip", with: "\(scheme)://shared-trip"))!
            XCTAssertEqual(TripShareLink.pendingTrip(from: custom), TripShareLink.pendingTrip(from: link()))
        }
        let unknown = URL(string: link().absoluteString.replacingOccurrences(of: "https://gotrainwatch.ca/trip", with: "unknown://shared-trip"))!
        XCTAssertNil(TripShareLink.pendingTrip(from: unknown))
    }

    func testExistingWidgetLinksStillDecode() {
        let url = SharedDefaults.tripDetailURL(from: "UN", to: "OA", tripNumber: "1234", departDate: Date(timeIntervalSince1970: 1790025300), arrivalDate: Date(timeIntervalSince1970: 1790027820), lineCode: "LW", lineName: "Lakeshore West", platformText: "7")!
        XCTAssertEqual(url.scheme, "gotransitwatch")
        for scheme in ["gotransitwatch", "gotransittracker"] {
            let compatibleURL = URL(string: url.absoluteString.replacingOccurrences(of: "gotransitwatch://", with: "\(scheme)://"))!
            guard case .trip(_, _, let number, _, _, _, _, let platform) = SharedDefaults.deepLink(from: compatibleURL) else { return XCTFail("Trip link did not decode for \(scheme)") }
            XCTAssertEqual(number, "1234")
            XCTAssertEqual(platform, "7")
        }
    }
}
