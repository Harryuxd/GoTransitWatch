import Combine
import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class AlertsPreparationTests: XCTestCase {
    func testFeedsPublishTogetherInNewestFirstOrder() async {
        let model = AlertsViewModel()
        let ready = expectation(description: "Both feeds sorted")
        let subscription = model.$sortedAlerts
            .filter { $0.map(\.id) == ["new", "old"] }
            .prefix(1)
            .sink { _ in ready.fulfill() }

        model.serviceAlerts = [ServiceAlert(code: "old", postedDateTime: "2026-09-20T12:00:00Z")]
        model.infoAlerts = [ServiceAlert(code: "new", postedDateTime: "2026-09-21T12:00:00Z")]
        await fulfillment(of: [ready], timeout: 10)
        withExtendedLifetime(subscription) {}
    }

    func testReplacementFeedWinsOverPendingPreparation() async {
        let model = AlertsViewModel()
        let ready = expectation(description: "Latest feed published")
        let subscription = model.$sortedAlerts
            .filter { $0.map(\.id) == ["replacement"] }
            .prefix(1)
            .sink { _ in ready.fulfill() }

        model.infoAlerts = []
        model.serviceAlerts = (0..<200).map { ServiceAlert(code: "old-\($0)") }
        await Task.yield()
        model.serviceAlerts = [ServiceAlert(code: "replacement")]
        await fulfillment(of: [ready], timeout: 10)
        XCTAssertEqual(model.sortedAlerts.map(\.id), ["replacement"])
        withExtendedLifetime(subscription) {}
    }

    func testGTLineCodeNormalizesToKitchener() {
        XCTAssertEqual(GOLine.find(code: "GT")?.code, "KI")
        XCTAssertEqual(GOLine.find(code: "gt")?.code, "KI")
        XCTAssertEqual(GOLine.find(code: "GT")?.name, "Kitchener")
        XCTAssertEqual(GOLine.match(text: "GT")?.code, "KI")
        XCTAssertEqual(GOLine.match(text: "Georgetown")?.code, "KI")
        XCTAssertEqual(GOLine.match(text: "Georgetown Line")?.code, "KI")

        let alertWithLines = ServiceAlert(
            code: "test-gt",
            lines: [AlertLine(code: "GT")]
        )
        XCTAssertEqual(alertWithLines.lines?.first?.code, "KI")
        XCTAssertEqual(alertWithLines.primaryLine?.code, "KI")
        XCTAssertEqual(alertWithLines.affectedChipLabels, ["Kitchener"])

        let alertWithAffectedLines = ServiceAlert(
            code: "test-gt-affected",
            affectedLines: "GT"
        )
        XCTAssertEqual(alertWithAffectedLines.primaryLine?.code, "KI")
        XCTAssertEqual(alertWithAffectedLines.affectedChipLabels, ["Kitchener"])
    }

    func testStationDetailFilterAlertsOnlyMatchesStationOrServedTrainLine() {
        let kitchenerLineAlert = ServiceAlert(
            code: "ki-br",
            lines: [AlertLine(code: "BR"), AlertLine(code: "KI")],
            alertTitle: "Kitchener and Barrie line service adjustments.",
            alertDescription: "Tonight, there are some late-evening service adjustments on the Kitchener line."
        )
        let actonStopAlert = ServiceAlert(
            code: "acton-stop",
            stops: [AlertStop(name: "Acton GO", code: "AC")],
            alertTitle: "Elevator maintenance at Acton GO"
        )
        let upExpressAlert = ServiceAlert(
            code: "up-alert",
            lines: [AlertLine(code: "UP")],
            alertTitle: "Tonight, there are some late-evening service adjustments.",
            alertDescription: "This weekend, GO buses replace UP Express trains due to planned construction."
        )
        let lakeshoreWestAlert = ServiceAlert(
            code: "lw-alert",
            lines: [AlertLine(code: "LW")],
            alertTitle: "Lakeshore West - Track speed reductions",
            alertDescription: "Ongoing track conditions between Confederation GO and Niagara Falls GO."
        )
        let lakeshoreEastAlert = ServiceAlert(
            code: "le-alert",
            lines: [AlertLine(code: "LE")],
            alertTitle: "Nov. 28-29: Service adjustments",
            alertDescription: "Looking for alternative options while track work is underway."
        )

        let filtered = StationDetailViewModel.filterAlerts(
            [kitchenerLineAlert, actonStopAlert, upExpressAlert, lakeshoreWestAlert, lakeshoreEastAlert],
            stopCode: "AC",
            stationName: "Acton GO",
            servedLines: ["KI"]
        )

        XCTAssertEqual(filtered.map(\.code), ["ki-br", "acton-stop"])
    }
}
