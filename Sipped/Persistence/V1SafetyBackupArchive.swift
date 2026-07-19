import Foundation
import SwiftData

// The safety ZIP has two contracts: a frozen v12 collection.json for ordinary user access and a
// lossless recovery document for fix-forward migration recovery. Neither contract depends on the
// evolving V2 model aliases or the normal exporter used by later backup versions.
nonisolated enum V1SafetyBackupArchive {
  static let recoveryDocumentPath = "recovery/v1-store.json"
  static let sourceSchemaVersion = "1.0.0"
  static let collectionFormatVersion = 12

  struct Snapshot: Sendable {
    let cans: [CanRecord]
    let tags: [TagRecord]
    let expeditionPacks: [ExpeditionPackRecord]
    let expeditionItems: [ExpeditionItemRecord]
    let associations: [AssociationRecord]
    let images: [ImageEntry]
  }

  struct ImageEntry: Sendable {
    let name: String
    let data: Data
  }

  // Local record IDs preserve duplicate or malformed legacy rows without pretending they have
  // a durable catalogue identity. Can.backupID remains the durable user-record identity.
  struct CanRecord: Codable, Equatable, Sendable {
    let recordID: String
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
    let photoFilename: String?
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
    let flavourTagRecordIDs: [String]
    let editionTagRecordIDs: [String]
    let specialTagRecordIDs: [String]
  }

  struct TagRecord: Codable, Equatable, Sendable {
    let recordID: String
    let name: String
    let kindRaw: String
    let caffeineMilligrams: Int?
    let taurineMilligrams: Int?
    let sugarGrams: Int?
    let completionTotal: Int?
  }

  struct ExpeditionPackRecord: Codable, Equatable, Sendable {
    let instanceID: UUID
    let packID: String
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

  struct AssociationRecord: Codable, Equatable, Sendable {
    let globalDrinkKey: String
    let targetDrinkBackupID: UUID?
    let lastKnownDrinkName: String
    let sourceRaw: String
    let requiresResolution: Bool
    let updatedAt: Date
  }

  struct RecoveryDocument: Codable, Equatable, Sendable {
    let sourceSchemaVersion: String
    let collectionFormatVersion: Int
    let capturedAt: Date
    let cans: [CanRecord]
    let tags: [TagRecord]
    let expeditionPacks: [ExpeditionPackRecord]
    let expeditionItems: [ExpeditionItemRecord]
    let associations: [AssociationRecord]
  }

  @MainActor
  static func makeSnapshot(
    cans sourceCans: [SippedSchemaV1.Can],
    tags sourceTags: [SippedSchemaV1.Tag],
    expeditionPacks sourcePacks: [SippedSchemaV1.ExpeditionPack],
    expeditionItems sourceItems: [SippedSchemaV1.ExpeditionItem],
    associations sourceAssociations: [SippedSchemaV1.GlobalDrinkAssociation]
  ) throws -> Snapshot {
    let tags = sourceTags.sorted(by: compareTags)
    let tagRecordIDs = Dictionary(
      uniqueKeysWithValues: tags.enumerated().map { index, tag in
        (ObjectIdentifier(tag), recordID(prefix: "tag", index: index))
      })
    let tagRecords = tags.enumerated().map { index, tag in
      TagRecord(
        recordID: recordID(prefix: "tag", index: index),
        name: tag.name,
        kindRaw: tag.kind.rawValue,
        caffeineMilligrams: tag.caffeineMilligrams,
        taurineMilligrams: tag.taurineMilligrams,
        sugarGrams: tag.sugarGrams,
        completionTotal: tag.completionTotal
      )
    }

    let cans = sourceCans.sorted(by: compareCans)
    var images: [ImageEntry] = []
    var canRecords: [CanRecord] = []
    canRecords.reserveCapacity(cans.count)
    for (index, can) in cans.enumerated() {
      let canRecordID = recordID(prefix: "can", index: index)
      let photoFilename: String?
      if let photoData = can.photoData.map({ Data($0) }) {
        let filename = "images/\(canRecordID).bin"
        images.append(ImageEntry(name: filename, data: photoData))
        photoFilename = filename
      } else {
        photoFilename = nil
      }

      canRecords.append(
        CanRecord(
          recordID: canRecordID,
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
          photoFilename: photoFilename,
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
          occasionTagRaw: can.occasionTag?.rawValue,
          moodTagRaw: can.moodTag?.rawValue,
          occasionTags: can.occasionTags,
          moodTags: can.moodTags,
          temperatureRaw: can.temperature?.rawValue,
          sizeRaw: can.size?.rawValue,
          flavourTagRecordIDs: try relationshipIDs(can.flavourTags, using: tagRecordIDs),
          editionTagRecordIDs: try relationshipIDs(can.editionTags, using: tagRecordIDs),
          specialTagRecordIDs: try relationshipIDs(can.specialTags, using: tagRecordIDs)
        ))
    }

    let packs = sourcePacks.sorted { lhs, rhs in
      lhs.instanceID.uuidString < rhs.instanceID.uuidString
    }
    let packRecords = packs.map { pack in
      ExpeditionPackRecord(
        instanceID: pack.instanceID,
        packID: pack.packID,
        packTypeRaw: pack.packType.rawValue,
        title: pack.title,
        countryOrRegion: pack.countryOrRegion,
        lastUpdated: pack.lastUpdated,
        sourceNotes: pack.sourceNotes,
        customIcon: pack.customIcon,
        importedAt: pack.importedAt,
        isActive: pack.isActive
      )
    }
    let itemRecords = sourceItems.sorted { lhs, rhs in
      lhs.storageID.uuidString < rhs.storageID.uuidString
    }.map { item in
      ExpeditionItemRecord(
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
    let associationRecords = sourceAssociations.sorted(by: compareAssociations).map { association in
      AssociationRecord(
        globalDrinkKey: association.globalDrinkKey,
        targetDrinkBackupID: association.targetDrinkBackupID,
        lastKnownDrinkName: association.lastKnownDrinkName,
        sourceRaw: association.source.rawValue,
        requiresResolution: association.requiresResolution,
        updatedAt: association.updatedAt
      )
    }

    return Snapshot(
      cans: canRecords,
      tags: tagRecords,
      expeditionPacks: packRecords,
      expeditionItems: itemRecords,
      associations: associationRecords,
      images: images
    )
  }

  static func makeZipData(snapshot: Snapshot, exportDate: Date) throws -> Data {
    let portable = makePortableDocument(snapshot: snapshot, exportDate: exportDate)
    let recovery = RecoveryDocument(
      sourceSchemaVersion: sourceSchemaVersion,
      collectionFormatVersion: collectionFormatVersion,
      capturedAt: exportDate,
      cans: snapshot.cans,
      tags: snapshot.tags,
      expeditionPacks: snapshot.expeditionPacks,
      expeditionItems: snapshot.expeditionItems,
      associations: snapshot.associations
    )
    var entries: [(name: String, data: Data)] = [
      ("collection.json", try makePortableEncoder().encode(portable)),
      (recoveryDocumentPath, try makeRecoveryEncoder().encode(recovery)),
    ]
    entries.append(contentsOf: snapshot.images.map { ($0.name, $0.data) })
    return try StoredZipArchive.makeData(entries: entries)
  }

  static func decodeRecoveryDocument(from entries: [String: Data]) throws -> RecoveryDocument {
    guard let data = entries[recoveryDocumentPath] else {
      throw V1SafetyBackupError.missingRecoveryDocument
    }
    return try makeRecoveryDecoder().decode(RecoveryDocument.self, from: data)
  }

  static func validate(
    entries: [String: Data],
    counts: V1SafetyBackupCounts,
    expectedBackupIDs: [String]
  ) throws {
    guard let collectionData = entries["collection.json"] else {
      throw V1SafetyBackupError.missingCollectionDocument
    }
    let portable = try makePortableDecoder().decode(PortableDocument.self, from: collectionData)
    guard portable.version == collectionFormatVersion else {
      throw V1SafetyBackupError.unexpectedBackupVersion(portable.version)
    }

    let recovery = try decodeRecoveryDocument(from: entries)
    guard recovery.sourceSchemaVersion == sourceSchemaVersion,
      recovery.collectionFormatVersion == collectionFormatVersion
    else {
      throw V1SafetyBackupError.unexpectedRecoveryVersion
    }
    guard recovery.cans.count == counts.cans,
      recovery.tags.count == counts.tags,
      recovery.expeditionPacks.count == counts.expeditionPacks,
      recovery.expeditionItems.count == counts.expeditionItems,
      recovery.associations.count == counts.globalDrinkAssociations
    else {
      throw V1SafetyBackupError.recordCountMismatch
    }

    let backupIDs = recovery.cans.map { $0.backupID.uuidString }.sorted()
    guard backupIDs == expectedBackupIDs else {
      throw V1SafetyBackupError.backupIdentityMismatch
    }
    guard portable.cans.count == counts.cans,
      portable.tagNutrition.count == counts.tags,
      portable.expeditions?.packs.count ?? 0 == counts.expeditionPacks,
      portable.expeditions?.associations.count ?? 0 == counts.globalDrinkAssociations
    else {
      throw V1SafetyBackupError.recordCountMismatch
    }

    let tagIDs = Set(recovery.tags.map(\.recordID))
    let relationshipsAreValid = recovery.cans.allSatisfy { can in
      let linked = can.flavourTagRecordIDs + can.editionTagRecordIDs + can.specialTagRecordIDs
      return linked.allSatisfy(tagIDs.contains)
    }
    guard relationshipsAreValid else { throw V1SafetyBackupError.invalidRecoveryRelationship }

    let packIDs = Set(recovery.expeditionPacks.map(\.instanceID))
    guard
      recovery.expeditionItems.allSatisfy({ item in
        item.packInstanceID.map(packIDs.contains) ?? true
      })
    else {
      throw V1SafetyBackupError.invalidRecoveryRelationship
    }

    let imageNames = recovery.cans.compactMap(\.photoFilename)
    guard Set(imageNames).count == counts.images,
      imageNames.allSatisfy({ entries[$0] != nil })
    else {
      throw V1SafetyBackupError.imageCountMismatch
    }
  }

  @MainActor
  private static func relationshipIDs(
    _ tags: [SippedSchemaV1.Tag],
    using recordIDs: [ObjectIdentifier: String]
  ) throws -> [String] {
    try tags.map { tag in
      guard let recordID = recordIDs[ObjectIdentifier(tag)] else {
        throw V1SafetyBackupError.invalidRecoveryRelationship
      }
      return recordID
    }.sorted()
  }

  @MainActor
  private static func compareCans(_ lhs: SippedSchemaV1.Can, _ rhs: SippedSchemaV1.Can) -> Bool {
    if lhs.backupID != rhs.backupID { return lhs.backupID.uuidString < rhs.backupID.uuidString }
    if lhs.name != rhs.name { return stableStringPrecedes(lhs.name, rhs.name) }
    if lhs.photoRevision != rhs.photoRevision {
      return lhs.photoRevision.uuidString < rhs.photoRevision.uuidString
    }
    if lhs.dateAdded != rhs.dateAdded { return lhs.dateAdded < rhs.dateAdded }
    if lhs.status != rhs.status { return lhs.status.rawValue < rhs.status.rawValue }
    if lhs.notes != rhs.notes { return stableStringPrecedes(lhs.notes, rhs.notes) }
    if lhs.rating != rhs.rating { return lhs.rating < rhs.rating }
    // PersistentIdentifier is store-local but stable across reopen, making it an appropriate
    // final tie-breaker for malformed duplicate rows without inventing user-facing identity.
    return persistentIdentifierKey(lhs) < persistentIdentifierKey(rhs)
  }

  @MainActor
  private static func compareTags(_ lhs: SippedSchemaV1.Tag, _ rhs: SippedSchemaV1.Tag) -> Bool {
    if lhs.kind != rhs.kind { return lhs.kind.rawValue < rhs.kind.rawValue }
    if lhs.name != rhs.name { return stableStringPrecedes(lhs.name, rhs.name) }
    let lhsMetadata = [
      lhs.caffeineMilligrams,
      lhs.taurineMilligrams,
      lhs.sugarGrams,
      lhs.completionTotal,
    ].map { $0.map(String.init) ?? "nil" }.joined(separator: "|")
    let rhsMetadata = [
      rhs.caffeineMilligrams,
      rhs.taurineMilligrams,
      rhs.sugarGrams,
      rhs.completionTotal,
    ].map { $0.map(String.init) ?? "nil" }.joined(separator: "|")
    if lhsMetadata != rhsMetadata { return lhsMetadata < rhsMetadata }
    return persistentIdentifierKey(lhs) < persistentIdentifierKey(rhs)
  }

  @MainActor
  private static func compareAssociations(
    _ lhs: SippedSchemaV1.GlobalDrinkAssociation,
    _ rhs: SippedSchemaV1.GlobalDrinkAssociation
  ) -> Bool {
    stableStringPrecedes(lhs.globalDrinkKey, rhs.globalDrinkKey)
  }

  private static func stableStringPrecedes(_ lhs: String, _ rhs: String) -> Bool {
    // Raw Swift string ordering is locale-independent, unlike display collation, so archive
    // bytes do not vary with device language or an operating-system collation update.
    return lhs < rhs
  }

  private static func persistentIdentifierKey<Model: PersistentModel>(_ model: Model) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    if let data = try? encoder.encode(model.persistentModelID) {
      return data.base64EncodedString()
    }
    return String(reflecting: model.persistentModelID)
  }

  private static func recordID(prefix: String, index: Int) -> String {
    String(format: "%@-%06d", prefix, index + 1)
  }

  private static func makePortableDocument(snapshot: Snapshot, exportDate: Date) -> PortableDocument
  {
    let tagsByID = Dictionary(uniqueKeysWithValues: snapshot.tags.map { ($0.recordID, $0) })
    let portableCans = snapshot.cans.map { can in
      PortableCan(
        id: can.backupID,
        name: can.name,
        flavourTags: can.flavourTagRecordIDs.compactMap { tagsByID[$0]?.name },
        editionTags: can.editionTagRecordIDs.compactMap { tagsByID[$0]?.name },
        specialTags: can.specialTagRecordIDs.compactMap { tagsByID[$0]?.name },
        status: can.statusRaw,
        buyAgain: can.buyAgainRaw,
        rating: can.rating,
        tasteRating: can.tasteRating,
        canDesignRating: can.canDesignRating,
        chaosRating: can.chaosRating,
        emotionalAttachmentRating: can.emotionalAttachmentRating,
        notes: can.notes,
        story: can.story,
        dateAdded: can.dateAdded,
        dateBought: can.dateBought,
        dateDrank: can.dateDrank,
        customPrice: can.customPrice,
        customCaffeineMilligrams: can.customCaffeineMilligrams,
        customTaurineMilligrams: can.customTaurineMilligrams,
        customSugarGrams: can.customSugarGrams,
        customSizeMilliliters: can.customSizeMilliliters,
        isFavourite: can.isFavourite,
        shelfNames: can.shelfNames ?? [],
        contextTags: can.contextTags ?? [],
        occasionTag: can.occasionTagRaw,
        moodTag: can.moodTagRaw,
        occasionTags: can.occasionTags ?? [],
        moodTags: can.moodTags ?? [],
        temperature: can.temperatureRaw,
        size: can.sizeRaw,
        photoFilename: can.photoFilename,
        photoBase64: nil
      )
    }
    let portableTags = snapshot.tags.map { tag in
      PortableTag(
        name: tag.name,
        kind: tag.kindRaw,
        caffeineMilligrams: tag.caffeineMilligrams,
        taurineMilligrams: tag.taurineMilligrams,
        sugarGrams: tag.sugarGrams,
        completionTotal: tag.completionTotal
      )
    }
    let portablePacks = snapshot.expeditionPacks.map { pack in
      PortablePack(
        instanceID: pack.instanceID,
        packID: pack.packID,
        packType: pack.packTypeRaw,
        title: pack.title,
        countryOrRegion: pack.countryOrRegion,
        lastUpdated: pack.lastUpdated,
        sourceNotes: pack.sourceNotes,
        customIcon: pack.customIcon,
        importedAt: pack.importedAt,
        items: snapshot.expeditionItems
          .filter { $0.packInstanceID == pack.instanceID }
          .sorted(by: comparePortableItems)
          .map(PortableItem.init)
      )
    }
    let portableAssociations = snapshot.associations.map(PortableAssociation.init)
    let expeditions = PortableExpeditionPayload(
      packs: portablePacks,
      activePackInstanceID: snapshot.expeditionPacks.first(where: \.isActive)?.instanceID,
      associations: portableAssociations
    )
    return PortableDocument(
      version: collectionFormatVersion,
      exportDate: exportDate,
      cans: portableCans,
      tagNutrition: portableTags,
      expeditions: expeditions
    )
  }

  private static func comparePortableItems(_ lhs: ExpeditionItemRecord, _ rhs: ExpeditionItemRecord)
    -> Bool
  {
    if lhs.originalOrder != rhs.originalOrder { return lhs.originalOrder < rhs.originalOrder }
    if lhs.itemID != rhs.itemID { return stableStringPrecedes(lhs.itemID, rhs.itemID) }
    return lhs.storageID.uuidString < rhs.storageID.uuidString
  }

  private static func makePortableEncoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }

  private static func makePortableDecoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }

  private static func makeRecoveryEncoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    // Double reference-date seconds preserve dormant V1 timestamps more faithfully than the
    // whole-second ISO-8601 representation required by the frozen recovery collection.json.
    encoder.dateEncodingStrategy = .custom { date, encoder in
      var container = encoder.singleValueContainer()
      try container.encode(date.timeIntervalSinceReferenceDate)
    }
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }

  private static func makeRecoveryDecoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      let container = try decoder.singleValueContainer()
      return Date(timeIntervalSinceReferenceDate: try container.decode(Double.self))
    }
    return decoder
  }
}

