import CryptoKit
import Foundation
import SwiftData

// Stable UUIDs are derived from an app-owned namespace and an opaque logical key. This makes
// independent migrations on two devices converge on one identity without relying on backupID or
// Swift's process-randomised Hasher.
nonisolated enum SippedPortablePreferenceIdentity {
  private static let namespace = "gale-k.sipped.portable-preferences.v1"

  static func brand(_ brandIDRaw: String) -> UUID {
    makeUUID(scope: "brand", key: SippedV4IdentityCanonicalizer.trimmed(brandIDRaw))
  }

  static func appPreference(_ keyRaw: String) -> UUID {
    makeUUID(scope: "app-preference", key: keyRaw)
  }

  static func fridgeLayout(roleRaw: String = "primary") -> UUID {
    makeUUID(scope: "fridge-layout", key: SippedV4IdentityCanonicalizer.trimmed(roleRaw))
  }

  private static func makeUUID(scope: String, key: String) -> UUID {
    let digest = SHA256.hash(data: Data("\(namespace)|\(scope)|\(key)".utf8))
    var bytes = Array(digest.prefix(16))
    // Mark the value as a name-derived UUID and set the RFC 4122 variant bits.
    bytes[6] = (bytes[6] & 0x0F) | 0x50
    bytes[8] = (bytes[8] & 0x3F) | 0x80
    return UUID(
      uuid: (
        bytes[0], bytes[1], bytes[2], bytes[3],
        bytes[4], bytes[5], bytes[6], bytes[7],
        bytes[8], bytes[9], bytes[10], bytes[11],
        bytes[12], bytes[13], bytes[14], bytes[15]
      ))
  }
}

// Each key is one independently editable CloudKit record. Dynamic brand-default keys append the
// opaque brand ID after the prefix, while all scalar settings retain their established disk key.
@MainActor
enum PortableAppPreferenceKey {
  static let brandDefaultPrefix = "\(BrandDefaultsStore.storageKey)/brand/"

  static let scalarKeys: Set<String> = [
    Can.defaultEstimatedPriceKey,
    Can.defaultSizeKey,
    SippedAppTheme.storageKey,
    SippedThemeMode.storageKey,
    SippedImageTintPreference.enabledStorageKey,
    SippedImageTintPreference.intensityStorageKey,
    FridgeHomeStyle.storageKey,
    CollectionShelfPreference.storageKey,
    CollectionShelfFavouriteColour.storageKey,
    FlavourTagCloudPreference.storageKey,
    FlavourTagCloudDisplayStyle.storageKey,
    WishlistFeaturePreference.storageKey,
    ExpeditionHomeBasePreference.storageKey,
    ContextTagCatalogueStore.storageKey,
    DailyAppearanceController.enabledStorageKey,
    SippedShareCardStyle.themeStorageKey,
    SippedShareCardAppearanceMode.storageKey,
  ]

  static func brandDefault(brandIDRaw: String) -> String {
    "\(brandDefaultPrefix)\(brandIDRaw)"
  }

  static func brandIDRaw(from keyRaw: String) -> String? {
    guard keyRaw.hasPrefix(brandDefaultPrefix) else { return nil }
    let value = String(keyRaw.dropFirst(brandDefaultPrefix.count))
    return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value
  }
}

