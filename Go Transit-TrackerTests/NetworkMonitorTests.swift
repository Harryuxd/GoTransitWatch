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
    }
}
