import Combine
import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class AlertsPreparationTests: XCTestCase {
    func testFeedsPublishTogetherInNewestFirstOrder() async {
        let model = AlertsViewModel()
        let ready = expectation(description: "Both feeds sorted")
        let subscription = model.$sortedAlerts
            .filter { $0.map(\.id) == ["new", "old"] }
            .prefix(1)
            .sink { _ in ready.fulfill() }

        model.serviceAlerts = [ServiceAlert(code: "old", postedDateTime: "2026-09-20T12:00:00Z")]
        model.infoAlerts = [ServiceAlert(code: "new", postedDateTime: "2026-09-21T12:00:00Z")]
        await fulfillment(of: [ready], timeout: 10)
        withExtendedLifetime(subscription) {}
    }

    func testReplacementFeedWinsOverPendingPreparation() async {
        let model = AlertsViewModel()
        let ready = expectation(description: "Latest feed published")
        let subscription = model.$sortedAlerts
            .filter { $0.map(\.id) == ["replacement"] }
            .prefix(1)
            .sink { _ in ready.fulfill() }

        model.infoAlerts = []
        model.serviceAlerts = (0..<200).map { ServiceAlert(code: "old-\($0)") }
        await Task.yield()
        model.serviceAlerts = [ServiceAlert(code: "replacement")]
        await fulfillment(of: [ready], timeout: 10)
        XCTAssertEqual(model.sortedAlerts.map(\.id), ["replacement"])
        withExtendedLifetime(subscription) {}
    }
}
