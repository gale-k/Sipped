import Foundation
import SwiftData

// The adoption coordinator persists this ledger beside its migration state. Reusing it after an
// interruption gives V3 records without an app-owned ID the same V4 sync identity on every attempt.
nonisolated struct SippedV4MigrationIdentityAssignments: Codable, Equatable, Sendable {
  private(set) var assignmentsBySourceKey: [String: UUID] = [:]

  init(assignmentsBySourceKey: [String: UUID] = [:]) {
    self.assignmentsBySourceKey = assignmentsBySourceKey
  }

  @MainActor
  mutating func syncID<Model: PersistentModel>(
    for model: Model,
    entityName: String,
    persistentIdentifierEncoder: (PersistentIdentifier) throws -> Data =
      SippedV4MigrationIdentityAssignments.encodePersistentIdentifier
  ) throws -> UUID {
    let encodedIdentifier: Data
    do {
      encodedIdentifier = try persistentIdentifierEncoder(model.persistentModelID)
    } catch {
      // A best-effort textual fallback is not guaranteed to survive an OS update. Abort before
      // allocating an identity so an interrupted retry cannot mint a second cloud record.
      throw SippedV4MigrationIdentityError.sourceIdentifierEncodingFailed(
        entityName: entityName
      )
    }
    let sourceKey = "\(entityName)|\(encodedIdentifier.base64EncodedString())"
    if let existing = assignmentsBySourceKey[sourceKey] {
      return existing
    }

    let allocated = UUID()
    assignmentsBySourceKey[sourceKey] = allocated
    return allocated
  }

  static func encodePersistentIdentifier(
    _ identifier: PersistentIdentifier
  ) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(identifier)
  }
}

nonisolated enum SippedV4MigrationIdentityError: LocalizedError, Equatable {
  case sourceIdentifierEncodingFailed(entityName: String)

  var errorDescription: String? {
    switch self {
    case .sourceIdentifierEncodingFailed(let entityName):
      "Sipped could not create a stable migration identity for the V3 \(entityName) record."
    }
  }
}

// The value snapshot is the safety boundary between the two stores. Callers release the local V3
// container after snapshotting and only then open the V4 destination, avoiding simultaneous
// same-named versioned entities and guaranteeing that V3 can never inherit V4 configuration.
nonisolated struct SippedV3ToV4Snapshot: Codable, Equatable, Sendable {
  struct CanRecord: Codable, Equatable, Sendable {
    let syncID: UUID
    let backupID: UUID
    let createdAt: Date
    let updatedAt: Date
    let revision: Int64
    let name: String
    let brandIDRaw: String
    let catalogueDrinkIDRaw: String?
    let aliases: [String]?
    let manuallyStoredBarcodes: [String]?
    let statusRaw: String
    let notes: String
    let story: String
    let hasStory: Bool
    let hasTexture: Bool
    let rating: Double
    let tasteRating: Double?
    let canDesignRating: Double?
    let chaosRating: Double?
    let emotionalAttachmentRating: Double?
    let photoData: Data?
    let photoRevision: UUID
    let dateAdded: Date
    let dateBought: Date?
    let dateDrank: Date?
    let customPrice: Double?
    let customCaffeineMilligrams: Int?
    let customTaurineMilligrams: Int?
    let customSugarGrams: Int?
    let customSizeMilliliters: Int?
    let isFavourite: Bool
    let shelfNames: [String]?
    let contextTags: [String]?
    let occasionTagRaw: String?
    let moodTagRaw: String?
    let occasionTags: [String]?
    let moodTags: [String]?
    let temperatureRaw: String?
    let sizeRaw: String?
    let buyAgainRaw: String?
    let flavourTagSyncIDs: [UUID]
    let editionTagSyncIDs: [UUID]
    let specialTagSyncIDs: [UUID]
  }

  struct TagRecord: Codable, Equatable, Sendable {
    let syncID: UUID
    let createdAt: Date
    let updatedAt: Date
    let revision: Int64
    let name: String
    let kindRaw: String
    let brandIDRaw: String?
    let caffeineMilligrams: Int?
    let taurineMilligrams: Int?
    let sugarGrams: Int?
    let completionTotal: Int?
  }

  struct ExpeditionPackRecord: Codable, Equatable, Sendable {
    let syncID: UUID
    let createdAt: Date
    let updatedAt: Date
    let revision: Int64
    let packID: String
    let brandIDRaw: String?
    let packTypeRaw: String
    let title: String
    let countryOrRegion: String?
    let lastUpdated: Date
    let sourceNotes: String
    let customIcon: String?
    let importedAt: Date
    let isActive: Bool
  }

  struct ExpeditionItemRecord: Codable, Equatable, Sendable {
    let syncID: UUID
    let createdAt: Date
    let updatedAt: Date
    let revision: Int64
    let itemID: String
    let globalDrinkKey: String
    let brandIDRaw: String?
    let canonicalName: String
    let brand: String
    // Optional storage distinguishes a fully hydrated empty list from a CloudKit field that has
    // not arrived yet. V3 capture always supplies a value; V4-to-V4 capture preserves nil.
    let aliases: [String]?
    let availability: String
    let rarity: String
    let priority: Int
    let bestStores: [String]?
    let itemNotes: String
    let originalOrder: Int
    let packSyncID: UUID?
  }

  struct AssociationRecord: Codable, Equatable, Sendable {
    let syncID: UUID
    let createdAt: Date
    let revision: Int64
    let globalDrinkKey: String
    let brandIDRaw: String?
    let targetDrinkBackupID: UUID?
    let targetCanSyncID: UUID?
    let lastKnownDrinkName: String
    let sourceRaw: String
    let requiresResolution: Bool
    let updatedAt: Date
  }

  let cans: [CanRecord]
  let tags: [TagRecord]
  let expeditionPacks: [ExpeditionPackRecord]
  let expeditionItems: [ExpeditionItemRecord]
  let associations: [AssociationRecord]
}

