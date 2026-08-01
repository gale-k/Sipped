import XCTest

@testable import Sipped

final class UIFormattingConsistencyTests: XCTestCase {
  func testCanDesignPickerUsesReadableCompactColumnCounts() {
    // Default iPhone text keeps three cards, while accessibility sizes deliberately gain wider
    // two-column cards so preset names can wrap without being split into narrow fragments.
    XCTAssertEqual(
      CanDesignPickerLayout.compactColumnCount(isAccessibilitySize: false),
      3
    )
    XCTAssertEqual(
      CanDesignPickerLayout.compactColumnCount(isAccessibilitySize: true),
      2
    )
  }

  func testMissingDataPagesUseDescriptiveHeadingsInsteadOfRepeatingNavigationTitles() {
    // Every destination keeps its concise navigation title but introduces the list with a distinct
    // description, pinning the hierarchy rule applied across the formatting consistency pass.
    let expectedHeadings: [MissingDataCategory: String] = [
      .image: "Missing shelf photos",
      .flavourTags: "Missing flavour tags",
      .rating: "Missing ratings",
      .originMarket: "Missing edition tags",
      .contextTags: "Missing context tags",
      .notes: "Missing notes",
      .story: "Missing can stories",
    ]

    for category in MissingDataCategory.allCases {
      XCTAssertEqual(category.listHeading, expectedHeadings[category])
      XCTAssertNotEqual(category.listHeading, category.title)
    }
  }

  func testFloatingTabBarClearanceIncludesItsFootprintAndBreathingRoom() {
    // Pinning the shared value prevents tab-backed screens from quietly returning to local padding
    // guesses that keep controls scrollable but visibly resting underneath the floating glass.
    XCTAssertEqual(SippedScrollableChrome.floatingTabBarClearance, 96)
  }
}
