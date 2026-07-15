import Foundation
import XCTest

@testable import Sipped

final class RedBullCatalogueResourceTests: XCTestCase {
  // Keeping the expected sequence in the test prevents production code and resource data from
  // drifting together while still appearing to satisfy the public stable-ID contract.
  private let expectedIDs = [
    "original",
    "zero",
    "sugarfree",
    "summer-edition",
    "summer-edition-sugarfree",
    "cherry-edition",
    "apple-edition",
    "apple-edition-sugarfree",
    "peach-edition",
    "peach-edition-sugarfree",
    "ice-edition",
    "ice-edition-sugarfree",
    "lilac-edition-sugarfree",
    "pink-edition-sugarfree",
    "blue-edition",
    "blue-edition-sugarfree",
    "red-edition",
    "tropical-edition",
    "coconut-edition",
    "coconut-edition-sugarfree",
    "green-edition",
    "green-edition-sugarfree",
    "apricot-edition",
    "ruby-edition",
    "ruby-edition-sugarfree",
  ]

  func testBundledCatalogueHasExactIdentityOrderAndVerifiedFacts() throws {
    let pack = try RedBullUKCatalogue.load()

    XCTAssertEqual(pack.schemaVersion, 1)
    XCTAssertEqual(pack.packID, "red-bull:gb-current-range")
    XCTAssertEqual(pack.brandID, .redBull)
    XCTAssertEqual(pack.market, "GB")
    XCTAssertEqual(pack.sourceDate, "2026-07-12")
    XCTAssertEqual(pack.catalogueVersion, "2026-07-12")
    XCTAssertEqual(pack.drinks.map(\.id), expectedIDs)

    for drink in pack.drinks {
      XCTAssertTrue(drink.verifiedBarcodes.isEmpty, "Unexpected barcode on \(drink.id)")
      XCTAssertEqual(drink.visualTokens.silhouette, "slim-can")
      XCTAssertTrue(isValidAccent(drink.visualTokens.primaryAccentHex))
      if let secondaryAccent = drink.visualTokens.secondaryAccentHex {
        XCTAssertTrue(isValidAccent(secondaryAccent))
      }

      let nutrition = try XCTUnwrap(drink.nutrition.first, "Missing nutrition for \(drink.id)")
      XCTAssertEqual(drink.nutrition.count, 1)
      XCTAssertEqual(nutrition.sizeMillilitres, 250)
      XCTAssertEqual(nutrition.caffeineMilligrams, 80)
      XCTAssertEqual(nutrition.verifiedOn, "2026-07-12")
      let sourceHost = try XCTUnwrap(nutrition.sourceURL?.host?.lowercased())
      // A suffix boundary accepts official regional subdomains without accepting lookalike hosts.
      XCTAssertTrue(sourceHost == "redbull.com" || sourceHost.hasSuffix(".redbull.com"))
    }

    let redEdition = try drink("red-edition", in: pack)
    XCTAssertTrue(redEdition.supportedSizesMillilitres.isEmpty)
    XCTAssertEqual(try XCTUnwrap(redEdition.nutrition.first).sizeMillilitres, 250)
  }

  func testBundledCataloguePreservesSourceAmbiguitiesAsDocumentedFactsAndAliases() throws {
    let pack = try RedBullUKCatalogue.load()

    let pink = try drink("pink-edition-sugarfree", in: pack)
    XCTAssertEqual(pink.flavour, "Wild Berries")
    XCTAssertTrue(pink.aliases.contains("Forest Fruits"))

    let green = try drink("green-edition", in: pack)
    XCTAssertEqual(green.flavour, "Curuba Elderflower")
    XCTAssertTrue(green.aliases.contains("Curuba-Elderflower"))
    XCTAssertEqual(
      try drink("green-edition-sugarfree", in: pack).flavour,
      "Curuba-Elderflower"
    )

    let coconut = try drink("coconut-edition", in: pack)
    XCTAssertEqual(coconut.flavour, "Coconut and Berry")
    XCTAssertTrue(coconut.aliases.contains("Coconut & Berry"))

    let apricot = try drink("apricot-edition", in: pack)
    XCTAssertEqual(apricot.flavour, "Apricot Strawberry")
    XCTAssertTrue(apricot.aliases.contains("Apricot-Strawberry"))

    let appleSugarfree = try drink("apple-edition-sugarfree", in: pack)
    XCTAssertFalse(([appleSugarfree.factualName] + appleSugarfree.aliases).contains {
      $0.localizedCaseInsensitiveContains("Winter")
    })
    XCTAssertEqual(try drink("ice-edition", in: pack).flavour, "Iced Vanilla Berry")
  }