nonisolated struct SippedV3ToV4CopyReport: Equatable, Sendable {
  let canCount: Int
  let tagCount: Int
  let expeditionPackCount: Int
  let expeditionItemCount: Int
  let associationCount: Int
  let unresolvedAssociationCount: Int
}

nonisolated enum SippedV4ExistingRecordWritePolicy: Equatable, Sendable {
  case replace
  case insertOnly
  case requireAbsent
}

nonisolated enum SippedV3ToV4CopyError: LocalizedError, Equatable {
  case duplicateDestinationSyncID(entityName: String, syncID: UUID)
  case conflictingDestinationRecord(entityName: String, syncID: UUID)
  case missingSnapshotRelationship(entityName: String)
  case sourceHasPendingChanges

  var errorDescription: String? {
    switch self {
    case .duplicateDestinationSyncID(let entityName, let syncID):
      "The V4 staging store contains duplicate \(entityName) sync ID \(syncID)."
    case .conflictingDestinationRecord(let entityName, let syncID):
      "The V4 destination already contains different \(entityName) data for sync ID \(syncID)."
    case .missingSnapshotRelationship(let entityName):
      "A V3 \(entityName) relationship could not be represented in the V4 snapshot."
    case .sourceHasPendingChanges:
      "The V3 store has unsaved changes and cannot be snapshotted safely."
    }
  }
}

// This is a non-destructive cross-store copy, not a SwiftData migration stage. The split snapshot
// and write APIs make the required close-V3-before-open-V4 ordering explicit to issue #150.
@MainActor
enum SippedV3ToV4Copy {
  // Initial cloud seeding is insert-only. An interrupted retry may see records written by the same
  // operation, but they must be byte-for-value identical before any absent records are inserted.
  // A newer or independently imported row is rejected without being overwritten.
  static func preflightInitialSeed(
    _ snapshot: SippedV3ToV4Snapshot,
    in destinationContainer: ModelContainer
  ) throws {
    let actual = try SippedV4VerificationSnapshot.contentSnapshot(
      from: destinationContainer
    )
    try requireExactExisting(
      actual.cans,
      expected: snapshot.cans,
      entityName: "can",
      syncID: \.syncID
    )
    try requireExactExisting(
      actual.tags,
      expected: snapshot.tags,
      entityName: "tag",
      syncID: \.syncID
    )
    try requireExactExisting(
      actual.expeditionPacks,
      expected: snapshot.expeditionPacks,
      entityName: "expedition pack",
      syncID: \.syncID
    )
    try requireExactExisting(
      actual.expeditionItems,
      expected: snapshot.expeditionItems,
      entityName: "expedition item",
      syncID: \.syncID
    )
    try requireExactExisting(
      actual.associations,
      expected: snapshot.associations,
      entityName: "global drink association",
      syncID: \.syncID
    )
  }

