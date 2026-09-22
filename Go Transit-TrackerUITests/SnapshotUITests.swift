import XCTest

final class SnapshotUITests: GoTransitTrackerUITestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        MainActor.assumeIsolated {
            app = XCUIApplication()
            app.launchArguments.append("-UITesting")
            setupSnapshot(app)
            app.launch()
        }
    }

    func testCaptureScreenshots() {
        MainActor.assumeIsolated {
            waitForMainShell()

            // 1. Routes / Home departures explorer
            sleep(2)
            snapshot("01_Routes")

            // 2. My Trains
            tapTab(named: "My Trains")
            sleep(2)
            snapshot("02_MyTrains")

            // 3. Union Station
            tapTab(named: "Union")
            sleep(2)
            snapshot("03_Union")

            // 4. UP Express
            tapTab(named: "UP Express")
            sleep(2)
            snapshot("04_UPExpress")

            // 5. More / Settings & Tools
            tapTab(named: "More")
            sleep(2)
            snapshot("05_More")
        }
    }
}
