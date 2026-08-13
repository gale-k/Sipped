#if os(iOS)
import XCTest

final class ThemeTransitionUITests: XCTestCase {
    private let auroraBrandID = "11111111-1111-4111-8111-111111111111"
    private let contextMiddleID = "63000000-0000-4000-8000-000000000002"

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
        assertRecordedSharedPalette(
            feature: themePaletteMarker("fridge", in: app),
            shell: themePaletteMarker("shell", in: app),
            source: "classic",
            destination: "grape"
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

    func testRetainedTabsAndBrandSheetDismissalFollowTheShellPalette() {
        let app = launchThemeApplication()
        let shellMarker = themeMarker("shell", in: app)

        openTab("Stats", in: app)
        selectScope("Aurora Energy", in: app)
        waitForThemeTransition(
            source: "classic",
            destination: "grape",
            durationMilliseconds: 450,
            on: shellMarker
        )

        // Stats remains mounted while Fridge becomes visible. The shell, not either retained tab,
        // owns the reverse colour timeline and therefore cannot expose two palettes at the seam.
        openTab("Fridge", in: app)
        let fridgeMarker = themeMarker("fridge", in: app)
        waitForThemeTransition(
            source: "grape",
            destination: "classic",
            durationMilliseconds: 450,
            on: shellMarker
        )
        assertRecordedSharedPalette(
            feature: themePaletteMarker("fridge", in: app),
            shell: themePaletteMarker("shell", in: app),
            source: "grape",
            destination: "classic"
        )

        let timeline = app.buttons["Open timeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        timeline.tap()
        XCTAssertTrue(app.navigationBars["Drink Log"].waitForExistence(timeout: 5))
        let timelineMarker = themeMarker("timeline", in: app)
        selectScope("Aurora Energy", in: app)
        waitForThemeTransition(
            source: "classic",
            destination: "grape",
            durationMilliseconds: 450,
            on: timelineMarker
        )
        waitForThemeTransition(
            source: "classic",
            destination: "grape",
            durationMilliseconds: 450,
            on: shellMarker
        )
        assertRecordedSharedPalette(
            feature: themePaletteMarker("timeline", in: app),
            shell: themePaletteMarker("shell", in: app),
            source: "classic",
            destination: "grape"
        )

        app.buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 5))
        waitForThemeTransition(
            source: "grape",
            destination: "classic",
            durationMilliseconds: 450,
            on: shellMarker
        )
        waitForThemeTransition(
            source: "grape",
            destination: "classic",
            durationMilliseconds: 450,
            on: fridgeMarker
        )
    }

