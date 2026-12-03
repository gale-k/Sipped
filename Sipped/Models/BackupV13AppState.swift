import Foundation

// V13 has one schema version but several explicit privacy scopes. A selected brand is carried as
// data rather than encoded into a filename, so restore validation never guesses scope from copy.
nonisolated enum BackupExportKind: String, Codable, CaseIterable, Hashable, Sendable {
  case completeApp = "complete-app"
  case selectedBrand = "selected-brand"
  case preferencesOnly = "preferences-only"
}

nonisolated struct BackupExportScope: Codable, Equatable, Hashable, Sendable {
  static let currentFormatVersion = 1

  var formatVersion: Int = currentFormatVersion
  var kind: BackupExportKind
  var selectedBrandIDRaw: String?

  init(kind: BackupExportKind, selectedBrandIDRaw: String? = nil) {
    self.kind = kind
    self.selectedBrandIDRaw = selectedBrandIDRaw
  }

  func validated() throws -> BackupExportScope {
    guard formatVersion == Self.currentFormatVersion else {
      throw BackupV13AppStateError.unsupportedScopeVersion(formatVersion)
    }
    switch kind {
    case .selectedBrand:
      guard let selectedBrandIDRaw,
        !selectedBrandIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else { throw BackupV13AppStateError.missingSelectedBrand }
    case .completeApp, .preferencesOnly:
      guard selectedBrandIDRaw == nil else {
        throw BackupV13AppStateError.unexpectedSelectedBrand
      }
    }
    return self
  }
}

// Runtime selection is intentionally separate from the Codable metadata. This makes it impossible
// for the exporter to construct a selected-brand archive without a concrete stable BrandID.
nonisolated enum BackupExportSelection: Equatable, Hashable, Sendable {
  case completeApp
  case selectedBrand(BrandID)
  case preferencesOnly

  var scope: BackupExportScope {
    switch self {
    case .completeApp:
      BackupExportScope(kind: .completeApp)
    case .selectedBrand(let brandID):
      BackupExportScope(kind: .selectedBrand, selectedBrandIDRaw: brandID.rawValue)
    case .preferencesOnly:
      BackupExportScope(kind: .preferencesOnly)
    }
  }

  var selectedBrandID: BrandID? {
    guard case .selectedBrand(let brandID) = self else { return nil }
    return brandID
  }
}

