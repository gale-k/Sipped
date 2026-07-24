import CryptoKit
import Foundation
import SwiftData

// The migration owns only the versioned achievement-history keys. All other current local
// preferences are hashed with nil/empty distinctions and must remain byte-for-byte equivalent.
nonisolated struct SippedDefaultsSnapshot: Codable, Equatable, Sendable {
  struct Entry: Codable, Equatable, Sendable {
    let key: String
    let propertyListBase64: String?
  }

  static let preservedKeys = [
    "achievementNotifications.normalEnabled",
    "achievementNotifications.sillyEnabled",
    "collectionShelfFavouriteColour",
    "collectionShelfViewEnabled",
    "brandDefaults.v1",
    "defaultCanSize",
    "defaultEstimatedPrice",
    "drinkDetailHeaderLayout",
    "expeditions.homeBaseLocationID",
    "flavourTagCloudDisplayStyle",
    "launchLoading.estimatedDuration",
    "showFlavourTagCloud",
    "sippedAppTheme",
    "sippedAppearanceMode",
    "sippedImageTintEnabled",
    "sippedImageTintIntensity",
    "sippedReduceBackgroundMotion",
    "sippedShareCardAppearanceMode",
    "sippedShareCardTheme",
  ]

  static let notificationHistoryKeys = [
    "achievementNotifications.history.document",
    "achievementNotifications.history.handledIDs",
    "achievementNotifications.history.version",
  ]

  let entries: [Entry]

  static func capture(_ keys: [String], from defaults: UserDefaults) throws -> Self {
    let entries = try keys.sorted().map { key -> Entry in
      guard let value = defaults.object(forKey: key) else {
        return Entry(key: key, propertyListBase64: nil)
      }
      // Wrapping the value in a one-key property list provides a stable representation for every
      // UserDefaults-supported scalar, array, dictionary, date and data value.
      let data = try PropertyListSerialization.data(
        fromPropertyList: ["value": value],
        format: .binary,
        options: 0
      )
      return Entry(key: key, propertyListBase64: data.base64EncodedString())
    }
    return Self(entries: entries)
  }
}

