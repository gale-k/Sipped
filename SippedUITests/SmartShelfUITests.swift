#if os(iOS)
import XCTest

// Each journey owns an isolated durable session. Relaunch exercises the real managed store while
// never opening or mutating the simulator's ordinary collection or Kai's phone data.
final class SmartShelfUITests: XCTestCase {
  private let route = "sipped://v1/brand/11111111-1111-4111-8111-111111111111/collection"
  private let cardID = "brand-collection.record.33333333-3333-4333-8333-333333333333"

  override func setUpWithError() throws { continueAfterFailure = false }

  func testSaveCancelApplyUpdateRevertAndDetailReturn() {
    let app = launch()
    openAction("Save as Smart Shelf", in: app)
    XCTAssertFalse(app.buttons["smart-shelf.confirm-save"].isEnabled)
    app.textFields["smart-shelf.name"].tap()
    app.textFields["smart-shelf.name"].typeText("Cancelled shelf")
    app.buttons["Cancel"].tap()
    openLibrary(in: app)
    XCTAssertTrue(app.staticTexts["No Smart Shelves"].waitForExistence(timeout: 5))
    app.buttons["Done"].tap()

    save("My citrus", in: app)
    XCTAssertTrue(app.staticTexts["smart-shelf.active-name"].waitForExistence(timeout: 8))
    XCTAssertEqual(app.staticTexts["smart-shelf.active-name"].label, "My citrus")
    let card = app.buttons[cardID]
    scrollTo(card, in: app)
    card.tap()
    XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.staticTexts["smart-shelf.active-name"].waitForExistence(timeout: 8))
    XCTAssertEqual(app.staticTexts["smart-shelf.active-name"].label, "My citrus")

    setFilter("Favourites", in: app)
    XCTAssertTrue(app.staticTexts["Unsaved variation"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["No drinks match this view."].waitForExistence(timeout: 8))
    keepScreenshot("Smart shelf unsaved zero results", app)
    openAction("Revert", in: app)
    XCTAssertTrue(app.buttons[cardID].waitForExistence(timeout: 8))
    XCTAssertEqual(app.staticTexts["smart-shelf.state"].label, "Saved Smart Shelf")

    setFilter("Favourites", in: app)
    openAction("Update Shelf", in: app)
    XCTAssertTrue(app.staticTexts["Saved Smart Shelf"].waitForExistence(timeout: 8))
    openAction("Clear Current View", in: app)
    XCTAssertTrue(app.buttons[cardID].waitForExistence(timeout: 8))
    openLibrary(in: app)
    app.buttons["smart-shelf.open.My citrus"].tap()
    XCTAssertTrue(app.staticTexts["No drinks match this view."].waitForExistence(timeout: 8))
  }

