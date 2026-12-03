import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class CloudKitAwareBackupTests: XCTestCase {
  func testV14RoundTripUsesSyncIDWhenBackupIDsAreSharedAcrossDevices() throws {
    let sharedBackupID = UUID()
    let source = Can(
      syncID: UUID(),
      name: "Source device",
      backupID: sharedBackupID,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let localIndependent = Can(
      syncID: UUID(),
      name: "Independent local can",
      backupID: sharedBackupID,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    source.normalizeForStatus()
    let archiveURL = try writeArchive(
      CollectionExporter.makeSnapshot(from: [source], tags: [])
    )
    defer { try? FileManager.default.removeItem(at: archiveURL) }

    let firstAnalysis = try BackupRestorer.analyze(
      at: archiveURL,
      existingCans: [localIndependent]
    )
    XCTAssertEqual(firstAnalysis.newCans.count, 1)
    XCTAssertTrue(firstAnalysis.duplicates.isEmpty)

    let destination = try makeContainer()
    destination.mainContext.insert(localIndependent)
    try destination.mainContext.save()
    _ = try BackupRestorer.restore(
      firstAnalysis,
      replacingIDs: [],
      context: destination.mainContext,
      existingTags: []
    )
    try destination.mainContext.save()
    let restored = try destination.mainContext.fetch(FetchDescriptor<Can>())
    XCTAssertEqual(Set(restored.map(\.syncID)), [source.syncID, localIndependent.syncID])
    XCTAssertEqual(restored.filter { $0.backupID == sharedBackupID }.count, 2)

    // Importing the same device snapshot twice is idempotent and cannot create a third row.
    let secondAnalysis = try BackupRestorer.analyze(
      at: archiveURL,
      existingCans: restored
    )
    XCTAssertEqual(secondAnalysis.exactDuplicateCount, 1)
    XCTAssertTrue(secondAnalysis.newCans.isEmpty)
  }

  func testV14ReplaceDeletesOnlyAbsentRecordsInScopeAndReusesIdentity() throws {
    let incoming = Can(
      syncID: UUID(),
      name: "Backup value",
      backupID: UUID(),
      updatedAt: Date(timeIntervalSince1970: 200),
      revision: 2,
      brandIDRaw: BrandID.redBull.rawValue
    )
    let archiveURL = try writeArchive(
      CollectionExporter.makeSnapshot(from: [incoming], tags: [])
    )
    defer { try? FileManager.default.removeItem(at: archiveURL) }

    let destination = try makeContainer()
    let stale = Can(
      syncID: incoming.syncID,
      name: "Stale device value",
      backupID: incoming.backupID,
      updatedAt: Date(timeIntervalSince1970: 100),
      revision: 1,
      brandIDRaw: BrandID.redBull.rawValue
    )
    let absentFromBackup = Can(
      syncID: UUID(),
      name: "Delete me",
      brandIDRaw: BrandID.redBull.rawValue
    )
    destination.mainContext.insert(stale)
    destination.mainContext.insert(absentFromBackup)
    try destination.mainContext.save()

    let analysis = try BackupRestorer.analyze(
      at: archiveURL,
      existingCans: [stale, absentFromBackup]
    )
    XCTAssertEqual(analysis.duplicates.map(\.id), [incoming.syncID])
    _ = try BackupRestorer.restore(
      analysis,
      replacingIDs: [],
      mode: .replace,
      context: destination.mainContext,
      existingTags: []
    )
    try destination.mainContext.save()

    let records = try destination.mainContext.fetch(FetchDescriptor<Can>())
    XCTAssertEqual(records.count, 1)
    XCTAssertEqual(records[0].syncID, incoming.syncID)
    XCTAssertEqual(records[0].name, "Backup value")
    XCTAssertEqual(records[0].revision, 2)
  }

  func testDestructiveRecoveryCheckpointIsVerifiedAndContainsNoCloudAccountMetadata() throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-issue-153-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let snapshot = CollectionExporter.makeSnapshot(
      from: [Can(name: "Recoverable", brandIDRaw: BrandID.monsterEnergy.rawValue)],
      tags: []
    )

    let result = try SippedBackupRecoveryCheckpoint(
      directoryURL: root,
      now: { Date(timeIntervalSince1970: 1_700_000_000) }
    ).create(snapshot: snapshot)
    let archive = try Data(contentsOf: result.backupURL)
    let entries = try StoredZipArchive.readEntries(from: archive)
    let collection = try XCTUnwrap(entries["collection.json"])
    let text = try XCTUnwrap(String(data: collection, encoding: .utf8))

    XCTAssertFalse(text.localizedCaseInsensitiveContains("accountFingerprint"))
    XCTAssertFalse(text.localizedCaseInsensitiveContains("CloudKitEvent"))
    XCTAssertFalse(text.localizedCaseInsensitiveContains("adoption"))
    XCTAssertEqual(result.sha256.count, 64)
    XCTAssertTrue(FileManager.default.fileExists(atPath: result.backupURL.path))
  }

  func testRecoveryCheckpointRoundTripsWholeFractionalAndCurrentTimestamps() throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-checkpoint-dates-\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let snapshot = CollectionExporter.makeSnapshot(from: [], tags: [])
    for timestamp in [1_700_000_000.0, 1_700_000_000.125, Date.now.timeIntervalSince1970] {
      let service = SippedBackupRecoveryCheckpoint(
        directoryURL: root, now: { Date(timeIntervalSince1970: timestamp) }
      )
      let checkpoint = try service.create(snapshot: snapshot)
      // Use the real ZIP and published manifest so a whole-second test clock cannot mask the
      // production preflight failure again. Publication itself verifies every manifest field.
      XCTAssertEqual(checkpoint.createdAt.timeIntervalSince1970, timestamp.rounded(.down))
      let archive = try Data(contentsOf: checkpoint.backupURL)
      XCTAssertNotNil(try StoredZipArchive.readEntries(from: archive)["collection.json"])
      service.discard(checkpoint)
      XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }
  }

  func testRecoveryCaptureStopsWhenPortablePreferencesCannotBeRead() async throws {
    let defaults = InMemoryUserDefaults()
    defaults.set(Data([0xff]), forKey: BrandDefaultsStore.storageKey)
    do {
      _ = try await CollectionExporter.makeSnapshotResponsively(from: [], tags: [], defaults: defaults)
      XCTFail("A complete recovery snapshot cannot omit unreadable preferences")
    } catch SippedBackupRecoveryCheckpointError.unrestorable { }
    // The original preference bytes must survive the failed preflight.
    XCTAssertEqual(defaults.data(forKey: BrandDefaultsStore.storageKey), Data([0xff]))
  }

  func testRecoveryPreflightRejectsMissingAudioAndOverlappingPhotoRows() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let service = SippedBackupRecoveryCheckpoint(directoryURL: root)
    let can = Can(name: "Original", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let missingAudio = CanVoiceNoteAttachment(syncID: CanVoiceNotePolicy.stableIdentity(canSyncID: can.syncID),
      ownerCanSyncID: can.syncID, audioData: nil, durationMilliseconds: 1_200)
    let photos = [true, false].map { primary in
      CanPhotoAttachment(ownerCanSyncID: can.syncID, photoData: Data([1]), order: 0, isPrimary: primary)
    }
    // Both inputs serialize to ZIP. A copy becomes eligible only if its contents are restorable.
    for (snapshot, expectedReason) in [
      (CollectionExporter.makeSnapshot(from: [can], tags: [], voiceNoteAttachments: [missingAudio]), "no readable audio data"),
      (CollectionExporter.makeSnapshot(from: [can], tags: [], photoAttachments: photos), "invalid ordering")
    ] {
      XCTAssertNoThrow(try CollectionExporter.makeZipData(snapshot: snapshot))
      XCTAssertThrowsError(try service.create(snapshot: snapshot)) { error in
        guard case .unrestorable(let reason) = error as? SippedBackupRecoveryCheckpointError else {
          return XCTFail("Expected a restore-reader failure, got \(error)")
        }
        XCTAssertTrue(reason.contains(expectedReason), reason)
      }
      XCTAssertTrue(try service.savedCheckpoints().isEmpty)
      XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }
  }

  func testCommittedReplaceCanBeRecoveredFromDiskInFreshStoreSession() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = root.appendingPathComponent("collection.store")
    let directory = root.appendingPathComponent("recovery")
    let original = UUID()
    do {
      let container = try SippedStoreConfiguration.makeV10RecoveryContainer(at: store)
      let context = container.mainContext
      let can = Can(syncID: original, name: "Original", brandIDRaw: BrandID.monsterEnergy.rawValue)
      context.insert(can)
      try context.save()
      _ = try SippedBackupRecoveryCheckpoint(directoryURL: directory)
        .create(snapshot: CollectionExporter.makeSnapshot(from: [can], tags: []))
      let replacement = try writeArchive(CollectionExporter.makeSnapshot(from: [], tags: []))
      defer { try? FileManager.default.removeItem(at: replacement) }
      let preview = try BackupRestorer.analyze(at: replacement, existingCans: [can])
      _ = try BackupRestorer.restore(preview, replacingIDs: [], mode: .replace, context: context, existingTags: [])
      try context.save()
    }
    // Reopen the persistent store and discover the ZIP without any URL or state from Settings.
    let container = try SippedStoreConfiguration.makeV10RecoveryContainer(at: store)
    let context = container.mainContext
    XCTAssertTrue(try context.fetch(FetchDescriptor<Can>()).isEmpty)
    let copies = try SippedBackupRecoveryCheckpoint(directoryURL: directory).savedCheckpoints()
    let copy = try XCTUnwrap(copies.first)
    try SippedBackupRecoveryCheckpoint.verifySavedArchive(copy)
    let preview = try BackupRestorer.analyze(at: copy.backupURL, existingCans: [])
    _ = try BackupRestorer.restore(preview, replacingIDs: [], context: context, existingTags: [])
    try context.save()
    XCTAssertEqual(try context.fetch(FetchDescriptor<Can>()).map(\.syncID), [original])
    // A later modification to a published ZIP must be detected before preview or restore.
    try Data([0]).write(to: copy.backupURL)
    XCTAssertThrowsError(try SippedBackupRecoveryCheckpoint.verifySavedArchive(copy))
  }

  func testCancelledRecoveryCheckpointLeavesNoPublishedFiles() async throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-checkpoint-cancel-\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let snapshot = CollectionExporter.makeSnapshot(from: [], tags: [])
    let worker = Task.detached {
      // Cancel inside the worker, before preflight, without relying on scheduler timing.
      withUnsafeCurrentTask { $0?.cancel() }
      return try SippedBackupRecoveryCheckpoint(directoryURL: root).create(snapshot: snapshot)
    }
    do {
      _ = try await worker.value
      XCTFail("Cancelled preflight must not publish a checkpoint")
    } catch is CancellationError {
      XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
  }

  func testV14ExportsPortablePreferencesButOmitsDeviceLocalState() throws {
    // This fixture exercises preference values without creating a persistent test domain.
    let defaults = InMemoryUserDefaults()
    defaults.set("mocha", forKey: SippedAppTheme.storageKey)
    defaults.set("device-only-route", forKey: "lastNavigationRoute")
    defaults.set(true, forKey: AchievementNotificationPreference.normalEnabledKey)
    let preferences = BrandPreferencesDocument(
      brands: [],
      lastOpenedBrandIDRaw: BrandID.redBull.rawValue,
      startupModeRaw: AppStartupMode.lastDestination.rawValue,
      lastNavigationSnapshot: nil
    )
    let snapshot = CollectionExporter.makeSnapshot(
      from: [],
      tags: [],
      selection: .preferencesOnly,
      brandPreferences: preferences,
      fridgeLayout: FridgeLayoutDocument(placements: []),
      appSettings: BackupAppSettings.snapshot(defaults: defaults),
      defaults: defaults
    )
    let archive = try CollectionExporter.makeZipData(snapshot: snapshot)
    let entries = try StoredZipArchive.readEntries(from: archive)
    let collection = try XCTUnwrap(entries["collection.json"])
    let text = try XCTUnwrap(String(data: collection, encoding: .utf8))

    XCTAssertTrue(text.contains(SippedAppTheme.storageKey))
    XCTAssertFalse(text.contains("lastNavigationRoute"))
    XCTAssertFalse(text.contains("lastOpenedBrandIDRaw"))
    XCTAssertFalse(text.contains("startupModeRaw"))
    XCTAssertFalse(text.contains(AchievementNotificationPreference.normalEnabledKey))
    XCTAssertFalse(text.contains("appSettings"))
  }

  func testLegacyV13ZipRemainsReadableButCannotReplace() throws {
    let snapshot = CollectionExporter.makeSnapshot(
      from: [Can(name: "Legacy", brandIDRaw: BrandID.monsterEnergy.rawValue)],
      tags: []
    )
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v13-\(UUID().uuidString).zip")
    defer { try? FileManager.default.removeItem(at: url) }
    try CollectionExporter.makeZipData(snapshot: snapshot, version: 13)
      .write(to: url, options: .atomic)

    let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
    XCTAssertEqual(analysis.export.version, 13)
    XCTAssertThrowsError(
      try BackupRestorer.restore(
        analysis,
        replacingIDs: [],
        mode: .replace,
        context: makeContainer().mainContext,
        existingTags: []
      )
    )
  }

  private func writeArchive(_ snapshot: CollectionExporter.Snapshot) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v14-\(UUID().uuidString).zip")
    try CollectionExporter.makeZipData(snapshot: snapshot).write(to: url, options: .atomic)
    return url
  }

  private func makeContainer() throws -> ModelContainer {
    let schema = Schema([
      Can.self,
      Tag.self,
      ExpeditionPack.self,
      ExpeditionItem.self,
      GlobalDrinkAssociation.self,
    ])
    return try ModelContainer(
      for: schema,
      configurations: [
        ModelConfiguration(
          nil,
          schema: schema,
          isStoredInMemoryOnly: true,
          allowsSave: true,
          groupContainer: .none,
          cloudKitDatabase: .none
        )
      ]
    )
  }
}
