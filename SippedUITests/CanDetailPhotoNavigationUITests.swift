#if os(iOS)
import XCTest
import UIKit

final class CanDetailPhotoNavigationUITests: XCTestCase {
    private let fixtureBrandID = "11111111-1111-4111-8111-111111111111"
    // Stable fixture IDs let the test select records by route identity instead of ambiguous text.
    private let contextMiddleID = "63000000-0000-4000-8000-000000000002"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private struct RealisticDetailNavigationReport: Codable {
        let schemaVersion: Int
        let fixture: String
        let seed: Int
        let canCount: Int
        let retainedTransitionCount: Int
        let initialCoreMilliseconds: Double
        let initialThumbnailMilliseconds: Double
        let initialSecondaryMilliseconds: Double
        let initialDecorationMilliseconds: Double
        let warmMemoryReadyMilliseconds: [Double]
        let warmMemoryReadyP95Milliseconds: Double
        let warmMemoryReadyMaximumMilliseconds: Double
        let automationObservationMilliseconds: [Double]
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

    func testRatingRemainsVisibleWhenOpenDetailReturnsFromStats() {
        let ratedCanID = "61000000-0000-4000-8000-000000000001"
        let app = launchPhotoFixture(routeCanID: ratedCanID)
        let detail = app.descendants(matching: .any)[
            "drink-detail.\(fixtureBrandID).\(ratedCanID)"
        ]
        let rating = app.descendants(matching: .any)["can-detail.main-rating"]
        let decoration = app.staticTexts["can-detail.decorative-complete"]

        XCTAssertTrue(detail.waitForExistence(timeout: 8))
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        XCTAssertEqual(rating.value as? String, "4.5 out of 5 stars")

        // Repeated round trips cover the same retained route instead of proving only a fresh push.
        // Each Fridge reconstruction must install a new frame probe and finish its star entrance.
        for _ in 0..<3 {
            app.tabBars.buttons["Stats"].tap()
            XCTAssertTrue(app.navigationBars["Stats"].waitForExistence(timeout: 8))

            app.tabBars.buttons["Fridge"].tap()
            XCTAssertTrue(detail.waitForExistence(timeout: 8))
            XCTAssertTrue(rating.waitForExistence(timeout: 5))
            XCTAssertEqual(rating.value as? String, "4.5 out of 5 stars")
            XCTAssertTrue(decoration.waitForExistence(timeout: 5))
        }
    }

    func testPhotoGallerySwipesInOrderAndReturnsToDetail() throws {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000001"
        )
        let photoButton = app.buttons["Photo of Alpha Portrait"]
        XCTAssertTrue(photoButton.waitForExistence(timeout: 8))
        photoButton.tap()

        let viewerImage = app.images["can-photo-viewer.image"].firstMatch
        let position = app.staticTexts["can-photo-viewer.position"]
        XCTAssertTrue(viewerImage.waitForExistence(timeout: 5))
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        XCTAssertEqual(position.label, "Photo 1 of 3")

        viewerImage.swipeLeft()
        waitForLabel("Photo 2 of 3", on: position)
        let firstVisit = app.screenshot()
        keepScreenshot(named: "Issue 315 - Photo 2 first visit", screenshot: firstVisit)
        app.images["can-photo-viewer.image"].firstMatch.swipeLeft()
        waitForLabel("Photo 3 of 3", on: position)
        app.images["can-photo-viewer.image"].firstMatch.swipeRight()
        waitForLabel("Photo 2 of 3", on: position)
        let returnVisit = app.screenshot()
        keepScreenshot(named: "Issue 315 - Photo 2 return visit", screenshot: returnVisit)

        // The position label also passed with a clipped blue photo and a visible green neighbour.
        // Inspect rendered pixels on both visits so a correct selection cannot hide misalignment.
        try assertFittedPhotoIsCentred(firstVisit, colour: .blue)
        try assertFittedPhotoIsCentred(returnVisit, colour: .blue)

        app.buttons["can-photo-viewer.close"].tap()
        XCTAssertTrue(photoButton.waitForExistence(timeout: 5))
        XCTAssertFalse(position.exists)
    }

    func testEightPhotoGalleryStaysCentredInBothDirections() throws {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000001",
            galleryVariant: "eight"
        )
        let photo = app.buttons["Photo of Alpha Portrait"]
        XCTAssertTrue(photo.waitForExistence(timeout: 8))
        photo.tap()
        let position = app.staticTexts["can-photo-viewer.position"]
        let colours: [FixturePhotoColour] = [.red, .blue, .green]