    func testSettingsAndStatsBrandDestinationsBlendFromTheirGlobalRoots() {
        let app = launchThemeApplication(fixture: "route-owner-navigation")
        let shellMarker = themeMarker("shell", in: app)

        openTab("Settings", in: app)
        let missingData = app.buttons["settings.missing-data.open"]
        scrollToElement(missingData, in: app)
        missingData.tap()
        XCTAssertTrue(app.navigationBars["Missing Data"].waitForExistence(timeout: 5))
        let missingImage = app.buttons["settings.missing-data.image"]
        XCTAssertTrue(missingImage.waitForExistence(timeout: 8))
        missingImage.tap()
        XCTAssertTrue(app.navigationBars["Image"].waitForExistence(timeout: 5))
        waitForThemeTransition(
            source: "classic",
            destination: "grape",
            durationMilliseconds: 450,
            on: shellMarker
        )
        waitForThemeTransition(
            source: "classic",
            destination: "grape",
            durationMilliseconds: 450,
            on: themeMarker("settings", in: app)
        )

        // Returning to the global Settings root must reverse the same palette before the retained
        // Stats root is used to exercise global-to-brand Drink Detail navigation.
        app.navigationBars["Image"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Missing Data"].waitForExistence(timeout: 5))
        waitForThemeTransition(
            source: "grape",
            destination: "classic",
            durationMilliseconds: 450,
            on: shellMarker
        )
        openTab("Stats", in: app)

        let calendarTitle = app.staticTexts["Sip Happens Calendar"]
        scrollToElement(calendarTitle, in: app)
        let populatedDay = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "4 unique drinks")
        ).firstMatch
        XCTAssertTrue(populatedDay.waitForExistence(timeout: 5))
        populatedDay.tap()
        let drink = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Route Duplicate Two")
        ).firstMatch
        XCTAssertTrue(drink.waitForExistence(timeout: 5))
        drink.tap()
        // Theme interpolation can split the ScrollView's accessibility representation while it is
        // moving. The route-specific visible title plus the detail readiness marker prove the exact
        // tapped destination committed without depending on that transient container boundary.
        XCTAssertTrue(app.staticTexts["Route Duplicate Two"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.staticTexts["can-detail.core-metadata-visible"].waitForExistence(timeout: 5)
        )
        waitForThemeTransition(
            source: "classic",
            destination: "grape",
            durationMilliseconds: 450,
            on: shellMarker
        )
        waitForThemeTransition(
            source: "classic",
            destination: "grape",
            durationMilliseconds: 450,
            on: themeMarker("stats", in: app)
        )
    }

    func testContextInsightsPrivateDetailStackPublishesItsBrandPalette() {
        let app = launchThemeApplication(fixture: "context-insights-navigation")
        openTab("Stats", in: app)

        let contextCard = app.buttons["Context Insights"]
        scrollToElement(contextCard, in: app)
        contextCard.tap()
        let focusedMetric = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Focused, 3 logs")
        ).firstMatch
        scrollToElement(focusedMetric, in: app)
        focusedMetric.tap()
        XCTAssertTrue(app.navigationBars["Focused"].waitForExistence(timeout: 5))

        let route = app.buttons[
            "context-insights.drink.\(auroraBrandID).\(contextMiddleID)"
        ]
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        route.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)[
                "drink-detail.\(auroraBrandID).\(contextMiddleID)"
            ].firstMatch.waitForExistence(timeout: 5)
        )
        waitForThemeTransition(
            source: "classic",
            destination: "grape",
            durationMilliseconds: 450,
            on: themeMarker("context-insights", in: app)
        )
        XCTAssertGreaterThan(
            paletteFrameCount(themePaletteMarker("context-insights", in: app).value as? String ?? ""),
            1
        )
    }

    private func launchThemeApplication(
        fixture: String = "user-created-populated",
        additionalEnvironment: [String: String] = [:]
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "issue-203-theme-transition-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = fixture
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
        // Fridge's product navigation title intentionally differs from its compact tab label.
        let navigationTitle = title == "Fridge" ? "Your fridge" : title
        XCTAssertTrue(app.navigationBars[navigationTitle].waitForExistence(timeout: 8))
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

    private func scrollToElement(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 where !element.exists || !element.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        XCTAssertTrue(element.isHittable)
    }

    private func themeMarker(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let marker = app.descendants(matching: .any)[
            "sipped.theme.transition.\(identifier)"
        ].firstMatch
        XCTAssertTrue(marker.waitForExistence(timeout: 5))
        return marker
    }

    private func themePaletteMarker(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let marker = app.descendants(matching: .any)[
            "sipped.theme.palette.\(identifier)"
        ].firstMatch
        XCTAssertTrue(marker.waitForExistence(timeout: 5))
        return marker
    }

    private func assertRecordedSharedPalette(
        feature: XCUIElement,
        shell: XCUIElement,
        source: String,
        destination: String
    ) {
        let prefix = "\(source)->\(destination)|p"
        // Both markers read the same shell-owned presentation struct. Matching runtime frame
        // counts prove the feature did not start a parallel animation that happened to settle later.
        let shellValue = shell.value as? String ?? ""
        let featureValue = feature.value as? String ?? ""
        XCTAssertTrue(shellValue.hasPrefix(prefix))
        XCTAssertEqual(featureValue, shellValue)
        XCTAssertGreaterThan(
            paletteFrameCount(shellValue),
            1,
            "The transition settled without publishing multiple concrete intermediate frames."
        )
    }

    private func paletteFrameCount(_ value: String) -> Int {
        guard let field = value.split(separator: "|").last,
              field.first == "f" else { return -1 }
        return Int(field.dropFirst()) ?? -1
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