  // A user-approved second-device import may resume after its previous transaction committed.
  // Unrelated cloud rows are allowed, but every overlapping immutable identity must still contain
  // the exact reviewed value. The returned count is durable-write evidence for interruption logic.
  static func preflightReviewedInsert(
    _ snapshot: SippedV3ToV4Snapshot,
    in destinationContainer: ModelContainer
  ) throws -> Int {
    let actual = try SippedV4VerificationSnapshot.contentSnapshot(
      from: destinationContainer
    )
    return try matchingExistingCount(
      actual.cans,
      expected: snapshot.cans,
      entityName: "can",
      syncID: \.syncID
    )
      + matchingExistingCount(
        actual.tags,
        expected: snapshot.tags,
        entityName: "tag",
        syncID: \.syncID
      )
      + matchingExistingCount(
        actual.expeditionPacks,
        expected: snapshot.expeditionPacks,
        entityName: "expedition pack",
        syncID: \.syncID
      )
      + matchingExistingCount(
        actual.expeditionItems,
        expected: snapshot.expeditionItems,
        entityName: "expedition item",
        syncID: \.syncID
      )
      + matchingExistingCount(
        actual.associations,
        expected: snapshot.associations,
        entityName: "global drink association",
        syncID: \.syncID
      )
  }

  // A reviewed second-device graph may coexist with unrelated cloud records. After insertion this
  // verifier proves every reviewed source row arrived exactly, while deliberately ignoring the
  // already-hydrated cloud graph outside those sync identities.
  static func verifyExactSubset(
    _ snapshot: SippedV3ToV4Snapshot,
    in destinationContainer: ModelContainer
  ) throws {
    let actual = try SippedV4VerificationSnapshot.contentSnapshot(
      from: destinationContainer
    )
    try requireExpectedRecords(
      snapshot.cans,
      in: actual.cans,
      entityName: "can",
      syncID: \.syncID
    )
    try requireExpectedRecords(
      snapshot.tags,
      in: actual.tags,
      entityName: "tag",
      syncID: \.syncID
    )
    try requireExpectedRecords(
      snapshot.expeditionPacks,
      in: actual.expeditionPacks,
      entityName: "expedition pack",
      syncID: \.syncID
    )
    try requireExpectedRecords(
      snapshot.expeditionItems,
      in: actual.expeditionItems,
      entityName: "expedition item",
      syncID: \.syncID
    )
    try requireExpectedRecords(
      snapshot.associations,
      in: actual.associations,
      entityName: "global drink association",
      syncID: \.syncID
    )
  }

