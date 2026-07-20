import XCTest

@testable import Sipped

final class BrandRegistryTests: XCTestCase {
  func testRuntimeRegistryContainsNoBuiltInBrands() {
    XCTAssertTrue(BrandRegistry.supported.allBrands.isEmpty)
    XCTAssertTrue(BrandRegistry.supported.selectableBrands.isEmpty)
  }

  func testLegacyRegistryContainsOnlyCompatibilityBrandsInHistoricalOrder() throws {
    let registry = BrandRegistry.legacyCompatibility

    XCTAssertEqual(registry.allBrands.map(\.id), [.monsterEnergy, .redBull])
    XCTAssertEqual(registry.allBrands.map(\.defaultOrder), [0, 1])
    XCTAssertEqual(registry.definition(for: .monsterEnergy)?.displayName, "Monster Energy")
    XCTAssertEqual(registry.definition(for: .redBull)?.displayName, "Red Bull")
  }

  func testLookupSupportsStableIDsNamesAliasesAndSearch() {
    let registry = BrandRegistry.legacyCompatibility

    XCTAssertEqual(registry.definition(matchingNameOrAlias: " monster ")?.id, .monsterEnergy)
    XCTAssertEqual(registry.definition(matchingNameOrAlias: "MONSTER-ENERGY")?.id, .monsterEnergy)
    XCTAssertEqual(registry.definition(matchingNameOrAlias: "redbull")?.id, .redBull)
    XCTAssertEqual(registry.search("bull").map(\.id), [.redBull])
    XCTAssertEqual(registry.search("").map(\.id), [.monsterEnergy, .redBull])
  }

  func testCapabilitiesDoNotDependOnDisplayNames() throws {
    let registry = BrandRegistry.legacyCompatibility
    let monster = try XCTUnwrap(registry.definition(for: .monsterEnergy))
    let redBull = try XCTUnwrap(registry.definition(for: .redBull))

    XCTAssertTrue(monster.supports(.customDrinks))
    XCTAssertTrue(monster.supports(.expeditions))
    XCTAssertFalse(monster.supports(.bundledCatalogue))
    XCTAssertFalse(registry.supports(.bundledCatalogue, for: .redBull))
    XCTAssertTrue(redBull.supports(.customDrinks))
    XCTAssertTrue(redBull.supports(.barcodeLookup))
    XCTAssertFalse(registry.supports(.achievements, for: BrandID(rawValue: "future-brand")))
  }

  func testReadinessAndCatalogueAvailabilityHideIncompleteOptionsSafely() throws {
    let registry = BrandRegistry.legacyCompatibility
    let monster = try XCTUnwrap(registry.definition(for: .monsterEnergy))
    let redBull = try XCTUnwrap(registry.definition(for: .redBull))

    XCTAssertEqual(monster.readiness, .fullySupported)
    XCTAssertEqual(monster.catalogueAvailability, .userManaged)
    XCTAssertEqual(redBull.readiness, .recognised)
    XCTAssertEqual(redBull.catalogueAvailability, .userManaged)
    XCTAssertNil(redBull.cataloguePackID)
    XCTAssertEqual(registry.selectableBrands.map(\.id), [.monsterEnergy])
  }

  func testUnknownResolutionPreservesIdentityAndExposesNeutralFallback() {
    let unknownID = BrandID(rawValue: "future-energy")
    let resolution = BrandRegistry.legacyCompatibility.resolve(unknownID)

    XCTAssertEqual(resolution.id, unknownID)
    XCTAssertFalse(resolution.isKnown)
    guard case .unknown(let unknown) = resolution else {
      return XCTFail("Expected an unknown-brand resolution")
    }
    XCTAssertEqual(unknown.displayName, "Unknown brand")
    XCTAssertEqual(unknown.fallbackVisual, .unknown)
    XCTAssertTrue(unknown.capabilities.isEmpty)
  }

  func testRegistryRejectsDuplicateIdentifiersAndDefaultOrders() throws {
    let monster = try XCTUnwrap(BrandRegistry.legacyCompatibility.definition(for: .monsterEnergy))
    XCTAssertThrowsError(try BrandRegistry(definitions: [monster, monster])) { error in
      XCTAssertEqual(error as? BrandRegistryError, .duplicateBrandID(.monsterEnergy))
    }

    let future = makeDefinition(
      id: BrandID(rawValue: "future-brand"),
      displayName: "Future Brand",
      aliases: [],
      order: monster.defaultOrder
    )
    XCTAssertThrowsError(try BrandRegistry(definitions: [monster, future])) { error in
      XCTAssertEqual(error as? BrandRegistryError, .duplicateDefaultOrder(monster.defaultOrder))
    }
  }

  func testRegistryRejectsAliasConflictsAndIncompleteMetadata() throws {
    let monster = try XCTUnwrap(BrandRegistry.legacyCompatibility.definition(for: .monsterEnergy))
    let conflicting = makeDefinition(
      id: BrandID(rawValue: "future-brand"),
      displayName: "Future Brand",
      aliases: ["Monster"],
      order: 9
    )
    XCTAssertThrowsError(try BrandRegistry(definitions: [monster, conflicting])) { error in
      guard
        case .conflictingLookupKey("monster", .monsterEnergy, conflicting.id) = error
          as? BrandRegistryError
      else {
        return XCTFail("Expected a conflicting alias error, got \(error)")
      }
    }

    let incomplete = BrandDefinition(
      id: BrandID(rawValue: "incomplete"),
      displayName: "",
      defaultOrder: 10,
      readiness: .recognised,
      catalogueAvailability: .unavailable,
      capabilities: [],
      themeRecommendations: BrandThemeRecommendations(
        availableThemeIDs: [.classic],
        recommendedThemeID: ThemeID(rawValue: "missing")
      ),
      fallbackVisual: .unknown
    )
    XCTAssertThrowsError(try BrandRegistry(definitions: [incomplete])) { error in
      guard case .invalidDefinition(incomplete.id, _) = error as? BrandRegistryError else {
        return XCTFail("Expected invalid metadata, got \(error)")
      }
    }
  }

  func testRegistryOrderingDoesNotDependOnRegistrationOrder() throws {
    let definitions = BrandRegistry.legacyCompatibility.allBrands
    let reversed = try BrandRegistry(definitions: definitions.reversed())

    XCTAssertEqual(reversed.allBrands.map(\.id), definitions.map(\.id))
  }

  func testStaticDefinitionsContainNoUserPreferenceFields() throws {
    let definition = try XCTUnwrap(BrandRegistry.legacyCompatibility.definition(for: .monsterEnergy))
    let labels = Set(Mirror(reflecting: definition).children.compactMap(\.label))
    let forbidden = [
      "enabled", "hidden", "favourite", "placement", "shelf", "slot", "selectedTheme",
    ]

    for field in forbidden {
      XCTAssertFalse(
        labels.contains(field), "Static registry unexpectedly contains user state: \(field)")
    }
  }

  private func makeDefinition(
    id: BrandID,
    displayName: String,
    aliases: [String],
    order: Int
  ) -> BrandDefinition {
    BrandDefinition(
      id: id,
      displayName: displayName,
      aliases: aliases,
      defaultOrder: order,
      readiness: .recognised,
      catalogueAvailability: .unavailable,
      capabilities: [.customDrinks],
      themeRecommendations: BrandThemeRecommendations(
        availableThemeIDs: [.classic],
        recommendedThemeID: .classic
      ),
      fallbackVisual: BrandFallbackVisual(
        silhouetteToken: "standard-can",
        monogram: "F",
        accentHex: "#6B7280"
      )
    )
  }
}
