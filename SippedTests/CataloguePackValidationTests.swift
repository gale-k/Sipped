import XCTest

@testable import Sipped

final class CataloguePackValidationTests: XCTestCase {
  func testValidPackDecodesAndValidatesAgainstExpectedDefinition() throws {
    let definition = bundledDefinition()
    let pack = makePack()
    let data = try JSONEncoder().encode(pack)

    XCTAssertEqual(
      try CataloguePackLoader.decode(data: data, expectedDefinition: definition),
      pack
    )
  }

  func testStructurallyValidUnknownBrandPackPreservesItsIdentity() throws {
    let unknownID = BrandID(rawValue: "future-energy")
    let pack = makePack(
      brandID: unknownID,
      packID: "future-energy:gb-current-range"
    )

    XCTAssertEqual(try CataloguePackValidator.validate(pack).brandID, unknownID)
    XCTAssertFalse(BrandRegistry.supported.resolve(unknownID).isKnown)
  }

  func testExpectedDefinitionRejectsBrandAndPackIdentityMismatches() throws {
    let definition = bundledDefinition()
    let wrongBrand = makePack(
      brandID: .monsterEnergy,
      packID: "monster-energy:gb-current-range"
    )
    XCTAssertThrowsError(
      try CataloguePackValidator.validate(wrongBrand, expectedDefinition: definition)
    ) { error in
      XCTAssertEqual(
        error as? CataloguePackValidationError,
        .brandMismatch(expected: definition.id, actual: .monsterEnergy)
      )
    }

    let wrongPack = makePack(packID: "future-energy:different-pack")
    XCTAssertThrowsError(
      try CataloguePackValidator.validate(wrongPack, expectedDefinition: definition)
    ) { error in
      XCTAssertEqual(
        error as? CataloguePackValidationError,
        .packMismatch(
          expected: "future-energy:gb-current-range",
          actual: "future-energy:different-pack"
        )
      )
    }
  }

  func testValidationReportsDuplicateDrinksAliasesBarcodesAndInvalidNutrition() {
    let sharedBarcode = VerifiedBarcode(
      value: "1234567890123",
      symbology: "EAN-13",
      sizeMillilitres: 250,
      market: "GB",
      verifiedOn: "2026-07-12"
    )
    let first = makeDrink(id: "duplicate", name: "Shared name", barcodes: [sharedBarcode])
    let second = DrinkDefinition(
      id: "duplicate",
      factualName: "Second",
      aliases: ["Shared name"],
      availability: .current,
      supportedSizesMillilitres: [250, 250],
      nutrition: [
        VerifiedNutrition(
          sizeMillilitres: 355,
          caffeineMilligrams: -1,
          sugarGrams: -.infinity,
          verifiedOn: "not-a-date"
        )
      ],
      verifiedBarcodes: [sharedBarcode],
      visualTokens: DrinkVisualTokens(
        silhouette: "Invalid token",
        primaryAccentHex: "red"
      )
    )
    let pack = CataloguePack(
      schemaVersion: 2,
      packID: "wrong-pack",
      brandID: .redBull,
      catalogueVersion: "",
      market: "gb",
      sourceDate: "2026-02-31",
      drinks: [first, second]
    )

    XCTAssertThrowsError(try CataloguePackValidator.validate(pack)) { error in
      guard case .invalid(let issues) = error as? CataloguePackValidationError else {
        return XCTFail("Expected validation issues, got \(error)")
      }
      let paths = Set(issues.map(\.path))
      XCTAssertTrue(paths.contains("schemaVersion"))
      XCTAssertTrue(paths.contains("packID"))
      XCTAssertTrue(paths.contains("catalogueVersion"))
      XCTAssertTrue(paths.contains("market"))
      XCTAssertTrue(paths.contains("sourceDate"))
      XCTAssertTrue(paths.contains("drinks[1].id"))
      XCTAssertTrue(paths.contains("drinks[1].aliases"))
      XCTAssertTrue(paths.contains("drinks[1].supportedSizesMillilitres"))
      XCTAssertTrue(paths.contains("drinks[1].nutrition[0]"))
      XCTAssertTrue(paths.contains("drinks[1].visualTokens"))
      XCTAssertTrue(paths.contains("drinks[1].verifiedBarcodes[0]"))
    }
  }

  func testCatalogueValidatesFormatLengthAndCheckDigit() throws {
    // Known symbology is mandatory for catalogue facts, including otherwise ambiguous eight digits.
    for (value, format) in [("012345678905", "UPC-A"), ("0012345678905", "EAN-13"),
      ("01234565", "UPC-E"), ("01234565", "EAN-8"), ("10123456789057", "GTIN-14")]
    {
      let barcode = VerifiedBarcode(value: value, symbology: format, market: "GB", verifiedOn: "2026-10-04")
      let pack = makePack(drinks: [makeDrink(id: "drink", name: "Drink", barcodes: [barcode])])
      XCTAssertEqual(try CataloguePackValidator.validate(pack), pack)
    }
    for (value, format) in [("0012345678904", "EAN-13"), ("012345678905", "EAN-8"),
      ("0123-45678905", "UPC-A"), ("012345678905", "QR"), ("123456", "UPC-E"),
      // Check the catalogue boundary itself so broad edge trimming cannot bypass the parser.
      ("\u{200B}012345678905", "UPC-A"), ("012345678905\u{200B}", "UPC-A")]
    {
      let barcode = VerifiedBarcode(value: value, symbology: format, market: "GB", verifiedOn: "2026-10-04")
      XCTAssertThrowsError(try CataloguePackValidator.validate(
        makePack(drinks: [makeDrink(id: "drink", name: "Drink", barcodes: [barcode])])
      ), "\(format): \(value)")
    }
  }

