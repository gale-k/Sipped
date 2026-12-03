import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class BrandDataMutationCoordinatorTests: XCTestCase {
  private struct Fixture {
    let root: URL
    let container: ModelContainer
    let controller: BrandPreferencesController
    let canID: UUID
    let familyID: DrinkFamilyID
    let variantID: UUID

    func apply(
      _ operation: BrandDataMutationCoordinator.Operation,
      save: (ModelContext) throws -> Void = { try $0.saveWithRollback() }
    ) throws {
      let source = controller.document
      var draft = source
      draft.removeBrand(.monsterEnergy)
      try BrandDataMutationCoordinator.apply(
        operation, sourceID: .monsterEnergy, preferencesDraft: draft,
        expectedPreferences: source, controller: controller, container: container, save: save
      )
    }
  }

  private func makeFixture(catalogue: Bool = false) throws -> Fixture {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-brand-mutation-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let container = try SippedStoreConfiguration.makeV9LocalApplicationContainer(
      at: root.appendingPathComponent("store.sqlite")
    )
    let context = container.mainContext
    context.autosaveEnabled = false
    let preferences = BrandPreferencesDocument.legacySeedDocument()
    let preferenceStore = BrandPreferencesFileStore(directoryURL: root)
    try preferenceStore.save(preferences)
    let controller = BrandPreferencesController(document: preferences, store: preferenceStore)
    // Exercise moves/deletes with the same managed brand write target used by the running app.
    try SippedV4PortablePreferencesCopy.stageBrandChanges(
      from: .newInstallDocument(), to: controller.document, in: context
    )
    controller.portablePreferencesContainer = container
    let can = Can(name: "Moved drink", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let other = Can(name: "Destination drink", brandIDRaw: BrandID.redBull.rawValue)
    let flavour = Tag(name: "Citrus", kind: .flavour, brandIDRaw: can.brandIDRaw)
    let special = Tag(name: "Global", kind: .special)
    context.insert(can)
    context.insert(other)
    context.insert(flavour)
    context.insert(special)
    can.flavourTags = [flavour]
    can.specialTags = [special]
    let familyID: DrinkFamilyID = catalogue
      ? .catalogue(brandID: .monsterEnergy, catalogueDrinkID: "fixture") : .user(UUID())
    let family = try PackagingVariantStore.createFamily(
      id: familyID, brandID: .monsterEnergy, catalogueDrinkID: catalogue ? "fixture" : nil,
      displayName: can.name, sharedValues: DrinkFamilySharedValues(can: can), context: context
    )
    family.sharedStory = "Shared printed story"
    let variant = PackagingVariant(
      familyIDRaw: familyID.rawValue, brandIDRaw: can.brandIDRaw, displayLabel: "Original"
    )
    let archived = PackagingVariant(
      familyIDRaw: familyID.rawValue, brandIDRaw: can.brandIDRaw, displayLabel: "Archived",
      isArchived: true
    )
    context.insert(variant)
    context.insert(archived)
    try PackagingVariantStore.assign(can: can, to: variant, family: family, links: [], context: context)
    try CanPhotoGalleryStore.replaceGallery(
      for: can, with: [CanPhotoDraft(data: Data("photo-fixture".utf8), isPrimary: true)], in: context
    )
    context.insert(CanVoiceNoteAttachment(
      syncID: CanVoiceNotePolicy.stableIdentity(canSyncID: can.syncID), ownerCanSyncID: can.syncID,
      audioData: Data("audio-fixture".utf8), durationMilliseconds: 1000
    ))
    try context.save()
    return Fixture(root: root, container: container, controller: controller, canID: can.syncID,
                   familyID: familyID, variantID: variant.syncID)
  }

  func testMovePreservesWholePackagingGraphAttachmentsAndBackupIdentity() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    try fixture.apply(.move(to: .redBull))
    let context = ModelContext(fixture.container)
    let cans = try context.fetch(FetchDescriptor<Can>())
    let moved = try XCTUnwrap(cans.first { $0.syncID == fixture.canID })
    let families = try context.fetch(FetchDescriptor<DrinkFamily>())
    let variants = try context.fetch(FetchDescriptor<PackagingVariant>())
    let links = try context.fetch(FetchDescriptor<PackagingVariantLink>())

    XCTAssertEqual(cans.count, 2)
    XCTAssertTrue(cans.allSatisfy { $0.resolvedBrandID == .redBull })
    XCTAssertEqual(families.map(\.familyID), [fixture.familyID])
    XCTAssertEqual(families[0].sharedStory, "Shared printed story")
    XCTAssertEqual(moved.flavourTags.map(\.name), ["Citrus"])
    XCTAssertEqual(moved.flavourTags.first?.resolvedBrandID, .redBull)
    XCTAssertNil(moved.specialTags.first?.brandIDRaw)
    XCTAssertTrue(variants.allSatisfy { $0.resolvedBrandID == .redBull })
    XCTAssertTrue(variants.contains { $0.displayLabel == "Archived" && $0.isArchived })
    XCTAssertEqual(PackagingVariantStore.resolve(can: moved, families: families, variants: variants, links: links),
                   .resolved(try XCTUnwrap(variants.first { $0.syncID == fixture.variantID }).presentation))
    let photos = try context.fetch(FetchDescriptor<CanPhotoAttachment>())
    let notes = try context.fetch(FetchDescriptor<CanVoiceNoteAttachment>())
    XCTAssertEqual(photos.map(\.ownerCanSyncID), [fixture.canID])
    XCTAssertEqual(photos.first?.photoData, Data("photo-fixture".utf8))
    XCTAssertEqual(notes.map(\.ownerCanSyncID), [fixture.canID])
    XCTAssertEqual(notes.first?.audioData, Data("audio-fixture".utf8))
    let backup = CollectionExporter.packagingBackup(
      families: families, variants: variants, links: links, scopedCans: cans, selection: .completeApp
    )
    XCTAssertNoThrow(try PackagingVariantBackupValidator.validate(
      backup, canIdentities: cans.map { ($0.syncID, $0.brandIDRaw) }
    ))
    XCTAssertNil(fixture.controller.document.preference(for: .monsterEnergy))
    XCTAssertEqual(try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ).map(\.brandIDRaw), [BrandID.redBull.rawValue])
    try PackagingVariantStore.reconcile(in: context)
    XCTAssertTrue(links[0].isLinked)
  }

  func testConflictingEditionRequiresRenameBeforeMoveBackupAndReconciliation() async throws {
    let source = try SippedStoreConfiguration.makeV10TestContainer()
    let context = source.mainContext
    let preferences = BrandPreferencesDocument.legacySeedDocument()
    let controller = BrandPreferencesController(document: preferences)
    let from = BrandID.monsterEnergy
    let to = BrandID.redBull
    let movedTag = Tag(name: "Original", kind: .edition, brandIDRaw: from.rawValue,
                       caffeineMilligrams: 85, taurineMilligrams: 900, sugarGrams: 0)
    let otherTag = Tag(name: "original", kind: .edition, brandIDRaw: to.rawValue,
                       caffeineMilligrams: 145, taurineMilligrams: 1_600, sugarGrams: 30)
    let moved = Can(name: "Moved", brandIDRaw: from.rawValue)
    let other = Can(name: "Existing", brandIDRaw: to.rawValue)
    for tag in [movedTag, otherTag] { context.insert(tag) }
    for can in [moved, other] { context.insert(can) }
    moved.editionTags = [movedTag]
    other.editionTags = [otherTag]
    try context.save()

    let originalDocument = controller.document
    var draft = originalDocument
    draft.removeBrand(from)
    func move() throws {
      try BrandDataMutationCoordinator.apply(
        .move(to: to), sourceID: from, preferencesDraft: draft,
        expectedPreferences: originalDocument, controller: controller, container: source
      )
    }
    // Case differences must not bypass the identity used by CloudKit and backup restore.
    XCTAssertThrowsError(try move()) { error in
      guard case .some(.conflictingEditionTag("Original")) = error as? BrandDataMutationCoordinator.MutationError else {
        return XCTFail("Expected a conflicting Edition tag, got \(error)")
      }
    }
    XCTAssertEqual(controller.document, originalDocument)
    XCTAssertEqual(moved.resolvedBrandID, from)
    XCTAssertEqual(movedTag.resolvedBrandID, from)
    XCTAssertEqual(other.resolvedBrandID, to)
    XCTAssertEqual(other.caffeineMilligrams, 145)

    // Rename one tag, as prompted by the move error, then verify both paths that used to collapse it.
    movedTag.name = "Original Monster"
    try context.save()
    try move()
    XCTAssertNil(controller.document.preference(for: from))
    XCTAssertEqual(try SippedV4Reconciler.reconcile(in: source, scope: .completeGraph).mergedTags, 0)
    let readContext = ModelContext(source)
    let movedCans = try readContext.fetch(FetchDescriptor<Can>())
    let movedTags = try readContext.fetch(FetchDescriptor<Tag>())
    let expectedCaffeine = [moved.syncID: 85, other.syncID: 145]
    let expectedTaurine = [moved.syncID: 900, other.syncID: 1_600]
    let expectedSugar = [moved.syncID: 0, other.syncID: 30]
    let expectedTags = [moved.syncID: movedTag.syncID, other.syncID: otherTag.syncID]
    func assertPreserved(_ cans: [Can]) {
      XCTAssertEqual(cans.count, 2)
      for can in cans {
        XCTAssertEqual(can.resolvedBrandID, to)
        XCTAssertEqual(can.editionTags.first?.syncID, expectedTags[can.syncID])
        XCTAssertEqual(can.caffeineMilligrams, expectedCaffeine[can.syncID])
        XCTAssertEqual(can.taurineMilligrams, expectedTaurine[can.syncID])
        XCTAssertEqual(can.sugarGrams, expectedSugar[can.syncID])
      }
    }
    assertPreserved(movedCans)

    let snapshot = CollectionExporter.makeSnapshot(from: movedCans, tags: movedTags, selection: .selectedBrand(to))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("sipped-edition-move-\(UUID()).zip")
    defer { try? FileManager.default.removeItem(at: url) }
    try CollectionExporter.makeZipData(snapshot: snapshot).write(to: url, options: .atomic)
    let restored = try SippedStoreConfiguration.makeV10TestContainer()
    let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
    let plan = try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .merge)
    _ = try await BackupRestorer.commitInBackground(plan, container: restored)
    XCTAssertEqual(try SippedV4Reconciler.reconcile(in: restored, scope: .completeGraph).mergedTags, 0)
    assertPreserved(try ModelContext(restored).fetch(FetchDescriptor<Can>()))
  }

  func testSuccessfulMoveRefreshesAlreadyObservedMainContextRecords() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let context = fixture.container.mainContext
    let can = try XCTUnwrap(context.fetch(FetchDescriptor<Can>()).first { $0.syncID == fixture.canID })
    let family = try XCTUnwrap(context.fetch(FetchDescriptor<DrinkFamily>()).first)
    let variant = try XCTUnwrap(context.fetch(FetchDescriptor<PackagingVariant>()).first)
    let link = try XCTUnwrap(context.fetch(FetchDescriptor<PackagingVariantLink>()).first)
    try fixture.apply(.move(to: .redBull))
    try BrandDataMutationCoordinator.refreshObservedModels(in: context)
    // Assert the retained objects themselves, not replacements fetched from a fresh context.
    XCTAssertEqual(can.resolvedBrandID, .redBull)
    XCTAssertEqual(can.flavourTags.first?.resolvedBrandID, .redBull)
    XCTAssertEqual(family.brandIDRaw, BrandID.redBull.rawValue)
    XCTAssertEqual(variant.brandIDRaw, BrandID.redBull.rawValue)
    XCTAssertEqual(link.brandIDRaw, BrandID.redBull.rawValue)
    XCTAssertTrue(link.isLinked)
  }

  func testMovePreservesCleanupTombstoneOrdering() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let context = fixture.container.mainContext
    let winner = try XCTUnwrap(context.fetch(FetchDescriptor<PackagingVariant>()).first {
      $0.syncID == fixture.variantID
    })
    winner.revision = 2
    winner.updatedAt = Date(timeIntervalSince1970: 200)
    let loser = PackagingVariant(
      syncID: winner.syncID, familyIDRaw: winner.familyIDRaw, brandIDRaw: winner.brandIDRaw,
      displayLabel: winner.displayLabel, isTombstoned: true,
      updatedAt: Date(timeIntervalSince1970: 100), revision: 2
    )
    context.insert(loser)
    try context.save()
    try fixture.apply(.move(to: .redBull))
    let movedContext = ModelContext(fixture.container)
    try PackagingVariantStore.reconcile(in: movedContext)
    let variants = try movedContext.fetch(FetchDescriptor<PackagingVariant>())
    XCTAssertFalse(try XCTUnwrap(PackagingVariantStore.canonicalVariant(id: fixture.variantID, variants: variants)).isTombstoned)
    XCTAssertTrue(try movedContext.fetch(FetchDescriptor<PackagingVariantLink>())[0].isLinked)
  }

  func testDeleteRemovesOwnedMediaAndRetainsPackagingDeletionIntent() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    try fixture.apply(.delete(allowsDeletingData: true))
    let context = ModelContext(fixture.container)
    XCTAssertEqual(try context.fetch(FetchDescriptor<Can>()).map(\.name), ["Destination drink"])
    XCTAssertEqual(try context.fetch(FetchDescriptor<Tag>()).map(\.name), ["Global"])
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<CanPhotoAttachment>()), 0)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<CanVoiceNoteAttachment>()), 0)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<DrinkFamily>()), 1)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<PackagingVariant>()), 2)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<PackagingVariantLink>()), 1)
    XCTAssertTrue(try context.fetch(FetchDescriptor<DrinkFamily>()).allSatisfy(\.isTombstoned))
    XCTAssertTrue(try context.fetch(FetchDescriptor<PackagingVariant>()).allSatisfy(\.isTombstoned))
    XCTAssertTrue(try context.fetch(FetchDescriptor<PackagingVariantLink>()).allSatisfy { !$0.isLinked })
    try PackagingVariantStore.reconcile(in: context)
    XCTAssertTrue(try context.fetch(FetchDescriptor<PackagingVariant>()).allSatisfy(\.isTombstoned))
  }

  func testCatalogueMoveAndNewlyNonemptyDeletionFailBeforeAnyMutation() throws {
    let fixture = try makeFixture(catalogue: true)
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let before = fixture.controller.document
    XCTAssertThrowsError(try fixture.apply(.move(to: .redBull)))
    XCTAssertThrowsError(try fixture.apply(.delete(allowsDeletingData: false)))
    XCTAssertEqual(fixture.controller.document, before)
    let context = ModelContext(fixture.container)
    XCTAssertEqual(try context.fetch(FetchDescriptor<DrinkFamily>()).first?.brandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertTrue(try context.fetch(FetchDescriptor<PackagingVariantLink>())[0].isLinked)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<Can>()), 2)
  }

  func testMoveRejectsUnreconciledDuplicatesAndNewerDeletionBeforeMutating() throws {
    for newerDeletion in [false, true] {
      let fixture = try makeFixture()
      defer { try? FileManager.default.removeItem(at: fixture.root) }
      let context = fixture.container.mainContext
      let original = try XCTUnwrap(context.fetch(FetchDescriptor<PackagingVariant>()).first {
        $0.syncID == fixture.variantID
      })
      original.revision = 2
      original.updatedAt = Date(timeIntervalSince1970: 200)
      original.isTombstoned = newerDeletion
      let duplicate = PackagingVariant(
        syncID: original.syncID, familyIDRaw: original.familyIDRaw, brandIDRaw: original.brandIDRaw,
        displayLabel: original.displayLabel, updatedAt: Date(timeIntervalSince1970: 100),
        revision: newerDeletion ? 1 : 2
      )
      context.insert(duplicate)
      // A deleted variant may have no live assignments. The definition-level preflight must
      // still prevent a delayed older live row from acquiring a newer clock through a brand move.
      for link in try context.fetch(FetchDescriptor<PackagingVariantLink>()) { link.isLinked = false }
      try context.save()
      let before = fixture.controller.document
      XCTAssertThrowsError(try fixture.apply(.move(to: .redBull)))
      XCTAssertEqual(fixture.controller.document, before)
      let fresh = ModelContext(fixture.container)
      XCTAssertTrue(try fresh.fetch(FetchDescriptor<PackagingVariant>()).allSatisfy {
        $0.brandIDRaw == BrandID.monsterEnergy.rawValue
      })
    }
  }

  func testSaveFailureRollsBackPreferencesAndEveryStagedEntity() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let before = fixture.controller.document
    // Fail after preference publication but before SwiftData's one save. Neither a subsequent
    // action nor autosave may persist this rejected brand move or deletion.
    for operation: BrandDataMutationCoordinator.Operation in [.move(to: .redBull), .delete(allowsDeletingData: true)] {
      XCTAssertThrowsError(try fixture.apply(operation, save: { _ in throw CocoaError(.fileWriteUnknown) }))
      XCTAssertEqual(fixture.controller.document, before)
      XCTAssertEqual(try BrandPreferencesFileStore(directoryURL: fixture.root).load(), before)
      let context = ModelContext(fixture.container)
      XCTAssertEqual(try context.fetch(FetchDescriptor<DrinkFamily>()).first?.brandIDRaw, BrandID.monsterEnergy.rawValue)
      XCTAssertFalse(try context.fetch(FetchDescriptor<DrinkFamily>())[0].isTombstoned)
      XCTAssertTrue(try context.fetch(FetchDescriptor<PackagingVariantLink>())[0].isLinked)
      XCTAssertEqual(try context.fetchCount(FetchDescriptor<Can>()), 2)
      XCTAssertEqual(try context.fetchCount(FetchDescriptor<CanPhotoAttachment>()), 1)
      XCTAssertEqual(Set(try context.fetch(
        FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
      ).map(\.brandIDRaw)), Set(before.brands.map(\.brandIDRaw)))
    }
  }
}
