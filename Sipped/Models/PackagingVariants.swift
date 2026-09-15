import Foundation
import SwiftData

// A family ID names the underlying drink without borrowing editable display text. Catalogue
// families encode the exact brand-local catalogue key, while user families are explicitly backed
// by a UUID generated during the linking preview.
nonisolated struct DrinkFamilyID: RawRepresentable, Codable, Hashable, Identifiable, Sendable {
  let rawValue: String

  var id: String { rawValue }

  init(rawValue: String) {
    // Unknown future identities remain byte-for-byte portable through backups and CloudKit.
    self.rawValue = rawValue
  }

  static func catalogue(brandID: BrandID, catalogueDrinkID: String) -> DrinkFamilyID {
    // Length-prefixing keeps the tuple injective even when imported identifiers contain separators.
    let components = [brandID.rawValue, catalogueDrinkID].map {
      "\($0.utf8.count)#\($0)"
    }.joined()
    return DrinkFamilyID(rawValue: "catalogue|\(components)")
  }

  static func user(_ uuid: UUID) -> DrinkFamilyID {
    DrinkFamilyID(rawValue: "user|\(uuid.uuidString.lowercased())")
  }

  var isCatalogueBacked: Bool { rawValue.hasPrefix("catalogue|") }
  var userUUID: UUID? {
    guard rawValue.hasPrefix("user|") else { return nil }
    return UUID(uuidString: String(rawValue.dropFirst("user|".count)))
  }
}

// Detached metadata is safe to use in collection/search actors and keeps SwiftData models on the
// main actor. An unresolved assignment deliberately has no presentation snapshot.
nonisolated struct PackagingVariantPresentation: Hashable, Identifiable, Sendable {
  let id: UUID
  let familyID: DrinkFamilyID
  let brandID: BrandID
  let displayLabel: String
  let releaseYear: Int?
  let periodLabel: String?
  let market: String?
  let note: String?
  let logicalOrder: Int
  let isArchived: Bool

  var periodDescription: String? {
    if let releaseYear { return String(releaseYear) }
    return periodLabel?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
  }
}

// The edit form consumes detached score values so its preview never retains sibling SwiftData
// models while CloudKit merges packaging changes into the live collection.
nonisolated struct PackagingVariantSillyScoreReference: Equatable, Identifiable, Sendable {
  let canSyncID: UUID
  let variantID: UUID
  let displayLabel: String
  let canDesignRating: Double?
  let chaosRating: Double?
  let emotionalAttachmentRating: Double?

  var id: UUID { canSyncID }
}

// Resolution never clears a stored identity when its definition has not hydrated yet. The UI can
// therefore distinguish a valid unassigned record from a temporarily incomplete CloudKit graph.
nonisolated enum PackagingVariantResolution: Hashable, Sendable {
  case unassigned
  case resolved(PackagingVariantPresentation)
  case downloading(variantID: UUID)
  case invalidStoredLink(variantID: UUID)
}

// These values describe the drink itself rather than one physical package. DrinkFamily owns the
// canonical copy, while linked Can rows receive a compatibility projection so established detail,
// search, statistics and export code continue to read the same values without special cases.
nonisolated struct DrinkFamilySharedValues: Equatable, Sendable {
  var name: String
  var aliases: [String]?
  var rating: Double
  var tasteRating: Double?
  var flavourTagSyncIDs: [UUID]

  @MainActor
  init(can: Can, nameOverride: String? = nil) {
    name = nameOverride ?? can.name
    aliases = can.aliases
    rating = can.rating
    tasteRating = can.tasteRating
    flavourTagSyncIDs = Self.sortedIDs(can.flavourTags.map(\.syncID))
  }

  init(
    name: String,
    aliases: [String]?,
    rating: Double,
    tasteRating: Double?,
    flavourTagSyncIDs: [UUID]
  ) {
    self.name = name
    self.aliases = aliases
    self.rating = rating
    self.tasteRating = tasteRating
    self.flavourTagSyncIDs = Self.sortedIDs(flavourTagSyncIDs)
  }

  private static func sortedIDs(_ ids: [UUID]) -> [UUID] {
    ids.sorted { $0.uuidString.lowercased() < $1.uuidString.lowercased() }
  }
}

// These are the user-editable fields protected by revision-aware variant editing. Identity,
// ownership, order and archive state are intentionally outside an ordinary metadata edit.
nonisolated struct PackagingVariantEditableValues: Equatable, Sendable {
  var displayLabel: String
  var releaseYear: Int?
  var periodLabel: String?
  var market: String?
  var note: String?
}

nonisolated enum PackagingVariantEditableField: String, CaseIterable, Hashable, Sendable {
  case displayLabel
  case releaseYear
  case periodLabel
  case market
  case note
}

nonisolated struct PackagingVariantEditMerge: Equatable, Sendable {
  let values: PackagingVariantEditableValues
  let conflictingFields: [PackagingVariantEditableField]
}

// Field-wise merging lets a local can edit and a remote variant rename converge because they live
// on separate entities, and also preserves non-overlapping edits made to one variant definition.
nonisolated enum PackagingVariantEditMergePolicy {
  static func merge(
    base: PackagingVariantEditableValues,
    local: PackagingVariantEditableValues,
    remote: PackagingVariantEditableValues
  ) -> PackagingVariantEditMerge {
    var merged = remote
    var conflicts: [PackagingVariantEditableField] = []

    mergeField(
      .displayLabel,
      base: base.displayLabel,
      local: local.displayLabel,
      remote: remote.displayLabel,
      merged: &merged.displayLabel,
      conflicts: &conflicts
    )
    mergeField(
      .releaseYear,
      base: base.releaseYear,
      local: local.releaseYear,
      remote: remote.releaseYear,
      merged: &merged.releaseYear,
      conflicts: &conflicts
    )
    mergeField(
      .periodLabel,
      base: base.periodLabel,
      local: local.periodLabel,
      remote: remote.periodLabel,
      merged: &merged.periodLabel,
      conflicts: &conflicts
    )
    mergeField(
      .market,
      base: base.market,
      local: local.market,
      remote: remote.market,
      merged: &merged.market,
      conflicts: &conflicts
    )
    mergeField(
      .note,
      base: base.note,
      local: local.note,
      remote: remote.note,
      merged: &merged.note,
      conflicts: &conflicts
    )
    return PackagingVariantEditMerge(values: merged, conflictingFields: conflicts)
  }

  private static func mergeField<Value: Equatable>(
    _ field: PackagingVariantEditableField,
    base: Value,
    local: Value,
    remote: Value,
    merged: inout Value,
    conflicts: inout [PackagingVariantEditableField]
  ) {
    guard local != base else { return }
    if remote != base, remote != local {
      conflicts.append(field)
    } else {
      merged = local
    }
  }
}

extension SippedSchemaV5 {
  // V5's frozen family shape is retained so devices which ran the first packaging build have an
  // explicit migration source when V6 adds the shared drink profile.
  @Model
  final class DrinkFamily {
    private(set) var syncID: UUID = UUID()
    private(set) var familyIDRaw: String = ""
    var brandIDRaw: String = ""
    var catalogueDrinkIDRaw: String?
    var displayName: String = ""
    var isArchived: Bool = false
    var isDeleted: Bool = false
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    init(
      syncID: UUID = UUID(),
      familyIDRaw: String = "",
      brandIDRaw: String = "",
      catalogueDrinkIDRaw: String? = nil,
      displayName: String = "",
      isArchived: Bool = false,
      isDeleted: Bool = false,
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0
    ) {
      self.syncID = syncID
      self.familyIDRaw = familyIDRaw
      self.brandIDRaw = brandIDRaw
      self.catalogueDrinkIDRaw = catalogueDrinkIDRaw
      self.displayName = displayName
      self.isArchived = isArchived
      self.isDeleted = isDeleted
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
    }
  }
}