// Counts and independent hashes make migration verification useful even when malformed V1 data
// contains duplicate IDs. Sorting encoded identity components preserves duplicates but ignores
// non-durable SwiftData fetch and relationship ordering.
nonisolated struct SippedMigrationIdentitySnapshot: Codable, Equatable, Sendable {
  struct Counts: Codable, Equatable, Sendable {
    let cans: Int
    let tags: Int
    let expeditionPacks: Int
    let expeditionItems: Int
    let associations: Int
    let images: Int
  }

  let counts: Counts
  let canIdentityHash: String
  let tagIdentityHash: String
  let expeditionPackIdentityHash: String
  let expeditionItemIdentityHash: String
  let associationIdentityHash: String
  let photoContentHash: String
  let canTagRelationshipHash: String
  let packItemRelationshipHash: String
  let associationTargetHash: String
  // This hash covers every frozen V1 payload field and graph edge, excluding only newly added V2 metadata.
  let legacyPayloadHash: String
  let combinedHash: String

  // The safety archive is the immutable source of truth after the V1 container is released.
  static func makeBeforeMigration(fromSafetyBackupAt backupURL: URL) throws -> Self {
    let entries = try StoredZipArchive.readEntries(from: Data(contentsOf: backupURL))
    let recovery = try V1SafetyBackupArchive.decodeRecoveryDocument(from: entries)

    let tagPayloadByRecordID = Dictionary(
      uniqueKeysWithValues: recovery.tags.map {
        ($0.recordID, legacyTagPayload($0))
      }
    )
    let canTagLinks = recovery.cans.flatMap { can -> [CanTagLink] in
      let groups: [(String, [String])] = [
        ("flavour", can.flavourTagRecordIDs),
        ("edition", can.editionTagRecordIDs),
        ("special", can.specialTagRecordIDs),
      ]
      return groups.flatMap { role, recordIDs in
        recordIDs.compactMap { recordID in
          guard let tag = tagPayloadByRecordID[recordID] else { return nil }
          return CanTagLink(can: relationshipIdentity(can), role: role, tag: tag)
        }
      }
    }
    let photos = try recovery.cans.compactMap { can -> PhotoIdentity? in
      guard let filename = can.photoFilename else { return nil }
      guard let data = entries[filename] else {
        throw SippedMigrationVerificationError.missingSafetyPhoto(filename)
      }
      return PhotoIdentity(
        can: relationshipIdentity(can),
        contentSHA256: sha256Hex(data)
      )
    }
    let canPayloads = try recovery.cans.map { can in
      try legacyCanPayload(
        can,
        tagPayloadByRecordID: tagPayloadByRecordID,
        entries: entries
      )
    }
    let legacyPayloadHash = try legacyPayloadHash(
      cans: canPayloads,
      tags: recovery.tags.map(legacyTagPayload),
      packs: recovery.expeditionPacks.map {
        legacyPackPayload($0, allItems: recovery.expeditionItems)
      },
      items: recovery.expeditionItems.map(legacyItemPayload),
      associations: recovery.associations.map(legacyAssociationPayload)
    )

    return try make(
      counts: Counts(
        cans: recovery.cans.count,
        tags: recovery.tags.count,
        expeditionPacks: recovery.expeditionPacks.count,
        expeditionItems: recovery.expeditionItems.count,
        associations: recovery.associations.count,
        images: photos.count
      ),
      canIdentities: recovery.cans.map(\.backupID),
      tagIdentities: recovery.tags.map { TagIdentity(kindRaw: $0.kindRaw, name: $0.name) },
      packIdentities: recovery.expeditionPacks.map(\.instanceID),
      itemIdentities: recovery.expeditionItems.map(\.storageID),
      associationIdentities: recovery.associations.map(\.globalDrinkKey),
      photos: photos,
      canTagLinks: canTagLinks,
      packItemLinks: recovery.expeditionItems.map {
        PackItemLink(packInstanceID: $0.packInstanceID, itemStorageID: $0.storageID)
      },
      associationTargets: recovery.associations.map {
        AssociationTarget(globalDrinkKey: $0.globalDrinkKey, targetBackupID: $0.targetDrinkBackupID)
      },
      legacyPayloadHash: legacyPayloadHash
    )
  }

  @MainActor
  static func makeAfterMigration(from container: ModelContainer) throws -> Self {
    let context = container.mainContext
    let cans = try context.fetch(FetchDescriptor<SippedSchemaV3.Can>())
    let tags = try context.fetch(FetchDescriptor<SippedSchemaV3.Tag>())
    let packs = try context.fetch(FetchDescriptor<SippedSchemaV3.ExpeditionPack>())
    let items = try context.fetch(FetchDescriptor<SippedSchemaV3.ExpeditionItem>())
    let associations = try context.fetch(
      FetchDescriptor<SippedSchemaV3.GlobalDrinkAssociation>()
    )

    let photos = cans.compactMap { can -> PhotoIdentity? in
      guard let storedData = can.photoData else { return nil }
      let data = Data(storedData)
      return PhotoIdentity(
        can: relationshipIdentity(can),
        contentSHA256: sha256Hex(data)
      )
    }
    let canTagLinks = cans.flatMap { can -> [CanTagLink] in
      let groups: [(String, [SippedSchemaV3.Tag])] = [
        ("flavour", can.flavourTags),
        ("edition", can.editionTags),
        ("special", can.specialTags),
      ]
      return groups.flatMap { role, tags in
        tags.map {
          CanTagLink(
            can: relationshipIdentity(can),
            role: role,
            tag: legacyTagPayload($0)
          )
        }
      }
    }
    let legacyPayloadHash = try legacyPayloadHash(
      cans: try cans.map(legacyCanPayload),
      tags: tags.map(legacyTagPayload),
      packs: packs.map(legacyPackPayload),
      items: items.map(legacyItemPayload),
      associations: associations.map(legacyAssociationPayload)
    )

    return try make(
      counts: Counts(
        cans: cans.count,
        tags: tags.count,
        expeditionPacks: packs.count,
        expeditionItems: items.count,
        associations: associations.count,
        images: photos.count
      ),
      canIdentities: cans.map(\.backupID),
      tagIdentities: tags.map { TagIdentity(kindRaw: $0.kind.rawValue, name: $0.name) },
      packIdentities: packs.map(\.instanceID),
      itemIdentities: items.map(\.storageID),
      associationIdentities: associations.map(\.globalDrinkKey),
      photos: photos,
      canTagLinks: canTagLinks,
      packItemLinks: items.map {
        PackItemLink(packInstanceID: $0.pack?.instanceID, itemStorageID: $0.storageID)
      },
      associationTargets: associations.map {
        AssociationTarget(globalDrinkKey: $0.globalDrinkKey, targetBackupID: $0.targetDrinkBackupID)
      },
      legacyPayloadHash: legacyPayloadHash
    )
  }

  @MainActor
  static func validateBrandMetadata(in container: ModelContainer) throws {
    let context = container.mainContext
    let monsterRaw = BrandID.monsterEnergy.rawValue

    let cans = try context.fetch(FetchDescriptor<SippedSchemaV3.Can>())
    guard cans.allSatisfy({ can in
      can.brandIDRaw == monsterRaw
        && can.catalogueDrinkIDRaw == nil
        && can.aliases == nil
        && can.manuallyStoredBarcodes == nil
    }) else {
      throw SippedMigrationVerificationError.invalidCanBrandMetadata
    }

    let tags = try context.fetch(FetchDescriptor<SippedSchemaV3.Tag>())
    guard tags.allSatisfy({ tag in
      tag.brandIDRaw == (tag.kind == .special ? nil : monsterRaw)
    }) else {
      throw SippedMigrationVerificationError.invalidTagBrandMetadata
    }

    let items = try context.fetch(FetchDescriptor<SippedSchemaV3.ExpeditionItem>())
    guard items.allSatisfy({ item in
      item.brandIDRaw
        == LegacyBrandCompatibility.provenBrandID(
          fromGlobalDrinkKey: item.globalDrinkKey
        )?.rawValue
    }) else {
      throw SippedMigrationVerificationError.invalidExpeditionBrandMetadata
    }

    let packs = try context.fetch(FetchDescriptor<SippedSchemaV3.ExpeditionPack>())
    guard packs.allSatisfy({ pack in
      let proven = Set(pack.items.compactMap(\.brandIDRaw))
      let expected = !pack.items.isEmpty
        && pack.items.allSatisfy { $0.brandIDRaw != nil }
        && proven.count == 1
        ? proven.first
        : nil
      return pack.brandIDRaw == expected
    }) else {
      throw SippedMigrationVerificationError.invalidExpeditionBrandMetadata
    }

    let associations = try context.fetch(
      FetchDescriptor<SippedSchemaV3.GlobalDrinkAssociation>()
    )
    guard associations.allSatisfy({ association in
      association.brandIDRaw
        == LegacyBrandCompatibility.provenBrandID(
          fromGlobalDrinkKey: association.globalDrinkKey
        )?.rawValue
    }) else {
      throw SippedMigrationVerificationError.invalidAssociationBrandMetadata
    }
  }

  private static func make(
    counts: Counts,
    canIdentities: [UUID],
    tagIdentities: [TagIdentity],
    packIdentities: [UUID],
    itemIdentities: [UUID],
    associationIdentities: [String],
    photos: [PhotoIdentity],
    canTagLinks: [CanTagLink],
    packItemLinks: [PackItemLink],
    associationTargets: [AssociationTarget],
    legacyPayloadHash: String
  ) throws -> Self {
    let hashes = try [
      canonicalHash(canIdentities),
      canonicalHash(tagIdentities),
      canonicalHash(packIdentities),
      canonicalHash(itemIdentities),
      canonicalHash(associationIdentities),
      canonicalHash(photos),
      canonicalHash(canTagLinks),
      canonicalHash(packItemLinks),
      canonicalHash(associationTargets),
    ]
    return Self(
      counts: counts,
      canIdentityHash: hashes[0],
      tagIdentityHash: hashes[1],
      expeditionPackIdentityHash: hashes[2],
      expeditionItemIdentityHash: hashes[3],
      associationIdentityHash: hashes[4],
      photoContentHash: hashes[5],
      canTagRelationshipHash: hashes[6],
      packItemRelationshipHash: hashes[7],
      associationTargetHash: hashes[8],
      legacyPayloadHash: legacyPayloadHash,
      combinedHash: sha256Hex(
        Data((hashes + [legacyPayloadHash]).joined(separator: "\n").utf8)
      )
    )
  }

  private static func legacyPayloadHash(
    cans: [LegacyCanPayload],
    tags: [LegacyTagPayload],
    packs: [LegacyPackPayload],
    items: [LegacyItemPayload],
    associations: [LegacyAssociationPayload]
  ) throws -> String {
    let entityDigests = try [
      EntityPayloadDigest(entity: "Can", hash: canonicalHash(cans)),
      EntityPayloadDigest(entity: "Tag", hash: canonicalHash(tags)),
      EntityPayloadDigest(entity: "ExpeditionPack", hash: canonicalHash(packs)),
      EntityPayloadDigest(entity: "ExpeditionItem", hash: canonicalHash(items)),
      EntityPayloadDigest(entity: "GlobalDrinkAssociation", hash: canonicalHash(associations)),
    ]
    return try canonicalHash(entityDigests)
  }

  private static func relationshipIdentity(
    _ can: V1SafetyBackupArchive.CanRecord
  ) -> CanRelationshipIdentity {
    CanRelationshipIdentity(
      backupID: can.backupID,
      name: can.name,
      statusRaw: can.statusRaw,
      buyAgainRaw: can.buyAgainRaw,
      notes: can.notes,
      story: can.story,
      rating: can.rating,
      tasteRating: can.tasteRating,
      canDesignRating: can.canDesignRating,
      chaosRating: can.chaosRating,
      emotionalAttachmentRating: can.emotionalAttachmentRating,
      photoRevision: can.photoRevision,
      dateAdded: can.dateAdded.timeIntervalSinceReferenceDate,
      dateBought: can.dateBought?.timeIntervalSinceReferenceDate,
      dateDrank: can.dateDrank?.timeIntervalSinceReferenceDate,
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
      sizeRaw: can.sizeRaw
    )
  }

  @MainActor
  private static func relationshipIdentity(
    _ can: SippedSchemaV3.Can
  ) -> CanRelationshipIdentity {
    CanRelationshipIdentity(
      backupID: can.backupID,
      name: can.name,
      statusRaw: can.status.rawValue,
      buyAgainRaw: can.buyAgain?.rawValue,
      notes: can.notes,
      story: can.story,
      rating: can.rating,
      tasteRating: can.tasteRating,
      canDesignRating: can.canDesignRating,
      chaosRating: can.chaosRating,
      emotionalAttachmentRating: can.emotionalAttachmentRating,
      photoRevision: can.photoRevision,
      dateAdded: can.dateAdded.timeIntervalSinceReferenceDate,
      dateBought: can.dateBought?.timeIntervalSinceReferenceDate,
      dateDrank: can.dateDrank?.timeIntervalSinceReferenceDate,
      customPrice: can.customPrice,
      customCaffeineMilligrams: can.customCaffeineMilligrams,
      customTaurineMilligrams: can.customTaurineMilligrams,
      customSugarGrams: can.customSugarGrams,
      customSizeMilliliters: can.customSizeMilliliters,
      isFavourite: can.isFavourite,
      shelfNames: can.shelfNames,
      contextTags: can.contextTags,
      occasionTagRaw: can.occasionTag?.rawValue,
      moodTagRaw: can.moodTag?.rawValue,
      occasionTags: can.occasionTags,
      moodTags: can.moodTags,
      temperatureRaw: can.temperature?.rawValue,
      sizeRaw: can.size?.rawValue
    )
  }

  private static func legacyTagPayload(
    _ tag: V1SafetyBackupArchive.TagRecord
  ) -> LegacyTagPayload {
    LegacyTagPayload(
      name: tag.name,
      kindRaw: tag.kindRaw,
      caffeineMilligrams: tag.caffeineMilligrams,
      taurineMilligrams: tag.taurineMilligrams,
      sugarGrams: tag.sugarGrams,
      completionTotal: tag.completionTotal
    )
  }

  @MainActor
  private static func legacyTagPayload(_ tag: SippedSchemaV3.Tag) -> LegacyTagPayload {
    LegacyTagPayload(
      name: tag.name,
      kindRaw: tag.kind.rawValue,
      caffeineMilligrams: tag.caffeineMilligrams,
      taurineMilligrams: tag.taurineMilligrams,
      sugarGrams: tag.sugarGrams,
      completionTotal: tag.completionTotal
    )
  }

  private static func legacyCanPayload(
    _ can: V1SafetyBackupArchive.CanRecord,
    tagPayloadByRecordID: [String: LegacyTagPayload],
    entries: [String: Data]
  ) throws -> LegacyCanPayload {
    func tags(for recordIDs: [String]) throws -> [String] {
      let payloads = try recordIDs.map { recordID -> LegacyTagPayload in
        guard let payload = tagPayloadByRecordID[recordID] else {
          throw SippedMigrationVerificationError.invalidSafetyRelationship(recordID)
        }
        return payload
      }
      return try canonicalComponents(payloads)
    }

    let photoHash: String?
    if let filename = can.photoFilename {
      guard let data = entries[filename] else {
        throw SippedMigrationVerificationError.missingSafetyPhoto(filename)
      }
      photoHash = sha256Hex(data)
    } else {
      photoHash = nil
    }
    return LegacyCanPayload(
      can: relationshipIdentity(can),
      photoContentSHA256: photoHash,
      flavourTags: try tags(for: can.flavourTagRecordIDs),
      editionTags: try tags(for: can.editionTagRecordIDs),
      specialTags: try tags(for: can.specialTagRecordIDs)
    )
  }

  @MainActor
  private static func legacyCanPayload(_ can: SippedSchemaV3.Can) throws -> LegacyCanPayload {
    LegacyCanPayload(
      can: relationshipIdentity(can),
      photoContentSHA256: can.photoData.map { sha256Hex(Data($0)) },
      flavourTags: try canonicalComponents(can.flavourTags.map(legacyTagPayload)),
      editionTags: try canonicalComponents(can.editionTags.map(legacyTagPayload)),
      specialTags: try canonicalComponents(can.specialTags.map(legacyTagPayload))
    )
  }

  private static func legacyPackPayload(
    _ pack: V1SafetyBackupArchive.ExpeditionPackRecord,
    allItems: [V1SafetyBackupArchive.ExpeditionItemRecord]
  ) -> LegacyPackPayload {
    LegacyPackPayload(
      instanceID: pack.instanceID,
      packID: pack.packID,
      packTypeRaw: pack.packTypeRaw,
      title: pack.title,
      countryOrRegion: pack.countryOrRegion,
      lastUpdated: pack.lastUpdated.timeIntervalSinceReferenceDate,
      sourceNotes: pack.sourceNotes,
      customIcon: pack.customIcon,
      importedAt: pack.importedAt.timeIntervalSinceReferenceDate,
      isActive: pack.isActive,
      itemStorageIDs: allItems.filter { $0.packInstanceID == pack.instanceID }
        .map(\.storageID).sorted { $0.uuidString < $1.uuidString }
    )
  }

  @MainActor
  private static func legacyPackPayload(_ pack: SippedSchemaV3.ExpeditionPack) -> LegacyPackPayload {
    LegacyPackPayload(
      instanceID: pack.instanceID,
      packID: pack.packID,
      packTypeRaw: pack.packType.rawValue,
      title: pack.title,
      countryOrRegion: pack.countryOrRegion,
      lastUpdated: pack.lastUpdated.timeIntervalSinceReferenceDate,
      sourceNotes: pack.sourceNotes,
      customIcon: pack.customIcon,
      importedAt: pack.importedAt.timeIntervalSinceReferenceDate,
      isActive: pack.isActive,
      itemStorageIDs: pack.items.map(\.storageID).sorted { $0.uuidString < $1.uuidString }
    )
  }

  private static func legacyItemPayload(
    _ item: V1SafetyBackupArchive.ExpeditionItemRecord
  ) -> LegacyItemPayload {
    LegacyItemPayload(
      storageID: item.storageID,
      itemID: item.itemID,
      globalDrinkKey: item.globalDrinkKey,
      canonicalName: item.canonicalName,
      brand: item.brand,
      aliases: item.aliases,
      availability: item.availability,
      rarity: item.rarity,
      priority: item.priority,
      bestStores: item.bestStores,
      itemNotes: item.itemNotes,
      originalOrder: item.originalOrder,
      packInstanceID: item.packInstanceID
    )
  }

  @MainActor
  private static func legacyItemPayload(_ item: SippedSchemaV3.ExpeditionItem) -> LegacyItemPayload {
    LegacyItemPayload(
      storageID: item.storageID,
      itemID: item.itemID,
      globalDrinkKey: item.globalDrinkKey,
      canonicalName: item.canonicalName,
      brand: item.brand,
      aliases: item.aliases,
      availability: item.availability,
      rarity: item.rarity,
      priority: item.priority,
      bestStores: item.bestStores,
      itemNotes: item.itemNotes,
      originalOrder: item.originalOrder,
      packInstanceID: item.pack?.instanceID
    )
  }

  private static func legacyAssociationPayload(
    _ association: V1SafetyBackupArchive.AssociationRecord
  ) -> LegacyAssociationPayload {
    LegacyAssociationPayload(
      globalDrinkKey: association.globalDrinkKey,
      targetDrinkBackupID: association.targetDrinkBackupID,
      lastKnownDrinkName: association.lastKnownDrinkName,
      sourceRaw: association.sourceRaw,
      requiresResolution: association.requiresResolution,
      updatedAt: association.updatedAt.timeIntervalSinceReferenceDate
    )
  }

  @MainActor
  private static func legacyAssociationPayload(
    _ association: SippedSchemaV3.GlobalDrinkAssociation
  ) -> LegacyAssociationPayload {
    LegacyAssociationPayload(
      globalDrinkKey: association.globalDrinkKey,
      targetDrinkBackupID: association.targetDrinkBackupID,
      lastKnownDrinkName: association.lastKnownDrinkName,
      sourceRaw: association.source.rawValue,
      requiresResolution: association.requiresResolution,
      updatedAt: association.updatedAt.timeIntervalSinceReferenceDate
    )
  }

  private static func canonicalComponents<Value: Encodable>(
    _ values: [Value]
  ) throws -> [String] {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try values.map { try encoder.encode($0).base64EncodedString() }.sorted()
  }

  private static func canonicalHash<Value: Encodable>(_ values: [Value]) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    // Base-64 gives each encoded value an unambiguous sortable representation, including nils
    // and embedded punctuation, while retaining duplicate rows in the surrounding array.
    let components = try canonicalComponents(values)
    return sha256Hex(try encoder.encode(components))
  }

  private static func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  private struct TagIdentity: Codable {
    let kindRaw: String
    let name: String
  }

  private struct PhotoIdentity: Codable {
    let can: CanRelationshipIdentity
    let contentSHA256: String
  }

  private struct CanTagLink: Codable {
    let can: CanRelationshipIdentity
    let role: String
    let tag: LegacyTagPayload
  }

  private struct PackItemLink: Codable {
    let packInstanceID: UUID?
    let itemStorageID: UUID
  }

  private struct AssociationTarget: Codable {
    let globalDrinkKey: String
    let targetBackupID: UUID?
  }

  private struct EntityPayloadDigest: Codable {
    let entity: String
    let hash: String
  }

  private struct CanRelationshipIdentity: Codable {
    let backupID: UUID
    let name: String
    let statusRaw: String
    let buyAgainRaw: String?
    let notes: String
    let story: String
    let rating: Double
    let tasteRating: Double?
    let canDesignRating: Double?
    let chaosRating: Double?
    let emotionalAttachmentRating: Double?
    let photoRevision: UUID
    let dateAdded: Double
    let dateBought: Double?
    let dateDrank: Double?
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
  }

  private struct LegacyCanPayload: Codable {
    let can: CanRelationshipIdentity
    let photoContentSHA256: String?
    let flavourTags: [String]
    let editionTags: [String]
    let specialTags: [String]
  }

  private struct LegacyTagPayload: Codable {
    let name: String
    let kindRaw: String
    let caffeineMilligrams: Int?
    let taurineMilligrams: Int?
    let sugarGrams: Int?
    let completionTotal: Int?
  }

  private struct LegacyPackPayload: Codable {
    let instanceID: UUID
    let packID: String
    let packTypeRaw: String
    let title: String
    let countryOrRegion: String?
    let lastUpdated: Double
    let sourceNotes: String
    let customIcon: String?
    let importedAt: Double
    let isActive: Bool
    let itemStorageIDs: [UUID]
  }

  private struct LegacyItemPayload: Codable {
    let storageID: UUID
    let itemID: String
    let globalDrinkKey: String
    let canonicalName: String
    let brand: String
    let aliases: [String]
    let availability: String
    let rarity: String
    let priority: Int
    let bestStores: [String]
    let itemNotes: String
    let originalOrder: Int
    let packInstanceID: UUID?
  }

  private struct LegacyAssociationPayload: Codable {
    let globalDrinkKey: String
    let targetDrinkBackupID: UUID?
    let lastKnownDrinkName: String
    let sourceRaw: String
    let requiresResolution: Bool
    let updatedAt: Double
  }
}

