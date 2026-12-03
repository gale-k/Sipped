#if os(iOS)
import XCTest

// Existing device journeys keep their exact iOS behaviour while the issue #127 test file supplies
// independent macOS-only journeys when the target is explicitly built for My Mac.
final class MultiBrandUserJourneysUITests: XCTestCase {
    private let auroraBrandID = "11111111-1111-4111-8111-111111111111"
    private let summitBrandID = "22222222-2222-4222-8222-222222222222"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testThreeTabShellAndFridgeFeatureSheets() {
        // A user-created fixture makes the scope sheet deterministic while the unique session
        // keeps the UI journey isolated from the simulator's normal store.
        let app = launchApp(usesUserCreatedBrandFixture: true)

        // Only permanent destinations belong to the root tab bar; the removed feature names must
        // not survive as hidden items that VoiceOver or restoration could still select.
        for tab in ["Fridge", "Stats", "Settings"] {
            XCTAssertTrue(mainTabButton(tab, in: app).waitForExistence(timeout: 15), "Missing \(tab) tab")
        }
        XCTAssertEqual(app.tabBars.buttons.count, 3)
        XCTAssertFalse(app.tabBars.buttons["Log"].exists)
        XCTAssertFalse(app.tabBars.buttons["Random"].exists)
        XCTAssertTrue(app.navigationBars["Your fridge"].exists)
        XCTAssertFalse(app.navigationBars["Sipped"].exists)

        let logAction = app.buttons["Log a new can"]
        let timelineAction = app.buttons["Open timeline"]
        let randomAction = app.buttons["Choose a random drink"]
        XCTAssertTrue(logAction.waitForExistence(timeout: 5))
        XCTAssertTrue(timelineAction.waitForExistence(timeout: 5))
        XCTAssertTrue(randomAction.waitForExistence(timeout: 5))
        // Compact actions stay on one row and retain the same full-height tap target.
        XCTAssertEqual(logAction.frame.midY, timelineAction.frame.midY, accuracy: 1)
        XCTAssertEqual(logAction.frame.midY, randomAction.frame.midY, accuracy: 1)
        XCTAssertLessThanOrEqual(logAction.frame.height, 60)
        XCTAssertLessThanOrEqual(timelineAction.frame.height, 60)
        XCTAssertLessThanOrEqual(randomAction.frame.height, 60)

        // The Fridge opens the existing new-can form directly, then uniquely lets this entry point
        // change the durable brand before Save without altering other fixed-brand forms.
        logAction.tap()
        XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 5))
        let brandPicker = app.descendants(matching: .any)["can-form.brand"]
        XCTAssertTrue(brandPicker.waitForExistence(timeout: 5))
        XCTAssertEqual(brandPicker.value as? String, "Aurora Energy")
        brandPicker.tap()
        let summitLogOption = app.buttons["Summit Charge"]
        XCTAssertTrue(summitLogOption.waitForExistence(timeout: 5))
        summitLogOption.tap()
        XCTAssertEqual(brandPicker.value as? String, "Summit Charge")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Your fridge"].waitForExistence(timeout: 5))

        XCTAssertTrue(timelineAction.waitForExistence(timeout: 5))
        timelineAction.tap()
        XCTAssertTrue(app.navigationBars["Drink Log"].waitForExistence(timeout: 5))
        let yearReviewAction = app.buttons["Year in Review"]
        let monthlyReportAction = app.buttons["Monthly report"]
        XCTAssertTrue(yearReviewAction.waitForExistence(timeout: 5))
        XCTAssertTrue(monthlyReportAction.waitForExistence(timeout: 5))
        // Both reports belong to the same top-right toolbar group rather than splitting Year in
        // Review onto the leading side of the Timeline navigation bar.
        XCTAssertEqual(yearReviewAction.frame.midY, monthlyReportAction.frame.midY, accuracy: 1)
        XCTAssertGreaterThan(yearReviewAction.frame.midX, app.frame.midX)
        XCTAssertGreaterThan(monthlyReportAction.frame.midX, app.frame.midX)
        let switcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(switcher.waitForExistence(timeout: 5))
        switcher.tap()

        // The current iPhone control is an anchored system Menu rather than the retired
        // navigation sheet. Selecting the already-active brand dismisses it without changing scope.
        let auroraOption = app.buttons["Aurora Energy"]
        XCTAssertTrue(auroraOption.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["All Enabled Brands"].exists)
        auroraOption.tap()
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["Your fridge"].waitForExistence(timeout: 5))

        XCTAssertTrue(randomAction.waitForExistence(timeout: 5))
        randomAction.tap()
        XCTAssertTrue(app.navigationBars["Random"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["Your fridge"].waitForExistence(timeout: 5))

        let accessibilityApp = launchApp(
            usesUserCreatedBrandFixture: true,
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL"
        )
        // At the largest accessibility category the actions reflow vertically but retain their
        // full semantic labels and usable hit targets above the same three-item tab bar.
        XCTAssertTrue(accessibilityApp.buttons["Log a new can"].waitForExistence(timeout: 8))
        XCTAssertTrue(accessibilityApp.buttons["Log a new can"].isHittable)
        XCTAssertTrue(accessibilityApp.buttons["Open timeline"].isHittable)
        XCTAssertTrue(accessibilityApp.buttons["Choose a random drink"].isHittable)
        XCTAssertEqual(accessibilityApp.tabBars.buttons.count, 3)
    }

    func testNutritionBoundsBlockSaveAndPersistCorrectedValues() {
        // The reusable session permits a second process to verify the saved fields while keeping
        // both launches isolated from the simulator's normal collection and preferences.
        let sessionID = UUID().uuidString
        let app = launchApp(usesUserCreatedBrandFixture: true, sessionID: sessionID)
        app.buttons["Log a new can"].tap()
        let name = app.textFields["Can name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Nutrition bounds")
        let advanced = app.buttons["can-form.advanced-metadata"]
        scrollToElement(advanced, in: app)
        advanced.tap()
        let save = app.navigationBars.buttons["Save"]
        XCTAssertTrue(save.isEnabled)

        let cases = [
            ("can.form.caffeine", "10001", "10000"),
            ("can.form.taurine", "100001", "100000"),
            ("can.form.sugar", "1001", "1000")
        ]
        for (identifier, invalid, valid) in cases {
            let field = app.textFields[identifier]
            scrollToElement(field, in: app)
            field.tap()
            field.typeText(invalid)
            XCTAssertFalse(save.isEnabled, "Unsafe \(identifier) must block Save")
            // Correct the same draft rather than cancelling, proving validation recovers without
            // discarding the person's other metadata or silently converting the value to nil.
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: invalid.count) + valid)
            XCTAssertTrue(save.isEnabled, "The inclusive upper bound must be accepted")
        }
        keepScreenshot(named: "Issue 287 - Valid nutrition bounds", from: app)
        save.tap()
        XCTAssertTrue(app.staticTexts["Your fridge"].waitForExistence(timeout: 8))
        app.terminate()

        let relaunched = launchApp(routeURL: "sipped://v1/brand/\(auroraBrandID)/collection",
                                  usesUserCreatedBrandFixture: true, sessionID: sessionID)
        let record = relaunched.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Nutrition bounds")).firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 8))
        record.tap()
        XCTAssertTrue(relaunched.buttons["Edit"].waitForExistence(timeout: 5))
        relaunched.buttons["Edit"].tap()
        let savedAdvanced = relaunched.buttons["can-form.advanced-metadata"]
        scrollToElement(savedAdvanced, in: relaunched)
        savedAdvanced.tap()
        for (identifier, _, valid) in cases {
            let field = relaunched.textFields[identifier]
            scrollToElement(field, in: relaunched)
            XCTAssertEqual(field.value as? String, valid)
        }
        relaunched.buttons["Cancel"].tap()
    }

    func testRatingPromptsStayOptionalStableAndRatingNeutralAtCompactAndAccessibilitySizes() throws {
        let app = launchApp(usesUserCreatedBrandFixture: true)
        app.buttons["Log a new can"].tap()
        XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 5))

        let helpToggle = app.buttons["can-form.rating-help.toggle"]
        scrollToElement(helpToggle, in: app)
        XCTAssertEqual(helpToggle.label, "Help me rate this")
        XCTAssertFalse(app.descendants(matching: .any)["can-form.rating-help.card"].exists)

        let mainRating = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier == %@ AND label == %@",
                "can-form.rating.standard",
                "Main Rating"
            )
        ).firstMatch
        XCTAssertTrue(mainRating.waitForExistence(timeout: 5))
        let originalRatingValue = mainRating.value as? String
        XCTAssertEqual(originalRatingValue, "Not rated")

        helpToggle.tap()
        let prompt = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "can-form.rating-help.prompt.")
        ).firstMatch
        let anotherPrompt = app.buttons["can-form.rating-help.another"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertTrue(anotherPrompt.waitForExistence(timeout: 5))
        let firstPrompt = prompt.label
        let firstPromptID = prompt.identifier
        keepScreenshot(named: "Issue 230 - Compact rating prompt", from: app)

        // Scrolling forces redraw work without advancing the transient stable prompt selection.
        app.swipeDown()
        scrollToElement(prompt, in: app)
        XCTAssertEqual(prompt.label, firstPrompt)
        scrollToElement(anotherPrompt, in: app)
        anotherPrompt.tap()
        let advancedPrompt = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@ AND identifier != %@",
                "can-form.rating-help.prompt.",
                firstPromptID
            )
        ).firstMatch
        XCTAssertTrue(advancedPrompt.waitForExistence(timeout: 5))
        XCTAssertNotEqual(advancedPrompt.label, firstPrompt)
        XCTAssertEqual(mainRating.value as? String, originalRatingValue)

        // The category menu gives keyboard and assistive-technology users a way to ask for help
        // before selecting a star; its action changes context but no form value.
        let categoryMenu = app.buttons["can-form.rating-help.category"]
        scrollToElement(categoryMenu, in: app)
        categoryMenu.tap()
        let tasteOption = app.buttons["Taste"]
        XCTAssertTrue(tasteOption.waitForExistence(timeout: 5))
        tasteOption.tap()
        let tastePrompt = app.descendants(matching: .any)[
            "can-form.rating-help.prompt.taste.balance"
        ]
        XCTAssertTrue(tastePrompt.waitForExistence(timeout: 5))
        XCTAssertTrue(tastePrompt.label.hasPrefix("Rating prompt for Taste:"), tastePrompt.label)
        XCTAssertEqual(mainRating.value as? String, originalRatingValue)

        scrollToElement(helpToggle, in: app)
        helpToggle.tap()
        XCTAssertFalse(app.descendants(matching: .any)["can-form.rating-help.card"].exists)
        app.buttons["Cancel"].tap()

        // Cancelling and reopening proves disclosure state is not persisted beyond this form.
        XCTAssertTrue(app.buttons["Log a new can"].waitForExistence(timeout: 5))
        app.buttons["Log a new can"].tap()
        let reopenedHelp = app.buttons["can-form.rating-help.toggle"]
        scrollToElement(reopenedHelp, in: app)
        XCTAssertEqual(reopenedHelp.label, "Help me rate this")
        app.buttons["Cancel"].tap()
        app.terminate()

        let accessibilityApp = launchApp(
            usesUserCreatedBrandFixture: true,
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL"
        )
        accessibilityApp.buttons["Log a new can"].tap()
        let accessibilityToggle = accessibilityApp.buttons["can-form.rating-help.toggle"]
        scrollToElement(accessibilityToggle, in: accessibilityApp)
        accessibilityToggle.tap()

        let accessibilityCard = accessibilityApp.descendants(matching: .any)[
            "can-form.rating-help.card"
        ]
        let accessibilityPrompt = accessibilityApp.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "can-form.rating-help.prompt.")
        ).firstMatch
        let accessibilityAnother = accessibilityApp.buttons["can-form.rating-help.another"]
        scrollToElement(accessibilityAnother, in: accessibilityApp)
        XCTAssertTrue(accessibilityCard.waitForExistence(timeout: 5))
        XCTAssertTrue(accessibilityPrompt.exists)
        XCTAssertTrue(accessibilityAnother.isHittable)
        XCTAssertGreaterThan(accessibilityPrompt.frame.height, 0)
        XCTAssertGreaterThanOrEqual(
            accessibilityCard.frame.minX,
            accessibilityApp.windows.firstMatch.frame.minX
        )
        XCTAssertLessThanOrEqual(
            accessibilityCard.frame.maxX,
            accessibilityApp.windows.firstMatch.frame.maxX
        )
        keepScreenshot(named: "Issue 230 - Accessibility XXXL rating prompt", from: accessibilityApp)

        // The native controls retain labels, hit regions and unclipped text at the largest size.
        try accessibilityApp.performAccessibilityAudit(
            for: [.dynamicType, .textClipped, .hitRegion]
        ) { issue in
            let identifier = issue.element?.identifier ?? ""
            return !identifier.hasPrefix("can-form.rating-help")
        }
    }

    func testPrimaryContentEdgesStayAlignedAcrossMainTabs() {
        // Populated fixture data guarantees that Fridge and Stats both expose real primary cards,
        // while the Settings collection card is the unchanged visual reference from issue #137.
        let app = launchApp(usesUserCreatedBrandFixture: true)
        let fridgeContent = app.descendants(matching: .any)["fridge.legacy"]
        XCTAssertTrue(fridgeContent.waitForExistence(timeout: 8))
        let fridgeFrame = fridgeContent.frame
        keepScreenshot(named: "Issue 137 - Fridge alignment", from: app)

        openTab("Stats", in: app)
        let statsContent = app.descendants(matching: .any)["stats.filters"]
        XCTAssertTrue(statsContent.waitForExistence(timeout: 8))
        let statsFrame = statsContent.frame
        keepScreenshot(named: "Issue 137 - Stats alignment", from: app)

        openTab("Settings", in: app)
        let settingsContent = app.descendants(matching: .any)["settings.collection"]
        XCTAssertTrue(settingsContent.waitForExistence(timeout: 8))
        let settingsFrame = settingsContent.frame
        keepScreenshot(named: "Issue 137 - Settings alignment", from: app)

        // A one-point tolerance accommodates pixel rounding across simulator scale factors while
        // still catching the former 16-versus-28-point inset jump and uncapped desktop growth.
        for (name, frame) in [("Fridge", fridgeFrame), ("Stats", statsFrame)] {
            XCTAssertEqual(frame.minX, settingsFrame.minX, accuracy: 1, "\(name) left edge")
            XCTAssertEqual(frame.maxX, settingsFrame.maxX, accuracy: 1, "\(name) right edge")
        }
    }

    func testMissingDataOpensDedicatedSettingsPage() {
        let app = launchApp(usesUserCreatedBrandFixture: true)
        openTab("Settings", in: app)

        // Missing Data is now a destination row rather than an inline disclosure card.
        let missingDataDestination = app.buttons["settings.missing-data.open"]
        scrollToElement(missingDataDestination, in: app)
        missingDataDestination.tap()

        XCTAssertTrue(app.navigationBars["Missing Data"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["brand-scope.switcher"].exists)
        XCTAssertTrue(app.buttons["settings.missing-data.image"].exists)
        XCTAssertTrue(app.buttons["settings.missing-data.story"].exists)

        // Summit has Stories disabled in the fixture, so switching brand removes that maintenance
        // field rather than leaving behind an irrelevant zero-count row.
        let switcher = app.buttons["brand-scope.switcher"]
        switcher.tap()
        XCTAssertTrue(app.buttons["Summit Charge"].waitForExistence(timeout: 5))
        app.buttons["Summit Charge"].tap()
        let storyRow = app.buttons["settings.missing-data.story"]
        let storyIsHidden = NSPredicate { object, _ in
            guard let element = object as? XCUIElement else { return false }
            return !element.exists
        }
        XCTAssertEqual(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: storyIsHidden, object: storyRow)],
                timeout: 5
            ),
            .completed
        )
        XCTAssertTrue(app.navigationBars["Missing Data"].exists)
    }

    func testTagsVisuallySeparateBrandAndSharedScopes() {
        let app = launchApp(usesUserCreatedBrandFixture: true)
        openTab("Settings", in: app)

        let tagsDestination = app.buttons["settings.tags.open"]
        scrollToElement(tagsDestination, in: app)
        tagsDestination.tap()
        XCTAssertTrue(app.navigationBars["Tags"].waitForExistence(timeout: 5))

        let editionSection = app.staticTexts["Editions"]
        let flavourSection = app.staticTexts["Flavours"]
        let sharedSeparator = app.descendants(matching: .any)["settings.tags.shared-separator"]
        let specialSection = app.staticTexts["Special"]
        scrollToElement(sharedSeparator, in: app)

        // The labelled rule must remain between both brand-owned cards and the global Special
        // card, making the persistence boundary visible without duplicating either tag list.
        for element in [editionSection, flavourSection, sharedSeparator, specialSection] {
            XCTAssertTrue(element.exists)
        }
        XCTAssertLessThan(editionSection.frame.minY, flavourSection.frame.minY)
        XCTAssertLessThan(flavourSection.frame.minY, sharedSeparator.frame.minY)
        XCTAssertLessThan(sharedSeparator.frame.minY, specialSection.frame.minY)
        XCTAssertEqual(sharedSeparator.label, "Shared across all brands")
        keepScreenshot(named: "Tags - brand and shared separator", from: app)
    }

    func testTagTypesCollapseIndependently() {
        let app = launchApp(usesUserCreatedBrandFixture: true)
        openTab("Settings", in: app)

        let tagsDestination = app.buttons["settings.tags.open"]
        scrollToElement(tagsDestination, in: app)
        tagsDestination.tap()
        XCTAssertTrue(app.navigationBars["Tags"].waitForExistence(timeout: 5))

        let editionDisclosure = app.buttons["settings.tags.edition.disclosure"]
        let flavourDisclosure = app.buttons["settings.tags.flavour.disclosure"]
        let editionNameField = app.textFields["New edition tag"]
        XCTAssertTrue(editionDisclosure.waitForExistence(timeout: 5))
        XCTAssertTrue(flavourDisclosure.exists)
        XCTAssertFalse(editionNameField.exists)
        XCTAssertEqual(editionDisclosure.value as? String, "Collapsed")
        XCTAssertEqual(flavourDisclosure.value as? String, "Collapsed")

        // Expanding Editions reveals only its editor; Flavours remains independently collapsed.
        editionDisclosure.tap()
        XCTAssertEqual(editionDisclosure.value as? String, "Expanded")
        XCTAssertTrue(editionNameField.waitForExistence(timeout: 2))
        XCTAssertEqual(flavourDisclosure.value as? String, "Collapsed")
        XCTAssertFalse(app.textFields["New flavour tag"].exists)

        editionDisclosure.tap()
        XCTAssertEqual(editionDisclosure.value as? String, "Collapsed")
        XCTAssertFalse(editionNameField.exists)
    }

    func testDataManagementSettingsGroupsSyncBackupAndDangerZone() {
        let app = launchApp(usesUserCreatedBrandFixture: true)
        openTab("Settings", in: app)

        let dataManagement = app.buttons["settings.data-management.open"]
        scrollToElement(dataManagement, in: app)
        dataManagement.tap()
        XCTAssertTrue(app.navigationBars["Data Management"].waitForExistence(timeout: 5))

        // The standalone page proves the three existing data-management surfaces are presented
        // together without changing their individual controls.
        XCTAssertTrue(app.staticTexts["iCloud Sync"].exists)
        XCTAssertTrue(app.staticTexts["Backup & Restore"].exists)
        XCTAssertTrue(app.buttons["Danger Zone"].exists)
        XCTAssertFalse(app.buttons["Delete Entire Collection"].exists)
    }

    func testSettingsDestinationsShareThePresentationContract() {
        verifySettingsPresentationContract(
            preferredContentSizeCategory: nil,
            screenshotSuffix: ""
        )
    }

    func testSettingsDestinationsShareThePresentationContractAtLargeDynamicType() {
        verifySettingsPresentationContract(
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL",
            screenshotSuffix: " - Large Type"
        )
    }

    private func verifySettingsPresentationContract(
        preferredContentSizeCategory: String?,
        screenshotSuffix: String
    ) {
        // Running the same public journey at normal and accessibility sizes catches both visual
        // drift and controls that stop reflowing while preserving one set of navigation assertions.
        let app = launchApp(
            usesUserCreatedBrandFixture: true,
            preferredContentSizeCategory: preferredContentSizeCategory
        )
        openTab("Settings", in: app)

        let destinations = [
            ("settings.brand-fridge.open", "Brand & Fridge", "settings.page.brand-fridge"),
            ("settings.appearance.open", "Appearance", "settings.page.appearance"),
            ("settings.defaults.open", "Defaults", "settings.page.defaults"),
            ("settings.tags.open", "Tags", "settings.page.tags"),
            ("settings.missing-data.open", "Missing Data", "settings.page.missing-data"),
            ("settings.expeditions.open", "Expeditions", "settings.page.expeditions"),
            ("settings.notifications.open", "Notifications", "settings.page.notifications"),
            ("settings.data-management.open", "Data Management", "settings.page.data-management"),
        ]

        for (rowIdentifier, title, pageIdentifier) in destinations {
            // The journey uses the same public navigation rows a person uses, then verifies the
            // shared page seam and retains representative top/bottom screenshots in the xcresult.
            let destination = app.buttons[rowIdentifier]
            scrollToElement(destination, in: app)
            destination.tap()

            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            let page = app.descendants(matching: .any)[pageIdentifier]
            XCTAssertTrue(page.waitForExistence(timeout: 5), "Missing shared page for \(title)")
            keepScreenshot(named: "Issue 179 - \(title)\(screenshotSuffix) top", from: app)

            app.swipeUp()
            keepScreenshot(named: "Issue 179 - \(title)\(screenshotSuffix) lower", from: app)

            let backButton = app.navigationBars[title].buttons["Settings"]
            XCTAssertTrue(backButton.waitForExistence(timeout: 5))
            backButton.tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        }
    }

    func testExpeditionsSettingsOffersPackImportForEachBrand() {
        let app = launchApp(usesUserCreatedBrandFixture: true)
        openTab("Settings", in: app)

        // The root row opens one page that combines Home Base with every enabled brand.
        let expeditionsDestination = app.buttons["settings.expeditions.open"]
        scrollToElement(expeditionsDestination, in: app)
        expeditionsDestination.tap()

        XCTAssertTrue(app.navigationBars["Expeditions"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Home Base"].exists)
        let auroraExpeditions = app.buttons["settings.expeditions.brand.\(auroraBrandID)"]
        let summitExpeditions = app.buttons["settings.expeditions.brand.\(summitBrandID)"]
        XCTAssertTrue(auroraExpeditions.exists)
        XCTAssertTrue(summitExpeditions.exists)

        auroraExpeditions.tap()
        XCTAssertTrue(app.buttons["Import Pack"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Aurora Energy"].exists)
    }

    func testExpeditionPasteImportMapsCanonicalRedBullToUUIDBackedBrand() {
        let sessionID = UUID().uuidString
        let app = launchApp(sessionID: sessionID)
        openTab("Settings", in: app)

        // Creating Red Bull through the public editor guarantees this owner receives an ordinary
        // UUID instead of the retained compatibility ID used by historical installations.
        let brandAndFridge = app.buttons["settings.brand-fridge.open"]
        scrollToElement(brandAndFridge, in: app)
        brandAndFridge.tap()
        app.buttons["brand-fridge.manage"].tap()
        app.buttons["brand-fridge.add"].tap()
        let newNameField = app.textFields["Brand name"]
        XCTAssertTrue(newNameField.waitForExistence(timeout: 8))
        newNameField.tap()
        newNameField.typeText("Red Bull")
        app.buttons["Save"].tap()
        let saveBrandChanges = app.buttons["brand-settings.save"]
        scrollToElement(saveBrandChanges, in: app)
        saveBrandChanges.tap()

        let settingsBack = app.navigationBars["Brand & Fridge"].buttons["Settings"]
        XCTAssertTrue(settingsBack.waitForExistence(timeout: 5))
        settingsBack.tap()
        let expeditionsDestination = app.buttons["settings.expeditions.open"]
        scrollToElement(expeditionsDestination, in: app)
        expeditionsDestination.tap()
        // The owner UUID is intentionally opaque, so query the sole staged brand destination by
        // its stable identifier prefix instead of deriving identity from the visible name.
        let redBullExpeditions = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "settings.expeditions.brand.")
        ).firstMatch
        XCTAssertTrue(redBullExpeditions.waitForExistence(timeout: 8))
        redBullExpeditions.tap()

        // Both file and paste routes share acceptAnalysis; paste avoids automating the system Files
        // picker while still proving the complete decode, validation, assignment and import flow.
        app.buttons["expedition.import.menu"].tap()
        let pasteAction = app.buttons["expedition.import.paste"]
        XCTAssertTrue(pasteAction.waitForExistence(timeout: 5))
        pasteAction.tap()
        let editor = app.textViews["expedition.import.paste.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(
            """
            {
              "schemaVersion": 2,
              "brandID": "red-bull",
              "packID": "red-bull:issue-183-ui",
              "packType": "custom",
              "title": "Issue 183 Red Bull Pack",
              "lastUpdated": "2026-08-01",
              "sourceNotes": "Deterministic UI-test fixture.",
              "items": [
                {
                  "itemID": "issue-183-drink",
                  "globalDrinkKey": "red-bull:issue-183-drink",
                  "canonicalName": "Issue 183 Drink",
                  "brand": "Red Bull",
                  "aliases": [],
                  "availability": "current",
                  "rarity": "common",
                  "priority": 1,
                  "bestStores": [],
                  "notes": ""
                }
              ]
            }
            """
        )
        app.buttons["expedition.import.paste.preview"].tap()

        let sourceIdentity = app.staticTexts["expedition.import.preview.source"]
        let destinationIdentity = app.staticTexts["expedition.import.preview.destination"]
        XCTAssertTrue(sourceIdentity.waitForExistence(timeout: 8))
        XCTAssertEqual(sourceIdentity.label, "Pack identity: Red Bull (red-bull)")
        XCTAssertEqual(destinationIdentity.label, "Import into: Red Bull")
        XCTAssertTrue(app.descendants(matching: .any)[
            "expedition.import.preview.assignment-warning"
        ].exists)
        let confirmImport = app.buttons["expedition.import.preview.confirm"]
        XCTAssertEqual(confirmImport.label, "Import into Red Bull")
        confirmImport.tap()
        XCTAssertTrue(app.alerts["Expedition Packs"].waitForExistence(timeout: 8))
        app.alerts["Expedition Packs"].buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["Issue 183 Red Bull Pack"].waitForExistence(timeout: 8))

        app.terminate()
        let relaunched = launchApp(sessionID: sessionID)
        openTab("Settings", in: relaunched)
        let reopenedBrandAndFridge = relaunched.buttons["settings.brand-fridge.open"]
        scrollToElement(reopenedBrandAndFridge, in: relaunched)
        reopenedBrandAndFridge.tap()
        relaunched.buttons["brand-fridge.manage"].tap()
        let editBrand = relaunched.buttons["Edit Red Bull"]
        XCTAssertTrue(editBrand.waitForExistence(timeout: 8))
        editBrand.tap()
        let existingNameField = relaunched.textFields["Brand name"]
        XCTAssertTrue(existingNameField.waitForExistence(timeout: 5))
        existingNameField.tap()
        // Delete the current value through the keyboard so this remains independent of the
        // locale- and OS-specific edit-menu presentation used by long-press selection.
        let currentName = existingNameField.value as? String ?? ""
        existingNameField.typeText(
            String(repeating: XCUIKeyboardKey.delete.rawValue, count: currentName.count)
        )
        existingNameField.typeText("Red Bull Renamed")
        relaunched.buttons["Save"].tap()
        let saveRenamedBrand = relaunched.buttons["brand-settings.save"]
        scrollToElement(saveRenamedBrand, in: relaunched)
        saveRenamedBrand.tap()

        // A presentation-only rename must not alter either side of the confirmed source/owner pair.
        let renamedSettingsBack = relaunched.navigationBars["Brand & Fridge"].buttons["Settings"]
        XCTAssertTrue(renamedSettingsBack.waitForExistence(timeout: 5))
        renamedSettingsBack.tap()
        let reopenedExpeditionsDestination = relaunched.buttons["settings.expeditions.open"]
        scrollToElement(reopenedExpeditionsDestination, in: relaunched)
        reopenedExpeditionsDestination.tap()
        let renamedBrandExpeditions = relaunched.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "settings.expeditions.brand.")
        ).firstMatch
        XCTAssertTrue(renamedBrandExpeditions.waitForExistence(timeout: 8))
        XCTAssertTrue(renamedBrandExpeditions.label.hasPrefix("Red Bull Renamed"))
        renamedBrandExpeditions.tap()
        XCTAssertTrue(relaunched.staticTexts["Issue 183 Red Bull Pack"].waitForExistence(timeout: 8))
    }

    func testDefaultsRequireABrandAndScopeOverallAndEditionControls() {
        let app = launchApp(usesUserCreatedBrandFixture: true)
        openTab("Settings", in: app)

        let defaultsDestination = app.buttons["settings.defaults.open"]
        scrollToElement(defaultsDestination, in: app)
        defaultsDestination.tap()

        XCTAssertTrue(app.navigationBars["Defaults"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[
            "Choose a brand to edit its overall and edition defaults."
        ].exists)
        XCTAssertFalse(app.steppers["settings.defaults.price"].exists)

        // Choosing Aurora reveals only Aurora's overall values and its saved Reserve edition.
        let brandPicker = app.descendants(matching: .any)["settings.defaults.brand"]
        XCTAssertTrue(brandPicker.waitForExistence(timeout: 5))
        brandPicker.tap()
        XCTAssertTrue(app.buttons["Aurora Energy"].waitForExistence(timeout: 5))
        app.buttons["Aurora Energy"].tap()

        XCTAssertTrue(app.steppers["settings.defaults.price"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["settings.defaults.size"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["settings.defaults.edition"].exists)
        XCTAssertTrue(app.staticTexts["Reserve"].exists)
        XCTAssertTrue(app.staticTexts[
            "Starter price and can size for Aurora Energy"
        ].exists)

        // Changing scope must replace Aurora's Edition list with Summit's independent values.
        brandPicker.tap()
        XCTAssertTrue(app.buttons["Summit Charge"].waitForExistence(timeout: 5))
        app.buttons["Summit Charge"].tap()

        XCTAssertTrue(app.staticTexts[
            "Starter price and can size for Summit Charge"
        ].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[
            "Add an Edition tag before setting custom caffeine, taurine, and sugar values."
        ].exists)
        XCTAssertFalse(app.staticTexts["Reserve"].exists)
    }

    func testStatsPresentationReviewScreenshots() {
        // Reuse deterministic records for matching before/after screenshots; every run owns an
        // isolated store and keeps the same appearance, content size, and navigation checkpoints.
        let app = launchApp(
            additionalLaunchArguments: ["-sippedAppearanceMode", "dark"],
            additionalLaunchEnvironment: ["SIPPED_TEST_BRAND_FIXTURE": "stats-performance-small"]
        )
        openTab("Stats", in: app)
        app.buttons["brand-scope.switcher"].tap()
        app.buttons["Aurora Energy"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["stats.filters"].waitForExistence(timeout: 10))
        keepScreenshot(named: "Stats review - single brand overview", from: app)
        let tasteDNA = app.descendants(matching: .any)["stats.taste-dna"]
        scrollToElement(tasteDNA, in: app)
        keepScreenshot(named: "Stats review - rating insights", from: app)
        scrollToElement(app.buttons["Sip Happens Calendar"], in: app)
        keepScreenshot(named: "Stats review - activity", from: app)

        // Changing scope rebuilds membership through the production selector, not a test shortcut.
        app.buttons["brand-scope.switcher"].tap()
        app.buttons["All Enabled Brands"].tap()
        for _ in 0..<8 { app.swipeDown() }
        XCTAssertTrue(app.buttons["Scoped Overview"].waitForExistence(timeout: 10))
        keepScreenshot(named: "Stats review - combined overview", from: app)
    }

    func testStatsLayoutCanHideReorderPersistAndResetSections() {
        let app = launchApp(additionalLaunchEnvironment: [
            "SIPPED_TEST_BRAND_FIXTURE": "stats-performance-small"
        ])
        openTab("Settings", in: app)
        let layoutButton = app.buttons["settings.stats-layout.open"]
        scrollToElement(layoutButton, in: app)
        layoutButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.page.stats-layout"]
            .waitForExistence(timeout: 8))
        keepScreenshot(named: "Stats layout - default", from: app)

        let tasteToggle = app.switches["settings.stats-layout.enabled.taste"]
        XCTAssertTrue(tasteToggle.waitForExistence(timeout: 5))
        // At the standard text size, reordering shares each toggle's row rather than adding a
        // second button row. Verify the rendered rows stay compact as well as testing the drag.
        XCTAssertLessThanOrEqual(tasteToggle.frame.height, 90)
        // A native editing list exposes the whole cell as a switch, but only its actual switch
        // control toggles. Tap the trailing control before verifying drag preserves that choice.
        tasteToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        XCTAssertEqual(tasteToggle.value as? String, "0")
        let comparisonToggle = app.switches["settings.stats-layout.enabled.comparisons"]
        let activityToggle = app.switches["settings.stats-layout.enabled.activity"]
        // XCTest exposes the switch's frame as the full cell, including the native reorder area.
        // Drag inside its trailing edge so the gesture grabs the handle rather than the screen.
        let handle = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: comparisonToggle.frame.maxX - 24, dy: comparisonToggle.frame.midY)
        )
        let destination = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: comparisonToggle.frame.maxX - 24, dy: activityToggle.frame.minY)
        )
        handle.press(forDuration: 0.5, thenDragTo: destination)
        XCTAssertLessThan(
            app.switches["settings.stats-layout.enabled.comparisons"].frame.minY,
            app.switches["settings.stats-layout.enabled.activity"].frame.minY
        )
        keepScreenshot(named: "Stats layout - customized", from: app)

        // Relaunch through the same isolated defaults suite to prove the settings survive process
        // recreation before Stats reads the customized order and visibility.
        app.terminate()
        app.launch()
        openTab("Settings", in: app)
        let relaunchedLayoutButton = app.buttons["settings.stats-layout.open"]
        scrollToElement(relaunchedLayoutButton, in: app)
        relaunchedLayoutButton.tap()
        let restoredTaste = app.switches["settings.stats-layout.enabled.taste"]
        XCTAssertTrue(restoredTaste.waitForExistence(timeout: 5))
        XCTAssertEqual(restoredTaste.value as? String, "0")
        XCTAssertLessThan(
            app.switches["settings.stats-layout.enabled.comparisons"].frame.minY,
            app.switches["settings.stats-layout.enabled.activity"].frame.minY
        )

        openTab("Stats", in: app)
        // The comparison heading is deliberately short and a full-speed swipe can skip past its
        // accessibility frame. The chart is a larger stable member of the same reordered group.
        let comparisonChart = app.descendants(matching: .any)["stats.rating-histogram-chart"]
        for _ in 0..<8 where !comparisonChart.exists { app.swipeUp() }
        XCTAssertTrue(comparisonChart.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["stats.section.taste"].exists)

        openTab("Settings", in: app)
        // Tab navigation retains the Settings path, so returning lands on Stats Layout itself.
        let reset = app.buttons["settings.stats-layout.reset"]
        scrollToElement(reset, in: app)
        reset.tap()
        XCTAssertEqual(app.switches["settings.stats-layout.enabled.taste"].value as? String, "1")
        XCTAssertLessThan(
            app.switches["settings.stats-layout.enabled.taste"].frame.minY,
            app.switches["settings.stats-layout.enabled.activity"].frame.minY
        )
    }

    func testStatsLayoutAccessibilityPresentation() {
        let app = launchApp(preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL")
        openTab("Settings", in: app)
        let layoutButton = app.buttons["settings.stats-layout.open"]
        scrollToElement(layoutButton, in: app)
        layoutButton.tap()
        let tasteToggle = app.switches["settings.stats-layout.enabled.taste"]
        XCTAssertTrue(tasteToggle.waitForExistence(timeout: 8))
        XCTAssertLessThanOrEqual(tasteToggle.frame.maxX, app.windows.firstMatch.frame.maxX)
        // Move the long section header above the viewport so the large-text evidence includes
        // the actual row and its toggle/drag handle rather than only the introductory text.
        app.swipeUp(velocity: .slow)
        keepScreenshot(named: "Stats layout - accessibility", from: app)
    }

    func testStatsFiltersAndRangeKeepTheirMeaning() {
        let app = launchApp(additionalLaunchEnvironment: [
            "SIPPED_TEST_BRAND_FIXTURE": "stats-performance-small"
        ])
        openTab("Stats", in: app)
        // The scope controls should appear before the all-time overview on the populated page.
        let filters = app.descendants(matching: .any)["stats.filters"].firstMatch
        let summary = app.descendants(matching: .any)["stats.summary"].firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 8))
        XCTAssertTrue(summary.waitForExistence(timeout: 8))
        XCTAssertLessThan(filters.frame.minY, summary.frame.minY)
        let range = app.buttons["stats.range"]
        scrollToElement(range, in: app)
        range.tap()
        app.buttons["This Month"].tap()
        XCTAssertTrue(app.buttons["Time-range view"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["stats.summary"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["stats.taste-dna"].exists)
        keepScreenshot(named: "Stats review - bounded range", from: app)
        scrollToElement(app.buttons["Brand comparison"], in: app)
        app.buttons["Brand comparison"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", "Consumption:", "Tracked: all time")).firstMatch.exists)

        for _ in 0..<6 { app.swipeDown() }
        range.tap()
        app.buttons["All Time"].tap()
        let edition = app.buttons["stats.filter.edition"]
        scrollToElement(edition, in: app)
        edition.tap()
        app.buttons["Aurora Energy · Edition 1"].tap()
        let flavour = app.buttons["stats.filter.flavour"]
        scrollToElement(flavour, in: app)
        flavour.tap()
        app.buttons["Aurora Energy · Flavour 2"].tap()
        // These fixture tags never co-occur. Recovery must clear both filters, without switching
        // brand scope or changing the independent date range.
        let empty = app.staticTexts["No matching cans"]
        scrollToElement(empty, in: app)
        keepScreenshot(named: "Stats review - filtered empty", from: app)
        app.buttons["Reset filters"].tap()
        XCTAssertTrue(empty.waitForNonExistence(timeout: 8))
        openTab("Fridge", in: app)
        openTab("Stats", in: app)
        XCTAssertFalse(app.descendants(matching: .any)["stats.analytics-loading"].exists)
    }

    func testStatsEmptyScopeKeepsBrandComparisonAvailable() {
        // Empty brands still belong in comparisons, and the empty page must retain its range
        // control without requiring fake records or touching the normal simulator store.
        let app = launchApp(additionalLaunchEnvironment: [
            "SIPPED_TEST_BRAND_FIXTURE": "user-created-brands"
        ])
        openTab("Stats", in: app)
        XCTAssertTrue(app.staticTexts["No stats yet"].waitForExistence(timeout: 8))
        keepScreenshot(named: "Stats review - empty collection", from: app)
        let comparison = app.buttons["Brand comparison"]
        scrollToElement(comparison, in: app)
        comparison.tap()
        XCTAssertTrue(app.staticTexts["Aurora Energy"].exists)
        XCTAssertTrue(app.staticTexts["Summit Charge"].exists)
    }

    func testStatsAccessibilityPresentation() {
        let app = launchApp(
            usesUserCreatedBrandFixture: true,
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL",
            additionalLaunchArguments: ["-sippedAppearanceMode", "light"],
            additionalLaunchEnvironment: ["SIPPED_TEST_THEME_TRANSITIONS": "1"]
        )
        openTab("Stats", in: app)
        app.buttons["brand-scope.switcher"].tap()
        app.buttons["Aurora Energy"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["stats.summary"].waitForExistence(timeout: 8))
        keepScreenshot(named: "Stats review - accessibility overview", from: app)
        let flavour = app.buttons["stats.filter.flavour"]
        scrollToElement(flavour, in: app)
        keepScreenshot(named: "Stats review - accessibility filters", from: app)
        let tasteDNA = app.buttons["stats.taste-dna"]
        scrollToElement(tasteDNA, in: app)
        XCTAssertLessThanOrEqual(tasteDNA.frame.maxX, app.windows.firstMatch.frame.maxX)
        keepScreenshot(named: "Stats review - accessibility insight", from: app)
        tasteDNA.tap()
        XCTAssertTrue(app.descendants(matching: .any)["taste-dna.page"].waitForExistence(timeout: 8))
    }

    func testCompactStatsControlsStayOnSingleRows() {
        let app = launchApp(usesUserCreatedBrandFixture: true)
        openTab("Stats", in: app)

        // The populated fixture exposes all three tag menus so their equal flexible thirds are
        // measured together instead of relying on a source-only assertion.
        let editionFilter = app.descendants(matching: .any)["stats.filter.edition"]
        let specialFilter = app.descendants(matching: .any)["stats.filter.special"]
        let flavourFilter = app.descendants(matching: .any)["stats.filter.flavour"]
        for filter in [editionFilter, specialFilter, flavourFilter] {
            XCTAssertTrue(filter.waitForExistence(timeout: 8))
        }
        XCTAssertEqual(editionFilter.frame.midY, specialFilter.frame.midY, accuracy: 1)
        XCTAssertEqual(specialFilter.frame.midY, flavourFilter.frame.midY, accuracy: 1)
        XCTAssertLessThan(editionFilter.frame.maxX, specialFilter.frame.minX)
        XCTAssertLessThan(specialFilter.frame.maxX, flavourFilter.frame.minX)
        keepScreenshot(named: "UI Fix - Stats filter row", from: app)

        // Scroll until the lazy summary is mounted, then verify both rating highlights share a row.
        let topEdition = app.descendants(matching: .any)["stats.top-rating.edition"]
        let topFlavour = app.descendants(matching: .any)["stats.top-rating.flavour"]
        XCTAssertTrue(topEdition.waitForExistence(timeout: 8))
        XCTAssertTrue(topFlavour.waitForExistence(timeout: 8))
        let visibleWindowFrame = app.windows.firstMatch.frame.insetBy(dx: 0, dy: 100)
        for _ in 0..<8 {
            let editionIsVisible = visibleWindowFrame.contains(
                CGPoint(x: topEdition.frame.midX, y: topEdition.frame.midY)
            )
            let flavourIsVisible = visibleWindowFrame.contains(
                CGPoint(x: topFlavour.frame.midX, y: topFlavour.frame.midY)
            )
            if editionIsVisible && flavourIsVisible { break }
            app.swipeUp()
        }
        XCTAssertTrue(
            visibleWindowFrame.contains(CGPoint(x: topEdition.frame.midX, y: topEdition.frame.midY))
        )
        XCTAssertTrue(
            visibleWindowFrame.contains(CGPoint(x: topFlavour.frame.midX, y: topFlavour.frame.midY))
        )
        XCTAssertEqual(topEdition.frame.midY, topFlavour.frame.midY, accuracy: 1)
        // Two reserved category lines keep the cards equal-height even when only one value wraps.
        XCTAssertEqual(topEdition.frame.height, topFlavour.frame.height, accuracy: 1)
        XCTAssertLessThan(topEdition.frame.maxX, topFlavour.frame.minX)
        // Let the final swipe finish decelerating so the retained image records settled text rather
        // than Core Animation's transient scroll snapshot.
        Thread.sleep(forTimeInterval: 0.5)
        keepScreenshot(named: "UI Fix - Top rating row", from: app)
    }

    func testTasteDNAPresentsInsufficientAndPopulatedPrivateProfiles() throws {
        let insufficientApp = launchApp(usesUserCreatedBrandFixture: true)
        openTab("Stats", in: insufficientApp)
        let insufficientEntry = insufficientApp.descendants(matching: .any)["stats.taste-dna"]
        scrollToElement(insufficientEntry, in: insufficientApp)
        insufficientEntry.tap()
        XCTAssertTrue(insufficientApp.navigationBars["Taste DNA"].waitForExistence(timeout: 8))
        XCTAssertTrue(
            insufficientApp.descendants(matching: .any)["taste-dna.insufficient"]
                .waitForExistence(timeout: 5)
        )
        XCTAssertTrue(insufficientApp.staticTexts["Private and on device"].exists)
        keepScreenshot(named: "Issue 232 - Insufficient Taste DNA", from: insufficientApp)
        insufficientApp.terminate()

        let populatedApp = launchApp(
            additionalLaunchEnvironment: ["SIPPED_TEST_BRAND_FIXTURE": "taste-dna"]
        )
        openTab("Stats", in: populatedApp)
        let populatedEntry = populatedApp.descendants(matching: .any)["stats.taste-dna"]
        scrollToElement(populatedEntry, in: populatedApp)
        populatedEntry.tap()
        XCTAssertTrue(populatedApp.navigationBars["Taste DNA"].waitForExistence(timeout: 8))
        XCTAssertTrue(populatedApp.staticTexts["12"].waitForExistence(timeout: 5))
        XCTAssertTrue(populatedApp.staticTexts["Strongest signals"].exists)
        XCTAssertTrue(populatedApp.staticTexts["Berry"].exists)
        XCTAssertTrue(populatedApp.staticTexts["Citrus"].exists)
        XCTAssertTrue(populatedApp.staticTexts["These are associations in your saved history, not causes or predictions."].exists)
        keepScreenshot(named: "Issue 232 - Populated Taste DNA", from: populatedApp)

        // The destination is entirely local and exposes text equivalents for directional values.
        // XCTest audits the instrumented Stats markers and content dimmed beneath the floating tab
        // bar as though both were visible Taste DNA content. Retain findings for named Taste DNA
        // elements and for labelled or interactive content in the unobscured viewport.
        let safeContentTop = populatedApp.navigationBars["Taste DNA"].frame.maxY
        let floatingTabBarTop = populatedApp.images
            .matching(identifier: "AdditionalDimmingOverlay")
            .firstMatch.frame.minY
        var tasteDNAAuditIssues: [String] = []
        try populatedApp.performAccessibilityAudit(
            for: [.contrast, .elementDetection, .sufficientElementDescription]
        ) { issue in
            let element = issue.element
            let identifier = element?.identifier ?? ""
            let label = element?.label ?? ""
            let frame = element?.frame ?? .zero
            let isNamedTasteDNAElement = identifier.hasPrefix("taste-dna.")
            let isUnobscuredContent = frame.minY >= safeContentTop
                && frame.maxY <= floatingTabBarTop
                && (!label.isEmpty || element?.isHittable == true)
            if isNamedTasteDNAElement || isUnobscuredContent {
                tasteDNAAuditIssues.append(
                    "\(issue.compactDescription): \(label) [\(identifier)] frame=\(frame)"
                )
            }
            return true
        }
        XCTAssertTrue(tasteDNAAuditIssues.isEmpty, tasteDNAAuditIssues.joined(separator: "\n"))
    }

    func testTasteDNAWrapsAtAccessibilityXXXL() throws {
        let app = launchApp(
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL",
            additionalLaunchEnvironment: ["SIPPED_TEST_BRAND_FIXTURE": "taste-dna"]
        )
        openTab("Stats", in: app)
        let entry = app.descendants(matching: .any)["stats.taste-dna"]
        scrollToElement(entry, in: app)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Taste DNA"].waitForExistence(timeout: 8))
        // SwiftUI forwards a container identifier through hosting ancestors at very large type
        // sizes, so target the concrete ScrollView while still asserting its visible bounds.
        let page = app.scrollViews["taste-dna.page"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(page.frame.height, 0)
        XCTAssertGreaterThanOrEqual(page.frame.minX, app.windows.firstMatch.frame.minX)
        XCTAssertLessThanOrEqual(page.frame.maxX, app.windows.firstMatch.frame.maxX)
        keepScreenshot(named: "Issue 232 - Accessibility XXXL Taste DNA", from: app)
        var layoutAuditIssues: [String] = []
        try app.performAccessibilityAudit(for: [.dynamicType, .textClipped, .hitRegion]) { issue in
            // The two-pixel marker intentionally exposes the current Reduce Motion value to
            // performance tests; it is not visible UI and therefore cannot scale with Dynamic Type.
            let instrumentationMarkers: Set<String> = [
                "sipped.accessibility.reduce-motion",
                "stats.first-material-frame",
                "stats.interactive-frame",
                "stats.analytics-ready",
            ]
            if !instrumentationMarkers.contains(issue.element?.identifier ?? "") {
                layoutAuditIssues.append(
                    "\(issue.compactDescription): \(issue.element?.label ?? "") "
                        + "[\(issue.element?.identifier ?? "")]"
                )
            }
            return true
        }
        XCTAssertTrue(layoutAuditIssues.isEmpty, layoutAuditIssues.joined(separator: "\n"))
    }

    func testIssue181TabBackedSettingsFormatting() {
        let app = launchApp(
            routeURL: "sipped://v1/settings/brands",
            usesUserCreatedBrandFixture: true
        )

        let manageBrands = app.buttons["brand-fridge.manage"]
        scrollToElement(manageBrands, in: app)
        manageBrands.tap()
        XCTAssertTrue(app.navigationBars["Manage Brands"].waitForExistence(timeout: 8))

        // Compact brand actions use two full-width rows, so neither visible title is compressed.
        let editBrand = app.buttons["Edit Aurora Energy"]
        let deleteBrand = app.buttons["Delete Aurora Energy"]
        XCTAssertTrue(editBrand.waitForExistence(timeout: 8))
        XCTAssertTrue(deleteBrand.exists)
        XCTAssertEqual(editBrand.frame.width, deleteBrand.frame.width, accuracy: 1)
        XCTAssertLessThan(editBrand.frame.maxY, deleteBrand.frame.minY)
        keepScreenshot(named: "Issue 181 - Manage Brands actions", from: app)

        // The final destructive action must scroll clear of the persistent floating tab bar;
        // isHittable guards the shared bottom-clearance contract with a real end-of-list control.
        let finalDeleteBrand = app.buttons["Delete Summit Charge"]
        scrollToElement(finalDeleteBrand, in: app)
        XCTAssertTrue(finalDeleteBrand.isHittable)
        // Return to the page header before continuing with the top-pinned Add Brand action;
        // repeated downward swipes are harmless once the scroll view reaches its leading edge.
        for _ in 0..<3 {
            app.swipeDown()
        }

        // The empty editor screenshot records semantic section and prompt contrast on the live
        // pale-green fixture theme, where the stock Form treatment was previously weakest.
        let addBrand = app.buttons["brand-fridge.add"]
        scrollToElement(addBrand, in: app)
        addBrand.tap()
        XCTAssertTrue(app.textFields["Brand name"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Identity"].exists)
        XCTAssertTrue(app.staticTexts["Details"].exists)
        keepScreenshot(named: "Issue 181 - Add Brand contrast", from: app)
        app.buttons["Cancel"].tap()

        let brandSettings = app.buttons["brand-settings.details.\(auroraBrandID)"]
        scrollToElement(brandSettings, in: app)
        brandSettings.tap()
        let canDesign = app.buttons["brand-settings.can-design.\(auroraBrandID)"]
        scrollToElement(canDesign, in: app)
        canDesign.tap()
        XCTAssertTrue(app.navigationBars["Can Design"].waitForExistence(timeout: 8))

        let classic = app.buttons["can-design.classic"]
        let split = app.buttons["can-design.split"]
        let stripe = app.buttons["can-design.stripe"]
        let wave = app.buttons["can-design.wave"]
        for design in [classic, split, stripe, wave] {
            XCTAssertTrue(design.waitForExistence(timeout: 8))
        }
        // The first three presets share one compact row and the fourth begins the next, proving
        // the old four-column layout cannot reintroduce mid-word preset labels.
        XCTAssertEqual(classic.frame.midY, split.frame.midY, accuracy: 1)
        XCTAssertEqual(split.frame.midY, stripe.frame.midY, accuracy: 1)
        XCTAssertGreaterThan(wave.frame.midY, classic.frame.midY)
        keepScreenshot(named: "Issue 181 - Can Design three columns", from: app)
    }

    func testIssue181GlobalLinksHierarchy() {
        let app = launchApp(
            routeURL: "sipped://v1/brand/\(auroraBrandID)/expedition/55555555-5555-4555-8555-555555555555",
            usesUserCreatedBrandFixture: true
        )

        XCTAssertTrue(app.navigationBars["Aurora Test Expedition"].waitForExistence(timeout: 15))
        let manageLinks = app.buttons["Manage Links"]
        XCTAssertTrue(manageLinks.waitForExistence(timeout: 8))
        manageLinks.tap()
        XCTAssertTrue(app.navigationBars["Global Drink Links"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Aurora Citrus"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[
            "11111111-1111-4111-8111-111111111111:aurora-citrus"
        ].exists)
        keepScreenshot(named: "Issue 181 - Themed Global Drink Links", from: app)
    }

    func testIssue181MissingDataHierarchy() {
        // A separate journey gives this Settings-backed route a clean process and independent
        // screenshot evidence instead of relaunching midway through the Global Links test.
        let app = launchApp(
            routeURL: "sipped://v1/brand/\(auroraBrandID)/missing-data/image",
            usesUserCreatedBrandFixture: true
        )
        XCTAssertTrue(app.navigationBars["Image"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Missing shelf photos"].waitForExistence(timeout: 8))
        keepScreenshot(named: "Issue 181 - Missing Data hierarchy", from: app)
    }

    func testIssue181AchievementRailAndDetailCards() {
        let app = launchApp(
            routeURL: "sipped://v1/global/achievements",
            usesUserCreatedBrandFixture: true
        )

        XCTAssertTrue(app.navigationBars["Achievements"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["achievement.category.all"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["achievement.category.collection"].exists)
        XCTAssertTrue(app.buttons["achievement.category.tracking"].exists)
        keepScreenshot(named: "Issue 181 - Achievement rail fade", from: app)

        let firstAchievement = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "achievement.card.")
        ).firstMatch
        XCTAssertTrue(firstAchievement.waitForExistence(timeout: 8))
        firstAchievement.tap()

        // SwiftUI can expose both a composed card and its labelled descendants with the same
        // identifier, so querying otherElements selects the card container rather than its title.
        let aboutCard = app.otherElements
            .matching(identifier: "achievement.detail.About")
            .firstMatch
        XCTAssertTrue(aboutCard.waitForExistence(timeout: 8))
        let unlockedCard = app.otherElements
            .matching(identifier: "achievement.detail.Unlocked")
            .firstMatch
        let statusCard = app.otherElements
            .matching(identifier: "achievement.detail.Status")
            .firstMatch
        let stateCard = unlockedCard.exists ? unlockedCard : statusCard
        XCTAssertTrue(stateCard.waitForExistence(timeout: 8))
        XCTAssertEqual(aboutCard.frame.width, stateCard.frame.width, accuracy: 1)
        keepScreenshot(named: "Issue 181 - Achievement detail widths", from: app)
    }

    func testSillyStatsAwardsAndBuyAgainSeriesRemainVisibleAcrossBrands() {
        let app = launchApp(
            additionalLaunchEnvironment: [
                "SIPPED_TEST_BRAND_FIXTURE": "silly-stats-multi-brand"
            ]
        )
        openTab("Stats", in: app)

        let sillyStats = app.buttons["Silly Stats"]
        XCTAssertTrue(sillyStats.waitForExistence(timeout: 8))
        sillyStats.tap()
        XCTAssertTrue(app.navigationBars["Silly Stats"].waitForExistence(timeout: 8))

        // The first two awards are the stable leading pair in the real grid. Matching vertical
        // centres proves the compact iPhone lane did not collapse back to one card per row.
        let highestTaste = app.descendants(matching: .any)["silly.award.Highest Taste"]
        let bestCanDesign = app.descendants(matching: .any)["silly.award.Best Can Design"]
        XCTAssertTrue(highestTaste.waitForExistence(timeout: 8))
        XCTAssertTrue(bestCanDesign.waitForExistence(timeout: 8))
        XCTAssertEqual(highestTaste.frame.midY, bestCanDesign.frame.midY, accuracy: 1)
        XCTAssertLessThan(highestTaste.frame.maxX, bestCanDesign.frame.minX)
        keepScreenshot(named: "Silly Stats - Two-wide awards", from: app)

        // The isolated fixture has one record for each stored Buy Again choice across two brands.
        // Accessibility labels expose those real plotted records without relying on pixel sampling.
        let yesPoint = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Buy Again Yes")
        ).firstMatch
        let noPoint = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Buy Again No")
        ).firstMatch
        let unsurePoint = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Buy Again Unsure")
        ).firstMatch
        for point in [yesPoint, noPoint, unsurePoint] {
            scrollToElement(point, in: app)
        }
        keepScreenshot(named: "Silly Stats - Taste vs Chaos series", from: app)
    }

    func testStatsBarRowsAndColumnsOpenPopoversWithSingleTaps() {
        let app = launchApp(
            additionalLaunchEnvironment: [
                "SIPPED_TEST_BRAND_FIXTURE": "silly-stats-multi-brand"
            ]
        )
        openTab("Stats", in: app)

        let flavourCard = app.buttons["Cans per Flavour"]
        scrollToElement(flavourCard, in: app)
        flavourCard.tap()

        let flavourChart = app.descendants(matching: .any)[
            "stats.flavour-count-chart"
        ].firstMatch
        scrollToElement(flavourChart, in: app)
        // One ordinary tap through the centre of the single Citrus row must publish the chart's
        // y selection immediately; press(forDuration:) would accidentally re-test the old hold.
        flavourChart.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5)).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["stats.category-drinks-popover"]
                .firstMatch
                .waitForExistence(timeout: 5)
        )

        let ratingChart = app.descendants(matching: .any)[
            "stats.rating-histogram-chart"
        ].firstMatch
        scrollToElement(ratingChart, in: app)
        // The 4-star column lies near 4 / 5.5 of the plot's x domain. A zero-duration tap there
        // verifies the shared x adapter as well as the bar-row y adapter above.
        ratingChart.coordinate(withNormalizedOffset: CGVector(dx: 0.73, dy: 0.45)).tap()
        XCTAssertTrue(app.staticTexts["4.0★"].waitForExistence(timeout: 5))
    }

    func testStatsHeadToHeadOpensBothStableBrandRoutesAndPreservesComparison() {
        let app = launchApp(
            additionalLaunchEnvironment: [
                "SIPPED_TEST_BRAND_FIXTURE": "silly-stats-multi-brand"
            ]
        )
        openTab("Stats", in: app)

        let scopeSwitcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(scopeSwitcher.waitForExistence(timeout: 5))
        scopeSwitcher.tap()
        let historicalScope = app.buttons["All Brands Including Disabled"]
        XCTAssertTrue(historicalScope.waitForExistence(timeout: 5))
        historicalScope.tap()

        let firstPicker = app.descendants(matching: .any)["stats.head-to-head.picker-a"]
        scrollToElement(firstPicker, in: app)
        firstPicker.tap()
        let hiddenAuroraCitrus = app.buttons["Aurora Citrus · Summit Charge"]
        XCTAssertTrue(hiddenAuroraCitrus.waitForExistence(timeout: 5))
        hiddenAuroraCitrus.tap()

        let secondPicker = app.descendants(matching: .any)["stats.head-to-head.picker-b"]
        XCTAssertTrue(secondPicker.waitForExistence(timeout: 5))
        secondPicker.tap()
        let disabledAuroraCitrus = app.buttons["Aurora Citrus · Dormant Charge"]
        XCTAssertTrue(disabledAuroraCitrus.waitForExistence(timeout: 5))
        disabledAuroraCitrus.tap()

        let firstCard = app.buttons["stats.head-to-head.drink-a"]
        let secondCard = app.buttons["stats.head-to-head.drink-b"]
        XCTAssertTrue(firstCard.waitForExistence(timeout: 5))
        XCTAssertTrue(secondCard.waitForExistence(timeout: 5))
        firstCard.tap()

        // The comparison label is presentation only. Navigation must reach the hidden-but-enabled
        // Summit record through its brand ID and backup UUID instead of resolving duplicate text.
        XCTAssertTrue(app.staticTexts["Aurora Citrus"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["SUMMIT CHARGE"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Stats"].tap()

        // The second same-named card belongs to a disabled brand visible only in this historical
        // scope, proving the route does not fall back to the enabled record with matching text.
        XCTAssertTrue(app.navigationBars["Stats"].waitForExistence(timeout: 5))
        scrollToElement(secondCard, in: app)
        secondCard.tap()
        XCTAssertTrue(app.staticTexts["Aurora Citrus"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["DORMANT CHARGE"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Stats"].tap()

        // Both picker selections and the resulting cards belong to the retained Stats instance.
        // Their presence after two Back operations proves the comparison state remains mounted.
        XCTAssertTrue(app.navigationBars["Stats"].waitForExistence(timeout: 5))
        scrollToElement(firstCard, in: app)
        XCTAssertTrue(firstCard.isHittable)
        XCTAssertTrue(secondCard.exists)
    }

    func testAchievementCardsUseEqualFullWidthRows() {
        let app = launchApp(usesUserCreatedBrandFixture: true)
        openTab("Stats", in: app)

        let achievements = app.buttons["stats.achievements"]
        XCTAssertTrue(achievements.waitForExistence(timeout: 8))
        achievements.tap()
        XCTAssertTrue(app.navigationBars["Achievements"].waitForExistence(timeout: 8))

        let cards = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "achievement.card.")
        )
        let firstCard = cards.element(boundBy: 0)
        let secondCard = cards.element(boundBy: 1)
        XCTAssertTrue(firstCard.waitForExistence(timeout: 8))
        XCTAssertTrue(secondCard.waitForExistence(timeout: 8))

        // The page-level maximum-height preference makes unrelated grid rows adopt the same
        // dimensions, while the screenshot records the header/description/progress row structure.
        XCTAssertEqual(firstCard.frame.width, secondCard.frame.width, accuracy: 1)
        XCTAssertEqual(firstCard.frame.height, secondCard.frame.height, accuracy: 1)
        keepScreenshot(named: "Achievements - Equal three-row cards", from: app)
    }

    func testPopulatedUserBrandAccessibilityConfigurations() throws {
        let configurations: [(name: String, arguments: [String], environment: [String: String])] = [
            // The simulator baseline is Light. Avoid reapplying the same UIKit style during
            // NavigationStack mount; Dark remains an explicit distinct configuration below.
            ("light", [], [:]),
            ("dark", ["-AppleInterfaceStyle", "Dark"], [:]),
            ("accessibility-xxxl", [
                "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityXXXL",
            ], [:]),
            ("increased-contrast", [], ["SIPPED_TEST_INCREASED_CONTRAST": "1"]),
            ("reduce-transparency", [], ["SIPPED_TEST_REDUCE_TRANSPARENCY": "1"]),
        ]

        for configuration in configurations {
            let app = launchApp(
                usesUserCreatedBrandFixture: true,
                additionalLaunchArguments: configuration.arguments,
                additionalLaunchEnvironment: configuration.environment
            )
            let auroraBrand = app.descendants(matching: .any)["fridge.brand.\(auroraBrandID)"]
            XCTAssertTrue(auroraBrand.waitForExistence(timeout: 8))
            var targetIssues: [String] = []
            try app.performAccessibilityAudit(
                for: [.contrast, .dynamicType, .textClipped, .hitRegion]
            ) { issue in
                let identifier = issue.element?.identifier ?? ""
                let label = issue.element?.label ?? ""
                let isIssue126Target = identifier.hasPrefix("fridge.brand.")
                    || identifier == "brand-scope.switcher"
                    || label == "Log a new can"
                    || label == "Open timeline"
                    || label == "Choose a random drink"
                if isIssue126Target {
                    targetIssues.append("\(issue.compactDescription): \(label) [\(identifier)]")
                }
                // The audit continues across the whole screen while this focused journey reports
                // only the controls covered by the issue #126 acceptance matrix.
                return true
            }
            XCTAssertTrue(targetIssues.isEmpty, targetIssues.joined(separator: "\n"))
            keepScreenshot(named: "Issue 126 - \(configuration.name)", from: app)
            app.terminate()
        }
    }

    func testCompactCollectionToolbarKeepsBrandSelectorAndReflowsActions() {
        let sessionID = UUID().uuidString
        // This explicit Debug-only fixture supplies an ordinary saved user brand while the unique
        // session still isolates every file and SwiftData record from the simulator user.
        var app = launchApp(
            routeURL: "sipped://v1/brand/\(auroraBrandID)/collection",
            usesUserCreatedBrandFixture: true,
            sessionID: sessionID
        )

        let switcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(switcher.waitForExistence(timeout: 8))
        XCTAssertEqual(switcher.label, "Active brand: Aurora Energy")
        XCTAssertTrue(app.buttons["collection-toolbar.overflow"].exists)
        keepScreenshot(named: "Issue 100 - Compact portrait toolbar", from: app)

        // Relaunching the same isolated session preserves the explicit brand enablement while the
        // system's largest accessibility category exercises the Dynamic Type overflow policy.
        app.terminate()
        app = launchApp(
            routeURL: "sipped://v1/brand/\(auroraBrandID)/collection",
            usesUserCreatedBrandFixture: true,
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL",
            sessionID: sessionID
        )
        let accessibilitySwitcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(accessibilitySwitcher.waitForExistence(timeout: 8))
        XCTAssertEqual(accessibilitySwitcher.label, "Active brand: Aurora Energy")
        XCTAssertTrue(app.buttons["collection-toolbar.overflow"].isHittable)
        keepScreenshot(named: "Issue 100 - Largest Dynamic Type toolbar", from: app)
    }

    func testCombinedCollectionChipsUseSavedNamesAndFilterByStableBrand() {
        let app = launchApp(
            routeURL: "sipped://v1/global/search",
            additionalLaunchEnvironment: ["SIPPED_TEST_BRAND_FIXTURE": "collection-brand-and-edit-fields"]
        )
        let lime = app.buttons["brand-collection.record.33333333-3333-4333-8333-333333333333"]
        let cherry = app.buttons["brand-collection.record.66666666-6666-4666-8666-666666666666"]
        XCTAssertTrue(lime.waitForExistence(timeout: 10))
        XCTAssertTrue(cherry.waitForExistence(timeout: 10))

        func select(_ label: String, disclosure: String? = nil) {
            app.buttons["collection-toolbar.overflow"].tap()
            app.buttons["Filter and Sort"].tap()
            let reset = app.buttons["Reset"]
            XCTAssertTrue(reset.waitForExistence(timeout: 5))
            if reset.isEnabled { reset.tap() }
            if let disclosure {
                let group = app.buttons[disclosure]
                scrollToElement(group, in: app)
                group.tap()
            }
            let chip = app.buttons[label]
            scrollToElement(chip, in: app)
            XCTAssertEqual(chip.label, label)
            chip.tap()
            app.buttons["Done"].tap()
        }

        // Equal names in the two brands still target distinct filters and drink detail routes.
        select("Summit Charge")
        XCTAssertTrue(cherry.waitForExistence(timeout: 8))
        XCTAssertTrue(lime.waitForNonExistence(timeout: 8))
        select("Aurora Energy")
        XCTAssertTrue(lime.waitForExistence(timeout: 8))
        XCTAssertTrue(cherry.waitForNonExistence(timeout: 8))
        select("Citrus — Aurora Energy", disclosure: "Flavours")
        XCTAssertTrue(lime.waitForExistence(timeout: 8))
        XCTAssertFalse(cherry.exists)
        lime.tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Lime Soda"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        select("Reserve — Summit Charge", disclosure: "Editions")
        XCTAssertTrue(cherry.waitForExistence(timeout: 8))
        XCTAssertTrue(lime.waitForNonExistence(timeout: 8))
        cherry.tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Cherry Fizz"].exists)
    }

    func testNotesOnlyEditKeepsUnfamiliarTemperatureUntilExplicitSelection() {
        let app = launchApp(
            routeURL: "sipped://v1/brand/\(summitBrandID)/drink/66666666-6666-4666-8666-666666666666",
            additionalLaunchArguments: ["-AppleLanguages", "(en)", "-AppleLocale", "de_DE"],
            additionalLaunchEnvironment: ["SIPPED_TEST_BRAND_FIXTURE": "collection-brand-and-edit-fields"]
        )
        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        let editor = app.navigationBars["Edit Can"]
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        let temperature = app.buttons["can-form.temperature"]
        scrollToElement(temperature, in: app)
        XCTAssertTrue("\(temperature.label) \(temperature.value ?? "")".contains("Unknown (saved value)"))
        let notes = app.descendants(matching: .any).matching(identifier: "can-form.notes").firstMatch
        scrollToElement(notes, in: app)
        notes.tap()
        notes.typeText("Tried after lunch")
        editor.buttons["Save"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        XCTAssertTrue(edit.waitForExistence(timeout: 8))

        // Reopening picks up the persisted draft, including the unfamiliar temperature choice.
        edit.tap()
        scrollToElement(temperature, in: app)
        XCTAssertTrue("\(temperature.label) \(temperature.value ?? "")".contains("Unknown (saved value)"))
        temperature.tap()
        app.buttons["Iced"].tap()
        editor.buttons["Save"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        // Detail reads the committed temperature after the editor is gone.
        let saved = app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ AND value == %@", "Temp", "Iced"
        )).firstMatch
        scrollToElement(saved, in: app)
    }

    func testBrandMoveRefreshesPackagingRecordsWithoutRelaunch() {
        let app = launchApp(
            routeURL: "sipped://v1/brand/\(auroraBrandID)/collection",
            additionalLaunchEnvironment: ["SIPPED_TEST_BRAND_FIXTURE": "packaging-variants"]
        )
        let firstCard = app.buttons["brand-collection.record.23300000-0000-4000-8000-000000000031"]
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10))

        // Warm the collection's main-context objects before the private transaction moves them.
        // Returning through the normal UI must refresh ownership and packaging without a relaunch.
        openTab("Settings", in: app)
        app.buttons["settings.brand-fridge.open"].tap()
        app.buttons["brand-fridge.manage"].tap()
        let deleteSource = app.buttons["Delete Aurora Energy"]
        scrollToElement(deleteSource, in: app)
        deleteSource.tap()
        let move = app.alerts.buttons["Move Data to Another Brand"]
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        move.tap()
        let destination = app.buttons["Summit Charge"]
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        destination.tap()
        XCTAssertTrue(app.navigationBars["Manage Brands"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.alerts["Couldn’t Move Brand Data"].exists)
        XCTAssertFalse(deleteSource.exists)

        // A move commits immediately; the separate staged-preference Save button stays disabled.
        openTab("Fridge", in: app)
        let movedBrand = app.descendants(matching: .any)["fridge.brand.\(summitBrandID)"]
        XCTAssertTrue(movedBrand.waitForExistence(timeout: 8))
        movedBrand.tap()
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10))
        XCTAssertTrue(firstCard.label.localizedCaseInsensitiveContains("2004 silver launch"))
        let secondCard = app.buttons["brand-collection.record.23300000-0000-4000-8000-000000000032"]
        XCTAssertTrue(secondCard.exists)
        XCTAssertTrue(secondCard.label.localizedCaseInsensitiveContains("2012 black tab"))
        keepScreenshot(named: "Audit brand move preserves packaging in destination", from: app)
    }

    func testPackagingVariantCollectionDetailManagementAndUnlinkJourney() {
        let firstCanID = "23300000-0000-4000-8000-000000000021"
        let secondCanID = "23300000-0000-4000-8000-000000000022"
        let thirdCanID = "23300000-0000-4000-8000-000000000023"
        let app = launchApp(
            routeURL: "sipped://v1/brand/\(auroraBrandID)/collection",
            additionalLaunchEnvironment: [
                "SIPPED_TEST_BRAND_FIXTURE": "packaging-variants",
            ]
        )

        let firstCard = app.buttons[
            "brand-collection.record.23300000-0000-4000-8000-000000000031"
        ]
        let secondCard = app.buttons[
            "brand-collection.record.23300000-0000-4000-8000-000000000032"
        ]
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10))
        XCTAssertTrue(secondCard.exists)
        XCTAssertTrue(
            firstCard.label.localizedCaseInsensitiveContains("2004 silver launch"),
            firstCard.label
        )
        XCTAssertTrue(
            secondCard.label.localizedCaseInsensitiveContains("2012 black tab"),
            secondCard.label
        )

        // The private distinguishing note is searchable but does not replace the public package
        // label on the resulting card. Clearing search restores the full physical-record grid.
        // iPhone's automatic searchable placement begins collapsed above the top scroll edge.
        app.swipeDown()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText("midnight rim")
        XCTAssertTrue(secondCard.waitForExistence(timeout: 8))
        XCTAssertFalse(firstCard.exists)
        let clearSearch = app.buttons["Clear text"]
        XCTAssertTrue(clearSearch.waitForExistence(timeout: 5))
        clearSearch.tap()
        XCTAssertTrue(firstCard.waitForExistence(timeout: 8))
        let closeSearch = app.buttons["Close"]
        XCTAssertTrue(closeSearch.waitForExistence(timeout: 5))
        closeSearch.tap()

        // Presence and exact-variant filters narrow the collection by stable variant identity.
        let overflow = app.buttons["collection-toolbar.overflow"]
        XCTAssertTrue(overflow.waitForExistence(timeout: 5))
        overflow.tap()
        let filterAction = app.buttons["Filter and Sort"]
        XCTAssertTrue(filterAction.waitForExistence(timeout: 5))
        filterAction.tap()
        let hasPackagingVariant = app.buttons["Has packaging variant"]
        scrollToElement(hasPackagingVariant, in: app)
        hasPackagingVariant.tap()
        let exactVariant = app.buttons["2012 black tab"]
        scrollToElement(exactVariant, in: app)
        exactVariant.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(secondCard.waitForExistence(timeout: 8))
        XCTAssertFalse(firstCard.exists)
        secondCard.tap()

        let packagingDestination = app.descendants(matching: .any)[
            "can-detail.packaging-variants"
        ]
        scrollToElement(packagingDestination, in: app)
        XCTAssertTrue(app.staticTexts["2012 black tab"].exists)
        packagingDestination.tap()
        XCTAssertTrue(app.navigationBars["Packaging Variants"].waitForExistence(timeout: 8))

        // The explicit linking workflow uses the same selected theme as the rest of Sipped rather
        // than falling back to an unstyled system form. Its content identifier and candidate prove
        // the themed page is presented without changing the existing family.
        app.buttons["packaging-variants.link-records"].tap()
        XCTAssertTrue(app.navigationBars["Link Packaging Variants"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any)["link-packaging-variants.content"].exists
        )
        XCTAssertTrue(app.staticTexts["Aurora Citrus prototype"].exists)
        keepScreenshot(named: "Issue 233 - Themed packaging link sheet", from: app)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Packaging Variants"].waitForExistence(timeout: 5))

        // The authored order is visible, then Move Earlier updates the same stable variant rather
        // than relabelling or recreating it. Each encountered record also proves the photo-first
        // card path without comparing unstable rendered pixels in XCTest.
        let firstLabel = app.staticTexts["2004 silver launch"]
        let secondLabel = app.staticTexts["2012 black tab"]
        let firstRecord = app.buttons["packaging-record.\(firstCanID)"]
        scrollToElement(firstRecord, in: app)
        XCTAssertEqual(firstRecord.value as? String, "Photo available")
        scrollToElement(secondLabel, in: app)
        let secondRecord = app.buttons["packaging-record.\(secondCanID)"]
        XCTAssertEqual(secondRecord.value as? String, "Photo available")
        XCTAssertLessThan(firstLabel.frame.minY, secondLabel.frame.minY)
        app.buttons["Manage 2012 black tab"].tap()
        app.buttons["Move earlier"].tap()
        let movedAbove = NSPredicate { _, _ in
            secondLabel.frame.minY < firstLabel.frame.minY
        }
        expectation(for: movedAbove, evaluatedWith: secondLabel)
        waitForExpectations(timeout: 5)

        // Delete now explains why a linked variant cannot be removed directly and offers one
        // explicit unlink-and-delete action. Cancelling proves the existing variant remains intact.
        app.buttons["Manage 2012 black tab"].tap()
        app.buttons["Delete…"].tap()
        let unlinkAndDelete = app.buttons["Unlink 1 Record and Delete"]
        XCTAssertTrue(unlinkAndDelete.waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.staticTexts.matching(
                NSPredicate(format: "label CONTAINS[c] %@", "tracking history will be kept")
            ).firstMatch.exists
        )
        app.buttons["Cancel"].tap()
        XCTAssertTrue(secondLabel.waitForExistence(timeout: 5))

        // Metadata editing and archive actions remain separate from physical-record history.
        app.buttons["Manage 2012 black tab"].tap()
        app.buttons["Edit"].tap()
        let note = app.textFields.matching(
            NSPredicate(format: "value == %@", "Matte midnight rim")
        ).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        // iOS places the insertion point at the start of this multiline field when XCTest taps it.
        note.typeText("Updated: ")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Updated: Matte midnight rim"].waitForExistence(timeout: 5))

        let archivedLabels = app.staticTexts.matching(identifier: "Archived")
        let archivedCount = archivedLabels.count
        scrollToElement(firstLabel, in: app)
        app.buttons["Manage 2004 silver launch"].tap()
        app.buttons["Archive"].tap()
        let oneMoreArchived = NSPredicate { _, _ in
            archivedLabels.count == archivedCount + 1
        }
        expectation(for: oneMoreArchived, evaluatedWith: app)
        waitForExpectations(timeout: 5)
        let thirdRecord = app.buttons["packaging-record.\(thirdCanID)"]
        scrollToElement(thirdRecord, in: app)
        XCTAssertEqual(thirdRecord.value as? String, "Photo available")
        XCTAssertTrue(app.staticTexts["2024 anniversary"].exists)

        // Confirming deletion of an archived linked variant must survive the ModelContext save.
        // V5 used SwiftData's reserved isDeleted name, which reset and made this row reappear.
        app.buttons["Manage 2024 anniversary"].tap()
        app.buttons["Delete…"].tap()
        let deleteArchivedVariant = app.buttons["Unlink 1 Record and Delete"]
        XCTAssertTrue(deleteArchivedVariant.waitForExistence(timeout: 5))
        deleteArchivedVariant.tap()
        XCTAssertFalse(app.staticTexts["2024 anniversary"].waitForExistence(timeout: 1))

        // Unlinking through the ordinary Can editor keeps the detail route alive and returns the
        // assignment to its explicit neutral state; the family and historical variants remain.
        app.navigationBars["Packaging Variants"].buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        app.buttons["Edit"].tap()
        let picker = app.descendants(matching: .any)["can-form.packaging-variant"]
        scrollToElement(picker, in: app)
        picker.tap()
        app.buttons["Not specified"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)[
                "drink-detail.\(auroraBrandID).23300000-0000-4000-8000-000000000032"
            ].exists
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["can-detail.packaging-variants"]
                .waitForExistence(timeout: 1)
        )
    }

    func testCanStoryCanShareAcrossPackagingVariants() {
        let app = launchApp(
            routeURL: "sipped://v1/brand/\(auroraBrandID)/collection",
            additionalLaunchEnvironment: [
                "SIPPED_TEST_BRAND_FIXTURE": "packaging-variants",
            ]
        )
        let firstCard = app.buttons[
            "brand-collection.record.23300000-0000-4000-8000-000000000031"
        ]
        let secondCard = app.buttons[
            "brand-collection.record.23300000-0000-4000-8000-000000000032"
        ]
        XCTAssertTrue(secondCard.waitForExistence(timeout: 10))
        secondCard.tap()

        let emptyStory = app.staticTexts["Add the story printed on the back of this can"]
        scrollToElement(emptyStory, in: app)
        emptyStory.tap()
        let storyEditor = app.textViews["Can story"]
        XCTAssertTrue(storyEditor.waitForExistence(timeout: 5))
        let sharingToggle = app.switches["can-story.share-packaging-variants"]
        scrollToElement(sharingToggle, in: app)
        XCTAssertEqual(sharingToggle.value as? String, "0")
        sharingToggle.tap()
        storyEditor.tap()
        let sharedStory = "One story for every Aurora Citrus package."
        storyEditor.typeText(sharedStory)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts[sharedStory].waitForExistence(timeout: 5))

        // Opening another physical package proves the family authority projected the same text,
        // rather than merely updating the Can which presented the editor.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(firstCard.waitForExistence(timeout: 5))
        firstCard.tap()
        let sharedStoryOnFirstPackage = app.staticTexts[sharedStory]
        scrollToElement(sharedStoryOnFirstPackage, in: app)
        XCTAssertTrue(sharedStoryOnFirstPackage.exists)
    }

    func testCanStoryCanBeChosenPerPhysicalCan() {
        let app = launchApp(
            routeURL: "sipped://v1/brand/\(auroraBrandID)/collection",
            additionalLaunchEnvironment: [
                "SIPPED_TEST_BRAND_FIXTURE": "packaging-variants",
            ]
        )
        let secondCard = app.buttons[
            "brand-collection.record.23300000-0000-4000-8000-000000000032"
        ]
        XCTAssertTrue(secondCard.waitForExistence(timeout: 10))
        secondCard.tap()

        // The feature remains enabled for Aurora, while this saved choice belongs only to the
        // selected physical can. Its detail pill makes both Yes and No explicit to VoiceOver.
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        app.buttons["Edit"].tap()
        let storyChoice = app.switches["can-form.story"]
        scrollToElement(storyChoice, in: app)
        XCTAssertEqual(storyChoice.value as? String, "1")
        storyChoice.tap()
        app.buttons["Save"].tap()

        let disabledChoice = app.descendants(matching: .any)["can-detail.story-choice"]
        scrollToElement(disabledChoice, in: app)
        XCTAssertEqual(disabledChoice.label, "Can story")
        XCTAssertEqual(disabledChoice.value as? String, "No")
        XCTAssertFalse(app.staticTexts["Add the story printed on the back of this can"].exists)

        app.buttons["Edit"].tap()
        let restoredChoice = app.switches["can-form.story"]
        scrollToElement(restoredChoice, in: app)
        XCTAssertEqual(restoredChoice.value as? String, "0")
        restoredChoice.tap()
        app.buttons["Save"].tap()

        let enabledChoice = app.descendants(matching: .any)["can-detail.story-choice"]
        scrollToElement(enabledChoice, in: app)
        XCTAssertEqual(enabledChoice.label, "Can story")
        XCTAssertEqual(enabledChoice.value as? String, "Yes")
        let emptyStory = app.staticTexts["Add the story printed on the back of this can"]
        scrollToElement(emptyStory, in: app)
        XCTAssertTrue(emptyStory.exists)
    }

    func testPackagingVariantEditPreviewsSiblingSillyScores() {
        let app = launchApp(
            routeURL: "sipped://v1/brand/\(auroraBrandID)/collection",
            additionalLaunchEnvironment: [
                "SIPPED_TEST_BRAND_FIXTURE": "packaging-variants",
            ]
        )
        let secondCard = app.buttons[
            "brand-collection.record.23300000-0000-4000-8000-000000000032"
        ]
        XCTAssertTrue(secondCard.waitForExistence(timeout: 10))
        secondCard.tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        app.buttons["Edit"].tap()

        // The current 2012 score remains editable while sibling values overlap translucently in
        // the same five stars. VoiceOver retains the exact labels and half-star values which the
        // compact visual overlay intentionally does not spell out beside the control.
        let designRating = app.descendants(matching: .any)["can-form.rating.can-design"]
        scrollToElement(designRating, in: app)
        XCTAssertTrue(designRating.waitForExistence(timeout: 5))
        let designValue = designRating.value as? String ?? ""
        XCTAssertTrue(designValue.contains("3.5 out of 5 stars"), designValue)
        XCTAssertTrue(designValue.contains("2004 silver launch, 2.5 out of 5"), designValue)
        XCTAssertTrue(designValue.contains("2024 anniversary, 4.5 out of 5"), designValue)

        let chaosRating = app.descendants(matching: .any)["can-form.rating.chaos"]
        scrollToElement(chaosRating, in: app)
        XCTAssertTrue(chaosRating.waitForExistence(timeout: 5))
        let chaosValue = chaosRating.value as? String ?? ""
        XCTAssertTrue(chaosValue.contains("3 out of 5 stars"), chaosValue)
        XCTAssertTrue(chaosValue.contains("2004 silver launch, 1 out of 5"), chaosValue)
        XCTAssertTrue(chaosValue.contains("2024 anniversary, 5 out of 5"), chaosValue)

        // Expanding the final metadata subtree previously overflowed Swift's type-metadata stack
        // on a physical iPhone. Reaching its first styled field proves the disclosure constructed.
        let advancedMetadata = app.buttons["can-form.advanced-metadata"]
        scrollToElement(advancedMetadata, in: app)
        advancedMetadata.tap()
        let searchMetadataCard = app.descendants(matching: .any)[
            "can-form.advanced-metadata.search"
        ]
        XCTAssertTrue(searchMetadataCard.waitForExistence(timeout: 5))
        keepScreenshot(named: "Issue 233 - Sibling silly score previews", from: app)
    }

    func testIPhoneCollectionToolbarRetainsPortraitContractAfterRotationRequest() {
        // The iPhone target intentionally supports portrait only, so a device rotation request must
        // leave the compact toolbar and its overflow action in the supported geometry.
        let app = launchApp(
            routeURL: "sipped://v1/brand/\(auroraBrandID)/collection",
            usesUserCreatedBrandFixture: true
        )
        XCUIDevice.shared.orientation = .landscapeLeft
        waitForWindow(in: app, toUseLandscapeLayout: false)

        let switcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(switcher.waitForExistence(timeout: 8))
        XCTAssertEqual(switcher.label, "Active brand: Aurora Energy")
        XCTAssertTrue(app.buttons["collection-toolbar.overflow"].isHittable)
        keepScreenshot(named: "Issue 126 - Portrait-only iPhone toolbar", from: app)
        XCUIDevice.shared.orientation = .portrait
    }

    func testUserCreatedBrandStartsEmptyAndFridgeEditingIsStaged() {
        let freshApp = launchApp()
        openTab("Settings", in: freshApp)
        XCTAssertFalse(freshApp.buttons["settings.brands-fridge.manage"].exists)
        XCTAssertFalse(freshApp.buttons["settings.fridge.edit"].exists)

        let brandAndFridge = freshApp.buttons["settings.brand-fridge.open"]
        XCTAssertTrue(brandAndFridge.waitForExistence(timeout: 5))
        brandAndFridge.tap()
        XCTAssertTrue(freshApp.navigationBars["Brand & Fridge"].waitForExistence(timeout: 5))

        // Manage Brands now pushes a dedicated page while preserving the staged Save/Cancel
        // contract and the canonical Brand & Fridge parent destination.
        freshApp.buttons["brand-fridge.manage"].tap()
        XCTAssertTrue(freshApp.navigationBars["Manage Brands"].waitForExistence(timeout: 5))
        XCTAssertTrue(freshApp.staticTexts["No brands yet"].waitForExistence(timeout: 5))
        XCTAssertFalse(freshApp.staticTexts["Monster Energy"].exists)
        XCTAssertFalse(freshApp.staticTexts["Red Bull"].exists)
        freshApp.buttons["brand-settings.cancel"].tap()
        XCTAssertTrue(freshApp.navigationBars["Brand & Fridge"].waitForExistence(timeout: 5))

        freshApp.buttons["brand-fridge.manage"].tap()
        XCTAssertTrue(freshApp.navigationBars["Manage Brands"].waitForExistence(timeout: 5))
        freshApp.buttons["brand-fridge.add"].tap()
        let nameField = freshApp.textFields["Brand name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("Red Bull")
        freshApp.buttons["Save"].tap()
        let saveBrandChanges = freshApp.buttons["brand-settings.save"]
        scrollToElement(saveBrandChanges, in: freshApp)
        saveBrandChanges.tap()
        openTab("Fridge", in: freshApp)

        // The name is allowed, but it was created as an ordinary UUID-backed brand and owns no
        // default drinks or expedition content.
        let createdBrand = freshApp.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Red Bull")
        ).firstMatch
        XCTAssertTrue(createdBrand.waitForExistence(timeout: 8))
        createdBrand.tap()
        XCTAssertTrue(freshApp.buttons["collection.empty.primary-action"].waitForExistence(timeout: 8))

        let fixtureApp = launchApp(usesUserCreatedBrandFixture: true)
        openTab("Settings", in: fixtureApp)
        fixtureApp.buttons["settings.brand-fridge.open"].tap()
        XCTAssertTrue(fixtureApp.navigationBars["Brand & Fridge"].waitForExistence(timeout: 5))
        let legacyLayoutEditor = fixtureApp.buttons["brand-fridge.organisation.edit"]
        XCTAssertTrue(legacyLayoutEditor.label.hasPrefix("Customise Legacy Layout"))
        legacyLayoutEditor.tap()
        XCTAssertTrue(fixtureApp.navigationBars["Legacy Layout"].waitForExistence(timeout: 5))
        let summitCard = fixtureApp.otherElements["fridge.brand.\(summitBrandID)"]
        scrollToElement(summitCard, in: fixtureApp)
        let savedPosition = summitCard.value as? String
        XCTAssertNotNil(savedPosition)
        dragFridgeBrand(summitBrandID, before: auroraBrandID, in: fixtureApp)
        XCTAssertNotEqual(summitCard.value as? String, savedPosition)
        fixtureApp.buttons["Cancel"].tap()

        fixtureApp.buttons["brand-fridge.organisation.edit"].tap()
        let reopenedSummitCard = fixtureApp.otherElements["fridge.brand.\(summitBrandID)"]
        scrollToElement(reopenedSummitCard, in: fixtureApp)
        XCTAssertEqual(reopenedSummitCard.value as? String, savedPosition)
    }

    func testBrandAndFridgeDeepLinkOpensCanonicalSettingsSection() {
        let app = launchApp(
            routeURL: "sipped://v1/settings/brands",
            usesUserCreatedBrandFixture: true
        )

        // The stable route now remains in the navigation stack as the one canonical destination,
        // while the former root-level management and editor buttons stay removed.
        XCTAssertTrue(app.navigationBars["Brand & Fridge"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["brand-fridge.manage"].exists)
        XCTAssertFalse(app.buttons["brand-fridge.add"].exists)
        let startupPicker = app.descendants(matching: .any)["brand-fridge.startup.picker"]
        scrollToElement(startupPicker, in: app)
        XCTAssertTrue(startupPicker.exists)
        XCTAssertEqual(
            app.descendants(matching: .any)
                .matching(identifier: "brand-fridge.startup.picker").count,
            1
        )
        let styleOptions = app.buttons.matching(identifier: "brand-fridge.style.picker")
        XCTAssertEqual(styleOptions.count, 4)
        XCTAssertTrue(app.buttons["List"].exists)
        XCTAssertFalse(app.segmentedControls["brand-fridge.presentation.picker"].exists)
        XCTAssertTrue(app.buttons["brand-fridge.organisation.edit"].exists)
        XCTAssertTrue(
            app.buttons["brand-fridge.organisation.edit"].label
                .hasPrefix("Customise Legacy Layout")
        )
        XCTAssertFalse(app.buttons["settings.brands-fridge.manage"].exists)
        XCTAssertFalse(app.buttons["settings.fridge.edit"].exists)

        // The manager now has its own page, while an individual brand's controls continue to
        // disclose in place so the staged draft remains visible as one editing surface.
        let manageBrands = app.buttons["brand-fridge.manage"]
        scrollToElement(manageBrands, in: app)
        manageBrands.tap()
        XCTAssertTrue(app.navigationBars["Manage Brands"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["brand-fridge.add"].exists)
        let firstBrandCard = app.descendants(matching: .any)[
            "brand-settings.card.\(auroraBrandID)"
        ]
        XCTAssertTrue(firstBrandCard.waitForExistence(timeout: 5))
        // The dedicated page keeps brand cards centred within the standard List margins.
        XCTAssertEqual(
            firstBrandCard.frame.midX,
            app.windows.firstMatch.frame.midX,
            accuracy: 1
        )
        let brandSettings = app.buttons["brand-settings.details.\(auroraBrandID)"]
        scrollToElement(brandSettings, in: app)
        brandSettings.tap()
        let themePicker = app.descendants(matching: .any)["brand-settings.theme.\(auroraBrandID)"]
        scrollToElement(themePicker, in: app)
        XCTAssertTrue(app.switches["brand-settings.texture.\(auroraBrandID)"].exists)
        XCTAssertTrue(app.switches["brand-settings.stories.\(auroraBrandID)"].exists)
        // Startup now has one top-level entry, while reference metadata and ordering controls no
        // longer appear inside Manage Brands or its per-brand disclosure.
        XCTAssertFalse(app.staticTexts["Catalogue"].exists)
        XCTAssertFalse(app.staticTexts["Position 1"].exists)
        XCTAssertFalse(app.buttons["Move Aurora Energy up"].exists)
        XCTAssertFalse(app.buttons["Move Aurora Energy down"].exists)
        keepScreenshot(named: "Manage Brands - Dedicated themed page", from: app)
    }

    func testCanDesignAndSecondaryColourPersistForAUserBrand() {
        let sessionID = UUID().uuidString
        var app = launchApp(
            routeURL: "sipped://v1/settings/brands",
            usesUserCreatedBrandFixture: true,
            sessionID: sessionID
        )

        // Open the dedicated brand manager and the reusable design picker through the same
        // controls a person uses, ensuring the feature does not depend on a test-only route.
        let manageBrands = app.buttons["brand-fridge.manage"]
        scrollToElement(manageBrands, in: app)
        manageBrands.tap()
        let brandSettings = app.buttons["brand-settings.details.\(auroraBrandID)"]
        scrollToElement(brandSettings, in: app)
        brandSettings.tap()
        let canDesign = app.buttons["brand-settings.can-design.\(auroraBrandID)"]
        scrollToElement(canDesign, in: app)
        canDesign.tap()

        XCTAssertTrue(app.navigationBars["Can Design"].waitForExistence(timeout: 8))
        let secondColour = app.descendants(matching: .any)["can-design.secondary-colour"]
        XCTAssertTrue(secondColour.waitForExistence(timeout: 5))
        XCTAssertTrue(secondColour.buttons["White / Black"].isSelected)
        XCTAssertTrue(secondColour.buttons["Theme Accent"].exists)
        keepScreenshot(named: "Issue 142 - Adaptive second colour", from: app)
        secondColour.buttons["Theme Accent"].tap()

        // Bolt is one of the four additional vector presets. Scrolling to its stable identifier also
        // proves the adaptive grid exposes the complete catalogue with at least three columns.
        let bolt = app.buttons["can-design.bolt"]
        scrollToElement(bolt, in: app)
        bolt.tap()
        keepScreenshot(named: "Issue 142 - Can design picker", from: app)
        app.buttons["Done"].tap()

        let stagedDesign = app.buttons["brand-settings.can-design.\(auroraBrandID)"]
        XCTAssertTrue(stagedDesign.waitForExistence(timeout: 5))
        XCTAssertTrue(stagedDesign.label.contains("Bolt"))
        XCTAssertTrue(stagedDesign.label.contains("Theme Accent"))
        let saveChanges = app.buttons["brand-settings.save"]
        scrollToElement(saveChanges, in: app)
        saveChanges.tap()
        XCTAssertTrue(manageBrands.waitForExistence(timeout: 5))
        app.terminate()

        // Relaunching the same isolated fixture session verifies file-store persistence rather than
        // accepting only the manager's transient draft state. Omitting the seed flag is deliberate:
        // the second process must load the file written by Save Changes instead of recreating it.
        app = launchApp(
            routeURL: "sipped://v1/settings/brands",
            sessionID: sessionID
        )
        let reopenedManager = app.buttons["brand-fridge.manage"]
        scrollToElement(reopenedManager, in: app)
        reopenedManager.tap()
        let reopenedSettings = app.buttons["brand-settings.details.\(auroraBrandID)"]
        scrollToElement(reopenedSettings, in: app)
        reopenedSettings.tap()
        let persistedDesign = app.buttons["brand-settings.can-design.\(auroraBrandID)"]
        scrollToElement(persistedDesign, in: app)
        XCTAssertTrue(persistedDesign.label.contains("Bolt"))
        XCTAssertTrue(persistedDesign.label.contains("Theme Accent"))
    }

    func testUnknownLegacyBrandRouteShowsExplicitRecovery() {
        let app = launchApp(routeURL: "sipped://v1/brand/red-bull/collection")
        XCTAssertTrue(app.staticTexts["Brand is not supported"].waitForExistence(timeout: 15))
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
        // Backup and restore now lives behind the dedicated Data Management destination; follow
        // that production route before checking that dismissal returns to the real restore action.
        let dataManagementDestination = app.buttons["settings.data-management.open"]
        scrollToElement(dataManagementDestination, in: app)
        dataManagementDestination.tap()
        XCTAssertTrue(app.navigationBars["Data Management"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["backup.restore.open-picker"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Import Collection"].exists)
        app.navigationBars["Data Management"].buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        // Appearance now owns a dedicated Settings destination, so the journey verifies both the
        // top-level discovery card and the preserved production theme controls behind it.
        let appearanceDestination = app.buttons["settings.appearance.open"]
        // Returning from Data Management preserves the settings scroll offset, which leaves this
        // earlier destination above the viewport; restore the top of the list before locating it.
        for _ in 0..<8 where !appearanceDestination.isHittable {
            app.swipeDown()
        }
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
        app.buttons["settings.brand-fridge.open"].tap()
        let styleOptions = app.buttons.matching(identifier: "brand-fridge.style.picker")
        let accessibilityOverrideExplanation = app.staticTexts[
            "List is used automatically at accessibility text sizes so every brand remains readable."
        ]
        // Scroll using the enabled explanatory text because XCTest intentionally reports the
        // disabled picker rows as non-hittable even when they are visible.
        scrollToElement(accessibilityOverrideExplanation, in: app)
        XCTAssertEqual(styleOptions.count, 4)
        XCTAssertTrue(app.buttons["List"].exists)
        for index in 0..<styleOptions.count {
            XCTAssertFalse(styleOptions.element(boundBy: index).isEnabled)
        }

        // Reopening the canonical page resets the native List to its Brands group. Brand creation
        // then remains reachable from the dedicated management page at this Dynamic Type size.
        app.navigationBars["Brand & Fridge"].buttons["Settings"].tap()
        app.buttons["settings.brand-fridge.open"].tap()
        let manageBrands = app.buttons["brand-fridge.manage"]
        XCTAssertTrue(manageBrands.waitForExistence(timeout: 5))
        XCTAssertTrue(manageBrands.isHittable)
        manageBrands.tap()
        XCTAssertTrue(app.navigationBars["Manage Brands"].waitForExistence(timeout: 5))
        let addBrand = app.buttons["brand-fridge.add"]
        XCTAssertTrue(addBrand.waitForExistence(timeout: 5))
        XCTAssertTrue(addBrand.isHittable)
        addBrand.tap()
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

        let saveBrandChanges = app.buttons["brand-settings.save"]
        scrollToElement(saveBrandChanges, in: app)
        saveBrandChanges.tap()
        openTab("Fridge", in: app)
        let brand = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "fridge.brand.")
        ).firstMatch
        XCTAssertTrue(brand.waitForExistence(timeout: 8))
        XCTAssertTrue(brand.isHittable)
        XCTAssertTrue(brand.label.hasPrefix(longBrandName))
        XCTAssertFalse((brand.value as? String ?? "").isEmpty)
        keepScreenshot(named: "Issue 126 - Full long brand at Accessibility XXXL", from: app)
        brand.tap()

        // An empty custom collection uses intrinsic vertical sizing, keeping its primary action
        // above the floating tab bar and available to both touch and assistive technologies.
        let emptyAction = app.buttons["collection.empty.primary-action"]
        XCTAssertTrue(emptyAction.waitForExistence(timeout: 8))
        XCTAssertTrue(emptyAction.isHittable)
        XCTAssertEqual(emptyAction.label, "Add drink")
        let collectionScopeSwitcher = app.buttons["brand-scope.switcher"]
        XCTAssertTrue(collectionScopeSwitcher.exists)
        // A compact toolbar label avoids clipping, while the full custom name remains available
        // as the control's accessibility value for VoiceOver users.
        XCTAssertEqual(collectionScopeSwitcher.label, "Active brand")
        XCTAssertEqual(collectionScopeSwitcher.value as? String, longBrandName)
        // Let the pushed collection finish its navigation transition before capturing the empty
        // state; otherwise the screenshot can retain the source fridge marquee over the destination.
        Thread.sleep(forTimeInterval: 0.5)
        keepScreenshot(named: "Issue 126 - Empty collection CTA at Accessibility XXXL", from: app)
    }

    func testSavedRecoveryRestoresCollectionAfterProcessRelaunch() {
        let session = UUID().uuidString
        var app = launchApp(backupRestorePreview: true, usesUserCreatedBrandFixture: true, sessionID: session)
        openTab("Settings", in: app)
        XCTAssertTrue(app.navigationBars["Restore Preview"].waitForExistence(timeout: 15))
        app.buttons["Replace backup scope"].tap()
        app.buttons["backup.restore.confirm"].tap()
        app.alerts.buttons["Replace Synced Data"].tap()
        XCTAssertTrue(app.alerts["Restore complete"].waitForExistence(timeout: 20))
        app.terminate()

        // Reopen the same store without reseeding its deleted drinks or injecting a restore URL.
        app = launchApp(sessionID: session)
        openTab("Settings", in: app)
        let destination = app.buttons["settings.data-management.open"]
        scrollToElement(destination, in: app)
        destination.tap()
        let checkpoint = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "backup.recovery.preview.")).firstMatch
        scrollToElement(checkpoint, in: app)
        checkpoint.tap()
        XCTAssertTrue(app.navigationBars["Restore Preview"].waitForExistence(timeout: 15))
        app.buttons["backup.restore.confirm"].tap()
        let success = app.alerts["Restore complete"]
        XCTAssertTrue(success.waitForExistence(timeout: 20))
        XCTAssertTrue(success.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "Added [1-9][0-9]* new cans?\\..*")).firstMatch.exists)
    }

    func testAppearanceControlsExposeNamesAndValuesAtLargestTextSize() {
        let app = launchApp(preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL")
        openTab("Settings", in: app)
        let destination = app.buttons["settings.appearance.open"]
        scrollToElement(destination, in: app)
        destination.tap()

        // Query by spoken title and native role in screen order; every switch retains its state.
        for label in ["Random Appearance Each Day", "Collection shelf view", "Show Wishlist Features",
                      "Tint images with theme colour", "Reduce motion"] {
            let control = app.switches.matching(NSPredicate(format: "label == %@", label)).firstMatch
            for _ in 0..<30 where !control.isHittable { app.swipeUp() }
            XCTAssertTrue(control.isHittable, label)
            XCTAssertTrue(["0", "1"].contains(control.value as? String ?? ""), label)
            XCTAssertTrue(app.frame.contains(control.frame), label)
            if label == "Tint images with theme colour" {
                if control.value as? String == "0" { control.tap() }
                let slider = app.sliders["Intensity"]
                scrollToElement(slider, in: app)
                XCTAssertEqual(slider.value as? String, "25%")
                slider.adjust(toNormalizedSliderPosition: 0.75)
                XCTAssertNotEqual(slider.value as? String, "25%")
                XCTAssertTrue((slider.value as? String)?.contains("%") == true)
                keepScreenshot(named: "Image tint at accessibility XXXL", from: app)
            }
        }
    }

    @MainActor
    func testAppearanceVoiceOverSpeaksNamedControlsAndValues() throws {
        #if targetEnvironment(simulator) && compiler(>=6.4)
        guard #available(iOS 27, *) else { throw XCTSkip("VoiceOver speech capture requires iOS 27.") }
        let voiceOver = XCUIDevice.shared.voiceOverService
        let wasEnabled = voiceOver.isEnabled
        var speech: [String] = []
        defer {
            if !speech.isEmpty {
                let transcript = XCTAttachment(string: speech.joined(separator: "\n"))
                transcript.name = "Appearance VoiceOver utterances"
                transcript.lifetime = .keepAlways
                add(transcript)
            }
            if voiceOver.isEnabled != wasEnabled {
                XCTAssertNoThrow(try wasEnabled ? voiceOver.enable() : voiceOver.disable())
            }
        }
        if wasEnabled { try voiceOver.disable() }

        let app = launchApp()
        openTab("Settings", in: app)
        let appearance = app.buttons["settings.appearance.open"]
        scrollToElement(appearance, in: app)
        appearance.tap()

        // Enable tint before starting VoiceOver so its adjustable control is in the traversal.
        let tint = app.switches["Tint images with theme colour"]
        scrollToElement(tint, in: app)
        if tint.value as? String == "0" { tint.tap() }
        XCTAssertEqual(tint.value as? String, "1")
        let daily = app.switches["appearance.daily.toggle"]
        for _ in 0..<8 where !daily.isHittable { app.swipeDown() }
        XCTAssertTrue(daily.isHittable)
        try voiceOver.enable()

        let switches = [
            "Random Appearance Each Day": "off",
            "Collection shelf view": "off",
            "Show Wishlist Features": "on",
            "Tint images with theme colour": "on",
            "Reduce motion": "off",
        ]
        var heard: Set<String> = []
        func capture(_ utterance: String) {
            speech.append(utterance)
            let phrase = utterance.lowercased()
            let words = phrase.split(whereSeparator: { !$0.isLetter })
            for (title, state) in switches where phrase.contains(title.lowercased()) && words.contains(Substring(state)) {
                heard.insert(title)
            }
            if phrase.contains("intensity"), phrase.contains("25%") || phrase.contains("25 percent") {
                heard.insert("Intensity")
            }
        }

        // Walk VoiceOver's own focus order. A visual heading with the same words cannot satisfy
        // a switch assertion without its spoken state or the slider's spoken percentage.
        if let initialSpeech = try? voiceOver.currentSpeech() { capture(initialSpeech.utterance) }
        let expected = Set(switches.keys).union(["Intensity"])
        for _ in 0..<96 where heard != expected {
            capture(try voiceOver.moveForward().utterance)
        }
        XCTAssertEqual(heard, expected, "Missing VoiceOver output for \(expected.subtracting(heard).sorted())")
        #else
        throw XCTSkip("VoiceOver automation requires a supported simulator and Xcode SDK.")
        #endif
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

    func testAllFridgeLayoutStylesSupportDragSaveCancelHideAndReset() {
        let app = launchApp(routeURL: "sipped://v1/settings/brands", usesUserCreatedBrandFixture: true)
        let styles = [
            ("Legacy", "Legacy Layout"),
            ("Stylised Brands", "Stylised Brands Layout"),
            ("Mini Fridge", "Mini Fridge Layout"),
            ("List", "List Order"),
        ]

        for (style, title) in styles {
            // Every style uses the same saved layout, so finish each iteration at default order.
            // Selecting through the real Settings controls also checks the style-specific route.
            for _ in 0..<3 { app.swipeDown() }
            let option = app.buttons[style]
            scrollToElement(option, in: app)
            option.tap()
            let openEditor = app.buttons["brand-fridge.organisation.edit"]
            scrollToElement(openEditor, in: app)
            openEditor.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            let summit = app.otherElements["fridge.brand.\(summitBrandID)"]
            scrollToElement(summit, in: app)
            let savedPosition = summit.value as? String
            XCTAssertNotNil(savedPosition)
            XCTAssertLessThanOrEqual(summit.frame.height, 90)

            dragFridgeBrand(summitBrandID, before: auroraBrandID, in: app)
            XCTAssertLessThan(
                summit.frame.minY, app.otherElements["fridge.brand.\(auroraBrandID)"].frame.minY
            )
            keepScreenshot(named: "Fridge drag handles - \(style)", from: app)
            app.buttons["Cancel"].tap()
            openEditor.tap()
            XCTAssertEqual(summit.value as? String, savedPosition)

            dragFridgeBrand(summitBrandID, before: auroraBrandID, in: app)
            app.buttons["Done"].tap()
            // Relaunch proves Done wrote the durable layout instead of just updating the sheet.
            app.terminate()
            app.launch()
            XCTAssertTrue(app.navigationBars["Brand & Fridge"].waitForExistence(timeout: 8))
            scrollToElement(openEditor, in: app)
            openEditor.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            XCTAssertLessThan(
                summit.frame.minY, app.otherElements["fridge.brand.\(auroraBrandID)"].frame.minY
            )

            // Hide remains independent of dragging; Add restores its retained placement.
            app.buttons["fridge.hide.\(summitBrandID)"].tap()
            XCTAssertFalse(summit.exists)
            let add = buttonStarting(with: "Add Summit Charge", in: app)
            scrollToElement(add, in: app)
            add.tap()
            // List virtualises rows above the viewport. Re-adding a brand can place its retained
            // shelf above the Add row, so bring it back on screen before checking restoration.
            for _ in 0..<3 where !summit.exists { app.swipeDown() }
            XCTAssertTrue(summit.waitForExistence(timeout: 5))
            let restore = app.buttons["Restore Default Layout"]
            scrollToElement(restore, in: app)
            restore.tap()
            let confirm = app.sheets.buttons["Restore Default Layout"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            confirm.tap()
            XCTAssertLessThan(
                app.otherElements["fridge.brand.\(auroraBrandID)"].frame.minY, summit.frame.minY
            )
            app.buttons["Done"].tap()
        }
    }

    func testFridgeDragHandlesAtAccessibilityTextSize() {
        let app = launchApp(
            routeURL: "sipped://v1/settings/brands",
            usesUserCreatedBrandFixture: true,
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL"
        )
        let editor = app.buttons["brand-fridge.organisation.edit"]
        scrollToElement(editor, in: app)
        editor.tap()
        let brand = app.otherElements["fridge.brand.\(auroraBrandID)"]
        scrollToElement(brand, in: app)
        XCTAssertLessThanOrEqual(brand.frame.maxX, app.windows.firstMatch.frame.maxX)
        keepScreenshot(named: "Fridge drag handles - large text", from: app)
        XCTAssertTrue(app.buttons["fridge.hide.\(auroraBrandID)"].exists)
        app.buttons["Cancel"].tap()
    }

    private func dragFridgeBrand(_ brandID: String, before targetID: String, in app: XCUIApplication) {
        let source = app.otherElements["fridge.brand.\(brandID)"]
        let target = app.otherElements["fridge.brand.\(targetID)"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        // The native cell includes the reorder area; the SwiftUI accessibility container may
        // describe only its content. Derive the handle coordinate from that full cell when present.
        let cell = app.cells.containing(.any, identifier: "fridge.brand.\(brandID)").firstMatch
        let trailingEdge = cell.exists ? cell.frame.maxX : app.frame.maxX - 28
        let handle = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: trailingEdge - 24, dy: source.frame.midY)
        )
        let destination = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: trailingEdge - 24, dy: target.frame.minY)
        )
        handle.press(forDuration: 0.5, thenDragTo: destination)
    }

    func testThreeFridgeStylesRenderPersistAndPreserveBrandNavigation() {
        let sessionID = UUID().uuidString
        var app = launchApp(usesUserCreatedBrandFixture: true, sessionID: sessionID)
        XCTAssertTrue(app.descendants(matching: .any)["fridge.legacy"].waitForExistence(timeout: 8))

        openTab("Settings", in: app)
        XCTAssertFalse(app.buttons["settings.brands-fridge.manage"].exists)
        XCTAssertFalse(app.buttons["settings.fridge.edit"].exists)

        // Appearance remains a dedicated destination but no longer exposes or resets fridge style.
        let appearanceDestination = app.buttons["settings.appearance.open"]
        scrollToElement(appearanceDestination, in: app)
        appearanceDestination.tap()
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.segmentedControls["appearance.fridge-style.picker"].exists)
        XCTAssertFalse(app.buttons["Reset Fridge Style"].exists)
        app.navigationBars["Appearance"].buttons["Settings"].tap()

        let brandAndFridge = app.buttons["settings.brand-fridge.open"]
        scrollToElement(brandAndFridge, in: app)
        brandAndFridge.tap()
        XCTAssertTrue(app.navigationBars["Brand & Fridge"].waitForExistence(timeout: 5))

        let styleOptions = app.buttons.matching(identifier: "brand-fridge.style.picker")
        let listStyleOption = app.buttons["List"]
        scrollToElement(listStyleOption, in: app)
        XCTAssertEqual(styleOptions.count, 4)
        let orderedStyleTitles = ["List", "Legacy", "Stylised Brands", "Mini Fridge"]
        orderedStyleTitles.forEach { title in
            XCTAssertTrue(app.buttons[title].exists)
        }
        // Comparing the row frames proves CaseIterable order reaches the visible picker rather
        // than merely checking that all four renamed options are present.
        let styleOptionPositions = orderedStyleTitles.map {
            app.buttons[$0].frame.minY
        }
        XCTAssertEqual(styleOptionPositions, styleOptionPositions.sorted())
        app.buttons["Stylised Brands"].tap()
        XCTAssertTrue(
            buttonStarting(with: "Customise Stylised Brands Layout", in: app)
                .waitForExistence(timeout: 5)
        )
        // The explanation changes height with the selection, so reacquire List after SwiftUI has
        // settled instead of tapping a row coordinate captured before that layout update.
        let settledListStyleOption = app.buttons["List"]
        scrollToElement(settledListStyleOption, in: app)
        settledListStyleOption.tap()
        XCTAssertTrue(
            buttonStarting(with: "Customise List Order", in: app)
                .waitForExistence(timeout: 5)
        )
        let listLayoutEditor = app.buttons["brand-fridge.organisation.edit"]
        scrollToElement(listLayoutEditor, in: app)
        listLayoutEditor.tap()
        XCTAssertTrue(app.navigationBars["List Order"].waitForExistence(timeout: 5))
        let listBrand = app.otherElements["fridge.brand.\(auroraBrandID)"]
        scrollToElement(listBrand, in: app)
        XCTAssertTrue(app.descendants(matching: .any)["fridge.layout.list"].exists)
        XCTAssertFalse(app.buttons["fridge.move.\(auroraBrandID).up"].exists)
        XCTAssertFalse(app.buttons["fridge.move.\(auroraBrandID).down"].exists)
        XCTAssertFalse(app.buttons["fridge.move.\(auroraBrandID).left"].exists)
        XCTAssertFalse(app.buttons["fridge.move.\(auroraBrandID).right"].exists)
        keepScreenshot(named: "Issue 138 - Dynamic List order editor", from: app)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Brand & Fridge"].waitForExistence(timeout: 5))
        keepScreenshot(named: "Issue 138 - Unified fridge presentation settings", from: app)

        openTab("Fridge", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["fridge.list"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Show visual fridge"].exists)
        XCTAssertFalse(app.buttons["Show accessible brand list"].exists)
        XCTAssertFalse(app.buttons["Edit Fridge"].exists)

        // The existing UserDefaults key proves the moved List preference survives a real relaunch.
        app.terminate()
        app = launchApp(usesUserCreatedBrandFixture: true, sessionID: sessionID)
        XCTAssertTrue(app.descendants(matching: .any)["fridge.list"].waitForExistence(timeout: 8))

        openTab("Settings", in: app)
        app.buttons["settings.brand-fridge.open"].tap()
        let persistedStyleOptions = app.buttons.matching(identifier: "brand-fridge.style.picker")
        let stylisedBrandsOption = app.buttons["Stylised Brands"]
        scrollToElement(stylisedBrandsOption, in: app)
        XCTAssertEqual(persistedStyleOptions.count, 4)
        stylisedBrandsOption.tap()
        XCTAssertTrue(
            buttonStarting(with: "Customise Stylised Brands Layout", in: app)
                .waitForExistence(timeout: 5)
        )

        openTab("Fridge", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["fridge.display"].waitForExistence(timeout: 8))
        let brand = app.descendants(matching: .any)["fridge.brand.\(auroraBrandID)"]
        XCTAssertTrue(brand.waitForExistence(timeout: 8))
        XCTAssertTrue(brand.isHittable)
        keepScreenshot(named: "Fridge Style - Stylised Brands", from: app)

        // Returning to the preserved Brand & Fridge stack selects Mini Fridge without
        // recreating either the layout binding or the Settings destination.
        openTab("Settings", in: app)
        XCTAssertTrue(app.navigationBars["Brand & Fridge"].waitForExistence(timeout: 5))
        let preservedStyleOptions = app.buttons.matching(identifier: "brand-fridge.style.picker")
        let miniFridgeOption = app.buttons["Mini Fridge"]
        scrollToElement(miniFridgeOption, in: app)
        XCTAssertEqual(preservedStyleOptions.count, 4)
        miniFridgeOption.tap()
        XCTAssertTrue(
            buttonStarting(with: "Customise Mini Fridge Layout", in: app)
                .waitForExistence(timeout: 5)
        )

        openTab("Fridge", in: app)
        XCTAssertTrue(
            app.descendants(matching: .any)["fridge.all-brands"].waitForExistence(timeout: 8)
        )
        XCTAssertTrue(app.staticTexts["All brands together"].exists)
        keepScreenshot(named: "Fridge Style - Mini Fridge", from: app)

        // Style and the returned Fridge presentation both keep their established AppStorage values.
        app.terminate()
        let relaunched = launchApp(
            usesUserCreatedBrandFixture: true,
            sessionID: sessionID
        )
        XCTAssertTrue(
            relaunched.descendants(matching: .any)["fridge.all-brands"].waitForExistence(timeout: 8)
        )
        let persistedBrand = relaunched.descendants(matching: .any)[
            "fridge.brand.\(auroraBrandID)"
        ]
        XCTAssertTrue(persistedBrand.waitForExistence(timeout: 8))
        persistedBrand.tap()
        XCTAssertTrue(relaunched.buttons["brand-scope.switcher"].waitForExistence(timeout: 8))
    }

    func testWishlistFeaturesCanBeHiddenWithoutRemovingStoredRecords() {
        let app = launchApp(
            additionalLaunchEnvironment: [
                "SIPPED_TEST_BRAND_FIXTURE": "wishlist-hidden",
                "SIPPED_TEST_WISHLIST_FEATURES": "0",
            ]
        )

        // The fixture contains one real Wishlist record. It remains navigable as a neutral tracked
        // drink while the fridge summary and accessibility tree omit wishlist-specific wording.
        let auroraBrand = app.descendants(matching: .any)["fridge.brand.\(auroraBrandID)"]
        XCTAssertTrue(auroraBrand.waitForExistence(timeout: 8))
        XCTAssertFalse(
            (auroraBrand.value as? String ?? "").localizedCaseInsensitiveContains("wishlist")
        )
        auroraBrand.tap()
        XCTAssertTrue(app.staticTexts["Aurora Future"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Wishlist"].exists)

        openTab("Stats", in: app)
        XCTAssertFalse(app.staticTexts["Wishlist"].exists)

        openTab("Settings", in: app)
        let appearanceDestination = app.buttons["settings.appearance.open"]
        scrollToElement(appearanceDestination, in: app)
        appearanceDestination.tap()
        let wishlistToggle = app.switches["appearance.wishlist-features.toggle"]
        scrollToElement(wishlistToggle, in: app)
        XCTAssertEqual(wishlistToggle.value as? String, "0")
    }

    private func launchApp(
        routeURL: String? = nil,
        backupRestorePreview: Bool = false,
        appIconID: String? = nil,
        usesUserCreatedBrandFixture: Bool = false,
        preferredContentSizeCategory: String? = nil,
        additionalLaunchArguments: [String] = [],
        additionalLaunchEnvironment: [String: String] = [:],
        sessionID: String = UUID().uuidString
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        // One UUID owns one fixture store. Tests never reuse or open the simulator's normal store.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = sessionID
        for (key, value) in additionalLaunchEnvironment {
            app.launchEnvironment[key] = value
        }
        if let routeURL { app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] = routeURL }
        if backupRestorePreview { app.launchEnvironment["SIPPED_TEST_BACKUP_RESTORE_PREVIEW"] = "1" }
        if let appIconID { app.launchEnvironment["SIPPED_TEST_APP_ICON_ID"] = appIconID }
        if usesUserCreatedBrandFixture {
            app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "user-created-populated"
        }
        if let preferredContentSizeCategory {
            // UIKit consumes this documented testing default before SwiftUI builds the first view.
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", preferredContentSizeCategory]
        }
        app.launchArguments += additionalLaunchArguments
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

    private func buttonStarting(with title: String, in app: XCUIApplication) -> XCUIElement {
        // Settings action buttons expose their subtitle in the combined accessibility label, so
        // prefix matching keeps the test anchored to the visible action title and its real target.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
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
