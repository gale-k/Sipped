#if os(iOS)
import XCTest

// Native camera frames cannot be reproduced in Simulator. These injected callbacks use the same
// session and capture gate as VisionKit, inside the existing isolated durable barcode fixture.
final class BarcodeScannerUITests: XCTestCase {
  override func setUpWithError() throws { continueAfterFailure = false }

  func testRepeatedDetectionReviewRestartAndReadOnlyLookup() {
    let app = launch()
    openScanner(app)
    app.buttons["Inject repeated code"].tap()
    XCTAssertTrue(app.staticTexts["barcode-scanner.captured"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Inject repeated code"].exists)
    XCTAssertFalse(app.buttons["barcode-lookup.open"].exists)
    app.buttons["Scan again"].tap()
    XCTAssertTrue(app.buttons["Inject repeated code"].waitForExistence(timeout: 5))
    app.buttons["Inject repeated code"].tap()
    screenshot("Captured barcode review", app)
    app.buttons["barcode-scanner.use"].tap()
    XCTAssertTrue(app.staticTexts["3 saved matches — choose a can"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.navigationBars["New Can"].exists)
    app.buttons["Cancel"].tap()
    openScanner(app)
    app.buttons["Inject repeated code"].tap()
    app.buttons["barcode-scanner.use"].tap()
    XCTAssertTrue(app.staticTexts["3 saved matches — choose a can"].waitForExistence(timeout: 8))
  }

  func testInvalidRecognitionAndUPCEPreserveFormat() {
    let app = launch()
    openScanner(app)
    app.buttons["Inject invalid code"].tap()
    XCTAssertTrue(app.staticTexts["barcode-scanner.validation"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["barcode-scanner.use"].exists)
    app.buttons["Inject UPC-E"].tap()
    XCTAssertTrue(app.staticTexts["UPC-E"].exists)
    app.buttons["barcode-scanner.use"].tap()
    XCTAssertTrue(app.buttons["barcode-lookup.associate"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["01234565"].exists)
    XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'UPC-E ·'")).firstMatch.exists)
  }

  func testCapturedCancellationKeepsTypedDraftWithoutStartingLookup() {
    let app = launch()
    let lookup = app.buttons["Find a saved drink by barcode"]
    scrollTo(lookup, app); lookup.tap()
    let input = app.textFields["barcode-lookup.input"]
    XCTAssertTrue(input.waitForExistence(timeout: 8))
    input.tap(); input.typeText("5901234123457")
    openCamera(app)
    app.buttons["Inject repeated code"].tap()
    XCTAssertTrue(app.buttons["barcode-scanner.use"].waitForExistence(timeout: 5))
    app.buttons["barcode-scanner.manual"].tap()
    XCTAssertTrue(input.waitForExistence(timeout: 5))
    XCTAssertEqual(input.value as? String, "5901234123457")
    XCTAssertFalse(app.staticTexts["3 saved matches — choose a can"].exists)
    // The ordinary typed submission still uses the retained draft, rather than the cancelled code.
    app.buttons["barcode-lookup.submit"].tap()
    XCTAssertTrue(app.buttons["barcode-lookup.associate"].waitForExistence(timeout: 8))
  }

  func testDeniedRestrictedAndUnsupportedManualFallback() {
    for fixture in ["denied", "restricted", "unsupported", "startup-failure"] {
      let app = launch(fixture: fixture, largeText: true)
      openScanner(app)
      XCTAssertTrue(app.staticTexts["barcode-scanner.unavailable"].waitForExistence(timeout: 5))
      XCTAssertEqual(app.buttons["Open Settings"].exists, fixture == "denied")
      let manual = app.buttons["barcode-scanner.manual"]
      scrollTo(manual, app)
      screenshot("Scanner \(fixture) fallback at large text", app)
      manual.tap()
      XCTAssertTrue(app.textFields["barcode-lookup.input"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["barcode-lookup.associate"].exists)
      app.terminate()
    }
  }

  func testCancellationRejectsDelayedCallbackAndBackgroundNeedsExplicitResume() {
    let app = launch()
    openScanner(app)
    app.buttons["Cancel with delayed code"].tap()
    XCTAssertTrue(app.navigationBars["Find by barcode"].waitForExistence(timeout: 5))
    // Wait for the deliberately queued callback through a stable negative expectation.
    let absent = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"),
      object: app.staticTexts["3 saved matches — choose a can"])
    absent.isInverted = true
    XCTAssertEqual(XCTWaiter.wait(for: [absent], timeout: 1), .completed)
    openCamera(app)
    XCUIDevice.shared.press(.home)
    app.activate()
    XCTAssertTrue(app.buttons["barcode-scanner.resume"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["Inject repeated code"].exists)
    app.buttons["barcode-scanner.resume"].tap()
    XCTAssertTrue(app.buttons["Inject repeated code"].waitForExistence(timeout: 5))
    app.buttons["Inject unavailable"].tap()
    XCTAssertTrue(app.staticTexts["barcode-scanner.unavailable"].waitForExistence(timeout: 5))
    app.buttons["Retry scanning"].tap()
    XCTAssertTrue(app.buttons["Inject repeated code"].waitForExistence(timeout: 5))
    app.navigationBars["Scan barcode"].buttons["Cancel"].tap()
    XCTAssertFalse(app.staticTexts["3 saved matches — choose a can"].exists)
  }

  private func launch(fixture: String = "events", largeText: Bool = false) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = UUID().uuidString
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "barcode-lookup"
    app.launchEnvironment["SIPPED_TEST_SCANNER"] = fixture
    if largeText { app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
    app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 25))
    return app
  }

  private func openScanner(_ app: XCUIApplication) {
    let lookup = app.buttons["Find a saved drink by barcode"]
    scrollTo(lookup, app); lookup.tap()
    XCTAssertTrue(app.navigationBars["Find by barcode"].waitForExistence(timeout: 8))
    openCamera(app)
  }
  private func openCamera(_ app: XCUIApplication) {
    app.buttons["barcode-lookup.scan"].tap()
    XCTAssertTrue(app.navigationBars["Scan barcode"].waitForExistence(timeout: 8))
  }
  private func scrollTo(_ element: XCUIElement, _ app: XCUIApplication) {
    for _ in 0..<12 {
      if element.exists && element.isHittable { return }
      app.swipeUp()
    }
    XCTAssertTrue(element.exists && element.isHittable, app.debugDescription)
  }
  private func screenshot(_ name: String, _ app: XCUIApplication) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name; attachment.lifetime = .keepAlways
    add(attachment)
  }
}
#endif
