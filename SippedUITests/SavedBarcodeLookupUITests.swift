#if os(iOS)
import XCTest

// Each journey uses the real managed store and ordinary editor inside its own durable fixture
// session. No camera/network service or private collection participates in these checks.
final class SavedBarcodeLookupUITests: XCTestCase {
  private let first = "33333333-3333-4333-8333-333333333333"
  private let target = "88888888-8888-4888-8888-888888888888"

  override func setUpWithError() throws { continueAfterFailure = false }

  func testMultipleOwnersScopeCancelAndOpen() {
    let app = launch()
    lookup("0012345678905", in: app)
    XCTAssertTrue(app.staticTexts["3 saved matches — choose a can"].waitForExistence(timeout: 8))
    let hiddenBrandOwner = app.buttons["barcode-lookup.record.77777777-7777-4777-8777-777777777777"]
    scrollTo(hiddenBrandOwner, in: app)
    XCTAssertFalse(app.buttons["barcode-lookup.record.99999999-9999-4999-8999-999999999998"].exists)
    XCTAssertFalse(app.buttons["barcode-lookup.open"].exists) // Even a single row needs selection.
    let scope = app.buttons["barcode-lookup.scope-picker"]
    scrollTo(scope, in: app, upwards: false)
    scope.tap()
    app.buttons["Aurora Energy"].tap()
    XCTAssertTrue(app.staticTexts["2 saved matches — choose a can"].waitForExistence(timeout: 8))
    let broaden = app.buttons["Search all enabled brands"]
    scrollTo(broaden, in: app)
    broaden.tap()
    XCTAssertTrue(app.staticTexts["3 saved matches — choose a can"].waitForExistence(timeout: 8))
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 5))

    lookup("012345678905", in: app)
    let row = app.buttons["barcode-lookup.record.\(first)"]
    scrollTo(row, in: app)
    row.tap()
    keepScreenshot("Barcode multiple saved owners", app)
    let open = app.buttons["barcode-lookup.open"]
    scrollTo(open, in: app)
    open.tap()
    XCTAssertTrue(app.scrollViews["drink-detail.11111111-1111-4111-8111-111111111111.\(first)"].waitForExistence(timeout: 10))
    keepScreenshot("Saved barcode opens its exact owner", app)
  }

  func testAssociationCancelSaveAndDurableRelaunch() {
    let session = UUID().uuidString
    var app = launch(session: session)
    lookup("5901234123457", in: app)
    associate(in: app)
    XCTAssertEqual(app.staticTexts["can-form.pending-barcode"].label, "5901234123457")
    let disclosure = app.buttons["can-form.advanced-metadata"]
    scrollTo(disclosure, in: app)
    disclosure.tap()
    let codes = app.descendants(matching: .any).matching(identifier: "can-form.manual-barcodes").firstMatch
    scrollTo(codes, in: app)
    XCTAssertTrue((codes.value as? String ?? "").contains("5901234123457"))
    XCTAssertTrue((codes.value as? String ?? "").contains("old-code"))
    app.buttons["Cancel"].tap()
    lookup("5901234123457", in: app)
    XCTAssertTrue(app.buttons["barcode-lookup.associate"].waitForExistence(timeout: 8))
    associate(in: app)
    XCTAssertTrue(app.buttons["Save"].isEnabled)
    app.buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    app.terminate()
    app = launch(session: session)
    lookup("5901234123457", in: app)
    scrollTo(app.buttons["barcode-lookup.record.\(target)"], in: app)
    XCTAssertTrue(app.staticTexts["Saved match"].exists)
    keepScreenshot("Saved barcode association after relaunch", app)
  }

  // Exercise the real handoff and editor Save with two physical owners of one backup ID.
  // Cancelling leaves both untouched; saving attaches only to the selected packaged can.
  func testSharedBackupIDAssociationCancelSaveRelaunchOpenAndAddAnother() {
    let session = UUID().uuidString
    var app = launch(session: session, duplicateBackupIDs: true)
    lookup("5060166690007", in: app)
    associate(in: app)
    XCTAssertEqual(app.staticTexts["can-form.pending-barcode"].label, "5060166690007")
    app.buttons["Cancel"].tap()
    lookup("5060166690007", in: app)
    XCTAssertTrue(app.buttons["barcode-lookup.associate"].waitForExistence(timeout: 8))
    associate(in: app)
    app.buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    app.terminate()
    app = launch(session: session, duplicateBackupIDs: true)
    lookup("5060166690007", in: app)
    let row = app.buttons["barcode-lookup.record.\(target)"]
    scrollTo(row, in: app)
    XCTAssertTrue(app.staticTexts["Saved match"].exists) // The sibling did not receive the code.
    row.tap()
    let open = app.buttons["barcode-lookup.open"]
    scrollTo(open, in: app)
    keepScreenshot("Shared backup ID permits exact barcode actions", app)
    open.tap()
    XCTAssertTrue(app.scrollViews["drink-detail.11111111-1111-4111-8111-111111111111.\(target)"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.scrollViews["drink-detail.11111111-1111-4111-8111-111111111111.\(target)"].staticTexts["Needs a code"].exists)
    // Opening a match installs Collection beneath detail. Pop both real stack destinations;
    // reselecting the current tab deliberately preserves the stack instead of resetting it.
    app.navigationBars.buttons["BackButton"].tap()
    XCTAssertTrue(app.navigationBars["Aurora Energy collection"].waitForExistence(timeout: 8))
    app.navigationBars.buttons["BackButton"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    lookup("5060166690007", in: app)
    scrollTo(app.buttons["barcode-lookup.record.\(target)"], in: app)
    app.buttons["barcode-lookup.record.\(target)"].tap()
    let another = app.buttons["barcode-lookup.add-another"]
    scrollTo(another, in: app)
    another.tap()
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 8))
    XCTAssertEqual(app.staticTexts["can-form.pending-barcode"].label, "5060166690007")
    app.buttons["Cancel"].tap()
  }

  func testAddAnotherCancelAndSaveCreatesExactlyOneAdditionalOwner() {
    let app = launch()
    lookup("012345678905", in: app)
    addAnother(in: app)
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 8))
    let drank = app.buttons["Drank"]
    scrollTo(drank, in: app)
    XCTAssertTrue(drank.isSelected) // The ordinary form default, not the matched can's Bought status.
    app.buttons["Cancel"].tap()
    lookup("012345678905", in: app)
    XCTAssertTrue(app.staticTexts["3 saved matches — choose a can"].waitForExistence(timeout: 8))
    addAnother(in: app)
    app.buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 8))
    lookup("012345678905", in: app)
    XCTAssertTrue(app.staticTexts["4 saved matches — choose a can"].waitForExistence(timeout: 8))
  }

  func testInvalidInputAndLargeTextRetainManualRecovery() {
    let app = launch(arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    openLookup(in: app)
    let input = app.textFields["barcode-lookup.input"]
    input.tap(); input.typeText("0012345678904\n")
    scrollTo(app.staticTexts["barcode-lookup.error"], in: app)
    XCTAssertFalse(app.buttons["Refresh results"].exists)
    XCTAssertFalse(app.buttons["barcode-lookup.associate"].exists)
    let manual = app.buttons["barcode-lookup.manual"]
    scrollTo(manual, in: app)
    keepScreenshot("Barcode invalid input at accessibility XXXL", app)
    manual.tap()
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 8))
    app.buttons["Cancel"].tap()
  }

  func testBrandManagementDetourRetainsOnlyLiveCodeAndCancelDropsIt() {
    let app = launch(fixture: "barcode-lookup-empty")
    lookup("5901234123457", in: app)
    let manage = app.buttons["Manage Brands"]
    scrollTo(manage, in: app)
    manage.tap()
    // The existing Settings route opens Brand & Fridge first; its explicit manager link owns the
    // staged Add/Edit page. Follow that same production route rather than assuming another modal.
    XCTAssertTrue(app.navigationBars["Brand & Fridge"].waitForExistence(timeout: 8))
    app.buttons["brand-fridge.manage"].tap()
    XCTAssertTrue(app.navigationBars["Manage Brands"].waitForExistence(timeout: 8))
    // Switching tabs destroys the Fridge subtree, exercising Root's transient resume ownership.
    app.tabBars.buttons["Fridge"].tap()
    XCTAssertTrue(app.navigationBars["Find by barcode"].waitForExistence(timeout: 8))
    XCTAssertEqual(app.textFields["barcode-lookup.input"].value as? String, "5901234123457")
    XCTAssertFalse(app.navigationBars["New Can"].exists)
    scrollTo(app.buttons["Manage Brands"], in: app)
    keepScreenshot("Barcode recovery without an enabled brand", app)
    app.buttons["Cancel"].tap()
    openLookup(in: app)
    XCTAssertNotEqual(app.textFields["barcode-lookup.input"].value as? String, "5901234123457")
    app.buttons["Cancel"].tap()
  }

  // Provider fixtures use the same durable local-store journey. Suggestions must remain detached
  // from the ordinary editor, and failure/cancellation must preserve offline recovery actions.
  func testOnlineSuggestionRequiresExplicitActionAndDoesNotPopulateManualDraft() {
    let app = launch(provider: "found")
    lookup("5060166690007", in: app)
    let online = app.buttons["barcode-online.lookup"]
    scrollTo(online, in: app)
    XCTAssertFalse(app.staticTexts["barcode-online.product"].exists)
    online.tap()
    let product = app.staticTexts["barcode-online.product"]
    scrollTo(product, in: app)
    XCTAssertEqual(product.label, "Provider suggestion")
    XCTAssertTrue(app.staticTexts["Package: 6 x 250 ml"].exists)
    let attribution = app.links["barcode-online.attribution"]
    // SwiftUI Link can expose as a button on iOS; its text is still directly discoverable.
    XCTAssertTrue(attribution.exists || app.buttons["barcode-online.attribution"].exists)
    keepScreenshot("Detached online suggestion and attribution", app)
    let manual = app.buttons["barcode-lookup.manual"]
    scrollTo(manual, in: app); manual.tap()
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.staticTexts["Provider suggestion"].exists)
    XCTAssertFalse(app.staticTexts["Provider brand"].exists)
    XCTAssertEqual(app.staticTexts["can-form.pending-barcode"].label, "5060166690007")
    app.buttons["Cancel"].tap()
    lookup("5060166690007", in: app)
    scrollTo(app.buttons["barcode-lookup.associate"], in: app)
    XCTAssertTrue(app.staticTexts["No saved match in All enabled brands"].exists)
  }

  func testProviderFailuresKeepManualAndAssociationRecoveryAvailable() {
    for fixture in ["offline", "not-found", "timeout", "rate-limited", "invalid"] {
      let app = launch(provider: fixture)
      lookup("5060166690007", in: app)
      let online = app.buttons["barcode-online.lookup"]
      scrollTo(online, in: app); online.tap()
      let status = app.staticTexts["barcode-online.status"]
      scrollTo(status, in: app)
      XCTAssertTrue(status.exists)
      if fixture == "offline" { keepScreenshot("Online lookup offline recovery", app) }
      // Keep the rendered timeout wording and surrounding recovery actions for visual review.
      if fixture == "timeout" { keepScreenshot("Online lookup timeout recovery", app) }
      let associate = app.buttons["barcode-lookup.associate"]
      scrollTo(associate, in: app, upwards: false)
      XCTAssertTrue(associate.isEnabled)
      let manual = app.buttons["barcode-lookup.manual"]
      scrollTo(manual, in: app); manual.tap()
      XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 8))
      app.buttons["Cancel"].tap()
      app.terminate()
    }
  }

  func testCancelOnlineRequestCannotPublishAndLocalMatchesDoNotOfferLookup() {
    let app = launch(provider: "delayed")
    lookup("5060166690007", in: app)
    let online = app.buttons["barcode-online.lookup"]
    scrollTo(online, in: app); online.tap()
    let cancel = app.buttons["barcode-online.cancel"]
    scrollTo(cancel, in: app); cancel.tap()
    let late = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"),
      object: app.staticTexts["barcode-online.product"])
    late.isInverted = true
    XCTAssertEqual(XCTWaiter.wait(for: [late], timeout: 3), .completed)
    app.buttons["Cancel"].tap()
    lookup("012345678905", in: app)
    XCTAssertTrue(app.staticTexts["3 saved matches — choose a can"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["barcode-online.lookup"].exists)
  }

  private func launch(session: String = UUID().uuidString, arguments: [String] = [],
    fixture: String = "barcode-lookup", duplicateBackupIDs: Bool = false,
    provider: String? = nil) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = session
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = fixture
    if let provider { app.launchEnvironment["SIPPED_TEST_OPEN_FOOD_FACTS"] = provider }
    if duplicateBackupIDs { app.launchEnvironment["SIPPED_TEST_BARCODE_DUPLICATE_BACKUP_ID"] = "1" }
    app.launchArguments = arguments
    app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 25))
    return app
  }

  private func openLookup(in app: XCUIApplication) {
    let button = app.buttons["Find a saved drink by barcode"]
    scrollTo(button, in: app)
    button.tap()
    XCTAssertTrue(app.navigationBars["Find by barcode"].waitForExistence(timeout: 8))
  }

  private func lookup(_ code: String, in app: XCUIApplication) {
    openLookup(in: app)
    let input = app.textFields["barcode-lookup.input"]
    input.tap(); input.typeText(code + "\n")
    XCTAssertTrue(app.staticTexts["barcode-lookup.scope"].waitForExistence(timeout: 8))
  }

  private func associate(in app: XCUIApplication) {
    let associate = app.buttons["barcode-lookup.associate"]
    scrollTo(associate, in: app)
    associate.tap()
    // A backup ID can label several rows. The visible name selects the intended physical owner.
    let row = app.buttons.matching(identifier: "barcode-lookup.record.\(target)")
      .containing(.staticText, identifier: "Needs a code").firstMatch
    scrollTo(row, in: app)
    row.tap()
    let review = app.buttons["barcode-lookup.review-association"]
    scrollTo(review, in: app)
    review.tap()
    XCTAssertTrue(app.navigationBars["Edit Can"].waitForExistence(timeout: 8))
  }

  private func addAnother(in app: XCUIApplication) {
    let row = app.buttons["barcode-lookup.record.\(first)"]
    scrollTo(row, in: app)
    row.tap()
    let another = app.buttons["barcode-lookup.add-another"]
    scrollTo(another, in: app)
    another.tap()
    // Sheet handoff finishes after the lookup dismisses. Await the new form before tapping Save
    // so automation cannot hit a toolbar while the outgoing sheet is still animating.
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 8))
    let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"),
      object: app.navigationBars["New Can"].buttons["Save"])
    XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
  }

  private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, upwards: Bool = true) {
    // Form rows are created lazily. Query them after scrolling, and reverse direction explicitly
    // when returning from results to the scope controls above them.
    for _ in 0..<14 {
      if element.exists && element.isHittable { return }
      if upwards { app.swipeUp() } else { app.swipeDown() }
    }
    XCTAssertTrue(element.exists && element.isHittable, app.debugDescription)
  }

  private func keepScreenshot(_ name: String, _ app: XCUIApplication) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name; attachment.lifetime = .keepAlways
    add(attachment)
  }
}
#endif