extension SippedSchemaV6 {
  // Families are explicit records even for catalogue-backed drinks once user-authored variant
  // metadata exists. The catalogue key can establish family identity without inventing a variant.
  @Model
  final class DrinkFamily {
    private(set) var syncID: UUID = UUID()
    private(set) var familyIDRaw: String = ""
    var brandIDRaw: String = ""
    var catalogueDrinkIDRaw: String?
    var displayName: String = ""
    // V6 stores the shared drink profile on the family. The explicit flag distinguishes an
    // intentionally empty profile from a family created by an older build that still needs a
    // deterministic seed from its earliest linked physical record.
    var sharedProfileIsSet: Bool = false
    var sharedAliases: [String]?
    var sharedRating: Double = 0
    var sharedTasteRating: Double?
    var sharedFlavourTagSyncIDRaws: [String]?
    var isArchived: Bool = false
    var isDeleted: Bool = false
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    init(
      syncID: UUID = UUID(),
      familyIDRaw: String = "",
      brandIDRaw: String = "",
      catalogueDrinkIDRaw: String? = nil,
      displayName: String = "",
      sharedProfileIsSet: Bool = false,
      sharedAliases: [String]? = nil,
      sharedRating: Double = 0,
      sharedTasteRating: Double? = nil,
      sharedFlavourTagSyncIDRaws: [String]? = nil,
      isArchived: Bool = false,
      isDeleted: Bool = false,
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0
    ) {
      self.syncID = syncID
      self.familyIDRaw = familyIDRaw
      self.brandIDRaw = brandIDRaw
      self.catalogueDrinkIDRaw = catalogueDrinkIDRaw
      self.displayName = displayName
      self.sharedProfileIsSet = sharedProfileIsSet
      self.sharedAliases = sharedAliases
      self.sharedRating = sharedRating
      self.sharedTasteRating = sharedTasteRating
      self.sharedFlavourTagSyncIDRaws = sharedFlavourTagSyncIDRaws
      self.isArchived = isArchived
      self.isDeleted = isDeleted
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
    }

    var familyID: DrinkFamilyID { DrinkFamilyID(rawValue: familyIDRaw) }
    var resolvedBrandID: BrandID { BrandID(rawValue: brandIDRaw) }

    var sharedValues: DrinkFamilySharedValues? {
      guard sharedProfileIsSet else { return nil }
      return DrinkFamilySharedValues(
        name: displayName,
        aliases: sharedAliases,
        rating: sharedRating,
        tasteRating: sharedTasteRating,
        flavourTagSyncIDs: (sharedFlavourTagSyncIDRaws ?? []).compactMap(UUID.init(uuidString:))
      )
    }

    func applySharedValues(_ values: DrinkFamilySharedValues, at date: Date = .now) {
      displayName = values.name
      sharedProfileIsSet = true
      sharedAliases = values.aliases
      sharedRating = values.rating
      sharedTasteRating = values.tasteRating
      sharedFlavourTagSyncIDRaws = values.flavourTagSyncIDs.map {
        $0.uuidString.lowercased()
      }
      recordMutation(at: date)
    }

    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }

}

extension SippedSchemaV7 {
  // V7 repeats the frozen V6 family shape and adds only optional sharedStory. A nil value means
  // story sharing is disabled; a non-nil value, including an empty string, is the family authority.
  @Model
  final class DrinkFamily {
    private(set) var syncID: UUID = UUID()
    private(set) var familyIDRaw: String = ""
    var brandIDRaw: String = ""
    var catalogueDrinkIDRaw: String?
    var displayName: String = ""
    var sharedProfileIsSet: Bool = false
    var sharedAliases: [String]?
    var sharedRating: Double = 0
    var sharedTasteRating: Double?
    var sharedFlavourTagSyncIDRaws: [String]?
    var sharedStory: String?
    var isArchived: Bool = false
    // CloudKit-backed stores cannot rename properties during an in-place migration. Retain the
    // frozen V6 field for schema compatibility, but never use it as application deletion state
    // because `PersistentModel.isDeleted` reserves the same name for SwiftData lifecycle state.
    var isDeleted: Bool = false
    // The separate additive field is the durable application tombstone used by live V7 code.
    var isTombstoned: Bool = false
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    init(
      syncID: UUID = UUID(),
      familyIDRaw: String = "",
      brandIDRaw: String = "",
      catalogueDrinkIDRaw: String? = nil,
      displayName: String = "",
      sharedProfileIsSet: Bool = false,
      sharedAliases: [String]? = nil,
      sharedRating: Double = 0,
      sharedTasteRating: Double? = nil,
      sharedFlavourTagSyncIDRaws: [String]? = nil,
      sharedStory: String? = nil,
      isArchived: Bool = false,
      isTombstoned: Bool = false,
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0
    ) {
      self.syncID = syncID
      self.familyIDRaw = familyIDRaw
      self.brandIDRaw = brandIDRaw
      self.catalogueDrinkIDRaw = catalogueDrinkIDRaw
      self.displayName = displayName
      self.sharedProfileIsSet = sharedProfileIsSet
      self.sharedAliases = sharedAliases
      self.sharedRating = sharedRating
      self.sharedTasteRating = sharedTasteRating
      self.sharedFlavourTagSyncIDRaws = sharedFlavourTagSyncIDRaws
      self.sharedStory = sharedStory
      self.isArchived = isArchived
      self.isTombstoned = isTombstoned
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
    }

    var familyID: DrinkFamilyID { DrinkFamilyID(rawValue: familyIDRaw) }
    var resolvedBrandID: BrandID { BrandID(rawValue: brandIDRaw) }

    var sharedValues: DrinkFamilySharedValues? {
      guard sharedProfileIsSet else { return nil }
      return DrinkFamilySharedValues(
        name: displayName,
        aliases: sharedAliases,
        rating: sharedRating,
        tasteRating: sharedTasteRating,
        flavourTagSyncIDs: (sharedFlavourTagSyncIDRaws ?? []).compactMap(UUID.init(uuidString:))
      )
    }

    func applySharedValues(_ values: DrinkFamilySharedValues, at date: Date = .now) {
      displayName = values.name
      sharedProfileIsSet = true
      sharedAliases = values.aliases
      sharedRating = values.rating
      sharedTasteRating = values.tasteRating
      sharedFlavourTagSyncIDRaws = values.flavourTagSyncIDs.map {
        $0.uuidString.lowercased()
      }
      recordMutation(at: date)
    }

    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }

  // V7 keeps V5's reserved `isDeleted` field solely for CloudKit schema compatibility and adds a
  // durable tombstone while retaining the entity name, stable identity and editable metadata.
  @Model
  final class PackagingVariant {
    private(set) var syncID: UUID = UUID()
    var familyIDRaw: String = ""
    var brandIDRaw: String = ""
    var displayLabel: String = ""
    var releaseYear: Int?
    var periodLabel: String?
    var market: String?
    var distinguishingNote: String?
    var logicalOrder: Int = 0
    var isArchived: Bool = false
    // Keep the frozen V5/V6 property unchanged so the CloudKit-backed store can migrate in place.
    // Live deletion uses `isTombstoned`, avoiding SwiftData's reserved lifecycle property name.
    var isDeleted: Bool = false
    var isTombstoned: Bool = false
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    init(
      syncID: UUID = UUID(),
      familyIDRaw: String = "",
      brandIDRaw: String = "",
      displayLabel: String = "",
      releaseYear: Int? = nil,
      periodLabel: String? = nil,
      market: String? = nil,
      distinguishingNote: String? = nil,
      logicalOrder: Int = 0,
      isArchived: Bool = false,
      isTombstoned: Bool = false,
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0
    ) {
      self.syncID = syncID
      self.familyIDRaw = familyIDRaw
      self.brandIDRaw = brandIDRaw
      self.displayLabel = displayLabel
      self.releaseYear = releaseYear
      self.periodLabel = periodLabel
      self.market = market
      self.distinguishingNote = distinguishingNote
      self.logicalOrder = logicalOrder
      self.isArchived = isArchived
      self.isTombstoned = isTombstoned
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
    }

    var familyID: DrinkFamilyID { DrinkFamilyID(rawValue: familyIDRaw) }
    var resolvedBrandID: BrandID { BrandID(rawValue: brandIDRaw) }
    var editableValues: PackagingVariantEditableValues {
      PackagingVariantEditableValues(
        displayLabel: displayLabel,
        releaseYear: releaseYear,
        periodLabel: periodLabel,
        market: market,
        note: distinguishingNote
      )
    }

