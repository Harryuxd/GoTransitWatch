import XCTest
import CoreLocation
@testable import Go_Transit_Tracker

@MainActor
final class ArrivalWelcomeNotificationTests: XCTestCase {

    func testTrainWithCoordinatesBeyondThresholdDoesNotTriggerEvenIfWithinThreeMinutes() {
        guard let union = GOStation.station(forStopCode: "UN") else {
            XCTFail("Missing Union in station catalog")
            return
        }

        let now = Date()
        let arrivalInTwoMinutes = now.addingTimeInterval(120)

        // 5 km north of Union
        let farLatitude = union.latitude + 0.045
        let farLongitude = union.longitude

        let result = TrackedTripNotificationManager.shouldTriggerArrivalWelcome(
            hasNotifiedArrivedDestination: false,
            hasDepartedOrPassedTime: true,
            trainLatitude: farLatitude,
            trainLongitude: farLongitude,
            toCode: "UN",
            atStationCode: nil,
            statusLabel: "In Transit",
            lastPassedIndex: 3,
            stopCodesCount: 7,
            arrivalDate: arrivalInTwoMinutes,
            now: now
        )

        XCTAssertFalse(result.shouldTrigger, "Train 5 km away should NOT trigger Welcome notification, even if clock is 2m before arrival")
    }

    func testTrainWithCoordinatesWithin1_5KmTriggersArriving() {
        guard let union = GOStation.station(forStopCode: "UN") else {
            XCTFail("Missing Union in station catalog")
            return
        }

        let now = Date()
        let arrivalInTwoMinutes = now.addingTimeInterval(120)

        // ~800 meters from Union
        let closeLatitude = union.latitude + 0.007
        let closeLongitude = union.longitude

        let result = TrackedTripNotificationManager.shouldTriggerArrivalWelcome(
            hasNotifiedArrivedDestination: false,
            hasDepartedOrPassedTime: true,
            trainLatitude: closeLatitude,
            trainLongitude: closeLongitude,
            toCode: "UN",
            atStationCode: nil,
            statusLabel: "In Transit",
            lastPassedIndex: 5,
            stopCodesCount: 7,
            arrivalDate: arrivalInTwoMinutes,
            now: now
        )

        XCTAssertTrue(result.shouldTrigger, "Train within 1.5 km of destination should trigger")
        XCTAssertFalse(result.isAlreadyArrived, "Train rolling within 1.5 km should say Arriving, not Arrived")
    }

    func testTrainAtDestinationStationTriggersArrived() {
        guard let union = GOStation.station(forStopCode: "UN") else {
            XCTFail("Missing Union in station catalog")
            return
        }

        let now = Date()

        let result = TrackedTripNotificationManager.shouldTriggerArrivalWelcome(
            hasNotifiedArrivedDestination: false,
            hasDepartedOrPassedTime: true,
            trainLatitude: union.latitude,
            trainLongitude: union.longitude,
            toCode: "UN",
            atStationCode: "UN",
            statusLabel: "Arrived",
            lastPassedIndex: 6,
            stopCodesCount: 7,
            arrivalDate: now,
            now: now
        )

        XCTAssertTrue(result.shouldTrigger)
        XCTAssertTrue(result.isAlreadyArrived, "Train at station should indicate Arrived")
    }

    func testTrainWithoutCoordinatesFallsBackToScheduledArrival() {
        let now = Date()
        let arrivalInTwoMinutes = now.addingTimeInterval(120)

        let result = TrackedTripNotificationManager.shouldTriggerArrivalWelcome(
            hasNotifiedArrivedDestination: false,
            hasDepartedOrPassedTime: true,
            trainLatitude: nil,
            trainLongitude: nil,
            toCode: "UN",
            atStationCode: nil,
            statusLabel: "In Transit",
            lastPassedIndex: 5,
            stopCodesCount: 7,
            arrivalDate: arrivalInTwoMinutes,
            now: now
        )

        XCTAssertTrue(result.shouldTrigger, "Missing GPS coordinates should fall back to time-based arrival")
    }

    func testTrainWithoutCoordinatesFarInAdvanceDoesNotTrigger() {
        let now = Date()
        let arrivalInTenMinutes = now.addingTimeInterval(600)

        let result = TrackedTripNotificationManager.shouldTriggerArrivalWelcome(
            hasNotifiedArrivedDestination: false,
            hasDepartedOrPassedTime: true,
            trainLatitude: nil,
            trainLongitude: nil,
            toCode: "UN",
            atStationCode: nil,
            statusLabel: "In Transit",
            lastPassedIndex: 2,
            stopCodesCount: 7,
            arrivalDate: arrivalInTenMinutes,
            now: now
        )

        XCTAssertFalse(result.shouldTrigger, "Missing GPS coordinates should NOT trigger when 10 minutes out")
    }

