#if os(iOS)
import XCTest

// These journeys use the ordinary editor and durable isolated fixture store. Provider/camera
// work is deterministic; assertions cover cancellation, failed Save and actual saved ownership.
final class BarcodeDrinkDraftUITests: XCTestCase {
  override func setUpWithError() throws { continueAfterFailure = false }

  func testReviewedMultipackCancelFailedSaveRetryAndRepeatedSave() {
    let app = launch(saveFailure: true)
    reviewOnline(in: app)
    chooseBrand(in: app)
    confirmSize("250", in: app)
    app.buttons["barcode-draft.accept"].tap()
    waitForForm(in: app)
    XCTAssertEqual(app.textFields["can-form.name"].value as? String, "Provider suggestion")
    XCTAssertTrue(app.staticTexts["can-form.barcode-source"].exists)
    XCTAssertTrue(app.staticTexts["Current can size: 250 ml"].exists, app.debugDescription)
    app.buttons["Cancel"].tap()
    lookup(in: app)
    XCTAssertTrue(app.buttons["barcode-online.lookup"].waitForExistence(timeout: 8)) // Cancel inserted no owner.
    online(in: app)
    chooseBrand(in: app)
    confirmSize("250", in: app)
    app.buttons["barcode-draft.accept"].tap()
    waitForForm(in: app)
    app.buttons["Save"].tap()
    XCTAssertTrue(app.alerts["Could not save can"].waitForExistence(timeout: 8))
    app.alerts.buttons["OK"].tap()
    XCTAssertEqual(app.textFields["can-form.name"].value as? String, "Provider suggestion")
    screenshot("Failed Save keeps reviewed draft", app)
    app.buttons["Save"].doubleTap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    lookup(in: app)
    XCTAssertTrue(app.staticTexts["Saved match"].waitForExistence(timeout: 8)) // Exactly one, not two/three.
    scrollTo(app.staticTexts["Provider suggestion"], in: app)
    screenshot("One physical can after failed Save and retry", app)
  }

  func testPartialSuggestionBrandCreationPreservesReviewAtLargeText() {
    let app = launch(provider: "partial", fixture: "barcode-lookup-empty", largeText: true)
    reviewOnline(in: app)
    XCTAssertFalse(app.buttons["barcode-draft.accept"].isEnabled)
    let name = app.textFields["barcode-draft.name"]
    scrollTo(name, in: app)
    name.tap(); name.typeText("My labelled drink\n")
    let useName = app.switches["barcode-draft.use-name"]
    scrollTo(useName, in: app); enable(useName)
    confirmSize("330", in: app)
    let add = app.buttons["barcode-draft.add-brand"]
    scrollTo(add, in: app, upwards: false)
    XCTAssertTrue(add.isEnabled, app.debugDescription)
    screenshot("Review before adding a brand", app)
    add.tap()
    XCTAssertTrue(app.navigationBars["Add Brand"].waitForExistence(timeout: 8), app.debugDescription)
    let brandName = app.textFields["Brand name"]
    brandName.tap(); brandName.typeText("My new brand\n")
    app.navigationBars["Add Brand"].buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Review drink draft"].waitForExistence(timeout: 8))
    // Anchor the review after the nested presentation; UIKit may restore a different scroll
    // offset after dismissing the keyboard. The same source still owns the preserved values.
    scrollTo(app.staticTexts["can-form.barcode-source"], in: app, upwards: false)
    scrollTo(app.textFields["barcode-draft.name"], in: app)
    XCTAssertEqual(app.textFields["barcode-draft.name"].value as? String, "My labelled drink")
    screenshot("Partial suggestion and created brand at large text", app)
    app.buttons["barcode-draft.accept"].tap()
    waitForForm(in: app)
    scrollTo(app.textFields["can-form.name"], in: app)
    XCTAssertEqual(app.textFields["can-form.name"].value as? String, "My labelled drink")
    app.buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    lookup(in: app)
    scrollTo(app.staticTexts["Saved match"], in: app)
    XCTAssertTrue(app.staticTexts["Saved match"].waitForExistence(timeout: 8))
  }