    var presentation: PackagingVariantPresentation {
      PackagingVariantPresentation(
        id: syncID,
        familyID: familyID,
        brandID: resolvedBrandID,
        displayLabel: displayLabel,
        releaseYear: releaseYear,
        periodLabel: periodLabel,
        market: market,
        note: distinguishingNote,
        logicalOrder: logicalOrder,
        isArchived: isArchived
      )
    }

    func apply(_ values: PackagingVariantEditableValues, at date: Date = .now) {
      displayLabel = values.displayLabel
      releaseYear = values.releaseYear
      periodLabel = values.periodLabel
      market = values.market
      distinguishingNote = values.note
      recordMutation(at: date)
    }

    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }
}

extension SippedSchemaV5 {
  // A variant ID is immutable and independent from its editable label. Scalar family/brand IDs
  // make the record safe when CloudKit hydrates definitions in a different order.
  @Model
  final class PackagingVariant {
    private(set) var syncID: UUID = UUID()
    var familyIDRaw: String = ""
    var brandIDRaw: String = ""
    var displayLabel: String = ""
    var releaseYear: Int?
    var periodLabel: String?
    var market: String?
    var distinguishingNote: String?
    var logicalOrder: Int = 0
    var isArchived: Bool = false
    var isDeleted: Bool = false
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    init(
      syncID: UUID = UUID(),
      familyIDRaw: String = "",
      brandIDRaw: String = "",
      displayLabel: String = "",
      releaseYear: Int? = nil,
      periodLabel: String? = nil,
      market: String? = nil,
      distinguishingNote: String? = nil,
      logicalOrder: Int = 0,
      isArchived: Bool = false,
      isDeleted: Bool = false,
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0
    ) {
      self.syncID = syncID
      self.familyIDRaw = familyIDRaw
      self.brandIDRaw = brandIDRaw
      self.displayLabel = displayLabel
      self.releaseYear = releaseYear
      self.periodLabel = periodLabel
      self.market = market
      self.distinguishingNote = distinguishingNote
      self.logicalOrder = logicalOrder
      self.isArchived = isArchived
      self.isDeleted = isDeleted
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
    }

    var familyID: DrinkFamilyID { DrinkFamilyID(rawValue: familyIDRaw) }
    var resolvedBrandID: BrandID { BrandID(rawValue: brandIDRaw) }
    var editableValues: PackagingVariantEditableValues {
      PackagingVariantEditableValues(
        displayLabel: displayLabel,
        releaseYear: releaseYear,
        periodLabel: periodLabel,
        market: market,
        note: distinguishingNote
      )
    }

    var presentation: PackagingVariantPresentation {
      PackagingVariantPresentation(
        id: syncID,
        familyID: familyID,
        brandID: resolvedBrandID,
        displayLabel: displayLabel,
        releaseYear: releaseYear,
        periodLabel: periodLabel,
        market: market,
        note: distinguishingNote,
        logicalOrder: logicalOrder,
        isArchived: isArchived
      )
    }

    func apply(_ values: PackagingVariantEditableValues, at date: Date = .now) {
      displayLabel = values.displayLabel
      releaseYear = values.releaseYear
      periodLabel = values.periodLabel
      market = values.market
      distinguishingNote = values.note
      recordMutation(at: date)
    }

    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }

  // Assignments are separate from Can so V5 is additive and never rewrites physical record
  // identity. An inactive row is an unlink tombstone; it preserves deterministic CloudKit intent.
  @Model
  final class PackagingVariantLink {
    private(set) var syncID: UUID = UUID()
    var canSyncID: UUID = UUID()
    var variantID: UUID = UUID()
    var familyIDRaw: String = ""
    var brandIDRaw: String = ""
    var isLinked: Bool = true
    var requiresResolution: Bool = true
    var createdAt: Date = Foundation.Date.now
    var updatedAt: Date = Foundation.Date.now
    var revision: Int64 = 0

    init(
      syncID: UUID = UUID(),
      canSyncID: UUID = UUID(),
      variantID: UUID = UUID(),
      familyIDRaw: String = "",
      brandIDRaw: String = "",
      isLinked: Bool = true,
      requiresResolution: Bool = true,
      createdAt: Date = .now,
      updatedAt: Date = .now,
      revision: Int64 = 0
    ) {
      self.syncID = syncID
      self.canSyncID = canSyncID
      self.variantID = variantID
      self.familyIDRaw = familyIDRaw
      self.brandIDRaw = brandIDRaw
      self.isLinked = isLinked
      self.requiresResolution = requiresResolution
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
    }

    var familyID: DrinkFamilyID { DrinkFamilyID(rawValue: familyIDRaw) }
    var resolvedBrandID: BrandID { BrandID(rawValue: brandIDRaw) }

    func recordMutation(at date: Date = .now) {
      revision += 1
      updatedAt = date
    }
  }
}

typealias DrinkFamily = SippedSchemaV7.DrinkFamily
typealias PackagingVariant = SippedSchemaV7.PackagingVariant
typealias PackagingVariantLink = SippedSchemaV5.PackagingVariantLink

// Backup v16 carries complete mutation metadata so restored definitions reconcile by stable ID
// rather than display text. Deleted tombstones are representable for validation but never emitted
// by a normal export.
nonisolated struct DrinkFamilyBackup: Codable, Equatable, Sendable {
  var syncID: UUID
  var familyIDRaw: String
  var brandIDRaw: String
  var catalogueDrinkIDRaw: String?
  var displayName: String
  // Optional backup fields keep early v16 archives readable. A missing profile is seeded from the
  // earliest linked physical record after restore instead of guessing during JSON decoding.
  var sharedProfileIsSet: Bool? = nil
  var sharedAliases: [String]? = nil
  var sharedRating: Double? = nil
  var sharedTasteRating: Double? = nil
  var sharedFlavourTagSyncIDRaws: [String]? = nil
  // The explicit optional flag distinguishes an early v16 archive with no story-sharing keys from
  // a current archive which intentionally has sharing switched off.
  var sharedStoryIsSet: Bool? = nil
  var sharedStory: String? = nil
  var isArchived: Bool
  var isDeleted: Bool
  var createdAt: Date
  var updatedAt: Date
  var revision: Int64
}

nonisolated struct PackagingVariantBackup: Codable, Equatable, Sendable {
  var syncID: UUID
  var familyIDRaw: String
  var brandIDRaw: String
  var displayLabel: String
  var releaseYear: Int?
  var periodLabel: String?
  var market: String?
  var distinguishingNote: String?
  var logicalOrder: Int
  var isArchived: Bool
  var isDeleted: Bool
  var createdAt: Date
  var updatedAt: Date
  var revision: Int64
}

nonisolated struct PackagingVariantLinkBackup: Codable, Equatable, Sendable {
  var syncID: UUID
  var canSyncID: UUID
  var variantID: UUID
  var familyIDRaw: String
  var brandIDRaw: String
  var isLinked: Bool
  var requiresResolution: Bool
  var createdAt: Date
  var updatedAt: Date
  var revision: Int64
}

nonisolated struct PackagingVariantBackupPayload: Codable, Equatable, Sendable {
  var families: [DrinkFamilyBackup]
  var variants: [PackagingVariantBackup]
  var links: [PackagingVariantLinkBackup]

  static let empty = PackagingVariantBackupPayload(families: [], variants: [], links: [])
}

