#if os(iOS)
import XCTest

final class RatingCalibrationUITests: XCTestCase {
  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  func testPopulatedCalibrationOpensExactBucketRecords() {
    let app = launchCalibrationApp()
    openStats(in: app)

    let entry = app.descendants(matching: .any)["stats.rating-calibration"]
    scrollToElement(entry, in: app)
    entry.tap()

    XCTAssertTrue(app.navigationBars["Rating Calibration"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["Private and descriptive"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Rating distribution"].exists)

    // This deterministic 100-row fixture has finished records in this canonical half-star bucket.
    // Opening it proves the chart remains an exact-record drilldown rather than an aggregate-only UI.
    let bucket = app.buttons["rating-calibration.bucket.1.0"]
    scrollToElement(bucket, in: app)
    bucket.tap()
    XCTAssertTrue(app.navigationBars["1.0 ratings"].waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.buttons.matching(
        NSPredicate(format: "label CONTAINS %@", "Synthetic Performance Drink 00022")
      ).firstMatch.waitForExistence(timeout: 5)
    )
  }

  func testCalibrationPageReflowsAtAccessibilityXXXL() throws {
    let app = launchCalibrationApp(
      additionalArguments: [
        "-UIPreferredContentSizeCategoryName",
        "UICTContentSizeCategoryAccessibilityXXXL",
      ]
    )
    openStats(in: app)

    let entry = app.descendants(matching: .any)["stats.rating-calibration"]
    scrollToElement(entry, in: app)
    entry.tap()

    let page = app.scrollViews["rating-calibration.page"]
    XCTAssertTrue(page.waitForExistence(timeout: 8))
    XCTAssertGreaterThan(page.frame.height, 0)
    XCTAssertGreaterThanOrEqual(page.frame.minX, app.windows.firstMatch.frame.minX)
    XCTAssertLessThanOrEqual(page.frame.maxX, app.windows.firstMatch.frame.maxX)

    var findings: [String] = []
    try app.performAccessibilityAudit(for: [.dynamicType, .textClipped, .hitRegion]) { issue in
      // Shared Stats instrumentation is intentionally tiny and is not visible feature content.
      let identifier = issue.element?.identifier ?? ""
      if !identifier.hasPrefix("stats.") && identifier != "sipped.accessibility.reduce-motion" {
        findings.append("\(issue.compactDescription): \(issue.element?.label ?? "") [\(identifier)]")
      }
      return true
    }
    XCTAssertTrue(findings.isEmpty, findings.joined(separator: "\n"))
  }

  private func launchCalibrationApp(additionalArguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = UUID().uuidString
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "realistic-performance-100"
    app.launchArguments += additionalArguments
    app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
    return app
  }

  private func openStats(in app: XCUIApplication) {
    let tab = app.tabBars.buttons["Stats"]
    XCTAssertTrue(tab.waitForExistence(timeout: 15))
    tab.tap()
    _ = app.navigationBars["Stats"].waitForExistence(timeout: 5)
  }

  private func scrollToElement(_ element: XCUIElement, in app: XCUIApplication) {
    for _ in 0..<16 where !element.isHittable {
      app.swipeUp()
    }
    // Lazy Stats cards can mount between two full-screen swipes at very large text sizes. Search
    // back from the lower boundary so a short card cannot be skipped by the first upward pass.
    for _ in 0..<16 where !element.isHittable {
      app.swipeDown()
    }
    XCTAssertTrue(element.waitForExistence(timeout: 8))
    XCTAssertTrue(element.isHittable)
  }
}
#endif
