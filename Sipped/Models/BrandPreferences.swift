import Foundation

// One entry stores only local user choices for a stable brand identifier. Catalogue facts and
// capability metadata remain in BrandRegistry, so updating a pack cannot rewrite these choices.
nonisolated struct BrandPreference: Codable, Equatable, Sendable, Identifiable {
  let brandIDRaw: String
  var isEnabled: Bool
  var isVisibleInFridge: Bool
  var logicalOrder: Int
  var selectedThemeRawID: String?
  // Raw storage preserves identifiers written by newer builds. Rendering resolves unsupported
  // values to Classic without erasing them, matching the existing per-brand theme contract.
  var selectedCanDesignRawID: String?
  // The optional raw value gives older version-one documents a lossless migration path while
  // keeping the design's secondary artwork independent from both preset and brand colour.
  var selectedCanDesignSecondaryColourRawID: String?
  // Optional storage keeps existing version-one preference files decodable. The launch migration
  // fills nil values from the historical per-can switches before these become authoritative.
  var showsCanTexture: Bool?
  var showsStories: Bool?
  // User-facing identity belongs to the saved brand, not to a compiled-in registry. These fields
  // are optional so v1 preference files and v13 backups from the two-brand release still decode.
  var displayName: String?
  var colourHex: String?
  var symbolName: String?
  var customEmoji: String?
  var brandDescription: String?
  // Older builds used this raw value to choose standard or slim geometry. Current renderers keep
  // it only for downgrade compatibility because every preset now uses one Red Bull-sized frame.
  var defaultShelfStyleRaw: String?
  var createdAt: Date?
  var updatedAt: Date?

  var id: BrandID { BrandID(rawValue: brandIDRaw) }

  var hasUserManagedIdentity: Bool {
    displayName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
  }

  init(
    brandIDRaw: String,
    isEnabled: Bool,
    isVisibleInFridge: Bool,
    logicalOrder: Int,
    selectedThemeRawID: String? = nil,
    selectedCanDesignRawID: String? = CanDesignPreset.defaultValue.rawValue,
    selectedCanDesignSecondaryColourRawID: String? = CanDesignSecondaryColour.defaultValue.rawValue,
    showsCanTexture: Bool? = nil,
    showsStories: Bool? = nil,
    displayName: String? = nil,
    colourHex: String? = nil,
    symbolName: String? = nil,
    customEmoji: String? = nil,
    brandDescription: String? = nil,
    defaultShelfStyleRaw: String? = nil,
    createdAt: Date? = nil,
    updatedAt: Date? = nil
  ) {
    self.brandIDRaw = brandIDRaw
    self.isEnabled = isEnabled
    self.isVisibleInFridge = isVisibleInFridge
    self.logicalOrder = logicalOrder
    self.selectedThemeRawID = selectedThemeRawID
    self.selectedCanDesignRawID = selectedCanDesignRawID
    self.selectedCanDesignSecondaryColourRawID = selectedCanDesignSecondaryColourRawID
    self.showsCanTexture = showsCanTexture
    self.showsStories = showsStories
    self.displayName = displayName
    self.colourHex = colourHex
    self.symbolName = symbolName
    self.customEmoji = customEmoji
    self.brandDescription = brandDescription
    self.defaultShelfStyleRaw = defaultShelfStyleRaw
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }

  var resolvedDisplaySettings: BrandDisplaySettings {
    BrandDisplaySettings(
      showsCanTexture: showsCanTexture ?? false,
      showsStories: showsStories ?? true
    )
  }

  func resolvedDisplayName(registry: BrandRegistry = .supported) -> String {
    let trimmed = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !trimmed.isEmpty { return trimmed }
    // Stable IDs remain available to persistence and recovery tools, but they are implementation
    // details and must never become a user-facing substitute for a missing display name.
    return registry.definition(for: id)?.displayName ?? "Unknown brand"
  }

  func resolvedFallbackVisual(registry: BrandRegistry = .supported) -> BrandFallbackVisual {
    let legacy = registry.definition(for: id)?.fallbackVisual ?? .unknown
    let monogram = customEmoji?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
      ?? displayName?.trimmingCharacters(in: .whitespacesAndNewlines).first.map(String.init)
      ?? legacy.monogram
    return BrandFallbackVisual(
      silhouetteToken: legacy.silhouetteToken,
      monogram: monogram,
      accentHex: resolvedConfiguredColourHex ?? legacy.accentHex
    )
  }

  // The Display Fridge distinguishes an explicit user colour from the registry fallback so a
  // brand without a configured colour can inherit the active global fridge accent as required.
  var resolvedConfiguredColourHex: String? {
    colourHex.flatMap(Self.normalisedHexColour)
  }

  func userManagedDefinition(registry: BrandRegistry = .supported) -> BrandDefinition? {
    guard hasUserManagedIdentity else { return nil }
    let legacy = registry.definition(for: id)
    return BrandDefinition(
      id: id,
      displayName: resolvedDisplayName(registry: registry),
      defaultOrder: logicalOrder,
      readiness: .fullySupported,
      catalogueAvailability: .userManaged,
      capabilities: legacy?.capabilities ?? [
        .expeditions,
        .regionalAvailability,
        .stories,
        .achievements,
        .barcodeLookup,
        .missingDataTools,
        .brandSpecificThemes,
        .customDrinks,
      ],
      themeRecommendations: legacy?.themeRecommendations ?? BrandThemeRecommendations(
        availableThemeIDs: SippedThemeCatalogue.selectableThemeIDs,
        recommendedThemeID: .classic
      ),
      fallbackVisual: resolvedFallbackVisual(registry: registry),
      terminology: nil
    )
  }

  private static func normalisedHexColour(_ value: String) -> String? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    let prefixed = trimmed.hasPrefix("#") ? trimmed : "#\(trimmed)"
    guard prefixed.range(of: #"^#[0-9A-F]{6}$"#, options: .regularExpression) != nil else {
      return nil
    }
    return prefixed
  }
}

