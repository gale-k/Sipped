import Foundation

nonisolated struct CatalogueValidationIssue: Codable, Equatable, Hashable, Sendable {
  let path: String
  let message: String
}

nonisolated enum CataloguePackValidationError: LocalizedError, Equatable {
  case invalid([CatalogueValidationIssue])
  case brandMismatch(expected: BrandID, actual: BrandID)
  case packMismatch(expected: String, actual: String)

  var errorDescription: String? {
    switch self {
    case .invalid(let issues):
      issues.map { "\($0.path): \($0.message)" }.joined(separator: "\n")
    case .brandMismatch(let expected, let actual):
      "Catalogue brand '\(actual.rawValue)' does not match '\(expected.rawValue)'."
    case .packMismatch(let expected, let actual):
      "Catalogue pack '\(actual)' does not match '\(expected)'."
    }
  }
}

// Validation is independent from the registry so structurally valid future-brand packs can retain
// their unknown BrandID. Supplying an expected definition adds the supported-brand identity gate.
nonisolated enum CataloguePackValidator {
  static let supportedSchemaVersion = 1

  static func validate(
    _ pack: CataloguePack,
    expectedDefinition: BrandDefinition? = nil
  ) throws -> CataloguePack {
    if let expectedDefinition {
      guard pack.brandID == expectedDefinition.id else {
        throw CataloguePackValidationError.brandMismatch(
          expected: expectedDefinition.id,
          actual: pack.brandID
        )
      }
      if let expectedPackID = expectedDefinition.cataloguePackID,
        pack.packID != expectedPackID
      {
        throw CataloguePackValidationError.packMismatch(
          expected: expectedPackID,
          actual: pack.packID
        )
      }
    }

    var issues: [CatalogueValidationIssue] = []
    if pack.schemaVersion != supportedSchemaVersion {
      issues.append(issue("schemaVersion", "must be \(supportedSchemaVersion)"))
    }
    if !isSlug(pack.brandID.rawValue) {
      issues.append(issue("brandID", "must be a lowercase slug"))
    }
    if !isPackID(pack.packID, brandID: pack.brandID) {
      issues.append(issue("packID", "must combine the brand ID and a lowercase local slug"))
    }
    if pack.catalogueVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      issues.append(issue("catalogueVersion", "must not be empty"))
    }
    if pack.market.range(of: #"^[A-Z]{2}$"#, options: .regularExpression) == nil {
      issues.append(issue("market", "must be an uppercase ISO alpha-2 market code"))
    }
    if !isISODate(pack.sourceDate) {
      issues.append(issue("sourceDate", "must use a real YYYY-MM-DD date"))
    }
    if pack.drinks.isEmpty {
      issues.append(issue("drinks", "must contain at least one drink"))
    }

    var drinkIDs: Set<String> = []
    var searchTerms: [String: (index: Int, drinkID: String)] = [:]
    var barcodeOwners: [String: (index: Int, drinkID: String)] = [:]
    for (index, drink) in pack.drinks.enumerated() {
      let path = "drinks[\(index)]"
      if !isSlug(drink.id) {
        issues.append(issue("\(path).id", "must be a lowercase slug"))
      } else if !drinkIDs.insert(drink.id).inserted {
        issues.append(issue("\(path).id", "duplicates '\(drink.id)'"))
      }
      if drink.factualName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        issues.append(issue("\(path).factualName", "must not be empty"))
      }

      let terms = [drink.factualName] + drink.aliases
      var localTerms: Set<String> = []
      for term in terms {
        let normalized = lookupKey(term)
        if normalized.isEmpty {
          issues.append(issue("\(path).aliases", "must not contain empty values"))
        } else if !localTerms.insert(normalized).inserted {
          issues.append(issue("\(path).aliases", "contains a duplicate name or alias"))
        } else if let owner = searchTerms[normalized], owner.index != index {
          issues.append(issue("\(path).aliases", "conflicts with drink '\(owner.drinkID)'"))
        } else {
          searchTerms[normalized] = (index, drink.id)
        }
      }

      let sizes = drink.supportedSizesMillilitres
      if sizes.contains(where: { $0 <= 0 }) || Set(sizes).count != sizes.count {
        issues.append(
          issue("\(path).supportedSizesMillilitres", "must contain unique positive sizes"))
      }
      if drink.nutrition.isEmpty {
        issues.append(issue("\(path).nutrition", "must contain verified nutrition"))
      }
      var nutritionSizes: Set<Int> = []
      for (nutritionIndex, nutrition) in drink.nutrition.enumerated() {
        let nutritionPath = "\(path).nutrition[\(nutritionIndex)]"
        // An official nutrition panel can name a serving size even when the product page omits
        // its separate availability list. An explicit non-empty size list remains authoritative.
        if !sizes.isEmpty, !sizes.contains(nutrition.sizeMillilitres) {
          issues.append(issue("\(nutritionPath).sizeMillilitres", "is not a supported size"))
        }
        if !nutritionSizes.insert(nutrition.sizeMillilitres).inserted {
          issues.append(issue("\(nutritionPath).sizeMillilitres", "duplicates a nutrition size"))
        }
        if nutrition.caffeineMilligrams.map({ $0 < 0 }) == true
          || nutrition.taurineMilligrams.map({ $0 < 0 }) == true
          || nutrition.sugarGrams.map({ !$0.isFinite || $0 < 0 }) == true
        {
          issues.append(issue(nutritionPath, "nutrition values must be finite and non-negative"))
        }
        if !isISODate(nutrition.verifiedOn) {
          issues.append(issue("\(nutritionPath).verifiedOn", "must use YYYY-MM-DD"))
        }
        if let sourceURL = nutrition.sourceURL,
          !["http", "https"].contains(sourceURL.scheme?.lowercased() ?? "")
        {
          issues.append(issue("\(nutritionPath).sourceURL", "must use HTTP or HTTPS"))
        }
      }

      for (barcodeIndex, barcode) in drink.verifiedBarcodes.enumerated() {
        let barcodePath = "\(path).verifiedBarcodes[\(barcodeIndex)]"
        let symbology = barcode.symbology.trimmingCharacters(in: .whitespacesAndNewlines)
        var comparisonValue: String?
        if let format = RetailBarcodeSymbology(catalogueValue: symbology) {
          do {
            // The shared parser owns permitted presentation whitespace. Pre-trimming with
            // Foundation's broader set would silently remove invalid zero-width characters.
            comparisonValue = try RetailBarcode.parse(barcode.value, symbology: format).canonicalGTIN14
          } catch {
            issues.append(issue(barcodePath, error.localizedDescription))
          }
        } else {
          issues.append(issue(barcodePath, "must specify a supported retail barcode symbology"))
        }
        if barcode.market != pack.market {
          issues.append(issue("\(barcodePath).market", "must match the pack market"))
        }
        if let size = barcode.sizeMillilitres, !sizes.contains(size) {
          issues.append(issue("\(barcodePath).sizeMillilitres", "is not a supported size"))
        }
        if !isISODate(barcode.verifiedOn) {
          issues.append(issue("\(barcodePath).verifiedOn", "must use YYYY-MM-DD"))
        }
        // Equivalent UPC/EAN representations cannot hide a duplicate catalogue owner. Invalid
        // inputs already have validation errors and receive no invented comparison identity.
        guard let barcodeKey = comparisonValue else { continue }
        if let owner = barcodeOwners[barcodeKey] {
          let message =
            owner.index == index
            ? "duplicates another barcode on this drink"
            : "conflicts with drink '\(owner.drinkID)'"
          issues.append(issue(barcodePath, message))
        } else {
          barcodeOwners[barcodeKey] = (index, drink.id)
        }
      }

      let secondaryAccentIsValid = drink.visualTokens.secondaryAccentHex.map(isHexColour) ?? true
      if !isSlug(drink.visualTokens.silhouette)
        || !isHexColour(drink.visualTokens.primaryAccentHex)
        || !secondaryAccentIsValid
      {
        issues.append(
          issue("\(path).visualTokens", "contains an invalid silhouette or colour token"))
      }
    }

    guard issues.isEmpty else { throw CataloguePackValidationError.invalid(issues) }
    return pack
  }

  private static func issue(_ path: String, _ message: String) -> CatalogueValidationIssue {
    CatalogueValidationIssue(path: path, message: message)
  }

  private static func lookupKey(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines)
      .folding(
        options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_GB")
      )
      .lowercased()
  }

  private static func isSlug(_ value: String) -> Bool {
    value.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) != nil
  }

  private static func isPackID(_ value: String, brandID: BrandID) -> Bool {
    let prefix = "\(brandID.rawValue):"
    return value.hasPrefix(prefix) && isSlug(String(value.dropFirst(prefix.count)))
  }

  private static func isISODate(_ value: String) -> Bool {
    guard value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else {
      return false
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.isLenient = false
    guard let date = formatter.date(from: value) else { return false }
    // Formatting back rejects Foundation parsers that otherwise normalise an overflow date.
    return formatter.string(from: date) == value
  }

  private static func isHexColour(_ value: String) -> Bool {
    value.range(of: #"^#[0-9A-Fa-f]{6}$"#, options: .regularExpression) != nil
  }
}

nonisolated enum CataloguePackLoaderError: LocalizedError, Equatable {
  case unknownBrand(BrandID)
  case catalogueUnavailable(BrandID)
  case missingResource(String)
  case unreadableResource(String)
  case invalidJSON(String)

  var errorDescription: String? {
    switch self {
    case .unknownBrand(let id): "No supported brand definition exists for '\(id.rawValue)'."
    case .catalogueUnavailable(let id):
      "No catalogue is available for \(id.rawValue) in this build."
    case .missingResource(let name): "The bundled catalogue resource '\(name)' is missing."
    case .unreadableResource(let name):
      "The bundled catalogue resource '\(name)' could not be read."
    case .invalidJSON(let detail): "Invalid catalogue JSON: \(detail)"
    }
  }
}

// Loading decodes immutable data off the UI path and always validates before returning a pack.
// #39 supplies the actual Red Bull resource and promotes its registry availability atomically.
nonisolated enum CataloguePackLoader {
  static func decode(
    data: Data,
    expectedDefinition: BrandDefinition? = nil
  ) throws -> CataloguePack {
    let pack: CataloguePack
    do {
      pack = try JSONDecoder().decode(CataloguePack.self, from: data)
    } catch {
      throw CataloguePackLoaderError.invalidJSON(error.localizedDescription)
    }
    return try CataloguePackValidator.validate(pack, expectedDefinition: expectedDefinition)
  }

  static func loadBundledCatalogue(
    for brandID: BrandID,
    registry: BrandRegistry = .supported,
    bundle: Bundle = .main
  ) throws -> CataloguePack {
    guard let definition = registry.definition(for: brandID) else {
      throw CataloguePackLoaderError.unknownBrand(brandID)
    }
    guard definition.catalogueAvailability == .bundled,
      let packID = definition.cataloguePackID
    else {
      throw CataloguePackLoaderError.catalogueUnavailable(brandID)
    }
    let resourceName = packID.replacingOccurrences(of: ":", with: "-")
    // Filesystem-synchronised Xcode groups normally preserve Catalogues as a subdirectory. The
    // root fallback also supports test bundles and older build systems that flatten resources.
    guard let url =
      bundle.url(forResource: resourceName, withExtension: "json", subdirectory: "Catalogues")
      ?? bundle.url(forResource: resourceName, withExtension: "json")
    else {
      throw CataloguePackLoaderError.missingResource(resourceName)
    }
    guard let data = try? Data(contentsOf: url) else {
      throw CataloguePackLoaderError.unreadableResource(resourceName)
    }
    return try decode(data: data, expectedDefinition: definition)
  }
}
