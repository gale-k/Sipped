#if os(iOS)
import XCTest

// These existing performance journeys remain iOS-only. The issue #127 macOS harness overrides
// the UI-test target platform without compiling simulator-specific test behaviour on the Mac.
final class MultiBrandPerformanceUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testWarmLaunchToVerifiedStoreReady() {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        // Reusing the session across metric iterations measures the warm V2 path after the
        // intentionally one-off fixture creation and V1 safety migration have completed.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "performance-warm-launch"

        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        app.terminate()

        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        measure(metrics: [XCTClockMetric()], options: options) {
            startMeasuring()
            app.launch()
            // The clock stops only after migration verification, RootView mounting and loading
            // overlay removal. Process responsiveness alone would time only the loading screen.
            XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
            stopMeasuring()
            // Teardown happens outside the timing window so CoreSimulator process termination
            // cannot inflate the app's launch-to-ready measurement.
            app.terminate()
        }
    }
}
#endif