        // Visit every cold page before reversing. Pixel checks reject neighbouring photos even
        // when the selected identity and position label are correct, as they were in issue #315.
        for number in 1...8 {
            if number > 1 { app.swipeLeft(velocity: .fast) }
            waitForLabel("Photo \(number) of 8", on: position)
            try assertFittedPhotoIsCentred(app.screenshot(), colour: colours[(number - 1) % 3])
        }
        keepScreenshot(named: "Issue 315 - Eighth photo first visit", from: app)
        for number in (1...7).reversed() {
            app.swipeRight(velocity: .fast)
            waitForLabel("Photo \(number) of 8", on: position)
            try assertFittedPhotoIsCentred(app.screenshot(), colour: colours[(number - 1) % 3])
        }

        // Consecutive gestures deliberately omit per-page assertions and artificial pauses.
        app.swipeLeft(velocity: .fast)
        app.swipeLeft(velocity: .fast)
        app.swipeRight(velocity: .fast)
        waitForLabel("Photo 2 of 8", on: position)
        let finalImage = app.images["can-photo-viewer.image"].firstMatch
        waitForValue("Photo 2 of 8, zoom 100 percent", on: finalImage)
        try assertFittedPhotoIsCentred(app.screenshot(), colour: .blue)
        app.buttons["can-photo-viewer.close"].tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
    }

    func testUnavailableGalleryPageKeepsItsPositionAndCentredLayout() throws {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000001",
            galleryVariant: "unavailable"
        )
        let photo = app.buttons["Photo of Alpha Portrait"]
        XCTAssertTrue(photo.waitForExistence(timeout: 8))
        photo.tap()
        let position = app.staticTexts["can-photo-viewer.position"]
        waitForLabel("Photo 1 of 3", on: position)
        app.swipeLeft()
        waitForLabel("Photo 2 of 3", on: position)
        let unavailable = app.descendants(matching: .any)["can-photo-viewer.unavailable"].firstMatch
        XCTAssertTrue(unavailable.waitForExistence(timeout: 5))
        keepScreenshot(named: "Issue 315 - Unavailable photo first visit", from: app)
        assertUnavailablePhotoIsCentred(in: app)

        app.swipeLeft()
        waitForLabel("Photo 3 of 3", on: position)
        try assertFittedPhotoIsCentred(app.screenshot(), colour: .green)
        app.swipeRight()
        waitForLabel("Photo 2 of 3", on: position)
        XCTAssertTrue(unavailable.waitForExistence(timeout: 5))
        keepScreenshot(named: "Issue 315 - Unavailable photo return visit", from: app)
        assertUnavailablePhotoIsCentred(in: app)
        app.swipeRight()
        waitForLabel("Photo 1 of 3", on: position)
        try assertFittedPhotoIsCentred(app.screenshot(), colour: .red)
        app.buttons["can-photo-viewer.close"].tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
    }

    func testPhotoGalleryKeepsAlignmentAcrossSupportedRotations() throws {
        // iPhone is intentionally portrait-only; iPad supplies the supported rotation contract.
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launchPhotoFixture(routeCanID: "61000000-0000-4000-8000-000000000001")
        func captureViewport() -> XCUIScreenshot {
            // Application screenshots can use a stale portrait crop after rotation. Capture the
            // whole display and reject a mismatched aspect ratio before checking image alignment.
            let screenshot = XCUIScreen.main.screenshot()
            let size = uprightImage(from: screenshot).size
            XCTAssertEqual(size.width / size.height, app.frame.width / app.frame.height, accuracy: 0.01)
            return screenshot
        }
        let photo = app.buttons["Photo of Alpha Portrait"]
        XCTAssertTrue(photo.waitForExistence(timeout: 8))
        photo.tap()
        let position = app.staticTexts["can-photo-viewer.position"]
        waitForLabel("Photo 1 of 3", on: position)
        app.swipeLeft()
        waitForLabel("Photo 2 of 3", on: position)
        try assertFittedPhotoIsCentred(captureViewport(), colour: .blue)
        keepScreenshot(named: "Issue 315 - iPad portrait photo 2", screenshot: captureViewport())

        XCUIDevice.shared.orientation = .landscapeLeft
        let rotated = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
        waitForLabel("Photo 2 of 3", on: position)
        keepScreenshot(named: "Issue 315 - iPad landscape photo 2", screenshot: captureViewport())
        try assertFittedPhotoIsCentred(captureViewport(), colour: .blue)
        app.swipeLeft()
        waitForLabel("Photo 3 of 3", on: position)
        app.swipeRight()
        waitForLabel("Photo 2 of 3", on: position)
        try assertFittedPhotoIsCentred(captureViewport(), colour: .blue)

        XCUIDevice.shared.orientation = .portrait
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in app.frame.height > app.frame.width }, object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
        try assertFittedPhotoIsCentred(captureViewport(), colour: .blue)
        app.buttons["can-photo-viewer.close"].tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
    }

    func testPrivateVoiceNotePlaysPausesRestartsAndExposesScrubber() {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000001"
        )
        let detail = app.descendants(matching: .any)[
            "drink-detail.\(fixtureBrandID).61000000-0000-4000-8000-000000000001"
        ]
        XCTAssertTrue(detail.waitForExistence(timeout: 8))

        let voiceCard = app.descendants(matching: .any)["can-detail.voice-note"]
        for _ in 0..<5 where !voiceCard.exists { detail.swipeUp() }
        XCTAssertTrue(voiceCard.waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["Voice note playback position"].exists)

        let play = app.buttons["Play"]
        XCTAssertTrue(play.exists)
        play.tap()
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 2))
        pause.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 2))

        app.buttons["Restart"].tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 2))
        app.sliders["Voice note playback position"].adjust(toNormalizedSliderPosition: 0.5)
    }

    func testPrivateVoiceNoteKeepsRecordingAfterAudioSessionSetup() {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000002"
        )
        // Bravo is the consumed fixture without a pre-existing voice note, so the journey starts
        // from the same empty-state recording action a person uses for a new note.
        XCTAssertTrue(app.staticTexts["Bravo Landscape"].waitForExistence(timeout: 8))
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.navigationBars["Edit Can"].waitForExistence(timeout: 5))

        let record = app.buttons["can-form.voice-note.record"]
        scrollToElement(record, in: app)
        record.tap()

        let recordingState = app.staticTexts["can-form.voice-note.recording-state"]
        XCTAssertTrue(recordingState.waitForExistence(timeout: 5))
        // Activating play-and-record changes the audio category and posts a route notification.
        // Remaining in this state proves Sipped no longer mistakes its own setup for input loss.
        sleep(2)
        XCTAssertTrue(recordingState.exists)
        XCTAssertTrue(recordingState.label.hasPrefix("Recording ·"))
        // Save must wait for the recording and its background validation to finish.
        XCTAssertFalse(app.buttons["Save"].isEnabled)

        app.buttons["Stop Recording"].tap()
        // Simulator microphone input can be silent or unavailable, so playback is covered by the
        // deterministic AAC fixture above while this journey focuses on recording-session lifetime.
        #if targetEnvironment(simulator)
        XCTAssertFalse(app.buttons["Stop Recording"].exists)
        #else
        // A physical-device run has a real microphone and must produce a playable staged note.
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Save"].isEnabled)
        app.buttons["Play"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 3))
        app.buttons["Pause"].tap()
        // Persist and reopen the real microphone recording in the isolated UI-test collection.
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        app.buttons["Edit"].tap()
        scrollToElement(app.buttons["Replace"], in: app)
        app.buttons["Replace"].tap()
        XCTAssertTrue(recordingState.waitForExistence(timeout: 5))
        sleep(2)
        app.buttons["Stop Recording"].tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        app.buttons["Edit"].tap()
        scrollToElement(app.buttons["Play"], in: app)
        app.buttons["Play"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 3))
        #endif
        app.buttons["Cancel"].tap()
    }

    func testRealisticUpperBoundRepeatedPhotoNavigationUsesMemoryCache() throws {
        // These are the third and fourth date-sorted tried records in Aurora. Keeping them above
        // the fold lets the test exercise the real Collection push while retaining a thumbnail and
        // large-photo pair with stable generated identities.
        let firstCanID = "0000198D-1980-4000-8000-000000001344"
        let secondCanID = "0000198D-1980-4000-8000-0000000002B2"
        let firstName = "Synthetic Performance Drink 04933"
        let secondName = "Synthetic Performance Drink 00691"
        let app = launchRealisticCollectionFixture()
        let brandButton = app.descendants(matching: .any)[
            "fridge.brand.\(fixtureBrandID)"
        ]
        XCTAssertTrue(brandButton.waitForExistence(timeout: 10))
        brandButton.tap()
        XCTAssertTrue(app.staticTexts["collection.results-ready"].waitForExistence(timeout: 15))
        let firstCardTitle = app.staticTexts[firstName]
        XCTAssertTrue(firstCardTitle.waitForExistence(timeout: 10))
        firstCardTitle.tap()
        let firstDetail = app.descendants(matching: .any)[
            "drink-detail.\(fixtureBrandID).\(firstCanID)"
        ]
        XCTAssertTrue(firstDetail.waitForExistence(timeout: 10))
        XCTAssertTrue(firstDetail.staticTexts[firstName].exists)

        let core = app.staticTexts["can-detail.core-metadata-visible"]
        let thumbnail = app.staticTexts["can-detail.thumbnail-ready"]
        let secondary = app.staticTexts["can-detail.secondary-content-ready"]
        let decoration = app.staticTexts["can-detail.decorative-complete"]
        XCTAssertTrue(core.waitForExistence(timeout: 10))
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 10))
        XCTAssertTrue(secondary.waitForExistence(timeout: 10))
        XCTAssertTrue(decoration.waitForExistence(timeout: 10))
        let initialCore = try timingValue(from: core)
        let initialThumbnail = try timingValue(from: thumbnail)
        let initialSecondary = try timingValue(from: secondary)
        let initialDecoration = try timingValue(from: decoration)

        // These are the accepted #194/#197 phase ceilings. Keeping them on the 5,000-record
        // fixture makes a cache or secondary-analysis regression fail at the realistic upper bound.
        XCTAssertLessThanOrEqual(initialCore, 900)
        XCTAssertLessThanOrEqual(initialThumbnail, 2_000)
        XCTAssertLessThanOrEqual(initialSecondary, 2_000)
        XCTAssertLessThanOrEqual(initialDecoration, 1_800)

        let firstRoute = "drink-detail.\(fixtureBrandID).\(firstCanID)"
        let secondRoute = "drink-detail.\(fixtureBrandID).\(secondCanID)"
        let next = app.buttons["Next drink"]
        let previous = app.buttons["Previous drink"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        var warmMemoryReadyMilliseconds: [Double] = []
        var automationObservationMilliseconds: [Double] = []

        // Ten round trips retain 20 route transitions. Each destination must expose its exact
        // durable identity and decoded-memory photo before the next action, proving that no old
        // model or image can leak through cancellation while also exercising cache reuse.
        for _ in 0..<10 {
            let nextStartedAt = ProcessInfo.processInfo.systemUptime
            next.tap()
            let secondDetail = app.descendants(matching: .any)[secondRoute]
            XCTAssertTrue(secondDetail.waitForExistence(timeout: 5))
            XCTAssertTrue(secondDetail.staticTexts[secondName].exists)
            XCTAssertFalse(secondDetail.staticTexts[firstName].exists)
            waitForLabel("Can Detail thumbnail ready from memory", on: thumbnail)
            warmMemoryReadyMilliseconds.append(try timingValue(from: thumbnail))
            automationObservationMilliseconds.append(
                (ProcessInfo.processInfo.systemUptime - nextStartedAt) * 1_000
            )

            let previousStartedAt = ProcessInfo.processInfo.systemUptime
            XCTAssertTrue(previous.waitForExistence(timeout: 5))
            previous.tap()
            let returnedFirstDetail = app.descendants(matching: .any)[firstRoute]
            XCTAssertTrue(returnedFirstDetail.waitForExistence(timeout: 5))
            XCTAssertTrue(returnedFirstDetail.staticTexts[firstName].exists)
            XCTAssertFalse(returnedFirstDetail.staticTexts[secondName].exists)
            waitForLabel("Can Detail thumbnail ready from memory", on: thumbnail)
            warmMemoryReadyMilliseconds.append(try timingValue(from: thumbnail))
            automationObservationMilliseconds.append(
                (ProcessInfo.processInfo.systemUptime - previousStartedAt) * 1_000
            )
        }

        // Only app-clock values are gateable. XCTest's tap, hierarchy snapshot and predicate
        // polling overhead is retained separately and must never be presented as transition time.
        let sortedWarmMemoryReady = warmMemoryReadyMilliseconds.sorted()
        let p95Index = min(
            Int(ceil(Double(sortedWarmMemoryReady.count) * 0.95)) - 1,
            sortedWarmMemoryReady.count - 1
        )
        let warmP95 = sortedWarmMemoryReady[max(p95Index, 0)]
        let warmMaximum = sortedWarmMemoryReady.last ?? 0
        XCTAssertLessThanOrEqual(warmP95, 1_500)
        XCTAssertLessThanOrEqual(warmMaximum, 2_000)

        let report = RealisticDetailNavigationReport(
            schemaVersion: 2,
            fixture: "realistic-performance-5000",
            seed: 0x0198_2026,
            canCount: 5_000,
            retainedTransitionCount: warmMemoryReadyMilliseconds.count,
            initialCoreMilliseconds: initialCore,
            initialThumbnailMilliseconds: initialThumbnail,
            initialSecondaryMilliseconds: initialSecondary,
            initialDecorationMilliseconds: initialDecoration,
            warmMemoryReadyMilliseconds: warmMemoryReadyMilliseconds,
            warmMemoryReadyP95Milliseconds: warmP95,
            warmMemoryReadyMaximumMilliseconds: warmMaximum,
            automationObservationMilliseconds: automationObservationMilliseconds
        )
        let attachment = XCTAttachment(
            data: try JSONEncoder().encode(report),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "issue-198-realistic-5000-detail-navigation.json"
        attachment.lifetime = .keepAlways
        add(attachment)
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

    func testStoryConflictPreservesDraftOnBackAndRequiresExplicitKeepMine() {
        let app = openStoryConflict()
        keepScreenshot(named: "can-story-conflict-review", from: app)
        app.buttons["Back"].tap()
        let editor = app.textViews["Can story"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, "My unsaved story.")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Review Story Changes"].waitForExistence(timeout: 5))
        app.buttons["Keep Mine"].tap()
        XCTAssertTrue(app.navigationBars["Review Story Changes"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["My unsaved story."].waitForExistence(timeout: 5))
        XCTAssertFalse(editor.exists)
        XCTAssertTrue(app.staticTexts["can-detail.secondary-content-ready"].exists)
    }

    func testStoryConflictUseLatestPreservesTheNewerSavedVersion() {
        let app = openStoryConflict()
        app.buttons["Use Latest"].tap()
        XCTAssertTrue(app.navigationBars["Review Story Changes"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["A newer saved story."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textViews["Can story"].exists)
        XCTAssertFalse(app.staticTexts["My unsaved story."].exists)
        XCTAssertTrue(app.staticTexts["can-detail.secondary-content-ready"].exists)
    }

    private func openStoryConflict() -> XCUIApplication {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000001",
            remoteStoryChange: "overlap"
        )
        XCTAssertTrue(app.staticTexts["Alpha Portrait"].waitForExistence(timeout: 8))
        let emptyStory = app.staticTexts["Add the story printed on the back of this can"]
        scrollToElement(emptyStory, in: app)
        emptyStory.tap()
        let editor = app.textViews["Can story"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        // The fixture commits a newer story immediately before Save evaluates this older draft.
        editor.tap()
        editor.typeText("My unsaved story.")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Review Story Changes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["My unsaved story."].exists)
        XCTAssertTrue(app.staticTexts["A newer saved story."].exists)
        XCTAssertTrue(app.buttons["Keep Mine"].isHittable)
        XCTAssertTrue(app.buttons["Use Latest"].isHittable)
        return app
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

    func testFailedDeletionKeepsPhotoAcrossRelaunchAndAllowsRetry() {
        let app = launchPhotoFixture(
            routeCanID: "61000000-0000-4000-8000-000000000001",
            deleteFailureOnce: true
        )
        func confirmDeletion() {
            let edit = app.buttons["Edit"]
            XCTAssertTrue(edit.waitForExistence(timeout: 8))
            edit.tap()
            let delete = app.buttons["Delete Can"]
            scrollToElement(delete, in: app)
            delete.tap()
            let confirmation = app.alerts["Delete this can?"]
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            confirmation.buttons["Delete Can"].tap()
        }

        // The injected error occurs after the actual transaction has staged attachment and can
        // deletion. The real parent/detail error handoff must restore a usable surviving screen.
        confirmDeletion()
        let failure = app.alerts["Could not save changes"]
        XCTAssertTrue(failure.waitForExistence(timeout: 8))
        XCTAssertTrue(failure.staticTexts[
            "The deletion could not finish. No drinks were deleted. Please try again."
        ].exists)
        keepScreenshot(named: "Issue 322 - Deletion failed safely", from: app)
        failure.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["Photo of Alpha Portrait"].waitForExistence(timeout: 8))

        // Relaunch the same isolated store so a surviving in-memory model cannot hide a partial
        // persisted deletion. Opening the gallery also proves the original image bytes survived.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        let photo = app.buttons["Photo of Alpha Portrait"]
        XCTAssertTrue(photo.waitForExistence(timeout: 8))
        photo.tap()
        XCTAssertTrue(app.images["can-photo-viewer.image"].firstMatch.waitForExistence(timeout: 8))
        keepScreenshot(named: "Issue 322 - Preserved photo after relaunch", from: app)
        app.buttons["can-photo-viewer.close"].tap()

        confirmDeletion()
        XCTAssertTrue(app.staticTexts["Bravo Landscape"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Alpha Portrait"].exists)
        XCTAssertEqual(app.state, .runningForeground)
        keepScreenshot(named: "Issue 322 - Successful deletion retry", from: app)
    }

    func testBulkDeletionFailureKeepsSelectionAndAllowsRetry() {
        let app = launchPhotoFixture(deleteFailureOnce: true)
        // Selection actions appear only after the collection's derived records have loaded.
        XCTAssertTrue(app.staticTexts["Alpha Portrait"].waitForExistence(timeout: 8))
        let overflow = app.buttons["collection-toolbar.overflow"]
        XCTAssertTrue(overflow.waitForExistence(timeout: 8))
        overflow.tap()
        let selectDrinks = app.buttons["Select Drinks"]
        XCTAssertTrue(selectDrinks.waitForExistence(timeout: 5))
        selectDrinks.tap()
        for (suffix, name) in [("001", "Alpha Portrait"), ("002", "Bravo Landscape")] {
            let card = app.buttons["brand-collection.record.61000000-0000-4000-8000-000000000\(suffix)"]
            scrollToElement(card, in: app)
            card.staticTexts[name].tap()
        }
        app.buttons["Mass Edit"].tap()
        let delete = app.buttons["Delete Selected Cans"]
        scrollToElement(delete, in: app)
        delete.tap()
        app.buttons["Delete Permanently"].tap()

        // A failure must keep the batch editor and its selection available for the same retry.
        let failure = app.alerts["Could not save changes"]
        XCTAssertTrue(failure.waitForExistence(timeout: 8))
        keepScreenshot(named: "Issue 322 - Bulk deletion failed safely", from: app)
        failure.buttons["OK"].tap()
        XCTAssertTrue(app.navigationBars["Mass Edit"].exists)
        delete.tap()
        app.buttons["Delete Permanently"].tap()

        // The collection observes the private context's commit and drops both selected records.
        XCTAssertTrue(app.staticTexts["Charlie Portrait"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Alpha Portrait"].exists)
        XCTAssertFalse(app.staticTexts["Bravo Landscape"].exists)
        keepScreenshot(named: "Issue 322 - Bulk deletion retry refreshed collection", from: app)
    }

    func testEntireCollectionDeletionFailureKeepsRecordsAndAllowsRetry() {
        let app = launchPhotoFixture(deleteFailureOnce: true)
        app.buttons["Settings"].firstMatch.tap()
        let dataManagement = app.buttons["settings.data-management.open"]
        scrollToElement(dataManagement, in: app)
        dataManagement.tap()
        let dangerZone = app.buttons["Danger Zone"]
        scrollToElement(dangerZone, in: app)
        dangerZone.tap()
        // Settings combines the action title and live collection count into its accessible label.
        let delete = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Delete Entire Collection,")
        ).firstMatch

        func confirmDeletion() {
            scrollToElement(delete, in: app)
            delete.tap()
            let firstConfirmation = app.sheets["Delete your whole collection?"]
            XCTAssertTrue(firstConfirmation.waitForExistence(timeout: 5))
            firstConfirmation.buttons["Continue to Delete"].tap()
            // The confirmation dialog and underlying Settings button share a title.
            let finalConfirmation = app.sheets["Final warning"]
            XCTAssertTrue(finalConfirmation.waitForExistence(timeout: 5))
            finalConfirmation.buttons["Delete Entire Collection"].tap()
            XCTAssertTrue(finalConfirmation.waitForNonExistence(timeout: 5))
        }
        confirmDeletion()
        let failure = app.staticTexts[
            "The deletion could not finish. No drinks were deleted. Please try again."
        ]
        XCTAssertTrue(failure.waitForExistence(timeout: 8))
        XCTAssertTrue(delete.isEnabled)
        XCTAssertTrue(app.staticTexts["4 drinks and 0 tags"].exists)
        keepScreenshot(named: "Issue 322 - Collection deletion failed safely", from: app)

        confirmDeletion()
        // A live disabled action and zero count prove Settings refreshed after the private save.
        XCTAssertTrue(app.staticTexts["0 drinks and 0 tags"].waitForExistence(timeout: 8))
        XCTAssertFalse(delete.isEnabled)
        XCTAssertFalse(failure.exists)
        keepScreenshot(named: "Issue 322 - Collection deletion retry refreshed Settings", from: app)
    }

    func testCollectionDeletionBackupFirstCanBeCancelledWithoutDeleting() {
        let app = launchPhotoFixture()
        app.buttons["Settings"].firstMatch.tap()
        let dataManagement = app.buttons["settings.data-management.open"]
        scrollToElement(dataManagement, in: app)
        dataManagement.tap()
        let dangerZone = app.buttons["Danger Zone"]
        scrollToElement(dangerZone, in: app)
        dangerZone.tap()
        let delete = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Delete Entire Collection,")
        ).firstMatch
        scrollToElement(delete, in: app)
        delete.tap()
        let confirmation = app.sheets["Delete your whole collection?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Export ZIP Backup First"].tap()

        // The relocated warning must still offer a usable system save panel. Cancelling that
        // panel must return to the unchanged collection instead of advancing to deletion.
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        XCTAssertFalse(app.sheets["Final warning"].exists)
        keepScreenshot(named: "Issue 322 - Backup first save panel", from: app)
        // The iOS 26 Files exporter uses interactive dismissal instead of a Cancel button.
        app.navigationBars.containing(.button, identifier: "Save").firstMatch.swipeDown()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["4 drinks and 0 tags"].waitForExistence(timeout: 8))
        XCTAssertTrue(delete.isEnabled)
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

    func testCompactHeaderOpensLandscapeViewer() throws {
        let app = launchPhotoFixture(
            headerLayout: "compact",
            routeCanID: "61000000-0000-4000-8000-000000000002"
        )

        XCTAssertTrue(app.staticTexts["Bravo Landscape"].waitForExistence(timeout: 8))
        let bravoPhoto = app.buttons["Photo of Bravo Landscape"]
        XCTAssertTrue(bravoPhoto.waitForExistence(timeout: 5))
        bravoPhoto.tap()
        XCTAssertTrue(app.images["can-photo-viewer.image"].waitForExistence(timeout: 5))
        // Bravo is the legacy single-photo path: it must fit identically without a gallery counter.
        XCTAssertFalse(app.staticTexts["can-photo-viewer.position"].exists)
        try assertFittedPhotoIsCentred(app.screenshot(), colour: .blue)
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
        // The image value now includes its visible gallery position and uses a lowercase zoom
        // phrase, so normalize it while keeping the meaningful fitted-scale contract intact.
        let fittedZoomValue = (viewerImage.value as? String)?.lowercased() ?? ""
        XCTAssertTrue(fittedZoomValue.contains("zoom 100 percent"))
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

    func testOrdinaryRandomRerollsAndOpensDistinctLegacyDuplicateRecords() {
        assertRandomDuplicateRerolls(occasion: nil)
    }

    func testContextualRandomRerollsAndOpensDistinctLegacyDuplicateRecords() {
        assertRandomDuplicateRerolls(occasion: "Gaming")
    }

    func testRandomOffersCurrentAndCustomOccasionsWithEvidenceFallbackAndClear() {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "random-occasions-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "random-string-occasions"
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        app.buttons["Choose a random drink"].tap()
        XCTAssertTrue(app.navigationBars["Random"].waitForExistence(timeout: 5))

        for occasion in ["Gaming", "Late shift", "First time"] {
            let picker = app.buttons["Occasion preference"]
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            picker.tap()
            XCTAssertEqual(app.buttons.matching(identifier: "Gaming").count, 1)
            XCTAssertTrue(app.buttons["Late shift"].exists)
            XCTAssertFalse(app.buttons["Workout"].exists, "Unused presets are not logged occasions.")
            app.buttons[occasion].tap()
            XCTAssertEqual(picker.value as? String, occasion)
            app.buttons["Pick a Drink"].tap()
            XCTAssertTrue(app.buttons["Reroll"].waitForExistence(timeout: 8))

            // Current/custom names receive the same two-log evidence; a single-log occasion
            // stays selected but must explain its ordinary-random fallback instead.
            let explanation = occasion == "First time"
                ? "Not enough First time history yet, so this pick uses your normal random settings."
                : "Recommended for \(occasion)"
            let reason = app.staticTexts[explanation]
            scrollToElement(reason, in: app)
            XCTAssertTrue(reason.exists)
            if occasion == "Late shift" {
                keepScreenshot(named: "Random custom occasion recommendation", from: app)
            }
            app.buttons["Clear Occasion"].tap()
            let resetPicker = app.buttons["Occasion preference"]
            scrollToElement(resetPicker, in: app)
            XCTAssertEqual(resetPicker.value as? String, "Any occasion")
            XCTAssertTrue(app.buttons["Pick a Drink"].exists)
        }
    }

    private func assertRandomDuplicateRerolls(occasion: String?) {
        let app = XCUIApplication()
        // Every run has an isolated fixture store; no real collection or previously tested row
        // can widen the two-record pool and hide the original empty-pool crash.
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "random-duplicates-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "random-duplicate-identities"
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
        let random = app.buttons["Choose a random drink"]
        XCTAssertTrue(random.waitForExistence(timeout: 8))
        random.tap()
        XCTAssertTrue(app.navigationBars["Random"].waitForExistence(timeout: 5))

        if let occasion {
            app.buttons["Occasion preference"].tap()
            app.buttons[occasion].tap()
        }
        app.buttons["Pick a Drink"].tap()
        XCTAssertTrue(app.buttons["Reroll"].waitForExistence(timeout: 8))
        let name = app.staticTexts["random.result.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue(["Random Twin", "RANDOM TWIN"].contains(name.label))

        for _ in 0..<3 {
            let expectedName = name.label == "Random Twin" ? "RANDOM TWIN" : "Random Twin"
            app.buttons["Reroll"].tap()
            // The animation may briefly display either twin. Wait for both the final name and
            // final actions so a transient roulette frame cannot satisfy the regression check.
            let finished = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                app.buttons["Reroll"].exists && name.exists && name.label == expectedName
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 8), .completed)
            if let occasion {
                XCTAssertTrue(app.staticTexts["Recommended for \(occasion)"].exists)
            }
        }

        let selectedName = name.label
        app.buttons["Open"].tap()
        XCTAssertTrue(app.buttons["Previous drink"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[selectedName].exists)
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
        routeCanID: String? = nil,
        galleryVariant: String? = nil,
        remoteStoryChange: String? = nil,
        deleteFailureOnce: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "issue-132-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "photo-navigation"
        app.launchEnvironment["SIPPED_TEST_PHOTO_GALLERY"] = galleryVariant
        app.launchEnvironment["SIPPED_TEST_STORY_REMOTE_CHANGE"] = remoteStoryChange
        if deleteFailureOnce {
            app.launchEnvironment["SIPPED_TEST_CAN_DELETE_FAILURE"] = "once"
        }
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

    private func launchRealisticCollectionFixture() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] =
            "issue-198-detail-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "realistic-performance-5000"
        app.launchEnvironment["SIPPED_TEST_REDUCE_BACKGROUND_MOTION"] = "1"
        app.launch()
        // The initial launch intentionally includes fixture generation. Entering the Collection
        // afterwards lets its one cold derived-record pass settle before the detail push is timed.
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 180))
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
        keepScreenshot(named: name, screenshot: app.screenshot())
    }

    private func keepScreenshot(named name: String, screenshot: XCUIScreenshot) {
        // Export the same upright pixels used by the assertions so rotated evidence also displays
        // correctly outside XCTest, including the complete landscape viewport and Close button.
        let attachment = XCTAttachment(image: uprightImage(from: screenshot))
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private enum FixturePhotoColour: Int {
        case red = 0, green = 1, blue = 2
    }

    private func assertUnavailablePhotoIsCentred(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // SwiftUI exposes this Label's icon and text as separate accessibility elements with the
        // same identifier. Measure their union; the icon alone is correctly left of the centre.
        let bounds = app.descendants(matching: .any)
            .matching(identifier: "can-photo-viewer.unavailable")
            .allElementsBoundByIndex
            .reduce(CGRect.null) { $0.union($1.frame) }
        XCTAssertFalse(bounds.isNull, file: file, line: line)
        // Symbol optical bounds and pixel rounding can shift the measured union by one point.
        XCTAssertEqual(bounds.midX, app.frame.midX, accuracy: 2, file: file, line: line)
    }

    private func assertFittedPhotoIsCentred(
        _ screenshot: XCUIScreenshot,
        colour: FixturePhotoColour,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let image = try XCTUnwrap(uprightImage(from: screenshot).cgImage, file: file, line: line)
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            // A fixed RGBA colour space avoids depending on the screenshot's native byte order.
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    | CGBitmapInfo.byteOrder32Big.rawValue
            ), file: file, line: line)
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        // Portrait fixtures may have intentional side letterboxing on iPad. Check symmetric
        // coloured bounds there as well as on iPhone, ignoring each image's pale vertical stripe.
        let row = height / 2
        var selectedColumns: [Int] = []
        var neighbourColumns = 0
        for x in 0..<width {
            let offset = (row * width + x) * 4
            let red = Int(pixels[offset])
            let green = Int(pixels[offset + 1])
            let blue = Int(pixels[offset + 2])
            let channels = [red, green, blue]
            // Broad dominance thresholds tolerate JPEG and colour-management differences while
            // excluding the subdued theme backdrop and the fixture's white vertical stripe.
            if let dominant = channels.indices.first(where: { channel in
                channels[channel] > 150
                    && channels.indices.filter { $0 != channel }.allSatisfy {
                        channels[channel] > channels[$0] + 60
                    }
            }) {
                if dominant == colour.rawValue { selectedColumns.append(x) }
                else { neighbourColumns += 1 }
            }
        }
        let first = try XCTUnwrap(selectedColumns.first, file: file, line: line)
        let last = try XCTUnwrap(selectedColumns.last, file: file, line: line)
        XCTAssertEqual(Double(first + last) / 2, Double(width - 1) / 2,
                       accuracy: 3, "The selected photo is off-centre", file: file, line: line)
        if colour == .blue {
            // The landscape fixture fits the full width in both supported iPad orientations and
            // on portrait iPhone, so its outer pixels also prove neither edge has been clipped.
            XCTAssertLessThanOrEqual(first, 3, file: file, line: line)
            XCTAssertGreaterThanOrEqual(last, width - 4, file: file, line: line)
        }
        XCTAssertEqual(neighbourColumns, 0, "A neighbouring photo is visible", file: file, line: line)
    }

    private func uprightImage(from screenshot: XCUIScreenshot) -> UIImage {
        // Landscape screenshots can carry UIImage orientation metadata. Drawing with UIKit bakes
        // that orientation into the pixels before the horizontal scan, unlike reading CGImage raw.
        let source = screenshot.image
        let size = CGSize(width: source.size.width * source.scale, height: source.size.height * source.scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            source.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func waitForValue(_ value: String, on element: XCUIElement) {
        // Photo images prefix the zoom state with their gallery position, so a case-insensitive
        // containment check keeps this helper aligned with the richer VoiceOver value.
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS[c] %@", value),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 3), .completed)
    }

    private func waitForLabel(_ label: String, on element: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", label),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    private func timingValue(from element: XCUIElement) throws -> Double {
        let value = try XCTUnwrap(element.value as? String)
        return try XCTUnwrap(Double(value))
    }

}
#endif