nonisolated enum SippedMigrationLedgerState: String, Codable, Sendable {
  case prepared
  case migrating
  case verified
}

// The ledger lives outside SwiftData so an interrupted store transaction cannot falsely mark
// itself complete. Its before snapshot is immutable after preparation.
nonisolated struct SippedMigrationLedger: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1
  static let migrationID = "sipped-v1-to-v2"

  let formatVersion: Int
  let migrationID: String
  let sourceSchemaVersion: String
  let destinationSchemaVersion: String
  var state: SippedMigrationLedgerState
  var attemptCount: Int
  let preparedAt: Date
  var migrationStartedAt: Date?
  var verifiedAt: Date?
  let safetyBackupFilename: String
  let safetyBackupSHA256: String
  let before: SippedMigrationIdentitySnapshot
  var after: SippedMigrationIdentitySnapshot?
  let preservedDefaultsBefore: SippedDefaultsSnapshot
  var preservedDefaultsAfter: SippedDefaultsSnapshot?
  let notificationHistoryBefore: SippedDefaultsSnapshot
  var notificationHistoryAfter: SippedDefaultsSnapshot?

  init(
    preparedAt: Date,
    safetyBackupFilename: String,
    safetyBackupSHA256: String,
    before: SippedMigrationIdentitySnapshot,
    preservedDefaultsBefore: SippedDefaultsSnapshot,
    notificationHistoryBefore: SippedDefaultsSnapshot
  ) {
    formatVersion = Self.currentFormatVersion
    migrationID = Self.migrationID
    sourceSchemaVersion = "1.0.0"
    destinationSchemaVersion = "2.0.0"
    state = .prepared
    attemptCount = 0
    self.preparedAt = preparedAt
    migrationStartedAt = nil
    verifiedAt = nil
    self.safetyBackupFilename = safetyBackupFilename
    self.safetyBackupSHA256 = safetyBackupSHA256
    self.before = before
    after = nil
    self.preservedDefaultsBefore = preservedDefaultsBefore
    preservedDefaultsAfter = nil
    self.notificationHistoryBefore = notificationHistoryBefore
    notificationHistoryAfter = nil
  }

  var hasSupportedContract: Bool {
    formatVersion == Self.currentFormatVersion
      && migrationID == Self.migrationID
      && sourceSchemaVersion == "1.0.0"
      && destinationSchemaVersion == "2.0.0"
  }
}

