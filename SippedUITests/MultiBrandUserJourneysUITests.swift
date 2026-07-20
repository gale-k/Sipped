#if os(iOS)
import XCTest

// Existing device journeys keep their exact iOS behaviour while the issue #127 test file supplies
// independent macOS-only journeys when the target is explicitly built for My Mac.
final class MultiBrandUserJourneysUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testThreeTabShellAndFridgeFeatureSheets() {
        // A supported-brand fixture makes the scope sheet deterministic while the unique session
        // keeps the UI journey isolated from the simulator's normal store.
        let app = launchApp(usesSupportedBrandFixture: true)

        // Only permanent destinations belong to the root tab bar; the removed feature names must
        // not survive as hidden items that VoiceOver or restoration could still select.
        for tab in ["Fridge", "Stats", "Settings"] {
            XCTAssertTrue(mainTabButton(tab, in: app).waitForExistence(timeout: 15), "Missing \(tab) tab")
        }
        XCTAssertEqual(app.tabBars.buttons.count, 3)
        XCTAssertFalse(app.tabBars.buttons["Log"].exists)
        XCTAssertFalse(app.tabBars.buttons["Random"].exists)

        let logAction = app.buttons["Log a drink"]
        XCTAssertTrue(logAction.waitForExistence(timeout: 5))
        logAction.tap()
        XCTAssertTrue(app.navigationBars["Drink Log"].waitForExistence(timeout: 5))
        let switcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(switcher.waitForExistence(timeout: 5))
        switcher.tap()