// These v12-only Codable shapes are intentionally private and frozen. V13 additions therefore
// cannot leak into the pre-migration user document merely because normal backup models evolve.
extension V1SafetyBackupArchive {
  fileprivate nonisolated struct PortableDocument: Codable {
    let version: Int
    let exportDate: Date
    let cans: [PortableCan]
    let tagNutrition: [PortableTag]
    let expeditions: PortableExpeditionPayload?
  }

  fileprivate nonisolated struct PortableCan: Codable {
    let id: UUID?
    let name: String
    let flavourTags: [String]
    let editionTags: [String]
    let specialTags: [String]
    let status: String
    let buyAgain: String?
    let rating: Double
    let tasteRating: Double?
    let canDesignRating: Double?
    let chaosRating: Double?
    let emotionalAttachmentRating: Double?
    let notes: String
    let story: String
    let dateAdded: Date
    let dateBought: Date?
    let dateDrank: Date?
    let customPrice: Double?
    let customCaffeineMilligrams: Int?
    let customTaurineMilligrams: Int?
    let customSugarGrams: Int?
    let customSizeMilliliters: Int?
    let isFavourite: Bool
    let shelfNames: [String]
    let contextTags: [String]
    let occasionTag: String?
    let moodTag: String?
    let occasionTags: [String]
    let moodTags: [String]
    let temperature: String?
    let size: String?
    let photoFilename: String?
    let photoBase64: String?
  }

