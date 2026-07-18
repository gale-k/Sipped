import XCTest

@testable import Sipped

final class BrandIdentityTests: XCTestCase {
  func testKnownAndUnknownBrandIDsRoundTripAsRawStrings() throws {
    let values = [BrandID.monsterEnergy, .redBull, BrandID(rawValue: "future-brand:Exact Case")]
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    for value in values {
      let data = try encoder.encode(value)
      XCTAssertEqual(try decoder.decode(BrandID.self, from: data), value)
      // A single JSON string keeps the raw-string public contract stable and readable.
      XCTAssertEqual(
        try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) as? String,
        value.rawValue
      )
    }
  }

  func testDrinkKeyKeepsDuplicateLocalIDsDistinctAcrossBrands() {
    let monster = DrinkKey(brandID: .monsterEnergy, catalogueDrinkID: "original")
    let redBull = DrinkKey(brandID: .redBull, catalogueDrinkID: "original")

    XCTAssertNotEqual(monster, redBull)
    XCTAssertEqual(Set([monster, redBull]).count, 2)
  }

  func testBrandScopeRoundTripsEveryExplicitCase() throws {
    let scopes: [BrandScope] = [
      .brand(.redBull),
      .allEnabled,
      .allIncludingDisabled,
    ]
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    for scope in scopes {
      XCTAssertEqual(try decoder.decode(BrandScope.self, from: encoder.encode(scope)), scope)
    }
    XCTAssertFalse(BrandScope.allEnabled.includesDisabledBrands)
    XCTAssertTrue(BrandScope.allIncludingDisabled.includesDisabledBrands)
  }
}

final class CatalogueContractsTests: XCTestCase {
  func testCataloguePackRoundTripContainsFactsButNoUserState() throws {
    let definition = DrinkDefinition(
      id: "original",
      factualName: "Original",
      aliases: ["Original Energy Drink"],
      edition: "Core",
      flavour: "Original",
      availability: .current,
      supportedSizesMillilitres: [250],
      nutrition: [
        VerifiedNutrition(
          sizeMillilitres: 250,
          caffeineMilligrams: 80,
          sugarGrams: 27,
          sourceURL: URL(string: "https://example.com/factual-source"),
          verifiedOn: "2026-07-12"
        )
      ],
      verifiedBarcodes: [
        VerifiedBarcode(
          value: "1234567890123",
          symbology: "EAN-13",
          sizeMillilitres: 250,
          market: "GB",
          verifiedOn: "2026-07-12"
        )
      ],
      visualTokens: DrinkVisualTokens(
        silhouette: "slim-can",
        primaryAccentHex: "#6B7280"
      )
    )
    let pack = CataloguePack(
      schemaVersion: 1,
      packID: "red-bull:gb-current-range",
      brandID: .redBull,
      catalogueVersion: "2026-07-12",
      market: "GB",
      sourceDate: "2026-07-12",
      drinks: [definition]
    )

    let data = try JSONEncoder().encode(pack)
    XCTAssertEqual(try JSONDecoder().decode(CataloguePack.self, from: data), pack)

    let encoded = try XCTUnwrap(String(data: data, encoding: .utf8))
    // Catalogue JSON must never acquire fields belonging to an optional user Can overlay.
    for forbiddenKey in ["status", "rating", "notes", "photoData", "isFavourite", "dateDrank"] {
      XCTAssertFalse(encoded.contains("\"\(forbiddenKey)\""))
    }
  }

  func testCataloguePreservesUnknownBrandIdentity() throws {
    let unknown = BrandID(rawValue: "future-energy")
    let pack = CataloguePack(
      schemaVersion: 1,
      packID: "future-energy:gb",
      brandID: unknown,
      catalogueVersion: "1",
      market: "GB",
      sourceDate: "2026-07-12",
      drinks: []
    )

    XCTAssertEqual(
      try JSONDecoder().decode(CataloguePack.self, from: JSONEncoder().encode(pack)).brandID,
      unknown)
  }
}

