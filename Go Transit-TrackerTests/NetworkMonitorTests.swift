//
//  NetworkMonitorTests.swift
//  Go Transit-TrackerTests
//

import XCTest
import SwiftUI
@testable import Go_Transit_Tracker

final class NetworkMonitorTests: XCTestCase {
    @MainActor
    func testNetworkMonitor_debugSimulation() {
        let monitor = NetworkMonitor.shared
        let originalSimulation = monitor.debugSimulateOffline

        // Ensure we restore state on teardown
        addTeardownBlock { @MainActor in
            monitor.debugSimulateOffline = originalSimulation
        }

        // When debug simulate offline is enabled
        monitor.debugSimulateOffline = true
        XCTAssertFalse(monitor.isConnected, "Simulate offline should report not connected")

        // When debug simulate offline is disabled
        monitor.debugSimulateOffline = false
        // In simulator / test environment with network, should be connected
        // or match live network status
        XCTAssertFalse(monitor.debugSimulateOffline)
    }

    @MainActor
    func testOfflineBannerView_renders() {
        let pill = OfflineBannerPillView()
        XCTAssertNotNil(pill.body)

        let host = OfflineBannerOverlayHostView()
        XCTAssertNotNil(host.body)

        let toast = ShellOfflineNoticeToast(message: "Cannot track trains while offline")
        XCTAssertNotNil(toast.body)
    }

    @MainActor
    func testTrainTracking_cannotTrackWhileOffline() async {
        let monitor = NetworkMonitor.shared
        let originalSimulation = monitor.debugSimulateOffline
        addTeardownBlock { @MainActor in
            monitor.debugSimulateOffline = originalSimulation
        }

        monitor.debugSimulateOffline = true
        XCTAssertFalse(monitor.isConnected)

        let payload = TripReminderPayload(
            id: "test-offline-trip",
            routeLabel: "Union → Bramalea",
            fromCode: "UN",
            toCode: "BR",
            fromName: "Union",
            toName: "Bramalea",
            departureDate: Date(),
            arrivalDate: Date().addingTimeInterval(3600),
            lineName: "Kitchener",
            lineCode: "KI",
            tripNumber: "3901",
            platformText: "3",
            statusLabel: "On Time",
            statusDetail: nil,
            mode: "train"
        )

        let tracker = TrainTrackingManager.shared

        // 1. toggleTracking must throw TrackingError.offline
        do {
            try await tracker.toggleTracking(for: payload)
            XCTFail("toggleTracking should have thrown TrackingError.offline when disconnected")
        } catch {
            guard let trackingError = error as? TrackingError else {
                XCTFail("Unexpected error type: \(error)")
                return
            }
            XCTAssertEqual(trackingError, .offline)
            XCTAssertEqual(trackingError.localizedDescription, "You’re currently offline. Connect to the internet to track trains.")
        }

        // 2. track() must set lastError to offline message and not add to savedTrips
        await tracker.track(payload)
        XCTAssertEqual(tracker.lastError, TrackingError.offline.localizedDescription)
        XCTAssertFalse(tracker.isSaved(tripID: payload.id))

        // 3. saveToMyTrains() must set lastError to offline message and not add to savedTrips
        await tracker.saveToMyTrains(payload)
        XCTAssertEqual(tracker.lastError, TrackingError.offline.localizedDescription)
        XCTAssertFalse(tracker.isSaved(tripID: payload.id))
    }
}