// The payload is versioned independently from the V4 model. Exactly one typed value is populated,
// allowing new value kinds to be added without changing the CloudKit record's physical attributes.
nonisolated struct PortablePreferenceValueDocument: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1

  enum Kind: String, Codable, Sendable {
    case boolean
    case decimal
    case text
    case binary
    case brandDefault
  }

  var formatVersion: Int = currentFormatVersion
  var kindRaw: String
  var booleanValue: Bool?
  var decimalValue: Double?
  var textValue: String?
  var binaryValue: Data?
  var brandDefaultValue: BrandDefaultValues?

  static func boolean(_ value: Bool) -> Self {
    Self(kindRaw: Kind.boolean.rawValue, booleanValue: value)
  }

  static func decimal(_ value: Double) -> Self {
    Self(kindRaw: Kind.decimal.rawValue, decimalValue: value)
  }

  static func text(_ value: String) -> Self {
    Self(kindRaw: Kind.text.rawValue, textValue: value)
  }

  static func binary(_ value: Data) -> Self {
    Self(kindRaw: Kind.binary.rawValue, binaryValue: value)
  }

  static func brandDefault(_ value: BrandDefaultValues) -> Self {
    Self(kindRaw: Kind.brandDefault.rawValue, brandDefaultValue: value)
  }

  func validated() throws -> Self {
    guard formatVersion == Self.currentFormatVersion, let kind = Kind(rawValue: kindRaw) else {
      throw PortablePreferenceError.unsupportedValue
    }
    let populatedCount = [
      booleanValue != nil,
      decimalValue != nil,
      textValue != nil,
      binaryValue != nil,
      brandDefaultValue != nil,
    ].count(where: { $0 })
    guard populatedCount == 1 else { throw PortablePreferenceError.invalidValue }

    switch kind {
    case .boolean:
      guard booleanValue != nil else { throw PortablePreferenceError.invalidValue }
    case .decimal:
      guard let decimalValue, decimalValue.isFinite else {
        throw PortablePreferenceError.invalidValue
      }
    case .text:
      guard textValue != nil else { throw PortablePreferenceError.invalidValue }
    case .binary:
      guard binaryValue != nil else { throw PortablePreferenceError.invalidValue }
    case .brandDefault:
      guard let brandDefaultValue else { throw PortablePreferenceError.invalidValue }
      _ = try brandDefaultValue.validated()
    }
    return self
  }

  func encoded() throws -> Data {
    let validated = try validated()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(validated)
    guard try Self.decode(data) == validated else {
      throw PortablePreferenceError.verificationFailed
    }
    return data
  }

  static func decode(_ data: Data) throws -> Self {
    try JSONDecoder().decode(Self.self, from: data).validated()
  }
}

// This value snapshot can cross the V3/V4 store boundary without retaining a SwiftData model.
nonisolated struct PortableAppPreferenceSeed: Equatable, Sendable {
  let syncID: UUID
  let keyRaw: String
  let valueData: Data

  init(keyRaw: String, value: PortablePreferenceValueDocument) throws {
    syncID = SippedPortablePreferenceIdentity.appPreference(keyRaw)
    self.keyRaw = keyRaw
    valueData = try value.encoded()
  }

  init(syncID: UUID, keyRaw: String, valueData: Data) throws {
    // Hydrated rows must prove both their deterministic identity and their versioned payload before
    // they can cross from the SwiftData store into device-local UserDefaults.
    guard syncID == SippedPortablePreferenceIdentity.appPreference(keyRaw) else {
      throw PortablePreferenceError.identityMismatch
    }
    _ = try PortablePreferenceValueDocument.decode(valueData)
    self.syncID = syncID
    self.keyRaw = keyRaw
    self.valueData = valueData
  }
}

@MainActor
enum PortableAppPreferences {
  // Capture only keys that currently exist. Missing keys retain application defaults and cannot
  // overwrite a value that later hydrates from another device.
  static func snapshot(defaults: UserDefaults) throws -> [PortableAppPreferenceSeed] {
    var records: [PortableAppPreferenceSeed] = []

    try appendDecimal(Can.defaultEstimatedPriceKey, from: defaults, to: &records)
    try appendText(Can.defaultSizeKey, from: defaults, to: &records)
    try appendText(SippedAppTheme.storageKey, from: defaults, to: &records)
    try appendText(SippedThemeMode.storageKey, from: defaults, to: &records)
    try appendBoolean(SippedImageTintPreference.enabledStorageKey, from: defaults, to: &records)
    try appendDecimal(SippedImageTintPreference.intensityStorageKey, from: defaults, to: &records)
    try appendText(FridgeHomeStyle.storageKey, from: defaults, to: &records)
    try appendBoolean(CollectionShelfPreference.storageKey, from: defaults, to: &records)
    try appendText(CollectionShelfFavouriteColour.storageKey, from: defaults, to: &records)
    try appendBoolean(FlavourTagCloudPreference.storageKey, from: defaults, to: &records)
    try appendText(FlavourTagCloudDisplayStyle.storageKey, from: defaults, to: &records)
    try appendBoolean(WishlistFeaturePreference.storageKey, from: defaults, to: &records)
    try appendText(ExpeditionHomeBasePreference.storageKey, from: defaults, to: &records)
    try appendContextCatalogue(from: defaults, to: &records)
    try appendBoolean(DailyAppearanceController.enabledStorageKey, from: defaults, to: &records)
    try appendText(SippedShareCardStyle.themeStorageKey, from: defaults, to: &records)
    try appendText(SippedShareCardAppearanceMode.storageKey, from: defaults, to: &records)

    if let data = defaults.data(forKey: BrandDefaultsStore.storageKey) {
      let document = try BrandDefaultsStore.decode(data)
      for entry in document.entries {
        records.append(
          try PortableAppPreferenceSeed(
            keyRaw: PortableAppPreferenceKey.brandDefault(brandIDRaw: entry.brandIDRaw),
            value: .brandDefault(entry.values)
          ))
      }
    }

    // Sorting makes migration verification deterministic and detects accidental key duplication.
    records.sort { $0.keyRaw < $1.keyRaw }
    guard Set(records.map(\.keyRaw)).count == records.count else {
      throw PortablePreferenceError.duplicateKey
    }
    return records
  }