nonisolated enum PackagingVariantBackupValidator {
  enum ValidationError: LocalizedError, Equatable {
    case invalid(String)

    var errorDescription: String? {
      switch self {
      case .invalid(let detail): detail
      }
    }
  }

  static func validate(
    _ payload: PackagingVariantBackupPayload,
    cans: [CanExport]
  ) throws {
    try validate(
      payload,
      canIdentities: cans.compactMap { can -> (UUID, String)? in
        guard let syncID = can.syncID, let brandIDRaw = can.brandIDRaw else { return nil }
        return (syncID, brandIDRaw)
      }
    )
  }

  // Adoption snapshots already have committed Can identities and do not need to manufacture a
  // full user-backup record merely to validate the same scalar packaging graph.
  static func validate(
    _ payload: PackagingVariantBackupPayload,
    canIdentities: [(UUID, String)]
  ) throws {
    let canBrandsByID = try uniqueDictionary(
      canIdentities,
      duplicateMessage: "A packaging link targets a duplicate can sync ID."
    )
    let familiesByIdentity = try uniqueDictionary(
      payload.families.map { ($0.familyIDRaw, $0) },
      duplicateMessage: "A drink family stable ID appears more than once."
    )
    _ = try uniqueDictionary(
      payload.families.map { ($0.syncID, $0) },
      duplicateMessage: "A drink family sync ID appears more than once."
    )
    let variantsByID = try uniqueDictionary(
      payload.variants.map { ($0.syncID, $0) },
      duplicateMessage: "A packaging variant stable ID appears more than once."
    )
    _ = try uniqueDictionary(
      payload.links.map { ($0.syncID, $0) },
      duplicateMessage: "A packaging assignment sync ID appears more than once."
    )
    _ = try uniqueDictionary(
      payload.links.filter(\.isLinked).map { ($0.canSyncID, $0) },
      duplicateMessage: "One physical drink is linked to more than one packaging variant."
    )

    for family in payload.families {
      guard !family.familyIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        !family.brandIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        !family.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else {
        throw ValidationError.invalid("A drink family is missing required identity or display text.")
      }
      guard !family.isDeleted else {
        throw ValidationError.invalid("A backup cannot restore a deleted drink family as active data.")
      }
      if family.sharedProfileIsSet == true {
        let flavourIDs = family.sharedFlavourTagSyncIDRaws ?? []
        guard family.sharedRating != nil,
          flavourIDs.allSatisfy({ UUID(uuidString: $0) != nil }),
          Set(flavourIDs.map { $0.lowercased() }).count == flavourIDs.count
        else {
          throw ValidationError.invalid(
            "A drink family contains an incomplete or malformed shared taste profile."
          )
        }
      }
      if let sharedStoryIsSet = family.sharedStoryIsSet {
        guard sharedStoryIsSet == (family.sharedStory != nil) else {
          throw ValidationError.invalid(
            "A drink family contains inconsistent shared story metadata."
          )
        }
      } else if family.sharedStory != nil {
        // Early v16 archives omit both keys. Accepting text without its authority flag would make
        // restore behaviour depend on an incomplete, non-canonical payload.
        throw ValidationError.invalid(
          "A drink family contains a shared story without its sharing state."
        )
      }
      let familyID = DrinkFamilyID(rawValue: family.familyIDRaw)
      if familyID.isCatalogueBacked {
        guard let catalogueDrinkID = family.catalogueDrinkIDRaw,
          !catalogueDrinkID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          DrinkFamilyID.catalogue(
            brandID: BrandID(rawValue: family.brandIDRaw),
            catalogueDrinkID: catalogueDrinkID
          ) == familyID
        else {
          throw ValidationError.invalid("A catalogue drink family has inconsistent stable identity.")
        }
      } else {
        guard let userUUID = familyID.userUUID,
          DrinkFamilyID.user(userUUID) == familyID,
          family.catalogueDrinkIDRaw == nil
        else {
          throw ValidationError.invalid(
            "A user-created drink family does not contain one canonical UUID identity."
          )
        }
      }
    }

    for variant in payload.variants {
      guard !variant.displayLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw ValidationError.invalid("A packaging variant is missing its required label.")
      }
      guard !variant.isDeleted else {
        throw ValidationError.invalid("A backup cannot restore a deleted packaging variant as active data.")
      }
      guard let family = familiesByIdentity[variant.familyIDRaw] else {
        throw ValidationError.invalid("A packaging variant links to a missing drink family definition.")
      }
      guard family.brandIDRaw == variant.brandIDRaw else {
        throw ValidationError.invalid("A packaging variant and its drink family belong to different brands.")
      }
    }

    for link in payload.links {
      guard link.isLinked, !link.requiresResolution else {
        throw ValidationError.invalid("A backup contains an inactive or unresolved packaging assignment.")
      }
      guard let canBrand = canBrandsByID[link.canSyncID] else {
        throw ValidationError.invalid("A packaging assignment links to a missing physical drink record.")
      }
      guard let family = familiesByIdentity[link.familyIDRaw],
        let variant = variantsByID[link.variantID]
      else {
        throw ValidationError.invalid("A packaging assignment links to a missing definition.")
      }
      guard canBrand == link.brandIDRaw,
        family.brandIDRaw == link.brandIDRaw,
        variant.brandIDRaw == link.brandIDRaw
      else {
        throw ValidationError.invalid("A packaging assignment crosses brand ownership.")
      }
      guard variant.familyIDRaw == link.familyIDRaw else {
        throw ValidationError.invalid("A packaging assignment combines different drink families.")
      }
      guard !variant.isDeleted, !family.isDeleted else {
        throw ValidationError.invalid("A packaging assignment links to a deleted definition.")
      }
    }
  }

  private static func uniqueDictionary<Key: Hashable, Value>(
    _ pairs: [(Key, Value)],
    duplicateMessage: String
  ) throws -> [Key: Value] {
    var result: [Key: Value] = [:]
    for (key, value) in pairs {
      guard result.updateValue(value, forKey: key) == nil else {
        throw ValidationError.invalid(duplicateMessage)
      }
    }
    return result
  }
}

@MainActor
enum PackagingVariantStore {
  enum StoreError: LocalizedError, Equatable {
    case emptyFamilyName
    case emptyVariantLabel
    case crossBrandOwnership
    case familyMismatch
    case missingFamily
    case missingVariant
    case linkedVariantCannotBeDeleted
    case linkedFamilyCannotBeDeleted
    case duplicateStableIdentity
    case invalidFamilyIdentity
    case invalidSharedProfile
    case sharedFlavourTagsUnavailable

    var errorDescription: String? {
      switch self {
      case .emptyFamilyName: "Enter a name for the drink family."
      case .emptyVariantLabel: "Enter a packaging variant label."
      case .crossBrandOwnership: "A packaging family or variant cannot span brands."
      case .familyMismatch: "The selected packaging variant belongs to another drink family."
      case .missingFamily: "The packaging family is still downloading or no longer exists."
      case .missingVariant: "The packaging variant is still downloading or no longer exists."
      case .linkedVariantCannotBeDeleted:
        "Unlink or move every drink before deleting this packaging variant."
      case .linkedFamilyCannotBeDeleted:
        "Unlink or move every drink before deleting this drink family."
      case .duplicateStableIdentity:
        "Duplicate packaging identities must be reconciled before this change can be saved."
      case .invalidFamilyIdentity:
        "The drink family identity does not match its exact brand and catalogue ownership."
      case .invalidSharedProfile:
        "The drink family's shared details are incomplete or malformed."
      case .sharedFlavourTagsUnavailable:
        "Some shared flavour tags are still downloading. Try again after iCloud finishes."
      }
    }
  }

  static func catalogueFamilyID(for can: Can) -> DrinkFamilyID? {
    guard let catalogueDrinkID = can.catalogueDrinkIDRaw?.nilIfEmpty else { return nil }
    return .catalogue(brandID: can.resolvedBrandID, catalogueDrinkID: catalogueDrinkID)
  }

  static func activeLink(
    for can: Can,
    links: [PackagingVariantLink]
  ) -> PackagingVariantLink? {
    activeLink(canSyncID: can.syncID, links: links)
  }

  static func activeLink(
    canSyncID: UUID,
    links: [PackagingVariantLink]
  ) -> PackagingVariantLink? {
    links.filter { $0.isLinked && $0.canSyncID == canSyncID }
      .max(by: linkMutationPrecedes)
  }

  static func familyID(
    for can: Can,
    links: [PackagingVariantLink]
  ) -> DrinkFamilyID? {
    // A saved explicit assignment wins; otherwise an exact catalogue key establishes the family.
    activeLink(for: can, links: links)?.familyID ?? catalogueFamilyID(for: can)
  }

