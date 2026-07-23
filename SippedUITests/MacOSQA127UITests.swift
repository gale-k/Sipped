#if os(macOS)
import XCTest

final class MacOSQA127UITests: XCTestCase {
  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  func testSettingsCommandTargetsOneAndTwoWindowsTwice() throws {
    for attempt in 1...2 {
      let app = launchApp(sessionID: "issue-127-settings-\(attempt)")

      // The application menu must expose the standard title before the keyboard shortcut is used.
      let applicationMenu = app.menuBars.menuBarItems["Sipped"]
      XCTAssertTrue(applicationMenu.waitForExistence(timeout: 5))
      applicationMenu.click()
      XCTAssertTrue(app.menuItems["Settings…"].waitForExistence(timeout: 5))
      app.typeKey(.escape, modifierFlags: [])

      app.typeKey(",", modifierFlags: .command)
      // A macOS SwiftUI NavigationStack exposes its current destination through the window
      // title and selected toolbar radio button rather than as an iOS navigation bar.
      let firstSettingsWindow = app.windows["Settings"]
      XCTAssertTrue(firstSettingsWindow.waitForExistence(timeout: 5))

      // A new WindowGroup scene starts on Fridge. Focusing it before Command-, proves the shared
      // inbox routes the command to the key window rather than whichever scene launched first.
      app.typeKey("n", modifierFlags: .command)
      XCTAssertTrue(waitForWindowCount(2, in: app))
      let newWindow = app.windows["Sipped"]
      XCTAssertTrue(newWindow.waitForExistence(timeout: 5))
      newWindow.click()
      app.typeKey(",", modifierFlags: .command)
      // The focused Fridge window adopts the Settings destination title, while the original
      // Settings window remains open; no untargeted scene is allowed to consume this command.
      XCTAssertTrue(app.windows["Sipped"].waitForNonExistence(timeout: 8))
      XCTAssertEqual(app.windows.count, 2)

      keepScreenshot(named: "QA-MAC-001-remediated-attempt-\(attempt)", from: app)
      app.terminate()
    }
  }

  func testCollectionShortWindowSearchAndAccessibilityTwice() throws {
    for attempt in 1...2 {
      let app = launchApp(
        routeURL: "sipped://v1/brand/11111111-1111-4111-8111-111111111111/collection",
        usesUserCreatedBrandFixture: true,
        sessionID: "issue-127-collection-\(attempt)"
      )
      XCTAssertTrue(app.windows["Aurora Energy collection"].waitForExistence(timeout: 8))

      let searchField = focusCollectionSearch(in: app)
      searchField.typeText("   ")
      XCTAssertTrue(app.staticTexts["No collection entries"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.staticTexts["No matching drinks"].exists)

      searchField.typeKey("a", modifierFlags: .command)
      searchField.typeKey(.delete, modifierFlags: [])
      searchField.typeText("     ")
      XCTAssertTrue(app.staticTexts["No collection entries"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.staticTexts["No matching drinks"].exists)

      verifyCollectionFilterActions(in: app)
      resizeMainWindowToShortDesktopSize(in: app)
      openCollectionFilters(in: app)
      let done = assertCollectionFilterActionsAreReachable(in: app)
      keepScreenshot(named: "QA-MAC-002-remediated-attempt-\(attempt)", from: app)
      done.click()

      // The audit handler suppresses unrelated platform diagnostics but records any recurrence of
      // the exact contrast and action targets from QA-MAC-003 and QA-MAC-004.
      var targetIssues: [String] = []
      try app.performAccessibilityAudit(for: [.contrast, .action]) { issue in
        let identifier = issue.element?.identifier ?? ""
        let label = issue.element?.label ?? ""
        let targetsIssue127 = identifier == "brand-scope.switcher"
          || label == "0 tracked • 0 drank"
          || label == "No collection entries"
          || label.hasPrefix("This brand has no installed catalogue")
        if targetsIssue127 {
          targetIssues.append("\(issue.compactDescription): \(label) [\(identifier)]")
        }
        return true
      }
      XCTAssertTrue(targetIssues.isEmpty, targetIssues.joined(separator: "\n"))
      app.terminate()
    }
  }

  func testMonthlyReportIconIsVisibleAndNamedTwice() throws {
    for attempt in 1...2 {
      let app = launchApp(sessionID: "issue-127-monthly-report-\(attempt)")
      let timelineAction = app.buttons["Open timeline"]
      XCTAssertTrue(timelineAction.waitForExistence(timeout: 8))
      timelineAction.click()
      XCTAssertTrue(app.staticTexts["Drink Log"].waitForExistence(timeout: 5))

      let monthlyReport = app.buttons["Monthly report"]
      XCTAssertTrue(monthlyReport.waitForExistence(timeout: 5))
      XCTAssertTrue(monthlyReport.isHittable)
      XCTAssertGreaterThan(monthlyReport.frame.width, 0)
      XCTAssertGreaterThan(monthlyReport.frame.height, 0)
      var monthlyReportContrastIssues: [String] = []
      try app.performAccessibilityAudit(for: .contrast) { issue in
        if issue.element?.label == "Monthly report" {
          monthlyReportContrastIssues.append(issue.compactDescription)
        }
        return true
      }
      XCTAssertTrue(
        monthlyReportContrastIssues.isEmpty,
        monthlyReportContrastIssues.joined(separator: "\n")
      )
      keepScreenshot(named: "QA-MAC-005-remediated-attempt-\(attempt)", from: app)
      app.terminate()
    }
  }

  private func launchApp(
    routeURL: String? = nil,
    usesUserCreatedBrandFixture: Bool = false,
    sessionID: String
  ) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = sessionID
    if let routeURL { app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] = routeURL }
    if usesUserCreatedBrandFixture {
      app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "user-created-brands"
    }
    app.launch()
    // macOS does not consistently expose a SwiftUI root accessibility identifier as an
    // `otherElement`, so the always-present navigation tab bar is the reliable ready signal.
    XCTAssertTrue(app.radioGroups["Navigation Tab Bar"].waitForExistence(timeout: 20))
    return app
  }

