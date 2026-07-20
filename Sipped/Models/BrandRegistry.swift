import Foundation

// Capabilities describe supported behaviour directly so feature code never branches on a brand's
// display name. Availability remains separate because a capability may be planned before its pack
// is bundled in the current integration build.
nonisolated enum BrandCapability: String, Codable, CaseIterable, Hashable, Sendable {
  case bundledCatalogue = "bundled-catalogue"
  case importedCatalogue = "imported-catalogue"
  case expeditions
  case regionalAvailability = "regional-availability"
  case stories
  case achievements
  case barcodeLookup = "barcode-lookup"
  case missingDataTools = "missing-data-tools"
  case brandSpecificThemes = "brand-specific-themes"
  case officialArtwork = "official-artwork"
  case customDrinks = "custom-drinks"
}

// Readiness controls whether a static definition is safe to expose as a normal selection. A
// recognised brand remains resolvable without appearing as a broken user-facing option.
nonisolated enum BrandReadiness: String, Codable, CaseIterable, Hashable, Sendable {
  case fullySupported = "fully-supported"
  case onboardingAvailable = "onboarding-available"
  case recognised
  case experimental
  case unavailable

  var isReadyForSelection: Bool {
    self == .fullySupported || self == .onboardingAvailable
  }
}

// Catalogue availability records what this build can actually load, not what a future release is
// expected to support. The optional definition pack ID separately preserves that planned identity.
nonisolated enum BrandCatalogueAvailability: String, Codable, CaseIterable, Hashable, Sendable {
  case userManaged = "user-managed"
  case bundled
  case importable
  case unavailable
}

// The registry owns only immutable theme compatibility metadata. User selections remain in the
// local preferences document and open ThemeID values preserve future identifiers.
nonisolated struct BrandThemeRecommendations: Hashable, Sendable {
  let availableThemeIDs: [ThemeID]
  let recommendedThemeID: ThemeID

  init(availableThemeIDs: [ThemeID], recommendedThemeID: ThemeID) {
    self.availableThemeIDs = availableThemeIDs
    self.recommendedThemeID = recommendedThemeID
  }

  // Compatibility accessors keep older settings and onboarding code source-compatible while
  // persisted documents continue storing their existing raw strings.
  var availableThemeRawIDs: [String] { availableThemeIDs.map(\.rawValue) }
  var recommendedThemeRawID: String { recommendedThemeID.rawValue }
}

// Fallback visuals contain only neutral Sipped-owned tokens. Logos and official artwork are never
// required to identify or safely render a brand.
nonisolated struct BrandFallbackVisual: Hashable, Sendable {
  let silhouetteToken: String
  let monogram: String
  let accentHex: String

  init(silhouetteToken: String, monogram: String, accentHex: String) {
    self.silhouetteToken = silhouetteToken
    self.monogram = monogram
    self.accentHex = accentHex
  }

  static let unknown = BrandFallbackVisual(
    silhouetteToken: "standard-can",
    monogram: "?",
    accentHex: "#6B7280"
  )
}

// Optional terminology lets a brand tailor collection copy without leaking string comparisons
// into views. It remains factual UI metadata rather than persisted user state.
nonisolated struct BrandTerminology: Hashable, Sendable {
  let collectionTitle: String
  let drinkSingular: String
  let drinkPlural: String

  init(collectionTitle: String, drinkSingular: String, drinkPlural: String) {
    self.collectionTitle = collectionTitle
    self.drinkSingular = drinkSingular
    self.drinkPlural = drinkPlural
  }
}

