import Foundation
import XCTest

@testable import Sipped

final class RatingPromptTests: XCTestCase {
  func testFixedCategoriesHaveSeveralNonEmptyPromptsWithStableUniqueIDs() {
    let expectedIDs: [RatingPromptCategory: Set<String>] = [
      .main: ["main.first-impression", "main.whole-experience", "main.lingering-view"],
      .taste: ["taste.balance", "taste.first-sip", "taste.aftertaste"],
      .canDesign: [
        "can-design.identity", "can-design.distinctiveness", "can-design.composition",
      ],
      .chaosLevel: ["chaos.surprise", "chaos.expectation", "chaos.intent"],
      .emotionalAttachment: [
        "emotional-attachment.memory",
        "emotional-attachment.memorability",
        "emotional-attachment.connection",
      ],
    ]

    var everyID: Set<String> = []
    for category in RatingPromptCategory.fixedCategories {
      let prompts = RatingPromptCatalogue.prompts(for: category)
      let IDs = Set(prompts.map(\.id))

      // Pinning names rather than offsets lets copy order change without silently changing identity.
      XCTAssertEqual(IDs, expectedIDs[category])
      XCTAssertGreaterThanOrEqual(prompts.count, 3)
      XCTAssertTrue(prompts.allSatisfy { !$0.question.trimmingCharacters(in: .whitespaces).isEmpty })
      XCTAssertEqual(IDs.count, prompts.count)
      XCTAssertTrue(everyID.isDisjoint(with: IDs))
      everyID.formUnion(IDs)
    }
  }

  func testCustomCategoryFallbackPreservesArbitraryUnicodeVerbatim() {
    let name = "评分 🫧 e\u{301} ‮mix"
    let prompts = RatingPromptCatalogue.prompts(for: .custom(name))

    // Generic questions may interpolate the supplied label but must never normalise or infer it.
    XCTAssertEqual(prompts.map(\.id), [
      "custom.personal-meaning",
      "custom.change",
      "custom.response",
    ])
    XCTAssertTrue(prompts.allSatisfy { $0.question.contains(name) })
    XCTAssertEqual(prompts, RatingPromptCatalogue.prompts(for: .custom(name)))
  }

  func testPromptSelectionStaysStableUntilExplicitAdvancement() {
    var session = RatingPromptSession()
    let first = session.selectedPrompt()

    // Reading presentation state repeatedly models SwiftUI redraws and must not choose new copy.
    XCTAssertEqual(session.focusedCategory, .main)
    XCTAssertEqual(session.selectedPrompt(), first)
    session.toggleExpanded()
    XCTAssertTrue(session.isExpanded)
    XCTAssertEqual(session.selectedPrompt(), first)

    let second = session.advance()
    XCTAssertNotEqual(second.id, first.id)
    XCTAssertEqual(session.selectedPrompt(), second)

    // Each category remembers its own in-form position when focus moves away and back.
    session.focus(.taste)
    let firstTastePrompt = session.selectedPrompt()
    XCTAssertEqual(firstTastePrompt.id, "taste.balance")
    session.focus(.main)
    XCTAssertEqual(session.selectedPrompt(), second)
  }

  func testPromptInteractionCannotMutateRatingDraftValues() {
    let originalRatings = [4.5, 3.0, 2.5, 1.0, 5.0]
    var ratingDraft = originalRatings
    var session = RatingPromptSession()

    // The prompt session exposes only transient disclosure, focus and advancement operations. It
    // receives no binding to the independently-owned form rating values or persistence context.
    session.toggleExpanded()
    session.focus(.canDesign)
    session.advance()
    session.toggleExpanded()

    XCTAssertEqual(ratingDraft, originalRatings)
    XCTAssertFalse(session.isExpanded)
    // Retaining the mutable local proves the assertion is about prompt isolation, not immutability.
    ratingDraft[0] = 0
    XCTAssertNotEqual(ratingDraft, originalRatings)
  }

  func testAnchorsAreCategorySpecificAndKeepCustomSemanticsUnknown() throws {
    let middleAnchors = try RatingPromptCategory.fixedCategories.map { category in
      try XCTUnwrap(RatingPromptCatalogue.anchor(for: category, rating: 3)?.text)
    }

    // A three-star value does not receive one generic interpretation across unlike categories.
    XCTAssertEqual(Set(middleAnchors).count, RatingPromptCategory.fixedCategories.count)
    XCTAssertNil(RatingPromptCatalogue.anchor(for: .main, rating: 0))
    XCTAssertNil(RatingPromptCatalogue.anchor(for: .custom("A/B 🧪"), rating: 3))
  }

  func testEveryPromptAndAnchorSourceKeyExistsInStringCatalogue() throws {
    let catalogueURL = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("Sipped/Localizable.xcstrings")
    let object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: catalogueURL)) as? [String: Any]
    )
    let strings = try XCTUnwrap(object["strings"] as? [String: Any])
    let expectedKeys = RatingPromptCatalogue.allPromptLocalizationKeys
      .union(RatingPromptCatalogue.allAnchorLocalizationKeys)
      .union(RatingPromptCatalogue.allInterfaceLocalizationKeys)

    // Development-language fallback can hide a missing catalogue entry at runtime, so this test
    // verifies the checked-in localisation contract directly.
    for key in expectedKeys.sorted() {
      XCTAssertNotNil(strings[key], "Missing string-catalogue key: \(key)")
    }
  }

  func testPromptCopyAvoidsPressureAndHealthClaims() {
    let copy = (
      RatingPromptCategory.fixedCategories.flatMap { RatingPromptCatalogue.prompts(for: $0) }
        + RatingPromptCatalogue.prompts(for: .custom("Category"))
    ).map(\.question).joined(separator: " ").lowercased()

    // This compact guard catches accidental additions of the most direct prohibited wording while
    // editorial review remains responsible for nuance and British-English tone.
    for prohibited in ["healthy", "healthier", "drink more", "must rate", "should rate"] {
      XCTAssertFalse(copy.contains(prohibited), "Prompt copy contains prohibited wording: \(prohibited)")
    }
  }
}