@MainActor
final class LegacyBrandCompatibilityTests: XCTestCase {
  func testLegacyCanResolvesToMonsterWithoutInventingCatalogueIdentity() {
    let can = SippedSchemaV1.Can(name: "Legacy record")

    XCTAssertEqual(can.resolvedBrandID, .monsterEnergy)
    XCTAssertNil(can.catalogueDrinkKey)
  }

  func testTagScopeKeepsSpecialTagsGlobal() {
    XCTAssertEqual(
      SippedSchemaV1.Tag(name: "Ultra", kind: .edition).resolvedBrandID,
      .monsterEnergy
    )
    XCTAssertEqual(
      SippedSchemaV1.Tag(name: "Citrus", kind: .flavour).resolvedBrandID,
      .monsterEnergy
    )
    XCTAssertNil(SippedSchemaV1.Tag(name: "Imported", kind: .special).resolvedBrandID)
  }

  func testExpeditionCompatibilityUsesStructuredKeyNotDisplayBrand() {
    let proven = makeItem(key: "monster-energy:ultra-white", displayBrand: "Anything")
    let unproven = makeItem(key: "unknown-brand:drink", displayBrand: "Monster Energy")
    let plainName = makeItem(key: "ultra-white", displayBrand: "Monster Energy")

    XCTAssertEqual(proven.resolvedBrandID, .monsterEnergy)
    XCTAssertNil(unproven.resolvedBrandID)
    XCTAssertNil(plainName.resolvedBrandID)
  }

  func testExpeditionCompatibilityRejectsMalformedMonsterKeys() {
    let malformed = [
      "monster-energy:",
      "monster-energy:x:y",
      "monster-energy:two words",
      "monster-energy: leading",
      "monster-energy:UPPERCASE",
      "monster-energy:-leading-hyphen",
      "monster-energy:trailing-hyphen-",
      "monster-energy:line\nbreak",
    ]

    for key in malformed {
      XCTAssertNil(
        LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: key),
        "Malformed key was treated as proven: \(key.debugDescription)"
      )
    }
    XCTAssertEqual(
      LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: "monster-energy:valid-slug-2"),
      .monsterEnergy
    )
  }

  func testStructuredKeyParserPreservesExplicitUnknownBrandPrefixes() {
    XCTAssertEqual(
      LegacyBrandCompatibility.structurallyEncodedBrandID(
        fromGlobalDrinkKey: "red-bull:original"
      ),
      .redBull
    )
    XCTAssertEqual(
      LegacyBrandCompatibility.structurallyEncodedBrandID(
        fromGlobalDrinkKey: "future-brand:drink-one"
      ),
      BrandID(rawValue: "future-brand")
    )
    XCTAssertNil(
      LegacyBrandCompatibility.structurallyEncodedBrandID(
        fromGlobalDrinkKey: "future brand:drink-one"
      )
    )
    // The V1 migration adapter remains Monster-only even when another key is well formed.
    XCTAssertNil(
      LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: "red-bull:original")
    )
  }

  func testPackRequiresEveryItemToHaveTheSameProvenBrand() {
    let pack = SippedSchemaV1.ExpeditionPack(
      packID: "compatibility",
      packType: .custom,
      title: "Compatibility",
      countryOrRegion: nil,
      lastUpdated: .now,
      sourceNotes: "",
      items: [makeItem(key: "monster-energy:first", displayBrand: "Monster")]
    )
    XCTAssertEqual(pack.resolvedBrandID, .monsterEnergy)

    pack.items.append(makeItem(key: "unknown:second", displayBrand: "Monster"))
    XCTAssertNil(pack.resolvedBrandID)
  }

  private func makeItem(key: String, displayBrand: String) -> SippedSchemaV1.ExpeditionItem {
    SippedSchemaV1.ExpeditionItem(
      itemID: UUID().uuidString,
      globalDrinkKey: key,
      canonicalName: "Fixture",
      brand: displayBrand,
      aliases: [],
      availability: "Current",
      rarity: "Common",
      priority: 1,
      bestStores: [],
      itemNotes: "",
      originalOrder: 0
    )
  }
}
