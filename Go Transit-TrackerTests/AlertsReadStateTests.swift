import Combine
import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class AlertsReadStateTests: XCTestCase {
    private let keys = ["alerts.readRevisions.v1", SharedDefaults.lastAlertsOpenedAtKey]
    private var saved: [String: Any] = [:]

    override func setUp() {
        for key in keys {
            saved[key] = SharedDefaults.userDefaults().object(forKey: key)
            SharedDefaults.userDefaults().removeObject(forKey: key)
        }
    }

    override func tearDown() {
        for key in keys {
            if let value = saved[key] { SharedDefaults.userDefaults().set(value, forKey: key) }
            else { SharedDefaults.userDefaults().removeObject(forKey: key) }
        }
        saved = [:]
    }

    func testOpeningInboxClearsFutureDatedAndUndatedAlertsAndPersistsReadState() async {
        let model = AlertsViewModel()
        let alerts = [ServiceAlert(code: "future", postedDateTime: "2099-10-16T12:00:00Z"),
                      ServiceAlert(code: "undated")]
        model.serviceAlerts = alerts
        model.infoAlerts = []
        let ready = expectation(description: "Feed sorted")
        let observer = model.$sortedAlerts.filter { Set($0.map(\.id)) == Set(alerts.map(\.id)) }
            .prefix(1).sink { _ in ready.fulfill() }
        await fulfillment(of: [ready], timeout: 5)
        XCTAssertEqual(model.unreadCount(), 2)
        XCTAssertEqual(model.unreadAlertCount, 2)
        let publication = expectation(description: "Settings badge observes read state")
        let changes = model.$unreadAlertCount.filter { $0 == 0 }.prefix(1).sink { _ in publication.fulfill() }
        model.markAlertsOpened()
        await fulfillment(of: [publication], timeout: 5)
        XCTAssertEqual(model.unreadCount(), 0)
        let relaunched = AlertsViewModel()
        XCTAssertTrue(alerts.allSatisfy { !relaunched.isUnread($0) })
        withExtendedLifetime((observer, changes)) {}
    }

    func testUpdatedRevisionBecomesUnreadEvenWithOldPostedTimestamp() {
        let model = AlertsViewModel()
        let original = ServiceAlert(code: "same", postedDateTime: "2020-01-01T12:00:00Z", alertTitle: "Original")
        model.serviceAlerts = [original]
        model.infoAlerts = []
        model.markAlertsOpened()
        XCTAssertFalse(model.isUnread(original))
        let updated = ServiceAlert(code: "same", postedDateTime: "2020-01-01T12:00:00Z", alertTitle: "Updated")
        XCTAssertTrue(model.isUnread(updated))
        model.serviceAlerts = [updated]
        model.markAlertsOpened()
        XCTAssertFalse(model.isUnread(updated))
    }
}