// BrandDefinition is immutable application metadata. Enablement, visibility, ordering overrides,
// favourites, fridge placement, and selected themes deliberately do not belong here.
nonisolated struct BrandDefinition: Identifiable, Hashable, Sendable {
  let id: BrandID
  let displayName: String
  let shortDisplayName: String?
  let aliases: [String]
  let defaultOrder: Int
  let readiness: BrandReadiness
  let catalogueAvailability: BrandCatalogueAvailability
  let cataloguePackID: String?
  let capabilities: Set<BrandCapability>
  let themeRecommendations: BrandThemeRecommendations
  let fallbackVisual: BrandFallbackVisual
  let terminology: BrandTerminology?

  init(
    id: BrandID,
    displayName: String,
    shortDisplayName: String? = nil,
    aliases: [String] = [],
    defaultOrder: Int,
    readiness: BrandReadiness,
    catalogueAvailability: BrandCatalogueAvailability,
    cataloguePackID: String? = nil,
    capabilities: Set<BrandCapability>,
    themeRecommendations: BrandThemeRecommendations,
    fallbackVisual: BrandFallbackVisual,
    terminology: BrandTerminology? = nil
  ) {
    self.id = id
    self.displayName = displayName
    self.shortDisplayName = shortDisplayName
    self.aliases = aliases
    self.defaultOrder = defaultOrder
    self.readiness = readiness
    self.catalogueAvailability = catalogueAvailability
    self.cataloguePackID = cataloguePackID
    self.capabilities = capabilities
    self.themeRecommendations = themeRecommendations
    self.fallbackVisual = fallbackVisual
    self.terminology = terminology
  }

  func supports(_ capability: BrandCapability) -> Bool {
    capabilities.contains(capability)
  }
}

// Unknown resolution preserves the imported identifier while exposing only neutral metadata and
// no unsupported brand-specific actions.
nonisolated struct UnknownBrandDefinition: Identifiable, Hashable, Sendable {
  let id: BrandID
  let displayName = "Unknown brand"
  let fallbackVisual = BrandFallbackVisual.unknown
  let capabilities: Set<BrandCapability> = []
}

nonisolated enum BrandResolution: Hashable, Sendable {
  case known(BrandDefinition)
  case unknown(UnknownBrandDefinition)

  var id: BrandID {
    switch self {
    case .known(let definition): definition.id
    case .unknown(let definition): definition.id
    }
  }

  var isKnown: Bool {
    if case .known = self { return true }
    return false
  }
}

nonisolated enum BrandRegistryError: LocalizedError, Equatable {
  case duplicateBrandID(BrandID)
  case duplicateDefaultOrder(Int)
  case conflictingLookupKey(String, BrandID, BrandID)
  case invalidDefinition(BrandID, String)

  var errorDescription: String? {
    switch self {
    case .duplicateBrandID(let id):
      "Duplicate brand identifier '\(id.rawValue)'."
    case .duplicateDefaultOrder(let order):
      "More than one brand uses default order \(order)."
    case .conflictingLookupKey(let key, let first, let second):
      "Brand lookup key '\(key)' belongs to both \(first.rawValue) and \(second.rawValue)."
    case .invalidDefinition(let id, let reason):
      "Brand '\(id.rawValue)' is invalid: \(reason)"
    }
  }
}

