import XCTest

final class SnapshotUITests: GoTransitTrackerUITestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        MainActor.assumeIsolated {
            app = XCUIApplication()
            app.launchArguments += ["-UITesting"] + Self.skipTourArguments
            setupSnapshot(app)
            app.launch()
        }
    }

    func testCaptureScreenshots() {
        MainActor.assumeIsolated {
            waitForMainShell()
            dismissOverlays()

            // 1. Routes / Home departures explorer
            sleep(2)
            snapshot("01_Routes")

            // 2. My Trips
            tapTab(named: "My Trips")
            sleep(2)
            snapshot("02_MyTrains")

            // 3. Union Station
            tapTab(named: "Union")
            sleep(2)
            snapshot("03_Union")

            // 4. Buses
            tapTab(named: "Buses")
            sleep(2)
            snapshot("04_Buses")

            // 5. Settings (gear on Search)
            tapTab(named: "Search")
            let settings = app.buttons["Settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 8))
            settings.tap()
            sleep(2)
            snapshot("05_Settings")
        }
    }
}
