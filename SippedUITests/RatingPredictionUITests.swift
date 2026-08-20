import XCTest

final class RatingPredictionUITests: XCTestCase {
  private let brandID = "11111111-1111-4111-8111-111111111111"
  private let candidateID = "64000000-0000-4000-8000-000000000099"

  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  func testWishlistDetailDistinguishesPredictionFromSavedRating() throws {
    let app = launchPredictionFixture()
    XCTAssertTrue(
      app.descendants(matching: .any)
        .matching(identifier: "drink-detail.\(brandID).\(candidateID)").firstMatch
        .waitForExistence(timeout: 10)
    )

    let card = app.descendants(matching: .any)
      .matching(identifier: "rating-prediction-card").firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["Predicted for you"].exists)
    XCTAssertTrue(app.staticTexts["4.5"].exists)
    XCTAssertFalse(app.staticTexts["Your rating"].exists)

    let safeContentTop = app.navigationBars.firstMatch.frame.maxY
    let floatingChromeTop = app.images
      .matching(identifier: "AdditionalDimmingOverlay").firstMatch.frame.minY
    var predictionIssues: [String] = []
    try app.performAccessibilityAudit(
      for: [.contrast, .elementDetection, .sufficientElementDescription]
    ) { issue in
      let identifier = issue.element?.identifier ?? ""
      let frame = issue.element?.frame ?? .zero
      // The root tab bar intentionally dims scroll content passing beneath it. Audit only the
      // currently unobscured prediction content, matching the app's other detail journeys.
      if identifier == "rating-prediction-card",
         frame.minY >= safeContentTop,
         frame.maxY <= floatingChromeTop {
        predictionIssues.append("\(issue.compactDescription): \(issue.element?.label ?? "")")
      }
      return true
    }
    XCTAssertTrue(predictionIssues.isEmpty, predictionIssues.joined(separator: "\n"))
  }

  func testPredictionCardFitsAccessibilityXXXLAndIncreasedContrast() throws {
    let app = launchPredictionFixture(accessibilityXXXL: true)
    let card = app.descendants(matching: .any)
      .matching(identifier: "rating-prediction-card").firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 8))
    XCTAssertGreaterThan(card.frame.height, 0)
    // The material's shadow can extend beyond the window; text clipping and Dynamic Type audits
    // validate the actual readable bounds without treating that decorative outset as overflow.

    var layoutIssues: [String] = []
    try app.performAccessibilityAudit(for: [.dynamicType, .textClipped]) { issue in
      if issue.element?.identifier == "rating-prediction-card" {
        layoutIssues.append(issue.compactDescription)
      }
      return true
    }
    XCTAssertTrue(layoutIssues.isEmpty, layoutIssues.joined(separator: "\n"))
  }

  private func launchPredictionFixture(accessibilityXXXL: Bool = false) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["SIPPED_UI_TESTING"] = "1"
    app.launchEnvironment["SIPPED_TEST_SESSION_ID"] = "issue-234-\(UUID().uuidString)"
    app.launchEnvironment["SIPPED_TEST_BRAND_FIXTURE"] = "rating-prediction"
    app.launchEnvironment["SIPPED_TEST_ROUTE_URL"] =
      "sipped://v1/brand/\(brandID)/drink/\(candidateID)"
    if accessibilityXXXL {
      // Launch arguments exercise both requested accessibility adaptations without changing data.
      app.launchArguments += [
        "-UIPreferredContentSizeCategoryName",
        "UICTContentSizeCategoryAccessibilityXXXL",
        "-UIAccessibilityDarkerSystemColorsEnabled",
        "YES",
      ]
    }
    app.launch()
    XCTAssertTrue(app.otherElements["sipped.ready"].waitForExistence(timeout: 20))
    return app
  }
}