        // The current iPhone control is an anchored system Menu rather than the retired
        // navigation sheet. Selecting the already-active brand dismisses it without changing scope.
        let monsterOption = app.buttons["Monster Energy"]
        XCTAssertTrue(monsterOption.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["All Enabled Brands"].exists)
        monsterOption.tap()
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["Your fridge"].waitForExistence(timeout: 5))

        let randomAction = app.buttons["Choose a random drink"]
        XCTAssertTrue(randomAction.waitForExistence(timeout: 5))
        randomAction.tap()
        XCTAssertTrue(app.navigationBars["Random"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["Your fridge"].waitForExistence(timeout: 5))

        let accessibilityApp = launchApp(
            usesSupportedBrandFixture: true,
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL"
        )
        // At the largest accessibility category the actions reflow vertically but retain their
        // full semantic labels and usable hit targets above the same three-item tab bar.
        XCTAssertTrue(accessibilityApp.buttons["Log a drink"].waitForExistence(timeout: 8))
        XCTAssertTrue(accessibilityApp.buttons["Log a drink"].isHittable)
        XCTAssertTrue(accessibilityApp.buttons["Choose a random drink"].isHittable)
        XCTAssertEqual(accessibilityApp.tabBars.buttons.count, 3)
    }

    func testCompactCollectionToolbarKeepsBrandSelectorAndReflowsActions() {
        let sessionID = UUID().uuidString
        // This explicit Debug-only fixture supplies Monster's supported preference row while the
        // unique session still isolates every file and SwiftData record from the simulator user.
        var app = launchApp(
            routeURL: "sipped://v1/brand/monster-energy/collection",
            usesSupportedBrandFixture: true,
            sessionID: sessionID
        )

        let switcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(switcher.waitForExistence(timeout: 8))
        XCTAssertEqual(switcher.label, "Active brand: Monster Energy")
        XCTAssertTrue(app.buttons["collection-toolbar.overflow"].exists)
        keepScreenshot(named: "Issue 100 - Compact portrait toolbar", from: app)

        // Relaunching the same isolated session preserves the explicit brand enablement while the
        // system's largest accessibility category exercises the Dynamic Type overflow policy.
        app.terminate()
        app = launchApp(
            routeURL: "sipped://v1/brand/monster-energy/collection",
            usesSupportedBrandFixture: true,
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL",
            sessionID: sessionID
        )
        let accessibilitySwitcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(accessibilitySwitcher.waitForExistence(timeout: 8))
        XCTAssertEqual(accessibilitySwitcher.label, "Active brand: Monster Energy")
        XCTAssertTrue(app.buttons["collection-toolbar.overflow"].isHittable)
        keepScreenshot(named: "Issue 100 - Largest Dynamic Type toolbar", from: app)
    }

    func testRegularCollectionToolbarKeepsBrandSelectorInLandscape() {
        // iPhone intentionally supports portrait only. iPad supplies the app's supported landscape
        // layout and protects the regular-width toolbar from unnecessary action collapsing.
        let app = launchApp(
            routeURL: "sipped://v1/brand/monster-energy/collection",
            usesSupportedBrandFixture: true
        )
        XCUIDevice.shared.orientation = .landscapeLeft
        waitForWindow(in: app, toUseLandscapeLayout: true)

        let switcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(switcher.waitForExistence(timeout: 8))
        XCTAssertEqual(switcher.label, "Active brand: Monster Energy")
        XCTAssertFalse(app.buttons["collection-toolbar.overflow"].exists)
        XCTAssertTrue(app.buttons["Filter and sort"].isHittable)
        keepScreenshot(named: "Issue 100 - Regular iPad landscape toolbar", from: app)
        XCUIDevice.shared.orientation = .portrait
    }

    func testRedBullOnboardingPublishesOnceAndFridgeEditingIsStaged() {
        // Production first launch is intentionally brand-neutral. This journey explicitly requests
        // the supported-brand fixture so Monster exists and Red Bull can exercise onboarding.
        let app = launchApp(usesSupportedBrandFixture: true)
        openTab("Settings", in: app)
        app.buttons["settings.brands-fridge.manage"].tap()

        let redBullToggle = app.switches["brand-settings.track.red-bull"]
        // At accessibility text sizes the second brand is intentionally below the first viewport;
        // use the same scroll path a person uses instead of assuming a compact List row height.
        scrollToElement(redBullToggle, in: app)
        // The toggle shares a List row with a NavigationLink. Tapping its accessibility centre can
        // resolve to that link on iOS, so target the native switch thumb at the trailing edge.
        redBullToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["Add Red Bull"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Track Red Bull in Sipped"].exists)

        // Welcome, Collection, Fridge, Theme and Expedition each advance to the final review.
        let next = app.buttons["red-bull.onboarding.next"]
        for _ in 0..<5 {
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            next.tap()
        }
        let finish = app.buttons["red-bull.onboarding.done"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()
        XCTAssertTrue(app.staticTexts["Red Bull is enabled"].waitForExistence(timeout: 10))
        app.buttons["Close"].firstMatch.tap()

        // Onboarding commits its validated transaction, while the parent Done closes the staged
        // editor without creating any default drink rows.
        XCTAssertTrue(app.navigationBars["Brands & Fridge"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["settings.fridge.edit"].waitForExistence(timeout: 5))
        app.buttons["settings.fridge.edit"].tap()

        XCTAssertTrue(app.navigationBars["Edit Fridge"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["fridge.brand.monster-energy"].exists)
        let move = app.buttons["fridge.move.red-bull.left"]
        // A one-column accessibility layout materialises the second lazy card only after it enters
        // the viewport. Reaching its explicit move control also proves the non-drag alternative.
        scrollToElement(move, in: app)
        let redBullCard = app.otherElements["fridge.brand.red-bull"]
        XCTAssertTrue(redBullCard.exists)
        let savedPosition = redBullCard.value as? String
        XCTAssertNotNil(savedPosition)
        move.tap()
        XCTAssertNotEqual(redBullCard.value as? String, savedPosition)
        app.buttons["Cancel"].tap()

        // Reopening proves Cancel discarded the changed logical placement rather than merely
        // dismissing a view whose draft happened to look correct.
        XCTAssertTrue(app.buttons["settings.fridge.edit"].waitForExistence(timeout: 5))
        app.buttons["settings.fridge.edit"].tap()
        let reopenedRedBullCard = app.otherElements["fridge.brand.red-bull"]
        scrollToElement(reopenedRedBullCard, in: app)
        XCTAssertEqual(reopenedRedBullCard.value as? String, savedPosition)
    }

    func testDisabledBrandRouteShowsExplicitRecovery() {
        let app = launchApp(routeURL: "sipped://v1/brand/red-bull/collection")
        XCTAssertTrue(app.staticTexts["Brand is disabled"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Enable and Open"].exists)
        XCTAssertTrue(app.buttons["Manage Brands"].exists)
    }

    func testThemeIconAndBackupRestorePreviewSurfacesUseProductionState() {
        let sessionID = UUID().uuidString
        var app = launchApp(
            backupRestorePreview: true,
            appIconID: "classic-green",
            sessionID: sessionID
        )
        openTab("Settings", in: app)

        // The Debug-only fixture hook feeds a harmless, empty v13 ZIP through the same restorer
        // and preview sheet as Files, so no mutation or document-picker automation occurs.
        XCTAssertTrue(app.navigationBars["Restore Preview"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Complete app backup"].exists)
        XCTAssertTrue(app.buttons["Restore"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["backup.restore.open-picker"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Import Collection"].exists)

        // Appearance now owns a dedicated Settings destination, so the journey verifies both the
        // top-level discovery card and the preserved production theme controls behind it.
        let appearanceDestination = app.buttons["settings.appearance.open"]
        scrollToElement(appearanceDestination, in: app)
        appearanceDestination.tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 5))

        // Daily mode publishes one effective bundle, shuffle replaces it, and disabling the mode
        // leaves the manual theme workflow immediately usable underneath.
        let dailyToggle = app.switches["appearance.daily.toggle"]
        scrollToElement(dailyToggle, in: app)
        dailyToggle.tap()
        let dailySummary = app.staticTexts["appearance.daily.summary"]
        XCTAssertTrue(dailySummary.waitForExistence(timeout: 5))
        let originalDailySummary = dailySummary.label
        let shuffleDaily = app.buttons["appearance.daily.shuffle"]
        scrollToElement(shuffleDaily, in: app)
        shuffleDaily.tap()
        expectation(
            for: NSPredicate(format: "label != %@", originalDailySummary),
            evaluatedWith: dailySummary
        )
        waitForExpectations(timeout: 5)
        scrollToElement(dailyToggle, in: app)
        dailyToggle.tap()

        let highContrastTheme = app.buttons["theme.high-contrast"]
        scrollToElement(highContrastTheme, in: app)
        highContrastTheme.tap()
        XCTAssertEqual(highContrastTheme.value as? String, "Selected")
        let applyTheme = app.buttons["theme.apply"]
        scrollToElement(applyTheme, in: app)
        applyTheme.tap()

        // The icon launch hook awaits the real platform callback before publishing selection.
        let icon = app.buttons["app-icon-classic-green"]
        scrollToElement(icon, in: app)
        XCTAssertEqual(icon.value as? String, "Selected")

        // Relaunch the same isolated session and prove Apply Theme, not just the draft card,
        // persisted the selection through the production AppStorage path.
        app.terminate()
        app = launchApp(sessionID: sessionID)
        openTab("Settings", in: app)
        let persistedAppearanceDestination = app.buttons["settings.appearance.open"]
        scrollToElement(persistedAppearanceDestination, in: app)
        persistedAppearanceDestination.tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 5))
        let persistedTheme = app.buttons["theme.high-contrast"]
        scrollToElement(persistedTheme, in: app)
        XCTAssertEqual(persistedTheme.value as? String, "Selected")
    }

    func testRestoreCompletionAppearsOnceAfterPreviewDismissal() {
        let app = launchApp(backupRestorePreview: true)
        openTab("Settings", in: app)

        XCTAssertTrue(app.navigationBars["Restore Preview"].waitForExistence(timeout: 15))
        app.buttons["backup.restore.confirm"].tap()

        // The completion alert belongs to Settings, so it must not race the preview sheet's
        // dismissal. Its single visible instance proves the queued result was consumed once.
        let completionAlert = app.alerts["Restore complete"]
        XCTAssertTrue(completionAlert.waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Restore Preview"].exists)
        XCTAssertEqual(app.alerts.matching(identifier: "Restore complete").count, 1)
        keepScreenshot(named: "Issue 126 - Restore completion after dismissal", from: app)

        completionAlert.buttons["OK"].tap()
        let alertDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: completionAlert
        )
        XCTAssertEqual(XCTWaiter.wait(for: [alertDismissed], timeout: 5), .completed)
        XCTAssertEqual(app.alerts.matching(identifier: "Restore complete").count, 0)
    }

    func testAccessibilityXXXLShowsLongBrandAndEmptyCollectionAction() {
        let longBrandName = "Northern Lights Extra Sparkling Energy Company"
        let app = launchApp(
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL"
        )
        openTab("Settings", in: app)
        app.buttons["settings.brands-fridge.manage"].tap()

        app.buttons["Add Brand"].tap()
        let nameField = app.textFields["Brand name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText(longBrandName)
        app.buttons["Save"].tap()

        // Cancelling the explicit destructive alert must leave the draft brand unchanged.
        let deleteBrand = app.buttons["Delete \(longBrandName)"]
        scrollToElement(deleteBrand, in: app)
        deleteBrand.tap()
        let cancel = app.alerts.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.buttons["Delete Brand"].exists)
        keepScreenshot(named: "Issue 126 - Explicit brand deletion cancel", from: app)
        cancel.tap()
        XCTAssertTrue(app.staticTexts[longBrandName].waitForExistence(timeout: 5))

        app.buttons["Done"].tap()
        openTab("Fridge", in: app)
        let brand = app.buttons[longBrandName]
        XCTAssertTrue(brand.waitForExistence(timeout: 8))
        XCTAssertTrue(brand.isHittable)
        XCTAssertFalse((brand.value as? String ?? "").isEmpty)
        keepScreenshot(named: "Issue 126 - Full long brand at Accessibility XXXL", from: app)
        brand.tap()

        // An empty custom collection uses intrinsic vertical sizing, keeping its primary action
        // above the floating tab bar and available to both touch and assistive technologies.
        let emptyAction = app.buttons["collection.empty.primary-action"]
        XCTAssertTrue(emptyAction.waitForExistence(timeout: 8))
        XCTAssertTrue(emptyAction.isHittable)
        XCTAssertEqual(emptyAction.label, "Add drink")
        keepScreenshot(named: "Issue 126 - Empty collection CTA at Accessibility XXXL", from: app)
    }

    func testAppearancePolishExposesCompleteThreeByThreeChoices() {
        let app = launchApp()
        openTab("Settings", in: app)

        let appearanceDestination = app.buttons["settings.appearance.open"]
        scrollToElement(appearanceDestination, in: app)
        appearanceDestination.tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 5))

        // Theme samples now describe surfaces and actions, never a theme-owned favourite colour.
        let firstThemeChoice = app.buttons["theme.classic"]
        scrollToElement(firstThemeChoice, in: app)
        keepScreenshot(named: "Issue 94 - Neutral theme preview", from: app)

        // The ninth original icon must be reachable in the final cell of the fixed 3x3 matrix.
        let cherryIcon = app.buttons["app-icon-cherry-red"]
        scrollToElement(cherryIcon, in: app)
        XCTAssertTrue(cherryIcon.exists)
        keepScreenshot(named: "Issue 94 - App icon 3x3 grid", from: app)

        // Both header choices use one shared preview canvas but remain separately identifiable.
        let compactHeader = app.buttons["appearance.header.compact"]
        scrollToElement(compactHeader, in: app)
        XCTAssertTrue(app.buttons["appearance.header.fullHero"].exists)
        XCTAssertTrue(compactHeader.exists)
        keepScreenshot(named: "Issue 94 - Consistent header previews", from: app)

        let shelfToggle = app.switches["appearance.collection-shelf.toggle"]
        scrollToElement(shelfToggle, in: app)
        shelfToggle.tap()

        // Indigo is the ninth stable colour and fills the centre-right cell of the 3x3 matrix.
        let indigo = app.buttons["appearance.favourite-colour.indigo"]
        scrollToElement(indigo, in: app)
        XCTAssertTrue(indigo.exists)
        keepScreenshot(named: "Issue 94 - Favourite colour 3x3 grid", from: app)
    }

    private func launchApp(
        routeURL: String? = nil,
        backupRestorePreview: Bool = false,
        appIconID: String? = nil,
        usesSupportedBrandFixture: Bool = false,
        preferredContentSizeCategory: String? = nil,
        sessionID: String = UUID().uuidString
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        // One UUID owns one fixture store. Tests never reuse or open the simulator's normal store.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = sessionID
        if let routeURL { app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] = routeURL }
        if backupRestorePreview { app.launchEnvironment["SIPPED_TEST_BACKUP_RESTORE_PREVIEW"] = "1" }
        if let appIconID { app.launchEnvironment["SIPPED_TEST_APP_ICON_ID"] = appIconID }
        if usesSupportedBrandFixture {
            app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "supported-defaults"
        }
        if let preferredContentSizeCategory {
            // UIKit consumes this documented testing default before SwiftUI builds the first view.
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", preferredContentSizeCategory]
        }
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        return app
    }

    private func scrollToElement(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        XCTAssertTrue(element.isHittable)
    }

    private func waitForWindow(in app: XCUIApplication, toUseLandscapeLayout: Bool) {
        let window = app.windows.firstMatch
        // Waiting on the actual window bounds avoids capturing a transitional portrait frame
        // merely because stable toolbar elements continued to exist during device rotation.
        let settledBounds = NSPredicate { object, _ in
            guard let element = object as? XCUIElement else { return false }
            let isLandscape = element.frame.width > element.frame.height
            return isLandscape == toUseLandscapeLayout
        }
        let result = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: settledBounds, object: window)],
            timeout: 8
        )
        XCTAssertEqual(result, .completed)
    }

    private func openTab(_ title: String, in app: XCUIApplication) {
        let tab = mainTabButton(title, in: app)
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        // The fixture's first tab switch may mount a sheet immediately (for example the restore
        // preview), so callers wait for their destination rather than depending on a transient
        // selected trait while that presentation is animating.
        _ = app.navigationBars[title].waitForExistence(timeout: 5)
    }

    private func mainTabButton(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let compactTab = app.tabBars.buttons[title]
        if compactTab.exists { return compactTab }
        // iPad's adaptive SwiftUI TabView renders the same three labelled destinations in a top
        // bar that XCTest exposes as ordinary buttons rather than a UITabBar.
        return app.buttons[title].firstMatch
    }

    private func keepScreenshot(named name: String, from app: XCUIApplication) {
        // Persistent attachments make the issue's visual acceptance criteria reviewable from the
        // xcresult without adding transient simulator screenshots to the repository.
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
