import CryptoKit
import Foundation

// The historical V1 safety archive remains untouched. This coordinator adds a current v13 ZIP
// immediately before V4 adoption, publishes its manifest last and never prunes an older generation.
struct SippedV13AdoptionSafetyBackupCoordinator {
  struct Source {
    let content: SippedV3ToV4Snapshot
    let brandPreferences: BrandPreferencesDocument
    let fridgeLayout: FridgeLayoutDocument
    let appSettings: BackupAppSettings
    let achievementHistory: AchievementNotificationHistoryDocument
    let verification: SippedV4VerificationSnapshot
  }

  struct Result {
    let backupURL: URL
    let evidence: SippedAdoptionSafetyBackupEvidence
    let wasCreated: Bool
  }

  private struct Manifest: Codable, Equatable {
    static let currentFormatVersion = 1

    let formatVersion: Int
    let backupFilename: String
    let sha256: String
    let byteCount: Int
    let createdAt: Date
    let sourceVerificationHash: String

    var evidence: SippedAdoptionSafetyBackupEvidence {
      SippedAdoptionSafetyBackupEvidence(
        filename: backupFilename,
        sha256: sha256,
        byteCount: byteCount,
        createdAt: createdAt,
        sourceVerificationHash: sourceVerificationHash
      )
    }
  }

  private static let manifestFilename = "sipped-v13-adoption-manifest.json"
  private let directoryURL: URL
  private let now: Date

  init(directoryURL: URL, now: Date = .now) {
    self.directoryURL = directoryURL
    self.now = now
  }

  @MainActor
  func ensureVerifiedBackup(for source: Source) throws -> Result {
    try FileManager.default.createDirectory(
      at: directoryURL,
      withIntermediateDirectories: true
    )
    removeStalePartialFiles()

    let manifestURL = directoryURL.appendingPathComponent(Self.manifestFilename)
    if let manifest = try? readManifest(at: manifestURL),
      manifest.formatVersion == Manifest.currentFormatVersion,
      manifest.sourceVerificationHash == source.verification.combinedHash
    {
      let backupURL = directoryURL.appendingPathComponent(manifest.backupFilename)
      do {
        if try verifyPublishedBackup(
          at: backupURL,
          manifest: manifest,
          source: source
        ) {
          return Result(
            backupURL: backupURL,
            evidence: manifest.evidence,
            wasCreated: false
          )
        }
      } catch SippedV13AdoptionSafetyBackupError.payloadMismatch {
        // The cloud verification hash intentionally excludes v13-only device-local settings and
        // achievement history. The existing archive has already passed its manifest byte/hash
        // checks at this point, so a payload mismatch means those legitimate local values changed
        // after the previous generation. Retain that intact archive and publish a fresh verified
        // generation below instead of pausing adoption on a stale manifest.
      }
    }

    let createdAt = try canonicalISO8601Date(now)
    let snapshot = makeExportSnapshot(from: source)
    let archiveData = try CollectionExporter.makeZipData(snapshot: snapshot, version: 13)
    let archiveSHA = sha256Hex(archiveData)
    let filename =
      "sipped-v13-adoption-\(filenameTimestamp(createdAt))-\(archiveSHA.prefix(12)).zip"
    let finalURL = directoryURL.appendingPathComponent(filename)
    let partialURL = directoryURL.appendingPathComponent(".\(filename).partial")
    try? FileManager.default.removeItem(at: partialURL)
    defer { try? FileManager.default.removeItem(at: partialURL) }

    try verifyArchive(archiveData, source: source)
    try archiveData.write(to: partialURL, options: .atomic)
    let publishedBytes = try Data(contentsOf: partialURL)
    guard publishedBytes == archiveData else {
      throw SippedV13AdoptionSafetyBackupError.partialWriteMismatch
    }
    try verifyArchive(publishedBytes, source: source)

    if FileManager.default.fileExists(atPath: finalURL.path) {
      // An identical content-addressed filename is safe to reuse only after full verification.
      let existing = try Data(contentsOf: finalURL)
      guard existing == archiveData else {
        throw SippedV13AdoptionSafetyBackupError.filenameCollision
      }
    } else {
      try FileManager.default.moveItem(at: partialURL, to: finalURL)
    }

    let manifest = Manifest(
      formatVersion: Manifest.currentFormatVersion,
      backupFilename: filename,
      sha256: archiveSHA,
      byteCount: archiveData.count,
      createdAt: createdAt,
      sourceVerificationHash: source.verification.combinedHash
    )
    guard try verifyPublishedBackup(at: finalURL, manifest: manifest, source: source) else {
      throw SippedV13AdoptionSafetyBackupError.publishedBackupMismatch
    }
    let manifestData = try encoder().encode(manifest)
    try manifestData.write(to: manifestURL, options: .atomic)
    guard try readManifest(at: manifestURL) == manifest else {
      throw SippedV13AdoptionSafetyBackupError.manifestWriteMismatch
    }

    return Result(backupURL: finalURL, evidence: manifest.evidence, wasCreated: true)
  }

