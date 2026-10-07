import SwiftData
import XCTest
@testable import Sipped

// These fixtures use the production V10 local configuration and real ZIP reader/writer.
// Reconciliation below models imported records; it is not evidence of CloudKit transport.
@MainActor final class BarcodePersistenceTests: XCTestCase {
  private var root: URL!
  private let brand = BrandID.redBull
  private var preferences: BrandPreferencesDocument {
    BrandPreferencesDocument(brands: [
      BrandPreference(brandIDRaw: brand.rawValue, isEnabled: true,
        isVisibleInFridge: true, logicalOrder: 0)
    ])
  }

  override func setUpWithError() throws {
    // A hosted macOS test inherits the app sandbox; its own temporary directory is writable.
    // Build products and result bundles are still isolated under /private/tmp by xcodebuild.
    root = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-302-store-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    // Remove this test's store, WAL and archive together, including failed assertions.
    if let root { try FileManager.default.removeItem(at: root) }
  }

  func testAcceptedCreateAndEditSurviveFreshContextAndDurableReopen() async throws {
    let url = root.appendingPathComponent("saved.store")
    let code = try SavedBarcodeLookupPolicy.barcode("01234565", symbology: .upce)
    var identity: UUID!
    let originals = ["  legacy-Code!  ", "0012345678904"]
    do {
      let container = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: url)
      let context = container.mainContext
      context.autosaveEnabled = false
      let can = Can(name: "Reviewed", brandIDRaw: brand.rawValue,
        manuallyStoredBarcodes: originals, status: .bought,
        notes: "Keep personal facts", customCaffeineMilligrams: 0,
        customSizeMilliliters: 250)
      identity = can.syncID
      context.insert(can)
      try context.saveWithRollback()
      let session = SippedCanEditSession(can: can)
      var draft = session.baseValues
      draft.manuallyStoredBarcodes = BarcodeAssociationPolicy.appending(code, to: originals)
      draft.customSugarGrams = 26
      try apply(draft, session: session, to: can)
      try context.saveWithRollback()
      let fresh = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<Can>()).first)
      XCTAssertEqual(fresh.manuallyStoredBarcodes, originals + [code.digits, code.canonicalGTIN14!])
      XCTAssertEqual(fresh.customSugarGrams, 26)
    }
    let reopened = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: url)
    let can = try XCTUnwrap(reopened.mainContext.fetch(FetchDescriptor<Can>()).first)
    XCTAssertEqual(can.syncID, identity)
    XCTAssertEqual(can.customCaffeineMilligrams, 0)
    XCTAssertNil(can.customTaurineMilligrams)
    XCTAssertEqual(can.customSizeMilliliters, 250)
    XCTAssertEqual(can.notes, "Keep personal facts")
    let matches = try await lookup(code, in: reopened)
    XCTAssertEqual(matches.compactMap { $0.entry.record?.syncID }, [identity!])
    let differentFormat = try await lookup(
      SavedBarcodeLookupPolicy.barcode("01234565", symbology: .ean8), in: reopened)
    XCTAssertTrue(differentFormat.isEmpty)
    XCTAssertFalse(reopened.mainContext.hasChanges)
  }

  func testCurrentZipRoundTripKeepsSharedCodeAndBackupIDOwnersDistinct() async throws {
    let originals = ["  012345678905  ", "old-Code!", "0012345678904"]
    let shared = UUID()
    let sourceURL = root.appendingPathComponent("source.store")
    var ids: Set<UUID> = []
    let archive: URL
    do {
      let source = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: sourceURL)
      let first = Can(name: "Same product", backupID: shared, brandIDRaw: brand.rawValue,
        manuallyStoredBarcodes: originals, status: .bought,
        customCaffeineMilligrams: 0, customSugarGrams: 26, customSizeMilliliters: 250)
      let second = Can(name: "Same product", backupID: shared, brandIDRaw: brand.rawValue,
        manuallyStoredBarcodes: ["0012345678905"], status: .drank,
        customCaffeineMilligrams: 160, customSizeMilliliters: 500)
      // Match ordinary editor Save: status defaults are normalised before creating the ZIP.
      first.normalizeForStatus(); second.normalizeForStatus()
      source.mainContext.insert(first); source.mainContext.insert(second)
      try source.mainContext.saveWithRollback()
      ids = [first.syncID, second.syncID]
      archive = try writeArchive([first, second])
    }
    let destinationURL = root.appendingPathComponent("restored.store")
    do {
      let destination = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: destinationURL)
      let analysis = try BackupRestorer.analyze(at: archive, existingCans: [])
      _ = try BackupRestorer.restore(analysis, replacingIDs: [],
        context: destination.mainContext, existingTags: [])
      try destination.mainContext.saveWithRollback()
    }
    let reopened = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: destinationURL)
    let cans = try reopened.mainContext.fetch(FetchDescriptor<Can>())
    XCTAssertEqual(cans.count, 2)
    XCTAssertEqual(Set(cans.map(\.syncID)), ids)
    XCTAssertEqual(Set(cans.map(\.backupID)), [shared])
    let first = try XCTUnwrap(cans.first { $0.customSizeMilliliters == 250 })
    XCTAssertEqual(first.manuallyStoredBarcodes, originals)
    XCTAssertEqual(first.customCaffeineMilligrams, 0)
    XCTAssertEqual(first.customSugarGrams, 26)
    XCTAssertNil(first.customTaurineMilligrams)
    for value in ["012345678905", "0012345678905", "00012345678905"] {
      let matches = try await lookup(SavedBarcodeLookupPolicy.barcode(value), in: reopened)
      XCTAssertEqual(Set(matches.compactMap { $0.entry.record?.syncID }), ids)
    }
    let repeated = try BackupRestorer.analyze(at: archive, existingCans: cans)
    XCTAssertTrue(repeated.newCans.isEmpty)
    XCTAssertEqual(repeated.exactDuplicateCount, 2)
    _ = try BackupRestorer.restore(repeated, replacingIDs: [],
      context: reopened.mainContext, existingTags: [])
    try reopened.mainContext.saveWithRollback()
    XCTAssertEqual(try ModelContext(reopened).fetchCount(FetchDescriptor<Can>()), 2)
    XCTAssertEqual(first.manuallyStoredBarcodes, originals)
  }

  func testEverySupportedZipVersionPreservesNilEmptyZeroAndLegacyStrings() throws {
    // Unique legacy backup IDs avoid inventing identity when restoring v13. From v14 onward,
    // sync identities are portable; v13 intentionally creates them on the destination.
    let values = [
      Can(name: "Unset", brandIDRaw: brand.rawValue, manuallyStoredBarcodes: nil, status: .bought),
      Can(name: "Empty and zero", brandIDRaw: brand.rawValue, manuallyStoredBarcodes: [], status: .bought,
        customCaffeineMilligrams: 0, customTaurineMilligrams: 0, customSugarGrams: 0),
      Can(name: "Legacy", brandIDRaw: brand.rawValue,
        manuallyStoredBarcodes: ["  old-Code!  ", "01234565", "0012345678904", " 012345678905 "],
        status: .bought, customCaffeineMilligrams: 80, customSugarGrams: 26,
        customSizeMilliliters: 250)
    ]
    for version in 13...CollectionExporter.currentVersion {
      let archive = try writeArchive(values, version: version)
      let destination = try SippedStoreConfiguration.makeV10LocalApplicationContainer(
        at: root.appendingPathComponent("v\(version).store"))
      let analysis = try BackupRestorer.analyze(at: archive, existingCans: [])
      _ = try BackupRestorer.restore(analysis, replacingIDs: [],
        context: destination.mainContext, existingTags: [])
      try destination.mainContext.saveWithRollback()
      let restored = try ModelContext(destination).fetch(FetchDescriptor<Can>())
      XCTAssertEqual(restored.count, values.count, "v\(version)")
      for original in values {
        let can = try XCTUnwrap(restored.first { $0.backupID == original.backupID })
        XCTAssertEqual(can.manuallyStoredBarcodes, original.manuallyStoredBarcodes, "v\(version)")
        XCTAssertEqual(can.customCaffeineMilligrams, original.customCaffeineMilligrams)
        XCTAssertEqual(can.customTaurineMilligrams, original.customTaurineMilligrams)
        XCTAssertEqual(can.customSugarGrams, original.customSugarGrams)
        XCTAssertEqual(can.customSizeMilliliters, original.customSizeMilliliters)
        if version >= 14 { XCTAssertEqual(can.syncID, original.syncID) }
      }
    }
  }

  func testDeletedAssociationUsesDeletionReviewButReplacementAndDuplicateStillFail() throws {
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    let can = Can(name: "Selected", brandIDRaw: brand.rawValue)
    container.mainContext.insert(can); try container.mainContext.saveWithRollback()
    let target = try XCTUnwrap(SavedBarcodeLiveRecords.fetch(in: container.mainContext).first)
    let guardValue = BarcodeAssociationTarget(record: target.snapshot)
    let session = SippedCanEditSession(can: can)
    let syncID = can.syncID
    let backupID = can.backupID
    container.mainContext.delete(can); try container.mainContext.saveWithRollback()
    let missing = try SavedBarcodeLiveRecords.fetch(in: container.mainContext)
    // Reproduces the former mismatch: selection must throw for deletion, while Save must
    // reach the existing deletion review rather than stopping at a generic identity alert.
    XCTAssertThrowsError(try guardValue.validate(current: missing, preferences: preferences))
    XCTAssertNoThrow(try guardValue.validateForSave(current: missing, preferences: preferences))
    XCTAssertEqual(session.evaluate(currentRevision: nil, currentValues: nil,
      draftValues: session.baseValues), .deleted)
    let replacement = Can(syncID: syncID, name: "Replacement", backupID: backupID, brandIDRaw: brand.rawValue)
    container.mainContext.insert(replacement); try container.mainContext.saveWithRollback()
    XCTAssertThrowsError(try guardValue.validateForSave(
      current: SavedBarcodeLiveRecords.fetch(in: container.mainContext), preferences: preferences))
    let liveTarget = BarcodeAssociationTarget(record:
      try XCTUnwrap(SavedBarcodeLiveRecords.fetch(in: container.mainContext).first).snapshot)
    container.mainContext.insert(Can(syncID: syncID, name: "Duplicate", brandIDRaw: brand.rawValue))
    try container.mainContext.saveWithRollback()
    XCTAssertThrowsError(try liveTarget.validateForSave(
      current: SavedBarcodeLiveRecords.fetch(in: container.mainContext), preferences: preferences))
  }

  func testOverlappingBarcodeAndNutritionEditsRequireReviewAndKeepRemoteUnchangedFields() throws {
    let can = Can(name: "Selected", brandIDRaw: brand.rawValue, manuallyStoredBarcodes: ["old-code"],
      notes: "Base", customCaffeineMilligrams: 100, customSizeMilliliters: 500)
    let session = SippedCanEditSession(can: can)
    var draft = session.baseValues
    draft.manuallyStoredBarcodes = ["old-code", "5901234123457"]
    draft.customCaffeineMilligrams = 80
    draft.customSizeMilliliters = 250
    can.manuallyStoredBarcodes = ["remote-code"]
    can.customCaffeineMilligrams = 160
    can.customSizeMilliliters = 330
    can.notes = "Remote note"; can.recordMutation()
    let merge = try evaluated(draft, session: session, can: can)
    XCTAssertEqual(Set(merge.conflictingFields), [.manuallyStoredBarcodes, .customCaffeine, .customSize])
    XCTAssertEqual(can.manuallyStoredBarcodes, ["remote-code"]) // Review/cancel has no mutation.
    XCTAssertEqual(merge.remoteValues.customCaffeineMilligrams, 160)
    let patch = SippedCanEditPatch(baseValues: session.baseValues, draftValues: draft,
      resolvedValues: merge.valuesKeepingMine, currentValues: merge.remoteValues)
    patch.apply(to: can, tagsBySyncID: [:])
    XCTAssertEqual(can.manuallyStoredBarcodes, draft.manuallyStoredBarcodes)
    XCTAssertEqual(can.customCaffeineMilligrams, 80)
    XCTAssertEqual(can.customSizeMilliliters, 250)
    XCTAssertEqual(can.notes, "Remote note")
  }

  func testNonoverlappingImportedEditAndCancelledDraftPreservePersistedValues() throws {
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    let can = Can(name: "Selected", brandIDRaw: brand.rawValue, manuallyStoredBarcodes: nil)
    container.mainContext.insert(can); try container.mainContext.saveWithRollback()
    let session = SippedCanEditSession(can: can)
    var draft = session.baseValues
    draft.manuallyStoredBarcodes = ["5901234123457"]
    draft.customCaffeineMilligrams = 0
    XCTAssertFalse(container.mainContext.hasChanges) // Accepted/abandoned detached values.
    XCTAssertNil(can.manuallyStoredBarcodes); XCTAssertNil(can.customCaffeineMilligrams)
    can.name = "Remote renamed"; can.notes = "Remote note"; can.recordMutation()
    try container.mainContext.saveWithRollback()
    try apply(draft, session: session, to: can)
    try container.mainContext.saveWithRollback()
    let saved = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<Can>()).first)
    XCTAssertEqual(saved.name, "Remote renamed"); XCTAssertEqual(saved.notes, "Remote note")
    XCTAssertEqual(saved.manuallyStoredBarcodes, draft.manuallyStoredBarcodes)
    XCTAssertEqual(saved.customCaffeineMilligrams, 0)
  }

  func testImportedRepresentationsReconcileBySyncIdentityOnly() throws {
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    let shared = UUID()
    let first = Can(name: "Same product", backupID: shared, brandIDRaw: brand.rawValue,
      manuallyStoredBarcodes: ["012345678905"], customCaffeineMilligrams: 100)
    let imported = Can(syncID: first.syncID, name: "Same product", backupID: shared,
      revision: first.revision + 1, brandIDRaw: brand.rawValue,
      manuallyStoredBarcodes: ["012345678905", "5901234123457"], customCaffeineMilligrams: 0,
      customSugarGrams: 26, customSizeMilliliters: 250)
    let second = Can(name: "Same product", backupID: shared, brandIDRaw: brand.rawValue,
      manuallyStoredBarcodes: ["0012345678905"], customCaffeineMilligrams: 160)
    for can in [first, imported, second] { container.mainContext.insert(can) }
    try container.mainContext.saveWithRollback()
    XCTAssertEqual(try SippedV4Reconciler.reconcile(in: container, scope: .hydrating).mergedCans, 0)
    XCTAssertEqual(try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph).mergedCans, 1)
    let saved = try ModelContext(container).fetch(FetchDescriptor<Can>())
    XCTAssertEqual(saved.count, 2)
    XCTAssertEqual(Set(saved.map(\.syncID)), [first.syncID, second.syncID])
    let winner = try XCTUnwrap(saved.first { $0.syncID == imported.syncID })
    XCTAssertEqual(winner.manuallyStoredBarcodes, imported.manuallyStoredBarcodes)
    XCTAssertEqual(winner.customCaffeineMilligrams, 0)
    XCTAssertEqual(winner.customSugarGrams, 26)
    XCTAssertEqual(winner.customSizeMilliliters, 250)
  }

  func testManagedStoreCopyPreservesAcceptedValuesAndIndependentIdentities() throws {
    let source = try SippedStoreConfiguration.makeV10TestContainer()
    let shared = UUID()
    let first = Can(name: "Same product", backupID: shared, brandIDRaw: brand.rawValue,
      manuallyStoredBarcodes: [" 012345678905 ", "old-code"], customCaffeineMilligrams: 0,
      customSugarGrams: 26, customSizeMilliliters: 250)
    let second = Can(name: "Same product", backupID: shared, brandIDRaw: brand.rawValue,
      manuallyStoredBarcodes: [], customCaffeineMilligrams: nil)
    source.mainContext.insert(first); source.mainContext.insert(second)
    try source.mainContext.saveWithRollback()
    // Use the same content capture/copy used by managed cloud-to-local recovery. No live
    // account or transport participates, and two cans remain distinct despite shared facts.
    let content = try SippedV4VerificationSnapshot.contentSnapshot(from: source)
    let destination = try SippedStoreConfiguration.makeV10TestContainer()
    _ = try SippedV3ToV4Copy.copy(content, to: destination)
    let copied = try ModelContext(destination).fetch(FetchDescriptor<Can>())
    XCTAssertEqual(copied.count, 2)
    XCTAssertEqual(Set(copied.map(\.syncID)), [first.syncID, second.syncID])
    for original in [first, second] {
      let can = try XCTUnwrap(copied.first { $0.syncID == original.syncID })
      XCTAssertEqual(can.backupID, shared)
      XCTAssertEqual(can.manuallyStoredBarcodes, original.manuallyStoredBarcodes)
      XCTAssertEqual(can.customCaffeineMilligrams, original.customCaffeineMilligrams)
      XCTAssertEqual(can.customSugarGrams, original.customSugarGrams)
      XCTAssertEqual(can.customSizeMilliliters, original.customSizeMilliliters)
    }
  }

  private func writeArchive(_ cans: [Can], version: Int = CollectionExporter.currentVersion) throws -> URL {
    let snapshot = CollectionExporter.makeSnapshot(from: cans, tags: [])
    let url = root.appendingPathComponent("backup-\(UUID()).zip")
    try CollectionExporter.makeZipData(snapshot: snapshot, version: version).write(to: url)
    return url
  }
  private func lookup(_ barcode: RetailBarcode, in container: ModelContainer) async throws -> [SavedBarcodeCandidate] {
    try await SavedBarcodeLookupRepository().matches(barcode: barcode, scope: .allEnabled,
      preferences: preferences, records: SavedBarcodeLiveRecords.fetch(in: container.mainContext), cataloguePacks: [:])
  }
  private func evaluated(_ draft: SippedCanEditValues, session: SippedCanEditSession,
    can: Can) throws -> SippedCanEditMerge {
    guard case .ready(let merge) = session.evaluate(currentRevision: can.revision,
      currentValues: SippedCanEditValues(can: can), draftValues: draft) else {
      throw CocoaError(.validationMissingMandatoryProperty)
    }
    return merge
  }
  private func apply(_ draft: SippedCanEditValues, session: SippedCanEditSession, to can: Can) throws {
    let merge = try evaluated(draft, session: session, can: can)
    XCTAssertTrue(merge.conflictingFields.isEmpty)
    SippedCanEditPatch(baseValues: session.baseValues, draftValues: draft,
      resolvedValues: merge.valuesKeepingMine, currentValues: merge.remoteValues).apply(to: can, tagsBySyncID: [:])
    can.recordMutation()
  }
}
