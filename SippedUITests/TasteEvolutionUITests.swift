#if os(iOS)
import XCTest

final class TasteEvolutionUITests: XCTestCase {
  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  func testTimelineRangeAndExactPeriodDrilldown() {
    let app = launchApp()
    openEvolution(in: app)

    XCTAssertTrue(app.staticTexts["Private and descriptive"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Date range"].exists)
    XCTAssertTrue(app.staticTexts["Rating timeline"].exists)

    let period = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "taste-evolution.period.")
    ).firstMatch
    scrollToElement(period, in: app)
    period.tap()
    XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
    app.buttons["Close"].tap()

    let range = app.buttons["taste-evolution.range"]
    scrollToElement(range, in: app)
    range.tap()
    app.buttons["1 year"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["taste-evolution.insufficient"]
        .waitForExistence(timeout: 5)
    )
  }

  func testTimelineReflowsAtAccessibilityXXXL() throws {
    let app = launchApp(additionalArguments: [
      "-UIPreferredContentSizeCategoryName",
      "UICTContentSizeCategoryAccessibilityXXXL",
    ])
    openEvolution(in: app)

    let page = app.scrollViews["taste-evolution.page"]
    XCTAssertTrue(page.waitForExistence(timeout: 8))
    XCTAssertGreaterThan(page.frame.height, 0)
    XCTAssertGreaterThanOrEqual(page.frame.minX, app.windows.firstMatch.frame.minX)
    XCTAssertLessThanOrEqual(page.frame.maxX, app.windows.firstMatch.frame.maxX)

    var findings: [String] = []
    try app.performAccessibilityAudit(for: [.dynamicType, .textClipped, .hitRegion]) { issue in
      let identifier = issue.element?.identifier ?? ""
      if !identifier.hasPrefix("stats.") && identifier != "sipped.accessibility.reduce-motion" {
        findings.append("\(issue.compactDescription): \(issue.element?.label ?? "") [\(identifier)]")
      }
      return true
    }
    XCTAssertTrue(findings.isEmpty, findings.joined(separator: "\n"))
  }

  private func launchApp(additionalArguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = UUID().uuidString
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "realistic-performance-100"
    app.launchArguments += additionalArguments
    app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
    return app
  }

  private func openEvolution(in app: XCUIApplication) {
    let stats = app.tabBars.buttons["Stats"]
    XCTAssertTrue(stats.waitForExistence(timeout: 15))
    stats.tap()
    let entry = app.descendants(matching: .any)["stats.taste-evolution"]
    scrollToElement(entry, in: app)
    entry.tap()
    XCTAssertTrue(app.navigationBars["Taste Evolution"].waitForExistence(timeout: 8))
  }

  private func scrollToElement(_ element: XCUIElement, in app: XCUIApplication) {
    for _ in 0..<18 where !element.isHittable { app.swipeUp() }
    // Search back for lazy cards skipped between full-screen swipes at accessibility sizes.
    for _ in 0..<18 where !element.isHittable { app.swipeDown() }
    XCTAssertTrue(element.waitForExistence(timeout: 8))
    XCTAssertTrue(element.isHittable)
  }
}
#endif