  static func resolve(
    can: Can,
    families: [DrinkFamily],
    variants: [PackagingVariant],
    links: [PackagingVariantLink]
  ) -> PackagingVariantResolution {
    guard let link = activeLink(for: can, links: links) else { return .unassigned }
    guard let variant = canonicalVariant(id: link.variantID, variants: variants) else {
      return .downloading(variantID: link.variantID)
    }
    guard !variant.isTombstoned,
      variant.familyIDRaw == link.familyIDRaw,
      variant.brandIDRaw == link.brandIDRaw,
      link.brandIDRaw == can.brandIDRaw
    else {
      return .invalidStoredLink(variantID: link.variantID)
    }
    guard let family = canonicalFamily(id: link.familyID, families: families) else {
      return .downloading(variantID: link.variantID)
    }
    guard family.brandIDRaw == link.brandIDRaw,
      hasValidFamilyIdentity(
        id: family.familyID,
        brandIDRaw: family.brandIDRaw,
        catalogueDrinkID: family.catalogueDrinkIDRaw
      )
    else {
      return .invalidStoredLink(variantID: link.variantID)
    }
    // A matching variant can arrive before its family. Reconciliation marks that incomplete graph
    // as unresolved, so the compact UI stays neutral until every referenced definition hydrates.
    guard !link.requiresResolution else { return .downloading(variantID: link.variantID) }
    return .resolved(variant.presentation)
  }

  static func activeVariants(
    brandID: BrandID,
    familyID: DrinkFamilyID,
    variants: [PackagingVariant]
  ) -> [PackagingVariant] {
    variants.filter {
      !$0.isArchived && !$0.isTombstoned
        && $0.brandIDRaw == brandID.rawValue
        && $0.familyIDRaw == familyID.rawValue
    }.sorted(by: variantOrderPrecedes)
  }

  static func variants(
    brandID: BrandID,
    familyID: DrinkFamilyID,
    variants: [PackagingVariant]
  ) -> [PackagingVariant] {
    variants.filter {
      !$0.isTombstoned
        && $0.brandIDRaw == brandID.rawValue
        && $0.familyIDRaw == familyID.rawValue
    }.sorted(by: variantOrderPrecedes)
  }

  static func sillyScoreReferences(
    familyID: DrinkFamilyID,
    excludingCanSyncID: UUID?,
    excludingVariantID: UUID,
    brandID: BrandID,
    cans: [Can],
    variants: [PackagingVariant],
    links: [PackagingVariantLink]
  ) -> [PackagingVariantSillyScoreReference] {
    // Build one canonical variant lookup up front because a CloudKit merge can temporarily leave
    // multiple rows with the same stable identity in the query results.
    let familyVariants = Dictionary(grouping: variants) { $0.syncID }.compactMapValues {
      $0.max(by: variantMutationPrecedes)
    }

    return cans.compactMap { can in
      guard can.syncID != excludingCanSyncID,
        let link = activeLink(for: can, links: links),
        !link.requiresResolution,
        link.familyID == familyID,
        link.variantID != excludingVariantID,
        link.brandIDRaw == brandID.rawValue,
        can.brandIDRaw == brandID.rawValue,
        let variant = familyVariants[link.variantID],
        !variant.isTombstoned,
        variant.familyID == familyID,
        variant.brandIDRaw == brandID.rawValue,
        can.canDesignRating != nil
          || can.chaosRating != nil
          || can.emotionalAttachmentRating != nil
      else { return nil }

      return PackagingVariantSillyScoreReference(
        canSyncID: can.syncID,
        variantID: variant.syncID,
        displayLabel: variant.displayLabel,
        canDesignRating: can.canDesignRating,
        chaosRating: can.chaosRating,
        emotionalAttachmentRating: can.emotionalAttachmentRating
      )
    }.sorted { lhs, rhs in
      guard let lhsVariant = familyVariants[lhs.variantID],
        let rhsVariant = familyVariants[rhs.variantID]
      else { return lhs.displayLabel.localizedStandardCompare(rhs.displayLabel) == .orderedAscending }
      if lhsVariant.logicalOrder != rhsVariant.logicalOrder {
        return lhsVariant.logicalOrder < rhsVariant.logicalOrder
      }
      let labelOrder = lhs.displayLabel.localizedStandardCompare(rhs.displayLabel)
      if labelOrder != .orderedSame { return labelOrder == .orderedAscending }
      return lhs.canSyncID.uuidString < rhs.canSyncID.uuidString
    }
  }

  static func canonicalFamily(
    id: DrinkFamilyID,
    families: [DrinkFamily]
  ) -> DrinkFamily? {
    families.filter { !$0.isTombstoned && $0.familyIDRaw == id.rawValue }
      .max(by: familyMutationPrecedes)
  }

  static func canonicalVariant(
    id: UUID,
    variants: [PackagingVariant]
  ) -> PackagingVariant? {
    variants.filter { $0.syncID == id }.max(by: variantMutationPrecedes)
  }

  @discardableResult
  static func createFamily(
    id: DrinkFamilyID,
    brandID: BrandID,
    catalogueDrinkID: String?,
    displayName: String,
    sharedValues: DrinkFamilySharedValues? = nil,
    context: ModelContext
  ) throws -> DrinkFamily {
    let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedName.isEmpty else { throw StoreError.emptyFamilyName }
    let storedCatalogueDrinkID = catalogueDrinkID?.nilIfEmpty
    guard hasValidFamilyIdentity(
      id: id,
      brandIDRaw: brandID.rawValue,
      catalogueDrinkID: storedCatalogueDrinkID
    ) else {
      throw StoreError.invalidFamilyIdentity
    }
    // Family identity is globally stable within the user's graph. Refuse a second live row at the
    // authoring boundary rather than relying on later CloudKit reconciliation to choose a winner.
    let existingFamilies = try context.fetch(FetchDescriptor<DrinkFamily>())
    guard !existingFamilies.contains(where: {
      !$0.isTombstoned && $0.familyIDRaw == id.rawValue
    }) else {
      throw StoreError.duplicateStableIdentity
    }
    let family = DrinkFamily(
      familyIDRaw: id.rawValue,
      brandIDRaw: brandID.rawValue,
      catalogueDrinkIDRaw: storedCatalogueDrinkID,
      displayName: trimmedName
    )
    if var sharedValues {
      // The explicit family name is the canonical drink name; the source Can supplies only the
      // remaining shared taste profile when a family is first linked.
      sharedValues.name = trimmedName
      family.applySharedValues(sharedValues)
    }
    context.insert(family)
    return family
  }

  @discardableResult
  static func createVariant(
    id: UUID = UUID(),
    family: DrinkFamily,
    values: PackagingVariantEditableValues,
    logicalOrder: Int,
    context: ModelContext
  ) throws -> PackagingVariant {
    guard !family.isTombstoned else { throw StoreError.missingFamily }
    guard hasValidFamilyIdentity(
      id: family.familyID,
      brandIDRaw: family.brandIDRaw,
      catalogueDrinkID: family.catalogueDrinkIDRaw
    ) else {
      throw StoreError.invalidFamilyIdentity
    }
    // UUID collisions are exceptionally unlikely, but accepting one would merge unrelated
    // metadata during CloudKit reconciliation and backup restore.
    let existingVariants = try context.fetch(FetchDescriptor<PackagingVariant>())
    guard !existingVariants.contains(where: { !$0.isTombstoned && $0.syncID == id }) else {
      throw StoreError.duplicateStableIdentity
    }
    let normalised = try normalised(values)
    let variant = PackagingVariant(
      syncID: id,
      familyIDRaw: family.familyIDRaw,
      brandIDRaw: family.brandIDRaw,
      displayLabel: normalised.displayLabel,
      releaseYear: normalised.releaseYear,
      periodLabel: normalised.periodLabel,
      market: normalised.market,
      distinguishingNote: normalised.note,
      logicalOrder: logicalOrder
    )
    context.insert(variant)
    return variant
  }