  func testRawCatalogueOmitsSugarForTwelveDefinitionsAndContainsNoUserOrArtworkKeys() throws {
    let data = try resourceData(
      named: "red-bull-gb-current-range",
      subdirectory: "Catalogues"
    )
    let root = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    let drinks = try XCTUnwrap(root["drinks"] as? [[String: Any]])

    var omittedSugarCount = 0
    var verifiedSugarCount = 0
    for drink in drinks {
      let nutritionRows = try XCTUnwrap(drink["nutrition"] as? [[String: Any]])
      let nutrition = try XCTUnwrap(nutritionRows.first)
      if let sugar = nutrition["sugarGrams"] as? NSNumber {
        XCTAssertEqual(sugar.doubleValue, 27)
        verifiedSugarCount += 1
      } else {
        XCTAssertNil(nutrition["sugarGrams"])
        omittedSugarCount += 1
      }
    }
    XCTAssertEqual(omittedSugarCount, 12)
    XCTAssertEqual(verifiedSugarCount, 13)

    let forbiddenCatalogueKeys: Set<String> = [
      "status", "rating", "ratings", "notes", "photodata", "photo", "photourl",
      "image", "imageurl", "remoteimage", "remoteimageurl", "logo", "logourl",
      "isfavourite", "dateadded", "datebought", "datedrank", "datewishlisted",
      "marketing", "marketingcopy",
    ]
    XCTAssertTrue(allKeys(in: root).isDisjoint(with: forbiddenCatalogueKeys))
  }

  func testBundledChecklistMatchesCatalogueIdentityAndContainsNoStoreRecommendations() throws {
    let catalogue = try RedBullUKCatalogue.load()
    let analysis = try BundledRedBullExpeditionPackLoader.load()
    let document = analysis.document

    XCTAssertEqual(document.schemaVersion, 2)
    XCTAssertEqual(document.brandID, .redBull)
    XCTAssertEqual(document.packID, "red-bull:uk-current-range")
    XCTAssertEqual(document.packType, .country)
    XCTAssertEqual(document.countryOrRegion, "United Kingdom")
    XCTAssertEqual(document.lastUpdated, "2026-07-12")
    XCTAssertTrue(document.sourceNotes.contains("Sipped-owned checklist"))
    XCTAssertTrue(document.sourceNotes.contains("not an official Red Bull expedition"))
    XCTAssertEqual(document.items.map(\.itemID), expectedIDs)
    XCTAssertEqual(document.items.map(\.itemID), catalogue.drinks.map(\.id))
    XCTAssertEqual(
      document.items.map(\.globalDrinkKey),
      expectedIDs.map { "red-bull:\($0)" }
    )
    XCTAssertTrue(document.items.allSatisfy { $0.bestStores.isEmpty })

    let data = try resourceData(
      named: "red-bull-uk-current-range",
      subdirectory: "Expeditions"
    )
    let root = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    // Expedition schema v2 requires an item `notes` field, so this list targets user-state and
    // copied-artwork fields while allowing that neutral factual compatibility field.
    let forbiddenChecklistKeys: Set<String> = [
      "status", "rating", "ratings", "photodata", "photo", "photourl", "image",
      "imageurl", "remoteimage", "remoteimageurl", "logo", "logourl", "isfavourite",
      "dateadded", "datebought", "datedrank", "datewishlisted", "marketing", "marketingcopy",
    ]
    XCTAssertTrue(allKeys(in: root).isDisjoint(with: forbiddenChecklistKeys))
  }

  func testCatalogueContractRejectsCorrectIDsInWrongOrder() throws {
    let pack = try RedBullUKCatalogue.load()
    var reorderedDrinks = pack.drinks
    reorderedDrinks.swapAt(0, 1)
    let reorderedPack = CataloguePack(
      schemaVersion: pack.schemaVersion,
      packID: pack.packID,
      brandID: pack.brandID,
      catalogueVersion: pack.catalogueVersion,
      market: pack.market,
      sourceDate: pack.sourceDate,
      drinks: reorderedDrinks
    )

    XCTAssertThrowsError(try RedBullUKCatalogue.validate(reorderedPack)) { error in
      XCTAssertEqual(error as? RedBullCatalogueContractError, .unexpectedDrinkIDs)
    }

    let wrongBrand = CataloguePack(
      schemaVersion: pack.schemaVersion,
      packID: "monster-energy:gb-current-range",
      brandID: .monsterEnergy,
      catalogueVersion: pack.catalogueVersion,
      market: pack.market,
      sourceDate: pack.sourceDate,
      drinks: pack.drinks
    )
    XCTAssertThrowsError(try RedBullUKCatalogue.validate(wrongBrand)) { error in
      XCTAssertEqual(
        error as? CataloguePackValidationError,
        .brandMismatch(expected: .redBull, actual: .monsterEnergy)
      )
    }
  }

  func testChecklistLoaderRejectsAKeyFromAnotherBrand() throws {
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

    let originalRoot = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    var incompleteItems = try XCTUnwrap(originalRoot["items"] as? [[String: Any]])
    incompleteItems.removeLast()
    root["items"] = incompleteItems
    let incompleteData = try JSONSerialization.data(withJSONObject: root)
    XCTAssertThrowsError(try BundledRedBullExpeditionPackLoader.decode(data: incompleteData)) {
      error in
      XCTAssertEqual(error as? BundledExpeditionPackLoaderError, .unexpectedItemIDs)
    }
  }

  private func drink(_ id: String, in pack: CataloguePack) throws -> DrinkDefinition {
    try XCTUnwrap(pack.drinks.first { $0.id == id })
  }

  private func isValidAccent(_ value: String) -> Bool {
    value.range(of: #"^#[0-9A-Fa-f]{6}$"#, options: .regularExpression) != nil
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