// This frozen v13 payload predates the CloudKit preference split and still carries several
// device-local presentation and notification choices. Issue #153 owns a separately versioned backup
// change; V4 capture never uses this mixed document. OS authorisation and app icon remain absent.
nonisolated struct BackupAppSettings: Codable, Equatable, Sendable {
  static let currentFormatVersion = 2

  var formatVersion: Int = currentFormatVersion
  var defaultEstimatedPrice: Double
  var defaultSizeRaw: String
  // The encoded versioned document keeps per-brand starter values portable without changing the
  // frozen collection schema or making older settings payloads fail to decode.
  var brandDefaultsData: Data?
  var globalThemeRaw: String
  var themeModeRaw: String
  var appearanceModeRaw: String
  var fridgeHomeStyleRaw: String
  var detailHeaderLayoutRaw: String
  var reduceBackgroundMotion: Bool
  var imageTintEnabled: Bool
  var imageTintIntensity: Double
  var collectionShelfViewEnabled: Bool
  var collectionShelfFavouriteColourRaw: String
  var showFlavourTagCloud: Bool
  var normalAchievementNotificationsEnabled: Bool
  var sillyAchievementNotificationsEnabled: Bool
  var homeBaseLocationID: String
  var dailyAppearanceEnabled: Bool
  var dailyAppearanceStateData: Data?
  // Context presets are portable preferences. Drink-level mood/occasion arrays remain in the
  // collection payload, so this optional field adds catalogue backup without a format bump.
  var contextTagCatalogueData: Data?

  // Keep construction explicit so tests and migrations can build a complete portable settings
  // value while the two daily-appearance fields remain optional for older call sites.
  init(
    formatVersion: Int = currentFormatVersion,
    defaultEstimatedPrice: Double,
    defaultSizeRaw: String,
    brandDefaultsData: Data? = nil,
    globalThemeRaw: String,
    themeModeRaw: String,
    appearanceModeRaw: String,
    fridgeHomeStyleRaw: String = FridgeHomeStyle.defaultValue.rawValue,
    detailHeaderLayoutRaw: String,
    reduceBackgroundMotion: Bool,
    imageTintEnabled: Bool,
    imageTintIntensity: Double,
    collectionShelfViewEnabled: Bool,
    collectionShelfFavouriteColourRaw: String,
    showFlavourTagCloud: Bool,
    normalAchievementNotificationsEnabled: Bool,
    sillyAchievementNotificationsEnabled: Bool,
    homeBaseLocationID: String,
    dailyAppearanceEnabled: Bool = false,
    dailyAppearanceStateData: Data? = nil,
    contextTagCatalogueData: Data? = nil
  ) {
    self.formatVersion = formatVersion
    self.defaultEstimatedPrice = defaultEstimatedPrice
    self.defaultSizeRaw = defaultSizeRaw
    self.brandDefaultsData = brandDefaultsData
    self.globalThemeRaw = globalThemeRaw
    self.themeModeRaw = themeModeRaw
    self.appearanceModeRaw = appearanceModeRaw
    self.fridgeHomeStyleRaw = fridgeHomeStyleRaw
    self.detailHeaderLayoutRaw = detailHeaderLayoutRaw
    self.reduceBackgroundMotion = reduceBackgroundMotion
    self.imageTintEnabled = imageTintEnabled
    self.imageTintIntensity = imageTintIntensity
    self.collectionShelfViewEnabled = collectionShelfViewEnabled
    self.collectionShelfFavouriteColourRaw = collectionShelfFavouriteColourRaw
    self.showFlavourTagCloud = showFlavourTagCloud
    self.normalAchievementNotificationsEnabled = normalAchievementNotificationsEnabled
    self.sillyAchievementNotificationsEnabled = sillyAchievementNotificationsEnabled
    self.homeBaseLocationID = homeBaseLocationID
    self.dailyAppearanceEnabled = dailyAppearanceEnabled
    self.dailyAppearanceStateData = dailyAppearanceStateData
    self.contextTagCatalogueData = contextTagCatalogueData
  }

  private enum CodingKeys: String, CodingKey {
    case formatVersion
    case defaultEstimatedPrice
    case defaultSizeRaw
    case brandDefaultsData
    case globalThemeRaw
    case themeModeRaw
    case appearanceModeRaw
    case fridgeHomeStyleRaw
    case detailHeaderLayoutRaw
    case reduceBackgroundMotion
    case imageTintEnabled
    case imageTintIntensity
    case collectionShelfViewEnabled
    case collectionShelfFavouriteColourRaw
    case showFlavourTagCloud
    case normalAchievementNotificationsEnabled
    case sillyAchievementNotificationsEnabled
    case homeBaseLocationID
    case dailyAppearanceEnabled
    case dailyAppearanceStateData
    case contextTagCatalogueData
  }

  // Version-one backups predate daily randomisation. Decode their missing fields as disabled so
  // existing archives remain importable without changing any of their manual appearance choices.
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    formatVersion = try container.decode(Int.self, forKey: .formatVersion)
    defaultEstimatedPrice = try container.decode(Double.self, forKey: .defaultEstimatedPrice)
    defaultSizeRaw = try container.decode(String.self, forKey: .defaultSizeRaw)
    brandDefaultsData = try container.decodeIfPresent(Data.self, forKey: .brandDefaultsData)
    globalThemeRaw = try container.decode(String.self, forKey: .globalThemeRaw)
    themeModeRaw = try container.decode(String.self, forKey: .themeModeRaw)
    appearanceModeRaw = try container.decode(String.self, forKey: .appearanceModeRaw)
    // Backups written before Display Fridge safely retain the established Legacy Fridge default.
    fridgeHomeStyleRaw = try container.decodeIfPresent(
      String.self,
      forKey: .fridgeHomeStyleRaw
    ) ?? FridgeHomeStyle.defaultValue.rawValue
    detailHeaderLayoutRaw = try container.decode(String.self, forKey: .detailHeaderLayoutRaw)
    reduceBackgroundMotion = try container.decode(Bool.self, forKey: .reduceBackgroundMotion)
    imageTintEnabled = try container.decode(Bool.self, forKey: .imageTintEnabled)
    imageTintIntensity = try container.decode(Double.self, forKey: .imageTintIntensity)
    collectionShelfViewEnabled = try container.decode(
      Bool.self,
      forKey: .collectionShelfViewEnabled
    )
    collectionShelfFavouriteColourRaw = try container.decode(
      String.self,
      forKey: .collectionShelfFavouriteColourRaw
    )
    showFlavourTagCloud = try container.decode(Bool.self, forKey: .showFlavourTagCloud)
    normalAchievementNotificationsEnabled = try container.decode(
      Bool.self,
      forKey: .normalAchievementNotificationsEnabled
    )
    sillyAchievementNotificationsEnabled = try container.decode(
      Bool.self,
      forKey: .sillyAchievementNotificationsEnabled
    )
    homeBaseLocationID = try container.decode(String.self, forKey: .homeBaseLocationID)
    dailyAppearanceEnabled = try container.decodeIfPresent(
      Bool.self,
      forKey: .dailyAppearanceEnabled
    ) ?? false
    dailyAppearanceStateData = try container.decodeIfPresent(
      Data.self,
      forKey: .dailyAppearanceStateData
    )
    contextTagCatalogueData = try container.decodeIfPresent(
      Data.self,
      forKey: .contextTagCatalogueData
    )
  }

  @MainActor
  static func snapshot(defaults: UserDefaults = .standard) -> BackupAppSettings {
    BackupAppSettings(
      defaultEstimatedPrice: defaults.object(forKey: Can.defaultEstimatedPriceKey) as? Double ?? 2,
      defaultSizeRaw: defaults.string(forKey: Can.defaultSizeKey) ?? CanSize.ml500.rawValue,
      brandDefaultsData: defaults.data(forKey: BrandDefaultsStore.storageKey),
      globalThemeRaw: defaults.string(forKey: SippedAppTheme.storageKey)
        ?? SippedAppTheme.classic.rawValue,
      themeModeRaw: defaults.string(forKey: SippedThemeMode.storageKey)
        ?? SippedThemeMode.constant.rawValue,
      appearanceModeRaw: defaults.string(forKey: SippedAppearanceMode.storageKey)
        ?? SippedAppearanceMode.system.rawValue,
      fridgeHomeStyleRaw: defaults.string(forKey: FridgeHomeStyle.storageKey)
        ?? FridgeHomeStyle.defaultValue.rawValue,
      detailHeaderLayoutRaw: defaults.string(forKey: DrinkDetailHeaderLayout.storageKey)
        ?? DrinkDetailHeaderLayout.fullHero.rawValue,
      reduceBackgroundMotion: defaults.bool(forKey: SippedBackgroundMotionPreference.storageKey),
      imageTintEnabled: defaults.bool(forKey: SippedImageTintPreference.enabledStorageKey),
      imageTintIntensity: defaults.object(forKey: SippedImageTintPreference.intensityStorageKey)
        as? Double ?? 0.25,
      collectionShelfViewEnabled: defaults.bool(forKey: CollectionShelfPreference.storageKey),
      collectionShelfFavouriteColourRaw: defaults.string(
        forKey: CollectionShelfFavouriteColour.storageKey
      ) ?? CollectionShelfFavouriteColour.defaultValue.rawValue,
      showFlavourTagCloud: defaults.object(forKey: FlavourTagCloudPreference.storageKey)
        as? Bool ?? true,
      normalAchievementNotificationsEnabled: defaults.bool(
        forKey: AchievementNotificationPreference.normalEnabledKey
      ),
      sillyAchievementNotificationsEnabled: defaults.bool(
        forKey: AchievementNotificationPreference.sillyEnabledKey
      ),
      homeBaseLocationID: defaults.string(forKey: ExpeditionHomeBasePreference.storageKey) ?? "",
      dailyAppearanceEnabled: defaults.bool(forKey: DailyAppearanceController.enabledStorageKey),
      dailyAppearanceStateData: defaults.data(forKey: DailyAppearanceController.stateStorageKey),
      contextTagCatalogueData: defaults.data(forKey: ContextTagCatalogueStore.storageKey)
    )
  }

  func validated() throws -> BackupAppSettings {
    // Version one contains every earlier setting and is upgraded in memory by supplying the new
    // daily fields' safe disabled defaults during decoding.
    guard formatVersion == 1 || formatVersion == Self.currentFormatVersion else {
      throw BackupV13AppStateError.unsupportedSettingsVersion(formatVersion)
    }
    guard defaultEstimatedPrice.isFinite, defaultEstimatedPrice >= 0 else {
      throw BackupV13AppStateError.invalidSetting("default estimated price")
    }
    guard imageTintIntensity.isFinite, (0...1).contains(imageTintIntensity) else {
      throw BackupV13AppStateError.invalidSetting("image tint intensity")
    }
    if let contextTagCatalogueData {
      guard let decoded = try? JSONDecoder().decode(
        ContextTagCatalogueDocument.self,
        from: contextTagCatalogueData
      ), (try? decoded.validated()) != nil else {
        throw BackupV13AppStateError.invalidSetting("context tag catalogue")
      }
    }
    if let brandDefaultsData {
      do {
        _ = try BrandDefaultsStore.decode(brandDefaultsData)
      } catch {
        throw BackupV13AppStateError.invalidSetting("brand defaults")
      }
    }
    for (name, value) in [
      ("default size", defaultSizeRaw),
      ("global theme", globalThemeRaw),
      ("theme mode", themeModeRaw),
      ("appearance mode", appearanceModeRaw),
      ("fridge style", fridgeHomeStyleRaw),
      ("detail header layout", detailHeaderLayoutRaw),
      ("shelf favourite colour", collectionShelfFavouriteColourRaw),
    ] where value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      throw BackupV13AppStateError.invalidSetting(name)
    }
    // A non-empty Home Base must be a current stable location identity. Unknown theme IDs remain
    // portable for future app versions, but an invalid location would change expedition meaning.
    if !homeBaseLocationID.isEmpty,
      ExpeditionLocationCatalogue.location(id: homeBaseLocationID) == nil
    {
      throw BackupV13AppStateError.invalidSetting("Home Base")
    }
    var upgraded = self
    upgraded.formatVersion = Self.currentFormatVersion
    return upgraded
  }

  @MainActor
  fileprivate func portableSeeds() throws -> [PortableAppPreferenceSeed] {
    // Version 13 stored a mix of portable and device-local settings in one document. Convert only
    // the portable subset into the same logical records used by current backups.
    let value = try validated()
    var values: [String: PortablePreferenceValueDocument] = [
      Can.defaultEstimatedPriceKey: .decimal(value.defaultEstimatedPrice),
      Can.defaultSizeKey: .text(value.defaultSizeRaw),
      SippedAppTheme.storageKey: .text(value.globalThemeRaw),
      SippedThemeMode.storageKey: .text(value.themeModeRaw),
      FridgeHomeStyle.storageKey: .text(value.fridgeHomeStyleRaw),
      SippedImageTintPreference.enabledStorageKey: .boolean(value.imageTintEnabled),
      SippedImageTintPreference.intensityStorageKey: .decimal(value.imageTintIntensity),
      CollectionShelfPreference.storageKey: .boolean(value.collectionShelfViewEnabled),
      CollectionShelfFavouriteColour.storageKey: .text(value.collectionShelfFavouriteColourRaw),
      FlavourTagCloudPreference.storageKey: .boolean(value.showFlavourTagCloud),
      ExpeditionHomeBasePreference.storageKey: .text(value.homeBaseLocationID),
      DailyAppearanceController.enabledStorageKey: .boolean(value.dailyAppearanceEnabled),
    ]
    values[ContextTagCatalogueStore.storageKey] = value.contextTagCatalogueData.map(PortablePreferenceValueDocument.binary)
    for entry in try BrandDefaultsStore.decode(value.brandDefaultsData).entries {
      values[PortableAppPreferenceKey.brandDefault(brandIDRaw: entry.brandIDRaw)] = .brandDefault(entry.values)
    }
    return try values.map { try PortableAppPreferenceSeed(keyRaw: $0.key, value: $0.value) }
  }

  @MainActor
  func publishDeviceLocalValues(to defaults: UserDefaults) {
    // Legacy restore can republish these values on this device. They never enter a managed row.
    defaults.set(appearanceModeRaw, forKey: SippedAppearanceMode.storageKey)
    defaults.set(detailHeaderLayoutRaw, forKey: DrinkDetailHeaderLayout.storageKey)
    defaults.set(reduceBackgroundMotion, forKey: SippedBackgroundMotionPreference.storageKey)
    defaults.set(normalAchievementNotificationsEnabled, forKey: AchievementNotificationPreference.normalEnabledKey)
    defaults.set(sillyAchievementNotificationsEnabled, forKey: AchievementNotificationPreference.sillyEnabledKey)
    if let dailyAppearanceStateData {
      defaults.set(dailyAppearanceStateData, forKey: DailyAppearanceController.stateStorageKey)
    } else {
      defaults.removeObject(forKey: DailyAppearanceController.stateStorageKey)
    }
  }

  @MainActor
  func apply(to defaults: UserDefaults = .standard) throws {
    let value = try validated()
    defaults.set(value.defaultEstimatedPrice, forKey: Can.defaultEstimatedPriceKey)
    defaults.set(value.defaultSizeRaw, forKey: Can.defaultSizeKey)
    if let brandDefaultsData = value.brandDefaultsData {
      defaults.set(brandDefaultsData, forKey: BrandDefaultsStore.storageKey)
    } else {
      defaults.removeObject(forKey: BrandDefaultsStore.storageKey)
    }
    defaults.set(value.globalThemeRaw, forKey: SippedAppTheme.storageKey)
    defaults.set(value.themeModeRaw, forKey: SippedThemeMode.storageKey)
    defaults.set(value.appearanceModeRaw, forKey: SippedAppearanceMode.storageKey)
    defaults.set(value.fridgeHomeStyleRaw, forKey: FridgeHomeStyle.storageKey)
    defaults.set(value.detailHeaderLayoutRaw, forKey: DrinkDetailHeaderLayout.storageKey)
    defaults.set(value.reduceBackgroundMotion, forKey: SippedBackgroundMotionPreference.storageKey)
    defaults.set(value.imageTintEnabled, forKey: SippedImageTintPreference.enabledStorageKey)
    defaults.set(value.imageTintIntensity, forKey: SippedImageTintPreference.intensityStorageKey)
    defaults.set(value.collectionShelfViewEnabled, forKey: CollectionShelfPreference.storageKey)
    defaults.set(
      value.collectionShelfFavouriteColourRaw,
      forKey: CollectionShelfFavouriteColour.storageKey
    )
    defaults.set(value.showFlavourTagCloud, forKey: FlavourTagCloudPreference.storageKey)
    defaults.set(
      value.normalAchievementNotificationsEnabled,
      forKey: AchievementNotificationPreference.normalEnabledKey
    )
    defaults.set(
      value.sillyAchievementNotificationsEnabled,
      forKey: AchievementNotificationPreference.sillyEnabledKey
    )
    defaults.set(value.homeBaseLocationID, forKey: ExpeditionHomeBasePreference.storageKey)
    defaults.set(value.dailyAppearanceEnabled, forKey: DailyAppearanceController.enabledStorageKey)
    if let dailyAppearanceStateData = value.dailyAppearanceStateData {
      defaults.set(dailyAppearanceStateData, forKey: DailyAppearanceController.stateStorageKey)
    } else {
      defaults.removeObject(forKey: DailyAppearanceController.stateStorageKey)
    }
    if let contextTagCatalogueData = value.contextTagCatalogueData {
      defaults.set(contextTagCatalogueData, forKey: ContextTagCatalogueStore.storageKey)
    } else {
      defaults.removeObject(forKey: ContextTagCatalogueStore.storageKey)
    }
    guard Self.snapshot(defaults: defaults) == value else {
      throw BackupV13AppStateError.invalidSetting("portable settings verification")
    }
  }
}

