import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class TrackingRefreshCadenceTests: XCTestCase {
    func testFutureTripsUseSlowerPollingButEnterBoardingWindowOnTime() {
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(TrackingRefreshCadence.interval(departures: [now.addingTimeInterval(14_400)], now: now), 60)
        XCTAssertEqual(TrackingRefreshCadence.interval(departures: [now.addingTimeInterval(620)], now: now), 20)
        XCTAssertEqual(TrackingRefreshCadence.interval(departures: [now.addingTimeInterval(600)], now: now), 15)
        XCTAssertEqual(TrackingRefreshCadence.interval(departures: [now.addingTimeInterval(14_400), now.addingTimeInterval(-60)], now: now), 15)
        XCTAssertEqual(TrackingRefreshCadence.interval(departures: [], now: now), 15)
    }

    func testArrivalFingerprintTracksContentAndSystemTriggerPrecision() {
        typealias Fingerprint = TrackedTripNotificationManager.ArrivalWelcomeFingerprint
        let date = Date(timeIntervalSince1970: 1_000.1)
        let original = Fingerprint(title: "Welcome!", body: "Platform 3", fireDate: date)
        XCTAssertEqual(original, Fingerprint(title: "Welcome!", body: "Platform 3", fireDate: date.addingTimeInterval(0.2)))
        XCTAssertNotEqual(original, Fingerprint(title: "Welcome!", body: "Platform 4", fireDate: date))
        XCTAssertNotEqual(original, Fingerprint(title: "Welcome!", body: "Platform 3", fireDate: date.addingTimeInterval(60)))
    }
}
