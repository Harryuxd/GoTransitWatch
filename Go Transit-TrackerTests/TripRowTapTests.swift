import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class TripRowTapTests: XCTestCase {
    func testTappingTripOpensDetailsWithoutSavingOrChangingTabs() {
        for mode in [GoViewModel.ServiceMode.train, .bus] {
            let navigation = AppShellNavigationModel()
            navigation.presentSearch()
            let now = Date()
            let trip = GoViewModel.GoTrip(tripNumber: "tap-fixture-\(mode)", lineCode: "KI", lineName: "Kitchener",
                departDate: now.addingTimeInterval(3600), arrivalDate: now.addingTimeInterval(7200), duration: "1h",
                platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
                status: .scheduled, statusDetail: nil, mode: mode, timelineStops: nil)
            let savedIDs = TrainTrackingManager.shared.savedTrips.map(\.id)
            ShellScheduleRowActions.handleRowTap(trip: trip, from: .union, to: .station(forStopCode: "KI")!,
                navigation: navigation, entitlementManager: .shared, settings: .shared, source: .routes)
            XCTAssertEqual(TrainTrackingManager.shared.savedTrips.map(\.id), savedIDs)
            XCTAssertTrue(navigation.isPresentingSearchTab)
            XCTAssertNil(navigation.myTrainsAddedNotice)
            guard case let .tripDetail(selection)? = navigation.shellOverlays.last else {
                XCTFail("Tapping a row must open trip details"); continue
            }
            XCTAssertEqual(selection.trip.id, trip.id)
        }
    }
}
