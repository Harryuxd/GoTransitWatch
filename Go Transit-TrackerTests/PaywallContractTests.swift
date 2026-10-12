import XCTest
@testable import Go_Transit_Tracker

/// Locks the Free vs Pro entitlement contract so future refactors can't silently drop a gate.
final class PaywallContractTests: XCTestCase {

    // MARK: - Entitled features

    func testNewProFeaturesExist() {
        let cases = Set(EntitledFeature.allCases)
        XCTAssertTrue(cases.isSuperset(of: [
            .tripPlanner,
            .unionDepartures,
            .savedTrips,
            .datePicker,
            .appIcons,
            .autoStation,
            .fullSchedule,
        ]))
    }

    func testFreeSnapshotDeniesEveryProFeature() {
        let free = WidgetEntitlementSnapshot.free
        for feature in EntitledFeature.allCases {
            XCTAssertFalse(free.hasAccess(to: feature), "Free tier must not unlock \(feature)")
        }
    }

    func testProSnapshotGrantsEveryProFeature() {
        let pro = WidgetEntitlementSnapshot(
            isProActive: true,
            subscriptionState: .subscribed,
            trialState: .inactive,
            unlockedFeatures: Set(EntitledFeature.allCases),
            updatedAt: Date()
        )
        for feature in EntitledFeature.allCases {
            XCTAssertTrue(pro.hasAccess(to: feature), "Pro must unlock \(feature)")
        }
    }

    // MARK: - Paywall sources / deep links

    func testGatePurchaseSourcesRoundTripThroughDeepLink() {
        let sources: [PurchaseSource] = [
            .tripPlanner, .unionDepartures, .savedTrips,
            .datePicker, .appIcons, .autoStation, .fullSchedule,
        ]
        for source in sources {
            guard let url = SharedDefaults.paywallURL(source: source),
                  case let .paywall(decoded)? = SharedDefaults.deepLink(from: url) else {
                return XCTFail("Paywall deep link must round-trip for \(source)")
            }
            XCTAssertEqual(decoded, source)
        }
    }

    // MARK: - Free preview limit

    func testFreePreviewLimitIsTwo() {
        XCTAssertEqual(EntitlementManager.freeTripPreviewLimit, 2)
    }
}