    func testAlreadyNotifiedDoesNotTriggerAgain() {
        guard let union = GOStation.station(forStopCode: "UN") else {
            XCTFail("Missing Union in station catalog")
            return
        }

        let now = Date()

        let result = TrackedTripNotificationManager.shouldTriggerArrivalWelcome(
            hasNotifiedArrivedDestination: true,
            hasDepartedOrPassedTime: true,
            trainLatitude: union.latitude,
            trainLongitude: union.longitude,
            toCode: "UN",
            atStationCode: "UN",
            statusLabel: "Arrived",
            lastPassedIndex: 6,
            stopCodesCount: 7,
            arrivalDate: now,
            now: now
        )

        XCTAssertFalse(result.shouldTrigger, "Already notified trip should never trigger again")
    }

    func testArrivalNotificationSuppressedWhenMoreThan90SecondsStale() {
        guard let mountPleasant = GOStation.station(forStopCode: "MO") else {
            XCTFail("Missing Mount Pleasant in station catalog")
            return
        }

        // Arrival was 4 minutes ago (e.g. arrived at 11:25, now 11:29)
        let arrivalDate = Date()
        let now = arrivalDate.addingTimeInterval(240)

        let result = TrackedTripNotificationManager.shouldTriggerArrivalWelcome(
            hasNotifiedArrivedDestination: false,
            hasDepartedOrPassedTime: true,
            trainLatitude: mountPleasant.latitude,
            trainLongitude: mountPleasant.longitude,
            toCode: "MO",
            atStationCode: "MO",
            statusLabel: "Arrived",
            lastPassedIndex: 6,
            stopCodesCount: 7,
            arrivalDate: arrivalDate,
            now: now
        )

        XCTAssertFalse(result.shouldTrigger, "Arrival notification must be suppressed when evaluation occurs > 90 seconds late")
        XCTAssertTrue(result.isAlreadyArrived)
    }

    func testTrainAfterScheduledArrivalSaysArrivedNotArriving() {
        guard let mountPleasant = GOStation.station(forStopCode: "MO") else {
            XCTFail("Missing Mount Pleasant in station catalog")
            return
        }

        // Arrival was 20 seconds ago (within the 90s grace window)
        let arrivalDate = Date()
        let now = arrivalDate.addingTimeInterval(20)

        let result = TrackedTripNotificationManager.shouldTriggerArrivalWelcome(
            hasNotifiedArrivedDestination: false,
            hasDepartedOrPassedTime: true,
            trainLatitude: mountPleasant.latitude,
            trainLongitude: mountPleasant.longitude,
            toCode: "MO",
            atStationCode: nil,
            statusLabel: "In Transit",
            lastPassedIndex: 6,
            stopCodesCount: 7,
            arrivalDate: arrivalDate,
            now: now
        )

        XCTAssertTrue(result.shouldTrigger, "Within 90s grace window and at destination, should trigger")
        XCTAssertTrue(result.isAlreadyArrived, "After scheduled arrival time, should say Arrived, not Arriving")
    }

    func testStalenessBoundaryConditions() {
        guard let union = GOStation.station(forStopCode: "UN") else {
            XCTFail("Missing Union in station catalog")
            return
        }

        let arrivalDate = Date()

        // Exactly 89 seconds late (within 90s window)
        let justInTime = TrackedTripNotificationManager.shouldTriggerArrivalWelcome(
            hasNotifiedArrivedDestination: false,
            hasDepartedOrPassedTime: true,
            trainLatitude: union.latitude,
            trainLongitude: union.longitude,
            toCode: "UN",
            atStationCode: "UN",
            statusLabel: "Arrived",
            lastPassedIndex: 6,
            stopCodesCount: 7,
            arrivalDate: arrivalDate,
            now: arrivalDate.addingTimeInterval(89)
        )
        XCTAssertTrue(justInTime.shouldTrigger, "89 seconds late is still within the 90s grace window")

        // 91 seconds late (outside 90s window)
        let tooLate = TrackedTripNotificationManager.shouldTriggerArrivalWelcome(
            hasNotifiedArrivedDestination: false,
            hasDepartedOrPassedTime: true,
            trainLatitude: union.latitude,
            trainLongitude: union.longitude,
            toCode: "UN",
            atStationCode: "UN",
            statusLabel: "Arrived",
            lastPassedIndex: 6,
            stopCodesCount: 7,
            arrivalDate: arrivalDate,
            now: arrivalDate.addingTimeInterval(91)
        )
        XCTAssertFalse(tooLate.shouldTrigger, "91 seconds late must be suppressed to avoid late notifications")
    }
}

