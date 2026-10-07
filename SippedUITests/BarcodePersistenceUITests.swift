#if os(iOS)
import XCTest

// Exercise actual editor Save/review/rollback and process relaunch using an isolated durable
// fixture. Synthetic imported edits are deterministic and do not claim live iCloud convergence.
final class BarcodePersistenceUITests: XCTestCase {
  private let target = "88888888-8888-4888-8888-888888888888"
  private let code = "5901234123457"
  override func setUpWithError() throws { continueAfterFailure = false }

  func testFailedExistingSaveThenCancelAndRelaunchDoesNotAttachCode() {
    let app = launch(saveFailure: true)
    associate(in: app)
    app.navigationBars["Edit Can"].buttons["Save"].tap()
    XCTAssertTrue(app.alerts["Could not save can"].waitForExistence(timeout: 8))
    app.alerts.buttons["OK"].tap()
    screenshot("Existing barcode Save failure keeps detached draft", app)
    app.navigationBars["Edit Can"].buttons["Cancel"].tap()
    relaunch(app)
    lookup(in: app)
    XCTAssertTrue(app.buttons["barcode-lookup.associate"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.staticTexts["Saved match"].exists)
    // The original owner still exists; failed Save/cancel did not delete it or create a row.
    selectAssociationTarget(in: app)
    let metadata = app.buttons["can-form.advanced-metadata"]
    scrollTo(metadata, in: app); metadata.tap()
    let codes = app.descendants(matching: .any).matching(identifier: "can-form.manual-barcodes").firstMatch
    scrollTo(codes, in: app)
    XCTAssertTrue((codes.value as? String ?? "").contains("old-code"))
    app.navigationBars["Edit Can"].buttons["Cancel"].tap()
  }

  func testDeletedAssociationRequiresExplicitRecreateWithNewIdentity() {
    let app = launch(remoteChange: "deleted")
    associate(in: app)
    app.navigationBars["Edit Can"].buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Review Changes"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.alerts["Could not save can"].exists)
    screenshot("Deleted barcode target uses existing review", app)
    app.buttons["Recreate as New Can"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    relaunch(app); lookup(in: app)
    XCTAssertTrue(app.staticTexts["Saved match"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["barcode-lookup.record.\(target)"].exists)
    let newOwner = app.buttons.matching(NSPredicate(format:
      "identifier BEGINSWITH %@", "barcode-lookup.record.")).firstMatch
    scrollTo(newOwner, in: app); newOwner.tap()
    let open = app.buttons["barcode-lookup.open"]; scrollTo(open, in: app); open.tap()
    XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 8))
    screenshot("Explicit recreation survives relaunch as new physical owner", app)
  }

  func testDeletedAssociationDiscardDoesNotResurrectOwner() {
    let app = launch(remoteChange: "deleted")
    associate(in: app)
    app.navigationBars["Edit Can"].buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Review Changes"].waitForExistence(timeout: 8))
    app.buttons["Discard Draft"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    relaunch(app); lookup(in: app)
    XCTAssertTrue(app.buttons["barcode-lookup.associate"].waitForExistence(timeout: 8))
    app.buttons["barcode-lookup.associate"].tap()
    XCTAssertTrue(app.buttons["barcode-lookup.record.33333333-3333-4333-8333-333333333333"]
      .waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["barcode-lookup.record.\(target)"].exists)
    screenshot("Discard keeps imported deletion after relaunch", app)
  }

  func testOverlappingImportedBarcodeUsesReviewAndPreservesRemoteNotes() {
    let app = launch(remoteChange: "overlap")
    associate(in: app)
    app.navigationBars["Edit Can"].buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Review Changes"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["Barcodes"].exists)
    screenshot("Overlapping imported barcode edit requires review", app)
    app.buttons["Keep Mine"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    relaunch(app); lookup(in: app)
    let row = app.buttons["barcode-lookup.record.\(target)"]
    scrollTo(row, in: app); row.tap()
    let open = app.buttons["barcode-lookup.open"]; scrollTo(open, in: app); open.tap()
    let note = app.staticTexts["Remote note survives Keep Mine"]
    scrollTo(note, in: app)
    XCTAssertTrue(note.exists)
    screenshot("Keep Mine saves barcode and retains nonoverlapping remote note", app)
  }

  func testExistingDetailEditorBarcodeDraftSurvivesImportedDeletion() {
    let app = launch(remoteChange: "deleted")
    let button = app.buttons["Find a saved drink by barcode"]
    scrollTo(button, in: app); button.tap()
    let input = app.textFields["barcode-lookup.input"]
    XCTAssertTrue(input.waitForExistence(timeout: 8))
    input.tap(); input.typeText("012345678905\n")
    let row = app.buttons["barcode-lookup.record.33333333-3333-4333-8333-333333333333"]
    scrollTo(row, in: app); row.tap()
    let open = app.buttons["barcode-lookup.open"]
    scrollTo(open, in: app); open.tap()
    XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 8))
    app.buttons["Edit"].tap()
    XCTAssertTrue(app.navigationBars["Edit Can"].waitForExistence(timeout: 8))
    // Use the real child review instead of inserting text at an ambiguous UITextField cursor.
    let scan = app.buttons["can-form.scan-barcode"]
    scrollTo(scan, in: app)
    let top = app.navigationBars["Edit Can"].frame.maxY + 12
    for _ in 0..<10 {
      if scan.frame.minY >= top { break }
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        .press(forDuration: 0.01, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)))
    }
    scan.tap()
    let contextualInput = app.textFields["barcode-lookup.input"]
    XCTAssertTrue(contextualInput.waitForExistence(timeout: 8))
    contextualInput.tap(); contextualInput.typeText(code + "\n")
    let manual = app.buttons["barcode-lookup.manual"]
    scrollTo(manual, in: app); manual.tap()
    XCTAssertTrue(app.navigationBars["Review drink draft"].waitForExistence(timeout: 8))
    app.buttons["barcode-draft.accept"].tap()
    XCTAssertTrue(app.navigationBars["Edit Can"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.navigationBars["Edit Can"].buttons["Save"].isEnabled)
    app.navigationBars["Edit Can"].buttons["Save"].tap()
    // Also cover the detail-hosted editor, whose presenting view holds the deleted model.
    XCTAssertTrue(app.navigationBars["Review Changes"].waitForExistence(timeout: 8))
    app.buttons["Discard Draft"].tap()
    relaunch(app); lookup(in: app)
    XCTAssertTrue(app.buttons["barcode-lookup.associate"].waitForExistence(timeout: 8))
  }

