#if os(iOS)
import XCTest

final class ThemeTransitionUITests: XCTestCase {
    private let auroraBrandID = "11111111-1111-4111-8111-111111111111"

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testGlobalBrandCompletedBackAndCancelledBackUseOneCoherentBlend() {
        let app = launchThemeApplication()
        let marker = themeMarker("fridge", in: app)
        let shellMarker = themeMarker("shell", in: app)
        waitForThemeDestination("classic", durationMilliseconds: 0, on: marker)
        waitForThemeDestination("classic", durationMilliseconds: 0, on: shellMarker)
        keepScreenshot(named: "Issue 203 - Global source", from: app)

        openAuroraCollection(in: app)
        waitForThemeTransition(
            source: "classic",
            destination: "grape",
            durationMilliseconds: 450,
            on: marker
        )
        waitForThemeTransition(
            source: "classic",
            destination: "grape",
            durationMilliseconds: 450,
            on: shellMarker
        )
        keepScreenshot(named: "Issue 203 - Global to Aurora", from: app)

        // A short, slow edge drag begins NavigationStack's real interactive pop but releases below
        // its completion threshold. The route and its brand palette must both settle back to Aurora.
        let window = app.windows.firstMatch
        let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.50))
        let cancelled = window.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.50))
        edge.press(
            forDuration: 0.15,
            thenDragTo: cancelled,
            withVelocity: .slow,
            thenHoldForDuration: 0
        )
        XCTAssertTrue(app.navigationBars["Aurora Energy collection"].waitForExistence(timeout: 5))
        waitForThemeDestination("grape", on: marker)
        waitForThemeDestination("grape", on: shellMarker)
        keepScreenshot(named: "Issue 203 - Cancelled back restores Aurora", from: app)

        let back = app.navigationBars["Aurora Energy collection"].buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 5))
        waitForThemeTransition(
            source: "grape",
            destination: "classic",
            durationMilliseconds: 450,
            on: marker
        )
        waitForThemeTransition(
            source: "grape",
            destination: "classic",
            durationMilliseconds: 450,
            on: shellMarker
        )
        keepScreenshot(named: "Issue 203 - Completed back to global", from: app)
    }

    func testBrandToBrandBlendRetainsTheStatsScreenAndUsesDistinctPalettes() {
        let app = launchThemeApplication()
        openTab("Stats", in: app)
        let marker = themeMarker("stats", in: app)
        let shellMarker = themeMarker("shell", in: app)

        selectScope("Aurora Energy", in: app)
        waitForThemeDestination("grape", on: marker)
        waitForThemeDestination("grape", on: shellMarker)
        XCTAssertTrue(app.navigationBars["Stats"].exists)
        keepScreenshot(named: "Issue 203 - Stats Aurora", from: app)

        selectScope("Summit Charge", in: app)
        waitForThemeTransition(
            source: "grape",
            destination: "citrus",
            durationMilliseconds: 450,
            on: marker
        )
        waitForThemeTransition(
            source: "grape",
            destination: "citrus",
            durationMilliseconds: 450,
            on: shellMarker
        )
        // Keeping the same navigation bar and scope switcher proves the palette update did not
        // reconstruct Stats or replace its route while moving directly between two brands.
        XCTAssertTrue(app.navigationBars["Stats"].exists)
        XCTAssertEqual(app.buttons["brand-scope.switcher"].label, "Active brand: Summit Charge")
        keepScreenshot(named: "Issue 203 - Stats Aurora to Summit", from: app)
    }

    func testRapidBrandRetargetRejectsTheSupersededAnimationCompletion() {
        let app = launchThemeApplication(additionalEnvironment: [
            "SIPPED_TEST_THEME_RAPID_RETARGET": "1",
        ])
        openTab("Stats", in: app)
        let marker = themeMarker("stats", in: app)
        let shellMarker = themeMarker("shell", in: app)
        let trigger = app.buttons["sipped.theme.rapid-retarget"]
        XCTAssertTrue(trigger.waitForExistence(timeout: 5))
        trigger.tap()

        // Aurora starts first, then Summit retargets the same live transaction after 50 ms. The
        // old completion must not mark or restore Grape after Citrus becomes authoritative.
        waitForThemeTransition(
            source: "grape",
            destination: "citrus",
            durationMilliseconds: 450,
            on: marker
        )
        waitForThemeTransition(
            source: "grape",
            destination: "citrus",
            durationMilliseconds: 450,
            on: shellMarker
        )
        XCTAssertEqual(app.buttons["brand-scope.switcher"].label, "Active brand: Summit Charge")
        XCTAssertTrue(app.navigationBars["Stats"].exists)
        keepScreenshot(named: "Issue 203 - Rapid retarget settles on Summit", from: app)
    }

    func testReduceMotionAndAccessibilitySurfacesFinishWithoutProgrammedMotion() {
        let app = launchThemeApplication(additionalEnvironment: [
            "SIPPED_TEST_REDUCE_MOTION": "1",
            "SIPPED_TEST_REDUCE_TRANSPARENCY": "1",
            "SIPPED_TEST_INCREASED_CONTRAST": "1",
        ])
        let marker = themeMarker("fridge", in: app)
        let shellMarker = themeMarker("shell", in: app)

        openAuroraCollection(in: app)
        // The explicit accessibility override drives the same effective value consumed by the
        // theme host; zero milliseconds proves it did not merely shorten the standard blend.
        waitForThemeDestination("grape", durationMilliseconds: 0, on: marker)
        waitForThemeDestination("grape", durationMilliseconds: 0, on: shellMarker)
        XCTAssertTrue(app.navigationBars["Aurora Energy collection"].exists)
        keepScreenshot(named: "Issue 203 - Reduced motion high contrast", from: app)
    }

    private func launchThemeApplication(
        additionalEnvironment: [String: String] = [:]
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "issue-203-theme-transition-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "user-created-populated"
        // Both fixture and marker are opt-in, leaving every ordinary UI-test launch frozen and its
        // accessibility hierarchy untouched.
        app.launchEnvironment["SIPPED_TEST_THEME_TRANSITIONS"] = "1"
        app.launchEnvironment["SIPPED_TEST_THEME_TRANSITION_MARKER"] = "1"
        for (key, value) in additionalEnvironment {
            app.launchEnvironment[key] = value
        }
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        return app
    }

    private func openAuroraCollection(in app: XCUIApplication) {
        let card = app.descendants(matching: .any)["fridge.brand.\(auroraBrandID)"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertTrue(card.isHittable)
        card.tap()
        XCTAssertTrue(app.navigationBars["Aurora Energy collection"].waitForExistence(timeout: 8))
    }

    private func openTab(_ title: String, in app: XCUIApplication) {
        let tab = app.tabBars.buttons[title]
        XCTAssertTrue(tab.waitForExistence(timeout: 8))
        tab.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 8))
    }

    private func selectScope(_ title: String, in app: XCUIApplication) {
        let switcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(switcher.waitForExistence(timeout: 8))
        if switcher.label == "Active brand: \(title)" { return }
        switcher.tap()
        let option = app.buttons[title]
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()
        XCTAssertEqual(switcher.label, "Active brand: \(title)")
    }

    private func themeMarker(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let marker = app.descendants(matching: .any)[
            "sipped.theme.transition.\(identifier)"
        ].firstMatch
        XCTAssertTrue(marker.waitForExistence(timeout: 5))
        return marker
    }

    private func waitForThemeTransition(
        source: String,
        destination: String,
        durationMilliseconds: Int,
        on marker: XCUIElement
    ) {
        let expected = "\(source)->\(destination)|settled|\(durationMilliseconds)ms"
        let predicate = NSPredicate(format: "value == %@", expected)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: marker)
        XCTAssertEqual(
            XCTWaiter.wait(for: [expectation], timeout: 5),
            .completed,
            "Theme transition did not settle as \(expected); value was \(String(describing: marker.value))."
        )
    }

    private func waitForThemeDestination(
        _ destination: String,
        durationMilliseconds: Int? = nil,
        on marker: XCUIElement
    ) {
        let predicate = NSPredicate { object, _ in
            guard let element = object as? XCUIElement,
                  let value = element.value as? String else { return false }
            let fields = value.split(separator: "|")
            guard fields.count == 3, fields[1] == "settled" else { return false }
            let transition = fields[0].split(separator: ">", omittingEmptySubsequences: false)
            let resolvedDestination = transition.last.map(String.init)?
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            guard resolvedDestination == destination else { return false }
            if let durationMilliseconds {
                return fields[2] == "\(durationMilliseconds)ms"
            }
            return true
        }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: marker)
        XCTAssertEqual(
            XCTWaiter.wait(for: [expectation], timeout: 5),
            .completed,
            "Theme destination did not settle as \(destination); value was \(String(describing: marker.value))."
        )
    }

    private func keepScreenshot(named name: String, from app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