  static func assign(
    can: Can,
    to variant: PackagingVariant,
    family: DrinkFamily,
    links: [PackagingVariantLink],
    context: ModelContext,
    at date: Date = .now
  ) throws {
    guard can.brandIDRaw == family.brandIDRaw,
      variant.brandIDRaw == family.brandIDRaw
    else { throw StoreError.crossBrandOwnership }
    guard hasValidFamilyIdentity(
      id: family.familyID,
      brandIDRaw: family.brandIDRaw,
      catalogueDrinkID: family.catalogueDrinkIDRaw
    ) else {
      throw StoreError.invalidFamilyIdentity
    }
    guard variant.familyIDRaw == family.familyIDRaw else { throw StoreError.familyMismatch }
    guard !family.isTombstoned else { throw StoreError.missingFamily }
    guard !variant.isTombstoned else { throw StoreError.missingVariant }

    let candidates = links.filter { $0.canSyncID == can.syncID }
    let link = candidates.max(by: linkMutationPrecedes) ?? PackagingVariantLink(
      canSyncID: can.syncID,
      variantID: variant.syncID,
      familyIDRaw: family.familyIDRaw,
      brandIDRaw: can.brandIDRaw,
      isLinked: true,
      requiresResolution: false
    )
    if link.modelContext == nil { context.insert(link) }
    link.variantID = variant.syncID
    link.familyIDRaw = family.familyIDRaw
    link.brandIDRaw = can.brandIDRaw
    link.isLinked = true
    link.requiresResolution = false
    link.recordMutation(at: date)

    // A can has at most one live assignment. Older rows become explicit unlink tombstones rather
    // than disappearing in a way that a delayed CloudKit replica could misinterpret.
    for duplicate in candidates where duplicate !== link && duplicate.isLinked {
      duplicate.isLinked = false
      duplicate.recordMutation(at: date)
    }

    if !family.sharedProfileIsSet {
      let familyCanIDs = Set((links + [link]).filter {
        $0.isLinked && $0.familyIDRaw == family.familyIDRaw
      }.map(\.canSyncID))
      let source = try context.fetch(FetchDescriptor<Can>())
        .filter { familyCanIDs.contains($0.syncID) }
        .min(by: sharedProfileSourcePrecedes) ?? can
      // Older V5 rows have no shared profile. The oldest linked record is a stable seed across
      // devices, while the explicit family name remains the canonical underlying drink name.
      family.applySharedValues(
        DrinkFamilySharedValues(can: source, nameOverride: family.displayName),
        at: date
      )
    }
    try applySharedProfile(of: family, to: can, context: context, at: date)
    // A family-shared story is opt-in. Once enabled, every later assignment inherits the same
    // canonical text while families with sharing disabled retain each Can's independent story.
    if let sharedStory = family.sharedStory {
      can.story = sharedStory
    }
  }

  static func updateSharedProfile(
    from can: Can,
    context: ModelContext,
    at date: Date = .now
  ) throws {
    let links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    guard let link = activeLink(for: can, links: links) else { return }
    let families = try context.fetch(FetchDescriptor<DrinkFamily>())
    guard let family = canonicalFamily(id: link.familyID, families: families) else {
      throw StoreError.missingFamily
    }
    let values = DrinkFamilySharedValues(can: can)
    if family.sharedValues != values {
      family.applySharedValues(values, at: date)
    }
    try applySharedProfileToLinkedCans(
      family,
      links: links,
      context: context,
      at: date
    )
  }

  // Bulk edits add to the authoritative family profile, rather than replacing it with a Can
  // projection that may be stale while iCloud is hydrating. The caller owns save and rollback.
  static func appendFlavourTags(
    _ tags: [Tag],
    to can: Can,
    context: ModelContext,
    at date: Date = .now
  ) throws {
    let additions = tags.filter {
      $0.kind == .flavour && ($0.brandIDRaw == nil || $0.brandIDRaw == can.brandIDRaw)
    }
    guard !additions.isEmpty else { return }
    let links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    guard let link = activeLink(for: can, links: links) else {
      // Unlinked drinks keep their established additive behavior and individual ownership.
      for tag in additions where !can.flavourTags.contains(where: { $0.syncID == tag.syncID }) {
        can.flavourTags.append(tag)
      }
      return
    }
    let families = try context.fetch(FetchDescriptor<DrinkFamily>())
    guard let family = canonicalFamily(id: link.familyID, families: families) else {
      throw StoreError.missingFamily
    }
    guard family.brandIDRaw == can.brandIDRaw, link.brandIDRaw == can.brandIDRaw else {
      throw StoreError.crossBrandOwnership
    }
    var values = try validatedSharedValues(of: family)
      ?? DrinkFamilySharedValues(can: can, nameOverride: family.displayName)
    values.flavourTagSyncIDs = Array(Set(values.flavourTagSyncIDs + additions.map(\.syncID)))
      .sorted { $0.uuidString.lowercased() < $1.uuidString.lowercased() }
    if family.sharedValues != values {
      family.applySharedValues(values, at: date)
    }
    try applySharedProfileToLinkedCans(family, links: links, context: context, at: date)
  }

  static func applySharedProfile(
    of family: DrinkFamily,
    to can: Can,
    context: ModelContext,
    at date: Date = .now
  ) throws {
    guard let values = try validatedSharedValues(of: family) else { return }
    let tagsByID = try availableTagsByID(in: context)
    guard values.flavourTagSyncIDs.allSatisfy({ tagsByID[$0] != nil }) else {
      throw StoreError.sharedFlavourTagsUnavailable
    }
    _ = apply(values, to: can, tagsByID: tagsByID, at: date)
  }

  static func updateStory(
    _ story: String,
    for can: Can,
    family: DrinkFamily?,
    shareAcrossVariants: Bool,
    links: [PackagingVariantLink],
    context: ModelContext,
    at date: Date = .now
  ) throws {
    let activeLink = activeLink(for: can, links: links)
    let hasExactFamily = activeLink?.requiresResolution == false
      && activeLink?.familyIDRaw == family?.familyIDRaw
      && activeLink?.brandIDRaw == can.brandIDRaw
      && family?.brandIDRaw == can.brandIDRaw
      && family?.isTombstoned == false

    if shareAcrossVariants {
      guard let family, hasExactFamily else { throw StoreError.missingFamily }
      if family.sharedStory != story {
        family.sharedStory = story
        family.recordMutation(at: date)
      }
      let linkedCanIDs = Set(links.filter {
        $0.isLinked && !$0.requiresResolution
          && $0.familyIDRaw == family.familyIDRaw
          && $0.brandIDRaw == family.brandIDRaw
      }.map(\.canSyncID))
      // Story edits historically save without advancing each Can's app-level edit revision. The
      // family revision is the sync authority, and reconciliation repairs any delayed Can copy.
      for linkedCan in try context.fetch(FetchDescriptor<Can>())
      where linkedCanIDs.contains(linkedCan.syncID)
        && linkedCan.brandIDRaw == family.brandIDRaw
        && linkedCan.story != story {
        linkedCan.story = story
      }
      return
    }

    if let family, hasExactFamily, family.sharedStory != nil {
      // Switching sharing off preserves the last projected text on every package. Only future
      // edits diverge, so opting out never destroys another variant's existing story.
      family.sharedStory = nil
      family.recordMutation(at: date)
    }
    can.story = story
  }

  static func unassign(
    can: Can,
    links: [PackagingVariantLink],
    at date: Date = .now
  ) {
    for link in links where link.canSyncID == can.syncID && link.isLinked {
      link.isLinked = false
      link.requiresResolution = false
      link.recordMutation(at: date)
    }
  }

  static func updateVariant(
    _ variant: PackagingVariant,
    values: PackagingVariantEditableValues,
    at date: Date = .now
  ) throws {
    guard !variant.isTombstoned else { throw StoreError.missingVariant }
    let normalisedValues = try normalised(values)
    // Saving an unchanged form must not create a synthetic revision that could outrank a genuine
    // edit imported from another device.
    guard normalisedValues != variant.editableValues else { return }
    variant.apply(normalisedValues, at: date)
  }

  static func setArchived(
    _ variant: PackagingVariant,
    isArchived: Bool,
    at date: Date = .now
  ) {
    guard variant.isArchived != isArchived else { return }
    variant.isArchived = isArchived
    variant.recordMutation(at: date)
  }

  static func reorder(
    _ orderedVariants: [PackagingVariant],
    at date: Date = .now
  ) {
    for (index, variant) in orderedVariants.enumerated() where variant.logicalOrder != index {
      variant.logicalOrder = index
      variant.recordMutation(at: date)
    }
  }

  static func deleteVariant(
    _ variant: PackagingVariant,
    links: [PackagingVariantLink],
    at date: Date = .now
  ) throws {
    guard !links.contains(where: { $0.isLinked && $0.variantID == variant.syncID }) else {
      throw StoreError.linkedVariantCannotBeDeleted
    }
    variant.isTombstoned = true
    variant.isArchived = true
    variant.recordMutation(at: date)
  }