  func verifiedBackupURL(
    matching evidence: SippedAdoptionSafetyBackupEvidence
  ) throws -> URL {
    let manifestURL = directoryURL.appendingPathComponent(Self.manifestFilename)
    let manifest = try readManifest(at: manifestURL)
    guard manifest.evidence == evidence else {
      throw SippedV13AdoptionSafetyBackupError.manifestEvidenceMismatch
    }
    let backupURL = directoryURL.appendingPathComponent(manifest.backupFilename)
    let data = try Data(contentsOf: backupURL)
    guard data.count == manifest.byteCount, sha256Hex(data) == manifest.sha256 else {
      throw SippedV13AdoptionSafetyBackupError.publishedBackupMismatch
    }
    return backupURL
  }

  @MainActor
  private func verifyPublishedBackup(
    at url: URL,
    manifest: Manifest,
    source: Source
  ) throws -> Bool {
    guard FileManager.default.fileExists(atPath: url.path) else { return false }
    let data = try Data(contentsOf: url)
    guard data.count == manifest.byteCount, sha256Hex(data) == manifest.sha256 else {
      return false
    }
    try verifyArchive(data, source: source)
    return true
  }

  @MainActor
  func verifyArchive(_ data: Data, source: Source) throws {
    let temporaryURL = directoryURL.appendingPathComponent(
      ".verification-\(UUID().uuidString).zip"
    )
    defer { try? FileManager.default.removeItem(at: temporaryURL) }
    try data.write(to: temporaryURL, options: .atomic)

    // Reuse the production parser and validation path. Empty destination arrays make this a
    // read-only structural verification and cannot mutate either the V3 or V4 stores.
    let analysis = try BackupRestorer.analyze(
      at: temporaryURL,
      existingCans: [],
      existingExpeditionPacks: []
    )
    let export = analysis.export
    let expected = source.content
    guard export.version == 13,
      export.backupScope?.kind == .completeApp,
      export.cans.count == expected.cans.count,
      export.tagNutrition.count == expected.tags.count,
      export.expeditions?.packs.count == expected.expeditionPacks.count,
      export.expeditions?.packs.reduce(0, { $0 + $1.items.count })
        == expected.expeditionItems.count,
      export.expeditions?.associations.count == expected.associations.count
    else {
      throw SippedV13AdoptionSafetyBackupError.recordCountMismatch
    }
    let expectedPhotos = expected.cans.count { $0.photoData != nil }
    let restoredPhotos = analysis.newCans.count { $0.1 != nil }
    guard restoredPhotos == expectedPhotos else {
      throw SippedV13AdoptionSafetyBackupError.photoCountMismatch
    }

    // Generate the archive that the frozen adoption source must produce and compare its complete
    // member map with the bytes read back from disk. The exporter timestamp is the sole
    // intentionally variable field; every user payload field, relationship projection,
    // personalisation/history value, deterministic photo path and photo byte must otherwise match.
    let expectedArchive = try CollectionExporter.makeZipData(
      snapshot: makeExportSnapshot(from: source),
      version: 13
    )
    let readBackEntries = try normalisedPayloadEntries(in: data)
    let expectedEntries = try normalisedPayloadEntries(in: expectedArchive)
    guard readBackEntries == expectedEntries else {
      throw SippedV13AdoptionSafetyBackupError.payloadMismatch
    }
  }

