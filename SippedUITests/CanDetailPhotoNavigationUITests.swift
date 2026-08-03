#if os(iOS)
import XCTest

final class CanDetailPhotoNavigationUITests: XCTestCase {
    private let fixtureBrandID = "11111111-1111-4111-8111-111111111111"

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

        // Once the title changes, the old photo identity must already be absent; the new decode is
        // allowed to still be pending, but stale artwork is never an acceptable placeholder.
        XCTAssertTrue(app.staticTexts["Bravo Landscape"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Photo of Alpha Portrait"].exists)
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

}
#endif
