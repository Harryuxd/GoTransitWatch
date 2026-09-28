import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class CommuteRouteAlignmentTests: XCTestCase {
    func testReturnCommuteReversalInAlignedDestination() {
        guard let brampton = GOStation.station(forStopCode: "BR") else {
            XCTFail("Brampton station should exist")
            return
        }

        // When origin auto-switches to Union, and destination was Union, preferredFallback (Brampton) must win
        let result = ShellRouteSearch.alignedDestination(
            from: .union,
            currentTo: .union,
            preferredFallback: brampton
        )
        XCTAssertEqual(result.stopCode, "BR", "Aligned destination should return previous origin (Brampton) on return commute")
    }

    func testFallbackStationFromUserHistory() {
        guard let brampton = GOStation.station(forStopCode: "BR") else {
            XCTFail("Brampton station should exist")
            return
        }

        let defaults = UserDefaults(suiteName: "CommuteRouteAlignmentTests_\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        settings.recentRouteKeys = ["BR|UN"]

        let match = ShellRouteSearch.fallbackStationFromUserHistory(for: .union, settings: settings)
        XCTAssertEqual(match?.stopCode, "BR", "Should find Brampton from recent route key BR|UN when departing Union")

        let reverseMatch = ShellRouteSearch.fallbackStationFromUserHistory(for: brampton, settings: settings)
        XCTAssertEqual(reverseMatch?.stopCode, "UN", "Should find Union from recent route key BR|UN when departing Brampton")
    }

    func testDefaultDestinationForUnionNeverDefaultsToExhibition() {
        let fallback = ShellRouteSearch.defaultDestinationForUnion(excludingStop: "UN")
        XCTAssertNotEqual(fallback.stopCode, "EX", "Default destination for Union should not be Exhibition")
        XCTAssertEqual(fallback.stopCode, "BR", "Default destination for Union should prioritize Brampton")
    }

    func testGoViewModelApplyNearestStationReversal() {
        guard let brampton = GOStation.station(forStopCode: "BR") else {
            XCTFail("Brampton station should exist")
            return
        }

        let defaults = UserDefaults(suiteName: "CommuteRouteAlignmentVMTests_\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        let vm = GoViewModel(settings: settings)

        // Simulate morning commute: Brampton -> Union
        vm.fromStation = brampton
        vm.toStation = .union

        // In the afternoon, user arrives at Union
        vm.applyNearestStation(.union, force: true)

        XCTAssertEqual(vm.fromStation.stopCode, "UN", "Origin should be Union")
        XCTAssertEqual(vm.toStation.stopCode, "BR", "Destination should reverse to Brampton")
    }

    func testGoViewModelSelectFromReversal() {
        guard let brampton = GOStation.station(forStopCode: "BR") else {
            XCTFail("Brampton station should exist")
            return
        }

        let defaults = UserDefaults(suiteName: "CommuteRouteAlignmentSelectFromTests_\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        let vm = GoViewModel(settings: settings)

        // Morning commute: Brampton -> Union
        vm.fromStation = brampton
        vm.toStation = .union

        // User manually taps FROM and selects Union (their destination)
        vm.selectFrom(.union)

        XCTAssertEqual(vm.fromStation.stopCode, "UN", "Origin should be Union")
        XCTAssertEqual(vm.toStation.stopCode, "BR", "Destination should automatically flip to Brampton")
    }

    func testGoViewModelSelectRouteAtomicity() {
        guard let brampton = GOStation.station(forStopCode: "BR") else {
            XCTFail("Brampton station should exist")
            return
        }

        let defaults = UserDefaults(suiteName: "CommuteRouteAlignmentAtomicTests_\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        let vm = GoViewModel(settings: settings)

        vm.selectRoute(from: .union, to: brampton)

        XCTAssertEqual(vm.fromStation.stopCode, "UN")
        XCTAssertEqual(vm.toStation.stopCode, "BR")
    }
}
