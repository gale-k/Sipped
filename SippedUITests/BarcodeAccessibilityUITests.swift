#if os(iOS)
import XCTest

// Audit rendered controls after injected recognition, rather than auditing the fixture buttons.
// All journeys use disposable stores; no screenshot or audit is evidence of optical accuracy.
final class BarcodeAccessibilityUITests: XCTestCase {
  override func setUpWithError() throws { continueAfterFailure = false }

  func testCapturedReviewAndExplicitSavedSelectionInLightTheme() throws {
    try capturedReview(largeText: false, theme: "berry", appearance: "light")
  }

  func testCapturedReviewAndExplicitSavedSelectionAtLargestTextInDarkTheme() throws {
    try capturedReview(largeText: true, theme: "clean-glass", appearance: "dark")
  }

  func testTypedBarcodeHasStableLabelAndCompleteValueAtNormalText() throws {
    let app = launch(largeText: false, theme: "berry", appearance: "light")
    openLookup(app)
    let input = app.textFields["barcode-lookup.input"]
    input.tap(); input.typeText("012345678905\n")
    let matches = app.staticTexts["3 saved matches — choose a can"]
    scrollTo(matches, in: app)
    XCTAssertTrue(matches.waitForExistence(timeout: 8))
    scrollTo(input, in: app)
    XCTAssertEqual(input.label, "Printed barcode")
    XCTAssertEqual(input.value as? String, "012345678905")
    screenshot("Light normal text — labelled typed barcode", app)
    try audit(app)
  }

  func testSavedBarcodeSummaryScalesAndRetainsDigitsAtLargestText() {
    let normal = launch(largeText: false, theme: "berry", appearance: "light")
    captureAndUse(normal)
    let normalCode = normal.staticTexts["0012345678905"]
    scrollTo(normalCode, in: normal)
    let normalCodeHeight = normalCode.frame.height
    let normalFormatHeight = normal.staticTexts["EAN-13 · All enabled brands"].frame.height
    XCTAssertGreaterThan(normalCodeHeight, 0)
    XCTAssertGreaterThan(normalFormatHeight, 0)
    normal.terminate()

    // Measure the same production rows in a fresh, largest-category launch. XCTest's dynamicType
    // heuristic reported partial support for these Form rows despite their actual font growth.
    let large = launch(largeText: true, theme: "berry", appearance: "light")
    captureAndUse(large)
    let code = large.staticTexts["0012345678905"]
    let format = large.staticTexts["EAN-13 · All enabled brands"]
    scrollTo(code, in: large); scrollTo(format, in: large)
    XCTAssertGreaterThan(code.frame.height, normalCodeHeight * 1.5)
    XCTAssertGreaterThan(format.frame.height, normalFormatHeight * 1.5)
    XCTAssertGreaterThanOrEqual(code.frame.minX, large.frame.minX)
    XCTAssertLessThanOrEqual(code.frame.maxX, large.frame.maxX)
    let metrics = XCTAttachment(string: "Normal / XXXL row heights: digits \(normalCodeHeight) / \(code.frame.height); format \(normalFormatHeight) / \(format.frame.height)")
    metrics.name = "Measured barcode Dynamic Type growth"; metrics.lifetime = .keepAlways
    add(metrics)
    screenshot("Light largest text — complete barcode and format", large)
  }