  func testContextualScanCancelAndConflictChoicesPreserveExistingEdits() {
    let app = launch()
    lookup(code: "5901234123457", in: app)
    let associate = app.buttons["barcode-lookup.associate"]
    scrollTo(associate, in: app); associate.tap()
    let row = app.buttons["barcode-lookup.record.88888888-8888-4888-8888-888888888888"]
    scrollTo(row, in: app); row.tap()
    let review = app.buttons["barcode-lookup.review-association"]
    scrollTo(review, in: app); review.tap()
    XCTAssertTrue(app.navigationBars["Edit Can"].waitForExistence(timeout: 8))
    let name = app.textFields["can-form.name"]
    scrollTo(name, in: app); replace(name, with: "My edited name\n")
    let notes = app.descendants(matching: .any).matching(identifier: "can-form.notes").firstMatch
    scrollTo(notes, in: app); notes.tap(); notes.typeText(" and unsaved note")
    let scan = app.buttons["can-form.scan-barcode"]
    // The scanner is after Advanced Metadata; return upward to fields after child dismissal.
    scrollTo(scan, in: app)
    screenshot("Barcode action at bottom of existing can editor", app)
    scan.tap()
    XCTAssertTrue(app.navigationBars["Find by barcode"].waitForExistence(timeout: 8))
    app.navigationBars["Find by barcode"].buttons["Cancel"].tap()
    scrollTo(name, in: app, upwards: false)
    XCTAssertEqual(name.value as? String, "My edited name")
    scrollTo(scan, in: app); scan.tap()
    enterCode("5060166690007", in: app)
    online(in: app)
    // Existing nonempty facts default to Keep; applying the barcode must not overwrite them.
    scrollTo(app.switches["barcode-draft.use-name"], in: app)
    XCTAssertEqual(app.switches["barcode-draft.use-name"].value as? String, "0")
    XCTAssertFalse(app.buttons["barcode-draft.brand"].exists)
    app.buttons["barcode-draft.accept"].tap()
    XCTAssertTrue(app.navigationBars["Edit Can"].waitForExistence(timeout: 8))
    scrollTo(name, in: app, upwards: false)
    XCTAssertEqual(name.value as? String, "My edited name")
    scrollTo(notes, in: app)
    XCTAssertTrue((notes.value as? String ?? "").contains("unsaved note"))
    let metadata = app.buttons["can-form.advanced-metadata"]
    scrollTo(metadata, in: app); metadata.tap()
    let codes = app.descendants(matching: .any).matching(identifier: "can-form.manual-barcodes").firstMatch
    scrollTo(codes, in: app)
    let text = codes.value as? String ?? ""
    XCTAssertTrue(text.contains("old-code")); XCTAssertTrue(text.contains("0012345678904"))
    XCTAssertTrue(text.contains("5901234123457")); XCTAssertTrue(text.contains("5060166690007"))
    screenshot("Contextual suggestions preserve typed facts and old codes", app)
    app.buttons["Cancel"].tap()
    lookup(code: "5060166690007", in: app)
    XCTAssertTrue(app.buttons["barcode-online.lookup"].waitForExistence(timeout: 8))
  }

  func testAddAnotherStartsWithFactsAndFreshPersonalFields() {
    let app = launch()
    lookup(code: "012345678905", in: app)
    let row = app.buttons["barcode-lookup.record.33333333-3333-4333-8333-333333333333"]
    scrollTo(row, in: app); row.tap()
    let another = app.buttons["barcode-lookup.add-another"]
    scrollTo(another, in: app); another.tap()
    waitForForm(in: app)
    scrollTo(app.textFields["can-form.name"], in: app)
    XCTAssertEqual(app.textFields["can-form.name"].value as? String, "Aurora Citrus")
    let notes = app.descendants(matching: .any).matching(identifier: "can-form.notes").firstMatch
    scrollTo(notes, in: app)
    XCTAssertFalse((notes.value as? String ?? "").contains("Personal fixture note"))
    app.buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    lookup(code: "012345678905", in: app)
    XCTAssertTrue(app.staticTexts["4 saved matches — choose a can"].waitForExistence(timeout: 8))
  }

  func testSingleCanSuggestionAndExplicitReplacementInNewEditor() {
    let app = launch(provider: "single")
    reviewOnline(in: app)
    chooseBrand(in: app)
    // Even a plausible single-can product quantity is not used without the person's review.
    scrollTo(app.switches["barcode-draft.use-size"], in: app)
    XCTAssertEqual(app.switches["barcode-draft.use-size"].value as? String, "0")
    confirmSize("250", in: app)
    app.buttons["barcode-draft.accept"].tap()
    waitForForm(in: app)
    let name = app.textFields["can-form.name"]
    scrollTo(name, in: app); replace(name, with: "My typed name\n")
    let add = app.buttons["can-form.add-brand"]
    scrollTo(add, in: app, upwards: false); add.tap()
    XCTAssertTrue(app.navigationBars["Add Brand"].waitForExistence(timeout: 8))
    app.textFields["Brand name"].tap()
    app.textFields["Brand name"].typeText("New draft brand\n")
    app.navigationBars["Add Brand"].buttons["Save"].tap()
    scrollTo(name, in: app)
    XCTAssertEqual(name.value as? String, "My typed name")
    // A confirmed preset remains an explicit override after selecting the new brand. It must
    // not be mistaken for the untouched default which normally follows a brand change.
    let metadata = app.buttons["can-form.advanced-metadata"]
    scrollTo(metadata, in: app); metadata.tap()
    let confirmedSize = app.textFields["can-form.size"]
    scrollTo(confirmedSize, in: app)
    XCTAssertEqual(confirmedSize.value as? String, "250")
    let scan = app.buttons["can-form.scan-barcode"]
    scrollTo(scan, in: app)
    screenshot("Barcode action below Advanced Metadata in new editor", app)
    scan.tap()
    enterCode("5060166690007", in: app)
    online(in: app)
    let useName = app.switches["barcode-draft.use-name"]
    scrollTo(useName, in: app)
    XCTAssertEqual(useName.value as? String, "0")
    replace(app.textFields["barcode-draft.name"], with: "Approved replacement\n")
    enable(useName)
    confirmSize("330", in: app)
    app.buttons["barcode-draft.accept"].tap()
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 8))
    scrollTo(name, in: app, upwards: false)
    XCTAssertEqual(name.value as? String, "Approved replacement")
    scrollTo(app.staticTexts["Current can size: 330 ml"], in: app, upwards: false)
    screenshot("Explicit field replacement returns to the same new editor", app)
    app.navigationBars["New Can"].buttons["Cancel"].tap()
    lookup(in: app)
    XCTAssertTrue(app.buttons["barcode-online.lookup"].waitForExistence(timeout: 8))
  }

  private func launch(provider: String = "found", fixture: String = "barcode-lookup",
    largeText: Bool = false, saveFailure: Bool = false) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "issue-300-" + UUID().uuidString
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
