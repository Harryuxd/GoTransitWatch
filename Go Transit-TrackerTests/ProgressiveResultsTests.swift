import XCTest
@testable import Go_Transit_Tracker

/// `publishPartial` is the one merge path for search sources: arrival order must
/// not change the board, overlapping trips appear once, and a superseded search
/// can't write to the board.
@MainActor
final class ProgressiveResultsTests: XCTestCase {
    private let base = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        .addingTimeInterval(8 * 3600)

    private func makeModel() -> GoViewModel {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "Progressive-\(UUID())")!)
        settings.autoRefreshDepartures = false
        let model = GoViewModel(settings: settings, persistsRouteSelection: false)
        model.selectedServiceDate = Calendar.current.startOfDay(for: base)
        return model
    }

    private func trip(_ number: String, minutes: Int, status: DepartureStatus = .scheduled,
                      platform: String? = nil) -> GoViewModel.GoTrip {
        let depart = base.addingTimeInterval(TimeInterval(minutes * 60))
        return GoViewModel.GoTrip(
            tripNumber: number, lineCode: "LW", lineName: "Lakeshore West",
            departDate: depart, arrivalDate: depart.addingTimeInterval(40 * 60), duration: "40 min",
            platform: platform, likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: status, statusDetail: nil, mode: .train, timelineStops: nil
        )
    }

    private func board(publishing batches: [(GoViewModel.TripSource, [GoViewModel.GoTrip])]) -> [String] {
        let model = makeModel()
        let request = UUID()
        model.beginPartialResults(Set(batches.map(\.0)), requestID: request)
        for (source, trips) in batches { model.publishPartial(trips, source: source, requestID: request) }
        return model.trips.map { "\($0.tripNumber ?? "-")@\(Int($0.departDate.timeIntervalSince(base) / 60))|\($0.platform ?? "-")" }
    }

    func testOverlappingSourcesOutOfOrderGiveOneSortedList() {
        let schedule: [GoViewModel.GoTrip] = [trip("1830", minutes: 30), trip("1800", minutes: 0), trip("1900", minutes: 60)]
        let live: [GoViewModel.GoTrip] = [trip("1830", minutes: 30, status: .onTime, platform: "4"), trip("1815", minutes: 15, status: .onTime)]

        let scheduleFirst = board(publishing: [(.journeyDay, schedule), (.live, live)])
        let liveFirst = board(publishing: [(.live, live), (.journeyDay, schedule)])

        XCTAssertEqual(scheduleFirst, liveFirst, "Arrival order doesn't change the board")
        XCTAssertEqual(scheduleFirst, ["1800@0|-", "1815@15|-", "1830@30|4", "1900@60|-"],
                       "One row per trip, sorted, with the live platform kept")
    }

    func testNowWindowAndDayWindowsDedupe() {
        let rows = board(publishing: [
            (.journeyDay, [trip("1900", minutes: 60), trip("1800", minutes: 0)]),
            (.journeyNow, [trip("1800", minutes: 0)]),
        ])
        XCTAssertEqual(rows, ["1800@0|-", "1900@60|-"])
    }

    func testStaleRequestCannotWriteTheBoard() {
        let model = makeModel()
        let old = UUID(), current = UUID()
        model.beginPartialResults([.journeyDay], requestID: old)
        model.beginPartialResults([.journeyDay, .live], requestID: current)
        model.publishPartial([trip("1800", minutes: 0)], source: .journeyDay, requestID: old)
        XCTAssertTrue(model.trips.isEmpty, "A superseded search's rows are dropped")
        XCTAssertTrue(model.isLoadingMore)
    }

    func testLoadingMoreUntilEverySourceAnswersOrFails() {
        let model = makeModel()
        let request = UUID()
        model.beginPartialResults([.live, .journeyDay, .raptor], requestID: request)
        model.publishPartial([trip("1815", minutes: 15, status: .onTime)], source: .live, requestID: request)
        XCTAssertEqual(model.trips.count, 1, "One live match shows at once")
        XCTAssertTrue(model.isLoadingMore)
        model.publishPartial([trip("1800", minutes: 0)], source: .journeyDay, requestID: request)
        XCTAssertTrue(model.isLoadingMore)
        model.failPartialSource(.raptor, requestID: request)
        XCTAssertFalse(model.isLoadingMore)
        XCTAssertEqual(model.failedSources, [.raptor])
        XCTAssertEqual(model.trips.map(\.tripNumber), ["1800", "1815"])
    }

    func testSavedDayShowsUntilTheFreshScheduleArrives() {
        let model = makeModel()
        let request = UUID()
        model.beginPartialResults([.saved, .journeyDay], requestID: request)
        model.publishPartial([trip("1700", minutes: -60)], source: .saved, requestID: request)
        XCTAssertEqual(model.trips.map(\.tripNumber), ["1700"])
        model.publishPartial([trip("1800", minutes: 0)], source: .journeyDay, requestID: request)
        XCTAssertEqual(model.trips.map(\.tripNumber), ["1800"], "The fresh schedule replaces the saved day")
    }
}