  // Applying one hydrated record mutates only its owning preference. Device-local keys are neither
  // recognised nor removed, so iPhone and macOS can retain independent presentation and navigation.
  static func apply(_ record: PortableAppPreferenceSeed, to defaults: UserDefaults) throws {
    guard record.syncID == SippedPortablePreferenceIdentity.appPreference(record.keyRaw) else {
      throw PortablePreferenceError.identityMismatch
    }
    let value = try PortablePreferenceValueDocument.decode(record.valueData)

    if let brandIDRaw = PortableAppPreferenceKey.brandIDRaw(from: record.keyRaw) {
      guard value.kindRaw == PortablePreferenceValueDocument.Kind.brandDefault.rawValue,
        let brandDefaultValue = value.brandDefaultValue
      else { throw PortablePreferenceError.invalidValue }
      var document = try BrandDefaultsStore.decode(
        defaults.data(forKey: BrandDefaultsStore.storageKey))
      try document.setValues(brandDefaultValue, for: BrandID(rawValue: brandIDRaw))
      defaults.set(try BrandDefaultsStore.encode(document), forKey: BrandDefaultsStore.storageKey)
      return
    }

    guard PortableAppPreferenceKey.scalarKeys.contains(record.keyRaw) else {
      // A newer app's key remains in SwiftData but cannot mutate an unrelated local preference.
      return
    }
    switch value.kindRaw {
    case PortablePreferenceValueDocument.Kind.boolean.rawValue:
      guard let booleanValue = value.booleanValue else {
        throw PortablePreferenceError.invalidValue
      }
      defaults.set(booleanValue, forKey: record.keyRaw)
    case PortablePreferenceValueDocument.Kind.decimal.rawValue:
      guard let decimalValue = value.decimalValue else {
        throw PortablePreferenceError.invalidValue
      }
      defaults.set(decimalValue, forKey: record.keyRaw)
    case PortablePreferenceValueDocument.Kind.text.rawValue:
      guard let textValue = value.textValue else {
        throw PortablePreferenceError.invalidValue
      }
      defaults.set(textValue, forKey: record.keyRaw)
    case PortablePreferenceValueDocument.Kind.binary.rawValue:
      guard let binaryValue = value.binaryValue else {
        throw PortablePreferenceError.invalidValue
      }
      if record.keyRaw == ContextTagCatalogueStore.storageKey {
        let decoded = try JSONDecoder().decode(
          ContextTagCatalogueDocument.self,
          from: binaryValue
        )
        _ = try decoded.validated()
      }
      defaults.set(binaryValue, forKey: record.keyRaw)
    default:
      throw PortablePreferenceError.invalidValue
    }
  }

  private static func appendBoolean(
    _ key: String,
    from defaults: UserDefaults,
    to records: inout [PortableAppPreferenceSeed]
  ) throws {
    guard let value = defaults.object(forKey: key) as? Bool else { return }
    records.append(try PortableAppPreferenceSeed(keyRaw: key, value: .boolean(value)))
  }

  private static func appendDecimal(
    _ key: String,
    from defaults: UserDefaults,
    to records: inout [PortableAppPreferenceSeed]
  ) throws {
    guard let value = defaults.object(forKey: key) as? Double else { return }
    records.append(try PortableAppPreferenceSeed(keyRaw: key, value: .decimal(value)))
  }

  private static func appendText(
    _ key: String,
    from defaults: UserDefaults,
    to records: inout [PortableAppPreferenceSeed]
  ) throws {
    guard let value = defaults.string(forKey: key) else { return }
    records.append(try PortableAppPreferenceSeed(keyRaw: key, value: .text(value)))
  }