// These values describe which optional features a brand exposes. A permitted feature may still
// resolve differently for each tracked can through that can's own persisted metadata.
nonisolated struct BrandDisplaySettings: Equatable, Sendable {
  let showsCanTexture: Bool
  let showsStories: Bool

  // New records preserve the previous all-textured behaviour whenever the brand enables texture.
  var defaultCanHasTexture: Bool {
    showsCanTexture
  }

  // The brand gate controls whether detail UI presents the texture pill. Returning the saved Bool
  // keeps both Yes and No visible while nil remains the non-destructive brand-disabled state.
  func presentedCanTextureValue(canHasTexture: Bool) -> Bool? {
    showsCanTexture ? canHasTexture : nil
  }
}

// Migration snapshots detach the old SwiftData values from the preferences model. This keeps the
// JSON document Sendable and makes the one-time merge deterministic and directly testable.
nonisolated struct LegacyBrandDisplayRecord: Equatable, Sendable {
  let brandID: BrandID
  let hadCanTextureEnabled: Bool
  let hadStoriesEnabled: Bool
}

nonisolated struct UserBrandDraft: Equatable, Sendable {
  static let maximumNameLength = 80

  var name: String
  var colourHex: String?
  var symbolName: String?
  var customEmoji: String?
  var brandDescription: String?
  var isEnabled: Bool
  // Editing identity must round-trip the retired shelf-style value even though current UI no
  // longer exposes or renders it, otherwise saving a brand could silently erase downgrade data.
  var defaultShelfStyleRaw: String?

  init(
    name: String = "",
    colourHex: String? = nil,
    symbolName: String? = nil,
    customEmoji: String? = nil,
    brandDescription: String? = nil,
    isEnabled: Bool = true,
    defaultShelfStyleRaw: String? = nil
  ) {
    self.name = name
    self.colourHex = colourHex
    self.symbolName = symbolName
    self.customEmoji = customEmoji
    self.brandDescription = brandDescription
    self.isEnabled = isEnabled
    self.defaultShelfStyleRaw = defaultShelfStyleRaw
  }

  func validatedName() throws -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw UserBrandValidationError.emptyName }
    guard trimmed.count <= Self.maximumNameLength else {
      throw UserBrandValidationError.nameTooLong(maximum: Self.maximumNameLength)
    }
    return trimmed
  }
}

