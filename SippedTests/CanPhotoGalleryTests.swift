import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class CanPhotoGalleryTests: XCTestCase {
  func testV8SchemaAddsCloudKitSafePhotoAttachment() throws {
    let schema = SippedStoreConfiguration.v8Schema
    XCTAssertEqual(schema.version, Schema.Version(8, 0, 0))
    XCTAssertEqual(
      Set(schema.entities.map(\.name)),
      Set(SippedStoreConfiguration.v7Schema.entities.map(\.name)).union(["PhotoAttachment"])
    )

    let entity = try XCTUnwrap(schema.entitiesByName["PhotoAttachment"])
    XCTAssertTrue(entity.relationships.isEmpty)
    for attribute in entity.attributes where !attribute.isOptional {
      XCTAssertNotNil(attribute.defaultValue, "\(attribute.name) needs a CloudKit-safe default")
    }
    XCTAssertNotNil(entity.attributes.first(where: { $0.name == "photoData" }))
  }

  func testV7MigrationAdoptsLegacyPhotoByteIdenticallyOnce() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v8-photo-migration-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let storeURL = directory.appendingPathComponent("store.sqlite")
    let canSyncID = UUID()
    let bytes = Data("legacy-photo".utf8)

    do {
      let v7 = try SippedStoreConfiguration.makeV7LocalApplicationContainer(at: storeURL)
      v7.mainContext.insert(Can(
        syncID: canSyncID,
        name: "Legacy",
        brandIDRaw: BrandID.redBull.rawValue,
        photoData: bytes
      ))
      try v7.mainContext.save()
    }

    let v8 = try SippedStoreConfiguration.makeV8LocalApplicationContainer(at: storeURL)
    XCTAssertEqual(try CanPhotoGalleryStore.adoptLegacyPhotos(in: v8.mainContext), 1)
    XCTAssertEqual(try CanPhotoGalleryStore.adoptLegacyPhotos(in: v8.mainContext), 0)
    let photos = try v8.mainContext.fetch(FetchDescriptor<CanPhotoAttachment>())
    XCTAssertEqual(photos.count, 1)
    XCTAssertEqual(photos[0].syncID, CanPhotoGalleryStore.legacyIdentity(canSyncID: canSyncID))
    XCTAssertEqual(Data(photos[0].photoData), bytes)
    XCTAssertTrue(photos[0].isPrimary)
    XCTAssertEqual(photos[0].order, 0)
  }

  func testBackgroundLaunchVerificationDetectsAttachmentBytesWithoutRevisionChange() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let can = Can(name: "Launch gallery")
    container.mainContext.insert(can)
    try CanPhotoGalleryStore.replaceGallery(for: can, with: [
      CanPhotoDraft(data: Data(repeating: 0x41, count: 128 * 1024), isPrimary: true),
      CanPhotoDraft(data: Data(repeating: 0x42, count: 128 * 1024))
    ], in: container.mainContext)
    try container.mainContext.save()
    let before = try await SippedV4VerificationSnapshot.captureForLaunch(from: container)
    XCTAssertEqual(before, try SippedV4VerificationSnapshot.capture(from: container))
    let secondary = try XCTUnwrap(container.mainContext.fetch(
      FetchDescriptor<CanPhotoAttachment>()).first { !$0.isPrimary })
    // A remote asset update must be detected even when no metadata revision was advanced.
    secondary.photoData = Data(repeating: 0x43, count: 128 * 1024)
    try container.mainContext.save()
    let after = try await SippedV4VerificationSnapshot.captureForLaunch(from: container)
    XCTAssertNotEqual(before.photoAttachmentHash, after.photoAttachmentHash)
    XCTAssertEqual(before.photoHash, after.photoHash)
    XCTAssertEqual(after, try SippedV4VerificationSnapshot.capture(from: container))
  }

  func testGallerySaveNormalisesOrderPrimaryAndLegacyCache() throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let context = container.mainContext
    let can = Can(name: "Gallery", brandIDRaw: BrandID.monsterEnergy.rawValue)
    context.insert(can)
    let first = CanPhotoDraft(data: Data("one".utf8))
    let second = CanPhotoDraft(data: Data("two".utf8), isPrimary: true)
    let third = CanPhotoDraft(data: Data("three".utf8))

    try CanPhotoGalleryStore.replaceGallery(for: can, with: [first, second, third], in: context)
    try context.save()
    let stored = try CanPhotoGalleryStore.photos(for: can.syncID, in: context)
    XCTAssertEqual(stored.map(\.id), [first.id, second.id, third.id])
    XCTAssertEqual(stored.map(\.isPrimary), [false, true, false])
    XCTAssertEqual(can.photoData, second.data)
    XCTAssertEqual(can.photoRevision, second.revision)

    var replacement = second
    replacement.data = Data("two-replaced".utf8)
    replacement.revision = UUID()
    try CanPhotoGalleryStore.replaceGallery(
      for: can,
      with: [first, replacement, third],
      in: context
    )
    try context.save()
    let replaced = try CanPhotoGalleryStore.photos(for: can.syncID, in: context)
    XCTAssertEqual(replaced[1].id, second.id)
    XCTAssertEqual(replaced[1].data, replacement.data)
    XCTAssertTrue(replaced[1].isPrimary)
    XCTAssertEqual(can.photoRevision, replaced[1].revision)

    try CanPhotoGalleryStore.replaceGallery(for: can, with: [third, first], in: context)
    try context.save()
    let reduced = try CanPhotoGalleryStore.photos(for: can.syncID, in: context)
    XCTAssertEqual(reduced.map(\.id), [third.id, first.id])
    XCTAssertEqual(reduced.map(\.isPrimary), [true, false])
    XCTAssertEqual(can.photoData, third.data)
  }

  func testLegacyAdoptionReadsOnlyOwnersWithoutAttachments() throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let context = container.mainContext
    let adopted = Can(name: "Adopted", photoData: Data("already adopted".utf8))
    let legacy = Can(name: "Arrived from older app", photoData: Data("legacy".utf8))
    let empty = Can(name: "No photo")
    for can in [adopted, legacy, empty] { context.insert(can) }
    try CanPhotoGalleryStore.replaceGallery(
      for: adopted,
      with: [CanPhotoDraft(data: Data("gallery".utf8), isPrimary: true)],
      in: context
    )
    try context.save()

    // Recording actual payload requests proves repeated adoption skips media, not just inserts.
    var reads: [UUID] = []
    let reader: (Can) -> Data? = { can in
      reads.append(can.syncID)
      return can.photoData
    }
    XCTAssertEqual(try CanPhotoGalleryStore.adoptLegacyPhotos(in: context, readLegacyPhoto: reader), 1)
    XCTAssertEqual(Set(reads), Set([legacy.syncID, empty.syncID]))
    reads.removeAll()
    XCTAssertEqual(try CanPhotoGalleryStore.adoptLegacyPhotos(in: context, readLegacyPhoto: reader), 0)
    XCTAssertEqual(reads, [empty.syncID])
    let photos = try CanPhotoGalleryStore.photos(for: legacy.syncID, in: context)
    XCTAssertEqual(photos.map(\.data), [Data("legacy".utf8)])
    XCTAssertEqual(photos.first?.id, CanPhotoGalleryStore.legacyIdentity(canSyncID: legacy.syncID))
  }

  func testGalleryMergeKeepsIndependentAdditionsAndSurfacesOrderPrimaryConflicts() {
    let first = CanPhotoDraft(id: UUID(), revision: UUID(), data: Data("one".utf8), isPrimary: true)
    let second = CanPhotoDraft(id: UUID(), revision: UUID(), data: Data("two".utf8))
    let localAddition = CanPhotoDraft(id: UUID(), data: Data("local".utf8))
    let remoteAddition = CanPhotoDraft(id: UUID(), data: Data("remote".utf8))

    let merged = CanPhotoGalleryMerge.evaluate(
      base: [first, second],
      draft: [first, second, localAddition],
      current: [first, second, remoteAddition]
    )
    XCTAssertTrue(merged.conflictingChanges.isEmpty)
    XCTAssertEqual(Set(merged.photos.map(\.id)), Set([first.id, second.id, localAddition.id, remoteAddition.id]))

    let third = CanPhotoDraft(id: UUID(), data: Data("three".utf8))
    let orderConflict = CanPhotoGalleryMerge.evaluate(
      base: [first, second, third],
      draft: [second, first, third],
      current: [first, third, second]
    )
    XCTAssertFalse(orderConflict.conflictingChanges.isEmpty)
  }

  func testConcurrentAdditionsOverCapacityRequireReviewWithoutDroppingPhotos() {
    let base = (0..<7).map { index in
      CanPhotoDraft(data: Data([UInt8(index)]), isPrimary: index == 0)
    }
    let local = CanPhotoDraft(data: Data([7]))
    let remote = CanPhotoDraft(data: Data([8]))
    let current = base + [remote]
    let result = CanPhotoGalleryMerge.evaluate(base: base, draft: base + [local], current: current)

    // The form rejects a conflicting result before replacing attachments. Keep the remote value
    // byte-for-byte and leave the caller's local draft available rather than silently truncating it.
    XCTAssertFalse(result.conflictingChanges.isEmpty)
    XCTAssertEqual(result.photos, current)
  }

  func testConcurrentRemovalFreesCapacityForIndependentAdditions() {
    let base = (0..<7).map { index in
      CanPhotoDraft(data: Data([UInt8(index)]), isPrimary: index == 0)
    }
    let local = CanPhotoDraft(data: Data([7]))
    let remote = CanPhotoDraft(data: Data([8]))
    let result = CanPhotoGalleryMerge.evaluate(
      base: base, draft: Array(base.dropLast()) + [local], current: base + [remote]
    )

    XCTAssertTrue(result.conflictingChanges.isEmpty)
    XCTAssertEqual(result.photos.count, 8)
    XCTAssertEqual(Set(result.photos.map(\.id)), Set(base.dropLast().map(\.id) + [local.id, remote.id]))
    XCTAssertEqual(result.photos.first(where: \.isPrimary)?.id, base[0].id)
  }

  func testViewerPrefetchIsBoundedToSelectedAndAdjacentPhotos() {
    XCTAssertEqual(CanPhotoViewerGalleryPlanner.adjacentIndices(selectedIndex: 0, count: 8), [0, 1])
    XCTAssertEqual(CanPhotoViewerGalleryPlanner.adjacentIndices(selectedIndex: 4, count: 8), [3, 4, 5])
    XCTAssertEqual(CanPhotoViewerGalleryPlanner.adjacentIndices(selectedIndex: 7, count: 8), [6, 7])
    XCTAssertEqual(CanPhotoViewerGalleryPlanner.adjacentIndices(selectedIndex: 0, count: 0), [])
  }

  func testGalleryMetadataAndLazyPayloadRejectStaleRevisions() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let can = Can(name: "Eight photos")
    container.mainContext.insert(can)
    let drafts = (0..<8).map { index in
      CanPhotoDraft(data: Data(repeating: UInt8(index), count: 128 * 1024), isPrimary: index == 4)
    }
    try CanPhotoGalleryStore.replaceGallery(for: can, with: drafts, in: container.mainContext)
    try container.mainContext.save()
    let metadata = try CanPhotoGalleryStore.metadata(for: can.syncID, in: container.mainContext)
    XCTAssertEqual(metadata.map(\.id), drafts.map(\.id))
    XCTAssertEqual(metadata.map(\.isPrimary), drafts.map(\.isPrimary))
    // The worker resolves one requested identity, including a primary in the middle of the gallery.
    let selected = try await CanPhotoGalleryStore.photoData(for: metadata[4], ownerID: can.syncID, container: container)
    XCTAssertEqual(selected, drafts[4].data)
    let wrongOwner = try await CanPhotoGalleryStore.photoData(for: metadata[4], ownerID: UUID(), container: container)
    XCTAssertNil(wrongOwner)
    let rows = try container.mainContext.fetch(FetchDescriptor<CanPhotoAttachment>())
    let changed = try XCTUnwrap(rows.first { $0.syncID == metadata[4].id })
    changed.photoData = Data("replacement".utf8)
    changed.recordMutation()
    try container.mainContext.save()
    let stale = try await CanPhotoGalleryStore.photoData(for: metadata[4], ownerID: can.syncID, container: container)
    XCTAssertNil(stale, "A new photo must never populate an old viewer cache key")
    container.mainContext.delete(try XCTUnwrap(rows.first { $0.syncID == metadata[0].id }))
    try container.mainContext.save()
    let deleted = try await CanPhotoGalleryStore.photoData(for: metadata[0], ownerID: can.syncID, container: container)
    XCTAssertNil(deleted)
  }

  func testPhotoAdoptionPreservesUnrelatedDestinationGalleries() throws {
    let source = try SippedStoreConfiguration.makeV8TestContainer()
    let sourceCan = Can(name: "Local", brandIDRaw: BrandID.redBull.rawValue)
    source.mainContext.insert(sourceCan)
    try CanPhotoGalleryStore.replaceGallery(
      for: sourceCan,
      with: [CanPhotoDraft(data: Data("local-photo".utf8), isPrimary: true)],
      in: source.mainContext
    )
    try source.mainContext.save()
    let snapshot = try XCTUnwrap(SippedV8PhotoAdoptionSnapshot.capture(from: source))

    let destination = try SippedStoreConfiguration.makeV8TestContainer()
    let destinationOwner = Can(
      syncID: sourceCan.syncID,
      name: sourceCan.name,
      brandIDRaw: sourceCan.brandIDRaw
    )
    let cloudOnlyCan = Can(name: "Cloud only", brandIDRaw: BrandID.monsterEnergy.rawValue)
    destination.mainContext.insert(destinationOwner)
    destination.mainContext.insert(cloudOnlyCan)
    try CanPhotoGalleryStore.replaceGallery(
      for: cloudOnlyCan,
      with: [CanPhotoDraft(data: Data("cloud-photo".utf8), isPrimary: true)],
      in: destination.mainContext
    )
    try destination.mainContext.save()

    try snapshot.copy(to: destination)
    let stored = try destination.mainContext.fetch(FetchDescriptor<CanPhotoAttachment>())
    XCTAssertEqual(stored.count, 2)
    XCTAssertEqual(Set(stored.map(\.ownerCanSyncID)), Set([sourceCan.syncID, cloudOnlyCan.syncID]))
  }

  func testV17BackupRoundTripsGalleryAndV16RemainsSinglePhotoReadable() throws {
    let source = try SippedStoreConfiguration.makeV8TestContainer()
    let sourceContext = source.mainContext
    let can = Can(name: "Backup gallery", brandIDRaw: BrandID.redBull.rawValue)
    sourceContext.insert(can)
    let drafts = [
      CanPhotoDraft(data: Data("primary".utf8), isPrimary: true),
      CanPhotoDraft(data: Data("detail".utf8)),
    ]
    try CanPhotoGalleryStore.replaceGallery(for: can, with: drafts, in: sourceContext)
    try sourceContext.save()
    let attachments = try sourceContext.fetch(FetchDescriptor<CanPhotoAttachment>())
    let snapshot = CollectionExporter.makeSnapshot(
      from: [can],
      tags: [],
      photoAttachments: attachments
    )

    let v17URL = try writeArchive(snapshot: snapshot, version: 17)
    let v16URL = try writeArchive(snapshot: snapshot, version: 16)
    defer {
      try? FileManager.default.removeItem(at: v17URL)
      try? FileManager.default.removeItem(at: v16URL)
    }

    let exactAnalysis = try BackupRestorer.analyze(
      at: v17URL,
      existingCans: [can],
      existingPhotoAttachments: attachments
    )
    XCTAssertEqual(exactAnalysis.exactDuplicateCount, 1)
    XCTAssertTrue(exactAnalysis.duplicates.isEmpty)

    let v17Destination = try SippedStoreConfiguration.makeV8TestContainer()
    let v17Analysis = try BackupRestorer.analyze(at: v17URL, existingCans: [])
    _ = try BackupRestorer.restore(
      v17Analysis,
      replacingIDs: [],
      context: v17Destination.mainContext,
      existingTags: []
    )
    let restoredCan = try XCTUnwrap(v17Destination.mainContext.fetch(FetchDescriptor<Can>()).first)
    let restoredPhotos = try CanPhotoGalleryStore.photos(
      for: restoredCan.syncID,
      in: v17Destination.mainContext
    )
    XCTAssertEqual(restoredPhotos.map(\.data), drafts.map(\.data))
    XCTAssertEqual(restoredPhotos.map(\.isPrimary), [true, false])

    let v16Destination = try SippedStoreConfiguration.makeV8TestContainer()
    let v16Analysis = try BackupRestorer.analyze(at: v16URL, existingCans: [])
    _ = try BackupRestorer.restore(
      v16Analysis,
      replacingIDs: [],
      context: v16Destination.mainContext,
      existingTags: []
    )
    XCTAssertEqual(
      try v16Destination.mainContext.fetch(FetchDescriptor<CanPhotoAttachment>()).map(\.photoData),
      [drafts[0].data]
    )
  }

  func testBackgroundRestoreRejectsPhotoAttachmentChangedAfterPreview() async throws {
    let container = try SippedStoreConfiguration.makeV9TestContainer()
    let context = container.mainContext
    let existing = Can(name: "Before", brandIDRaw: BrandID.redBull.rawValue)
    context.insert(existing)
    try CanPhotoGalleryStore.replaceGallery(
      for: existing,
      with: [CanPhotoDraft(data: Data("original-photo".utf8), isPrimary: true)],
      in: context
    )
    try context.save()
    let attachments = try context.fetch(FetchDescriptor<CanPhotoAttachment>())

    let incoming = Can(
      syncID: existing.syncID,
      name: "Incoming",
      backupID: existing.backupID,
      createdAt: existing.createdAt,
      updatedAt: existing.updatedAt,
      revision: existing.revision,
      brandIDRaw: existing.brandIDRaw,
      photoRevision: existing.photoRevision,
    )
    let snapshot = CollectionExporter.makeSnapshot(
      from: [incoming],
      tags: [],
      photoAttachments: attachments
    )
    let archiveURL = try writeArchive(snapshot: snapshot, version: 18)
    defer { try? FileManager.default.removeItem(at: archiveURL) }
    let analysis = try BackupRestorer.analyze(
      at: archiveURL,
      existingCans: [existing],
      existingPhotoAttachments: attachments
    )
    let plan = try analysis.makeCommitPlan(
      replacingIDs: Set(analysis.duplicates.map(\.id)),
      replacingExpeditionPackIDs: [],
      mode: .merge
    )

    // Simulate a delayed external asset update after the preview. The private restore context must
    // include attachment rows in its durable fingerprint and reject the now-stale replacement.
    let externalContext = ModelContext(container)
    let changedPhoto = try XCTUnwrap(
      externalContext.fetch(FetchDescriptor<CanPhotoAttachment>()).first
    )
    changedPhoto.photoData = Data("changed-after-preview".utf8)
    changedPhoto.recordMutation()
    try externalContext.save()

    do {
      _ = try await BackupRestorer.commitInBackground(plan, container: container)
      XCTFail("A stale photo attachment must invalidate the background restore plan.")
    } catch BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis {
      // Reopening the archive rebuilds the preview against the latest external attachment bytes.
    }
  }

  private func writeArchive(
    snapshot: CollectionExporter.Snapshot,
    version: Int
  ) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-photo-gallery-\(version)-\(UUID().uuidString).zip")
    try CollectionExporter.makeZipData(snapshot: snapshot, version: version).write(
      to: url,
      options: .atomic
    )
    return url
  }
}
