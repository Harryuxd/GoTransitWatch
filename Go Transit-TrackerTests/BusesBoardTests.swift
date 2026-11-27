import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class BusesBoardTests: XCTestCase {
    private func settings(_ suite: String) -> AppSettings {
        AppSettings(defaults: UserDefaults(suiteName: suite)!)
    }

    private func trip(_ number: String, at date: Date, mode: GoViewModel.ServiceMode,
                      legs: [GoViewModel.ServiceMode] = []) -> GoViewModel.GoTrip {
        GoViewModel.GoTrip(
            tripNumber: number, lineCode: mode == .bus ? "40" : "LW", lineName: nil,
            departDate: date, arrivalDate: date.addingTimeInterval(3600), duration: "1h",
            platform: nil, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .scheduled, statusDetail: nil, mode: mode, timelineStops: nil,
            journeyLegs: legs.isEmpty ? nil : legs.enumerated().map { index, legMode in
                GoViewModel.JourneyLeg(
                    mode: legMode, lineCode: nil, lineName: nil, tripNumber: "\(number)-\(index)",
                    boardStopCode: nil, boardStopName: nil, alightStopCode: nil, alightStopName: nil,
                    departDate: date, arriveDate: date
                )
            }
        )
    }

    func testBusPairSurvivesReloadAndLeavesTrainPairAlone() {
        let suite = "Buses-\(UUID())"
        let first = settings(suite)
        first.lastFromStopCode = "BR"
        first.lastToStopCode = "UN"
        first.lastBusFromStopCode = "00101"
        first.lastBusToStopCode = "02799"

        let second = settings(suite)
        XCTAssertEqual(second.lastBusFromStopCode, "00101")
        XCTAssertEqual(second.lastBusToStopCode, "02799")
        XCTAssertEqual(second.lastFromStopCode, "BR")
        XCTAssertEqual(second.lastToStopCode, "UN")

        second.lastBusToStopCode = nil
        XCTAssertNil(settings(suite).lastBusToStopCode)
    }

    func testBusesIgnoreTheFreeTripLimit() {
        let store = settings("Buses-\(UUID())")
        let trains = GoViewModel(settings: store, persistsRouteSelection: false)
        let buses = GoViewModel(settings: store, persistsRouteSelection: false, ignoresFreeTripLimit: true)
        XCTAssertEqual(trains.tripLimit(accountLimit: 2), 2)
        XCTAssertNil(trains.tripLimit(accountLimit: nil))
        XCTAssertNil(buses.tripLimit(accountLimit: 2))
    }

    func testBoardKeepsBusTripsInOrderAndDropsTrains() {
        let calendar = Calendar.current
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let later = noon.addingTimeInterval(7200)
        let soon = noon.addingTimeInterval(1800)
        let trips = [
            trip("late", at: later, mode: .bus),
            trip("train", at: soon, mode: .train),
            trip("mixed", at: soon, mode: .train, legs: [.train, .bus]),
            trip("gone", at: noon.addingTimeInterval(-1800), mode: .bus),
            trip("tomorrow", at: noon.addingTimeInterval(86_400), mode: .bus),
        ]
        XCTAssertEqual(ShellBusBoard.trips(trips, on: noon, now: noon).map(\.tripNumber), ["mixed", "late"])

        let tomorrow = noon.addingTimeInterval(86_400)
        XCTAssertEqual(ShellBusBoard.trips(trips, on: tomorrow, now: noon).map(\.tripNumber), ["tomorrow"])
    }

    func testMissingSavedStopIsEmpty() {
        XCTAssertNil(ShellBusBoard.savedStop(nil))
        XCTAssertNil(ShellBusBoard.savedStop("gone", resolve: { _ in nil }))
        XCTAssertEqual(ShellBusBoard.savedStop("UN", resolve: { _ in .union })?.stopCode, "UN")
    }

    func testPairEventHasNoAssociatedValues() {
        // An enum case with no payload can't carry a stop.
        XCTAssertTrue(Mirror(reflecting: AppAnalytics.Event.busPairChosen).children.isEmpty)
        XCTAssertEqual(AppAnalytics.Screen.buses.rawValue, "buses_screen")
        XCTAssertEqual(AppAnalytics.TripDetailSource.buses.rawValue, "buses")
    }

    func testOpeningUPExpressLandsOnRoutes() {
        let navigation = AppShellNavigationModel()
        navigation.presentBuses()
        XCTAssertTrue(navigation.isPresentingBusesTab)

        navigation.presentUPExpress()
        XCTAssertTrue(navigation.isPresentingSearchTab)
        XCTAssertFalse(navigation.isPresentingBusesTab)
        XCTAssertTrue(navigation.isShowingUPExpressInRoutes)
    }

    func testOpeningAGORouteLeavesUPExpress() {
        let navigation = AppShellNavigationModel()
        navigation.presentUPExpress()
        navigation.openRoute(fromCode: "BR", toCode: "UN", settings: settings("Buses-\(UUID())"))
        XCTAssertTrue(navigation.isPresentingSearchTab)
        XCTAssertFalse(navigation.isShowingUPExpressInRoutes)
    }
}