nonisolated enum UserBrandValidationError: LocalizedError, Equatable {
  case emptyName
  case nameTooLong(maximum: Int)
  case missingBrand

  var errorDescription: String? {
    switch self {
    case .emptyName: "Enter a brand name."
    case .nameTooLong(let maximum): "Brand names can contain up to \(maximum) characters."
    case .missingBrand: "This brand is no longer available."
    }
  }
}

// This aggregate remains the in-memory and legacy-backup façade used by existing views. The live
// file store splits its portable and device-local projections so navigation can never enter V4.
nonisolated struct BrandPreferencesDocument: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1

  var formatVersion: Int
  var brands: [BrandPreference]
  var lastOpenedBrandIDRaw: String?
  var startupModeRaw: String?
  var lastNavigationSnapshot: AppNavigationSnapshot?

  init(
    formatVersion: Int = currentFormatVersion,
    brands: [BrandPreference],
    lastOpenedBrandIDRaw: String? = nil,
    startupModeRaw: String? = nil,
    lastNavigationSnapshot: AppNavigationSnapshot? = nil
  ) {
    self.formatVersion = formatVersion
    self.brands = brands
    self.lastOpenedBrandIDRaw = lastOpenedBrandIDRaw
    self.startupModeRaw = startupModeRaw
    self.lastNavigationSnapshot = lastNavigationSnapshot
  }

  private enum CodingKeys: String, CodingKey {
    case formatVersion
    case brands
    case lastOpenedBrandIDRaw
    case startupModeRaw
    case lastNavigationSnapshot
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    formatVersion = try container.decode(Int.self, forKey: .formatVersion)
    brands = try container.decode([BrandPreference].self, forKey: .brands)
    lastOpenedBrandIDRaw = try container.decodeIfPresent(
      String.self,
      forKey: .lastOpenedBrandIDRaw
    )
    startupModeRaw = try container.decodeIfPresent(String.self, forKey: .startupModeRaw)
    // Navigation convenience state must never make the authoritative brand preferences unreadable.
    // A newer route kind or scope is discarded independently and startup safely returns to Home.
    lastNavigationSnapshot = try? container.decodeIfPresent(
      AppNavigationSnapshot.self,
      forKey: .lastNavigationSnapshot
    )
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(formatVersion, forKey: .formatVersion)
    try container.encode(brands, forKey: .brands)
    try container.encodeIfPresent(lastOpenedBrandIDRaw, forKey: .lastOpenedBrandIDRaw)
    try container.encodeIfPresent(startupModeRaw, forKey: .startupModeRaw)
    try container.encodeIfPresent(lastNavigationSnapshot, forKey: .lastNavigationSnapshot)
  }

  var startupMode: AppStartupMode {
    AppStartupMode(rawValue: startupModeRaw ?? "") ?? .alwaysFridge
  }

  mutating func setStartupMode(_ mode: AppStartupMode) {
    startupModeRaw = mode.rawValue
  }

  mutating func recordNavigationSnapshot(_ snapshot: AppNavigationSnapshot) {
    lastNavigationSnapshot = snapshot
    if case .brand(let brandID) = snapshot.scope {
      lastOpenedBrandIDRaw = brandID.rawValue
    } else if let brandID = snapshot.path.last?.brandID {
      lastOpenedBrandIDRaw = brandID.rawValue
    }
  }

  // Portable brand intent is projected independently so a local navigation write never republishes
  // the brand payload. The versioned wrapper also gives the V1 combined file a safe migration target.
  var portableDocument: PortableBrandPreferencesDocument {
    PortableBrandPreferencesDocument(brands: brands)
  }

  // Startup and restoration choices deliberately remain device-local on iPhone and macOS.
  var deviceLocalDocument: DeviceLocalPreferencesDocument {
    DeviceLocalPreferencesDocument(
      lastOpenedBrandIDRaw: lastOpenedBrandIDRaw,
      startupModeRaw: startupModeRaw,
      lastNavigationSnapshot: lastNavigationSnapshot
    )
  }

  init(
    portableDocument: PortableBrandPreferencesDocument,
    deviceLocalDocument: DeviceLocalPreferencesDocument
  ) {
    self.init(
      brands: portableDocument.brands,
      lastOpenedBrandIDRaw: deviceLocalDocument.lastOpenedBrandIDRaw,
      startupModeRaw: deviceLocalDocument.startupModeRaw,
      lastNavigationSnapshot: deviceLocalDocument.lastNavigationSnapshot
    )
  }

  // The ordinary default is deliberately empty. Compatibility tests and migrations that need the
  // historical two-brand seed must opt into legacySeedDocument() explicitly.
  static func defaultDocument(
    registry: BrandRegistry = .supported,
    legacyThemeRawID: String? = nil
  ) -> BrandPreferencesDocument {
    newInstallDocument()
  }

  static func legacySeedDocument(
    registry: BrandRegistry = .legacyCompatibility,
    legacyThemeRawID: String? = nil
  ) -> BrandPreferencesDocument {
    let entries = registry.allBrands.map { definition in
      let isMonster = definition.id == .monsterEnergy
      return BrandPreference(
        brandIDRaw: definition.id.rawValue,
        isEnabled: isMonster,
        isVisibleInFridge: isMonster,
        logicalOrder: definition.defaultOrder,
        // Nil always means inherit the global theme. The legacy global value remains in AppStorage
        // and is not copied into a per-brand override during preference creation or repair.
        selectedThemeRawID: nil,
        selectedCanDesignRawID: CanDesignPreset.defaultValue.rawValue,
        selectedCanDesignSecondaryColourRawID: CanDesignSecondaryColour.defaultValue.rawValue,
        showsCanTexture: false,
        showsStories: true,
        displayName: definition.displayName,
        colourHex: definition.fallbackVisual.accentHex,
        symbolName: nil,
        customEmoji: nil,
        brandDescription: nil,
        createdAt: nil,
        updatedAt: nil
      )
    }
    return BrandPreferencesDocument(brands: entries)
  }

  // A brand-new installation starts neutral and creates brands only after an explicit user action.
  static func newInstallDocument() -> BrandPreferencesDocument {
    BrandPreferencesDocument(brands: [])
  }

  var orderedBrands: [BrandPreference] {
    brands.sorted { lhs, rhs in
      if lhs.logicalOrder != rhs.logicalOrder { return lhs.logicalOrder < rhs.logicalOrder }
      return lhs.brandIDRaw < rhs.brandIDRaw
    }
  }

  // Counts deliberately include every saved user-created brand. The legacy registry only supplies
  // migration metadata and must not make a custom brand disappear from the Settings summary.
  var enabledBrandCount: Int {
    brands.count(where: \.isEnabled)
  }

  var visibleBrandCount: Int {
    brands.count { $0.isEnabled && $0.isVisibleInFridge }
  }

  func preference(for brandID: BrandID) -> BrandPreference? {
    brands.first { $0.brandIDRaw == brandID.rawValue }
  }

  func displayName(for brandID: BrandID, registry: BrandRegistry = .supported) -> String {
    preference(for: brandID)?.resolvedDisplayName(registry: registry)
      ?? registry.definition(for: brandID)?.displayName
      ?? "Unknown brand"
  }

  func fallbackVisual(for brandID: BrandID, registry: BrandRegistry = .supported)
    -> BrandFallbackVisual
  {
    preference(for: brandID)?.resolvedFallbackVisual(registry: registry)
      ?? registry.definition(for: brandID)?.fallbackVisual
      ?? .unknown
  }

  func displaySettings(for brandID: BrandID) -> BrandDisplaySettings {
    preference(for: brandID)?.resolvedDisplaySettings
      ?? BrandDisplaySettings(showsCanTexture: false, showsStories: true)
  }

  // Resolution happens once per brand summary or settings preview rather than once per decorative
  // shelf can, keeping fridge rendering inexpensive even when many user-created brands exist.
  func canDesign(for brandID: BrandID) -> CanDesignPreset {
    CanDesignPreset.resolve(preference(for: brandID)?.selectedCanDesignRawID)
  }

  func canDesignSecondaryColour(for brandID: BrandID) -> CanDesignSecondaryColour {
    // Resolve once at the brand boundary so every shelf can receives a cheap enum instead of
    // repeatedly parsing the same open persistence value during SwiftUI rendering.
    CanDesignSecondaryColour.resolve(
      preference(for: brandID)?.selectedCanDesignSecondaryColourRawID
    )
  }

  var needsLegacyDisplaySettingsMigration: Bool {
    brands.contains { $0.showsCanTexture == nil || $0.showsStories == nil }
  }

  func resolution(for brandID: BrandID, registry: BrandRegistry = .supported) -> BrandResolution {
    if let definition = preference(for: brandID)?.userManagedDefinition(registry: registry) {
      return .known(definition)
    }
    return registry.resolve(brandID)
  }

  func supports(_ capability: BrandCapability, for brandID: BrandID) -> Bool {
    guard case .known(let definition) = resolution(for: brandID) else { return false }
    return definition.supports(capability)
  }

  @discardableResult
  mutating func addBrand(_ draft: UserBrandDraft, now: Date = .now) throws -> BrandID {
    let name = try draft.validatedName()
    let id = BrandID(rawValue: UUID().uuidString.lowercased())
    brands.append(
      BrandPreference(
        brandIDRaw: id.rawValue,
        isEnabled: draft.isEnabled,
        isVisibleInFridge: draft.isEnabled,
        logicalOrder: brands.count,
        selectedCanDesignRawID: CanDesignPreset.defaultValue.rawValue,
        selectedCanDesignSecondaryColourRawID: CanDesignSecondaryColour.defaultValue.rawValue,
        showsCanTexture: false,
        showsStories: true,
        displayName: name,
        colourHex: draft.colourHex,
        symbolName: draft.symbolName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
        customEmoji: draft.customEmoji?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
        brandDescription: draft.brandDescription?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
        defaultShelfStyleRaw: draft.defaultShelfStyleRaw,
        createdAt: now,
        updatedAt: now
      )
    )
    return id
  }

  mutating func updateBrand(_ brandID: BrandID, with draft: UserBrandDraft, now: Date = .now) throws {
    guard let index = index(for: brandID) else { throw UserBrandValidationError.missingBrand }
    brands[index].displayName = try draft.validatedName()
    brands[index].colourHex = draft.colourHex
    brands[index].symbolName = draft.symbolName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    brands[index].customEmoji = draft.customEmoji?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    brands[index].brandDescription = draft.brandDescription?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    brands[index].defaultShelfStyleRaw = draft.defaultShelfStyleRaw
    brands[index].updatedAt = now
    setEnabled(draft.isEnabled, for: brandID)
  }

  mutating func removeBrand(_ brandID: BrandID) {
    brands.removeAll { $0.id == brandID }
    setLogicalOrder(orderedBrands.map(\.id))
    if lastOpenedBrandIDRaw == brandID.rawValue { lastOpenedBrandIDRaw = nil }
    if lastNavigationSnapshot?.scope.brandID == brandID { lastNavigationSnapshot = nil }
  }

  mutating func setEnabled(_ enabled: Bool, for brandID: BrandID) {
    guard let index = index(for: brandID) else { return }
    brands[index].isEnabled = enabled
    if !enabled {
      // Disabled is always also absent from the fridge; re-enabling remains hidden until the user
      // explicitly chooses visibility, keeping the two settings meaningfully distinct.
      brands[index].isVisibleInFridge = false
    }
  }

  mutating func setVisibleInFridge(_ visible: Bool, for brandID: BrandID) {
    guard let index = index(for: brandID), brands[index].isEnabled else { return }
    brands[index].isVisibleInFridge = visible
  }

  mutating func setSelectedThemeRawID(_ themeRawID: String?, for brandID: BrandID) {
    guard let index = index(for: brandID) else { return }
    // Nil means follow the global theme. Unknown non-empty IDs are preserved so a
    // preference written by a newer Sipped version survives a temporary downgrade.
    brands[index].selectedThemeRawID = themeRawID?.isEmpty == true ? nil : themeRawID
  }

  mutating func setSelectedCanDesignRawID(_ designRawID: String, for brandID: BrandID) {
    guard let index = index(for: brandID) else { return }
    // An empty picker value has no useful future meaning, so it receives the same safe default as a
    // migrated brand. Unknown non-empty identifiers are deliberately retained for downgrade safety.
    brands[index].selectedCanDesignRawID = designRawID.isEmpty
      ? CanDesignPreset.defaultValue.rawValue
      : designRawID
  }

  mutating func setSelectedCanDesignSecondaryColourRawID(
    _ colourRawID: String,
    for brandID: BrandID
  ) {
    guard let index = index(for: brandID) else { return }
    // Keep unknown non-empty identifiers for downgrade safety, but normalise an empty picker value
    // to the same adaptive default used for new and migrated brands.
    brands[index].selectedCanDesignSecondaryColourRawID = colourRawID.isEmpty
      ? CanDesignSecondaryColour.defaultValue.rawValue
      : colourRawID
  }

  mutating func setShowsCanTexture(_ isShown: Bool, for brandID: BrandID) {
    guard let index = index(for: brandID) else { return }
    brands[index].showsCanTexture = isShown
  }

  mutating func setShowsStories(_ isShown: Bool, for brandID: BrandID) {
    guard let index = index(for: brandID) else { return }
    brands[index].showsStories = isShown
  }

  func migratingLegacyDisplaySettings(
    from records: [LegacyBrandDisplayRecord]
  ) -> BrandPreferencesDocument {
    var migrated = self
    let recordsByBrand = Dictionary(grouping: records, by: \.brandID)

    for index in migrated.brands.indices {
      let brandRecords = recordsByBrand[migrated.brands[index].id] ?? []
      if migrated.brands[index].showsCanTexture == nil {
        // If any can previously showed the texture marker, keeping it visible at brand level
        // preserves that information while making the result consistent across the collection.
        migrated.brands[index].showsCanTexture = brandRecords.contains(
          where: \.hadCanTextureEnabled
        )
      }
      if migrated.brands[index].showsStories == nil {
        // An empty brand follows the historical Story-on default. Otherwise, one enabled record
        // is enough to preserve access to the brand's existing story content.
        migrated.brands[index].showsStories = brandRecords.isEmpty
          || brandRecords.contains(where: \.hadStoriesEnabled)
      }
    }
    return migrated
  }

  mutating func setLogicalOrder(_ orderedBrandIDs: [BrandID]) {
    let supplied = Set(orderedBrandIDs.map(\.rawValue))
    let remaining = orderedBrands.filter { !supplied.contains($0.brandIDRaw) }.map(\.id)
    for (order, brandID) in (orderedBrandIDs + remaining).enumerated() {
      guard let index = index(for: brandID) else { continue }
      brands[index].logicalOrder = order
    }
  }

  mutating func move(_ brandID: BrandID, by offset: Int) {
    var ids = orderedBrands.map(\.id)
    guard let source = ids.firstIndex(of: brandID) else { return }
    let destination = min(max(source + offset, ids.startIndex), ids.index(before: ids.endIndex))
    guard source != destination else { return }
    let moved = ids.remove(at: source)
    ids.insert(moved, at: destination)
    setLogicalOrder(ids)
  }

  func repaired(
    registry: BrandRegistry = .legacyCompatibility,
    legacyThemeRawID: String? = nil
  ) -> BrandPreferencesDocument {
    let source = brands.enumerated().filter {
      !$0.element.brandIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var seen: Set<String> = []
    var retained: [(sourceIndex: Int, preference: BrandPreference)] = []

    for (sourceIndex, var preference) in source {
      // First occurrence wins deterministically when a malformed document repeats a stable ID.
      guard seen.insert(preference.brandIDRaw).inserted else { continue }
      if !preference.isEnabled { preference.isVisibleInFridge = false }
      if preference.selectedThemeRawID?.isEmpty == true { preference.selectedThemeRawID = nil }
      if preference.selectedCanDesignRawID?.isEmpty != false {
        // Existing v1 files decode the newly optional field as nil. Repairing the in-memory
        // document gives every existing brand an explicit, deterministic design without touching
        // identity, collection data, statistics, order or any other saved preference.
        preference.selectedCanDesignRawID = CanDesignPreset.defaultValue.rawValue
      }
      if preference.selectedCanDesignSecondaryColourRawID?.isEmpty != false {
        // Pre-feature documents have no second-colour field. Adaptive monochrome most closely
        // matches the previous white/black decoration and remains legible in both appearances.
        preference.selectedCanDesignSecondaryColourRawID =
          CanDesignSecondaryColour.defaultValue.rawValue
      }
      // Old preference files stored presentation only in BrandRegistry. Copy it into the durable
      // entry exactly once so the historical brands become ordinary editable user brands.
      if preference.displayName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false,
        let legacy = registry.definition(for: preference.id)
      {
        preference.displayName = legacy.displayName
        preference.colourHex = preference.colourHex ?? legacy.fallbackVisual.accentHex
      }
      retained.append((sourceIndex, preference))
    }

    retained.sort { lhs, rhs in
      if lhs.preference.logicalOrder != rhs.preference.logicalOrder {
        return lhs.preference.logicalOrder < rhs.preference.logicalOrder
      }
      if lhs.sourceIndex != rhs.sourceIndex { return lhs.sourceIndex < rhs.sourceIndex }
      let lhsDefault = registry.definition(for: lhs.preference.id)?.defaultOrder ?? Int.max
      let rhsDefault = registry.definition(for: rhs.preference.id)?.defaultOrder ?? Int.max
      if lhsDefault != rhsDefault { return lhsDefault < rhsDefault }
      return lhs.preference.brandIDRaw < rhs.preference.brandIDRaw
    }

    let normalised = retained.enumerated().map { order, value in
      var preference = value.preference
      preference.logicalOrder = order
      return preference
    }
    let validLastOpened = lastOpenedBrandIDRaw.flatMap { candidate in
      normalised.contains(where: { $0.brandIDRaw == candidate }) ? candidate : nil
    }
    return BrandPreferencesDocument(
      brands: normalised,
      lastOpenedBrandIDRaw: validLastOpened,
      startupModeRaw: startupModeRaw,
      lastNavigationSnapshot: lastNavigationSnapshot
    )
  }

  private func index(for brandID: BrandID) -> Int? {
    brands.firstIndex { $0.brandIDRaw == brandID.rawValue }
  }
}