  private func focusCollectionSearch(in app: XCUIApplication) -> XCUIElement {
    app.typeKey("f", modifierFlags: .command)
    let searchField = app.searchFields.firstMatch
    XCTAssertTrue(searchField.waitForExistence(timeout: 5))
    searchField.click()
    return searchField
  }

  private func openCollectionFilters(in app: XCUIApplication) {
    let directButton = app.buttons["Filter and sort"]
    if directButton.waitForExistence(timeout: 2) {
      directButton.click()
      return
    }
    let overflow = app.buttons["collection-toolbar.overflow"]
    XCTAssertTrue(overflow.waitForExistence(timeout: 5))
    overflow.click()
    let menuItem = app.menuItems["Filter and sort"]
    XCTAssertTrue(menuItem.waitForExistence(timeout: 5))
    menuItem.click()
  }

  private func verifyCollectionFilterActions(in app: XCUIApplication) {
    // Each attempt first proves the ordinary desktop presentation before repeating at 945 × 650.
    openCollectionFilters(in: app)
    assertCollectionFilterActionsAreReachable(in: app).click()
  }

  @discardableResult
  private func assertCollectionFilterActionsAreReachable(
    in app: XCUIApplication
  ) -> XCUIElement {
    let done = app.buttons["Done"]
    XCTAssertTrue(done.waitForExistence(timeout: 5))
    XCTAssertTrue(done.isHittable)
    XCTAssertTrue(app.buttons["Reset"].exists)
    return done
  }

  private func resizeMainWindowToShortDesktopSize(in app: XCUIApplication) {
    let window = app.windows.firstMatch
    XCTAssertTrue(window.waitForExistence(timeout: 5))
    let startingFrame = window.frame
    let targetSize = CGSize(width: 945, height: 650)
    // Dragging this audit-owned window to the exact reported size exercises the original failure
    // without changing any system display or another audit's app/window state.
    let resizeCorner = window.coordinate(withNormalizedOffset: CGVector(dx: 0.995, dy: 0.995))
    let shortDestination = window.coordinate(
      withNormalizedOffset: CGVector(
        dx: targetSize.width / startingFrame.width,
        dy: targetSize.height / startingFrame.height
      )
    )
    resizeCorner.press(forDuration: 0.2, thenDragTo: shortDestination)
    XCTAssertEqual(window.frame.width, targetSize.width, accuracy: 16)
    XCTAssertEqual(window.frame.height, targetSize.height, accuracy: 16)
  }

  private func waitForWindowCount(_ expectedCount: Int, in app: XCUIApplication) -> Bool {
    let predicate = NSPredicate { _, _ in app.windows.count == expectedCount }
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
    return XCTWaiter.wait(for: [expectation], timeout: 8) == .completed
  }

  private func keepScreenshot(named name: String, from app: XCUIApplication) {
    // Result-bundle attachments keep visual proof inside the issue's dedicated audit evidence.
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
#endif