// BrandRegistry validates once during construction, then provides O(1) ID/alias lookups and one
// deterministic ordered list to every platform. Ordinary app code cannot mutate its definitions.
nonisolated struct BrandRegistry: Sendable {
  // Runtime brand choices come only from the saved preferences document. Keeping this registry
  // empty prevents compatibility metadata from becoming a fresh-install brand suggestion.
  static let supported = BrandRegistry()

  // Historical definitions are compatibility input for repairing older files and backups.
  // Product UI must never enumerate this registry as a list of available brands.
  static let legacyCompatibility: BrandRegistry = {
    (try? BrandRegistry(definitions: [.monsterEnergy, .redBull])) ?? BrandRegistry()
  }()

  let allBrands: [BrandDefinition]
  private let definitionsByID: [BrandID: BrandDefinition]
  private let IDsByLookupKey: [String: BrandID]

  private init() {
    // If app-owned metadata is ever incomplete despite tests, an empty registry keeps persisted
    // identifiers intact and resolves them neutrally instead of crashing or guessing Monster.
    allBrands = []
    definitionsByID = [:]
    IDsByLookupKey = [:]
  }

  init(definitions: [BrandDefinition]) throws {
    var definitionsByID: [BrandID: BrandDefinition] = [:]
    var IDsByLookupKey: [String: BrandID] = [:]
    var orders: Set<Int> = []

    for definition in definitions {
      try Self.validate(definition)
      guard definitionsByID[definition.id] == nil else {
        throw BrandRegistryError.duplicateBrandID(definition.id)
      }
      guard orders.insert(definition.defaultOrder).inserted else {
        throw BrandRegistryError.duplicateDefaultOrder(definition.defaultOrder)
      }
      definitionsByID[definition.id] = definition

      let lookupValues =
        [definition.id.rawValue, definition.displayName]
        + [definition.shortDisplayName].compactMap { $0 }
        + definition.aliases
      for value in lookupValues {
        let key = Self.lookupKey(value)
        if let existingID = IDsByLookupKey[key], existingID != definition.id {
          throw BrandRegistryError.conflictingLookupKey(key, existingID, definition.id)
        }
        IDsByLookupKey[key] = definition.id
      }
    }

    self.allBrands = definitions.sorted { lhs, rhs in
      if lhs.defaultOrder != rhs.defaultOrder { return lhs.defaultOrder < rhs.defaultOrder }
      return lhs.id.rawValue < rhs.id.rawValue
    }
    self.definitionsByID = definitionsByID
    self.IDsByLookupKey = IDsByLookupKey
  }

  var selectableBrands: [BrandDefinition] {
    allBrands.filter { $0.readiness.isReadyForSelection }
  }

  func definition(for id: BrandID) -> BrandDefinition? {
    definitionsByID[id]
  }

  func resolve(_ id: BrandID) -> BrandResolution {
    definition(for: id).map(BrandResolution.known)
      ?? .unknown(UnknownBrandDefinition(id: id))
  }

  func definition(matchingNameOrAlias value: String) -> BrandDefinition? {
    IDsByLookupKey[Self.lookupKey(value)].flatMap { definitionsByID[$0] }
  }
  func search(_ query: String) -> [BrandDefinition] {
    let key = Self.lookupKey(query)
    guard !key.isEmpty else { return allBrands }
    return allBrands.filter { definition in
      let values =
        [definition.id.rawValue, definition.displayName]
        + [definition.shortDisplayName].compactMap { $0 }
        + definition.aliases
      return values.contains { Self.lookupKey($0).contains(key) }
    }
  }

  func supports(_ capability: BrandCapability, for id: BrandID) -> Bool {
    definition(for: id)?.supports(capability) ?? false
  }

  private static func validate(_ definition: BrandDefinition) throws {
    guard isSlug(definition.id.rawValue) else {
      throw BrandRegistryError.invalidDefinition(
        definition.id, "identifier must be a lowercase slug")
    }
    guard !definition.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw BrandRegistryError.invalidDefinition(definition.id, "display name is empty")
    }
    if let shortName = definition.shortDisplayName,
      shortName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      throw BrandRegistryError.invalidDefinition(definition.id, "short display name is empty")
    }
    guard
      definition.aliases.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
    else {
      throw BrandRegistryError.invalidDefinition(definition.id, "aliases contain an empty value")
    }
    let lookupValues =
      [definition.id.rawValue, definition.displayName]
      + [definition.shortDisplayName].compactMap { $0 }
      + definition.aliases
    let lookupKeys = lookupValues.map(lookupKey)
    guard Set(lookupKeys).count == lookupKeys.count else {
      throw BrandRegistryError.invalidDefinition(
        definition.id, "lookup names or aliases are duplicated")
    }
    let themeIDs = definition.themeRecommendations.availableThemeIDs
    guard !themeIDs.isEmpty,
      Set(themeIDs).count == themeIDs.count,
      themeIDs.allSatisfy({ isSlug($0.rawValue) }),
      themeIDs.allSatisfy({
        SippedThemeCatalogue.definition(for: $0)?.availability.isSelectable == true
      }),
      themeIDs.contains(definition.themeRecommendations.recommendedThemeID)
    else {
      throw BrandRegistryError.invalidDefinition(
        definition.id, "theme recommendations are incomplete")
    }
    guard isVisualToken(definition.fallbackVisual.silhouetteToken),
      !definition.fallbackVisual.monogram.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      isHexColour(definition.fallbackVisual.accentHex)
    else {
      throw BrandRegistryError.invalidDefinition(definition.id, "fallback visual is incomplete")
    }
    if let packID = definition.cataloguePackID,
      !isPackID(packID, brandID: definition.id)
    {
      throw BrandRegistryError.invalidDefinition(
        definition.id, "catalogue pack identity is invalid")
    }
    if definition.catalogueAvailability == .bundled
      || definition.catalogueAvailability == .importable
    {
      guard definition.cataloguePackID != nil else {
        throw BrandRegistryError.invalidDefinition(
          definition.id, "catalogue pack identity is invalid")
      }
    }
    if let terminology = definition.terminology {
      let values = [
        terminology.collectionTitle, terminology.drinkSingular, terminology.drinkPlural,
      ]
      guard values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
      else {
        throw BrandRegistryError.invalidDefinition(
          definition.id, "display terminology is incomplete")
      }
    }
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

  private static func isVisualToken(_ value: String) -> Bool {
    isSlug(value)
  }

  private static func isHexColour(_ value: String) -> Bool {
    value.range(of: #"^#[0-9A-Fa-f]{6}$"#, options: .regularExpression) != nil
  }
}

