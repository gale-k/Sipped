import Foundation

// Catalogue packs are immutable, versioned facts. Enabling a pack never creates user Can records;
// later collection code overlays any matching records by DrinkKey.
nonisolated struct CataloguePack: Codable, Hashable, Sendable {
  let schemaVersion: Int
  let packID: String
  let brandID: BrandID
  let catalogueVersion: String
  let market: String
  let sourceDate: String
  let drinks: [DrinkDefinition]

  init(
    schemaVersion: Int,
    packID: String,
    brandID: BrandID,
    catalogueVersion: String,
    market: String,
    sourceDate: String,
    drinks: [DrinkDefinition]
  ) {
    self.schemaVersion = schemaVersion
    self.packID = packID
    self.brandID = brandID
    self.catalogueVersion = catalogueVersion
    self.market = market
    self.sourceDate = sourceDate
    self.drinks = drinks
  }
}

// A drink definition contains only factual catalogue metadata. Personal tracking state, images,
// ratings, notes, dates, ownership and favourites belong exclusively to optional Can overlays.
nonisolated struct DrinkDefinition: Codable, Hashable, Sendable, Identifiable {
  let id: String
  let factualName: String
  let aliases: [String]
  let edition: String?
  let flavour: String?
  let availability: DrinkAvailability
  let supportedSizesMillilitres: [Int]
  let nutrition: [VerifiedNutrition]
  let verifiedBarcodes: [VerifiedBarcode]
  let visualTokens: DrinkVisualTokens

  init(
    id: String,
    factualName: String,
    aliases: [String] = [],
    edition: String? = nil,
    flavour: String? = nil,
    availability: DrinkAvailability,
    supportedSizesMillilitres: [Int] = [],
    nutrition: [VerifiedNutrition] = [],
    verifiedBarcodes: [VerifiedBarcode] = [],
    visualTokens: DrinkVisualTokens
  ) {
    self.id = id
    self.factualName = factualName
    self.aliases = aliases
    self.edition = edition
    self.flavour = flavour
    self.availability = availability
    self.supportedSizesMillilitres = supportedSizesMillilitres
    self.nutrition = nutrition
    self.verifiedBarcodes = verifiedBarcodes
    self.visualTokens = visualTokens
  }
}

// Availability uses a closed vocabulary inside one schema version. #37's validator rejects an
// unsupported value rather than silently presenting a catalogue entry with guessed semantics.
nonisolated enum DrinkAvailability: String, Codable, CaseIterable, Hashable, Sendable {
  case current
  case seasonal
  case limited
  case discontinued
}

// Nutrition is tied to a concrete container size and verification date so values from different
// markets or serving bases cannot be combined accidentally.
nonisolated struct VerifiedNutrition: Codable, Hashable, Sendable {
  let sizeMillilitres: Int
  let caffeineMilligrams: Int?
  let taurineMilligrams: Int?
  let sugarGrams: Double?
  let sourceURL: URL?
  let verifiedOn: String

  init(
    sizeMillilitres: Int,
    caffeineMilligrams: Int? = nil,
    taurineMilligrams: Int? = nil,
    sugarGrams: Double? = nil,
    sourceURL: URL? = nil,
    verifiedOn: String
  ) {
    self.sizeMillilitres = sizeMillilitres
    self.caffeineMilligrams = caffeineMilligrams
    self.taurineMilligrams = taurineMilligrams
    self.sugarGrams = sugarGrams
    self.sourceURL = sourceURL
    self.verifiedOn = verifiedOn
  }
}

// Catalogue barcodes are optional verified facts. User-entered barcodes remain separately stored
// on Can in V2 so a local correction never mutates a bundled definition.
nonisolated struct VerifiedBarcode: Codable, Hashable, Sendable {
  let value: String
  let symbology: String
  let sizeMillilitres: Int?
  let market: String
  let verifiedOn: String

  init(
    value: String,
    symbology: String,
    sizeMillilitres: Int? = nil,
    market: String,
    verifiedOn: String
  ) {
    self.value = value
    self.symbology = symbology
    self.sizeMillilitres = sizeMillilitres
    self.market = market
    self.verifiedOn = verifiedOn
  }
}

// Visual tokens select Sipped-owned silhouettes and accessible colour accents. They are neutral
// rendering inputs, never remote image URLs, copied logos or marketing artwork.
nonisolated struct DrinkVisualTokens: Codable, Hashable, Sendable {
  let silhouette: String
  let primaryAccentHex: String
  let secondaryAccentHex: String?

  init(
    silhouette: String,
    primaryAccentHex: String,
    secondaryAccentHex: String? = nil
  ) {
    self.silhouette = silhouette
    self.primaryAccentHex = primaryAccentHex
    self.secondaryAccentHex = secondaryAccentHex
  }
}
