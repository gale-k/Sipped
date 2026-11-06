#if os(macOS)
import XCTest

final class SmartShelfMacUITests: XCTestCase {
  func testKeyboardSaveAndLibrarySheetShowsRows() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = UUID().uuidString
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "user-created-populated"
    app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] =
      "sipped://v1/brand/11111111-1111-4111-8111-111111111111/collection"
    app.launch()
    defer { app.terminate() }
    XCTAssertTrue(app.radioGroups["Navigation Tab Bar"].waitForExistence(timeout: 25))
    openShelfMenu(in: app)
    app.menuItems["Save as Smart Shelf"].click()
    let name = app.textFields["smart-shelf.name"]
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    XCTAssertTrue(name.isHittable)
    name.click()
    name.typeText("Keyboard shelf")
    // Return must invoke the confirmation action without requiring a pointer click.
    app.typeKey(.return, modifierFlags: [])
    XCTAssertTrue(app.staticTexts["smart-shelf.active-name"].waitForExistence(timeout: 5))
    openShelfMenu(in: app)
    app.menuItems["Smart Shelves"].click()
    let row = app.buttons["smart-shelf.open.Keyboard shelf"]
    XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(row.isHittable)
    // Pinning updates the same managed definition without replacing the keyboard-saved recipe.
    app.buttons["Actions for Keyboard shelf"].click()
    app.menuItems["Pin to Fridge"].click()
    XCTAssertTrue(app.staticTexts["Pinned to Fridge"].waitForExistence(timeout: 5))
    // Flexible List content previously collapsed on macOS despite the sheet's title appearing.
    XCTAssertGreaterThan(app.sheets.firstMatch.frame.height, 400)
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "macOS Smart Shelves library after keyboard save"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    row.click()
    XCTAssertTrue(app.sheets.firstMatch.waitForNonExistence(timeout: 5))
  }

  private func openShelfMenu(in app: XCUIApplication) {
    let menu = app.buttons["smart-shelf.regular-menu"]
    XCTAssertTrue(menu.waitForExistence(timeout: 5), app.debugDescription)
    menu.click()
  }
}
#endif