  func testRenameReorderDeleteCancelAndRelaunch() {
    let session = UUID().uuidString
    var app = launch(session: session)
    save("First shelf", in: app)
    save("Second shelf", in: app)
    openLibrary(in: app)
    app.buttons["Actions for Second shelf"].tap()
    app.buttons["Move Up"].tap()
    app.buttons["Actions for Second shelf"].tap()
    app.buttons["Rename"].tap()
    let field = app.textFields["smart-shelf.name"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Second shelf".count) + "Renamed shelf")
    app.buttons["smart-shelf.confirm-save"].tap()
    XCTAssertTrue(app.buttons["smart-shelf.open.Renamed shelf"].waitForExistence(timeout: 8))
    keepScreenshot("Smart shelf library", app)
    let librarySearch = app.searchFields.firstMatch
    librarySearch.tap()
    librarySearch.typeText("Renamed\n")
    XCTAssertTrue(app.buttons["smart-shelf.open.First shelf"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["smart-shelf.open.Renamed shelf"].exists)
    app.terminate()

    app = launch(session: session)
    openLibrary(in: app)
    let renamed = app.buttons["smart-shelf.open.Renamed shelf"]
    XCTAssertTrue(renamed.waitForExistence(timeout: 8))
    XCTAssertLessThan(renamed.frame.minY, app.buttons["smart-shelf.open.First shelf"].frame.minY)
    app.buttons["Actions for Renamed shelf"].tap()
    app.buttons["Delete Shelf"].tap()
    XCTAssertTrue(app.staticTexts["Only this saved view is removed. Your drinks, brands and tags stay unchanged."].waitForExistence(timeout: 5))
    app.buttons["Cancel"].tap()
    XCTAssertTrue(renamed.exists)
    app.buttons["Actions for Renamed shelf"].tap()
    app.buttons["Delete Shelf"].tap()
    app.buttons["Delete Shelf"].tap()
    XCTAssertTrue(renamed.waitForNonExistence(timeout: 8))
    XCTAssertTrue(app.buttons["smart-shelf.open.First shelf"].exists)
    app.buttons["Done"].tap()
    XCTAssertTrue(app.buttons[cardID].waitForExistence(timeout: 8))
  }

  func testRapidSwitchingSearchAndSortOnlyShelves() {
    let app = launch()
    app.swipeDown()
    let search = app.searchFields.firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    search.tap()
    search.typeText("zzzz-no-match\n")
    save("No matches", in: app)
    XCTAssertTrue(app.staticTexts["No drinks match this view."].waitForExistence(timeout: 8))
    openAction("Clear Current View", in: app)
    // Closing native search is safe only after the explicit Clear action has removed its query.
    if app.buttons["Close"].exists { app.buttons["Close"].tap() }
    save("Every drink", in: app)
    for name in ["Every drink", "No matches", "Every drink", "No matches"] {
      openLibrary(in: app)
      app.buttons["smart-shelf.open.\(name)"].tap()
      XCTAssertEqual(app.staticTexts["smart-shelf.active-name"].label, name)
    }
    XCTAssertTrue(app.staticTexts["No drinks match this view."].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons[cardID].exists)
    keepScreenshot("Smart shelf search with zero matches", app)
  }

  func testWishlistDisabledAndAccessibilitySizeRetainSavedRestriction() {
    let session = UUID().uuidString
    var app = launch(session: session)
    setFilter("Wishlist", in: app)
    save("Wishlist shelf", in: app)
    app.terminate()
    app = launch(session: session, arguments: ["-showWishlistFeatures", "NO",
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    openLibrary(in: app)
    let shelf = app.buttons["smart-shelf.open.Wishlist shelf"]
    XCTAssertTrue(shelf.waitForExistence(timeout: 8))
    scrollTo(shelf, in: app)
    shelf.tap()
    XCTAssertTrue(app.staticTexts["Needs review"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons[cardID].exists)
    let review = app.buttons["Review Shelf"]
    scrollTo(review, in: app)
    keepScreenshot("Smart shelf unavailable at accessibility XXXL", app)
    review.tap()
    XCTAssertTrue(app.navigationBars["Review Shelf"].waitForExistence(timeout: 5))
    keepScreenshot("Smart shelf review at accessibility XXXL", app)
    XCTAssertFalse(app.buttons["smart-shelf.apply-repair"].isEnabled)
    // The consent control must remain reachable below the wrapping scope choices and explanation.
    let consent = app.switches["smart-shelf.accept-repair"]
    scrollTo(consent, in: app)
    keepScreenshot("Smart shelf repair consent at accessibility XXXL", app)
    app.buttons["Cancel"].tap()
  }

  private func launch(session: String = UUID().uuidString, arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = session
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "user-created-populated"
    app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] = route
    app.launchArguments = arguments
    app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 25))
    let collectionActions = app.buttons.matching(NSPredicate(format: "identifier IN %@",
      ["collection-toolbar.overflow", "smart-shelf.regular-menu", "OverflowBarButtonItem"]))
    XCTAssertTrue(collectionActions.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    return app
  }

  private func openAction(_ label: String, in app: XCUIApplication) {
    let overflow = app.buttons["collection-toolbar.overflow"]
    // iPad's native toolbar may move the regular shelf menu into its system More menu.
    let nativeOverflow = app.buttons["OverflowBarButtonItem"]
    if !overflow.exists, !app.buttons["smart-shelf.regular-menu"].exists, nativeOverflow.exists {
      nativeOverflow.tap()
      // System overflow strips the original toolbar identifiers. Scope label lookups to
      // its menu collection so the active shelf banner cannot supply a duplicate action.
      let menu = app.collectionViews
      if label == "Filter and Sort" {
        let filter = menu.buttons["Filter and sort"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.tap()
        return
      }
      let shelves = menu.buttons["Smart Shelves"]
      XCTAssertTrue(shelves.waitForExistence(timeout: 5))
      shelves.tap()
      let action = menu.buttons[label]
      XCTAssertTrue(action.waitForExistence(timeout: 5))
      action.tap()
      return
    }
    if !overflow.exists {
      if label == "Filter and Sort", app.buttons["collection-toolbar.filter"].exists {
        app.buttons["collection-toolbar.filter"].tap()
        return
      }
      if app.buttons["smart-shelf.regular-menu"].exists {
        app.buttons["smart-shelf.regular-menu"].tap()
      } else {
        let inlineActions = ["Save as Smart Shelf": "smart-shelf.save-search",
          "Save as New": "smart-shelf.save-as-active", "Smart Shelves": "smart-shelf.active-library",
          "Clear Current View": "smart-shelf.clear-active", "Revert": "smart-shelf.revert",
          "Update Shelf": "smart-shelf.update"]
        if let identifier = inlineActions[label] {
          let button = app.buttons[identifier]
          scrollTo(button, in: app)
          button.tap()
          return
        }
      }
    } else {
      overflow.tap()
    }
    let identifiers = ["Revert": "smart-shelf.menu-revert", "Update Shelf": "smart-shelf.menu-update",
      "Save as New": "smart-shelf.save-as", "Save as Smart Shelf": "smart-shelf.save-as",
      "Smart Shelves": "smart-shelf.library"]
    let action = app.buttons[identifiers[label] ?? label]
    XCTAssertTrue(action.waitForExistence(timeout: 5))
    action.tap()
  }

  private func openLibrary(in app: XCUIApplication) { openAction("Smart Shelves", in: app) }

  private func save(_ name: String, in app: XCUIApplication) {
    let active = app.staticTexts["smart-shelf.active-name"].exists
    openAction(active ? "Save as New" : "Save as Smart Shelf", in: app)
    let field = app.textFields["smart-shelf.name"]
    XCTAssertTrue(field.waitForExistence(timeout: 8))
    field.tap()
    field.typeText(name)
    app.buttons["smart-shelf.confirm-save"].tap()
    XCTAssertTrue(app.staticTexts["smart-shelf.active-name"].waitForExistence(timeout: 8))
    XCTAssertEqual(app.staticTexts["smart-shelf.active-name"].label, name)
  }

  private func setFilter(_ label: String, in app: XCUIApplication) {
    openAction("Filter and Sort", in: app)
    let selection = app.buttons[label]
    scrollTo(selection, in: app)
    selection.tap()
    app.buttons["Done"].tap()
  }

  private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
    for _ in 0..<8 where !element.isHittable { app.swipeUp() }
    XCTAssertTrue(element.waitForExistence(timeout: 5))
    XCTAssertTrue(element.isHittable)
  }

  private func keepScreenshot(_ name: String, _ app: XCUIApplication) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
#endif
