#if os(iOS)
import XCTest

final class BackgroundMotionQuiescenceUITests: XCTestCase {
    private let automationBaselineLimitMilliseconds = 750.0

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDefaultUITestingFreezesBackgroundAndKeepsNoOpTapAtAutomationBaseline() throws {
        let app = makeApplication(additionalEnvironment: [
            "SIPPED_TEST_BACKGROUND_QUIESCENCE_PROBE": "1"
        ])
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        assertBackgroundMotionValue("frozen", in: app)

        let noOpButton = app.buttons["sipped.background.no-op"]
        XCTAssertTrue(noOpButton.waitForExistence(timeout: 5))
        // The opt-in DEBUG button has an empty action, so elapsed time here is XCTest event
        // delivery plus quiescence waiting—not app-owned loading or a navigation transition.
        for _ in 0..<2 {
            noOpButton.tap()
        }
        var samples: [Double] = []
        samples.reserveCapacity(20)
        for _ in 0..<20 {
            let start = ProcessInfo.processInfo.systemUptime
            noOpButton.tap()
            samples.append((ProcessInfo.processInfo.systemUptime - start) * 1_000)
        }

        let p50 = percentile(samples, 0.50)
        let p95 = percentile(samples, 0.95)
        let report: [String: Any] = [
            "boundary": "XCTest empty-action no-op tap completion",
            "classification": "automation baseline, not app transition time",
            "p50_milliseconds": p50,
            "p95_milliseconds": p95,
            "max_milliseconds": samples.max() ?? 0,
            "samples_milliseconds": samples,
        ]
        let attachment = XCTAttachment(
            data: try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "background-motion-no-op-automation-baseline.json"
        attachment.lifetime = .keepAlways
        add(attachment)

        XCTAssertLessThan(
            p95,
            automationBaselineLimitMilliseconds,
            "A no-op tap exceeded the automation-only p95 quiescence guardrail: \(p95) ms."
        )
    }

    func testAnimatedThemeOptInStillExercisesAmbientMotion() {
        // This is the sole journey that explicitly restores the forever animation in its launched
        // app process; every other isolated UI-test launch keeps the default frozen policy.
        let app = makeApplication(additionalEnvironment: [
            "SIPPED_TEST_ANIMATED_BACKGROUND": "1"
        ])
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        assertBackgroundMotionValue("animated", in: app)
    }

    func testExplicitMotionReductionWinsOverAnimatedThemeOptIn() {
        let app = makeApplication(additionalEnvironment: [
            "SIPPED_TEST_ANIMATED_BACKGROUND": "1",
            "SIPPED_TEST_REDUCE_BACKGROUND_MOTION": "1",
        ])
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        assertBackgroundMotionValue("frozen", in: app)
    }

    private func makeApplication(
        additionalEnvironment: [String: String] = [:]
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        // Only this focused suite exposes the diagnostic marker; general accessibility and
        // screenshot journeys retain the production element hierarchy.
        app.launchEnvironment["SIPPED_TEST_BACKGROUND_MOTION_MARKER"] = "1"
        // Every run owns an isolated preference/store session so a prior reduced-motion test can
        // never make the default-freeze or explicit-animation assertions pass accidentally.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "issue-196-background-motion-\(UUID().uuidString)"
        for (key, value) in additionalEnvironment {
            app.launchEnvironment[key] = value
        }
        return app
    }

    private func assertBackgroundMotionValue(
        _ expectedValue: String,
        in app: XCUIApplication
    ) {
        let marker = app.descendants(matching: .any)["sipped.background.motion"].firstMatch
        let predicate = NSPredicate(format: "exists == true AND value == %@", expectedValue)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: marker)
        XCTAssertEqual(
            XCTWaiter.wait(for: [expectation], timeout: 5),
            .completed,
            "Background motion did not become \(expectedValue)."
        )
    }

    private func percentile(_ values: [Double], _ percentile: Double) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let index = min(max(Int(ceil(Double(sorted.count) * percentile)) - 1, 0), sorted.count - 1)
        return sorted[index]
    }
}
#endif
