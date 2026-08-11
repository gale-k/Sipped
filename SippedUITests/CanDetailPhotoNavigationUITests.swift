#if os(iOS)
import XCTest

final class CanDetailPhotoNavigationUITests: XCTestCase {
    private let fixtureBrandID = "11111111-1111-4111-8111-111111111111"
    // Stable fixture IDs let the test select records by route identity instead of ambiguous text.
    private let contextMiddleID = "63000000-0000-4000-8000-000000000002"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testRapidArrowNavigationNeverShowsThePreviousPhoto() {
        let app = launchPhotoFixture()
        let alphaCard = app.staticTexts["Alpha Portrait"]
        XCTAssertTrue(alphaCard.waitForExistence(timeout: 8))
        alphaCard.tap()

        XCTAssertTrue(app.buttons["Photo of Alpha Portrait"].waitForExistence(timeout: 5))
        keepScreenshot(named: "Issue 132 - Full hero portrait", from: app)
        let next = app.buttons["Next drink"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()

        let bravoDetail = app.descendants(matching: .any)[
            "drink-detail.\(fixtureBrandID).61000000-0000-4000-8000-000000000002"
        ]
        XCTAssertTrue(bravoDetail.waitForExistence(timeout: 5))
        // Route-keyed fallback metadata is available in B's first hierarchy. The cancelled A cache
        // must not remain visible inside B even while secondary analysis is still pending.
        XCTAssertTrue(bravoDetail.staticTexts["Bravo Landscape"].exists)
        XCTAssertFalse(bravoDetail.staticTexts["Alpha Portrait"].exists)
        // The new decode is allowed to still be pending, but stale artwork is never acceptable.
        XCTAssertFalse(app.buttons["Photo of Alpha Portrait"].exists)
        let thumbnailMarker = app.staticTexts["can-detail.thumbnail-ready"]
        XCTAssertTrue(thumbnailMarker.waitForExistence(timeout: 5))
        XCTAssertTrue(thumbnailMarker.label.hasPrefix("Can Detail thumbnail ready from"))
        next.tap()

        XCTAssertTrue(app.staticTexts["Charlie Portrait"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Photo of Charlie Portrait"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Photo of Alpha Portrait"].exists)
        XCTAssertFalse(app.buttons["Photo of Bravo Landscape"].exists)
        keepScreenshot(named: "Issue 132 - Full hero rapid navigation", from: app)

        next.tap()
        XCTAssertTrue(app.staticTexts["Delta No Photo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No photo yet"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Photo of Charlie Portrait"].exists)
        keepScreenshot(named: "Issue 132 - Full hero no photo", from: app)

        // Charlie was loaded moments ago, so returning to it should resolve synchronously from the
        // decoded memory cache instead of displaying a spinner or decoding the original again.
        app.buttons["Previous drink"].tap()
        XCTAssertTrue(app.staticTexts["Charlie Portrait"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Photo of Charlie Portrait"].waitForExistence(timeout: 1))
        // Returning to the prefetched decoded image exercises the synchronous-memory-hit path;
        // readiness must still publish even when no later loader state change is available.
        XCTAssertTrue(thumbnailMarker.waitForExistence(timeout: 1))
        XCTAssertTrue(thumbnailMarker.label.hasPrefix("Can Detail thumbnail ready from"))
    }

    func testReadinessMarkersReportCorePhotoSecondaryAndDecorationPhases() throws {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000001"
        )
        XCTAssertTrue(app.staticTexts["Alpha Portrait"].waitForExistence(timeout: 8))

        let core = app.staticTexts["can-detail.core-metadata-visible"]
        let photo = app.staticTexts["can-detail.thumbnail-ready"]
        let secondary = app.staticTexts["can-detail.secondary-content-ready"]
        let decoration = app.staticTexts["can-detail.decorative-complete"]
        XCTAssertTrue(core.waitForExistence(timeout: 5))
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        XCTAssertTrue(secondary.waitForExistence(timeout: 5))
        XCTAssertTrue(decoration.waitForExistence(timeout: 5))

        let coreMilliseconds = try timingValue(from: core)
        let photoMilliseconds = try timingValue(from: photo)
        let secondaryMilliseconds = try timingValue(from: secondary)
        let decorationMilliseconds = try timingValue(from: decoration)
        XCTAssertGreaterThanOrEqual(coreMilliseconds, 0)
        XCTAssertGreaterThanOrEqual(photoMilliseconds, 0)
        XCTAssertGreaterThanOrEqual(secondaryMilliseconds, coreMilliseconds)
        XCTAssertGreaterThanOrEqual(decorationMilliseconds, coreMilliseconds)
        // Keep the exact observed phase boundaries in the xcresult so a passing UI run remains a
        // useful performance artefact instead of proving only that every readiness marker existed.
        XCTContext.runActivity(named: String(
            format: "Can Detail readiness ms: core %.3f, thumbnail %.3f, secondary %.3f, decoration %.3f",
            coreMilliseconds,
            photoMilliseconds,
            secondaryMilliseconds,
            decorationMilliseconds
        )) { _ in }

        // The no-photo record is terminal immediately and must replace the prior photo outcome,
        // rather than waiting for the anti-flicker threshold or retaining Alpha's cache phase.
        let next = app.buttons["Next drink"]
        next.tap()
        next.tap()
        next.tap()
        XCTAssertTrue(app.staticTexts["Delta No Photo"].waitForExistence(timeout: 5))
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        XCTAssertEqual(photo.label, "Can Detail has no photo")
        let noPhotoMilliseconds = try timingValue(from: photo)
        XCTAssertGreaterThanOrEqual(noPhotoMilliseconds, 0)
        XCTContext.runActivity(named: String(
            format: "Can Detail no-photo terminal ms: %.3f",
            noPhotoMilliseconds
        )) { _ in }
    }

    func testSavedStoryImmediatelyReplacesThePublishedDetailSnapshot() {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000001"
        )
        XCTAssertTrue(app.staticTexts["Alpha Portrait"].waitForExistence(timeout: 8))
        // Wait for secondary publication first so this specifically covers editing after the
        // immutable cache snapshot has become the detail screen's preferred display source.
        XCTAssertTrue(
            app.staticTexts["can-detail.secondary-content-ready"]
                .waitForExistence(timeout: 5)
        )

        let emptyStory = app.staticTexts["Add the story printed on the back of this can"]
        scrollToElement(emptyStory, in: app)
        emptyStory.tap()

        let editor = app.textViews["Can story"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let savedStory = "A freshly saved readiness story."
        editor.tap()
        editor.typeText(savedStory)
        app.buttons["Save"].tap()

        // Dismissal refreshes only Alpha's display values; it must not wait for or rerun the
        // collection-wide secondary analysis before showing the newly persisted text.
        XCTAssertTrue(app.staticTexts[savedStory].waitForExistence(timeout: 5))
    }

    func testSavedCoreEditImmediatelyReplacesThePublishedDetailSnapshot() {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000001"
        )
        XCTAssertTrue(app.staticTexts["Alpha Portrait"].waitForExistence(timeout: 8))
        // Force the route into the exact state that used to be stale: the immutable secondary
        // snapshot is already preferred before the edit form changes the live SwiftData object.
        XCTAssertTrue(
            app.staticTexts["can-detail.secondary-content-ready"]
                .waitForExistence(timeout: 5)
        )

        app.buttons["Edit"].tap()
        let nameField = app.textFields["Can name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText(" Updated")
        app.buttons["Save"].tap()

        // Core display data refreshes locally during dismissal. Record badges and Similar Drinks
        // may continue recomputing, but the saved name must never show the old snapshot meanwhile.
        XCTAssertTrue(app.staticTexts["Alpha Portrait Updated"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Alpha Portrait"].exists)
    }

    func testSingleStepArrowsReturnAndRespectBoundaries() {
        let app = launchPhotoFixture()
        let alphaCard = app.staticTexts["Alpha Portrait"]
        XCTAssertTrue(alphaCard.waitForExistence(timeout: 8))
        alphaCard.tap()

        let previous = app.buttons["Previous drink"]
        let next = app.buttons["Next drink"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertFalse(previous.isEnabled)

        // A single step in each direction must replace the typed detail route without popping it.
        next.tap()
        XCTAssertTrue(app.staticTexts["Bravo Landscape"].waitForExistence(timeout: 5))
        previous.tap()
        XCTAssertTrue(app.staticTexts["Alpha Portrait"].waitForExistence(timeout: 5))
        XCTAssertFalse(previous.isEnabled)

        // Reaching the mixed no-photo final record proves the opposite boundary is also stable.
        next.tap()
        XCTAssertTrue(app.staticTexts["Bravo Landscape"].waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(app.staticTexts["Charlie Portrait"].waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(app.staticTexts["Delta No Photo"].waitForExistence(timeout: 5))
        XCTAssertFalse(next.isEnabled)
    }

    func testDeletingCanFromDetailReturnsToCollectionWithoutCrash() {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000001"
        )
        XCTAssertTrue(app.staticTexts["Alpha Portrait"].waitForExistence(timeout: 8))

        app.buttons["Edit"].tap()
        let deleteButton = app.buttons["Delete Can"]
        scrollToElement(deleteButton, in: app)
        deleteButton.tap()

        let deleteAlert = app.alerts["Delete this can?"]
        XCTAssertTrue(deleteAlert.waitForExistence(timeout: 5))
        deleteAlert.buttons["Delete Can"].tap()

        // The form and now-invalid detail route must disappear before any view reads the deleted
        // SwiftData object again. A surviving neighbouring card proves the app returned to the
        // collection rather than terminating during the two-level dismissal.
        XCTAssertTrue(app.staticTexts["Bravo Landscape"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Alpha Portrait"].exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testCompactHeaderFitsPhotosAndClearsOldIdentity() {
        let app = launchPhotoFixture(headerLayout: "compact")
        let alphaCard = app.staticTexts["Alpha Portrait"]
        XCTAssertTrue(alphaCard.waitForExistence(timeout: 8))
        alphaCard.tap()

        XCTAssertTrue(app.buttons["Photo of Alpha Portrait"].waitForExistence(timeout: 5))
        app.buttons["Next drink"].tap()
        XCTAssertTrue(app.staticTexts["Bravo Landscape"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Photo of Bravo Landscape"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Photo of Alpha Portrait"].exists)
        keepScreenshot(named: "Issue 132 - Compact landscape", from: app)
    }

    func testCompactHeaderOpensLandscapeViewer() {
        let app = launchPhotoFixture(
            headerLayout: "compact",
            routeCanID: "61000000-0000-4000-8000-000000000002"
        )

        XCTAssertTrue(app.staticTexts["Bravo Landscape"].waitForExistence(timeout: 8))
        let bravoPhoto = app.buttons["Photo of Bravo Landscape"]
        XCTAssertTrue(bravoPhoto.waitForExistence(timeout: 5))
        bravoPhoto.tap()
        XCTAssertTrue(app.images["can-photo-viewer.image"].waitForExistence(timeout: 5))
        keepScreenshot(named: "Issue 133 - Full-screen fitted landscape", from: app)
        app.buttons["can-photo-viewer.close"].tap()
        XCTAssertTrue(app.staticTexts["Bravo Landscape"].waitForExistence(timeout: 5))
    }

    func testFullScreenViewerZoomsAndReturnsToTheSameDetailPosition() {
        let app = launchPhotoFixture()
        let alphaCard = app.staticTexts["Alpha Portrait"]
        XCTAssertTrue(alphaCard.waitForExistence(timeout: 8))
        alphaCard.tap()

        let sourcePhoto = app.buttons["Photo of Alpha Portrait"]
        XCTAssertTrue(sourcePhoto.waitForExistence(timeout: 5))
        let sourceFrameBeforePresentation = sourcePhoto.frame
        sourcePhoto.tap()

        let viewerImage = app.images["can-photo-viewer.image"]
        let closeButton = app.buttons["can-photo-viewer.close"]
        XCTAssertTrue(viewerImage.waitForExistence(timeout: 5))
        XCTAssertTrue(closeButton.waitForExistence(timeout: 5))
        XCTAssertFalse(app.otherElements["sipped.main-tabs"].isHittable)
        XCTAssertEqual(viewerImage.value as? String, "Zoom 100 percent")
        keepScreenshot(named: "Issue 133 - Full-screen fitted portrait", from: app)

        viewerImage.doubleTap()
        waitForValue("Zoom 250 percent", on: viewerImage)

        // Pinching fully inward must return the image to its fitted scale without dismissing the
        // full-screen presentation. This also protects against the cover stealing the gesture.
        viewerImage.pinch(withScale: 0.1, velocity: -1)
        waitForValue("Zoom 100 percent", on: viewerImage)
        XCTAssertTrue(closeButton.exists)

        // Zoom and pan exercise the same simultaneous gestures used on a physical touchscreen.
        // Geometry unit tests verify the exact scale and translation bounds.
        viewerImage.doubleTap()
        waitForValue("Zoom 250 percent", on: viewerImage)
        viewerImage.swipeLeft()
        keepScreenshot(named: "Issue 133 - Full-screen zoomed portrait", from: app)

        closeButton.tap()
        XCTAssertTrue(app.staticTexts["Alpha Portrait"].waitForExistence(timeout: 5))
        XCTAssertTrue(sourcePhoto.waitForExistence(timeout: 5))
        XCTAssertEqual(sourcePhoto.frame.minY, sourceFrameBeforePresentation.minY, accuracy: 2)

        // The viewer-specific 4096 request is cached after the first presentation, so reopening the
        // same photo should publish it without another visible loading interval.
        sourcePhoto.tap()
        XCTAssertTrue(app.images["can-photo-viewer.image"].waitForExistence(timeout: 1))
        app.buttons["can-photo-viewer.close"].tap()
    }

    func testNoPhotoStateDoesNotOpenViewer() {
        let app = launchPhotoFixture()
        XCTAssertTrue(app.staticTexts["Alpha Portrait"].waitForExistence(timeout: 8))
        app.staticTexts["Alpha Portrait"].tap()

        let next = app.buttons["Next drink"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        next.tap()
        next.tap()

        XCTAssertTrue(app.staticTexts["Delta No Photo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No photo yet"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["can-photo.open-viewer"].exists)
        XCTAssertFalse(app.images["can-photo-viewer.image"].exists)
    }

    func testTimelineOpensTappedDuplicateWithoutMissingSheetDependencies() {
        let app = launchRouteOwnerFixture()
        let timeline = app.buttons["Open timeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 8))
        timeline.tap()

        XCTAssertTrue(app.navigationBars["Drink Log"].waitForExistence(timeout: 5))
        let duplicate = app.staticTexts["Route Duplicate Two"]
        XCTAssertTrue(duplicate.waitForExistence(timeout: 5))
        duplicate.tap()

        // The live tap must first disambiguate the duplicate durable UUID; Can Detail then reads the
        // logging coordinator while building its header, so the sheet must inherit that dependency.
        XCTAssertTrue(app.staticTexts["Route Duplicate Two"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Next drink"].waitForExistence(timeout: 5))
    }

    func testStatsCalendarOpensTheTappedDuplicateRecord() {
        let app = launchRouteOwnerFixture()
        app.tabBars.buttons["Stats"].tap()

        let calendarTitle = app.staticTexts["Sip Happens Calendar"]
        scrollToElement(calendarTitle, in: app)
        let populatedDay = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "4 unique drinks")
        ).firstMatch
        XCTAssertTrue(populatedDay.waitForExistence(timeout: 5))
        populatedDay.tap()

        let duplicate = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Route Duplicate Two")
        ).firstMatch
        XCTAssertTrue(duplicate.waitForExistence(timeout: 5))
        duplicate.tap()

        // The two duplicate rows share a durable UUID, so only the live tap identity can select the
        // requested row rather than displaying the route-recovery destination.
        XCTAssertTrue(app.staticTexts["Route Duplicate Two"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Previous drink"].waitForExistence(timeout: 5))
    }

    func testStatsStatusPopoverOpensTheTappedDuplicateAndPreservesItsSelection() {
        let app = launchRouteOwnerFixture()
        app.tabBars.buttons["Stats"].tap()

        let statusCard = app.buttons["Status Breakdown"]
        scrollToElement(statusCard, in: app)
        statusCard.tap()

        let chart = app.descendants(matching: .any)["stats.status-chart"].firstMatch
        scrollToElement(chart, in: app)
        // This is an ordinary zero-duration tap inside the donut's plot area. It proves the
        // iPhone path no longer depends on XCTest's long-press-and-drag chart gesture.
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.4)).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["stats.status-drilldown-popover"]
                .firstMatch
                .waitForExistence(timeout: 5)
        )

        let duplicate = app.buttons.matching(
            NSPredicate(format: "label == %@", "Route Duplicate Two")
        ).firstMatch
        XCTAssertTrue(duplicate.waitForExistence(timeout: 5))
        duplicate.tap()

        // The popover routes through the same exact-record hint as the calendar. A bare durable
        // UUID would be ambiguous because both fixture rows intentionally share it.
        XCTAssertTrue(app.staticTexts["Route Duplicate Two"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Previous drink"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Stats"].tap()

        // The card expansion and selected Drank bucket are local Stats state, so returning from
        // detail must reveal the same popover rather than rebuilding an unselected screen.
        XCTAssertTrue(app.navigationBars["Stats"].waitForExistence(timeout: 5))
        scrollToElement(duplicate, in: app)
        XCTAssertTrue(duplicate.isHittable)
    }

    func testRandomPossiblePickOpensTheTappedDuplicateRecord() {
        let app = launchRouteOwnerFixture()
        let random = app.buttons["Choose a random drink"]
        XCTAssertTrue(random.waitForExistence(timeout: 8))
        random.tap()

        XCTAssertTrue(app.navigationBars["Random"].waitForExistence(timeout: 5))
        let duplicate = app.staticTexts["Route Duplicate Two"]
        scrollToElement(duplicate, in: app)
        duplicate.tap()

        XCTAssertTrue(app.staticTexts["Route Duplicate Two"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Previous drink"].waitForExistence(timeout: 5))
    }

    func testContextInsightsKeepsAdjacentAndSimilarNavigationInsideItsSheet() {
        let app = launchContextInsightsFixture()
        app.tabBars.buttons["Stats"].tap()
        XCTAssertTrue(app.navigationBars["Stats"].waitForExistence(timeout: 5))

        let contextCard = app.buttons["Context Insights"]
        scrollToElement(contextCard, in: app)
        contextCard.tap()

        let focusedMetric = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Focused, 3 logs")
        ).firstMatch
        scrollToElement(focusedMetric, in: app)
        focusedMetric.tap()
        XCTAssertTrue(app.navigationBars["Focused"].waitForExistence(timeout: 5))

        // The unique middle row opens by brand plus backup identity even though both neighbours
        // deliberately share the same visible name in this combined-brand Stats fixture.
        let middleRouteID = "context-insights.drink.\(fixtureBrandID).\(contextMiddleID)"
        let middleRow = app.buttons[middleRouteID]
        XCTAssertTrue(middleRow.waitForExistence(timeout: 5))
        middleRow.tap()

        let middleDetailID = "drink-detail.\(fixtureBrandID).\(contextMiddleID)"
        let middleDetail = app.descendants(matching: .any)[middleDetailID].firstMatch
        XCTAssertTrue(middleDetail.waitForExistence(timeout: 5))

        let positionPattern = "Drink [1-3] of 3"
        let initialPositionElement = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", positionPattern)
        ).firstMatch
        XCTAssertTrue(initialPositionElement.waitForExistence(timeout: 5))
        let initialPosition = initialPositionElement.label

        let previous = app.buttons["Previous drink"]
        let next = app.buttons["Next drink"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(previous.isEnabled || next.isEnabled)
        (next.isEnabled ? next : previous).tap()

        // A changed position proves the adjacent action replaced the visible detail instead of
        // writing into the old constant binding and leaving the screen unchanged.
        let changedPosition = app.staticTexts.matching(
            NSPredicate(
                format: "label MATCHES %@ AND label != %@",
                positionPattern,
                initialPosition
            )
        ).firstMatch
        XCTAssertTrue(changedPosition.waitForExistence(timeout: 5))
        XCTAssertFalse(middleDetail.exists)

        let auroraTwinID =
            "drink-detail.\(fixtureBrandID).63000000-0000-4000-8000-000000000001"
        let summitBrandID = "22222222-2222-4222-8222-222222222222"
        let summitTwinID =
            "drink-detail.\(summitBrandID).63000000-0000-4000-8000-000000000003"
        let auroraTwin = app.descendants(matching: .any)[auroraTwinID].firstMatch
        let summitTwin = app.descendants(matching: .any)[summitTwinID].firstMatch

        // The unsorted query may place either same-named twin beside Middle. Detect the exact
        // durable route reached, then ask Similar Drinks to open the opposite brand's twin.
        let adjacentTwin: XCUIElement
        let oppositeTwin: XCUIElement
        let oppositeSimilar: XCUIElement
        if auroraTwin.waitForExistence(timeout: 2) {
            adjacentTwin = auroraTwin
            oppositeTwin = summitTwin
            oppositeSimilar = app.buttons[
                "drink-detail.similar.\(summitBrandID).63000000-0000-4000-8000-000000000003"
            ]
        } else {
            XCTAssertTrue(summitTwin.waitForExistence(timeout: 5))
            adjacentTwin = summitTwin
            oppositeTwin = auroraTwin
            oppositeSimilar = app.buttons[
                "drink-detail.similar.\(fixtureBrandID).63000000-0000-4000-8000-000000000001"
            ]
        }

        scrollToElement(oppositeSimilar, in: app)
        oppositeSimilar.tap()
        XCTAssertTrue(oppositeTwin.waitForExistence(timeout: 5))
        XCTAssertFalse(adjacentTwin.exists)

        // One Back operation must reveal the exact prior twin, proving Similar appended to this
        // sheet's path instead of replacing or mutating the root Stats route.
        let detailBack = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(detailBack.waitForExistence(timeout: 5))
        detailBack.tap()
        XCTAssertTrue(adjacentTwin.waitForExistence(timeout: 5))
        XCTAssertFalse(oppositeTwin.exists)

        let listBack = app.navigationBars.buttons["Focused"]
        XCTAssertTrue(listBack.waitForExistence(timeout: 5))
        listBack.tap()
        XCTAssertTrue(app.navigationBars["Focused"].waitForExistence(timeout: 5))

        // Done retains its established list-root behaviour and dismisses to the unchanged Stats
        // route after all local detail history has been popped.
        let done = app.buttons["context-insights.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(app.navigationBars["Stats"].waitForExistence(timeout: 5))
        XCTAssertFalse(middleDetail.exists)
        XCTAssertTrue(app.buttons["Context Insights"].waitForExistence(timeout: 5))
    }

    private func launchPhotoFixture(
        headerLayout: String? = nil,
        routeCanID: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "issue-132-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "photo-navigation"
        if let routeCanID {
            app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] =
                "sipped://v1/brand/\(fixtureBrandID)/drink/\(routeCanID)"
        } else {
            app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] =
                "sipped://v1/brand/\(fixtureBrandID)/collection"
        }
        if let headerLayout {
            // NSArgumentDomain is visible to the isolated UI-test defaults suite used by AppStorage.
            app.launchArguments += ["-drinkDetailHeaderLayout", headerLayout]
        }
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        return app
    }

    private func launchRouteOwnerFixture() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "issue-186-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "route-owner-navigation"
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        return app
    }

    private func launchContextInsightsFixture() -> XCUIApplication {
        let app = XCUIApplication()
        // A unique store prevents this context-tagged fixture from reusing data from another UI
        // journey while still exercising the production Stats and sheet navigation hierarchy.
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "issue-188-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "context-insights-navigation"
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        return app
    }

    private func scrollToElement(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 where !element.exists || !element.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: 5))
    }

    private func keepScreenshot(named name: String, from app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitForValue(_ value: String, on element: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", value),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 3), .completed)
    }

    private func timingValue(from element: XCUIElement) throws -> Double {
        let value = try XCTUnwrap(element.value as? String)
        return try XCTUnwrap(Double(value))
    }

}
#endif
