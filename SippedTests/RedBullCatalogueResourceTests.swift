import Foundation
import XCTest

@testable import Sipped

// Red Bull drinks are user-managed, but the optional Sipped-owned UK checklist remains a bundled
// expedition. These tests keep that resource's stable identity independent from catalogue data.
final class RedBullExpeditionResourceTests: XCTestCase {
  func testNoBundledRedBullCatalogueResourceShips() {
    XCTAssertNil(
      Bundle.main.url(
        forResource: "red-bull-gb-current-range",
        withExtension: "json",
        subdirectory: "Catalogues"
      ) ?? Bundle.main.url(forResource: "red-bull-gb-current-range", withExtension: "json")
    )
  }

  func testBundledChecklistHasExactIdentityOrderAndNoStoreRecommendations() throws {
    let analysis = try BundledRedBullExpeditionPackLoader.load()
    let document = analysis.document

    XCTAssertEqual(document.schemaVersion, 2)
    XCTAssertEqual(document.brandID, .redBull)
    XCTAssertEqual(document.packID, "red-bull:uk-current-range")
    XCTAssertEqual(document.packType, .country)
    XCTAssertEqual(document.countryOrRegion, "United Kingdom")
    // The release gate refreshes this evidence date against the primary UK product index. Keeping
    // it explicit prevents a checklist content change from masquerading as an undated snapshot.
    XCTAssertEqual(document.lastUpdated, "2026-07-18")
    XCTAssertTrue(document.sourceNotes.contains("Sipped-owned checklist"))
    XCTAssertTrue(document.sourceNotes.contains("not an official Red Bull expedition"))
    XCTAssertEqual(document.items.map(\.itemID), BundledRedBullExpeditionPackLoader.expectedItemIDs)
    XCTAssertEqual(
      document.items.map(\.globalDrinkKey),
      BundledRedBullExpeditionPackLoader.expectedItemIDs.map { "red-bull:\($0)" }
    )
    XCTAssertTrue(document.items.allSatisfy { $0.bestStores.isEmpty })
  }

  func testRawChecklistContainsNoUserStateArtworkOrMarketingKeys() throws {
    let data = try resourceData(
      named: "red-bull-uk-current-range",
      subdirectory: "Expeditions"
    )
    let root = try JSONSerialization.jsonObject(with: data)
    // Expedition schema v2 requires an item `notes` field, so this list targets user-owned state
    // and copied-artwork fields while allowing that neutral factual compatibility field.
    let forbiddenChecklistKeys: Set<String> = [
      "status", "rating", "ratings", "photodata", "photo", "photourl", "image",
      "imageurl", "remoteimage", "remoteimageurl", "logo", "logourl", "isfavourite",
      "dateadded", "datebought", "datedrank", "datewishlisted", "marketing", "marketingcopy",
    ]

    XCTAssertTrue(allKeys(in: root).isDisjoint(with: forbiddenChecklistKeys))
  }

  func testChecklistLoaderRejectsAKeyFromAnotherBrandOrMissingItem() throws {
    let data = try resourceData(
      named: "red-bull-uk-current-range",
      subdirectory: "Expeditions"
    )
    var root = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    var items = try XCTUnwrap(root["items"] as? [[String: Any]])
    items[0]["globalDrinkKey"] = "monster-energy:original"
    root["items"] = items
    let malformedData = try JSONSerialization.data(withJSONObject: root)

    XCTAssertThrowsError(try BundledRedBullExpeditionPackLoader.decode(data: malformedData)) {
      error in
      XCTAssertTrue(error.localizedDescription.contains("belongs to a different brand"))
    }

    var incompleteRoot = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    var incompleteItems = try XCTUnwrap(incompleteRoot["items"] as? [[String: Any]])
    incompleteItems.removeLast()
    incompleteRoot["items"] = incompleteItems
    let incompleteData = try JSONSerialization.data(withJSONObject: incompleteRoot)
    XCTAssertThrowsError(try BundledRedBullExpeditionPackLoader.decode(data: incompleteData)) {
      error in
      XCTAssertEqual(error as? BundledExpeditionPackLoaderError, .unexpectedItemIDs)
    }
  }

  private func resourceData(named name: String, subdirectory: String) throws -> Data {
    let url = try XCTUnwrap(
      Bundle.main.url(forResource: name, withExtension: "json", subdirectory: subdirectory)
        ?? Bundle.main.url(forResource: name, withExtension: "json")
    )
    return try Data(contentsOf: url)
  }

  private func allKeys(in value: Any) -> Set<String> {
    if let dictionary = value as? [String: Any] {
      // Recursive key inspection catches forbidden state even if a future schema nests it.
      return dictionary.reduce(into: Set(dictionary.keys.map { $0.lowercased() })) {
        result, element in
        result.formUnion(allKeys(in: element.value))
      }
    }
    if let array = value as? [Any] {
      return array.reduce(into: Set<String>()) { result, element in
        result.formUnion(allKeys(in: element))
      }
    }
    return []
  }
}