// Atomic writes and read-back verification make each state transition durable before the next
// migration action starts.
nonisolated struct SippedMigrationLedgerStore: Sendable {
  private static let ledgerFilename = "sipped-v1-to-v2-ledger.json"
  let directoryURL: URL

  init(directoryURL: URL? = nil) throws {
    self.directoryURL = try directoryURL ?? Self.defaultDirectoryURL()
  }

  func read() throws -> SippedMigrationLedger? {
    let url = directoryURL.appendingPathComponent(Self.ledgerFilename)
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let ledger = try Self.decoder().decode(
      SippedMigrationLedger.self,
      from: Data(contentsOf: url)
    )
    guard ledger.hasSupportedContract else {
      throw SippedMigrationVerificationError.unsupportedLedger
    }
    return ledger
  }

  func write(_ ledger: SippedMigrationLedger) throws {
    guard ledger.hasSupportedContract else {
      throw SippedMigrationVerificationError.unsupportedLedger
    }
    try FileManager.default.createDirectory(
      at: directoryURL,
      withIntermediateDirectories: true
    )
    let url = directoryURL.appendingPathComponent(Self.ledgerFilename)
    let data = try Self.encoder().encode(ledger)
    try data.write(to: url, options: .atomic)
    // ISO-8601 canonicalises subsecond Date values. Verify the decoded document re-encodes to the
    // exact published bytes instead of comparing it with the pre-canonical in-memory timestamps.
    guard let published = try read(), try Self.encoder().encode(published) == data else {
      throw SippedMigrationVerificationError.ledgerWriteMismatch
    }
  }

  static func defaultDirectoryURL() throws -> URL {
    guard let applicationSupport = FileManager.default.urls(
      for: .applicationSupportDirectory,
      in: .userDomainMask
    ).first else {
      throw SippedMigrationVerificationError.missingApplicationSupportDirectory
    }
    return applicationSupport
      .appendingPathComponent("Sipped", isDirectory: true)
      .appendingPathComponent("Migration", isDirectory: true)
  }

  private static func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return encoder
  }

  private static func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}

