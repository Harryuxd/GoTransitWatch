//
//  ServiceAlertPushPolicyTests.swift
//  Go Transit-TrackerTests
//

import XCTest
@testable import Go_Transit_Tracker

final class ServiceAlertPushPolicyTests: XCTestCase {
    private func alert(code: String, title: String, body: String, stopCode: String? = nil, trip: String? = nil) -> ServiceAlert {
        ServiceAlert(
            code: code,
            stops: stopCode.map { [AlertStop(name: nil, code: $0)] },
            trips: trip.map { [AlertTrip(number: $0)] },
            alertTitle: title,
            alertDescription: body
        )
    }

    func testSeedBaselines_doesNotMarkEligibleOnSamePass() {
        let alerts = [alert(code: "A1", title: "Delay", body: "15 min", stopCode: "UN")]
        var session = ServiceAlertPushPolicy.SessionState()
        ServiceAlertPushPolicy.seedBaselinesIfNeeded(matching: alerts, session: &session)
        let eligible = ServiceAlertPushPolicy.eligibleAlerts(matching: alerts, session: session)
        XCTAssertTrue(session.hasSeededBaselines)
        XCTAssertTrue(eligible.isEmpty)
    }

    func testEligible_whenFingerprintChangesAfterSeed() {
        let alerts = [alert(code: "A1", title: "Delay", body: "15 min", stopCode: "UN")]
        var session = ServiceAlertPushPolicy.SessionState()
        ServiceAlertPushPolicy.seedBaselinesIfNeeded(matching: alerts, session: &session)
        let updated = [alert(code: "A1", title: "Delay", body: "25 min", stopCode: "UN")]
        let eligible = ServiceAlertPushPolicy.eligibleAlerts(matching: updated, session: session)
        XCTAssertEqual(eligible.count, 1)
    }

    func testDigestPlan_groupsMultipleAlerts() {
        let alerts = [
            alert(code: "A1", title: "First", body: "One", stopCode: "UN"),
            alert(code: "A2", title: "Second", body: "Two", stopCode: "UN"),
        ]
        let plan = ServiceAlertPushPolicy.buildPushPlan(
            eligible: alerts,
            deliveryMode: .summary,
            tripNumber: "9120"
        )
        XCTAssertNotNil(plan)
        XCTAssertTrue(plan?.isDigest == true)
        XCTAssertEqual(plan?.alerts.count, 2)
        XCTAssertTrue(plan?.title.contains("2 service updates") == true)
    }

    func testTimeSensitive_onlyForTripCancellation() {
        let cancel = alert(code: "C1", title: "Trip 9120 cancelled", body: "Cancelled", trip: "9120")
        XCTAssertTrue(cancel.requiresTimeSensitivePush(tripNumber: "9120"))

        let delay = alert(code: "D1", title: "Union delay", body: "15 minutes", stopCode: "UN")
        XCTAssertFalse(delay.requiresTimeSensitivePush(tripNumber: "9120"))
    }

    func testRateLimit_blocksRepeatFingerprintWithinWindow() {
        let alerts = [alert(code: "A1", title: "Delay", body: "15 min", stopCode: "UN")]
        var session = ServiceAlertPushPolicy.SessionState()
        session.lastPushAt = Date()
        session.lastPushFingerprints = Set(alerts.map(\.pushContentFingerprint))
        XCTAssertTrue(
            ServiceAlertPushPolicy.shouldApplyRateLimit(
                eligible: alerts,
                session: session
            )
        )
    }
}