  @discardableResult
  static func deleteVariantUnlinkingRecords(
    _ variant: PackagingVariant,
    links: [PackagingVariantLink],
    at date: Date = .now
  ) throws -> Int {
    let linkedAssignments = links.filter {
      $0.isLinked && $0.variantID == variant.syncID
    }
    // Keep each assignment as an explicit CloudKit tombstone. Only the scalar packaging link is
    // removed; the physical Can and all of its package-specific history remain unchanged.
    for link in linkedAssignments {
      link.isLinked = false
      link.requiresResolution = false
      link.recordMutation(at: date)
    }
    // Reuse the guarded deletion boundary after every matching live link has been deactivated.
    // The caller saves both parts as one ModelContext transaction and rolls back either together.
    try deleteVariant(variant, links: links, at: date)
    return linkedAssignments.count
  }

  static func deleteFamily(
    _ family: DrinkFamily,
    variants: [PackagingVariant],
    links: [PackagingVariantLink],
    at date: Date = .now
  ) throws {
    guard !links.contains(where: { $0.isLinked && $0.familyIDRaw == family.familyIDRaw }) else {
      throw StoreError.linkedFamilyCannotBeDeleted
    }
    for variant in variants where variant.familyIDRaw == family.familyIDRaw && !variant.isTombstoned {
      variant.isTombstoned = true
      variant.isArchived = true
      variant.recordMutation(at: date)
    }
    family.isTombstoned = true
    family.isArchived = true
    family.recordMutation(at: date)
  }

  @discardableResult
  static func reconcile(in context: ModelContext, at date: Date = .now) throws -> Bool {
    // Adoption tests and preserved rollback stores can still mount the frozen V4 schema. They have
    // no packaging graph to reconcile, while every live V7 store contains all three entities.
    let entities = context.container.schema.entitiesByName
    guard entities["DrinkFamily"] != nil,
      entities["PackagingVariant"] != nil,
      entities["PackagingVariantLink"] != nil
    else { return false }
    let families = try context.fetch(FetchDescriptor<DrinkFamily>())
    let variants = try context.fetch(FetchDescriptor<PackagingVariant>())
    let links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    let allCans = try context.fetch(FetchDescriptor<Can>())
    var changed = false

    // Equal family IDs are duplicates regardless of their display names. The newest deterministic
    // winner remains active. Duplicate cleanup is not a user deletion: preserve the loser's
    // mutation clock and every tie-break field (including isArchived), so cleanup cannot outrank
    // the winner on this pass, the next pass, or when a delayed replica arrives. Explicit deletion
    // still records a newer mutation through deleteVariant/deleteFamily and remains authoritative.
    // An exact top tie remains untouched because fetch order is not stable between CloudKit peers.
    for group in Dictionary(grouping: families.filter { !$0.familyIDRaw.isEmpty }, by: \.familyIDRaw).values
    where group.count > 1 {
      guard let winner = uniqueWinner(in: group) else { continue }
      for duplicate in group where duplicate !== winner && !duplicate.isTombstoned {
        duplicate.isTombstoned = true
        changed = true
      }
    }

    // Equal labels are intentionally not duplicates. Only the immutable UUID can identify a
    // duplicate variant row delivered by separate replicas or malformed restore data.
    for group in Dictionary(grouping: variants, by: \.syncID).values where group.count > 1 {
      guard let winner = uniqueWinner(in: group) else { continue }
      for duplicate in group where duplicate !== winner && !duplicate.isTombstoned {
        duplicate.isTombstoned = true
        changed = true
      }
    }

    for group in Dictionary(grouping: links.filter(\.isLinked), by: \.canSyncID).values
    where group.count > 1 {
      guard let winner = uniqueWinner(in: group) else { continue }
      for duplicate in group where duplicate !== winner {
        duplicate.isLinked = false
        duplicate.recordMutation(at: date)
        changed = true
      }
    }

    let cansByID = Dictionary(
      grouping: allCans,
      by: \.syncID
    ).compactMapValues { duplicates in
      // A legacy store can preserve duplicate tracking identities. Pick one deterministic owner
      // for validation instead of crashing while recovery tooling is still available to the user.
      duplicates.max {
        if $0.revision != $1.revision { return $0.revision < $1.revision }
        if $0.updatedAt != $1.updatedAt { return $0.updatedAt < $1.updatedAt }
        return String(describing: $0.persistentModelID)
          < String(describing: $1.persistentModelID)
      }
    }
    let familyByID = Dictionary(
      grouping: families,
      by: \.familyIDRaw
    ).compactMapValues { $0.max(by: familyMutationPrecedes) }
    let variantByID = Dictionary(
      grouping: variants,
      by: \.syncID
    ).compactMapValues { $0.max(by: variantMutationPrecedes) }

    for link in links where link.isLinked {
      guard let can = cansByID[link.canSyncID],
        let family = familyByID[link.familyIDRaw],
        let variant = variantByID[link.variantID]
      else {
        // Missing rows may still be hydrating, so retain the complete stored identity unchanged.
        if !link.requiresResolution {
          link.requiresResolution = true
          link.recordMutation(at: date)
          changed = true
        }
        continue
      }
      let hasMatchingIdentity = can.brandIDRaw == link.brandIDRaw
        && family.brandIDRaw == link.brandIDRaw
        && variant.brandIDRaw == link.brandIDRaw
        && variant.familyIDRaw == link.familyIDRaw
        && hasValidFamilyIdentity(
          id: family.familyID,
          brandIDRaw: family.brandIDRaw,
          catalogueDrinkID: family.catalogueDrinkIDRaw
        )
      if hasMatchingIdentity, variant.isTombstoned {
        // An explicit unlink-and-delete transaction has a newer, destructive user intent than a
        // delayed live assignment. Preserve the variant tombstone and deactivate the stale link
        // so reconciliation cannot resurrect the deleted package as an archived row.
        link.isLinked = false
        link.requiresResolution = false
        link.recordMutation(at: date)
        changed = true
        continue
      }
      if link.requiresResolution == hasMatchingIdentity {
        link.requiresResolution = !hasMatchingIdentity
        link.recordMutation(at: date)
        changed = true
      }
      if hasMatchingIdentity, family.isTombstoned {
        family.isTombstoned = false
        family.isArchived = true
        family.recordMutation(at: date)
        changed = true
      }
    }

    let tagsByID = try availableTagsByID(in: context)
    for family in familyByID.values where !family.isTombstoned {
      let liveFamilyLinks = links.filter {
        $0.isLinked && !$0.requiresResolution && $0.familyIDRaw == family.familyIDRaw
      }
      let linkedCans = liveFamilyLinks.compactMap { cansByID[$0.canSyncID] }
        .filter { $0.brandIDRaw == family.brandIDRaw }
      guard !linkedCans.isEmpty else { continue }

      if !family.sharedProfileIsSet,
        let source = linkedCans.min(by: sharedProfileSourcePrecedes) {
        // The oldest physical record is stable across devices and gives upgraded families one
        // deterministic source instead of letting CloudKit arrival order choose shared taste data.
        family.applySharedValues(
          DrinkFamilySharedValues(can: source, nameOverride: family.displayName),
          at: date
        )
        changed = true
      }
      if let values = try? validatedSharedValues(of: family),
        values.flavourTagSyncIDs.allSatisfy({ tagsByID[$0] != nil }) {
        for can in linkedCans where apply(values, to: can, tagsByID: tagsByID, at: date) {
          changed = true
        }
      }
      if let sharedStory = family.sharedStory {
        for can in linkedCans where can.story != sharedStory {
          // The family record carries the mutation clock; Can.story remains compatible with the
          // dedicated editor's established no-Can-revision save behaviour.
          can.story = sharedStory
          changed = true
        }
      }
    }

    if changed { try context.saveWithRollback() }
    return changed
  }

  static func variantOrderPrecedes(
    _ lhs: PackagingVariant,
    _ rhs: PackagingVariant
  ) -> Bool {
    if lhs.logicalOrder != rhs.logicalOrder { return lhs.logicalOrder < rhs.logicalOrder }
    let labelOrder = lhs.displayLabel.localizedCaseInsensitiveCompare(rhs.displayLabel)
    if labelOrder != .orderedSame { return labelOrder == .orderedAscending }
    return lhs.syncID.uuidString < rhs.syncID.uuidString
  }

