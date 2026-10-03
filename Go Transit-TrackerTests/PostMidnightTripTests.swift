import XCTest
@testable import Go_Transit_Tracker

final class PostMidnightTripTests: XCTestCase {
    private var torontoCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Toronto")!
        return cal
    }

    func testTransitDateParser24HourAPIString() {
        let raw = "2026-09-24 24:20:00"
        guard let date = TransitDateParser.parseAPIDateTime(raw) else {
            XCTFail("Failed to parse 24:20:00")
            return
        }

        let comps = torontoCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        XCTAssertEqual(comps.year, 2026)
        XCTAssertEqual(comps.month, 9)
        XCTAssertEqual(comps.day, 25, "Day must advance to Sep 25 for hour 24")
        XCTAssertEqual(comps.hour, 0, "Hour 24 must become hour 0 on next day")
        XCTAssertEqual(comps.minute, 20)
        XCTAssertEqual(comps.second, 0)
    }

    func testTransitDateParser25HourAPIString() {
        let raw = "2026-09-24 25:22:00"
        guard let date = TransitDateParser.parseAPIDateTime(raw) else {
            XCTFail("Failed to parse 25:22:00")
            return
        }

        let comps = torontoCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        XCTAssertEqual(comps.year, 2026)
        XCTAssertEqual(comps.month, 9)
        XCTAssertEqual(comps.day, 25, "Day must advance to Sep 25 for hour 25")
        XCTAssertEqual(comps.hour, 1, "Hour 25 must become hour 1 on next day")
        XCTAssertEqual(comps.minute, 22)
    }

    func testTransitTimeOnly24And25HourFormatting() {
        XCTAssertEqual("24:20".to12Hour(), "12:20 AM")
        XCTAssertEqual("25:22".to12Hour(), "1:22 AM")
        XCTAssertEqual("00:20".to12Hour(), "12:20 AM")
        XCTAssertEqual("23:50".to12Hour(), "11:50 PM")
    }

    func testTransitDateParserWithReferenceMidnightCrossing() {
        var baseComponents = DateComponents()
        baseComponents.year = 2026
        baseComponents.month = 9
        baseComponents.day = 24
        baseComponents.hour = 23
        baseComponents.minute = 50
        baseComponents.second = 0
        let departure = torontoCalendar.date(from: baseComponents)!

        // Arrival is 00:30 (crosses midnight without 24:xx notation)
        let arrival = TransitDateParser.parseTransitDateWithReference("00:30", reference: departure, isArrival: true)
        XCTAssertNotNil(arrival)
        XCTAssertGreaterThan(arrival!, departure, "Arrival at 00:30 must be after departure at 23:50")

        let comps = torontoCalendar.dateComponents([.day, .hour, .minute], from: arrival!)
        XCTAssertEqual(comps.day, 25)
        XCTAssertEqual(comps.hour, 0)
        XCTAssertEqual(comps.minute, 30)
    }

    func testReconcileCorridorTravelDatesFixes25HourSpan() {
        var depComps = DateComponents()
        depComps.year = 2026
        depComps.month = 10
        depComps.day = 2
        depComps.hour = 0
        depComps.minute = 8
        let departure = torontoCalendar.date(from: depComps)!

        var arrComps = DateComponents()
        arrComps.year = 2026
        arrComps.month = 10
        arrComps.day = 3
        arrComps.hour = 1
        arrComps.minute = 33
        let arrival = torontoCalendar.date(from: arrComps)!

        let minutes = TransitDateParser.corridorTravelMinutes(departure: departure, arrival: arrival)
        XCTAssertLessThanOrEqual(minutes, 6 * 60, "Corridor travel should not read as ~25h when only the calendar day slipped")
        XCTAssertGreaterThan(minutes, 60)
    }

    func testSanitizeArrivalDateGuaranteesArrivalAfterDeparture() {
        var depComps = DateComponents()
        depComps.year = 2026
        depComps.month = 9
        depComps.day = 25
        depComps.hour = 0
        depComps.minute = 20
        let departure = torontoCalendar.date(from: depComps)!

        // Corrupted arrival: 11:52 PM yesterday
        var arrComps = DateComponents()
        arrComps.year = 2026
        arrComps.month = 9
        arrComps.day = 24
        arrComps.hour = 23
        arrComps.minute = 52
        let corruptedArrival = torontoCalendar.date(from: arrComps)!

        let sanitized = TransitDateParser.sanitizeArrivalDate(departureDate: departure, arrivalDate: corruptedArrival)
        XCTAssertGreaterThan(sanitized, departure, "Sanitized arrival must be strictly after departure")
    }

    func testTripReminderPayloadSanitizesArrival() {
        let departure = Date()
        let corruptedArrival = departure.addingTimeInterval(-1800) // 30 min in past

        let payload = TripReminderPayload(
            id: "test",
            routeLabel: "Union → Oshawa",
            fromCode: "UN",
            toCode: "OS",
            fromName: "Union",
            toName: "Oshawa",
            departureDate: departure,
            arrivalDate: corruptedArrival,
            lineName: "Lakeshore East",
            lineCode: "LE",
            tripNumber: "9140",
            platformText: "8",
            statusLabel: "On Time",
            statusDetail: nil,
            mode: "train"
        )

        XCTAssertGreaterThan(payload.arrivalDate, payload.departureDate, "Payload arrival must be strictly after departure")
    }

    func testContentStateSanitizesArrival() {
        let departure = Date()
        let corruptedArrival = departure.addingTimeInterval(-1800)

        let state = TripReminderActivityAttributes.ContentState(
            kind: .tracking,
            routeLabel: "Union → Oshawa",
            departureDate: departure,
            arrivalDate: corruptedArrival,
            lineName: "Lakeshore East",
            lineCode: "LE",
            statusLabel: "On Time",
            statusDetail: nil,
            fromPlatformText: "8",
            toPlatformText: nil,
            isInMotion: false,
            atStationCode: "UN",
            atStationName: "Union Station"
        )

        XCTAssertGreaterThan(state.arrivalDate, state.departureDate, "ContentState arrival must be strictly after departure")
    }

    func testGoTripMergedWithScheduledMetadataNeverInvertsArrival() {
        var depComps = DateComponents()
        depComps.year = 2026
        depComps.month = 9
        depComps.day = 25
        depComps.hour = 0
        depComps.minute = 20
        let liveDepart = torontoCalendar.date(from: depComps)!
        let liveArrive = liveDepart.addingTimeInterval(3600)

        let liveTrip = GoViewModel.GoTrip(
            tripNumber: "9140",
            lineCode: "LE",
            lineName: "Lakeshore East",
            departDate: liveDepart,
            arrivalDate: liveArrive,
            duration: "1h 00m",
            platform: "8",
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: .scheduled,
            statusDetail: nil,
            mode: .train,
            timelineStops: nil,
            isExpress: false
        )

        // Scheduled trip matched to a 22:50 -> 23:52 trip from earlier in the night
        var schedDepComps = DateComponents()
        schedDepComps.year = 2026
        schedDepComps.month = 9
        schedDepComps.day = 24
        schedDepComps.hour = 22
        schedDepComps.minute = 50
        let schedDepart = torontoCalendar.date(from: schedDepComps)!

        var schedArrComps = DateComponents()
        schedArrComps.year = 2026
        schedArrComps.month = 9
        schedArrComps.day = 24
        schedArrComps.hour = 23
        schedArrComps.minute = 52
        let schedArrive = torontoCalendar.date(from: schedArrComps)!

        let scheduledMismatch = GoViewModel.GoTrip(
            tripNumber: "9336",
            lineCode: "LE",
            lineName: "Lakeshore East",
            departDate: schedDepart,
            arrivalDate: schedArrive,
            duration: "1h 02m",
            platform: nil,
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: .scheduled,
            statusDetail: nil,
            mode: .train,
            timelineStops: nil,
            isExpress: false
        )

        let merged = liveTrip.mergedWithScheduledMetadata(scheduledMismatch)
        XCTAssertGreaterThan(merged.arrivalDate, merged.departDate, "Merged trip arrival must be strictly after departDate")
    }
}
