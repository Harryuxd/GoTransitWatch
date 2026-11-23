import XCTest
@testable import Go_Transit_Tracker

final class PlatformCertaintyTests: XCTestCase {
    private func trip(likely: String?, confidence: Double?, platform: String? = nil) -> GoViewModel.GoTrip {
        GoViewModel.GoTrip(tripNumber: "3205", lineCode: "KI", lineName: nil, departDate: Date(), arrivalDate: Date().addingTimeInterval(600),
                           duration: "10 min", platform: platform, likelyPlatform: likely, likelyPlatformConfidence: confidence,
                           likelyPlatformSampleSize: confidence == nil ? nil : 6, status: .scheduled, statusDetail: nil, mode: .train,
                           timelineStops: nil)
    }
    private func raw(_ trip: GoViewModel.GoTrip) -> String? {
        ProFeatureGate.platformChipRawText(platform: trip.platform, likelyPlatform: trip.likelyPlatformToken, hasPlatformAccess: true)
    }

    func testTokensReadTheirOwnCertainty() {
        XCTAssertEqual(PlatformCertainty(token: "9"), .confirmed)
        XCTAssertEqual(PlatformCertainty(token: "Platform 9 · was 04"), .confirmed)
        XCTAssertEqual(PlatformCertainty(token: "Platform 9 · Scheduled"), .scheduled)
        XCTAssertEqual(PlatformCertainty(token: "9/10 · Likely"), .likely)
        XCTAssertEqual(PlatformCertainty(token: "Predicted platform 9"), .likely)
        XCTAssertEqual(PlatformCertainty.mark("9 · Likely", as: .scheduled), "9 · Likely")
    }

    func testOnlyATimetablePlatformIsScheduled() {
        XCTAssertEqual(raw(trip(likely: "9", confidence: nil)), "9 · Scheduled")
        XCTAssertEqual(raw(trip(likely: "9/10", confidence: 0.8)), "9/10 · Likely")
        XCTAssertEqual(raw(trip(likely: nil, confidence: nil, platform: "9")), "9")
        XCTAssertEqual(PlatformCertainty(token: StationDefaultPlatforms.defaultPlatform(fromStop: "BR", toStop: "UN", lineCode: "KI")), .likely)
    }

    func testAGuessSurvivesSavingATrip() {
        for (saved, expected) in [("9/10 · Likely", "9/10 · Likely"), ("9 · Scheduled", "9 · Scheduled"), ("9", "9")] {
            let payload = TripReminderPayload(id: "x", routeLabel: "UN → BE", fromCode: "UN", toCode: "BE", fromName: "Union", toName: "Bramalea",
                                              departureDate: Date(), arrivalDate: Date().addingTimeInterval(600), lineName: "Kitchener", lineCode: "KI",
                                              tripNumber: "3205", platformText: saved, statusLabel: "On Time", statusDetail: nil, mode: "train",
                                              stopCodes: ["UN", "BE"], isExpress: false)
            XCTAssertEqual(raw(ShellTripFactory.goTrip(from: payload)), expected)
        }
    }

    func testMarkersNeverReachTheNumber() {
        XCTAssertEqual(ShellPlatformChip.displayLabel("9/10 · Likely"), "Platform 9 | 10")
        XCTAssertEqual(ShellTripFactory.platformNumber(from: "Platform 9 · Likely"), "9")
        XCTAssertEqual(ScheduledPlatformFormatting.platformNumber(fromCorridorDefault: "2 · Likely"), "2")
        XCTAssertNotNil(TripService.normalizedPlatform("2 · Likely"))
        XCTAssertNil(TripService.normalizedPlatform("likely"))
    }

    func testTheMostCertainSourceWins() {
        XCTAssertEqual(ShellPlatformChip.preferredPlatform(live: nil, schedule: "5 · Scheduled", fallback: "9 · Likely"), "5 · Scheduled")
        XCTAssertEqual(ShellPlatformChip.preferredPlatform(live: "9 · Likely", schedule: "5 · Scheduled", fallback: "7"), "7")
    }

    func testConfirmationDropsTheGuessMarkerButNeverShrinksASharedPlatform() {
        XCTAssertEqual(LiveActivityTripUpdater.preferredPlatformText(existing: "Platform 9 · Likely", incoming: "9"), "Platform 9")
        XCTAssertEqual(LiveActivityTripUpdater.preferredPlatformText(existing: "Platform 9", incoming: "9 · Likely"), "Platform 9")
        XCTAssertEqual(LiveActivityTripUpdater.preferredPlatformText(existing: "Platform 9 & 10", incoming: "9"), "Platform 9 & 10")
        XCTAssertTrue(LiveActivityTripUpdater.samePlatforms("Platform 9 · Likely", "9"))
    }

    func testWidgetRowsFollowTheSameRule() {
        func item(platform: String?, predicted: String?) -> PlatformCertainty {
            WidgetDepartureItem(id: "x", tripNumber: "1", lineCode: "KI", lineName: "Kitchener", departDate: Date(), status: .scheduled, statusDetail: nil,
                                mode: .train, platform: platform, predictedPlatform: predicted, fareSummary: nil, isExpress: false, isLastTrainToday: false).platformCertainty
        }
        XCTAssertEqual(item(platform: "5", predicted: nil), .confirmed)
        XCTAssertEqual(item(platform: "5 · Scheduled", predicted: nil), .scheduled)
        XCTAssertEqual(item(platform: nil, predicted: "5 · Scheduled"), .scheduled)
        XCTAssertEqual(item(platform: nil, predicted: "5"), .likely)
    }
}