  func testDeniedCameraAndOfflineManualRecoveryAtLargestText() throws {
    let app = launch(scanner: "denied", provider: "offline", largeText: true,
      theme: "clean-glass", appearance: "dark")
    openLookup(app)
    app.buttons["barcode-lookup.scan"].tap()
    XCTAssertTrue(app.staticTexts["barcode-scanner.unavailable"].waitForExistence(timeout: 8))
    screenshot("Dark largest text — denied camera", app)
    try audit(app)
    let manual = app.buttons["barcode-scanner.manual"]
    scrollTo(manual, in: app); manual.tap()
    enter("5060166690007", in: app)
    let online = app.buttons["barcode-online.lookup"]
    scrollTo(online, in: app); online.tap()
    let status = app.staticTexts["barcode-online.status"]
    scrollTo(status, in: app)
    XCTAssertTrue(status.label.localizedCaseInsensitiveContains("offline"), app.debugDescription)
    screenshot("Dark largest text — offline local recovery", app)
    try audit(app)
    let fallback = app.buttons["barcode-lookup.manual"]
    scrollTo(fallback, in: app); fallback.tap()
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 8))
    app.navigationBars["New Can"].buttons["Cancel"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
  }

  func testProviderDraftSourceAndNutritionReviewAtLargestTextInLightTheme() throws {
    let app = launch(provider: "nutrition", largeText: true, theme: "berry", appearance: "light")
    openLookup(app)
    enter("5060166690007", in: app)
    let online = app.buttons["barcode-online.lookup"]
    scrollTo(online, in: app); online.tap()
    let review = app.buttons["barcode-online.review"]
    scrollTo(review, in: app); review.tap()
    XCTAssertTrue(app.navigationBars["Review drink"].waitForExistence(timeout: 8))
    screenshot("Light largest text — provider source review", app)
    try audit(app)

    let size = app.textFields["barcode-draft.size"]
    scrollTo(size, in: app); size.tap(); size.typeText("250")
    XCTAssertEqual(size.value as? String, "250")
    let useSize = app.switches["barcode-draft.use-size"]
    scrollTo(useSize, in: app)
    // Form exposes a labelled row and a nested UISwitch. Tapping the row can merely dismiss the
    // keyboard, so use the actual switch and verify approval before expecting a calculated total.
    if useSize.value as? String != "1" {
      let control = useSize.switches.firstMatch
      if control.exists { control.tap() } else { useSize.tap() }
    }
    XCTAssertEqual(useSize.value as? String, "1")
    // Competing provider sets never select themselves; choose the packaging basis deliberately
    // before checking the conversion and the actual nutrition controls at accessibility sizes.
    let source = app.buttons["barcode-nutrition.source"]
    scrollTo(source, in: app); source.tap()
    let packaging = app.buttons["1 · Packaging · As sold · per 100 ml"]
    XCTAssertTrue(packaging.waitForExistence(timeout: 5))
    packaging.tap()
    let caffeine = app.staticTexts["barcode-nutrition.caffeine.preview"]
    scrollTo(caffeine, in: app)
    XCTAssertTrue(caffeine.label.contains("80 mg"), app.debugDescription)
    screenshot("Light largest text — nutrition review", app)
    try audit(app)
    app.navigationBars["Review drink"].buttons["Cancel"].tap()
    // Cancelling the review leaves this code unmatched: no owner was created by provider display,
    // keyboard entry, toggles, screenshots, or the accessibility audit itself.
    let association = app.buttons["barcode-lookup.associate"]
    // The lookup retains its scroll position. Its earlier lazy rows are absent from the current
    // accessibility tree, so search towards the top instead of assuming an absent row lies below.
    scrollTo(association, in: app, towardsTop: true)
    XCTAssertTrue(association.exists)
    XCTAssertFalse(app.staticTexts["Saved match"].exists)
  }

  private func capturedReview(largeText: Bool, theme: String, appearance: String) throws {
    let app = launch(largeText: largeText, theme: theme, appearance: appearance)
    openLookup(app)
    XCTAssertEqual(app.textFields["barcode-lookup.input"].label, "Printed barcode")
    app.buttons["barcode-lookup.scan"].tap()
    XCTAssertTrue(app.buttons["Inject repeated code"].waitForExistence(timeout: 8))
    app.buttons["Inject repeated code"].tap()
    XCTAssertTrue(app.staticTexts["barcode-scanner.captured"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["Inject repeated code"].exists)
    screenshot("\(appearance) \(largeText ? "largest" : "normal") text — captured review", app)
    try audit(app)
    let use = app.buttons["barcode-scanner.use"]
    scrollTo(use, in: app)
    if largeText { screenshot("Dark largest text — captured actions after scrolling", app) }
    use.tap()
    let matches = app.staticTexts["3 saved matches — choose a can"]
    scrollTo(matches, in: app)
    XCTAssertTrue(matches.waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["barcode-lookup.open"].exists)
    screenshot("\(appearance) \(largeText ? "largest" : "normal") text — explicit saved matches", app)
    try audit(app)
  }

  private func captureAndUse(_ app: XCUIApplication) {
    openLookup(app)
    app.buttons["barcode-lookup.scan"].tap()
    XCTAssertTrue(app.buttons["Inject repeated code"].waitForExistence(timeout: 8))
    app.buttons["Inject repeated code"].tap()
    let use = app.buttons["barcode-scanner.use"]
    scrollTo(use, in: app); use.tap()
    let matches = app.staticTexts["3 saved matches — choose a can"]
    scrollTo(matches, in: app)
    XCTAssertTrue(matches.waitForExistence(timeout: 8))
  }

  private func launch(scanner: String = "events", provider: String = "found",
    largeText: Bool, theme: String, appearance: String) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "issue-303-" + UUID().uuidString
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "barcode-lookup"
    app.launchEnvironment["SIPPED_TEST_SCANNER"] = scanner
    app.launchEnvironment["SIPPED_TEST_OPEN_FOOD_FACTS"] = provider
    // These are the production AppStorage keys, read from the isolated test defaults suite.
    app.launchArguments = ["-sippedAppTheme", theme, "-sippedAppearanceMode", appearance]
    if largeText {
      app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    }
    app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 25))
    return app
  }

  private func openLookup(_ app: XCUIApplication) {
    let lookup = app.buttons["Find a saved drink by barcode"]
    scrollTo(lookup, in: app); lookup.tap()
    XCTAssertTrue(app.navigationBars["Find by barcode"].waitForExistence(timeout: 8))
  }

  private func enter(_ code: String, in app: XCUIApplication) {
    let input = app.textFields["barcode-lookup.input"]
    scrollTo(input, in: app); input.tap(); input.typeText(code + "\n")
    let association = app.buttons["barcode-lookup.associate"]
    scrollTo(association, in: app)
    XCTAssertTrue(association.waitForExistence(timeout: 8))
  }

  private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, towardsTop: Bool = false) {
    // At accessibility sizes UIKit can call an element hittable while its tap point is beneath
    // the navigation bar. Require the whole control to occupy the usable viewport before tapping.
    for _ in 0..<24 {
      let top = (app.navigationBars.allElementsBoundByIndex.last?.frame.maxY ?? 0) + 8
      let bottom = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY - 8 : app.frame.maxY - 34
      if element.exists && element.isHittable && element.frame.minY >= top && element.frame.maxY <= bottom { return }
      let backwards = element.exists ? element.frame.minY < top : towardsTop
      // Keep the gesture itself inside the scrollable viewport. A screen-relative start at 72%
      // falls on the numeric keyboard, so it cannot scroll to the size approval beneath it.
      let usableHeight = max(bottom - top, 1)
      let startY = top + usableHeight * (backwards ? 0.25 : 0.75)
      let endY = top + usableHeight * (backwards ? 0.60 : 0.35)
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (startY - app.frame.minY) / app.frame.height))
        .press(forDuration: 0.01, thenDragTo: app.coordinate(withNormalizedOffset:
          CGVector(dx: 0.5, dy: (endY - app.frame.minY) / app.frame.height)))
    }
    // Reading identifier on an absent element throws before XCTest can include the useful tree.
    XCTFail("Could not reveal the requested control: \(app.debugDescription)")
  }

  private func audit(_ app: XCUIApplication) throws {
    var findings: [String] = []
    // Font scaling is measured between explicit category launches above, including full digits.
    // UIKit caps native toolbar text; every control still participates in clipping/hit audits.
    try app.performAccessibilityAudit(for: [.textClipped, .hitRegion]) { issue in
      // The audit flags the native single-line field in both empty and populated states. Verify
      // its rendered prompt/value in screenshots and its full label/value in the typed journey;
      // larger input scrolls horizontally by design. Only this text report is exempted, never
      // the field's hit region or the static captured/result digits that must wrap completely.
      if issue.auditType == .textClipped, let element = issue.element,
        element.identifier == "barcode-lookup.input" {
        return true
      }
      findings.append("\(issue.compactDescription): \(issue.element?.label ?? "") [\(issue.element?.identifier ?? "")]")
      return true
    }
    XCTAssertTrue(findings.isEmpty, findings.joined(separator: "\n"))
  }

  private func screenshot(_ name: String, _ app: XCUIApplication) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name; attachment.lifetime = .keepAlways
    add(attachment)
  }
}
#endif