// Portable brand values remain a small versioned local document until V4 adoption. CloudKit uses
// one PortableBrandPreference model per entry, so independent remote edits do not replace this file.
nonisolated struct PortableBrandPreferencesDocument: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1

  var formatVersion: Int
  var brands: [BrandPreference]

  init(
    formatVersion: Int = currentFormatVersion,
    brands: [BrandPreference]
  ) {
    self.formatVersion = formatVersion
    self.brands = brands
  }
}

// Navigation and form-factor startup behaviour are stored in a local-only document. This type is
// intentionally absent from every SwiftData schema, including the CloudKit-compatible V4 schema.
nonisolated struct DeviceLocalPreferencesDocument: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1

  var formatVersion: Int
  var lastOpenedBrandIDRaw: String?
  var startupModeRaw: String?
  var lastNavigationSnapshot: AppNavigationSnapshot?

  init(
    formatVersion: Int = currentFormatVersion,
    lastOpenedBrandIDRaw: String? = nil,
    startupModeRaw: String? = nil,
    lastNavigationSnapshot: AppNavigationSnapshot? = nil
  ) {
    self.formatVersion = formatVersion
    self.lastOpenedBrandIDRaw = lastOpenedBrandIDRaw
    self.startupModeRaw = startupModeRaw
    self.lastNavigationSnapshot = lastNavigationSnapshot
  }

  private enum CodingKeys: String, CodingKey {
    case formatVersion
    case lastOpenedBrandIDRaw
    case startupModeRaw
    case lastNavigationSnapshot
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    formatVersion = try container.decode(Int.self, forKey: .formatVersion)
    lastOpenedBrandIDRaw = try container.decodeIfPresent(
      String.self,
      forKey: .lastOpenedBrandIDRaw
    )
    startupModeRaw = try container.decodeIfPresent(String.self, forKey: .startupModeRaw)
    // A future route may be unreadable without invalidating the rest of this device's settings.
    lastNavigationSnapshot = try? container.decodeIfPresent(
      AppNavigationSnapshot.self,
      forKey: .lastNavigationSnapshot
    )
  }
}

