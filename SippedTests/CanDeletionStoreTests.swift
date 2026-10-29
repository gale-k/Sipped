import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class CanDeletionStoreTests: XCTestCase {
  func testGalleryFailureRestoresEverySelectionAfterPartialWorkAndAllowsRetry() throws {
    // Throw after removing attachments, including after an earlier complete drink in bulk flows.
    try assertFailureRollsBack(.gallery)
  }

  func testVoiceNoteFailureRestoresEverySelectionAfterPartialWorkAndAllowsRetry() throws {
    // A voice-note fetch can fail after photos and earlier drinks have already been deleted.
    try assertFailureRollsBack(.voiceNote)
  }

  func testSaveFailureRestoresEverySelectionAndAllowsRetry() throws {
    // The injected saver deliberately does not roll back; the operation must own all cleanup.
    try assertFailureRollsBack(.save)
  }

  func testCancellationRestoresEverySelectionAndAllowsRetry() throws {
    // Cancellation after attachment mutation must obey the same atomicity contract as errors.
    try assertFailureRollsBack(.cancellation)
  }

  func testSingleDeleteCommitsExactGraphAndPreservesOtherDrinks() throws {
    try withFixture { fixture in
      try assertSuccessfulDeletion(.single, fixture: fixture)
    }
  }

  func testBulkDeleteCommitsExactGraphAndPreservesUnselectedDrink() throws {
    try withFixture { fixture in
      try assertSuccessfulDeletion(.bulk, fixture: fixture)
    }
  }

  func testEntireCollectionDeleteRemovesTagsButPreservesDefinitionsAndPreferences() throws {
    try withFixture { fixture in
      try assertSuccessfulDeletion(.entireCollection, fixture: fixture)
    }
  }

  func testDuplicateLegacyBackupIDsDoNotDeleteTheOtherPhysicalRecord() throws {
    try withFixture { fixture in
      fixture.cans[1].backupID = fixture.cans[0].backupID
      try fixture.context.save()

      let events = try CanDeletionStore.delete(.records([fixture.ids[0]]), in: fixture.context)
      let stored = ModelContext(fixture.container)
      XCTAssertEqual(Set(try stored.fetch(FetchDescriptor<Can>()).map(\.syncID)),
                     Set(fixture.ids.dropFirst()))
      XCTAssertEqual(events.count, 1)
      let association = try XCTUnwrap(stored.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        .first { $0.globalDrinkKey == fixture.associationKeys[1] })
      XCTAssertEqual(association.targetCanSyncID, fixture.ids[1])
      XCTAssertFalse(association.requiresResolution)
      XCTAssertEqual(try stored.fetch(FetchDescriptor<CanPhotoAttachment>())
        .filter { $0.ownerCanSyncID == fixture.ids[1] }.count, 1)
    }
  }

  func testAmbiguousSyncIdentityRejectsRecordAndEntireCollectionSelections() throws {
    for mode in [SelectionMode.single, .entireCollection] {
      try withFixture { fixture in
        // CloudKit does not enforce uniqueness, so an ambiguous stable ID must not widen deletion.
        fixture.context.insert(Can(syncID: fixture.ids[0], name: "Conflicting physical record",
                                   brandIDRaw: BrandID.redBull.rawValue))
        try fixture.context.save()
        var invokedDependency = false
        var dependencies = CanDeletionStore.Dependencies()
        dependencies.removeGallery = { _, _ in invokedDependency = true }
        dependencies.save = { _ in invokedDependency = true }
        dependencies.invalidateThumbnail = { _ in invokedDependency = true }

        XCTAssertThrowsError(try CanDeletionStore.delete(mode.selection(fixture.ids),
          in: fixture.context, dependencies: dependencies)) { error in
          guard case CanDeletionStore.DeletionError.ambiguousIdentity = error else {
            return XCTFail("Expected an ambiguous identity error, received \(error)")
          }
        }
        XCTAssertFalse(invokedDependency)
        XCTAssertFalse(fixture.context.hasChanges)
        let stored = ModelContext(fixture.container)
        XCTAssertEqual(try stored.fetchCount(FetchDescriptor<Can>()), 4)
        XCTAssertEqual(try stored.fetchCount(FetchDescriptor<CanPhotoAttachment>()), 3)
        XCTAssertEqual(try stored.fetchCount(FetchDescriptor<CanVoiceNoteAttachment>()), 3)
        XCTAssertTrue(try stored.fetch(FetchDescriptor<PackagingVariantLink>()).allSatisfy(\.isLinked))
        XCTAssertTrue(try stored.fetch(FetchDescriptor<GlobalDrinkAssociation>())
          .allSatisfy { !$0.requiresResolution && $0.targetCan != nil })
      }
    }
  }

  func testMissingAndRepeatedlyDeletedIDsProduceNoActivityOrCacheInvalidation() throws {
    try withFixture { fixture in
      _ = try CanDeletionStore.delete(.records([fixture.ids[0]]), in: fixture.context)
      let before = try SippedV4VerificationSnapshot.capture(from: fixture.container)
      var invalidated: [PersistentIdentifier] = []
      var dependencies = CanDeletionStore.Dependencies()
      dependencies.invalidateThumbnail = { invalidated.append($0) }

      let events = try CanDeletionStore.delete(.records([fixture.ids[0], UUID()]),
        in: fixture.context, dependencies: dependencies)

      XCTAssertTrue(events.isEmpty)
      XCTAssertTrue(invalidated.isEmpty)
      XCTAssertEqual(try SippedV4VerificationSnapshot.capture(from: fixture.container), before)
    }
  }

  func testDuplicateRequestedIDsProduceOneDeletionAndOneEvent() throws {
    try withFixture { fixture in
      var invalidated: [PersistentIdentifier] = []
      var dependencies = CanDeletionStore.Dependencies()
      dependencies.invalidateThumbnail = { invalidated.append($0) }

      let events = try CanDeletionStore.delete(
        .records([fixture.ids[0], fixture.ids[0], UUID()]), in: fixture.context,
        dependencies: dependencies)

      XCTAssertEqual(events.count, 1)
      XCTAssertEqual(invalidated, [fixture.persistentIDs[0]])
      XCTAssertEqual(try ModelContext(fixture.container).fetchCount(FetchDescriptor<Can>()), 2)
    }
  }

  func testDeletionUsesLatestCommittedRecordForActivity() throws {
    try withFixture { fixture in
      // The view still holds the old graph while another context saves a remote-like update.
      let writer = ModelContext(fixture.container)
      writer.autosaveEnabled = false
      let latest = try XCTUnwrap(writer.fetch(FetchDescriptor<Can>())
        .first { $0.syncID == fixture.ids[0] })
      latest.name = "Name committed by another device"
      latest.status = .bought
      try writer.save()

      let events = try CanDeletionStore.delete(.records([fixture.ids[0]]), in: fixture.context)

      XCTAssertEqual(events.count, 1)
      XCTAssertEqual(events.first?.drinkNameSnapshot, "Name committed by another device")
      XCTAssertEqual(events.first?.statusRaw, CanStatus.bought.rawValue)
    }
  }

  func testDeletionIncludesAttachmentsCommittedAfterTheObservedGraphWasLoaded() throws {
    try withFixture { fixture in
      let writer = ModelContext(fixture.container)
      writer.autosaveEnabled = false
      writer.insert(CanPhotoAttachment(ownerCanSyncID: fixture.ids[0],
        photoData: Data("new remote photo".utf8), order: 1, isPrimary: false))
      try writer.save()

      _ = try CanDeletionStore.delete(.records([fixture.ids[0]]), in: fixture.context)

      let remaining = try ModelContext(fixture.container).fetch(FetchDescriptor<CanPhotoAttachment>())
      XCTAssertFalse(remaining.contains { $0.ownerCanSyncID == fixture.ids[0] })
      XCTAssertEqual(remaining.count, 2)
    }
  }

  func testAlreadyRemotelyDeletedRecordDoesNotPublishAnActivityEvent() throws {
    try withFixture { fixture in
      let writer = ModelContext(fixture.container)
      writer.autosaveEnabled = false
      _ = try CanDeletionStore.delete(.records([fixture.ids[0]]), in: writer)
      var invalidated: [PersistentIdentifier] = []
      var dependencies = CanDeletionStore.Dependencies()
      dependencies.invalidateThumbnail = { invalidated.append($0) }

      let events = try CanDeletionStore.delete(.records([fixture.ids[0]]),
        in: fixture.context, dependencies: dependencies)

      XCTAssertTrue(events.isEmpty)
      XCTAssertTrue(invalidated.isEmpty)
      XCTAssertEqual(try ModelContext(fixture.container).fetchCount(FetchDescriptor<Can>()), 2)
    }
  }

  func testPendingUnrelatedEditIsRejectedWithoutRollingBackUserWork() throws {
    for mode in SelectionMode.allCases {
      try withFixture { fixture in
        // Rejecting a dirty observed context protects a different form's unsaved edit.
        let untouchedID = fixture.ids[2]
        fixture.cans[2].notes = "Unrelated unsaved note"
        var invokedDependency = false
        var dependencies = CanDeletionStore.Dependencies()
        dependencies.removeGallery = { _, _ in invokedDependency = true }
        dependencies.save = { _ in invokedDependency = true }
        dependencies.invalidateThumbnail = { _ in invokedDependency = true }

        XCTAssertThrowsError(try CanDeletionStore.delete(mode.selection(fixture.ids),
          in: fixture.context, dependencies: dependencies)) { error in
          guard case CanDeletionStore.DeletionError.unsavedChanges = error else {
            return XCTFail("Expected an unsaved changes error, received \(error)")
          }
        }

        XCTAssertFalse(invokedDependency)
        XCTAssertTrue(fixture.context.hasChanges)
        XCTAssertEqual(fixture.cans[2].notes, "Unrelated unsaved note")
        try fixture.context.save()
        let reopened = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: fixture.storeURL)
        let stored = try reopened.mainContext.fetch(FetchDescriptor<Can>())
        XCTAssertEqual(stored.count, 3)
        XCTAssertEqual(stored.first { $0.syncID == untouchedID }?.notes, "Unrelated unsaved note")
        XCTAssertEqual(try reopened.mainContext.fetchCount(FetchDescriptor<CanPhotoAttachment>()), 3)
        XCTAssertEqual(try reopened.mainContext.fetchCount(FetchDescriptor<CanVoiceNoteAttachment>()), 3)
      }
    }
  }

  // A persisted V10 graph exercises physical records, inverse relationships, external attachment
  // bytes and scalar ownership together; each test owns and removes its complete SQLite directory.
  private struct Fixture {
    let container: ModelContainer
    let context: ModelContext
    let storeURL: URL
    let cans: [Can]
    let ids: [UUID]
    let persistentIDs: [PersistentIdentifier]
    let associationKeys: [String]
  }

  private enum SelectionMode: CaseIterable, Equatable {
    case single, bulk, entireCollection

    func selection(_ ids: [UUID]) -> CanDeletionStore.Selection {
      switch self {
      case .single: .records([ids[0]])
      case .bulk: .records(Array(ids.prefix(2)))
      case .entireCollection: .entireCollection
      }
    }

    func selectedIDs(_ ids: [UUID]) -> Set<UUID> {
      switch self {
      case .single: Set(ids.prefix(1))
      case .bulk: Set(ids.prefix(2))
      case .entireCollection: Set(ids)
      }
    }
  }

  private enum FailureStage: Equatable { case gallery, voiceNote, save, cancellation }
  private enum InjectedFailure: Error { case attachmentFetch, save }

  private func assertFailureRollsBack(_ stage: FailureStage) throws {
    for mode in SelectionMode.allCases {
      try withFixture { fixture in
        let before = try SippedV4VerificationSnapshot.capture(from: fixture.container)
        let failAt = mode == .single ? 1 : 2
        var galleryCalls = 0
        var voiceCalls = 0
        var saveCalls = 0
        var invalidated: [PersistentIdentifier] = []
        var dependencies = CanDeletionStore.Dependencies()
        dependencies.removeGallery = { id, context in
          XCTAssertFalse(context.autosaveEnabled)
          XCTAssertFalse(context === fixture.context)
          try CanPhotoGalleryStore.removeGallery(for: id, in: context)
          galleryCalls += 1
          if stage == .gallery && galleryCalls == failAt { throw InjectedFailure.attachmentFetch }
          if stage == .cancellation && galleryCalls == failAt { throw CancellationError() }
        }
        dependencies.removeVoiceNotes = { id, context in
          try CanVoiceNoteStore.removeRows(for: id, in: context)
          voiceCalls += 1
          if stage == .voiceNote && voiceCalls == failAt { throw InjectedFailure.attachmentFetch }
        }
        dependencies.save = { context in
          saveCalls += 1
          XCTAssertTrue(context.hasChanges)
          throw InjectedFailure.save
        }
        dependencies.invalidateThumbnail = { invalidated.append($0) }

        XCTAssertThrowsError(try CanDeletionStore.delete(mode.selection(fixture.ids),
          in: fixture.context, dependencies: dependencies)) { error in
          if stage == .cancellation {
            XCTAssertTrue(error is CancellationError)
          } else {
            XCTAssertTrue(error is InjectedFailure)
          }
        }

        XCTAssertEqual(galleryCalls, stage == .save ? mode.selectedIDs(fixture.ids).count : failAt)
        XCTAssertEqual(saveCalls, stage == .save ? 1 : 0)
        XCTAssertTrue(invalidated.isEmpty, "Cache changes are a post-commit side effect")
        XCTAssertFalse(fixture.context.hasChanges)
        XCTAssertEqual(try SippedV4VerificationSnapshot.capture(from: fixture.container), before)
        XCTAssertEqual(try fixture.context.fetchCount(FetchDescriptor<Can>()), 3)
        XCTAssertEqual(fixture.cans.map(\.name), ["Drink 0", "Drink 1", "Drink 2"])
        XCTAssertTrue(fixture.cans.allSatisfy { $0.flavourTags.count == 1 })
        XCTAssertTrue(try fixture.context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
          .allSatisfy { !$0.requiresResolution && $0.targetCan != nil })

        // The original defect surfaced on a later save. Commit an unrelated preference and open
        // another container to prove no pending deletions or broken attachments can leak into it.
        let preference = try XCTUnwrap(fixture.context.fetch(
          FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()).first)
        preference.displayName = "Saved after failed deletion"
        try fixture.context.save()
        let reopened = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: fixture.storeURL)
        try assertCollectionGraphUnchanged(before, in: reopened)
        XCTAssertEqual(try reopened.mainContext.fetch(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>())
          .first?.displayName, "Saved after failed deletion")

        // A recoverable error must permit the identical request to succeed without reopening UI.
        try assertSuccessfulDeletion(mode, fixture: fixture)
      }
    }
  }

  private func assertSuccessfulDeletion(_ mode: SelectionMode, fixture: Fixture) throws {
    let selectedIDs = mode.selectedIDs(fixture.ids)
    let expectedRemainingIDs = Set(fixture.ids).subtracting(selectedIDs)
    let expectedDeletedPersistentIDs = Set(zip(fixture.ids, fixture.persistentIDs)
      .filter { selectedIDs.contains($0.0) }.map(\.1))
    let before = try SippedV4VerificationSnapshot.capture(from: fixture.container)
    var invalidated: [PersistentIdentifier] = []
    var didSave = false
    var dependencies = CanDeletionStore.Dependencies()
    dependencies.save = { context in
      XCTAssertFalse(context.autosaveEnabled)
      XCTAssertFalse(context === fixture.context)
      XCTAssertTrue(invalidated.isEmpty)
      try context.saveWithRollback()
      didSave = true
    }
    dependencies.invalidateThumbnail = { id in
      XCTAssertTrue(didSave, "Thumbnails must remain available until the complete graph commits")
      invalidated.append(id)
    }

    let events = try CanDeletionStore.delete(mode.selection(fixture.ids),
      in: fixture.context, dependencies: dependencies)

    XCTAssertTrue(didSave)
    XCTAssertEqual(events.count, selectedIDs.count)
    XCTAssertTrue(events.allSatisfy { $0.kind == .deleted })
    XCTAssertEqual(Set(events.map(\.drinkNameSnapshot)),
      Set(fixture.ids.enumerated().filter { selectedIDs.contains($0.element) }.map { "Drink \($0.offset)" }))
    XCTAssertEqual(Set(invalidated), expectedDeletedPersistentIDs)
    XCTAssertEqual(invalidated.count, selectedIDs.count)
    XCTAssertFalse(fixture.context.hasChanges)

    // Reopening checks committed bytes and relationships independently from the observed graph.
    let reopened = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: fixture.storeURL)
    let stored = reopened.mainContext
    let cans = try stored.fetch(FetchDescriptor<Can>())
    XCTAssertEqual(Set(cans.map(\.syncID)), expectedRemainingIDs)
    XCTAssertEqual(Set(try stored.fetch(FetchDescriptor<CanPhotoAttachment>()).map(\.ownerCanSyncID)),
      expectedRemainingIDs)
    XCTAssertEqual(Set(try stored.fetch(FetchDescriptor<CanVoiceNoteAttachment>()).map(\.ownerCanSyncID)),
      expectedRemainingIDs)
    XCTAssertEqual(try stored.fetchCount(FetchDescriptor<Tag>()), mode == .entireCollection ? 0 : 1)
    XCTAssertTrue(cans.allSatisfy { $0.flavourTags.count == 1 })

    let links = try stored.fetch(FetchDescriptor<PackagingVariantLink>())
    XCTAssertEqual(links.count, fixture.ids.count, "Unassignments remain durable sync tombstones")
    for link in links {
      let wasDeleted = selectedIDs.contains(link.canSyncID)
      XCTAssertEqual(link.isLinked, !wasDeleted)
      XCTAssertFalse(link.requiresResolution)
      XCTAssertEqual(link.revision, wasDeleted ? 1 : 0)
    }
    let associations = try stored.fetch(FetchDescriptor<GlobalDrinkAssociation>())
    XCTAssertEqual(associations.count, fixture.ids.count)
    for (index, key) in fixture.associationKeys.enumerated() {
      let association = try XCTUnwrap(associations.first { $0.globalDrinkKey == key })
      let wasDeleted = selectedIDs.contains(fixture.ids[index])
      XCTAssertEqual(association.requiresResolution, wasDeleted)
      XCTAssertEqual(association.lastKnownDrinkName, "Drink \(index)")
      XCTAssertEqual(association.targetCanSyncID, wasDeleted ? nil : fixture.ids[index])
      if wasDeleted {
        XCTAssertNil(association.targetDrinkBackupID)
        XCTAssertNil(association.targetCan)
      } else {
        XCTAssertEqual(association.targetCan?.syncID, fixture.ids[index])
      }
    }

    let after = try SippedV4VerificationSnapshot.capture(from: reopened)
    XCTAssertEqual(try stored.fetchCount(FetchDescriptor<DrinkFamily>()), 1)
    XCTAssertEqual(try stored.fetchCount(FetchDescriptor<PackagingVariant>()), 1)
    XCTAssertEqual(after.portableHash, before.portableHash)
    XCTAssertEqual(after.smartShelfHash, before.smartShelfHash)
  }

  private func assertCollectionGraphUnchanged(_ before: SippedV4VerificationSnapshot,
                                            in container: ModelContainer) throws {
    let after = try SippedV4VerificationSnapshot.capture(from: container)
    // Portable preferences intentionally changed in the independent save; all collection content,
    // relationship and external-media hashes must still be byte-identical to the pre-error graph.
    XCTAssertEqual(after.counts, before.counts)
    XCTAssertEqual(after.identityHash, before.identityHash)
    XCTAssertEqual(after.payloadHash, before.payloadHash)
    XCTAssertEqual(after.relationshipHash, before.relationshipHash)
    XCTAssertEqual(after.photoHash, before.photoHash)
    XCTAssertEqual(after.packagingHash, before.packagingHash)
    XCTAssertEqual(after.photoAttachmentHash, before.photoAttachmentHash)
    XCTAssertEqual(after.voiceNoteHash, before.voiceNoteHash)
    XCTAssertEqual(after.smartShelfHash, before.smartShelfHash)
  }

  private func withFixture(_ body: (Fixture) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-deletion-store-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let storeURL = directory.appendingPathComponent("store.sqlite")
    let container = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: storeURL)
    let context = container.mainContext
    context.autosaveEnabled = false
    let brand = BrandID.redBull.rawValue
    let tag = Tag(name: "Shared flavour", kind: .flavour, brandIDRaw: brand)
    let familyID = DrinkFamilyID.user(UUID()).rawValue
    let family = DrinkFamily(familyIDRaw: familyID, brandIDRaw: brand, displayName: "Family")
    let variant = PackagingVariant(familyIDRaw: familyID, brandIDRaw: brand, displayLabel: "Original")
    context.insert(tag)
    context.insert(family)
    context.insert(variant)
    // Portable rows require their deterministic sync identity just like production preferences.
    context.insert(SippedSchemaV4.PortableBrandPreference(
      syncID: SippedPortablePreferenceIdentity.brand(brand), brandIDRaw: brand, isEnabled: true,
                                           isVisibleInFridge: true, displayName: "Original preference"))
    let shelfID = UUID()
    let definition = SmartShelfDefinition(id: shelfID, name: "Saved recipe", order: 0,
      criteriaData: try SmartShelfCriteria(scope: .brand(.redBull), query: "Drink").encoded())
    context.insert(SmartShelfMutation(SmartShelfMutationValue(shelfID: shelfID, generation: 0,
      definitionData: try definition.encoded())))
    var cans: [Can] = []
    var keys: [String] = []
    for index in 0..<3 {
      let bytes = Data(repeating: UInt8(index + 1), count: 128 * 1_024)
      let can = Can(name: "Drink \(index)", brandIDRaw: brand, notes: "Note \(index)",
                    photoData: bytes, flavourTags: [tag])
      context.insert(can)
      context.insert(CanPhotoAttachment(ownerCanSyncID: can.syncID,
        photoData: bytes, order: 0, isPrimary: true))
      // Deletion preserves/removes opaque persisted bytes; playback validation belongs to the
      // voice-note tests and need not encode audio for every transaction failure combination.
      context.insert(CanVoiceNoteAttachment(syncID: CanVoiceNotePolicy.stableIdentity(canSyncID: can.syncID),
        ownerCanSyncID: can.syncID, audioData: bytes, durationMilliseconds: 1_000))
      context.insert(PackagingVariantLink(canSyncID: can.syncID, variantID: variant.syncID,
        familyIDRaw: familyID, brandIDRaw: brand, isLinked: true, requiresResolution: false))
      let key = "red-bull:deletion-fixture-\(index)"
      context.insert(GlobalDrinkAssociation(globalDrinkKey: key, brandIDRaw: brand,
        lastKnownDrinkName: can.name, source: .manual, requiresResolution: false, targetCan: can))
      cans.append(can)
      keys.append(key)
    }
    try context.save()
    let fixture = Fixture(container: container, context: context, storeURL: storeURL,
      cans: cans, ids: cans.map(\.syncID), persistentIDs: cans.map(\.persistentModelID),
      associationKeys: keys)
    try body(fixture)
  }
}
