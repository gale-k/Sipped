#if os(iOS)
import XCTest

// The transport injects value deliveries into the production inbox in a unique synthetic store.
// Actual intent perform methods and system metadata are covered separately by unit/build checks.
final class AppShortcutsUITests: XCTestCase {
  private let aurora = "11111111-1111-4111-8111-111111111111"
  private let summit = "22222222-2222-4222-8222-222222222222"
  private let card = "brand-collection.record.33333333-3333-4333-8333-333333333333"

  override func setUpWithError() throws { continueAfterFailure = false }

  func testColdLogDefaultsToAllEnabledAndCancelLeavesCollectionUnchanged() throws {
    let session = UUID().uuidString
    let app = launch(session, deliveries: [delivery("sipped://v1/global/new-drink")])
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 15), app.debugDescription)
    let picker = app.descendants(matching: .any)["can-form.brand"]
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    XCTAssertEqual(picker.value as? String, "Aurora Energy")
    picker.tap()
    app.buttons["Summit Charge"].tap()
    XCTAssertEqual(picker.value as? String, "Summit Charge")
    keep("Shortcut All Enabled editable form", app)
    app.buttons["Cancel"].tap()
    let auroraBrand = app.descendants(matching: .any)["fridge.brand.\(aurora)"]
    XCTAssertTrue(auroraBrand.waitForExistence(timeout: 5))
    XCTAssertTrue((auroraBrand.value as? String)?.contains("1 tracked") == true)
    auroraBrand.tap()
    XCTAssertTrue(app.buttons[card].waitForExistence(timeout: 10))
    XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@",
      "brand-collection.record.")).count, 1)
  }

  func testScopedLogFromSettingsSavesOnlyAfterExplicitSave() throws {
    let session = UUID().uuidString
    let app = launch(session)
    app.tabBars.buttons["Settings"].tap()
    invoke("sipped://v1/brand/\(summit)/new-drink", session: session, in: app)
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Summit Charge"].exists)
    XCTAssertFalse(app.descendants(matching: .any)["can-form.brand"].exists)
    let field = app.textFields["can-form.name"]
    field.tap()
    field.typeText("Shortcut saved drink")
    app.buttons["Save"].tap()
    XCTAssertTrue(app.navigationBars["New Can"].waitForNonExistence(timeout: 10))
    let summitBrand = app.descendants(matching: .any)["fridge.brand.\(summit)"]
    XCTAssertTrue(summitBrand.waitForExistence(timeout: 5))
    summitBrand.tap()
    XCTAssertTrue(app.staticTexts["Shortcut saved drink"].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testSystemShortcutWaitsForExistingDraftAndPreservesCancel() throws {
    #if targetEnvironment(simulator)
    // linkd rejects execution from the simulator's ad-hoc signature (no team ID), even though
    // discovery succeeds. Keep this real-system handoff test on a development-signed device.
    throw XCTSkip("System App Shortcut execution requires a signed iPhone; simulator discovery and value routing are tested separately.")
    #else
    let session = UUID().uuidString
    let app = launch(session)
    app.buttons["Log a new can"].tap()
    let field = app.textFields["can-form.name"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("Keep this unsaved draft")
    // Run the actual registered App Intent from Shortcuts. XCUIApplication.open(URL) launches
    // through the test runner and is reserved for the separate value-delivery fixture tests.
    let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    shortcuts.launch()
    if shortcuts.buttons["Sipped"].waitForExistence(timeout: 3) { shortcuts.buttons["Sipped"].tap() }
    XCTAssertTrue(shortcuts.staticTexts["Scan a Barcode"].waitForExistence(timeout: 5), shortcuts.debugDescription)
    // Shortcuts exposes the tile's run control separately from its static title.
    shortcuts.buttons["Scan Barcode"].tap()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), shortcuts.debugDescription)
    XCTAssertEqual(field.value as? String, "Keep this unsaved draft")
    XCTAssertFalse(app.navigationBars["Scan barcode"].exists)
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.staticTexts["barcode-scanner.unavailable"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["barcode-scanner.manual"].tap()
    XCTAssertTrue(app.textFields["barcode-lookup.input"].waitForExistence(timeout: 5))
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.navigationBars["Your fridge"].exists)
    #endif
  }

  func testMultipleColdRequestsRemainFIFOAcrossSheetDismissals() {
    let session = UUID().uuidString
    let first = delivery("sipped://v1/global/new-drink")
    let app = launch(session, deliveries: [first, first,
      delivery("sipped://v1/global/scan-barcode"),
      delivery("sipped://v1/global/smart-shelf/99999999-9999-4999-8999-999999999999")])
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 15))
    XCTAssertFalse(app.navigationBars["Scan barcode"].exists)
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.staticTexts["barcode-scanner.unavailable"].waitForExistence(timeout: 10))
    app.buttons["barcode-scanner.manual"].tap()
    // A barcode lookup can dismiss before its staged form mounts. The next shortcut must wait
    // through that handoff too, rather than replacing the draft or racing another presentation.
    app.buttons["barcode-lookup.manual"].tap()
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.staticTexts["Smart Shelf needs review"].exists)
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.staticTexts["Smart Shelf needs review"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(app.buttons[card].exists)
    keep("Queued unknown shelf retains recovery", app)
  }

  func testColdQuickLogURLThenShortcutWaitsForDraftDismissal() {
    // A URL opens Quick Log under the launch cover. The next request is a separate intent, with
    // the duplicate payload modelling redelivery of that same invocation.
    let scan = delivery("sipped://v1/global/scan-barcode")
    let app = launch(UUID().uuidString, deliveries: [
      delivery("sipped://v1/global/new-drink", source: "url"), scan, scan,
    ])
    XCTAssertTrue(app.navigationBars["New Can"].waitForExistence(timeout: 10), app.debugDescription)
    let name = app.textFields["can-form.name"]
    name.tap()
    name.typeText("Unsaved URL draft")
    XCTAssertEqual(name.value as? String, "Unsaved URL draft")
    XCTAssertFalse(app.staticTexts["barcode-scanner.unavailable"].exists)

    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.staticTexts["barcode-scanner.unavailable"].waitForExistence(timeout: 10), app.debugDescription)
    app.buttons["barcode-scanner.manual"].tap()
    XCTAssertTrue(app.textFields["barcode-lookup.input"].waitForExistence(timeout: 5))
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.navigationBars["Your fridge"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["barcode-scanner.unavailable"].waitForExistence(timeout: 2))
  }

  func testShortcutCameraRecoveryRetainsManualEntryForEveryUnavailableState() {
    for state in ["denied", "restricted", "unsupported", "startup-failure"] {
      let app = launch(UUID().uuidString, deliveries: [delivery("sipped://v1/global/scan-barcode")], scanner: state)
      XCTAssertTrue(app.staticTexts["barcode-scanner.unavailable"].waitForExistence(timeout: 15), state)
      XCTAssertTrue(app.buttons["barcode-scanner.manual"].isHittable)
      if state == "denied" { keep("Shortcut denied camera manual recovery", app) }
      app.buttons["barcode-scanner.manual"].tap()
      let input = app.textFields["barcode-lookup.input"]
      XCTAssertTrue(input.waitForExistence(timeout: 5))
      XCTAssertTrue(input.isHittable)
      XCTAssertFalse(app.buttons["barcode-online.cancel"].exists)
      app.buttons["Cancel"].tap()
      app.terminate()
    }
  }

  func testUnknownShelfShortcutRemainsUnavailableAtAccessibilityXXXL() {
    let app = launch(UUID().uuidString,
      deliveries: [delivery("sipped://v1/global/smart-shelf/99999999-9999-4999-8999-999999999999")],
      arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    XCTAssertTrue(app.staticTexts["Smart Shelf needs review"].waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertFalse(app.buttons[card].exists)
    let clear = app.buttons["smart-shelf.clear-unavailable"]
    XCTAssertTrue(clear.isHittable)
    keep("Shortcut unavailable shelf accessibility XXXL", app)
    clear.tap()
    XCTAssertTrue(app.staticTexts["Smart Shelf needs review"].waitForNonExistence(timeout: 5))
  }

  func testSystemShortcutsDiscoversSippedActions() {
    _ = launch(UUID().uuidString)
    let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    shortcuts.launch()
    let continueButton = shortcuts.buttons["Continue"]
    if continueButton.waitForExistence(timeout: 3) { continueButton.tap() }
    if shortcuts.buttons["Sipped"].waitForExistence(timeout: 3) { shortcuts.buttons["Sipped"].tap() }
    for title in ["Scan a Barcode", "Log a Drink", "Open Smart Shelf"] {
      XCTAssertTrue(shortcuts.staticTexts[title].waitForExistence(timeout: 5), shortcuts.debugDescription)
    }
    keep("Sipped actions in system Shortcuts", shortcuts)
  }

  func testShelfShortcutUsesStableIDAndLatestRenamedDefinition() throws {
    let session = UUID().uuidString
    let app = launch(session)
    app.descendants(matching: .any)["fridge.brand.\(aurora)"].tap()
    XCTAssertTrue(app.buttons[card].waitForExistence(timeout: 10))
    action("Save as Smart Shelf", in: app)
    let name = app.textFields["smart-shelf.name"]
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    name.tap()
    name.typeText("Shortcut shelf")
    app.buttons["smart-shelf.confirm-save"].tap()
    action("Smart Shelves", in: app)
    app.buttons["Actions for Shortcut shelf"].tap()
    app.buttons["Pin to Fridge"].tap()
    app.buttons["Done"].tap()
    app.open(try XCTUnwrap(URL(string: "sipped://v1/global/home")))
    let pin = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "smart-shelf.pin.")).firstMatch
    XCTAssertTrue(pin.waitForExistence(timeout: 8))
    let id = String(pin.identifier.dropFirst("smart-shelf.pin.".count))
    invoke("sipped://v1/global/smart-shelf/\(id)", session: session, in: app)
    XCTAssertTrue(app.staticTexts["smart-shelf.active-name"].waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["smart-shelf.active-name"].label, "Shortcut shelf")
    action("Smart Shelves", in: app)
    app.buttons["Actions for Shortcut shelf"].tap()
    app.buttons["Rename"].tap()
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    name.tap()
    name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Shortcut shelf".count) + "Renamed shortcut shelf")
    app.buttons["smart-shelf.confirm-save"].tap()
    app.buttons["Done"].tap()
    invoke("sipped://v1/global/smart-shelf/\(id)", session: session, in: app)
    XCTAssertTrue(app.staticTexts["Renamed shortcut shelf"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(app.buttons[card].exists)
    keep("Shortcut opens latest renamed shelf", app)
  }

  private func launch(_ session: String, deliveries: [[String: String]] = [], scanner: String = "denied",
                      arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = session
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "user-created-populated"
    app.launchEnvironment["SIPPED_TEST_SCANNER"] = scanner
    if !deliveries.isEmpty {
      app.launchEnvironment["SIPPED_TEST_SHORTCUT_REQUESTS"] = String(decoding:
        try! JSONSerialization.data(withJSONObject: deliveries), as: UTF8.self)
    } else {
      app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] = "sipped://v1/global/home"
    }
    app.launchArguments = ["-sippedAppTheme", "clean-glass", "-sippedAppearanceMode", "light",
      "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"] + arguments
    app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 30), app.debugDescription)
    return app
  }

  private func delivery(_ url: String, id: String = UUID().uuidString,
                        source: String = "shortcut") -> [String: String] {
    ["id": id, "url": url, "source": source]
  }

  private func invoke(_ route: String, id: String = UUID().uuidString, session: String, in app: XCUIApplication) {
    var url = URLComponents()
    url.scheme = "sipped"
    url.host = "shortcut-test"
    let data = try! JSONSerialization.data(withJSONObject: [delivery(route, id: id)])
    url.queryItems = [.init(name: "session", value: session), .init(name: "payload", value: data.base64EncodedString())]
    app.open(url.url!)
  }

  private func action(_ title: String, in app: XCUIApplication) {
    let menus = app.buttons.matching(NSPredicate(format: "identifier IN %@",
      ["collection-toolbar.overflow", "smart-shelf.regular-menu", "OverflowBarButtonItem"]))
    XCTAssertTrue(menus.firstMatch.waitForExistence(timeout: 5))
    menus.firstMatch.tap()
    app.buttons.matching(identifier: title).firstMatch.tap()
  }

  private func keep(_ title: String, _ app: XCUIApplication) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = title
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
#endif
