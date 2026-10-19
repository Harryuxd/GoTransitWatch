import XCTest
@testable import Go_Transit_Tracker

final class WatchSyncPayloadTests: XCTestCase {
    private func makePayload() -> WatchSyncPayload {
        WatchSyncPayload(
            savedTrips: [],
            favoriteRouteKeys: ["UN|KI", "UN|BR|extra", "KI|KI"],
            recentRouteKeys: ["UN|KI", "BR|UN"],
            lastFromStopCode: "KI",
            lastToStopCode: "UN",
            timeFormatRaw: "twentyFourHour",
            entitlement: .free
        )
    }

    func testContextRoundTrip() throws {
        let payload = makePayload()
        let context = try payload.encodedContext()
        XCTAssertEqual(WatchSyncPayload.decode(context: context), payload)
    }

    func testDecodeIgnoresForeignContext() {
        XCTAssertNil(WatchSyncPayload.decode(context: ["something": "else"]))
    }

    func testRoutePairsAreOrderedDeduplicatedAndValid() {
        let pairs = makePayload().routeCodePairs.map { "\($0.from)|\($0.to)" }
        // Last-used first, then favourites, then recents; duplicates and same-station routes dropped.
        XCTAssertEqual(pairs, ["KI|UN", "UN|KI", "UN|BR", "BR|UN"])
    }
}
