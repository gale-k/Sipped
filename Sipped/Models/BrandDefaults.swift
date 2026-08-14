import Foundation

// Overall defaults are keyed by stable brand identity and live outside the frozen SwiftData
// schema. Keeping the document versioned makes future fields additive and keeps backup validation
// independent from whichever brands happen to be enabled on the current device.
nonisolated struct BrandDefaultValues: Codable, Equatable, Sendable {
  static let standard = BrandDefaultValues(
    estimatedPrice: 2,
    sizeRaw: CanSize.ml500.rawValue
  )

  var estimatedPrice: Double
  var sizeRaw: String
  // Edition texture defaults stay in the existing portable per-brand document rather than the
  // frozen SwiftData schema. Stable tag sync IDs keep renamed editions attached to their choice.
  var editionCanTextureByTagSyncID: [String: Bool]? = nil

  var size: CanSize {
    CanSize(rawValue: sizeRaw) ?? .ml500
  }

  func canTextureDefault(forEditionSyncID syncID: UUID, fallback: Bool) -> Bool {
    editionCanTextureByTagSyncID?[Self.editionKey(syncID)] ?? fallback
  }

  mutating func setCanTextureDefault(_ value: Bool?, forEditionSyncID syncID: UUID) {
    var values = editionCanTextureByTagSyncID ?? [:]
    let key = Self.editionKey(syncID)
    if let value {
      values[key] = value
    } else {
      values.removeValue(forKey: key)
    }
    editionCanTextureByTagSyncID = values.isEmpty ? nil : values
  }

  func validated() throws -> BrandDefaultValues {
    guard estimatedPrice.isFinite, estimatedPrice >= 0 else {
      throw BrandDefaultsError.invalidEstimatedPrice
    }
    guard CanSize(rawValue: sizeRaw) != nil else {
      throw BrandDefaultsError.invalidSize
    }
    if let editionCanTextureByTagSyncID {
      guard editionCanTextureByTagSyncID.keys.allSatisfy({ UUID(uuidString: $0) != nil }) else {
        throw BrandDefaultsError.invalidEditionIdentity
      }
    }
    return self
  }

  private static func editionKey(_ syncID: UUID) -> String {
    syncID.uuidString.lowercased()
  }
}

nonisolated struct BrandDefaultsEntry: Codable, Equatable, Sendable, Identifiable {
  var brandIDRaw: String
  var values: BrandDefaultValues

  var id: BrandID { BrandID(rawValue: brandIDRaw) }
}

nonisolated struct BrandDefaultsDocument: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1

  var formatVersion: Int = currentFormatVersion
  var entries: [BrandDefaultsEntry] = []

  func validated() throws -> BrandDefaultsDocument {
    guard formatVersion == Self.currentFormatVersion else {
      throw BrandDefaultsError.unsupportedVersion(formatVersion)
    }
    let rawIDs = entries.map(\.brandIDRaw)
    guard rawIDs.allSatisfy({
      !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }), Set(rawIDs).count == rawIDs.count else {
      throw BrandDefaultsError.invalidBrandIdentity
    }
    for entry in entries {
      _ = try entry.values.validated()
    }
    return self
  }

  func explicitValues(for brandID: BrandID) -> BrandDefaultValues? {
    entries.first { $0.brandIDRaw == brandID.rawValue }?.values
  }

  func values(
    for brandID: BrandID,
    legacyMonsterValues: BrandDefaultValues = .standard
  ) -> BrandDefaultValues {
    if let explicit = explicitValues(for: brandID) {
      return explicit
    }
    // Existing Monster installations retain their historical app-wide choices. Other brands
    // start from neutral values rather than inheriting Monster's personalised price or can size.
    return brandID == .monsterEnergy ? legacyMonsterValues : .standard
  }

  mutating func setValues(_ values: BrandDefaultValues, for brandID: BrandID) throws {
    let validated = try values.validated()
    if let index = entries.firstIndex(where: { $0.brandIDRaw == brandID.rawValue }) {
      entries[index].values = validated
    } else {
      entries.append(BrandDefaultsEntry(brandIDRaw: brandID.rawValue, values: validated))
      entries.sort { $0.brandIDRaw < $1.brandIDRaw }
    }
  }
}

nonisolated enum BrandDefaultsStore {
  static let storageKey = "brandDefaults.v1"

  static func decode(_ data: Data?) throws -> BrandDefaultsDocument {
    guard let data, !data.isEmpty else { return BrandDefaultsDocument() }
    return try JSONDecoder().decode(BrandDefaultsDocument.self, from: data).validated()
  }

  static func encode(_ document: BrandDefaultsDocument) throws -> Data {
    let validated = try document.validated()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(validated)
    // Verify the exact portable value before publishing it to UserDefaults or a backup.
    guard try decode(data) == validated else { throw BrandDefaultsError.verificationFailed }
    return data
  }

  static func document(
    defaults: UserDefaults = SippedProcessDefaults.current
  ) -> BrandDefaultsDocument {
    // A malformed future document is preserved in UserDefaults and treated as unavailable. The
    // Settings editor surfaces write errors instead of silently rewriting those unreadable bytes.
    (try? decode(defaults.data(forKey: storageKey))) ?? BrandDefaultsDocument()
  }

  static func legacyMonsterValues(
    defaults: UserDefaults = SippedProcessDefaults.current
  ) -> BrandDefaultValues {
    BrandDefaultValues(
      estimatedPrice: defaults.object(forKey: Can.defaultEstimatedPriceKey) as? Double ?? 2,
      sizeRaw: defaults.string(forKey: Can.defaultSizeKey) ?? CanSize.ml500.rawValue
    )
  }

  static func values(
    for brandID: BrandID,
    defaults: UserDefaults = SippedProcessDefaults.current
  ) -> BrandDefaultValues {
    document(defaults: defaults).values(
      for: brandID,
      legacyMonsterValues: legacyMonsterValues(defaults: defaults)
    )
  }
}

nonisolated enum BrandDefaultsError: LocalizedError, Equatable {
  case unsupportedVersion(Int)
  case invalidBrandIdentity
  case invalidEstimatedPrice
  case invalidSize
  case invalidEditionIdentity
  case verificationFailed

  var errorDescription: String? {
    switch self {
    case .unsupportedVersion(let version):
      "These brand defaults use unsupported format version \(version)."
    case .invalidBrandIdentity:
      "The brand defaults contain an invalid brand identity."
    case .invalidEstimatedPrice:
      "The default price must be a non-negative number."
    case .invalidSize:
      "The default size is not supported."
    case .invalidEditionIdentity:
      "An Edition texture default has an invalid identity."
    case .verificationFailed:
      "Sipped could not verify the updated brand defaults."
    }
  }
}