  private static func appendBinary(
    _ key: String,
    from defaults: UserDefaults,
    to records: inout [PortableAppPreferenceSeed]
  ) throws {
    guard let value = defaults.data(forKey: key) else { return }
    records.append(try PortableAppPreferenceSeed(keyRaw: key, value: .binary(value)))
  }

  private static func appendContextCatalogue(
    from defaults: UserDefaults,
    to records: inout [PortableAppPreferenceSeed]
  ) throws {
    guard let data = defaults.data(forKey: ContextTagCatalogueStore.storageKey) else { return }
    let decoded = try JSONDecoder().decode(ContextTagCatalogueDocument.self, from: data)
    _ = try decoded.validated()
    // Preserve the exact validated bytes so unknown optional fields are not normalised by capture.
    try appendBinary(ContextTagCatalogueStore.storageKey, from: defaults, to: &records)
  }
}

// Settings that sync through iCloud have two projections: UserDefaults drives the live UI while
// PortableAppPreference is the CloudKit-backed source reapplied after managed imports. Every manual
// edit must update the record first so an older imported projection cannot undo the visible choice.
@MainActor
enum PortableAppPreferenceStore {
  static func setText(
    _ value: String,
    forKey keyRaw: String,
    in container: ModelContainer,
    at date: Date = .now
  ) throws {
    guard PortableAppPreferenceKey.scalarKeys.contains(keyRaw) else {
      throw PortablePreferenceError.invalidValue
    }
    try setValue(.text(value), forKey: keyRaw, in: container, at: date)
  }

  static func setBrandDefaults(
    _ values: BrandDefaultValues,
    for brandID: BrandID,
    in container: ModelContainer,
    at date: Date = .now
  ) throws {
    // Each brand owns one portable row, including its Edition texture overrides.
    let keyRaw = PortableAppPreferenceKey.brandDefault(brandIDRaw: brandID.rawValue)
    try setValue(.brandDefault(values), forKey: keyRaw, in: container, at: date)
  }

  private static func setValue(
    _ value: PortablePreferenceValueDocument,
    forKey keyRaw: String,
    in container: ModelContainer,
    at date: Date
  ) throws {
    let seed = try PortableAppPreferenceSeed(keyRaw: keyRaw, value: value)
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let records = try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableAppPreference>()
    )
    let identityMatches = records.filter { $0.syncID == seed.syncID }
    guard identityMatches.count <= 1 else {
      throw PortablePreferenceError.duplicateKey
    }
    // A matching logical key with a different deterministic identity indicates corrupt or only
    // partially reconciled data; refusing the edit avoids manufacturing a second cloud record.
    guard !records.contains(where: { $0.keyRaw == keyRaw && $0.syncID != seed.syncID }) else {
      throw PortablePreferenceError.identityMismatch
    }

    if let record = identityMatches.first {
      guard record.keyRaw.isEmpty || record.keyRaw == keyRaw else {
        throw PortablePreferenceError.identityMismatch
      }
      guard record.keyRaw != keyRaw || record.valueData != seed.valueData else { return }
      record.keyRaw = keyRaw
      try record.setValue(value, at: date)
    } else {
      // New local-only installations may not have captured this optional key yet. Inserting its
      // deterministic record makes the first explicit choice portable without duplicating it.
      context.insert(
        SippedSchemaV4.PortableAppPreference(
          syncID: seed.syncID,
          createdAt: date,
          updatedAt: date,
          revision: 0,
          keyRaw: keyRaw,
          valueData: seed.valueData
        )
      )
    }
    try context.saveWithRollback()
  }
}

nonisolated enum PortablePreferenceError: LocalizedError, Equatable {
  case duplicateKey
  case identityMismatch
  case invalidValue
  case unsupportedValue
  case verificationFailed

  var errorDescription: String? {
    switch self {
    case .duplicateKey:
      "Portable preferences contain the same stable key more than once."
    case .identityMismatch:
      "A portable preference has changed its immutable sync identity."
    case .invalidValue:
      "A portable preference contains an invalid value."
    case .unsupportedValue:
      "A portable preference was written by an unsupported app version."
    case .verificationFailed:
      "Sipped could not verify a portable preference payload."
    }
  }
}
