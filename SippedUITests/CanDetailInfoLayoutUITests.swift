#if os(iOS)
import XCTest

final class CanDetailInfoLayoutUITests: XCTestCase {
    private let fixtureBrandID = "22222222-2222-4222-8222-222222222222"
    private let fixtureCanID = "0000198D-1980-4000-8000-000000000019"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testInfoPillsUseOneResponsiveFlow() {
        let app = launchFixture()
        let chips = visibleInfoChips(in: app)

        scrollToElement(chips.canTexture, in: app)

        // On the wider Pro Max lane, these pills can share space only after the former two-flow
        // boundary is removed. A narrower lane should instead wrap them naturally without overlap.
        if app.frame.width > 400 {
            XCTAssertEqual(chips.canTexture.frame.midY, chips.caffeine.frame.midY, accuracy: 1)
            XCTAssertLessThan(chips.canTexture.frame.maxX, chips.caffeine.frame.minX)
        } else {
            XCTAssertGreaterThan(chips.caffeine.frame.minY, chips.canTexture.frame.maxY)
            XCTAssertLessThanOrEqual(chips.canTexture.frame.width, app.frame.width - 32)
            XCTAssertLessThanOrEqual(chips.caffeine.frame.width, app.frame.width - 32)
        }
        keepScreenshot(named: "Issue 224 - Responsive Info pills", from: app)
    }

    func testInfoPillsWrapCleanlyAtAccessibilityTextSize() {
        let app = launchFixture(
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL"
        )
        let chips = visibleInfoChips(in: app)

        // Every complete pill remains within the screen at the largest accessibility category.
        // Scrolling each pill into view also proves the taller responsive flow remains navigable.
        for chip in chips.all {
            scrollToElement(chip, in: app)
            XCTAssertGreaterThan(chip.frame.width, 0)
            XCTAssertLessThanOrEqual(chip.frame.width, app.frame.width - 32)
            XCTAssertGreaterThan(chip.frame.height, 0)
        }
        keepScreenshot(named: "Issue 224 - Responsive Info pills - Large Type", from: app)
    }

    func testSimilarDrinkTagRowsUseWholePillSummariesInsideViewport() {
        let app = launchFixture()
        let heading = app.staticTexts["Similar Drinks"]

        scrollToElement(heading, in: app)

        let scroll = app.scrollViews["drink-detail.similar-scroll"]
        let flavourRows = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier ENDSWITH %@", ".tag-row.flavour")
        )
        let firstFlavourRow = flavourRows.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 15))
        XCTAssertTrue(firstFlavourRow.waitForExistence(timeout: 15))

        // The fixture gives every similar drink long edition, special and flavour names. The
        // selected whole-pill summary must remain inside the ScrollView without a clipped row.
        XCTAssertGreaterThanOrEqual(firstFlavourRow.frame.minY, scroll.frame.minY - 1)
        XCTAssertLessThanOrEqual(firstFlavourRow.frame.maxY, scroll.frame.maxY + 1)

        let cards = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "drink-detail.similar.")
        )
        XCTAssertGreaterThanOrEqual(cards.count, 2)
        XCTAssertEqual(cards.element(boundBy: 0).frame.minY, cards.element(boundBy: 1).frame.minY, accuracy: 1)
        keepScreenshot(named: "Issue 256 - Similar Drinks whole-pill summaries", from: app)
    }

    private func launchFixture(
        preferredContentSizeCategory: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
        // The isolated performance fixture supplies every Info label, texture visibility and
        // deterministic identities without reading or modifying a person's simulator store.
        app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "issue-224-\(UUID().uuidString)"
        app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "realistic-performance-100"
        app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] =
            "sipped://v1/brand/\(fixtureBrandID)/drink/\(fixtureCanID)"
        if let preferredContentSizeCategory {
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName",
                preferredContentSizeCategory,
            ]
        }
        app.launch()
        XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 60))
        XCTAssertTrue(
            app.descendants(matching: .any)[
                "drink-detail.\(fixtureBrandID).\(fixtureCanID)"
            ].waitForExistence(timeout: 15)
        )
        return app
    }

    private func visibleInfoChips(in app: XCUIApplication) -> InfoChips {
        let labels = ["Size", "Price", "Temp", "Can texture", "Caffeine", "Taurine", "Sugar"]
        let elements = labels.map { label in
            // Info chips expose their semantic label as one accessibility element, so this lookup
            // checks the unchanged accessibility contract as well as the complete visual set.
            let element = app.descendants(matching: .any).matching(
                NSPredicate(format: "label == %@", label)
            ).firstMatch
            XCTAssertTrue(element.waitForExistence(timeout: 15), "Missing \(label) Info pill")
            return element
        }
        return InfoChips(
            all: elements,
            canTexture: elements[3],
            caffeine: elements[4]
        )
    }

    private func scrollToElement(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 where !element.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(element.exists)
        XCTAssertTrue(element.isHittable)
    }

    private func keepScreenshot(named name: String, from app: XCUIApplication) {
        // Kept xcresult attachments provide device-width evidence without adding generated image
        // files to the repository or leaving temporary screenshots in the working tree.
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private struct InfoChips {
    let all: [XCUIElement]
    let canTexture: XCUIElement
    let caffeine: XCUIElement
}
#endif