private extension String {
  nonisolated var nilIfEmpty: String? { isEmpty ? nil : self }
}

nonisolated enum BrandPreferencesDocumentError: LocalizedError, Equatable {
  case unsupportedVersion(Int)
  case verificationFailed
  case unresolvedLoadFailure
  case staleWrite

  var errorDescription: String? {
    switch self {
    case .unsupportedVersion(let version):
      "These brand settings use unsupported format version \(version). Update Sipped before editing them."
    case .verificationFailed:
      "Sipped could not verify the saved brand settings. Your previous file has been left in place."
    case .unresolvedLoadFailure:
      "Sipped could not read the existing brand settings, so it will not overwrite them."
    case .staleWrite:
      "Brand settings changed in another window. Close this editor and reopen it to use the latest settings."
    }
  }
}

// This pure migration removes only untouched rows that older releases generated automatically.
// Stable legacy IDs remain valid whenever real data or an explicit preference proves user intent.
nonisolated enum LegacyBuiltInBrandRetirement {
  struct Result: Equatable, Sendable {
    let preferences: BrandPreferencesDocument
    let layout: FridgeLayoutDocument
    let removedBrandIDs: Set<BrandID>
  }

  static func migrate(
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument,
    footprints: [BrandID: BrandDataFootprint],
    notificationBrandIDs: Set<BrandID>
  ) -> Result {
    let historical = BrandPreferencesDocument.legacySeedDocument()
    let historicalLayout = FridgeLayoutDocument.defaultDocument(preferences: historical)
    var migratedPreferences = preferences
    var removedBrandIDs: Set<BrandID> = []

    for brandID in [BrandID.monsterEnergy, .redBull] {
      guard let current = preferences.preference(for: brandID),
        let seed = historical.preference(for: brandID)
      else { continue }

      let hasModelData = footprints[brandID]?.hasPreservedData == true
      let hasNotificationHistory = notificationBrandIDs.contains(brandID)
      let currentPlacement = layout.placements.first { $0.id == brandID }
      let seedPlacement = historicalLayout.placements.first { $0.id == brandID }
      let hasCustomPlacement = currentPlacement != seedPlacement
      let hasMeaningfulPreference = !matchesUntouchedHistoricalSeed(current, seed: seed)

      guard !hasModelData, !hasNotificationHistory, !hasCustomPlacement,
        !hasMeaningfulPreference
      else { continue }

      removedBrandIDs.insert(brandID)
    }

    // Apply removals only after every row was compared against the same original ordering. Removing
    // Monster first must not renumber Red Bull and make that second untouched seed look customised.
    for brandID in removedBrandIDs {
      migratedPreferences.removeBrand(brandID)
    }

    let migratedLayout = FridgeLayoutDocument(
      formatVersion: layout.formatVersion,
      layoutVersion: layout.layoutVersion,
      placements: layout.placements.filter { !removedBrandIDs.contains($0.id) }
    )
    return Result(
      preferences: migratedPreferences,
      layout: migratedLayout,
      removedBrandIDs: removedBrandIDs
    )
  }

  // Older preference files omitted display fields that were later given the same generated
  // defaults. Normalising only those historically absent values prevents an untouched row from
  // being preserved merely because it crossed a file-format boundary.
  private static func matchesUntouchedHistoricalSeed(
    _ current: BrandPreference,
    seed: BrandPreference
  ) -> Bool {
    var normalised = current
    normalised.displayName = normalised.displayName ?? seed.displayName
    normalised.colourHex = normalised.colourHex ?? seed.colourHex
    normalised.selectedCanDesignRawID =
      normalised.selectedCanDesignRawID ?? CanDesignPreset.defaultValue.rawValue
    normalised.selectedCanDesignSecondaryColourRawID =
      normalised.selectedCanDesignSecondaryColourRawID
      ?? CanDesignSecondaryColour.defaultValue.rawValue
    normalised.showsCanTexture = normalised.showsCanTexture ?? false
    normalised.showsStories = normalised.showsStories ?? true
    return normalised == seed
  }
}