  private func launch(remoteChange: String? = nil, saveFailure: Bool = false) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "issue-302-" + UUID().uuidString
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "barcode-lookup"
    if let remoteChange { app.launchEnvironment["SIPPED_TEST_CAN_REMOTE_CHANGE"] = remoteChange }
    if saveFailure { app.launchEnvironment["SIPPED_TEST_CAN_SAVE_FAILURE"] = "once" }
    app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 25))
    return app
  }
  private func relaunch(_ app: XCUIApplication) {
    app.terminate(); app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 25))
  }
  private func lookup(in app: XCUIApplication) {
    let button = app.buttons["Find a saved drink by barcode"]
    scrollTo(button, in: app); button.tap()
    XCTAssertTrue(app.navigationBars["Find by barcode"].waitForExistence(timeout: 8))
    let input = app.textFields["barcode-lookup.input"]
    input.tap(); input.typeText(code + "\n")
    XCTAssertTrue(app.staticTexts["barcode-lookup.scope"].waitForExistence(timeout: 8))
  }
  private func associate(in app: XCUIApplication) {
    lookup(in: app); selectAssociationTarget(in: app)
  }
  private func selectAssociationTarget(in app: XCUIApplication) {
    let associate = app.buttons["barcode-lookup.associate"]
    scrollTo(associate, in: app); associate.tap()
    let row = app.buttons["barcode-lookup.record.\(target)"]
    scrollTo(row, in: app); row.tap()
    let review = app.buttons["barcode-lookup.review-association"]
    scrollTo(review, in: app); review.tap()
    XCTAssertTrue(app.navigationBars["Edit Can"].waitForExistence(timeout: 8))
  }
  private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
    let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
    let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
    for _ in 0..<35 {
      if element.exists && element.isHittable { return }
      lower.press(forDuration: 0.01, thenDragTo: upper)
    }
    XCTAssertTrue(element.exists && element.isHittable, app.debugDescription)
  }
  private func screenshot(_ name: String, _ app: XCUIApplication) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
  }
}
#endif
