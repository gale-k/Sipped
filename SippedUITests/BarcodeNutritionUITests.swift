#if os(iOS)
import XCTest

// Real sheet/editor journeys use synthetic competing provider sources and isolated stores.
// Tests prove fresh approval, default transparency and per-can size review before ordinary Save.
final class BarcodeNutritionUITests: XCTestCase {
  override func setUpWithError() throws { continueAfterFailure = false }

  func testAcceptedProviderValuesSurviveSaveProcessRelaunchAndExactLookup() {
    let app = launch()
    reviewOnline(in: app); chooseBrand(in: app); confirmSize("250", in: app)
    selectSource(2, in: app)
    let caffeine = app.switches["barcode-nutrition.caffeine.use"]
    scrollTo(caffeine, in: app); enable(caffeine)
    let sugar = app.switches["barcode-nutrition.sugars.use"]
    scrollTo(sugar, in: app); enable(sugar)
    app.buttons["barcode-draft.accept"].tap(); waitForForm(in: app)
    app.navigationBars["New Can"].buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    // Launch with the same isolated session after terminating the process; no in-memory draft,
    // provider source or search index can supply the accepted totals on the reopened editor.
    app.terminate(); app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 25))
    lookup(in: app)
    XCTAssertTrue(app.staticTexts["Saved match"].waitForExistence(timeout: 8))
    let row = app.buttons.matching(NSPredicate(format:
      "identifier BEGINSWITH %@", "barcode-lookup.record.")).firstMatch
    scrollTo(row, in: app); row.tap()
    let open = app.buttons["barcode-lookup.open"]
    scrollTo(open, in: app); open.tap()
    XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 8))
    app.buttons["Edit"].tap()
    XCTAssertTrue(app.navigationBars["Edit Can"].waitForExistence(timeout: 8))
    expandMetadata(in: app)
    assertValue("0", field: "can.form.caffeine", in: app)
    assertValue("0", field: "can.form.sugar", in: app)
    assertValue("250", field: "can-form.size", in: app)
    // The source review was transient. The reopened editor presents ordinary saved overrides.
    XCTAssertFalse(app.staticTexts["can-form.barcode-source"].exists)
    screenshot("Accepted provider values persisted after process relaunch", app)
    app.navigationBars["Edit Can"].buttons["Cancel"].tap()
  }

  func testFractionalReviewSizeRecalculationEditorConfirmationAndSave() {
    let app = launch()
    reviewOnline(in: app)
    chooseBrand(in: app)
    confirmSize("250", in: app)
    selectSource(1, in: app)
    let caffeine = app.staticTexts["barcode-nutrition.caffeine.preview"]
    scrollTo(caffeine, in: app)
    XCTAssertTrue(caffeine.label.contains("80 mg"))
    enable(app.switches["barcode-nutrition.caffeine.use"])
    let rounding = app.staticTexts["barcode-nutrition.sugars.rounding"]
    scrollTo(rounding, in: app)
    XCTAssertTrue(rounding.label.contains("26.25 → 26 g"))
    let sugar = app.switches["barcode-nutrition.sugars.use"]
    scrollTo(sugar, in: app); enable(sugar)
    screenshot("Fractional provider sugar needs explicit approval", app)
    // Editing size clears the old approvals even when the person later restores that size.
    let size = app.textFields["barcode-draft.size"]
    scrollTo(size, in: app, upwards: false); replace(size, with: "500")
    scrollTo(caffeine, in: app)
    XCTAssertTrue(caffeine.label.contains("160 mg"))
    XCTAssertEqual(app.switches["barcode-nutrition.caffeine.use"].value as? String, "0")
    scrollTo(size, in: app, upwards: false); replace(size, with: "250")
    let useCaffeine = app.switches["barcode-nutrition.caffeine.use"]
    scrollTo(useCaffeine, in: app); enable(useCaffeine)
    scrollTo(sugar, in: app); enable(sugar)
    app.buttons["barcode-draft.accept"].tap(); waitForForm(in: app)
    screenshot("Accepted totals and labelled Edition defaults", app)
    expandMetadata(in: app)
    assertValue("80", field: "can.form.caffeine", in: app)
    let taurine = app.staticTexts["can-form.nutrition.taurine.source"]
    scrollTo(taurine, in: app)
    XCTAssertTrue(taurine.label.contains("Your Edition default: 2000 mg"))
    assertValue("26", field: "can.form.sugar", in: app)
    let customSize = app.textFields["can-form.size"]
    scrollTo(customSize, in: app, upwards: false); replace(customSize, with: "500")
    XCTAssertFalse(app.navigationBars["New Can"].buttons["Save"].isEnabled)
    let review = app.staticTexts["can-form.nutrition-size-review"]
    scrollTo(review, in: app, upwards: false)
    XCTAssertTrue(review.label.contains("for 250 ml"))
    screenshot("Changed size blocks stale provider totals", app)
    let keep = app.buttons["can-form.confirm-nutrition-size"]
    scrollTo(keep, in: app); keep.tap()
    XCTAssertTrue(app.navigationBars["New Can"].buttons["Save"].isEnabled)
    app.navigationBars["New Can"].buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    lookup(in: app)
    XCTAssertTrue(app.staticTexts["Saved match"].waitForExistence(timeout: 8))
  }

  func testCompetingSourceClearsApprovalAndExplicitZeroIsSeparateFromMissingAtLargeText() {
    let app = launch(largeText: true)
    reviewOnline(in: app); chooseBrand(in: app); confirmSize("250", in: app)
    selectSource(1, in: app)
    let use = app.switches["barcode-nutrition.caffeine.use"]
    scrollTo(use, in: app); enable(use)
    selectSource(2, in: app, upwards: false)
    let preview = app.staticTexts["barcode-nutrition.caffeine.preview"]
    scrollTo(preview, in: app)
    XCTAssertTrue(preview.label.contains("0 mg"))
    XCTAssertEqual(use.value as? String, "0")
    enable(use)
    let missing = app.staticTexts["barcode-nutrition.taurine.unavailable"]
    scrollTo(missing, in: app)
    XCTAssertTrue(missing.label.contains("Missing is not zero"))
    XCTAssertFalse(app.switches["barcode-nutrition.taurine.use"].exists)
    let sugar = app.switches["barcode-nutrition.sugars.use"]
    scrollTo(sugar, in: app); enable(sugar)
    screenshot("Explicit zero and unavailable taurine at large text", app)
    app.buttons["barcode-draft.accept"].tap(); waitForForm(in: app)
    expandMetadata(in: app)
    assertValue("0", field: "can.form.caffeine", in: app)
    let source = app.staticTexts["can-form.nutrition.caffeine.source"]
    scrollTo(source, in: app)
    XCTAssertTrue(source.label.contains("Provider information accepted: 0 mg"))
    assertValue("0", field: "can.form.sugar", in: app)
    app.navigationBars["New Can"].buttons["Cancel"].tap()
  }

  func testContextualProviderChoicesKeepManualOverridesUnlessExplicitlyReplaced() {
    let app = launch()
    lookup(code: "5901234123457", in: app)
    let associate = app.buttons["barcode-lookup.associate"]
    scrollTo(associate, in: app); associate.tap()
    let row = app.buttons["barcode-lookup.record.88888888-8888-4888-8888-888888888888"]
    scrollTo(row, in: app); row.tap()
    let edit = app.buttons["barcode-lookup.review-association"]
    scrollTo(edit, in: app); edit.tap()
    XCTAssertTrue(app.navigationBars["Edit Can"].waitForExistence(timeout: 8))
    expandMetadata(in: app)
    let caffeine = app.textFields["can.form.caffeine"]
    scrollTo(caffeine, in: app); replace(caffeine, with: "123")
    let sugar = app.textFields["can.form.sugar"]
    scrollTo(sugar, in: app); replace(sugar, with: "41")
    let scan = app.buttons["can-form.scan-barcode"]
    scrollTo(scan, in: app)
    // Scanning follows the metadata; a short button can be partly behind the editor toolbar.
    // A hittable query alone is insufficient: move its actual tap point below that bar.
    let top = app.navigationBars["Edit Can"].frame.maxY + 12
    for _ in 0..<10 {
      if scan.frame.minY >= top { break }
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        .press(forDuration: 0.01, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)))
    }
    XCTAssertGreaterThanOrEqual(scan.frame.minY, top)
    scan.tap()
    XCTAssertTrue(app.navigationBars["Find by barcode"].waitForExistence(timeout: 8))
    enterCode("5060166690007", in: app); online(in: app)
    confirmSize("250", in: app); selectSource(1, in: app)
    let use = app.switches["barcode-nutrition.caffeine.use"]
    scrollTo(use, in: app)
    XCTAssertEqual(use.value as? String, "0")
    let current = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Your current entry: 123")).firstMatch
    scrollTo(current, in: app); XCTAssertTrue(current.exists)
    let replaceSugar = app.switches["barcode-nutrition.sugars.use"]
    scrollTo(replaceSugar, in: app); enable(replaceSugar)
    app.buttons["barcode-draft.accept"].tap()
    XCTAssertTrue(app.navigationBars["Edit Can"].waitForExistence(timeout: 8))
    assertValue("123", field: "can.form.caffeine", in: app, upwards: false)
    assertValue("26", field: "can.form.sugar", in: app)
    screenshot("Only explicitly accepted nutrient replaces the manual draft", app)
    app.navigationBars["Edit Can"].buttons["Cancel"].tap()
  }

  private func selectSource(_ number: Int, in app: XCUIApplication, upwards: Bool = true) {
    let picker = app.buttons["barcode-nutrition.source"]
    // The initial picker is below size confirmation; subsequent source changes return upward.
    scrollTo(picker, in: app, upwards: upwards)
    // At accessibility XXXL, XCTest calls a partially exposed row hittable even when its centre
    // is behind the navigation bar. Bring the whole picker into view before its normal tap.
    let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
    let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
    let top = app.navigationBars["Review drink draft"].frame.maxY + 12
    let bottom = app.frame.maxY * 0.85
    for _ in 0..<10 {
      if picker.frame.minY < top { upper.press(forDuration: 0.01, thenDragTo: lower) }
      else if picker.frame.maxY > bottom { lower.press(forDuration: 0.01, thenDragTo: upper) }
      else { break }
    }
    XCTAssertGreaterThanOrEqual(picker.frame.minY, top)
    XCTAssertLessThanOrEqual(picker.frame.maxY, bottom)
    picker.tap()
    let title = number == 1 ? "1 · Packaging · As sold · per 100 ml" : "2 · Manufacturer · As sold · per serving"
    let option = app.buttons[title]
    XCTAssertTrue(option.waitForExistence(timeout: 5), app.debugDescription)
    option.tap()
  }
  private func expandMetadata(in app: XCUIApplication) {
    let metadata = app.buttons["can-form.advanced-metadata"]
    scrollTo(metadata, in: app); metadata.tap()
  }
  private func assertValue(_ value: String, field: String, in app: XCUIApplication, upwards: Bool = true) {
    let input = app.textFields[field]
    scrollTo(input, in: app, upwards: upwards)
    XCTAssertEqual(input.value as? String, value)
  }
  private func launch(provider: String = "nutrition", fixture: String = "barcode-lookup",
    largeText: Bool = false, saveFailure: Bool = false) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "issue-301-" + UUID().uuidString
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = fixture
    app.launchEnvironment["SIPPED_TEST_OPEN_FOOD_FACTS"] = provider
    if saveFailure { app.launchEnvironment["SIPPED_TEST_CAN_SAVE_FAILURE"] = "once" }
    if largeText { app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
    app.launch(); XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 25))
    return app
  }
  private func lookup(code: String = "5060166690007", in app: XCUIApplication) {
    let open = app.buttons["Find a saved drink by barcode"]
    scrollTo(open, in: app); open.tap()
    XCTAssertTrue(app.navigationBars["Find by barcode"].waitForExistence(timeout: 8))
    enterCode(code, in: app)
  }
  private func enterCode(_ code: String, in app: XCUIApplication) {
    let input = app.textFields["barcode-lookup.input"]
    input.tap(); input.typeText(code + "\n")
    // Accessibility sizes can put the scope row below the keyboard/viewport. Scroll before
    // asserting the real row instead of assuming Form has eagerly exposed it.
    scrollTo(app.staticTexts["barcode-lookup.scope"], in: app)
    XCTAssertTrue(app.staticTexts["barcode-lookup.scope"].waitForExistence(timeout: 8))
  }
  private func reviewOnline(in app: XCUIApplication) { lookup(in: app); online(in: app) }
  private func online(in app: XCUIApplication) {
    let online = app.buttons["barcode-online.lookup"]
    scrollTo(online, in: app); online.tap()
    let review = app.buttons["barcode-online.review"]
    scrollTo(review, in: app); review.tap()
    XCTAssertTrue(app.navigationBars["Review drink draft"].waitForExistence(timeout: 8))
  }
  private func chooseBrand(in app: XCUIApplication) {
    let picker = app.buttons["barcode-draft.brand"]
    scrollTo(picker, in: app); picker.tap(); app.buttons["Aurora Energy"].tap()
  }
  private func confirmSize(_ size: String, in app: XCUIApplication) {
    let field = app.textFields["barcode-draft.size"]
    scrollTo(field, in: app); field.tap(); field.typeText(size)
    let use = app.switches["barcode-draft.use-size"]
    scrollTo(use, in: app); enable(use)
    XCTAssertEqual(use.value as? String, "1", app.debugDescription)
  }
  private func waitForForm(in app: XCUIApplication) {
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 8))
    let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"),
      object: app.navigationBars["New Can"].buttons["Save"])
    XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
  }
  private func replace(_ field: XCUIElement, with text: String) {
    field.tap()
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (field.value as? String ?? "").count) + text)
  }
  private func enable(_ toggle: XCUIElement) {
    // SwiftUI exposes the labelled Form row and its UISwitch as separate accessibility nodes.
    // Tap the actual switch when present, instead of the row's label/keyboard-dismissal area.
    if toggle.value as? String != "1" {
      let control = toggle.switches.firstMatch
      if control.exists { control.tap() } else { toggle.tap() }
    }
    XCTAssertEqual(toggle.value as? String, "1")
  }
  private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, upwards: Bool = true) {
    // Small overlapping drags stay above the keyboard and cannot skip a lazily created Form row
    // at accessibility XXXL. Full-screen swipes can jump past Add Brand and leave the query empty.
    let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
    let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
    for _ in 0..<45 {
      if element.exists && element.isHittable { return }
      if upwards { lower.press(forDuration: 0.01, thenDragTo: upper) }
      else { upper.press(forDuration: 0.01, thenDragTo: lower) }
    }
    XCTAssertTrue(element.exists && element.isHittable, app.debugDescription)
  }
  private func screenshot(_ name: String, _ app: XCUIApplication) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
  }
}
#endif
