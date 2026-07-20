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
