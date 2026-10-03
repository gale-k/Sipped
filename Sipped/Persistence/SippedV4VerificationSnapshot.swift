import CryptoKit
import Foundation
import SwiftData

// Adoption verifies value snapshots rather than relying on ModelContainer save success. Counts make
// omissions visible, while independent identity, payload, relationship, photo and portable hashes
// make a mismatch diagnosable without storing user content in the device-local ledger.
nonisolated struct SippedV4VerificationSnapshot: Codable, Equatable, Sendable {
  struct Counts: Codable, Equatable, Sendable {
    let cans: Int
    let tags: Int
    let expeditionPacks: Int
    let expeditionItems: Int
    let associations: Int
    let portableBrands: Int
    let portableAppPreferences: Int
    let fridgeLayouts: Int
    let photos: Int
  }

  let counts: Counts
  let identityHash: String
  let payloadHash: String
  let relationshipHash: String
  let photoHash: String
  let portableHash: String
  // Optional fields preserve byte-compatible V4 verification for stores without packaging data,
  // while a non-empty V5 graph participates in the seed lease and source-change boundary.
  let packagingCounts: SippedV5PackagingAdoptionSnapshot.Counts?
  let packagingHash: String?
  let photoAttachmentCount: Int?
  let photoAttachmentHash: String?
  let voiceNoteCount: Int?
  let voiceNoteHash: String?
  var smartShelfCount: Int? = nil
  var smartShelfHash: String? = nil
  let combinedHash: String

  static func expected(
    content: SippedV3ToV4Snapshot,
    portable: SippedV4PortablePreferencesSnapshot,
    packaging: SippedV5PackagingAdoptionSnapshot? = nil,
    photoAttachments: SippedV8PhotoAdoptionSnapshot? = nil,
    voiceNotes: SippedV9VoiceNoteAdoptionSnapshot? = nil,
    smartShelves: SippedV10SmartShelfAdoptionSnapshot? = nil
  ) throws -> Self {
    let normalisedContent = normalised(content)
    let portableRecords = try expectedPortableRecords(from: portable)
    return try make(
      content: normalisedContent,
      portableRecords: portableRecords,
      packaging: packaging,
      photoAttachments: photoAttachments,
      voiceNotes: voiceNotes,
      smartShelves: smartShelves
    )
  }

  @MainActor
  static func capture(from container: ModelContainer) throws -> Self {
    guard !container.mainContext.hasChanges else {
      throw SippedV4VerificationError.destinationHasPendingChanges
    }

    // A fresh context proves the values were committed to the persistent store rather than merely
    // remaining registered in the context that performed the adoption copy.
    return try capture(from: ModelContext(container))
  }

  // Routine launch keeps asset reads, canonical encoding and hashing off the main actor.
  @MainActor
  static func captureForLaunch(from container: ModelContainer) async throws -> Self {
    guard !container.mainContext.hasChanges else {
      throw SippedV4VerificationError.destinationHasPendingChanges
    }
    let result = try await Task.detached(priority: .userInitiated) {
      try capture(from: ModelContext(container))
    }.value
    try Task.checkCancellation()
    guard !container.mainContext.hasChanges else {
      throw SippedV4VerificationError.destinationHasPendingChanges
    }
    return result
  }

  private static func capture(from context: ModelContext) throws -> Self {
    let content = try contentSnapshot(from: context)
    let portableRecords = try actualPortableRecords(from: context)
    let packaging = try SippedV5PackagingAdoptionSnapshot.capture(from: context)
    let photoAttachments = try SippedV8PhotoAdoptionSnapshot.capture(from: context)
    let voiceNotes = try SippedV9VoiceNoteAdoptionSnapshot.capture(from: context)
    let smartShelves = try SippedV10SmartShelfAdoptionSnapshot.capture(from: context)
    return try make(
      content: content,
      portableRecords: portableRecords,
      packaging: packaging,
      photoAttachments: photoAttachments,
      voiceNotes: voiceNotes,
      smartShelves: smartShelves
    )
  }

  @MainActor
  static func contentSnapshot(from container: ModelContainer) throws -> SippedV3ToV4Snapshot {
    guard !container.mainContext.hasChanges else {
      throw SippedV4VerificationError.destinationHasPendingChanges
    }
    return try contentSnapshot(from: ModelContext(container))
  }

  static func verifiedCapture(
    content: SippedV3ToV4Snapshot,
    portable: SippedV4PortablePreferencesSnapshot,
    packaging: SippedV5PackagingAdoptionSnapshot?,
    photos: SippedV8PhotoAdoptionSnapshot?,
    voiceNotes: SippedV9VoiceNoteAdoptionSnapshot?,
    smartShelves: SippedV10SmartShelfAdoptionSnapshot? = nil,
    context: ModelContext
  ) throws -> Self {
    let actual = try actualPortableRecords(from: context)
    let expected = try expectedPortableRecords(from: portable)
    // Portable projection decodes/transforms persisted values. Verify it independently, while
    // content and media already are exact immutable rows from this same committed context.
    guard actual == expected else {
      throw SippedV4VerificationError.snapshotMismatch(
        expected: try canonicalHash(expected), actual: try canonicalHash(actual)
      )
    }
    return try make(content: content, portableRecords: actual, packaging: packaging,
      photoAttachments: photos, voiceNotes: voiceNotes, smartShelves: smartShelves)
  }

  func verify(matches expected: Self) throws {
    guard self == expected else {
      throw SippedV4VerificationError.snapshotMismatch(
        expected: expected.combinedHash,
        actual: combinedHash
      )
    }
  }

  private static func make(
    content: SippedV3ToV4Snapshot,
    portableRecords: [PortableRecord],
    packaging: SippedV5PackagingAdoptionSnapshot?,
    photoAttachments: SippedV8PhotoAdoptionSnapshot?,
    voiceNotes: SippedV9VoiceNoteAdoptionSnapshot?,
    smartShelves: SippedV10SmartShelfAdoptionSnapshot?
  ) throws -> Self {
    try validateStableIdentities(in: content, portableRecords: portableRecords)
    try validateRelationships(in: content)
    let identities = IdentityMaterial(
      canSyncIDs: content.cans.map(\.syncID),
      tagSyncIDs: content.tags.map(\.syncID),
      expeditionPackSyncIDs: content.expeditionPacks.map(\.syncID),
      expeditionItemSyncIDs: content.expeditionItems.map(\.syncID),
      associationSyncIDs: content.associations.map(\.syncID),
      portableSyncIDs: portableRecords.map(\.syncID)
    )
    let relationships = RelationshipMaterial(
      cans: content.cans.map {
        CanRelationships(
          syncID: $0.syncID,
          flavourTagSyncIDs: $0.flavourTagSyncIDs.sorted(by: uuidLessThan),
          editionTagSyncIDs: $0.editionTagSyncIDs.sorted(by: uuidLessThan),
          specialTagSyncIDs: $0.specialTagSyncIDs.sorted(by: uuidLessThan)
        )
      },
      items: content.expeditionItems.map {
        ItemRelationship(syncID: $0.syncID, packSyncID: $0.packSyncID)
      },
      associations: content.associations.map {
        AssociationRelationship(
          syncID: $0.syncID,
          targetCanSyncID: $0.targetCanSyncID
        )
      }
    )
    let photos = content.cans.map { can in
      return PhotoMaterial(
        canSyncID: can.syncID,
        revision: can.photoRevision,
        sha256: can.photoData.map(sha256Hex)
      )
    }
    let counts = Counts(
      cans: content.cans.count,
      tags: content.tags.count,
      expeditionPacks: content.expeditionPacks.count,
      expeditionItems: content.expeditionItems.count,
      associations: content.associations.count,
      portableBrands: portableRecords.count { $0.kind == .brand },
      portableAppPreferences: portableRecords.count { $0.kind == .appPreference },
      fridgeLayouts: portableRecords.count { $0.kind == .layout },
      photos: content.cans.count { $0.photoData != nil }
    )
    let hashes = try Hashes(
      identity: canonicalHash(identities),
      payload: canonicalHash(payloadOnly(content)),
      relationships: canonicalHash(relationships),
      photos: canonicalHash(photos),
      portable: canonicalHash(portableRecords)
    )
    let v4CombinedHash = try canonicalHash(CombinedMaterial(counts: counts, hashes: hashes))
    let packagingHash = try packaging.map(canonicalHash)
    let packagingCombinedHash: String
    if let packaging, let packagingHash {
      packagingCombinedHash = try canonicalHash(V5CombinedMaterial(
        v4CombinedHash: v4CombinedHash,
        packagingCounts: packaging.counts,
        packagingHash: packagingHash
      ))
    } else {
      // Keeping this exact legacy hash lets an interrupted V4 adoption resume after the app has
      // migrated its empty local store to the additive V5 schema.
      packagingCombinedHash = v4CombinedHash
    }
    let photoAttachmentHash = try photoAttachments.map(canonicalHash)
    let photoCombinedHash = if let photoAttachments, let photoAttachmentHash {
      try canonicalHash(V8CombinedMaterial(
        priorCombinedHash: packagingCombinedHash,
        photoAttachmentCount: photoAttachments.rows.count,
        photoAttachmentHash: photoAttachmentHash
      ))
    } else {
      packagingCombinedHash
    }
    let voiceNoteHash = try voiceNotes.map(canonicalHash)
    let voiceCombinedHash = if let voiceNotes, let voiceNoteHash {
      try canonicalHash(V9CombinedMaterial(
        priorCombinedHash: photoCombinedHash,
        voiceNoteCount: voiceNotes.rows.count,
        voiceNoteHash: voiceNoteHash
      ))
    } else {
      photoCombinedHash
    }
    let smartShelfHash = try smartShelves.map(canonicalHash)
    let combinedHash = try smartShelfHash.map {
      try canonicalHash([voiceCombinedHash, $0])
    } ?? voiceCombinedHash
    return Self(
      counts: counts,
      identityHash: hashes.identity,
      payloadHash: hashes.payload,
      relationshipHash: hashes.relationships,
      photoHash: hashes.photos,
      portableHash: hashes.portable,
      packagingCounts: packaging?.counts,
      packagingHash: packagingHash,
      photoAttachmentCount: photoAttachments?.rows.count,
      photoAttachmentHash: photoAttachmentHash,
      voiceNoteCount: voiceNotes?.rows.count,
      voiceNoteHash: voiceNoteHash,
      smartShelfCount: smartShelves?.rows.count,
      smartShelfHash: smartShelfHash,
      combinedHash: combinedHash
    )
  }

  static func contentSnapshot(
    from context: ModelContext
  ) throws -> SippedV3ToV4Snapshot {
    let cans = try context.fetch(FetchDescriptor<SippedSchemaV4.Can>())
    let tags = try context.fetch(FetchDescriptor<SippedSchemaV4.Tag>())
    let packs = try context.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionPack>())
    let items = try context.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionItem>())
    let associations = try context.fetch(
      FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()
    )
    for association in associations {
      let relationshipSyncID = association.targetCanRecord?.syncID
      guard association.targetCanSyncID == relationshipSyncID else {
        throw SippedV4VerificationError.incompleteRelationship(
          entityName: "global drink association"
        )
      }
      if !association.requiresResolution, relationshipSyncID == nil {
        throw SippedV4VerificationError.incompleteRelationship(
          entityName: "resolved global drink association"
        )
      }
    }

    return normalised(
      SippedV3ToV4Snapshot(
        cans: try cans.map { can in
          // The optional relationship storage is the partial-CloudKit sentinel. A non-nil empty
          // array is a complete empty relationship; nil must wait for hydration.
          guard let flavourTagRecords = can.flavourTagRecords,
            let editionTagRecords = can.editionTagRecords,
            let specialTagRecords = can.specialTagRecords
          else {
            throw SippedV4VerificationError.incompleteRelationship(
              entityName: "can tag"
            )
          }
          return SippedV3ToV4Snapshot.CanRecord(
            syncID: can.syncID,
            backupID: can.backupID,
            createdAt: can.createdAt,
            updatedAt: can.updatedAt,
            revision: can.revision,
            name: can.name,
            brandIDRaw: can.brandIDRaw,
            catalogueDrinkIDRaw: can.catalogueDrinkIDRaw,
            aliases: can.aliases,
            manuallyStoredBarcodes: can.manuallyStoredBarcodes,
            statusRaw: can.statusRaw,
            notes: can.notes,
            story: can.story,
            hasStory: can.hasStory,
            hasTexture: can.hasTexture,
            rating: can.rating,
            tasteRating: can.tasteRating,
            canDesignRating: can.canDesignRating,
            chaosRating: can.chaosRating,
            emotionalAttachmentRating: can.emotionalAttachmentRating,
            photoData: can.photoData,
            photoRevision: can.photoRevision,
            dateAdded: can.dateAdded,
            dateBought: can.dateBought,
            dateDrank: can.dateDrank,
            customPrice: can.customPrice,
            customCaffeineMilligrams: can.customCaffeineMilligrams,
            customTaurineMilligrams: can.customTaurineMilligrams,
            customSugarGrams: can.customSugarGrams,
            customSizeMilliliters: can.customSizeMilliliters,
            isFavourite: can.isFavourite,
            shelfNames: can.shelfNames,
            contextTags: can.contextTags,
            occasionTagRaw: can.occasionTagRaw,
            moodTagRaw: can.moodTagRaw,
            occasionTags: can.occasionTags,
            moodTags: can.moodTags,
            temperatureRaw: can.temperatureRaw,
            sizeRaw: can.sizeRaw,
            buyAgainRaw: can.buyAgainRaw,
            flavourTagSyncIDs: flavourTagRecords.map(\.syncID),
            editionTagSyncIDs: editionTagRecords.map(\.syncID),
            specialTagSyncIDs: specialTagRecords.map(\.syncID)
          )
        },
        tags: tags.map { tag in
          SippedV3ToV4Snapshot.TagRecord(
            syncID: tag.syncID,
            createdAt: tag.createdAt,
            updatedAt: tag.updatedAt,
            revision: tag.revision,
            name: tag.name,
            kindRaw: tag.kindRaw,
            brandIDRaw: tag.brandIDRaw,
            caffeineMilligrams: tag.caffeineMilligrams,
            taurineMilligrams: tag.taurineMilligrams,
            sugarGrams: tag.sugarGrams,
            completionTotal: tag.completionTotal
          )
        },
        expeditionPacks: packs.map { pack in
          SippedV3ToV4Snapshot.ExpeditionPackRecord(
            syncID: pack.syncID,
            createdAt: pack.createdAt,
            updatedAt: pack.updatedAt,
            revision: pack.revision,
            packID: pack.packID,
            brandIDRaw: pack.brandIDRaw,
            packTypeRaw: pack.packTypeRaw,
            title: pack.title,
            countryOrRegion: pack.countryOrRegion,
            lastUpdated: pack.lastUpdated,
            sourceNotes: pack.sourceNotes,
            customIcon: pack.customIcon,
            importedAt: pack.importedAt,
            isActive: pack.isActive
          )
        },
        expeditionItems: items.map { item in
          SippedV3ToV4Snapshot.ExpeditionItemRecord(
            syncID: item.syncID,
            createdAt: item.createdAt,
            updatedAt: item.updatedAt,
            revision: item.revision,
            itemID: item.itemID,
            globalDrinkKey: item.globalDrinkKey,
            brandIDRaw: item.brandIDRaw,
            canonicalName: item.canonicalName,
            brand: item.brand,
            aliases: item.aliasValues,
            availability: item.availability,
            rarity: item.rarity,
            priority: item.priority,
            bestStores: item.bestStoreValues,
            itemNotes: item.itemNotes,
            originalOrder: item.originalOrder,
            packSyncID: item.packRecord?.syncID
          )
        },
        associations: associations.map { association in
          SippedV3ToV4Snapshot.AssociationRecord(
            syncID: association.syncID,
            createdAt: association.createdAt,
            revision: association.revision,
            globalDrinkKey: association.globalDrinkKey,
            brandIDRaw: association.brandIDRaw,
            targetDrinkBackupID: association.targetDrinkBackupID,
            targetCanSyncID: association.targetCanSyncID,
            lastKnownDrinkName: association.lastKnownDrinkName,
            sourceRaw: association.sourceRaw,
            requiresResolution: association.requiresResolution,
            updatedAt: association.updatedAt
          )
        }
      ))
  }

  private static func normalised(
    _ source: SippedV3ToV4Snapshot
  ) -> SippedV3ToV4Snapshot {
    SippedV3ToV4Snapshot(
      cans: source.cans.map { can in
        SippedV3ToV4Snapshot.CanRecord(
          syncID: can.syncID,
          backupID: can.backupID,
          createdAt: can.createdAt,
          updatedAt: can.updatedAt,
          revision: can.revision,
          name: can.name,
          brandIDRaw: can.brandIDRaw,
          catalogueDrinkIDRaw: can.catalogueDrinkIDRaw,
          aliases: can.aliases,
          manuallyStoredBarcodes: can.manuallyStoredBarcodes,
          statusRaw: can.statusRaw,
          notes: can.notes,
          story: can.story,
          hasStory: can.hasStory,
          hasTexture: can.hasTexture,
          rating: can.rating,
          tasteRating: can.tasteRating,
          canDesignRating: can.canDesignRating,
          chaosRating: can.chaosRating,
          emotionalAttachmentRating: can.emotionalAttachmentRating,
          photoData: can.photoData,
          photoRevision: can.photoRevision,
          dateAdded: can.dateAdded,
          dateBought: can.dateBought,
          dateDrank: can.dateDrank,
          customPrice: can.customPrice,
          customCaffeineMilligrams: can.customCaffeineMilligrams,
          customTaurineMilligrams: can.customTaurineMilligrams,
          customSugarGrams: can.customSugarGrams,
          customSizeMilliliters: can.customSizeMilliliters,
          isFavourite: can.isFavourite,
          shelfNames: can.shelfNames,
          contextTags: can.contextTags,
          occasionTagRaw: can.occasionTagRaw,
          moodTagRaw: can.moodTagRaw,
          occasionTags: can.occasionTags,
          moodTags: can.moodTags,
          temperatureRaw: can.temperatureRaw,
          sizeRaw: can.sizeRaw,
          buyAgainRaw: can.buyAgainRaw,
          flavourTagSyncIDs: can.flavourTagSyncIDs.sorted(by: uuidLessThan),
          editionTagSyncIDs: can.editionTagSyncIDs.sorted(by: uuidLessThan),
          specialTagSyncIDs: can.specialTagSyncIDs.sorted(by: uuidLessThan)
        )
      }.sorted { uuidLessThan($0.syncID, $1.syncID) },
      tags: source.tags.sorted { uuidLessThan($0.syncID, $1.syncID) },
      expeditionPacks: source.expeditionPacks.sorted {
        uuidLessThan($0.syncID, $1.syncID)
      },
      expeditionItems: source.expeditionItems.sorted {
        uuidLessThan($0.syncID, $1.syncID)
      },
      associations: source.associations.sorted {
        uuidLessThan($0.syncID, $1.syncID)
      }
    )
  }

  private static func payloadOnly(
    _ source: SippedV3ToV4Snapshot
  ) -> SippedV3ToV4Snapshot {
    let noPhotoRevision = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    return SippedV3ToV4Snapshot(
      cans: source.cans.map { can in
        SippedV3ToV4Snapshot.CanRecord(
          syncID: can.syncID,
          backupID: can.backupID,
          createdAt: can.createdAt,
          updatedAt: can.updatedAt,
          revision: can.revision,
          name: can.name,
          brandIDRaw: can.brandIDRaw,
          catalogueDrinkIDRaw: can.catalogueDrinkIDRaw,
          aliases: can.aliases,
          manuallyStoredBarcodes: can.manuallyStoredBarcodes,
          statusRaw: can.statusRaw,
          notes: can.notes,
          story: can.story,
          hasStory: can.hasStory,
          hasTexture: can.hasTexture,
          rating: can.rating,
          tasteRating: can.tasteRating,
          canDesignRating: can.canDesignRating,
          chaosRating: can.chaosRating,
          emotionalAttachmentRating: can.emotionalAttachmentRating,
          photoData: nil,
          photoRevision: noPhotoRevision,
          dateAdded: can.dateAdded,
          dateBought: can.dateBought,
          dateDrank: can.dateDrank,
          customPrice: can.customPrice,
          customCaffeineMilligrams: can.customCaffeineMilligrams,
          customTaurineMilligrams: can.customTaurineMilligrams,
          customSugarGrams: can.customSugarGrams,
          customSizeMilliliters: can.customSizeMilliliters,
          isFavourite: can.isFavourite,
          shelfNames: can.shelfNames,
          contextTags: can.contextTags,
          occasionTagRaw: can.occasionTagRaw,
          moodTagRaw: can.moodTagRaw,
          occasionTags: can.occasionTags,
          moodTags: can.moodTags,
          temperatureRaw: can.temperatureRaw,
          sizeRaw: can.sizeRaw,
          buyAgainRaw: can.buyAgainRaw,
          flavourTagSyncIDs: [],
          editionTagSyncIDs: [],
          specialTagSyncIDs: []
        )
      },
      tags: source.tags,
      expeditionPacks: source.expeditionPacks,
      expeditionItems: source.expeditionItems.map { item in
        SippedV3ToV4Snapshot.ExpeditionItemRecord(
          syncID: item.syncID,
          createdAt: item.createdAt,
          updatedAt: item.updatedAt,
          revision: item.revision,
          itemID: item.itemID,
          globalDrinkKey: item.globalDrinkKey,
          brandIDRaw: item.brandIDRaw,
          canonicalName: item.canonicalName,
          brand: item.brand,
          aliases: item.aliases,
          availability: item.availability,
          rarity: item.rarity,
          priority: item.priority,
          bestStores: item.bestStores,
          itemNotes: item.itemNotes,
          originalOrder: item.originalOrder,
          packSyncID: nil
        )
      },
      associations: source.associations.map { association in
        SippedV3ToV4Snapshot.AssociationRecord(
          syncID: association.syncID,
          createdAt: association.createdAt,
          revision: association.revision,
          globalDrinkKey: association.globalDrinkKey,
          brandIDRaw: association.brandIDRaw,
          targetDrinkBackupID: association.targetDrinkBackupID,
          targetCanSyncID: nil,
          lastKnownDrinkName: association.lastKnownDrinkName,
          sourceRaw: association.sourceRaw,
          requiresResolution: association.requiresResolution,
          updatedAt: association.updatedAt
        )
      }
    )
  }

  private static func validateStableIdentities(
    in content: SippedV3ToV4Snapshot,
    portableRecords: [PortableRecord]
  ) throws {
    try requireUnique(content.cans.map(\.syncID), entityName: "can")
    try requireUnique(content.tags.map(\.syncID), entityName: "tag")
    try requireUnique(
      content.expeditionPacks.map(\.syncID),
      entityName: "expedition pack"
    )
    try requireUnique(
      content.expeditionItems.map(\.syncID),
      entityName: "expedition item"
    )
    try requireUnique(
      content.associations.map(\.syncID),
      entityName: "global drink association"
    )
    for kind in [PortableKind.brand, .appPreference, .layout] {
      let matching = portableRecords.filter { $0.kind == kind }
      try requireUnique(
        matching.map(\.syncID),
        entityName: "portable \(kind.rawValue)"
      )
      let keys = matching.map(\.key)
      guard Set(keys).count == keys.count else {
        throw SippedV4VerificationError.duplicatePortableKey(kind.rawValue)
      }
      for record in matching {
        let expectedSyncID: UUID
        switch kind {
        case .brand:
          expectedSyncID = SippedPortablePreferenceIdentity.brand(record.key)
        case .appPreference:
          expectedSyncID = SippedPortablePreferenceIdentity.appPreference(record.key)
        case .layout:
          expectedSyncID = SippedPortablePreferenceIdentity.fridgeLayout(
            roleRaw: record.key
          )
        }
        guard record.syncID == expectedSyncID else {
          throw SippedV4VerificationError.portableIdentityMismatch(
            kind: kind.rawValue,
            key: record.key
          )
        }
      }
    }
  }

  private static func requireUnique(
    _ syncIDs: [UUID],
    entityName: String
  ) throws {
    var observed: Set<UUID> = []
    for syncID in syncIDs where !observed.insert(syncID).inserted {
      throw SippedV4VerificationError.duplicateSyncID(
        entityName: entityName,
        syncID: syncID
      )
    }
  }

  private static func validateRelationships(
    in content: SippedV3ToV4Snapshot
  ) throws {
    let canIDs = Set(content.cans.map(\.syncID))
    let tagIDs = Set(content.tags.map(\.syncID))
    let packIDs = Set(content.expeditionPacks.map(\.syncID))
    for can in content.cans {
      let referencedTagIDs =
        can.flavourTagSyncIDs + can.editionTagSyncIDs + can.specialTagSyncIDs
      guard referencedTagIDs.allSatisfy(tagIDs.contains) else {
        throw SippedV4VerificationError.incompleteRelationship(entityName: "can tag")
      }
    }
    for item in content.expeditionItems {
      guard item.packSyncID.map(packIDs.contains) != false else {
        throw SippedV4VerificationError.incompleteRelationship(
          entityName: "expedition item"
        )
      }
    }
    for association in content.associations {
      guard association.targetCanSyncID.map(canIDs.contains) != false else {
        throw SippedV4VerificationError.incompleteRelationship(
          entityName: "global drink association"
        )
      }
      if !association.requiresResolution, association.targetCanSyncID == nil {
        throw SippedV4VerificationError.incompleteRelationship(
          entityName: "resolved global drink association"
        )
      }
    }
  }

  private static func expectedPortableRecords(
    from snapshot: SippedV4PortablePreferencesSnapshot
  ) throws -> [PortableRecord] {
    var records = try snapshot.brands.map { brand in
      PortableRecord(
        kind: .brand,
        syncID: brand.syncID,
        key: brand.preference.brandIDRaw,
        createdAt: brand.createdAt,
        updatedAt: brand.updatedAt,
        revision: brand.revision,
        payload: try canonicalData(BrandPayload(brand.preference))
      )
    }
    records += snapshot.appPreferences.map { preference in
      PortableRecord(
        kind: .appPreference,
        syncID: preference.syncID,
        key: preference.keyRaw,
        createdAt: preference.createdAt,
        updatedAt: preference.updatedAt,
        revision: preference.revision,
        payload: preference.valueData
      )
    }
    records.append(
      PortableRecord(
        kind: .layout,
        syncID: snapshot.layout.syncID,
        key: snapshot.layout.roleRaw,
        createdAt: snapshot.layout.createdAt,
        updatedAt: snapshot.layout.updatedAt,
        revision: snapshot.layout.revision,
        payload: try canonicalData(
          LayoutPayload(
            formatVersion: snapshot.layout.formatVersion,
            layoutVersion: snapshot.layout.layoutVersion,
            placementsData: snapshot.layout.placementsData
          ))
      ))
    return records.sorted(by: portableRecordPrecedes)
  }

  private static func actualPortableRecords(
    from context: ModelContext
  ) throws -> [PortableRecord] {
    var records = try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ).map { brand in
      PortableRecord(
        kind: .brand,
        syncID: brand.syncID,
        key: brand.brandIDRaw,
        createdAt: brand.createdAt,
        updatedAt: brand.updatedAt,
        revision: brand.revision,
        payload: try canonicalData(BrandPayload(brand))
      )
    }
    records += try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableAppPreference>()
    ).map { preference in
      PortableRecord(
        kind: .appPreference,
        syncID: preference.syncID,
        key: preference.keyRaw,
        createdAt: preference.createdAt,
        updatedAt: preference.updatedAt,
        revision: preference.revision,
        payload: preference.valueData ?? Data()
      )
    }
    records += try context.fetch(
      FetchDescriptor<SippedSchemaV4.FridgeLayout>()
    ).map { layout in
      PortableRecord(
        kind: .layout,
        syncID: layout.syncID,
        key: layout.roleRaw,
        createdAt: layout.createdAt,
        updatedAt: layout.updatedAt,
        revision: layout.revision,
        payload: try canonicalData(
          LayoutPayload(
            formatVersion: layout.formatVersion,
            layoutVersion: layout.layoutVersion,
            placementsData: layout.placementsData ?? Data()
          ))
      )
    }
    return records.sorted(by: portableRecordPrecedes)
  }

  private static func portableRecordPrecedes(
    _ lhs: PortableRecord,
    _ rhs: PortableRecord
  ) -> Bool {
    if lhs.kind != rhs.kind { return lhs.kind.rawValue < rhs.kind.rawValue }
    return uuidLessThan(lhs.syncID, rhs.syncID)
  }

  private static func canonicalHash<Value: Encodable>(_ value: Value) throws -> String {
    sha256Hex(try canonicalData(value))
  }

  private static func canonicalData<Value: Encodable>(_ value: Value) throws -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .millisecondsSince1970
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(value)
  }

  private static func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  private static func uuidLessThan(_ lhs: UUID, _ rhs: UUID) -> Bool {
    lhs.uuidString < rhs.uuidString
  }

  private struct IdentityMaterial: Codable {
    let canSyncIDs: [UUID]
    let tagSyncIDs: [UUID]
    let expeditionPackSyncIDs: [UUID]
    let expeditionItemSyncIDs: [UUID]
    let associationSyncIDs: [UUID]
    let portableSyncIDs: [UUID]
  }

  private struct RelationshipMaterial: Codable {
    let cans: [CanRelationships]
    let items: [ItemRelationship]
    let associations: [AssociationRelationship]
  }

  private struct CanRelationships: Codable {
    let syncID: UUID
    let flavourTagSyncIDs: [UUID]
    let editionTagSyncIDs: [UUID]
    let specialTagSyncIDs: [UUID]
  }

  private struct ItemRelationship: Codable {
    let syncID: UUID
    let packSyncID: UUID?
  }

  private struct AssociationRelationship: Codable {
    let syncID: UUID
    let targetCanSyncID: UUID?
  }

  private struct PhotoMaterial: Codable {
    let canSyncID: UUID
    let revision: UUID
    let sha256: String?
  }

  private enum PortableKind: String, Codable {
    case brand
    case appPreference
    case layout
  }

  private struct PortableRecord: Codable, Equatable {
    let kind: PortableKind
    let syncID: UUID
    let key: String
    let createdAt: Date
    let updatedAt: Date
    let revision: Int64
    let payload: Data
  }

  private struct BrandPayload: Codable {
    let brandIDRaw: String
    let isEnabled: Bool
    let isVisibleInFridge: Bool
    let logicalOrder: Int
    let selectedThemeRawID: String?
    let selectedCanDesignRawID: String?
    let selectedCanDesignSecondaryColourRawID: String?
    let showsCanTexture: Bool?
    let showsStories: Bool?
    let displayName: String?
    let colourHex: String?
    let symbolName: String?
    let customEmoji: String?
    let brandDescription: String?
    let defaultShelfStyleRaw: String?

    init(_ source: BrandPreference) {
      brandIDRaw = source.brandIDRaw
      isEnabled = source.isEnabled
      isVisibleInFridge = source.isVisibleInFridge
      logicalOrder = source.logicalOrder
      selectedThemeRawID = source.selectedThemeRawID
      selectedCanDesignRawID = source.selectedCanDesignRawID
      selectedCanDesignSecondaryColourRawID = source.selectedCanDesignSecondaryColourRawID
      showsCanTexture = source.showsCanTexture
      showsStories = source.showsStories
      displayName = source.displayName
      colourHex = source.colourHex
      symbolName = source.symbolName
      customEmoji = source.customEmoji
      brandDescription = source.brandDescription
      defaultShelfStyleRaw = source.defaultShelfStyleRaw
    }

    init(_ source: SippedSchemaV4.PortableBrandPreference) {
      brandIDRaw = source.brandIDRaw
      isEnabled = source.isEnabled
      isVisibleInFridge = source.isVisibleInFridge
      logicalOrder = source.logicalOrder
      selectedThemeRawID = source.selectedThemeRawID
      selectedCanDesignRawID = source.selectedCanDesignRawID
      selectedCanDesignSecondaryColourRawID = source.selectedCanDesignSecondaryColourRawID
      showsCanTexture = source.showsCanTexture
      showsStories = source.showsStories
      displayName = source.displayName
      colourHex = source.colourHex
      symbolName = source.symbolName
      customEmoji = source.customEmoji
      brandDescription = source.brandDescription
      defaultShelfStyleRaw = source.defaultShelfStyleRaw
    }
  }

  private struct LayoutPayload: Codable {
    let formatVersion: Int
    let layoutVersion: Int
    let placementsData: Data
  }

  private struct Hashes: Codable {
    let identity: String
    let payload: String
    let relationships: String
    let photos: String
    let portable: String
  }

  private struct CombinedMaterial: Codable {
    let counts: Counts
    let hashes: Hashes
  }

  private struct V5CombinedMaterial: Codable {
    let v4CombinedHash: String
    let packagingCounts: SippedV5PackagingAdoptionSnapshot.Counts
    let packagingHash: String
  }

  private struct V8CombinedMaterial: Codable {
    let priorCombinedHash: String
    let photoAttachmentCount: Int
    let photoAttachmentHash: String
  }

  private struct V9CombinedMaterial: Codable {
    let priorCombinedHash: String
    let voiceNoteCount: Int
    let voiceNoteHash: String
  }
}

nonisolated enum SippedV4VerificationError: LocalizedError, Equatable {
  case destinationHasPendingChanges
  case duplicateSyncID(entityName: String, syncID: UUID)
  case duplicatePortableKey(String)
  case portableIdentityMismatch(kind: String, key: String)
  case incompleteRelationship(entityName: String)
  case snapshotMismatch(expected: String, actual: String)

  var errorDescription: String? {
    switch self {
    case .destinationHasPendingChanges:
      "The V4 destination still has unsaved changes and cannot be verified."
    case .duplicateSyncID(let entityName, let syncID):
      "The V4 \(entityName) sync ID \(syncID) appears more than once."
    case .duplicatePortableKey(let kind):
      "The V4 \(kind) preference key appears more than once."
    case .portableIdentityMismatch(let kind, let key):
      "The V4 \(kind) preference \(key) does not use its deterministic sync identity."
    case .incompleteRelationship(let entityName):
      "A V4 \(entityName) relationship is incomplete or points to a missing record."
    case .snapshotMismatch:
      "The V4 copy does not match the preserved local collection."
    }
  }
}
