import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class ScheduleResumePolicyTests: XCTestCase {
    func testTodayFollowsClockAcrossMidnightButPickedDatesStaySelected() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        let before = calendar.date(from: DateComponents(year: 2026, month: 10, day: 7, hour: 23))!
        let after = calendar.date(from: DateComponents(year: 2026, month: 10, day: 8, hour: 7))!
        let today = calendar.startOfDay(for: before)
        XCTAssertEqual(ScheduleResumePolicy.serviceDate(selected: today, previouslyActiveAt: before, now: after, calendar: calendar), calendar.startOfDay(for: after))
        for offset in [-3, 3] {
            let picked = calendar.date(byAdding: .day, value: offset, to: today)!
            XCTAssertEqual(ScheduleResumePolicy.serviceDate(selected: picked, previouslyActiveAt: before, now: after, calendar: calendar), picked)
        }
    }

    func testEndedAndInvalidTripsCannotBeAddedButInProgressTripsCan() {
        let now = Date()
        XCTAssertFalse(ScheduleResumePolicy.canSave(departure: now.addingTimeInterval(-3600), arrival: now, now: now))
        XCTAssertFalse(ScheduleResumePolicy.canSave(departure: now.addingTimeInterval(3600), arrival: now.addingTimeInterval(60), now: now))
        XCTAssertTrue(ScheduleResumePolicy.canSave(departure: now.addingTimeInterval(-60), arrival: now.addingTimeInterval(3600), now: now))
        XCTAssertTrue(ScheduleResumePolicy.canSave(departure: now.addingTimeInterval(60), arrival: now.addingTimeInterval(3600), now: now))
    }

    func testResumeReloadsEvenWhenAutoRefreshDisabledAndPreservesOfflineTimestamp() async {
        let defaults = UserDefaults(suiteName: "ResumeTests-\(UUID())")!
        let settings = AppSettings(defaults: defaults)
        settings.autoRefreshDepartures = false
        let vm = GoViewModel(settings: settings, persistsRouteSelection: false, showsUpcomingDepartures: true)
        vm.fromStation = .union
        vm.toStation = GOStation.station(forStopCode: "BR")!
        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        vm.selectedServiceDate = yesterday
        let downloaded = now.addingTimeInterval(-3600)
        let key = TransitDataCache.tripsKey(from: "UN", to: "BR", serviceDate: now) + ".schedule"
        TransitDataCache.saveTrips(.init(trips: [], routeFare: nil, serviceDateNotice: nil,
            selectedServiceDate: now, savedAt: downloaded), key: key)
        NetworkMonitor.shared.debugSimulateOffline = true
        defer {
            NetworkMonitor.shared.debugSimulateOffline = false
            SharedDefaults.userDefaults().removeObject(forKey: key)
            vm.stopAutoRefresh()
        }
        await vm.refreshAfterResume(previouslyActiveAt: yesterday, now: now)
        XCTAssertTrue(Calendar.current.isDate(vm.selectedServiceDate, inSameDayAs: now))
        XCTAssertEqual(vm.offlineScheduleUpdatedAt, downloaded)
        XCTAssertTrue(vm.isShowingCachedData)
        XCTAssertNil(vm.error)
    }
}
