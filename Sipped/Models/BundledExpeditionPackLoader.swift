import Foundation

nonisolated enum BundledExpeditionPackLoaderError: LocalizedError, Equatable {
  case missingResource(String)
  case unreadableResource(String)
  case unexpectedPackID(String)
  case unexpectedBrandKey(String)
  case unexpectedItemIDs

  var errorDescription: String? {
    switch self {
    case .missingResource(let name):
      "The optional bundled expedition '\(name)' is missing."
    case .unreadableResource(let name):
      "The optional bundled expedition '\(name)' could not be read."
    case .unexpectedPackID(let packID):
      "The bundled expedition has unexpected identity '\(packID)'."
    case .unexpectedBrandKey(let key):
      "The bundled expedition item '\(key)' does not belong to Red Bull."
    case .unexpectedItemIDs:
      "The bundled expedition does not match the expected 25 checklist identities."
    }
  }
}

// This loader is deliberately specific to Sipped's optional UK checklist. The bundled document
// uses schema v2 identity; generic v1 imports retain their Monster-only evidence rules and cannot
// gain brand identity from display text.
nonisolated enum BundledRedBullExpeditionPackLoader {
  static let packID = "red-bull:uk-current-range"
  static let instanceID = UUID(uuidString: "39B011ED-7B11-4C4B-9A1D-250000000001")!
  static let resourceName = "red-bull-uk-current-range"
  // These Sipped-owned IDs belong to the optional expedition only. They do not seed collection
  // listings and remain stable so installed checklist progress survives app updates.
  static let expectedItemIDs = [
    "original", "zero", "sugarfree", "summer-edition", "summer-edition-sugarfree",
    "cherry-edition", "apple-edition", "apple-edition-sugarfree", "peach-edition",
    "peach-edition-sugarfree", "ice-edition", "ice-edition-sugarfree",
    "lilac-edition-sugarfree", "pink-edition-sugarfree", "blue-edition",
    "blue-edition-sugarfree", "red-edition", "tropical-edition", "coconut-edition",
    "coconut-edition-sugarfree", "green-edition", "green-edition-sugarfree",
    "apricot-edition", "ruby-edition", "ruby-edition-sugarfree",
  ]

  static func load(bundle: Bundle = .main) throws -> ExpeditionImportAnalysis {
    guard let url =
      bundle.url(forResource: resourceName, withExtension: "json", subdirectory: "Expeditions")
      ?? bundle.url(forResource: resourceName, withExtension: "json")
    else {
      throw BundledExpeditionPackLoaderError.missingResource(resourceName)
    }
    guard let data = try? Data(contentsOf: url) else {
      throw BundledExpeditionPackLoaderError.unreadableResource(resourceName)
    }
    return try decode(data: data)
  }

  static func decode(data: Data) throws -> ExpeditionImportAnalysis {
    let analysis = try ExpeditionPackParser.analyze(data: data)
    return try validate(analysis)
  }

  static func validate(
    _ analysis: ExpeditionImportAnalysis
  ) throws -> ExpeditionImportAnalysis {
    guard analysis.document.packID == packID else {
      throw BundledExpeditionPackLoaderError.unexpectedPackID(analysis.document.packID)
    }
    guard analysis.document.schemaVersion == ExpeditionPackParser.currentSchemaVersion,
          analysis.resolvedBrandID == .redBull else {
      throw BundledExpeditionPackLoaderError.unexpectedBrandKey(
        analysis.document.brandID?.rawValue ?? "missing-brandID"
      )
    }
    guard analysis.document.items.map(\.itemID) == expectedItemIDs else {
      throw BundledExpeditionPackLoaderError.unexpectedItemIDs
    }
    for item in analysis.document.items {
      let expectedKey = "\(BrandID.redBull.rawValue):\(item.itemID)"
      guard item.globalDrinkKey == expectedKey else {
        throw BundledExpeditionPackLoaderError.unexpectedBrandKey(item.globalDrinkKey)
      }
    }
    return analysis
  }
}