  func testEquivalentCatalogueOwnersConflictButDifferentEightDigitFormatsDoNot() throws {
    func barcode(_ value: String, _ format: String) -> VerifiedBarcode {
      VerifiedBarcode(value: value, symbology: format, market: "GB", verifiedOn: "2026-10-04")
    }
    let duplicate = makePack(drinks: [
      makeDrink(id: "first", name: "First", barcodes: [barcode("012345678905", "UPC-A")]),
      makeDrink(id: "second", name: "Second", barcodes: [barcode("0012345678905", "EAN-13")]),
    ])
    XCTAssertThrowsError(try CataloguePackValidator.validate(duplicate)) { error in
      guard case .invalid(let issues) = error as? CataloguePackValidationError else {
        return XCTFail("Expected catalogue validation issues")
      }
      XCTAssertTrue(issues.contains { $0.path == "drinks[1].verifiedBarcodes[0]" && $0.message.contains("conflicts") })
    }
    let distinct = makePack(drinks: [
      makeDrink(id: "ean", name: "EAN", barcodes: [barcode("01234565", "EAN-8")]),
      makeDrink(id: "upc", name: "UPC", barcodes: [barcode("01234565", "UPC-E")]),
    ])
    XCTAssertEqual(try CataloguePackValidator.validate(distinct), distinct)
  }

  func testValidationRejectsEmptyCatalogueAndMissingNutrition() {
    let empty = CataloguePack(
      schemaVersion: 1,
      packID: "red-bull:empty",
      brandID: .redBull,
      catalogueVersion: "1",
      market: "GB",
      sourceDate: "2026-07-12",
      drinks: []
    )
    XCTAssertThrowsError(try CataloguePackValidator.validate(empty)) { error in
      guard case .invalid(let issues) = error as? CataloguePackValidationError else {
        return XCTFail("Expected validation issues")
      }
      XCTAssertTrue(issues.contains { $0.path == "drinks" })
    }

    let noNutrition = makePack(drinks: [
      DrinkDefinition(
        id: "original",
        factualName: "Original",
        availability: .current,
        supportedSizesMillilitres: [250],
        nutrition: [],
        visualTokens: validVisualTokens
      )
    ])
    XCTAssertThrowsError(try CataloguePackValidator.validate(noNutrition)) { error in
      guard case .invalid(let issues) = error as? CataloguePackValidationError else {
        return XCTFail("Expected validation issues")
      }
      XCTAssertTrue(issues.contains { $0.path == "drinks[0].nutrition" })
    }
  }

  func testLoaderReportsMalformedJSONUnknownBrandAndUserManagedBrand() {
    XCTAssertThrowsError(try CataloguePackLoader.decode(data: Data("not json".utf8))) { error in
      guard case .invalidJSON = error as? CataloguePackLoaderError else {
        return XCTFail("Expected invalid JSON, got \(error)")
      }
    }

    let unknown = BrandID(rawValue: "future-energy")
    XCTAssertThrowsError(
      try CataloguePackLoader.loadBundledCatalogue(for: unknown)
    ) { error in
      XCTAssertEqual(error as? CataloguePackLoaderError, .unknownBrand(unknown))
    }

    XCTAssertThrowsError(
      try CataloguePackLoader.loadBundledCatalogue(for: .redBull)
    ) { error in
      XCTAssertEqual(error as? CataloguePackLoaderError, .unknownBrand(.redBull))
    }
  }

  private var validVisualTokens: DrinkVisualTokens {
    DrinkVisualTokens(
      silhouette: "slim-can",
      primaryAccentHex: "#5577B8",
      secondaryAccentHex: "#D6E4FF"
    )
  }

  private func makePack(
    brandID: BrandID = BrandID(rawValue: "future-energy"),
    packID: String = "future-energy:gb-current-range",
    drinks: [DrinkDefinition]? = nil
  ) -> CataloguePack {
    CataloguePack(
      schemaVersion: 1,
      packID: packID,
      brandID: brandID,
      catalogueVersion: "2026-07-12",
      market: "GB",
      sourceDate: "2026-07-12",
      drinks: drinks ?? [makeDrink(id: "original", name: "Original")]
    )
  }

  // Generic catalogue validation remains covered with a synthetic bundled brand now that both
  // supported brands are intentionally user-managed.
  private func bundledDefinition() -> BrandDefinition {
    BrandDefinition(
      id: BrandID(rawValue: "future-energy"),
      displayName: "Future Energy",
      defaultOrder: 99,
      readiness: .fullySupported,
      catalogueAvailability: .bundled,
      cataloguePackID: "future-energy:gb-current-range",
      capabilities: [.bundledCatalogue],
      themeRecommendations: BrandThemeRecommendations(
        availableThemeIDs: [.classic],
        recommendedThemeID: .classic
      ),
      fallbackVisual: .unknown
    )
  }

  private func makeDrink(
    id: String,
    name: String,
    barcodes: [VerifiedBarcode] = []
  ) -> DrinkDefinition {
    DrinkDefinition(
      id: id,
      factualName: name,
      aliases: ["\(name) Energy Drink"],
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
      verifiedBarcodes: barcodes,
      visualTokens: validVisualTokens
    )
  }
}