extension BrandDefinition {
  fileprivate nonisolated static let monsterEnergy = BrandDefinition(
    id: .monsterEnergy,
    displayName: "Monster Energy",
    shortDisplayName: "Monster",
    aliases: ["Monster Energy drinks"],
    defaultOrder: 0,
    readiness: .fullySupported,
    catalogueAvailability: .userManaged,
    capabilities: [
      .expeditions,
      .regionalAvailability,
      .stories,
      .achievements,
      .missingDataTools,
      .brandSpecificThemes,
      .customDrinks,
    ],
    themeRecommendations: BrandThemeRecommendations(
      // Every supported brand can use the complete accessible base wardrobe. The recommendation
      // is only a starting point and never overwrites a person's saved choice.
      availableThemeIDs: SippedThemeCatalogue.selectableThemeIDs,
      recommendedThemeID: .classic
    ),
    fallbackVisual: BrandFallbackVisual(
      silhouetteToken: "standard-can",
      monogram: "M",
      accentHex: "#34D15E"
    ),
    terminology: BrandTerminology(
      collectionTitle: "Monster collection",
      drinkSingular: "Monster",
      drinkPlural: "Monsters"
    )
  )

  fileprivate nonisolated static let redBull = BrandDefinition(
    id: .redBull,
    displayName: "Red Bull",
    aliases: ["RedBull"],
    defaultOrder: 1,
    // Compatibility metadata resolves retained legacy data but is never a selectable runtime row.
    readiness: .recognised,
    catalogueAvailability: .userManaged,
    capabilities: [
      .expeditions,
      .regionalAvailability,
      .stories,
      .achievements,
      .barcodeLookup,
      .missingDataTools,
      .brandSpecificThemes,
      .customDrinks,
    ],
    themeRecommendations: BrandThemeRecommendations(
      availableThemeIDs: SippedThemeCatalogue.selectableThemeIDs,
      recommendedThemeID: .ocean
    ),
    fallbackVisual: BrandFallbackVisual(
      silhouetteToken: "slim-can",
      monogram: "R",
      accentHex: "#5577B8"
    ),
    terminology: BrandTerminology(
      collectionTitle: "Red Bull collection",
      drinkSingular: "Red Bull",
      drinkPlural: "Red Bulls"
    )
  )
}