  private func normalisedPayloadEntries(in archive: Data) throws -> [String: Data] {
    var entries = try StoredZipArchive.readEntries(from: archive)
    guard let collectionData = entries["collection.json"],
      var collection = try JSONSerialization.jsonObject(with: collectionData)
        as? [String: Any],
      collection.removeValue(forKey: "exportDate") != nil
    else {
      throw SippedV13AdoptionSafetyBackupError.payloadMismatch
    }

    // Canonical JSON preserves every current and future encoded field while excluding only the
    // generation timestamp, which cannot be derived from the immutable V3 adoption source.
    entries["collection.json"] = try JSONSerialization.data(
      withJSONObject: collection,
      options: [.sortedKeys]
    )
    return entries
  }

  private func makeExportSnapshot(
    from source: Source
  ) -> CollectionExporter.Snapshot {
    let content = source.content
    let itemsByPackID = Dictionary(
      grouping: content.expeditionItems.compactMap { item in
        item.packSyncID.map { ($0, item) }
      },
      by: \.0
    ).mapValues { pairs in pairs.map(\.1) }
    let activePackIDsByBrand = Dictionary(
      grouping: content.expeditionPacks.filter(\.isActive),
      by: { $0.brandIDRaw ?? "" }
    ).reduce(into: [String: UUID]()) { result, entry in
      guard !entry.key.isEmpty,
        let selected = entry.value.sorted(by: {
          $0.syncID.uuidString < $1.syncID.uuidString
        }).first
      else { return }
      result[entry.key] = selected.syncID
    }

    return CollectionExporter.Snapshot(
      cans: content.cans.map { can in
        CollectionExporter.CanSnapshot(
          syncID: can.syncID,
          createdAt: can.createdAt,
          updatedAt: can.updatedAt,
          revision: can.revision,
          photoRevision: can.photoRevision,
          id: can.backupID,
          brandIDRaw: can.brandIDRaw,
          catalogueDrinkIDRaw: can.catalogueDrinkIDRaw,
          aliases: can.aliases,
          manuallyStoredBarcodes: can.manuallyStoredBarcodes,
          name: can.name,
          flavourTags: tagNames(can.flavourTagSyncIDs, in: content.tags),
          editionTags: tagNames(can.editionTagSyncIDs, in: content.tags),
          specialTags: tagNames(can.specialTagSyncIDs, in: content.tags),
          status: can.statusRaw,
          buyAgain: can.buyAgainRaw,
          rating: can.rating,
          tasteRating: can.tasteRating,
          canDesignRating: can.canDesignRating,
          chaosRating: can.chaosRating,
          emotionalAttachmentRating: can.emotionalAttachmentRating,
          notes: can.notes,
          story: can.story,
          hasStory: can.hasStory,
          hasTexture: can.hasTexture,
          dateAdded: can.dateAdded,
          dateBought: can.statusRaw == CanStatus.wishlist.rawValue ? nil : can.dateBought,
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
          occasionTags: can.occasionTags ?? can.occasionTagRaw.map { [$0] } ?? [],
          moodTags: can.moodTags ?? can.moodTagRaw.map { [$0] } ?? [],
          temperature: can.temperatureRaw,
          size: can.sizeRaw,
          photoData: can.photoData
        )
      }.sorted { $0.id.uuidString < $1.id.uuidString },
      tagNutrition: content.tags.map { tag in
        TagNutritionExport(
          name: tag.name,
          kind: tag.kindRaw,
          caffeineMilligrams: tag.caffeineMilligrams,
          taurineMilligrams: tag.taurineMilligrams,
          sugarGrams: tag.sugarGrams,
          completionTotal: tag.completionTotal,
          brandIDRaw: tag.brandIDRaw
        )
      },
      expeditions: ExpeditionBackupPayload(
        packs: content.expeditionPacks.map { pack in
          ExpeditionPackBackup(
            instanceID: pack.syncID,
            packID: pack.packID,
            packType: ExpeditionPackType(rawValue: pack.packTypeRaw) ?? .custom,
            title: pack.title,
            countryOrRegion: pack.countryOrRegion,
            lastUpdated: pack.lastUpdated,
            sourceNotes: pack.sourceNotes,
            customIcon: pack.customIcon,
            importedAt: pack.importedAt,
            items: (itemsByPackID[pack.syncID] ?? [])
              .sorted { $0.originalOrder < $1.originalOrder }
              .map { item in
                ExpeditionItemBackup(
                  itemID: item.itemID,
                  globalDrinkKey: item.globalDrinkKey,
                  canonicalName: item.canonicalName,
                  brand: item.brand,
                  aliases: item.aliases ?? [],
                  availability: item.availability,
                  rarity: item.rarity,
                  priority: item.priority,
                  bestStores: item.bestStores ?? [],
                  notes: item.itemNotes,
                  originalOrder: item.originalOrder,
                  brandIDRaw: item.brandIDRaw
                )
              },
            brandIDRaw: pack.brandIDRaw
          )
        },
        activePackInstanceIDsByBrand: activePackIDsByBrand,
        activePackInstanceID: activePackIDsByBrand[BrandID.monsterEnergy.rawValue],
        associations: content.associations.map { association in
          ExpeditionAssociationBackup(
            globalDrinkKey: association.globalDrinkKey,
            targetDrinkBackupID: association.targetDrinkBackupID,
            lastKnownDrinkName: association.lastKnownDrinkName,
            source: GlobalDrinkAssociationSource(rawValue: association.sourceRaw) ?? .automatic,
            requiresResolution: association.requiresResolution,
            updatedAt: association.updatedAt,
            brandIDRaw: association.brandIDRaw
          )
        }
      ),
      backupScope: BackupExportScope(kind: .completeApp),
      personalisation: BackupPersonalisation(
        formatVersion: 1,
        brandPreferences: source.brandPreferences,
        fridgeLayout: source.fridgeLayout,
        appSettings: source.appSettings
      ),
      achievementNotificationHistory: source.achievementHistory
    )
  }

