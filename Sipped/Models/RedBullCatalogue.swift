import Foundation

nonisolated enum RedBullCatalogueContractError: LocalizedError, Equatable {
  case unexpectedDrinkIDs
  case registryUnavailable

  var errorDescription: String? {
    switch self {
    case .unexpectedDrinkIDs:
      "The bundled Red Bull UK catalogue does not contain the expected 25 stable drinks."
    case .registryUnavailable:
      "The supported Red Bull definition is unavailable."
    }
  }
}

// The stable IDs are app-owned catalogue identity. Names and availability can be refreshed from
// the primary source without breaking overlays, routes, checklist progress or future backups.
nonisolated enum RedBullUKCatalogue {
  static let expectedDrinkIDs = [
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

  static func load(bundle: Bundle = .main) throws -> CataloguePack {
    let pack = try CataloguePackLoader.loadBundledCatalogue(
      for: .redBull,
      bundle: bundle
    )
    return try validate(pack)
  }

  static func validate(
    _ pack: CataloguePack,
    registry: BrandRegistry = .supported
  ) throws -> CataloguePack {
    guard let definition = registry.definition(for: .redBull) else {
      throw RedBullCatalogueContractError.registryUnavailable
    }
    let fullyValidated = try CataloguePackValidator.validate(
      pack,
      expectedDefinition: definition
    )
    guard fullyValidated.drinks.map(\.id) == expectedDrinkIDs else {
      throw RedBullCatalogueContractError.unexpectedDrinkIDs
    }
    return fullyValidated
  }
}
