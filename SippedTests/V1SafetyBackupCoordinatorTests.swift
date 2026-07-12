import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class V1SafetyBackupCoordinatorTests: XCTestCase {
  func testSafetyBackupPublishesCompleteV12ArchiveAndReusesVerifiedBytes() async throws {
    let fixture = try makePopulatedFixture()
    let recoveryDirectory = makeTemporaryRecoveryDirectory()
    defer { try? FileManager.default.removeItem(at: recoveryDirectory) }
    let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
    let coordinator = V1SafetyBackupCoordinator(
      recoveryDirectoryURL: recoveryDirectory,
      creationDate: createdAt
    )

    let first = try await coordinator.ensureVerifiedBackup(for: fixture.container)
    XCTAssertTrue(first.wasCreated)
    XCTAssertTrue(FileManager.default.fileExists(atPath: first.backupURL.path))
    XCTAssertEqual(first.manifest.createdAt, createdAt)
    XCTAssertEqual(
      first.manifest.counts,
      V1SafetyBackupCounts(
        cans: 1,
        tags: 3,
        expeditionPacks: 1,
        expeditionItems: 1,
        globalDrinkAssociations: 1,
        images: 1
      )
    )

    let export = try readExport(at: first.backupURL)
    XCTAssertEqual(export.version, 12)
    XCTAssertEqual(export.cans.map(\.id), [fixture.backupID])
    XCTAssertEqual(export.cans.first?.name, "Safety fixture")
    XCTAssertEqual(export.cans.first?.notes, "Before backup")
    XCTAssertEqual(export.cans.first?.rating, 4.75)
    XCTAssertEqual(export.cans.first?.flavourTags, ["Citrus"])
    XCTAssertEqual(export.cans.first?.editionTags, ["Ultra"])
    XCTAssertEqual(export.cans.first?.specialTags, ["Imported"])
    XCTAssertEqual(export.expeditions?.packs.count, 1)
    XCTAssertEqual(export.expeditions?.packs.first?.items.count, 1)
    XCTAssertEqual(export.expeditions?.associations.count, 1)

    let entries = try StoredZipArchive.readEntries(from: Data(contentsOf: first.backupURL))
    let imageName = try XCTUnwrap(export.cans.first?.photoFilename)
    XCTAssertEqual(entries[imageName], fixture.photoData)

    let second = try await coordinator.ensureVerifiedBackup(
      for: fixture.container,
      forceRefresh: true
    )
    XCTAssertFalse(second.wasCreated)
    XCTAssertEqual(second.backupURL, first.backupURL)
    XCTAssertEqual(second.manifest, first.manifest)

    // Snapshotting is read-only: producing the safety backup cannot alter the live V1 models.
    XCTAssertEqual(fixture.can.backupID, fixture.backupID)
    XCTAssertEqual(fixture.can.notes, "Before backup")
    XCTAssertEqual(fixture.can.photoData, fixture.photoData)
  }

  func testSafetyBackupRegeneratesAfterContentChangeOrArchiveTampering() async throws {
    let fixture = try makePopulatedFixture()
    let recoveryDirectory = makeTemporaryRecoveryDirectory()
    defer { try? FileManager.default.removeItem(at: recoveryDirectory) }
    let coordinator = V1SafetyBackupCoordinator(
      recoveryDirectoryURL: recoveryDirectory,
      creationDate: Date(timeIntervalSince1970: 1_700_000_000)
    )

    let first = try await coordinator.ensureVerifiedBackup(for: fixture.container)
    fixture.can.notes = "Changed after first backup"
    try fixture.container.mainContext.save()

    let reusedBeforeMigration = try await coordinator.ensureVerifiedBackup(for: fixture.container)
    XCTAssertFalse(reusedBeforeMigration.wasCreated)
    XCTAssertEqual(reusedBeforeMigration.manifest, first.manifest)

    let changed = try await coordinator.ensureVerifiedBackup(
      for: fixture.container,
      forceRefresh: true
    )
    XCTAssertTrue(changed.wasCreated)
    XCTAssertNotEqual(changed.manifest.sha256, first.manifest.sha256)
    XCTAssertEqual(try readExport(at: changed.backupURL).cans.first?.notes, fixture.can.notes)
    XCTAssertFalse(FileManager.default.fileExists(atPath: first.backupURL.path))

    // A valid manifest never masks a damaged ZIP; the coordinator repairs it before launch.
    try Data("tampered".utf8).write(to: changed.backupURL, options: .atomic)
    let repaired = try await coordinator.ensureVerifiedBackup(
      for: fixture.container,
      forceRefresh: true
    )
    XCTAssertTrue(repaired.wasCreated)
    XCTAssertEqual(try readExport(at: repaired.backupURL).cans.first?.notes, fixture.can.notes)
    XCTAssertEqual(repaired.manifest.sha256, changed.manifest.sha256)
  }

  func testSafetyBackupRemovesInterruptedPartialAndSupportsEmptyStore() async throws {
    let container = try SippedStoreConfiguration.makeV1Container(isStoredInMemoryOnly: true)
    let recoveryDirectory = makeTemporaryRecoveryDirectory()
    try FileManager.default.createDirectory(
      at: recoveryDirectory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: recoveryDirectory) }
    let partialURL = recoveryDirectory.appendingPathComponent(".interrupted.partial")
    try Data("partial".utf8).write(to: partialURL)

    let result = try await V1SafetyBackupCoordinator(
      recoveryDirectoryURL: recoveryDirectory,
      creationDate: Date(timeIntervalSince1970: 1_700_000_000)
    ).ensureVerifiedBackup(for: container)

    XCTAssertFalse(FileManager.default.fileExists(atPath: partialURL.path))
    XCTAssertEqual(
      result.manifest.counts,
      V1SafetyBackupCounts(
        cans: 0,
        tags: 0,
        expeditionPacks: 0,
        expeditionItems: 0,
        globalDrinkAssociations: 0,
        images: 0
      )
    )
    XCTAssertTrue(try readExport(at: result.backupURL).cans.isEmpty)
  }

  func testSafetyBackupCanonicalisesDefaultCreationDateBeforeManifestVerification() async throws {
    let container = try SippedStoreConfiguration.makeV1Container(isStoredInMemoryOnly: true)
    let recoveryDirectory = makeTemporaryRecoveryDirectory()
    defer { try? FileManager.default.removeItem(at: recoveryDirectory) }

    // Production launch does not inject a fixed date, so this guards the subsecond `.now`
    // path that must survive ISO-8601 encoding and immediate manifest revalidation.
    let result = try await V1SafetyBackupCoordinator(
      recoveryDirectoryURL: recoveryDirectory
    ).ensureVerifiedBackup(for: container)
    let manifestData = try Data(
      contentsOf: recoveryDirectory.appendingPathComponent(
        "sipped-v1-safety-backup-manifest.json"
      ))
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let persistedManifest = try decoder.decode(V1SafetyBackupManifest.self, from: manifestData)

    XCTAssertEqual(persistedManifest, result.manifest)
    XCTAssertTrue(result.wasCreated)
  }

  func testLosslessRecoveryPayloadPreservesDormantAndMalformedV1State() async throws {
    let fixture = try makePopulatedFixture()
    let context = fixture.container.mainContext
    let historicalDate = Date(timeIntervalSinceReferenceDate: 700_000_000.123_456)
    let dormantID = UUID()
    let dormant = SippedSchemaV1.Can(
      name: "Wishlist with history",
      backupID: dormantID,
      status: .wishlist,
      buyAgain: .no,
      rating: 4.25,
      tasteRating: 4,
      canDesignRating: 4.5,
      chaosRating: 2,
      emotionalAttachmentRating: 5,
      photoRevision: UUID(),
      dateAdded: historicalDate,
      dateBought: historicalDate.addingTimeInterval(10),
      dateDrank: historicalDate.addingTimeInterval(20),
      occasionTags: ["road-trip"],
      moodTags: ["nostalgic"],
      temperature: .roomTemperature,
      size: .ml250
    )
    // Nil and empty are distinct in the V1 store even though normal UI accessors coalesce them.
    dormant.shelfNames = nil
    dormant.contextTags = nil
    dormant.occasionTags = nil
    dormant.moodTags = nil
    let duplicateMalformed = SippedSchemaV1.Can(
      name: "", backupID: dormantID, status: .bought)
    let orphanStorageID = UUID()
    let orphan = SippedSchemaV1.ExpeditionItem(
      storageID: orphanStorageID,
      itemID: "orphan",
      globalDrinkKey: "unknown-brand:orphan",
      canonicalName: "Orphan",
      brand: "Unknown",
      aliases: [],
      availability: "Unknown",
      rarity: "Unknown",
      priority: -1,
      bestStores: [],
      itemNotes: "Malformed but fetchable",
      originalOrder: -1
    )
    let secondActivePack = SippedSchemaV1.ExpeditionPack(
      packID: "second-active",
      packType: .custom,
      title: "Second active pack",
      countryOrRegion: nil,
      lastUpdated: historicalDate,
      sourceNotes: "Malformed active state",
      isActive: true
    )
    context.insert(dormant)
    context.insert(duplicateMalformed)
    context.insert(orphan)
    context.insert(secondActivePack)
    try context.save()

    let recoveryDirectory = makeTemporaryRecoveryDirectory()
    defer { try? FileManager.default.removeItem(at: recoveryDirectory) }
    let result = try await V1SafetyBackupCoordinator(
      recoveryDirectoryURL: recoveryDirectory,
      creationDate: Date(timeIntervalSince1970: 1_700_000_000)
    ).ensureVerifiedBackup(for: fixture.container)
    let entries = try StoredZipArchive.readEntries(from: Data(contentsOf: result.backupURL))
    let recovery = try V1SafetyBackupArchive.decodeRecoveryDocument(from: entries)

    XCTAssertEqual(recovery.cans.count, 3)
    XCTAssertEqual(recovery.cans.filter { $0.backupID == dormantID }.count, 2)
    let storedDormant = try XCTUnwrap(recovery.cans.first { $0.name == dormant.name })
    XCTAssertEqual(storedDormant.statusRaw, CanStatus.wishlist.rawValue)
    XCTAssertEqual(storedDormant.buyAgainRaw, BuyAgain.no.rawValue)
    XCTAssertEqual(storedDormant.rating, 4.25)
    XCTAssertEqual(storedDormant.dateAdded, historicalDate)
    XCTAssertEqual(storedDormant.dateBought, dormant.dateBought)
    XCTAssertEqual(storedDormant.dateDrank, dormant.dateDrank)
    XCTAssertEqual(storedDormant.temperatureRaw, DrinkTemperature.roomTemperature.rawValue)
    XCTAssertEqual(storedDormant.sizeRaw, CanSize.ml250.rawValue)
    XCTAssertNil(storedDormant.shelfNames)
    XCTAssertNil(storedDormant.contextTags)
    XCTAssertNil(storedDormant.occasionTags)
    XCTAssertNil(storedDormant.moodTags)
    XCTAssertEqual(storedDormant.photoRevision, dormant.photoRevision)

    XCTAssertEqual(recovery.expeditionItems.count, 2)
    let storedOrphan = try XCTUnwrap(
      recovery.expeditionItems.first { $0.storageID == orphanStorageID })
    XCTAssertNil(storedOrphan.packInstanceID)
    XCTAssertEqual(storedOrphan.priority, -1)
    XCTAssertEqual(recovery.expeditionPacks.filter(\.isActive).count, 2)
  }

  func testReuseRepairsDeletedAndSameSizeTamperedArchives() async throws {
    let container = try SippedStoreConfiguration.makeV1Container(isStoredInMemoryOnly: true)
    let recoveryDirectory = makeTemporaryRecoveryDirectory()
    defer { try? FileManager.default.removeItem(at: recoveryDirectory) }
    let coordinator = V1SafetyBackupCoordinator(
      recoveryDirectoryURL: recoveryDirectory,
      creationDate: Date(timeIntervalSince1970: 1_700_000_000)
    )
    let first = try await coordinator.ensureVerifiedBackup(for: container)

    var sameSizeTamper = try Data(contentsOf: first.backupURL)
    sameSizeTamper[0] ^= 0x01
    try sameSizeTamper.write(to: first.backupURL, options: .atomic)
    let repaired = try await coordinator.ensureVerifiedBackup(for: container)
    XCTAssertTrue(repaired.wasCreated)
    XCTAssertEqual(repaired.manifest.sha256, first.manifest.sha256)

    try FileManager.default.removeItem(at: repaired.backupURL)
    let recreated = try await coordinator.ensureVerifiedBackup(for: container)
    XCTAssertTrue(recreated.wasCreated)
    XCTAssertTrue(FileManager.default.fileExists(atPath: recreated.backupURL.path))
  }

  func testDeterministicOrderingSurvivesStoreReopenWithCollidingRows() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v1-collision-\(UUID().uuidString)", isDirectory: true)
    let storeURL = directory.appendingPathComponent("fixture.store")
    let recoveryDirectory = directory.appendingPathComponent("recovery", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let first = try await createCollisionFixture(
      storeURL: storeURL,
      recoveryDirectory: recoveryDirectory
    )
    let reopened = try SippedStoreConfiguration.makeV1Container(at: storeURL)
    let second = try await V1SafetyBackupCoordinator(
      recoveryDirectoryURL: recoveryDirectory,
      creationDate: Date(timeIntervalSince1970: 1_700_000_000)
    ).ensureVerifiedBackup(for: reopened, forceRefresh: true)

    XCTAssertFalse(second.wasCreated)
    XCTAssertEqual(second.manifest.sha256, first.manifest.sha256)
    XCTAssertEqual(second.backupURL, first.backupURL)
  }

  private func makePopulatedFixture() throws -> (
    container: ModelContainer,
    can: SippedSchemaV1.Can,
    backupID: UUID,
    photoData: Data
  ) {
    let container = try SippedStoreConfiguration.makeV1Container(isStoredInMemoryOnly: true)
    let context = container.mainContext
    let backupID = UUID()
    let photoData = Data([0x53, 0x49, 0x50, 0x50, 0x45, 0x44])
    let flavour = SippedSchemaV1.Tag(
      name: "Citrus", kind: .flavour, caffeineMilligrams: 160)
    let edition = SippedSchemaV1.Tag(name: "Ultra", kind: .edition, completionTotal: 12)
    let special = SippedSchemaV1.Tag(name: "Imported", kind: .special)
    let can = SippedSchemaV1.Can(
      name: "Safety fixture",
      backupID: backupID,
      status: .drank,
      buyAgain: .yes,
      notes: "Before backup",
      story: "Printed story",
      rating: 4.75,
      tasteRating: 4.5,
      canDesignRating: 5,
      chaosRating: 3.5,
      emotionalAttachmentRating: 4,
      photoData: photoData,
      dateAdded: Date(timeIntervalSince1970: 1_690_000_000),
      dateBought: Date(timeIntervalSince1970: 1_695_000_000),
      dateDrank: Date(timeIntervalSince1970: 1_700_000_000),
      customPrice: 2.49,
      customCaffeineMilligrams: 155,
      customTaurineMilligrams: 1_900,
      customSugarGrams: 52,
      customSizeMilliliters: 568,
      isFavourite: true,
      shelfNames: ["Display"],
      contextTags: ["Late shift"],
      occasionTags: ["study"],
      moodTags: ["focused"],
      temperature: .cold,
      size: .ml500,
      flavourTags: [flavour],
      editionTags: [edition],
      specialTags: [special]
    )
    let item = SippedSchemaV1.ExpeditionItem(
      itemID: "fixture-item",
      globalDrinkKey: "monster-energy:safety-fixture",
      canonicalName: "Safety fixture",
      brand: "Monster Energy",
      aliases: ["Fixture"],
      availability: "Current",
      rarity: "Common",
      priority: 5,
      bestStores: ["Fixture shop"],
      itemNotes: "Backup this item",
      originalOrder: 0
    )
    let pack = SippedSchemaV1.ExpeditionPack(
      packID: "fixture-pack",
      packType: .country,
      title: "Fixture expedition",
      countryOrRegion: "United Kingdom",
      lastUpdated: Date(timeIntervalSince1970: 1_700_000_000),
      sourceNotes: "Fixture source",
      isActive: true,
      items: [item]
    )
    let association = SippedSchemaV1.GlobalDrinkAssociation(
      globalDrinkKey: item.globalDrinkKey,
      targetDrinkBackupID: backupID,
      lastKnownDrinkName: can.name,
      source: .manual
    )

    [flavour, edition, special].forEach(context.insert)
    context.insert(can)
    context.insert(pack)
    context.insert(association)
    try context.save()
    return (container, can, backupID, photoData)
  }

  private func makeTemporaryRecoveryDirectory() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v1-recovery-\(UUID().uuidString)", isDirectory: true)
  }

  private func createCollisionFixture(
    storeURL: URL,
    recoveryDirectory: URL
  ) async throws -> V1SafetyBackupResult {
    let container = try SippedStoreConfiguration.makeV1Container(at: storeURL)
    let context = container.mainContext
    let sharedBackupID = UUID()
    let sharedPhotoRevision = UUID()
    let sharedDate = Date(timeIntervalSince1970: 1_690_000_000)
    let upperTag = SippedSchemaV1.Tag(name: "Citrus", kind: .flavour)
    let lowerTag = SippedSchemaV1.Tag(name: "citrus", kind: .flavour)
    let first = SippedSchemaV1.Can(
      name: "Collision",
      backupID: sharedBackupID,
      status: .bought,
      notes: "Same comparator prefix",
      story: "First distinct payload",
      rating: 0,
      photoRevision: sharedPhotoRevision,
      dateAdded: sharedDate,
      flavourTags: [upperTag]
    )
    let second = SippedSchemaV1.Can(
      name: "Collision",
      backupID: sharedBackupID,
      status: .bought,
      notes: "Same comparator prefix",
      story: "Second distinct payload",
      rating: 0,
      photoRevision: sharedPhotoRevision,
      dateAdded: sharedDate,
      flavourTags: [lowerTag]
    )
    context.insert(upperTag)
    context.insert(lowerTag)
    context.insert(first)
    context.insert(second)
    try context.save()

    return try await V1SafetyBackupCoordinator(
      recoveryDirectoryURL: recoveryDirectory,
      creationDate: Date(timeIntervalSince1970: 1_700_000_000)
    ).ensureVerifiedBackup(for: container)
  }

  private func readExport(at url: URL) throws -> CollectionExport {
    let entries = try StoredZipArchive.readEntries(from: Data(contentsOf: url))
    let collectionData = try XCTUnwrap(entries["collection.json"])
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(CollectionExport.self, from: collectionData)
  }
}