  // Collection projection and reconciliation must rank duplicate rows identically. These typed
  // entry points keep the private mutation-record abstraction out of the view layer.
  static func familyMutationPrecedes(_ lhs: DrinkFamily, _ rhs: DrinkFamily) -> Bool {
    recordMutationPrecedes(lhs, rhs)
  }

  static func variantMutationPrecedes(
    _ lhs: PackagingVariant,
    _ rhs: PackagingVariant
  ) -> Bool {
    recordMutationPrecedes(lhs, rhs)
  }

  static func linkMutationPrecedes(
    _ lhs: PackagingVariantLink,
    _ rhs: PackagingVariantLink
  ) -> Bool {
    recordMutationPrecedes(lhs, rhs)
  }

  private static func normalised(
    _ values: PackagingVariantEditableValues
  ) throws -> PackagingVariantEditableValues {
    let label = values.displayLabel.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !label.isEmpty else { throw StoreError.emptyVariantLabel }
    return PackagingVariantEditableValues(
      displayLabel: label,
      releaseYear: values.releaseYear,
      periodLabel: values.periodLabel?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
      market: values.market?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
      note: values.note?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    )
  }

  private static func applySharedProfileToLinkedCans(
    _ family: DrinkFamily,
    links: [PackagingVariantLink],
    context: ModelContext,
    at date: Date
  ) throws {
    guard let values = try validatedSharedValues(of: family) else { return }
    let tagsByID = try availableTagsByID(in: context)
    guard values.flavourTagSyncIDs.allSatisfy({ tagsByID[$0] != nil }) else {
      throw StoreError.sharedFlavourTagsUnavailable
    }
    let linkedIDs = Set(links.filter {
      $0.isLinked && $0.familyIDRaw == family.familyIDRaw && $0.brandIDRaw == family.brandIDRaw
    }.map(\.canSyncID))
    // A malformed or partially moved link cannot project another brand's scoped flavour tags.
    for can in try context.fetch(FetchDescriptor<Can>())
    where linkedIDs.contains(can.syncID) && can.brandIDRaw == family.brandIDRaw {
      _ = apply(values, to: can, tagsByID: tagsByID, at: date)
    }
  }

  private static func apply(
    _ values: DrinkFamilySharedValues,
    to can: Can,
    tagsByID: [UUID: Tag],
    at date: Date
  ) -> Bool {
    guard DrinkFamilySharedValues(can: can) != values else { return false }
    can.name = values.name
    can.aliases = values.aliases
    can.rating = values.rating
    can.tasteRating = values.tasteRating
    can.flavourTags = values.flavourTagSyncIDs.compactMap { tagsByID[$0] }
    can.recordMutation(at: date)
    return true
  }

  private static func validatedSharedValues(
    of family: DrinkFamily
  ) throws -> DrinkFamilySharedValues? {
    guard family.sharedProfileIsSet else { return nil }
    let rawIDs = family.sharedFlavourTagSyncIDRaws ?? []
    let parsedIDs = rawIDs.compactMap(UUID.init(uuidString:))
    guard parsedIDs.count == rawIDs.count,
      !family.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      throw StoreError.invalidSharedProfile
    }
    return DrinkFamilySharedValues(
      name: family.displayName,
      aliases: family.sharedAliases,
      rating: family.sharedRating,
      tasteRating: family.sharedTasteRating,
      flavourTagSyncIDs: parsedIDs
    )
  }

  private static func availableTagsByID(in context: ModelContext) throws -> [UUID: Tag] {
    Dictionary(
      try context.fetch(FetchDescriptor<Tag>()).map { ($0.syncID, $0) },
      uniquingKeysWith: { current, _ in current }
    )
  }

  private static func sharedProfileSourcePrecedes(_ lhs: Can, _ rhs: Can) -> Bool {
    if lhs.dateAdded != rhs.dateAdded { return lhs.dateAdded < rhs.dateAdded }
    return lhs.syncID.uuidString.lowercased() < rhs.syncID.uuidString.lowercased()
  }

  private static func hasValidFamilyIdentity(
    id: DrinkFamilyID,
    brandIDRaw: String,
    catalogueDrinkID: String?
  ) -> Bool {
    guard !brandIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return false
    }
    if id.isCatalogueBacked {
      guard let catalogueDrinkID = catalogueDrinkID?.nilIfEmpty else { return false }
      return DrinkFamilyID.catalogue(
        brandID: BrandID(rawValue: brandIDRaw),
        catalogueDrinkID: catalogueDrinkID
      ) == id
    }
    guard let userUUID = id.userUUID, catalogueDrinkID?.nilIfEmpty == nil else { return false }
    return DrinkFamilyID.user(userUUID) == id
  }

  private static func recordMutationPrecedes<Model>(
    _ lhs: Model,
    _ rhs: Model
  ) -> Bool where Model: PackagingVariantMutationRecord {
    if lhs.variantRevision != rhs.variantRevision {
      return lhs.variantRevision < rhs.variantRevision
    }
    if lhs.variantUpdatedAt != rhs.variantUpdatedAt {
      return lhs.variantUpdatedAt < rhs.variantUpdatedAt
    }
    return lhs.variantStableTieBreak < rhs.variantStableTieBreak
  }

  private static func uniqueWinner<Model>(
    in candidates: [Model]
  ) -> Model? where Model: PackagingVariantMutationRecord {
    let ordered = candidates.sorted(by: recordMutationPrecedes)
    guard let winner = ordered.last else { return nil }
    guard let runnerUp = ordered.dropLast().last else { return winner }
    // If neither candidate precedes the other, their full deterministic clocks are equal. Picking
    // one would make separate devices tombstone different physical rows solely by fetch order.
    guard recordMutationPrecedes(runnerUp, winner) else { return nil }
    return winner
  }
}

// A tiny protocol lets family, variant and link duplicate selection share one deterministic clock
// without exposing mutable identity outside their model declarations.
private protocol PackagingVariantMutationRecord {
  var variantRevision: Int64 { get }
  var variantUpdatedAt: Date { get }
  var variantStableTieBreak: String { get }
}

extension DrinkFamily: PackagingVariantMutationRecord {
  fileprivate var variantRevision: Int64 { revision }
  fileprivate var variantUpdatedAt: Date { updatedAt }
  fileprivate var variantStableTieBreak: String {
    let aliases = sharedAliases?.joined(separator: "\u{1f}") ?? ""
    let tasteRating = sharedTasteRating.map { String($0) } ?? ""
    let flavourIDs = sharedFlavourTagSyncIDRaws?.joined(separator: "\u{1f}") ?? ""
    let components: [String] = [
      syncID.uuidString,
      familyIDRaw,
      brandIDRaw,
      catalogueDrinkIDRaw ?? "",
      displayName,
      String(sharedProfileIsSet),
      aliases,
      String(sharedRating),
      tasteRating,
      flavourIDs,
      sharedStory.map { "set:\($0)" } ?? "unset",
      String(isArchived),
      String(isDeleted),
    ]
    return components.joined(separator: "|")
  }
}

extension PackagingVariant: PackagingVariantMutationRecord {
  fileprivate var variantRevision: Int64 { revision }
  fileprivate var variantUpdatedAt: Date { updatedAt }
  fileprivate var variantStableTieBreak: String {
    [
      syncID.uuidString, familyIDRaw, brandIDRaw, displayLabel,
      releaseYear.map(String.init) ?? "", periodLabel ?? "", market ?? "",
      distinguishingNote ?? "", String(logicalOrder), String(isArchived), String(isDeleted),
    ].joined(separator: "|")
  }
}

extension PackagingVariantLink: PackagingVariantMutationRecord {
  fileprivate var variantRevision: Int64 { revision }
  fileprivate var variantUpdatedAt: Date { updatedAt }
  fileprivate var variantStableTieBreak: String {
    [
      syncID.uuidString, canSyncID.uuidString, variantID.uuidString, familyIDRaw, brandIDRaw,
      String(isLinked), String(requiresResolution),
    ].joined(separator: "|")
  }
}

private extension String {
  nonisolated var nilIfEmpty: String? { isEmpty ? nil : self }
}