// V14 serialises only the allow-listed portable defaults. The deterministic sync ID proves the
// record belongs to its key and no CloudKit account, event, adoption or temporary state is present.
nonisolated struct BackupPortableAppPreference: Codable, Equatable, Sendable {
  let syncID: UUID
  let keyRaw: String
  let valueData: Data

  init(_ seed: PortableAppPreferenceSeed) {
    syncID = seed.syncID
    keyRaw = seed.keyRaw
    valueData = seed.valueData
  }

  var seed: PortableAppPreferenceSeed {
    get throws {
      try PortableAppPreferenceSeed(syncID: syncID, keyRaw: keyRaw, valueData: valueData)
    }
  }
}

nonisolated struct BackupPersonalisation: Codable, Equatable, Sendable {
  static let currentFormatVersion = 2

  var formatVersion: Int = currentFormatVersion
  var brandPreferences: BrandPreferencesDocument?
  var fridgeLayout: FridgeLayoutDocument?
  var appSettings: BackupAppSettings?
  var portableAppPreferences: [BackupPortableAppPreference]?

  init(
    formatVersion: Int = currentFormatVersion,
    brandPreferences: BrandPreferencesDocument? = nil,
    fridgeLayout: FridgeLayoutDocument? = nil,
    appSettings: BackupAppSettings? = nil,
    portableAppPreferences: [BackupPortableAppPreference]? = nil
  ) {
    self.formatVersion = formatVersion
    self.brandPreferences = brandPreferences
    self.fridgeLayout = fridgeLayout
    self.appSettings = appSettings
    self.portableAppPreferences = portableAppPreferences
  }

  func validated() throws -> BackupPersonalisation {
    guard formatVersion == 1 || formatVersion == Self.currentFormatVersion else {
      throw BackupV13AppStateError.unsupportedPersonalisationVersion(formatVersion)
    }
    if let brandPreferences,
      brandPreferences.formatVersion != BrandPreferencesDocument.currentFormatVersion
    {
      throw BackupV13AppStateError.invalidSetting("brand preferences version")
    }
    if let brandPreferences {
      let rawIDs = brandPreferences.brands.map(\.brandIDRaw)
      guard rawIDs.allSatisfy({
        !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }), Set(rawIDs).count == rawIDs.count else {
        throw BackupV13AppStateError.invalidSetting("brand preferences identity")
      }
    }
    _ = try fridgeLayout?.validated()
    _ = try appSettings?.validated()
    if let portableAppPreferences {
      let seeds = try portableAppPreferences.map { try $0.seed }
      guard Set(seeds.map(\.syncID)).count == seeds.count,
        Set(seeds.map(\.keyRaw)).count == seeds.count
      else {
        throw BackupV13AppStateError.invalidSetting("portable preference identity")
      }
    }
    return self
  }

  @MainActor
  func preparePortableAppPreferences(
    replacingMissing: Bool,
    defaults: UserDefaults
  ) throws -> PortableAppPreferenceProjection? {
    guard appSettings != nil || portableAppPreferences != nil else { return nil }
    let incoming = try (portableAppPreferences ?? []).map { try $0.seed }
    if replacingMissing, portableAppPreferences != nil {
      return try PortableAppPreferences.prepare(incoming,
        removingScalarKeys: PortableAppPreferenceKey.scalarKeys, replacesBrandDefaults: true,
        defaults: defaults)
    }
    let incomingKeys = Set(incoming.map(\.keyRaw))
    let legacySeeds = try (appSettings?.portableSeeds() ?? []).filter { !incomingKeys.contains($0.keyRaw) }
    let removedKeys: Set<String> = appSettings == nil ? [] : [ContextTagCatalogueStore.storageKey]
    return try PortableAppPreferences.prepare(legacySeeds + incoming,
      removingScalarKeys: removedKeys, replacesBrandDefaults: appSettings != nil, defaults: defaults)
  }

  func mergingBrandPreferences(
    into current: BrandPreferencesDocument,
    registry: BrandRegistry = .supported
  ) -> BrandPreferencesDocument {
    guard let imported = brandPreferences else { return current }
    var merged = current
    for var preference in imported.brands {
      if registry.definition(for: preference.id) == nil,
        preference.displayName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
      {
        // An old unknown entry with no user-managed metadata remains fail-closed. Explicitly saved
        // user-created brands include their name and are restored with their backed-up state.
        preference.isEnabled = false
        preference.isVisibleInFridge = false
      }
      if let index = merged.brands.firstIndex(where: {
        $0.brandIDRaw == preference.brandIDRaw
      }) {
        merged.brands[index] = preference
      } else {
        merged.brands.append(preference)
      }
    }
    if let lastOpenedBrandIDRaw = imported.lastOpenedBrandIDRaw {
      merged.lastOpenedBrandIDRaw = lastOpenedBrandIDRaw
    }
    if let startupModeRaw = imported.startupModeRaw {
      merged.startupModeRaw = startupModeRaw
    }
    if let lastNavigationSnapshot = imported.lastNavigationSnapshot {
      merged.lastNavigationSnapshot = lastNavigationSnapshot
    }
    return merged.repaired(registry: registry)
  }

  func mergingFridgeLayout(into current: FridgeLayoutDocument) throws -> FridgeLayoutDocument {
    guard let imported = fridgeLayout else { return current }
    var merged = current
    for placement in imported.placements {
      if let index = merged.placements.firstIndex(where: {
        $0.brandIDRaw == placement.brandIDRaw
      }) {
        merged.placements[index] = placement
      } else {
        merged.placements.append(placement)
      }
    }
    // The imported format is authoritative only for entries it carries. Local-only placements
    // remain untouched because backup restore is always a merge, never a whole-app replacement.
    return try merged.validated()
  }
}

nonisolated enum BackupV13AppStateError: LocalizedError, Equatable {
  case unsupportedScopeVersion(Int)
  case unsupportedSettingsVersion(Int)
  case unsupportedPersonalisationVersion(Int)
  case missingSelectedBrand
  case unexpectedSelectedBrand
  case invalidSetting(String)

  var errorDescription: String? {
    switch self {
    case .unsupportedScopeVersion(let version):
      "This backup uses unsupported scope version \(version)."
    case .unsupportedSettingsVersion(let version):
      "This backup uses unsupported settings version \(version)."
    case .unsupportedPersonalisationVersion(let version):
      "This backup uses unsupported personalisation version \(version)."
    case .missingSelectedBrand:
      "A selected-brand backup does not identify its brand."
    case .unexpectedSelectedBrand:
      "This backup type contains an unexpected selected brand."
    case .invalidSetting(let name):
      "This backup contains an invalid \(name) setting."
    }
  }
}
