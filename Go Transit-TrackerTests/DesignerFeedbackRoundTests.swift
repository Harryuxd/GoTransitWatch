import XCTest
@testable import Go_Transit_Tracker

/// Onboarding line selection, Direct trips only, and the offline report outbox.
@MainActor
final class DesignerFeedbackRoundTests: XCTestCase {

    // MARK: - Onboarding line selection

    private let lines: [String: Set<String>] = [
        "KI": ["BL", "WE", "ET", "MA", "KI"],
        "UP": ["BL", "WE"],
        "BR": ["DW", "BA"],
    ]

    func testLineStateIsNonePartialOrAll() {
        XCTAssertEqual(OnboardingLineSelection.state(of: lines["KI"]!, favourites: []), .none)
        XCTAssertEqual(OnboardingLineSelection.state(of: lines["KI"]!, favourites: ["BL"]), .partial)
        XCTAssertEqual(OnboardingLineSelection.state(of: lines["KI"]!, favourites: lines["KI"]!), .all)
    }

    func testPickingKitchenerCompletesUPExpress() {
        let picks = OnboardingLineSelection.toggling("KI", lineStations: lines, favourites: [])
        XCTAssertEqual(OnboardingLineSelection.state(of: lines["UP"]!, favourites: picks), .all)
        XCTAssertEqual(OnboardingLineSelection.state(of: lines["BR"]!, favourites: picks), .none)
    }

    func testPartialLineHeaderSelectsTheRest() {
        let picks = OnboardingLineSelection.toggling("KI", lineStations: lines, favourites: ["ET"])
        XCTAssertEqual(picks, lines["KI"]!)
    }

    func testClearingALineKeepsStopsAnotherFullLineServes() {
        let picks = OnboardingLineSelection.toggling("KI", lineStations: lines, favourites: lines["KI"]!)
        // UP is still fully picked through Bloor and Weston, so those stay.
        XCTAssertEqual(picks, ["BL", "WE"])
    }

    // MARK: - Direct trips only

    private func trip(legs: Int) -> GoViewModel.GoTrip {
        let depart = Date(timeIntervalSince1970: 1_800_000_000)
        let journeyLegs: [GoViewModel.JourneyLeg]? = legs > 1 ? (0..<legs).map { index in
            GoViewModel.JourneyLeg(mode: .train, lineCode: "KI", lineName: "Kitchener", tripNumber: "\(index)",
                boardStopCode: "S\(index)", boardStopName: "S\(index)", alightStopCode: "S\(index + 1)",
                alightStopName: "S\(index + 1)", departDate: depart.addingTimeInterval(Double(index) * 1800),
                arriveDate: depart.addingTimeInterval(Double(index) * 1800 + 1200))
        } : nil
        return GoViewModel.GoTrip(tripNumber: "T\(legs)", lineCode: "KI", lineName: "Kitchener",
            departDate: depart, arrivalDate: depart.addingTimeInterval(3600), duration: "1h", platform: nil,
            likelyPlatform: nil, likelyPlatformConfidence: nil, likelyPlatformSampleSize: nil,
            status: .scheduled, statusDetail: nil, mode: .train, timelineStops: nil, journeyLegs: journeyLegs)
    }

    func testDirectOnlyHidesTransfers() {
        let direct = trip(legs: 1), transfer = trip(legs: 2)
        XCTAssertTrue(ShellAddRouteModel.tripMatches(direct, mode: .both, directOnly: true))
        XCTAssertFalse(ShellAddRouteModel.tripMatches(transfer, mode: .both, directOnly: true))
        XCTAssertTrue(ShellAddRouteModel.tripMatches(transfer, mode: .both, directOnly: false))
    }

    // MARK: - Offline report outbox

    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataIssueOutboxTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func report(_ id: String, images: Bool = false) -> DataIssueReportClient.PreparedReport {
        let body = try! JSONSerialization.data(withJSONObject: ["reportID": id, "images": images ? ["abc"] : []])
        return .init(reportID: id, body: body, hasImages: images)
    }

    func testQueuedReportSendsOnceThenClears() async {
        var sent: [Data] = []
        let outbox = DataIssueOutbox(directory: directory) { body, _ in sent.append(body) }
        outbox.enqueue(report("a"))
        XCTAssertEqual(outbox.pendingCount, 1)
        await outbox.flush()
        await outbox.flush()
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(outbox.pendingCount, 0)
    }

    func testOfflineFlushKeepsReport() async {
        let outbox = DataIssueOutbox(directory: directory) { _, _ in throw URLError(.notConnectedToInternet) }
        outbox.enqueue(report("a"))
        await outbox.flush()
        XCTAssertEqual(outbox.pendingCount, 1)
    }

    func testRateLimitKeepsReport() async {
        let outbox = DataIssueOutbox(directory: directory) { _, _ in throw DataIssueReportClient.Failure.rateLimited }
        outbox.enqueue(report("a"))
        await outbox.flush()
        XCTAssertEqual(outbox.pendingCount, 1)
    }

    func testRejectedImagesRetryWithoutThem() async throws {
        var attempts: [(Data, Bool)] = []
        let outbox = DataIssueOutbox(directory: directory) { body, hasImages in
            attempts.append((body, hasImages))
            if hasImages { throw DataIssueReportClient.Failure.imagesRejected }
        }
        outbox.enqueue(report("a", images: true))
        await outbox.flush()
        XCTAssertEqual(attempts.count, 2)
        let retried = try JSONSerialization.jsonObject(with: attempts[1].0) as? [String: Any]
        XCTAssertEqual((retried?["images"] as? [Any])?.count, 0)
        XCTAssertEqual(outbox.pendingCount, 0)
    }

    func testOldReportsExpire() async {
        var sent = 0
        let later = Date().addingTimeInterval(DataIssueOutbox.maxAge + 60)
        let outbox = DataIssueOutbox(directory: directory, now: { later }) { _, _ in sent += 1 }
        outbox.enqueue(report("a"))
        await outbox.flush()
        XCTAssertEqual(sent, 0)
        XCTAssertEqual(outbox.pendingCount, 0)
    }
}

// MARK: - Past departure countdown

final class PastDepartureCountdownTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func lines(hoursAgo: Double) -> ShellListDepartureCountdown.Lines {
        ShellListDepartureCountdown.lines(until: now.addingTimeInterval(-hoursAgo * 3600), now: now)
    }

    func testUpTo48HoursStaysInHours() {
        XCTAssertEqual(lines(hoursAgo: 5).primary, "5h")
        XCTAssertEqual(lines(hoursAgo: 48).primary, "48h")
        XCTAssertEqual(lines(hoursAgo: 48).secondary, "AGO")
    }

    func testBeyond48HoursShowsDays() {
        XCTAssertEqual(lines(hoursAgo: 49).primary, "2")
        XCTAssertEqual(lines(hoursAgo: 49).secondary, "DAYS AGO")
        XCTAssertEqual(lines(hoursAgo: 163).primary, "6")
        XCTAssertEqual(lines(hoursAgo: 75).primary, "3")
    }
}