  static func snapshot(
    from sourceContainer: ModelContainer,
    identityAssignments: inout SippedV4MigrationIdentityAssignments,
    migrationDate: Date = Date.now
  ) throws -> SippedV3ToV4Snapshot {
    // Adoption must first quiesce and save the live V3 context. Silently omitting a pending edit
    // would make the staged V4 copy disagree with both the visible app state and safety backup.
    guard !sourceContainer.mainContext.hasChanges else {
      throw SippedV3ToV4CopyError.sourceHasPendingChanges
    }
    // An isolated read context prevents a pending UI draft from leaking into the adoption
    // snapshot or being mistaken for committed V3 source data.
    let source = ModelContext(sourceContainer)
    let sourceCans = try source.fetch(FetchDescriptor<SippedSchemaV3.Can>())
    let sourceTags = try source.fetch(FetchDescriptor<SippedSchemaV3.Tag>())
    let sourcePacks = try source.fetch(FetchDescriptor<SippedSchemaV3.ExpeditionPack>())
    let sourceItems = try source.fetch(FetchDescriptor<SippedSchemaV3.ExpeditionItem>())
    let sourceAssociations = try source.fetch(
      FetchDescriptor<SippedSchemaV3.GlobalDrinkAssociation>()
    )

    var canSyncIDsBySourceID: [PersistentIdentifier: UUID] = [:]
    for sourceCan in sourceCans {
      canSyncIDsBySourceID[sourceCan.persistentModelID] = try identityAssignments.syncID(
        for: sourceCan,
        entityName: "can"
      )
    }
    var tagSyncIDsBySourceID: [PersistentIdentifier: UUID] = [:]
    for sourceTag in sourceTags {
      tagSyncIDsBySourceID[sourceTag.persistentModelID] = try identityAssignments.syncID(
        for: sourceTag,
        entityName: "tag"
      )
    }
    let packSyncIDsBySourceID = Dictionary(
      uniqueKeysWithValues: sourcePacks.map { ($0.persistentModelID, $0.instanceID) }
    )

    let tags = try sourceTags.map { sourceTag in
      guard let syncID = tagSyncIDsBySourceID[sourceTag.persistentModelID] else {
        throw SippedV3ToV4CopyError.missingSnapshotRelationship(entityName: "tag")
      }
      return SippedV3ToV4Snapshot.TagRecord(
        syncID: syncID,
        createdAt: migrationDate,
        updatedAt: migrationDate,
        revision: 0,
        name: sourceTag.name,
        kindRaw: sourceTag.kind.rawValue,
        brandIDRaw: sourceTag.brandIDRaw,
        caffeineMilligrams: sourceTag.caffeineMilligrams,
        taurineMilligrams: sourceTag.taurineMilligrams,
        sugarGrams: sourceTag.sugarGrams,
        completionTotal: sourceTag.completionTotal
      )
    }

    let cans = try sourceCans.map { sourceCan in
      guard let syncID = canSyncIDsBySourceID[sourceCan.persistentModelID] else {
        throw SippedV3ToV4CopyError.missingSnapshotRelationship(entityName: "can")
      }
      return SippedV3ToV4Snapshot.CanRecord(
        syncID: syncID,
        backupID: sourceCan.backupID,
        createdAt: sourceCan.dateAdded,
        updatedAt: sourceCan.dateAdded,
        revision: 0,
        name: sourceCan.name,
        brandIDRaw: sourceCan.brandIDRaw,
        catalogueDrinkIDRaw: sourceCan.catalogueDrinkIDRaw,
        aliases: sourceCan.aliases,
        manuallyStoredBarcodes: sourceCan.manuallyStoredBarcodes,
        statusRaw: sourceCan.status.rawValue,
        notes: sourceCan.notes,
        story: sourceCan.story,
        hasStory: sourceCan.hasStory,
        hasTexture: sourceCan.hasTexture,
        rating: sourceCan.rating,
        tasteRating: sourceCan.tasteRating,
        canDesignRating: sourceCan.canDesignRating,
        chaosRating: sourceCan.chaosRating,
        emotionalAttachmentRating: sourceCan.emotionalAttachmentRating,
        photoData: sourceCan.photoData,
        photoRevision: sourceCan.photoRevision,
        dateAdded: sourceCan.dateAdded,
        dateBought: sourceCan.dateBought,
        dateDrank: sourceCan.dateDrank,
        customPrice: sourceCan.customPrice,
        customCaffeineMilligrams: sourceCan.customCaffeineMilligrams,
        customTaurineMilligrams: sourceCan.customTaurineMilligrams,
        customSugarGrams: sourceCan.customSugarGrams,
        customSizeMilliliters: sourceCan.customSizeMilliliters,
        isFavourite: sourceCan.isFavourite,
        shelfNames: sourceCan.shelfNames,
        contextTags: sourceCan.contextTags,
        occasionTagRaw: sourceCan.occasionTag?.rawValue,
        moodTagRaw: sourceCan.moodTag?.rawValue,
        occasionTags: sourceCan.occasionTags,
        moodTags: sourceCan.moodTags,
        temperatureRaw: sourceCan.temperature?.rawValue,
        sizeRaw: sourceCan.size?.rawValue,
        buyAgainRaw: sourceCan.buyAgain?.rawValue,
        flavourTagSyncIDs: try relationshipSyncIDs(
          sourceCan.flavourTags,
          using: tagSyncIDsBySourceID
        ),
        editionTagSyncIDs: try relationshipSyncIDs(
          sourceCan.editionTags,
          using: tagSyncIDsBySourceID
        ),
        specialTagSyncIDs: try relationshipSyncIDs(
          sourceCan.specialTags,
          using: tagSyncIDsBySourceID
        )
      )
    }

    let packs = sourcePacks.map { sourcePack in
      SippedV3ToV4Snapshot.ExpeditionPackRecord(
        syncID: sourcePack.instanceID,
        createdAt: sourcePack.importedAt,
        updatedAt: sourcePack.lastUpdated,
        revision: 0,
        packID: sourcePack.packID,
        brandIDRaw: sourcePack.brandIDRaw,
        packTypeRaw: sourcePack.packType.rawValue,
        title: sourcePack.title,
        countryOrRegion: sourcePack.countryOrRegion,
        lastUpdated: sourcePack.lastUpdated,
        sourceNotes: sourcePack.sourceNotes,
        customIcon: sourcePack.customIcon,
        importedAt: sourcePack.importedAt,
        isActive: sourcePack.isActive
      )
    }

    let items = try sourceItems.map { sourceItem in
      let sourcePack = sourceItem.pack
      let packSyncID: UUID?
      if let sourcePack {
        guard let resolvedPackSyncID = packSyncIDsBySourceID[sourcePack.persistentModelID] else {
          throw SippedV3ToV4CopyError.missingSnapshotRelationship(
            entityName: "expedition pack"
          )
        }
        packSyncID = resolvedPackSyncID
      } else {
        packSyncID = nil
      }
      return SippedV3ToV4Snapshot.ExpeditionItemRecord(
        syncID: sourceItem.storageID,
        createdAt: sourcePack?.importedAt ?? migrationDate,
        updatedAt: sourcePack?.lastUpdated ?? migrationDate,
        revision: 0,
        itemID: sourceItem.itemID,
        globalDrinkKey: sourceItem.globalDrinkKey,
        brandIDRaw: sourceItem.brandIDRaw,
        canonicalName: sourceItem.canonicalName,
        brand: sourceItem.brand,
        aliases: sourceItem.aliases,
        availability: sourceItem.availability,
        rarity: sourceItem.rarity,
        priority: sourceItem.priority,
        bestStores: sourceItem.bestStores,
        itemNotes: sourceItem.itemNotes,
        originalOrder: sourceItem.originalOrder,
        packSyncID: packSyncID
      )
    }

    let associations = try sourceAssociations.map { sourceAssociation in
      let matchingSourceCans = sourceCans.filter(sourceAssociation.hasMatchingBrand)
      let targetCanSyncID =
        matchingSourceCans.count == 1
        ? matchingSourceCans.first.flatMap {
          canSyncIDsBySourceID[$0.persistentModelID]
        }
        : nil
      return SippedV3ToV4Snapshot.AssociationRecord(
        syncID: try identityAssignments.syncID(
          for: sourceAssociation,
          entityName: "global drink association"
        ),
        createdAt: sourceAssociation.updatedAt,
        revision: 0,
        globalDrinkKey: sourceAssociation.globalDrinkKey,
        brandIDRaw: sourceAssociation.brandIDRaw,
        targetDrinkBackupID: sourceAssociation.targetDrinkBackupID,
        targetCanSyncID: targetCanSyncID,
        lastKnownDrinkName: sourceAssociation.lastKnownDrinkName,
        sourceRaw: sourceAssociation.source.rawValue,
        requiresResolution: sourceAssociation.requiresResolution || targetCanSyncID == nil,
        updatedAt: sourceAssociation.updatedAt
      )
    }

    return SippedV3ToV4Snapshot(
      cans: cans,
      tags: tags,
      expeditionPacks: packs,
      expeditionItems: items,
      associations: associations
    )
  }

