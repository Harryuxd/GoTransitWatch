import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class StationDetailsAuditTests: XCTestCase {
    private func fixtures() throws -> [[String: Any]] {
        let data = try TestFixtures.data(named: "station_details_network_2026_12_03")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(root["stations"] as? [[String: Any]])
    }

    private func html(_ fixture: [String: Any]) throws -> Data {
        let json = try JSONSerialization.data(withJSONObject: XCTUnwrap(fixture["snapshot"]))
        return Data("<script id=\"__NEXT_DATA__\" type=\"application/json\">\(String(decoding: json, as: UTF8.self))</script>".utf8)
    }

    private let loadingShell = Data("<script id=\"__NEXT_DATA__\" type=\"application/json\">{\"props\":{\"pageProps\":{}},\"isFallback\":true}</script>".utf8)

    func testAllSeventyTwoLiveStationSourcesParseWithIdentityAddressAndEveryFacility() throws {
        let sources = try fixtures()
        XCTAssertEqual(sources.count, 72)
        XCTAssertEqual(Set(sources.compactMap { $0["code"] as? String }), Set(GOStation.bundled.map(\.stopCode) + UPStation.corridorOrder))
        for fixture in sources {
            let code = try XCTUnwrap(fixture["code"] as? String)
            let url = try XCTUnwrap(fixture["url"] as? String)
            let snapshot = try GOStationPageServiceActor.parseSnapshot(html: String(decoding: html(fixture), as: UTF8.self), stopCode: code, pageURL: url)
            XCTAssertEqual(snapshot.info?.code, code)
            XCTAssertEqual(snapshot.info?.address, fixture["expectedAddress"] as? String, code)
            XCTAssertEqual(Set(snapshot.facilityFlags.map(\.key)), Set(fixture["expectedFacilityKeys"] as? [String] ?? []), code)
            let chips = GOStopAmenitiesCatalog.mergedAmenityChips(stopCode: code, stationPage: snapshot)
            XCTAssertEqual(Set(chips.map(\.id)).count, chips.count, "Duplicate amenity IDs: \(code)")
            XCTAssertTrue(chips.allSatisfy { !$0.label.isEmpty }, code)
            if snapshot.facilityFlags.contains(where: { $0.key == "HasHeatedShelter" }) {
                XCTAssertTrue(chips.contains { $0.id == "go.HasHeatedShelter" }, "Lost heated-shelter detail: \(code)")
                XCTAssertFalse(chips.contains { $0.id == "gtfs.shelter" }, "Duplicate generic shelter: \(code)")
            }
        }
    }

    private func makeService(_ responses: [String: (Int, Data)]) -> (GOStationPageServiceActor, URLSession) {
        StationPageAuditURLProtocol.configure(responses)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StationPageAuditURLProtocol.self]
        let session = URLSession(configuration: config)
        return (GOStationPageServiceActor(session: session), session)
    }

    func testOshawaLoadingShellFallsBackToTheOfficialFacilitiesTab() async throws {
        let fixture = try XCTUnwrap(fixtures().first { $0["code"] as? String == "OS" })
        let main = "/en/find-a-station/os/station-details"
        let facilities = "/en/find-a-station/os/facilities-services-fare-sales"
        let (service, session) = makeService([main: (200, loadingShell), facilities: (200, try html(fixture))])
        defer { session.invalidateAndCancel() }
        let snapshot = try await service.fetchStationPage(stopCode: "OS")
        XCTAssertEqual(snapshot.info?.code, "OS")
        XCTAssertEqual(snapshot.facilityFlags.count, 13)
        XCTAssertTrue(snapshot.pageURL.hasSuffix(facilities))
        XCTAssertEqual(StationPageAuditURLProtocol.requestedPaths, [main, facilities])
    }

    func testForbiddenResponseDoesNotTriggerAnotherSourceRequest() async {
        let main = "/en/find-a-station/os/station-details"
        let (service, session) = makeService([main: (403, Data())])
        defer { session.invalidateAndCancel() }
        do {
            _ = try await service.fetchStationPage(stopCode: "OS")
            XCTFail("A forbidden source cannot become a successful station snapshot")
        } catch {
            XCTAssertEqual(StationPageAuditURLProtocol.requestedPaths, [main])
        }
    }

    func testFallbackCannotReturnAnotherStationsFacilities() async throws {
        let other = try XCTUnwrap(fixtures().first { $0["code"] as? String == "WR" })
        let (service, session) = makeService([
            "/en/find-a-station/os/station-details": (200, loadingShell),
            "/en/find-a-station/os/facilities-services-fare-sales": (200, try html(other)),
        ])
        defer { session.invalidateAndCancel() }
        do {
            _ = try await service.fetchStationPage(stopCode: "OS")
            XCTFail("Oshawa must never inherit West Harbour's facilities")
        } catch GOStationPageError.missingNextData {
            // Expected: both source responses failed identity/content validation.
        }
    }
}

private final class StationPageAuditURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated private static let lock = NSLock()
    nonisolated(unsafe) private static var responses: [String: (Int, Data)] = [:]
    nonisolated(unsafe) private static var paths: [String] = []

    nonisolated static func configure(_ values: [String: (Int, Data)]) {
        lock.withLock { responses = values; paths = [] }
    }

    nonisolated static var requestedPaths: [String] { lock.withLock { paths } }
    nonisolated override class func canInit(with request: URLRequest) -> Bool { true }
    nonisolated override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    nonisolated override func startLoading() {
        let url = request.url!
        let (status, data) = Self.lock.withLock {
            Self.paths.append(url.path)
            return Self.responses[url.path] ?? (404, Data())
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "text/html"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    nonisolated override func stopLoading() {}
}