nonisolated enum SippedMigrationVerificationError: LocalizedError, Equatable {
  case missingApplicationSupportDirectory
  case missingSafetyPhoto(String)
  case invalidSafetyRelationship(String)
  case unsupportedLedger
  case ledgerWriteMismatch
  case safetyBackupUnavailable
  case safetyBackupHashMismatch
  case beforeAndAfterMismatch
  case preservedDefaultsChanged
  case invalidCanBrandMetadata
  case invalidTagBrandMetadata
  case invalidExpeditionBrandMetadata
  case invalidAssociationBrandMetadata

  var errorDescription: String? {
    switch self {
    case .missingApplicationSupportDirectory:
      "Sipped could not find its local migration folder."
    case .missingSafetyPhoto:
      "The safety backup is missing a referenced image."
    case .invalidSafetyRelationship:
      "The safety backup contains a relationship to a missing record."
    case .unsupportedLedger:
      "The migration recovery record uses an unsupported format."
    case .ledgerWriteMismatch:
      "The migration recovery record could not be verified after writing."
    case .safetyBackupUnavailable:
      "The verified pre-migration backup is no longer available."
    case .safetyBackupHashMismatch:
      "The pre-migration backup no longer matches its verified hash."
    case .beforeAndAfterMismatch:
      "Migration verification found a difference in record identities or relationships."
    case .preservedDefaultsChanged:
      "Migration stopped because an unrelated local preference changed unexpectedly."
    case .invalidCanBrandMetadata:
      "Migration could not verify the brand identity on every drink record."
    case .invalidTagBrandMetadata:
      "Migration could not verify the brand scope on every tag."
    case .invalidExpeditionBrandMetadata:
      "Migration could not verify expedition brand identity."
    case .invalidAssociationBrandMetadata:
      "Migration could not verify global drink association identity."
    }
  }
}