  static func copy(
    _ snapshot: SippedV3ToV4Snapshot,
    to destinationContainer: ModelContainer,
    existingRecordPolicy: SippedV4ExistingRecordWritePolicy = .replace
  ) throws -> SippedV3ToV4CopyReport {
    // Staging writes use their own transaction so save/rollback cannot affect a caller's context.
    let destination = ModelContext(destinationContainer)
    let previousAutosaveEnabled = destination.autosaveEnabled
    destination.autosaveEnabled = false
    var completedWrite = false
    defer {
      destination.autosaveEnabled = previousAutosaveEnabled
      // Missing endpoints are detected before save. Roll back those staged inserts and updates as
      // well as save failures so a retry never starts from an unverified partial destination.
      if !completedWrite {
        destination.rollback()
      }
    }

    var cansBySyncID = try indexedBySyncID(
      try destination.fetch(FetchDescriptor<SippedSchemaV4.Can>()),
      entityName: "can",
      syncID: \.syncID
    )
    var tagsBySyncID = try indexedBySyncID(
      try destination.fetch(FetchDescriptor<SippedSchemaV4.Tag>()),
      entityName: "tag",
      syncID: \.syncID
    )
    var packsBySyncID = try indexedBySyncID(
      try destination.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionPack>()),
      entityName: "expedition pack",
      syncID: \.syncID
    )
    var itemsBySyncID = try indexedBySyncID(
      try destination.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionItem>()),
      entityName: "expedition item",
      syncID: \.syncID
    )
    var associationsBySyncID = try indexedBySyncID(
      try destination.fetch(FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()),
      entityName: "global drink association",
      syncID: \.syncID
    )
    let existingCanIDs = Set(cansBySyncID.keys)
    let existingTagIDs = Set(tagsBySyncID.keys)
    let existingPackIDs = Set(packsBySyncID.keys)
    let existingItemIDs = Set(itemsBySyncID.keys)
    let existingAssociationIDs = Set(associationsBySyncID.keys)
    if existingRecordPolicy == .requireAbsent {
      try rejectExisting(
        snapshot.tags.map(\.syncID),
        in: existingTagIDs,
        entityName: "tag"
      )
      try rejectExisting(
        snapshot.cans.map(\.syncID),
        in: existingCanIDs,
        entityName: "can"
      )
      try rejectExisting(
        snapshot.expeditionPacks.map(\.syncID),
        in: existingPackIDs,
        entityName: "expedition pack"
      )
      try rejectExisting(
        snapshot.expeditionItems.map(\.syncID),
        in: existingItemIDs,
        entityName: "expedition item"
      )
      try rejectExisting(
        snapshot.associations.map(\.syncID),
        in: existingAssociationIDs,
        entityName: "global drink association"
      )
    }

    for record in snapshot.tags {
      if existingRecordPolicy != .replace, existingTagIDs.contains(record.syncID) {
        continue
      }
      let tag =
        tagsBySyncID[record.syncID]
        ?? {
          let created = SippedSchemaV4.Tag(
            syncID: record.syncID,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            revision: record.revision
          )
          destination.insert(created)
          tagsBySyncID[record.syncID] = created
          return created
        }()
      tag.name = record.name
      tag.kindRaw = record.kindRaw
      tag.brandIDRaw = record.brandIDRaw
      tag.caffeineMilligrams = record.caffeineMilligrams
      tag.taurineMilligrams = record.taurineMilligrams
      tag.sugarGrams = record.sugarGrams
      tag.completionTotal = record.completionTotal
      tag.createdAt = record.createdAt
      tag.updatedAt = record.updatedAt
      tag.revision = record.revision
    }

    for record in snapshot.cans {
      if existingRecordPolicy != .replace, existingCanIDs.contains(record.syncID) {
        continue
      }
      let can =
        cansBySyncID[record.syncID]
        ?? {
          let created = SippedSchemaV4.Can(
            syncID: record.syncID,
            backupID: record.backupID,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            revision: record.revision
          )
          destination.insert(created)
          cansBySyncID[record.syncID] = created
          return created
        }()
      copyCanScalars(record, to: can)
      can.createdAt = record.createdAt
      can.updatedAt = record.updatedAt
      can.revision = record.revision
    }

    for record in snapshot.expeditionPacks {
      if existingRecordPolicy != .replace, existingPackIDs.contains(record.syncID) {
        continue
      }
      let pack =
        packsBySyncID[record.syncID]
        ?? {
          let created = SippedSchemaV4.ExpeditionPack(
            syncID: record.syncID,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            revision: record.revision
          )
          destination.insert(created)
          packsBySyncID[record.syncID] = created
          return created
        }()
      pack.packID = record.packID
      pack.brandIDRaw = record.brandIDRaw
      pack.packTypeRaw = record.packTypeRaw
      pack.title = record.title
      pack.countryOrRegion = record.countryOrRegion
      pack.lastUpdated = record.lastUpdated
      pack.sourceNotes = record.sourceNotes
      pack.customIcon = record.customIcon
      pack.importedAt = record.importedAt
      pack.isActive = record.isActive
      pack.createdAt = record.createdAt
      pack.updatedAt = record.updatedAt
      pack.revision = record.revision
    }

    for record in snapshot.expeditionItems {
      if existingRecordPolicy != .replace, existingItemIDs.contains(record.syncID) {
        continue
      }
      let item =
        itemsBySyncID[record.syncID]
        ?? {
          let created = SippedSchemaV4.ExpeditionItem(
            syncID: record.syncID,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            revision: record.revision
          )
          destination.insert(created)
          itemsBySyncID[record.syncID] = created
          return created
        }()
      item.itemID = record.itemID
      item.globalDrinkKey = record.globalDrinkKey
      item.brandIDRaw = record.brandIDRaw
      item.canonicalName = record.canonicalName
      item.brand = record.brand
      item.aliasValues = record.aliases
      item.availability = record.availability
      item.rarity = record.rarity
      item.priority = record.priority
      item.bestStoreValues = record.bestStores
      item.itemNotes = record.itemNotes
      item.originalOrder = record.originalOrder
      item.createdAt = record.createdAt
      item.updatedAt = record.updatedAt
      item.revision = record.revision
    }

    // Relationships are connected only after every endpoint exists, making write order irrelevant.
    for record in snapshot.cans {
      if existingRecordPolicy != .replace, existingCanIDs.contains(record.syncID) {
        continue
      }
      guard let can = cansBySyncID[record.syncID] else {
        throw SippedV3ToV4CopyError.missingSnapshotRelationship(entityName: "can")
      }
      can.flavourTagRecords = try resolvedModels(
        record.flavourTagSyncIDs,
        in: tagsBySyncID,
        entityName: "tag"
      )
      can.editionTagRecords = try resolvedModels(
        record.editionTagSyncIDs,
        in: tagsBySyncID,
        entityName: "tag"
      )
      can.specialTagRecords = try resolvedModels(
        record.specialTagSyncIDs,
        in: tagsBySyncID,
        entityName: "tag"
      )
    }

    for record in snapshot.expeditionItems {
      if existingRecordPolicy != .replace, existingItemIDs.contains(record.syncID) {
        continue
      }
      guard let item = itemsBySyncID[record.syncID] else {
        throw SippedV3ToV4CopyError.missingSnapshotRelationship(entityName: "expedition item")
      }
      if let packSyncID = record.packSyncID {
        guard let pack = packsBySyncID[packSyncID] else {
          throw SippedV3ToV4CopyError.missingSnapshotRelationship(entityName: "expedition pack")
        }
        item.packRecord = pack
      } else {
        item.packRecord = nil
      }
    }

    for record in snapshot.associations {
      if existingRecordPolicy != .replace,
        existingAssociationIDs.contains(record.syncID)
      {
        continue
      }
      let association =
        associationsBySyncID[record.syncID]
        ?? {
          let created = SippedSchemaV4.GlobalDrinkAssociation(
            syncID: record.syncID,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            revision: record.revision
          )
          destination.insert(created)
          associationsBySyncID[record.syncID] = created
          return created
        }()
      association.globalDrinkKey = record.globalDrinkKey
      association.brandIDRaw = record.brandIDRaw
      association.targetDrinkBackupID = record.targetDrinkBackupID
      association.targetCanSyncID = record.targetCanSyncID
      association.lastKnownDrinkName = record.lastKnownDrinkName
      association.sourceRaw = record.sourceRaw
      association.requiresResolution = record.requiresResolution
      association.createdAt = record.createdAt
      association.updatedAt = record.updatedAt
      association.revision = record.revision
      association.targetCanRecord = record.targetCanSyncID.flatMap { cansBySyncID[$0] }
    }

    try destination.saveWithRollback()
    completedWrite = true
    return SippedV3ToV4CopyReport(
      canCount: snapshot.cans.count,
      tagCount: snapshot.tags.count,
      expeditionPackCount: snapshot.expeditionPacks.count,
      expeditionItemCount: snapshot.expeditionItems.count,
      associationCount: snapshot.associations.count,
      unresolvedAssociationCount: snapshot.associations.filter(\.requiresResolution).count
    )
  }

  private static func relationshipSyncIDs(
    _ tags: [SippedSchemaV3.Tag],
    using syncIDsBySourceID: [PersistentIdentifier: UUID]
  ) throws -> [UUID] {
    try tags.map { tag in
      guard let syncID = syncIDsBySourceID[tag.persistentModelID] else {
        throw SippedV3ToV4CopyError.missingSnapshotRelationship(entityName: "tag")
      }
      return syncID
    }
  }

  private static func indexedBySyncID<Model>(
    _ models: [Model],
    entityName: String,
    syncID: KeyPath<Model, UUID>
  ) throws -> [UUID: Model] {
    var result: [UUID: Model] = [:]
    for model in models {
      let value = model[keyPath: syncID]
      guard result[value] == nil else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: entityName,
          syncID: value
        )
      }
      result[value] = model
    }
    return result
  }

  private static func requireExactExisting<Record: Equatable>(
    _ actual: [Record],
    expected: [Record],
    entityName: String,
    syncID: KeyPath<Record, UUID>
  ) throws {
    var expectedBySyncID: [UUID: Record] = [:]
    for record in expected {
      let value = record[keyPath: syncID]
      guard expectedBySyncID.updateValue(record, forKey: value) == nil else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: "source \(entityName)",
          syncID: value
        )
      }
    }
    var observed: Set<UUID> = []
    for record in actual {
      let value = record[keyPath: syncID]
      guard observed.insert(value).inserted else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: entityName,
          syncID: value
        )
      }
      guard expectedBySyncID[value] == record else {
        throw SippedV3ToV4CopyError.conflictingDestinationRecord(
          entityName: entityName,
          syncID: value
        )
      }
    }
  }

  private static func requireExpectedRecords<Record: Equatable>(
    _ expected: [Record],
    in actual: [Record],
    entityName: String,
    syncID: KeyPath<Record, UUID>
  ) throws {
    var actualBySyncID: [UUID: Record] = [:]
    for record in actual {
      let value = record[keyPath: syncID]
      guard actualBySyncID.updateValue(record, forKey: value) == nil else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: entityName,
          syncID: value
        )
      }
    }
    for record in expected {
      let value = record[keyPath: syncID]
      guard actualBySyncID[value] == record else {
        throw SippedV3ToV4CopyError.conflictingDestinationRecord(
          entityName: entityName,
          syncID: value
        )
      }
    }
  }

  private static func matchingExistingCount<Record: Equatable>(
    _ actual: [Record],
    expected: [Record],
    entityName: String,
    syncID: KeyPath<Record, UUID>
  ) throws -> Int {
    var expectedBySyncID: [UUID: Record] = [:]
    for record in expected {
      let value = record[keyPath: syncID]
      guard expectedBySyncID.updateValue(record, forKey: value) == nil else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: "source \(entityName)",
          syncID: value
        )
      }
    }
    var observed: Set<UUID> = []
    var matchCount = 0
    for record in actual {
      let value = record[keyPath: syncID]
      guard observed.insert(value).inserted else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: entityName,
          syncID: value
        )
      }
      guard let expectedRecord = expectedBySyncID[value] else { continue }
      guard expectedRecord == record else {
        throw SippedV3ToV4CopyError.conflictingDestinationRecord(
          entityName: entityName,
          syncID: value
        )
      }
      matchCount += 1
    }
    return matchCount
  }

  private static func rejectExisting(
    _ expectedSyncIDs: [UUID],
    in existingSyncIDs: Set<UUID>,
    entityName: String
  ) throws {
    if let overlap = expectedSyncIDs.first(where: existingSyncIDs.contains) {
      throw SippedV3ToV4CopyError.conflictingDestinationRecord(
        entityName: entityName,
        syncID: overlap
      )
    }
  }

  private static func resolvedModels<Model>(
    _ syncIDs: [UUID],
    in modelsBySyncID: [UUID: Model],
    entityName: String
  ) throws -> [Model] {
    try syncIDs.map { syncID in
      guard let model = modelsBySyncID[syncID] else {
        throw SippedV3ToV4CopyError.missingSnapshotRelationship(entityName: entityName)
      }
      return model
    }
  }

  private static func copyCanScalars(
    _ record: SippedV3ToV4Snapshot.CanRecord,
    to can: SippedSchemaV4.Can
  ) {
    can.backupID = record.backupID
    can.name = record.name
    can.brandIDRaw = record.brandIDRaw
    can.catalogueDrinkIDRaw = record.catalogueDrinkIDRaw
    can.aliases = record.aliases
    can.manuallyStoredBarcodes = record.manuallyStoredBarcodes
    can.statusRaw = record.statusRaw
    can.notes = record.notes
    can.story = record.story
    can.hasStory = record.hasStory
    can.hasTexture = record.hasTexture
    can.rating = record.rating
    can.tasteRating = record.tasteRating
    can.canDesignRating = record.canDesignRating
    can.chaosRating = record.chaosRating
    can.emotionalAttachmentRating = record.emotionalAttachmentRating
    can.photoData = record.photoData
    can.photoRevision = record.photoRevision
    can.dateAdded = record.dateAdded
    can.dateBought = record.dateBought
    can.dateDrank = record.dateDrank
    can.customPrice = record.customPrice
    can.customCaffeineMilligrams = record.customCaffeineMilligrams
    can.customTaurineMilligrams = record.customTaurineMilligrams
    can.customSugarGrams = record.customSugarGrams
    can.customSizeMilliliters = record.customSizeMilliliters
    can.isFavourite = record.isFavourite
    can.shelfNames = record.shelfNames
    can.contextTags = record.contextTags
    can.occasionTagRaw = record.occasionTagRaw
    can.moodTagRaw = record.moodTagRaw
    can.occasionTags = record.occasionTags
    can.moodTags = record.moodTags
    can.temperatureRaw = record.temperatureRaw
    can.sizeRaw = record.sizeRaw
    can.buyAgainRaw = record.buyAgainRaw
  }
}