  fileprivate nonisolated struct PortableTag: Codable {
    let name: String
    let kind: String
    let caffeineMilligrams: Int?
    let taurineMilligrams: Int?
    let sugarGrams: Int?
    let completionTotal: Int?
  }

  fileprivate nonisolated struct PortableExpeditionPayload: Codable {
    let packs: [PortablePack]
    let activePackInstanceID: UUID?
    let associations: [PortableAssociation]
  }

  fileprivate nonisolated struct PortablePack: Codable {
    let instanceID: UUID
    let packID: String
    let packType: String
    let title: String
    let countryOrRegion: String?
    let lastUpdated: Date
    let sourceNotes: String
    let customIcon: String?
    let importedAt: Date
    let items: [PortableItem]
  }

  fileprivate nonisolated struct PortableItem: Codable {
    let itemID: String
    let globalDrinkKey: String
    let canonicalName: String
    let brand: String
    let aliases: [String]
    let availability: String
    let rarity: String
    let priority: Int
    let bestStores: [String]
    let notes: String
    let originalOrder: Int

    init(_ item: ExpeditionItemRecord) {
      itemID = item.itemID
      globalDrinkKey = item.globalDrinkKey
      canonicalName = item.canonicalName
      brand = item.brand
      aliases = item.aliases
      availability = item.availability
      rarity = item.rarity
      priority = item.priority
      bestStores = item.bestStores
      notes = item.itemNotes
      originalOrder = item.originalOrder
    }
  }

  fileprivate nonisolated struct PortableAssociation: Codable {
    let globalDrinkKey: String
    let targetDrinkBackupID: UUID?
    let lastKnownDrinkName: String
    let source: String
    let requiresResolution: Bool
    let updatedAt: Date

    init(_ association: AssociationRecord) {
      globalDrinkKey = association.globalDrinkKey
      targetDrinkBackupID = association.targetDrinkBackupID
      lastKnownDrinkName = association.lastKnownDrinkName
      source = association.sourceRaw
      requiresResolution = association.requiresResolution
      updatedAt = association.updatedAt
    }
  }
}