  private func tagNames(
    _ syncIDs: [UUID],
    in tags: [SippedV3ToV4Snapshot.TagRecord]
  ) -> [String] {
    let namesByID = Dictionary(uniqueKeysWithValues: tags.map { ($0.syncID, $0.name) })
    return syncIDs.compactMap { namesByID[$0] }
  }

  private func readManifest(at url: URL) throws -> Manifest {
    try decoder().decode(Manifest.self, from: Data(contentsOf: url))
  }

  private func canonicalISO8601Date(_ date: Date) throws -> Date {
    try decoder().decode(Date.self, from: encoder().encode(date))
  }

  private func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }

  private func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }

  private func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  private func filenameTimestamp(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    return formatter.string(from: date)
  }

  private func removeStalePartialFiles() {
    guard
      let files = try? FileManager.default.contentsOfDirectory(
        at: directoryURL,
        includingPropertiesForKeys: nil
      )
    else { return }
    for file in files where file.lastPathComponent.hasSuffix(".partial") {
      try? FileManager.default.removeItem(at: file)
    }
  }
}

nonisolated enum SippedV13AdoptionSafetyBackupError: LocalizedError, Equatable {
  case partialWriteMismatch
  case filenameCollision
  case publishedBackupMismatch
  case manifestWriteMismatch
  case manifestEvidenceMismatch
  case recordCountMismatch
  case photoCountMismatch
  case payloadMismatch

  var errorDescription: String? {
    switch self {
    case .partialWriteMismatch:
      "The current v13 safety backup changed while it was being written."
    case .filenameCollision:
      "The current v13 safety backup filename matched different file contents."
    case .publishedBackupMismatch:
      "The published v13 safety backup could not be verified."
    case .manifestWriteMismatch:
      "The v13 safety backup verification record could not be read back."
    case .manifestEvidenceMismatch:
      "The retained v13 safety backup no longer matches the adoption recovery record."
    case .recordCountMismatch:
      "The v13 safety backup does not contain every local record."
    case .photoCountMismatch:
      "The v13 safety backup does not contain every available local photo."
    case .payloadMismatch:
      "The v13 safety backup does not exactly match the frozen local adoption data."
    }
  }
}
