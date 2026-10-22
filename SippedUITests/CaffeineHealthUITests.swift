#if os(iOS)
import XCTest

final class CaffeineHealthUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testReviewRequiresConfirmationThenCorrectsAndRemovesEntry() {
        let app = launchFixture(theme: "berry", appearance: "light")
        openReview(app)
        app.buttons["health.review.enable"].tap()
        enterAmount("160", in: app)
        let save = app.buttons["health.save"]
        reveal(save, in: app)
        XCTAssertFalse(save.isEnabled, "A date-only record does not imply confirmed time")
        let confirmation = app.switches["health.confirm"]
        reveal(confirmation, in: app)
        toggle(confirmation, in: app)
        reveal(save, in: app)
        keepScreenshot("Health review confirmed", app)
        save.tap()
        XCTAssertTrue(app.staticTexts["Saved to Apple Health"].waitForExistence(timeout: 10))

        // Corrections use the same real screen and journal as first exports.
        enterAmount("80", in: app)
        reveal(confirmation, in: app)
        XCTAssertEqual(confirmation.value as? String, "0")
        toggle(confirmation, in: app)
        reveal(save, in: app)
        save.tap()
        let corrected = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Last reviewed: 80 mg")).firstMatch
        XCTAssertTrue(corrected.waitForExistence(timeout: 10))
        // Return to the receipt before capturing it; existence alone does not prove it is visible.
        for _ in 0..<3 { app.swipeDown() }
        keepScreenshot("Health corrected receipt", app)
        let remove = app.buttons["health.remove"]
        reveal(remove, in: app)
        remove.tap()
        app.alerts.buttons["Remove Health Entry"].tap()
        XCTAssertTrue(app.staticTexts["Removed from Apple Health"].waitForExistence(timeout: 10))
    }

    func testRelaunchKeepsReceiptAndDoesNotImplyConfirmation() {
        let session = "health-options-relaunch-\(UUID().uuidString)"
        var app = launchFixture(session: session)
        openReview(app)
        app.buttons["health.review.enable"].tap()
        enterAmount("160", in: app)
        let confirmation = app.switches["health.confirm"]
        reveal(confirmation, in: app)
        toggle(confirmation, in: app)
        let save = app.buttons["health.save"]
        reveal(save, in: app)
        save.tap()
        XCTAssertTrue(app.staticTexts["Saved to Apple Health"].waitForExistence(timeout: 10))
        app.terminate()
        app = launchFixture(session: session)
        openReview(app)
        XCTAssertTrue(app.staticTexts["Saved to Apple Health"].waitForExistence(timeout: 10))
        reveal(app.switches["health.confirm"], in: app)
        XCTAssertEqual(app.switches["health.confirm"].value as? String, "0")
        XCTAssertFalse(app.buttons["health.save"].isEnabled)
    }

    func testDeniedPermissionShowsRecoveryAndKeepsDrinkUsable() {
        let app = launchFixture(denied: true)
        openReview(app)
        app.buttons["health.review.enable"].tap()
        let alert = app.alerts["Apple Health needs attention"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Allow Sipped to write Caffeine")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Saved to Apple Health"].exists)
        keepScreenshot("Health permission denied", app)
        alert.buttons["OK"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["drink-detail.11111111-1111-4111-8111-111111111111.61000000-0000-4000-8000-000000000001"].exists)
    }

    func testSettingsAtAccessibilitySizeInDarkAppearance() {
        let app = launchFixture(largeType: true, startsOnDrink: false, theme: "clean-glass")
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let destination = app.buttons["settings.apple-health.open"]
        reveal(destination, in: app)
        destination.tap()
        let toggle = app.switches["health.enable"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        reveal(toggle, in: app)
        XCTAssertLessThanOrEqual(toggle.frame.maxX, app.frame.maxX)
        XCTAssertGreaterThanOrEqual(toggle.frame.minX, app.frame.minX)
        keepScreenshot("Health settings large type dark", app)
        self.toggle(toggle, in: app)
        XCTAssertTrue(toggle.waitForValue("1", timeout: 5))
        self.toggle(toggle, in: app)
        XCTAssertTrue(toggle.waitForValue("0", timeout: 5))
        // The final row must scroll above Sipped's floating tabs even at the largest text size.
        let emptyState = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "No reviewed entries on this iPhone")).firstMatch
        for _ in 0..<18 where !emptyState.isHittable || emptyState.frame.maxY >= settings.frame.minY {
            app.swipeUp()
        }
        XCTAssertTrue(emptyState.exists)
        keepScreenshot("Health settings bottom large type", app)
        XCTAssertLessThan(emptyState.frame.maxY, settings.frame.minY)
    }

    func testSettingsUsesSelectedLightTheme() {
        let app = launchFixture(startsOnDrink: false, theme: "berry", appearance: "light")
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let destination = app.buttons["settings.apple-health.open"]
        reveal(destination, in: app)
        destination.tap()
        XCTAssertTrue(app.switches["health.enable"].waitForExistence(timeout: 10))
        // Pair the dark accessibility-size capture with normal light cards and controls.
        keepScreenshot("Health settings Berry light", app)
    }

    func testMassEditReviewsTwoCansAndKeepsExistingEntriesOnRepeat() {
        let app = launchFixture(startsOnDrink: false, theme: "berry", appearance: "light", startsOnCollection: true)
        let overflow = app.buttons["collection-toolbar.overflow"]
        XCTAssertTrue(overflow.waitForExistence(timeout: 10))
        overflow.tap()
        app.buttons["Select Drinks"].tap()
        for (suffix, name) in [("001", "Alpha Portrait"), ("002", "Bravo Landscape")] {
            let card = app.buttons["brand-collection.record.61000000-0000-4000-8000-000000000\(suffix)"]
            reveal(card, in: app)
            // Photo accessibility frames can extend outside the card's visible column. Target
            // its visible name so the tap reaches the intended physical record.
            card.staticTexts[name].tap()
        }
        XCTAssertTrue(overflow.waitForValue("2 selected", timeout: 5))
        app.buttons["Mass Edit"].tap()
        XCTAssertTrue(app.buttons["health.batch.open"].waitForExistence(timeout: 10))
        app.buttons["health.batch.open"].tap()
        XCTAssertTrue(app.navigationBars["Log Selected Caffeine"].waitForExistence(timeout: 10))
        app.buttons["health.batch.enable"].tap()
        keepScreenshot("Mass Edit review loaded", app)
        for (name, amount) in [("Alpha Portrait", "160"), ("Bravo Landscape", "80")] {
            let field = app.textFields["health.batch.amount.\(name)"]
            XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
            for _ in 0..<8 where !field.isHittable && field.frame.minY < 150 { app.swipeDown() }
            reveal(field, in: app)
            field.tap()
            field.typeText(amount)
            app.swipeUp()
        }
        let confirmation = app.switches["health.batch.confirm"]
        reveal(confirmation, in: app)
        let save = app.buttons["health.batch.save"]
        XCTAssertFalse(save.isEnabled)
        toggle(confirmation, in: app)
        reveal(save, in: app)
        keepScreenshot("Mass Edit caffeine Berry light", app)
        save.tap()
        let bravo = app.staticTexts["health.batch.result.Bravo Landscape"]
        XCTAssertTrue(bravo.waitForExistence(timeout: 10))
        XCTAssertEqual(bravo.label, "Saved to Apple Health")
        toggle(confirmation, in: app)
        reveal(save, in: app)
        save.tap()
        XCTAssertTrue(bravo.waitForLabel("Previously logged or reviewed — existing entry kept", timeout: 10))
        for _ in 0..<3 { app.swipeDown() }
        let alpha = app.staticTexts["health.batch.result.Alpha Portrait"]
        XCTAssertEqual(alpha.label, "Previously logged or reviewed — existing entry kept")
        keepScreenshot("Mass Edit retains existing Health entries", app)
    }

    func testAutomaticNewCanCancelFailedSaveAndRetry() {
        let app = launchFixture(startsOnDrink: false, theme: "berry", appearance: "light", saveFailure: true)
        openHealthSettings(app)
        XCTAssertEqual(app.switches["health.automatic"].value as? String, "0")
        toggle(app.switches["health.enable"], in: app)
        toggle(app.switches["health.automatic"], in: app)
        keepScreenshot("Automatic caffeine setting Berry light", app)
        app.buttons["Fridge"].firstMatch.tap()
        app.buttons["Log a new can"].tap()
        enterNewCan("Cancelled caffeine", in: app)
        app.navigationBars.buttons["Cancel"].tap()
        // Returning to Settings proves cancellation did not create a journal entry.
        app.buttons["Settings"].firstMatch.tap()
        let empty = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "No reviewed entries on this iPhone")).firstMatch
        reveal(empty, in: app)
        XCTAssertTrue(empty.exists)
        app.buttons["Fridge"].firstMatch.tap()
        app.buttons["Log a new can"].tap()
        enterNewCan("Automatic caffeine test", in: app)
        let preview = app.switches["health.new.include"]
        for _ in 0..<10 where !preview.isHittable { app.swipeDown() }
        keepScreenshot("New can automatic Health preview Berry light", app)
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.alerts["Could not save can"].waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 15))
        app.buttons["Settings"].firstMatch.tap()
        let receipt = app.staticTexts["Automatic caffeine test"]
        reveal(receipt, in: app)
        XCTAssertTrue(receipt.exists)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Saved to Apple Health")).count, 1)
        keepScreenshot("Automatic Health receipt after successful retry", app)
    }

    private func openHealthSettings(_ app: XCUIApplication) {
        app.buttons["Settings"].firstMatch.tap()
        let destination = app.buttons["settings.apple-health.open"]
        reveal(destination, in: app)
        destination.tap()
        XCTAssertTrue(app.switches["health.enable"].waitForExistence(timeout: 10))
    }

    private func enterNewCan(_ name: String, in app: XCUIApplication) {
        let field = app.textFields["can-form.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        reveal(field, in: app)
        field.tap()
        field.typeText(name)
        let amount = app.textFields["health.new.amount"]
        reveal(amount, in: app)
        amount.tap()
        amount.typeText("160")
        app.swipeUp()
    }

    private func launchFixture(session: String = "health-options-\(UUID().uuidString)", denied: Bool = false,
                               largeType: Bool = false, startsOnDrink: Bool = true,
                               theme: String = "classic", appearance: String = "dark",
                               startsOnCollection: Bool = false, saveFailure: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        // Existing fixture isolation supplies saved records. Health is always a fake in this mode,
        // so tests never request or grant real Health access or write synthetic health data.
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = session
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "photo-navigation"
        app.launchArguments = ["-sippedAppTheme", theme, "-sippedAppearanceMode", appearance]
        if denied { app.launchEnvironment["SIPPED_TEST_HEALTH_DENIED"] = "1" }
        if saveFailure { app.launchEnvironment["SIPPED_TEST_CAN_SAVE_FAILURE"] = "once" }
        if startsOnDrink {
            app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] =
                "sipped://v1/brand/11111111-1111-4111-8111-111111111111/drink/61000000-0000-4000-8000-000000000001"
        }
        if startsOnCollection {
            app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] =
                "sipped://v1/brand/11111111-1111-4111-8111-111111111111/collection"
        }
        if largeType {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 60))
        return app
    }

    private func openReview(_ app: XCUIApplication) {
        let button = app.buttons["health.review.open"]
        reveal(button, in: app)
        button.tap()
        XCTAssertTrue(app.navigationBars["Review Caffeine"].waitForExistence(timeout: 10))
    }

    private func enterAmount(_ text: String, in app: XCUIApplication) {
        let field = app.textFields["health.amount"]
        // Amount fields sit above the confirmation control, so return toward the form's start.
        for _ in 0..<6 where !field.isHittable { app.swipeDown() }
        field.tap()
        let oldValue = field.value as? String ?? ""
        if Int(oldValue) != nil { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: oldValue.count)) }
        field.typeText(text)
        app.swipeUp()
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<14 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }

    private func toggle(_ row: XCUIElement, in app: XCUIApplication) {
        // SwiftUI exposes the labelled row and the actual UISwitch separately. Tapping the
        // switch thumb avoids a label-centre tap that does not toggle on this iOS release.
        let control = row.switches.firstMatch
        if control.exists { reveal(control, in: app); control.tap() }
        else { reveal(row, in: app); row.tap() }
    }

    private func keepScreenshot(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private extension XCUIElement {
    func waitForLabel(_ expected: String, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", expected), object: self)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    func waitForValue(_ expected: String, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: self)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }
}
#endif
