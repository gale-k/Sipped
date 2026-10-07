import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class SavedBarcodeLookupTests: XCTestCase {
  private let a = BrandID(rawValue: "11111111-1111-4111-8111-111111111111")
  private let b = BrandID(rawValue: "22222222-2222-4222-8222-222222222222")
  private let c = BrandID(rawValue: "99999999-9999-4999-8999-999999999999")

  func testEquivalentOfflineLookupIncludesHiddenEnabledBrandsAndEveryPhysicalOwner() async throws {
    let records = [record(a, code: "012345678905", status: .bought),
      record(a, code: "0012345678905", status: .wishlist), record(b, code: "00012345678905"),
      record(c, code: "012345678905")]
    let repository = SavedBarcodeLookupRepository()
    for code in ["012345678905", "0012345678905", "00012345678905"] {
      let matches = try await repository.matches(barcode: SavedBarcodeLookupPolicy.barcode(code),
        scope: .allEnabled, preferences: preferences(), records: records, cataloguePacks: [:])
      XCTAssertEqual(matches.count, 3)
      XCTAssertEqual(Set(matches.compactMap { $0.entry.record?.backupID }), Set(records.prefix(3).map { $0.snapshot.backupID }))
      XCTAssertEqual(Set(matches.compactMap { $0.entry.status }), [.bought, .wishlist, .drank])
    }
  }

  func testExplicitScopeDoesNotBroadenAndDisabledScopesFailClosed() async throws {
    let records = [record(a, code: "012345678905"), record(b, code: "0012345678905")]
    let repository = SavedBarcodeLookupRepository()
    let code = try SavedBarcodeLookupPolicy.barcode("012345678905")
    let narrow = try await repository.matches(barcode: code, scope: .brand(a),
      preferences: preferences(), records: records, cataloguePacks: [:])
    XCTAssertEqual(narrow.map(\.entry.brandID), [a])
    XCTAssertThrowsError(try SavedBarcodeLookupPolicy.candidates(scope: .brand(c),
      preferences: preferences(), records: records, cataloguePacks: [:]))
    XCTAssertThrowsError(try SavedBarcodeLookupPolicy.candidates(scope: .allIncludingDisabled,
      preferences: preferences(), records: records, cataloguePacks: [:]))
  }

  func testTextAndInvalidLegacyValuesNeverIdentifySavedDrinks() async throws {
    let text = SavedBarcodeRecord(snapshot: BrandCollectionRecordSnapshot(brandID: a, backupID: UUID(),
      name: "0012345678905", aliases: ["012345678905"], status: .drank,
      notes: "00012345678905"), revision: 0)
    let result = try await SavedBarcodeLookupRepository().matches(barcode: SavedBarcodeLookupPolicy.barcode("012345678905"),
      scope: .allEnabled, preferences: preferences(), records: [text, record(a, code: "0012345678904")], cataloguePacks: [:])
    XCTAssertTrue(result.isEmpty)
    for code in ["0012345678904", "123", "0123-45678905", "01234565"] {
      XCTAssertThrowsError(try SavedBarcodeLookupPolicy.barcode(code))
    }
  }

  func testEightDigitFormatsAndPackagingIdentifiersRemainDistinct() async throws {
    let repository = SavedBarcodeLookupRepository()
    let records = [record(a, code: "00000001234565"), record(a, code: "00012345000065"),
      record(a, code: "01234565"), record(a, code: "10123456789057")]
    for (format, index) in [(RetailBarcodeSymbology.ean8, 0), (.upce, 1)] {
      let found = try await repository.matches(barcode: SavedBarcodeLookupPolicy.barcode("01234565", symbology: format),
        scope: .allEnabled, preferences: preferences(), records: records, cataloguePacks: [:])
      XCTAssertEqual(found.compactMap { $0.entry.record?.backupID }, [records[index].snapshot.backupID])
    }
    let single = try await repository.matches(barcode: SavedBarcodeLookupPolicy.barcode("012345678905"),
      scope: .allEnabled, preferences: preferences(), records: records, cataloguePacks: [:])
    XCTAssertTrue(single.isEmpty)
  }

  func testSavedCatalogueCodesQualifyButUnsavedCatalogueRowsDoNot() async throws {
    let pack = catalogue()
    let saved = SavedBarcodeRecord(snapshot: BrandCollectionRecordSnapshot(brandID: a, backupID: UUID(),
      catalogueDrinkID: "catalogue-drink", name: "Personal name", status: .drank), revision: 0)
    let repository = SavedBarcodeLookupRepository()
    let code = try SavedBarcodeLookupPolicy.barcode("012345678905")
    let none = try await repository.matches(barcode: code, scope: .allEnabled,
      preferences: preferences(), records: [], cataloguePacks: [a: pack])
    XCTAssertTrue(none.isEmpty)
    let found = try await repository.matches(barcode: code, scope: .allEnabled,
      preferences: preferences(), records: [saved], cataloguePacks: [a: pack])
    XCTAssertEqual(found.map(\.entry.displayName), ["Personal name"])
  }

  func testDuplicateDurableIDsRemainVisibleAndNonRoutable() async throws {
    let id = UUID()
    let first = record(a, code: "012345678905", backupID: id)
    let second = record(a, code: "0012345678905", backupID: id)
    let found = try await SavedBarcodeLookupRepository().matches(barcode: SavedBarcodeLookupPolicy.barcode("012345678905"),
      scope: .allEnabled, preferences: preferences(), records: [first, second], cataloguePacks: [:])
    XCTAssertEqual(found.count, 2)
    XCTAssertEqual(Set(found.map(\.id)).count, 2)
    XCTAssertTrue(found.allSatisfy { !$0.canAct && BrandSearchDocument(entry: $0.entry).route == nil })
  }

  // Reproduce legacy backup-ID reuse with actual saved rows and a production packaging link.
  // Explicit lookup actions must identify each row while portable routes remain ambiguous.
  func testSharedBackupIDsResolveEveryPhysicalOwnerWithAndWithoutPackaging() async throws {
    for packaged in [false, true] {
      let store = try container()
      let context = store.mainContext
      let sharedID = UUID()
      let cans = (0..<3).map { index in
        Can(backupID: sharedID, name: "Owner \(index)", brandIDRaw: a.rawValue,
          manuallyStoredBarcodes: ["5060166690007"], status: .bought)
      }
      cans.forEach { context.insert($0) }
      if packaged {
        let family = try PackagingVariantStore.createFamily(id: .user(UUID()), brandID: a,
          catalogueDrinkID: nil, displayName: cans[0].name, context: context)
        let variant = try PackagingVariantStore.createVariant(family: family,
          values: PackagingVariantEditableValues(displayLabel: "Original", releaseYear: nil,
            periodLabel: nil, market: nil, note: nil), logicalOrder: 0, context: context)
        try PackagingVariantStore.assign(can: cans[0], to: variant, family: family,
          links: [], context: context)
      }
      try context.save()
      let before = cans.map { SippedCanEditValues(can: $0) }
      let records = try SavedBarcodeLiveRecords.fetch(in: context)
      let code = try SavedBarcodeLookupPolicy.barcode("5060166690007")
      let found = try await SavedBarcodeLookupRepository().matches(barcode: code, scope: .allEnabled,
        preferences: preferences(), records: records, cataloguePacks: [:])
      XCTAssertEqual(found.count, 3)
      XCTAssertEqual(Set(found.map(\.id)).count, 3)
      XCTAssertEqual(Set(cans.map(\.syncID)).count, 3)
      XCTAssertEqual(records.filter { $0.snapshot.hasPackagingVariant }.count, packaged ? 1 : 0)
      for selected in found {
        XCTAssertTrue(selected.canAct)
        XCTAssertNil(BrandSearchDocument(entry: selected.entry).route)
        let can = try SavedBarcodeLiveRecords.resolve(selected, in: context, scope: .allEnabled,
          preferences: preferences(), cataloguePacks: [:], barcode: code)
        XCTAssertEqual(can.persistentModelID, selected.entry.record?.persistentModelID)
        XCTAssertEqual(can.syncID, selected.entry.record?.syncID)
        // This is the editor's Save/conflict-retry guard, separately from result selection.
        try BarcodeAssociationTarget(record: XCTUnwrap(selected.entry.record))
          .validate(current: records, preferences: preferences())
      }
      XCTAssertEqual(cans.map { SippedCanEditValues(can: $0) }, before)
      XCTAssertTrue(cans.allSatisfy { $0.backupID == sharedID })
      XCTAssertFalse(context.hasChanges)
    }
  }

  // Never fall back to a sibling when the selected row disappears or its identity changes.
  func testSharedBackupIDTargetRejectsReplacementChangedMetadataAndMissingIdentities() throws {
    let store = try container()
    let context = store.mainContext
    let sharedID = UUID()
    let original = Can(backupID: sharedID, name: "Selected", brandIDRaw: a.rawValue)
    let sibling = Can(backupID: sharedID, name: "Sibling", brandIDRaw: a.rawValue)
    context.insert(original); context.insert(sibling)
    try context.save()
    let records = try SavedBarcodeLiveRecords.fetch(in: context)
    let snapshot = try XCTUnwrap(records.first { $0.snapshot.syncID == original.syncID }?.snapshot)
    let target = BarcodeAssociationTarget(record: snapshot)
    let selected = try XCTUnwrap(SavedBarcodeLookupPolicy.candidates(scope: .allEnabled,
      preferences: preferences(), records: records, cataloguePacks: [:]).first { $0.entry.record?.syncID == original.syncID })
    let siblingOnly = records.filter { $0.snapshot.syncID == sibling.syncID }
    XCTAssertThrowsError(try target.validate(current: siblingOnly, preferences: preferences()))
    // Fetch ordering is unspecified: duplicate the selected row, rather than an arbitrary sibling.
    XCTAssertThrowsError(try target.validate(current: records + [SavedBarcodeRecord(snapshot: snapshot,
      revision: original.revision)], preferences: preferences()))
    original.backupID = UUID()
    XCTAssertThrowsError(try target.validate(current: SavedBarcodeLiveRecords.fetch(in: context), preferences: preferences()))
    original.backupID = sharedID
    original.brandIDRaw = b.rawValue
    XCTAssertThrowsError(try target.validate(current: SavedBarcodeLiveRecords.fetch(in: context), preferences: preferences()))
    original.brandIDRaw = a.rawValue
    original.revision += 1
    XCTAssertThrowsError(try SavedBarcodeLiveRecords.resolve(selected, in: context, scope: .allEnabled,
      preferences: preferences(), cataloguePacks: [:], barcode: nil))
    var disabled = preferences()
    disabled.brands[0].isEnabled = false
    XCTAssertThrowsError(try target.validate(current: records, preferences: disabled))
    // Metadata-only snapshots have no physical selection evidence and must remain non-actionable.
    let metadataOnly = record(a, code: "5060166690007", backupID: sharedID)
    let choice = try XCTUnwrap(SavedBarcodeLookupPolicy.candidates(scope: .allEnabled,
      preferences: preferences(), records: [metadataOnly], cataloguePacks: [:]).first)
    XCTAssertFalse(choice.canAct)
    XCTAssertThrowsError(try BarcodeAssociationTarget(record: metadataOnly.snapshot)
      .validate(current: [metadataOnly], preferences: preferences()))
  }

  func testAssociationSelectionSearchUsesVisibleBrandAndSizeWithoutIdentifyingByText() throws {
    var prefs = preferences()
    prefs.brands[0].displayName = "Aurora Energy"
    prefs.brands[1].displayName = "Summit Charge"
    let choices = try SavedBarcodeLookupPolicy.candidates(scope: .allEnabled, preferences: prefs,
      records: [record(a, code: "old-code"), record(b, code: "old-code")], cataloguePacks: [:])
    let byBrand = SavedBarcodeLookupPolicy.associationCandidates(choices, query: "aurora", preferences: prefs)
    XCTAssertEqual(byBrand.map(\.entry.brandID), [a])
    XCTAssertEqual(SavedBarcodeLookupPolicy.associationCandidates(choices, query: "500 ml", preferences: prefs).count, 2)
    XCTAssertTrue(SavedBarcodeLookupPolicy.associationCandidates(choices, query: a.rawValue, preferences: prefs).isEmpty)
  }

  func testExplicitOnlineHandoffExpandsUPCEInsteadOfConfusingItWithEAN8() throws {
    let upce = try SavedBarcodeLookupPolicy.barcode("01234565", symbology: .upce)
    let ean8 = try SavedBarcodeLookupPolicy.barcode("01234565", symbology: .ean8)
    XCTAssertEqual(BarcodeAssociationPolicy.onlineURL(for: upce).absoluteString,
      "https://world.openfoodfacts.org/product/012345000065")
    XCTAssertEqual(BarcodeAssociationPolicy.onlineURL(for: ean8).absoluteString,
      "https://world.openfoodfacts.org/product/01234565")
  }

  func testLookupDoesNotMutateRealRecordsOrTheModelContext() async throws {
    let container = try container()
    let can = Can(name: "Owner", brandIDRaw: a.rawValue, manuallyStoredBarcodes: ["012345678905"],
      status: .bought, dateAdded: Date(timeIntervalSince1970: 100), isFavourite: true)
    container.mainContext.insert(can)
    try container.mainContext.save()
    let before = SippedCanEditValues(can: can)
    let records = try SavedBarcodeLiveRecords.fetch(in: container.mainContext)
    let found = try await SavedBarcodeLookupRepository().matches(barcode: SavedBarcodeLookupPolicy.barcode("0012345678905"),
      scope: .allEnabled, preferences: preferences(), records: records, cataloguePacks: [:])
    XCTAssertEqual(found.count, 1)
    XCTAssertEqual(SippedCanEditValues(can: can), before)
    XCTAssertFalse(container.mainContext.hasChanges)
    XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Can>()), 1)
  }

  func testWarmedCollectionPhotoPresenceDoesNotInvalidateAnUnchangedBarcodeOwner() async throws {
    let container = try container()
    let can = Can(name: "Owner", brandIDRaw: a.rawValue, manuallyStoredBarcodes: ["012345678905"], status: .bought)
    container.mainContext.insert(can)
    try container.mainContext.save()
    let derived = BrandCollectionDerivedRecords()
    let capture = await derived.capture(cans: [can], allRecordIDs: [can.persistentModelID],
      photoRecordIDs: []) // Collection's Missing Data filter has explicitly requested photo presence.
    let cached = try XCTUnwrap(capture?.records.first)
    XCTAssertEqual(cached.hasPhoto, false)
    let lookupCapture = await derived.capture(cans: [can], allRecordIDs: [can.persistentModelID], photoRecordIDs: nil)
    let warmed = try XCTUnwrap(lookupCapture?.records.first)
    XCTAssertEqual(warmed.hasPhoto, false)
    let records = [SavedBarcodeRecord(snapshot: warmed, revision: can.revision)]
    let selected = try XCTUnwrap(SavedBarcodeLookupPolicy.candidates(scope: .allEnabled,
      preferences: preferences(), records: records, cataloguePacks: [:]).first)
    let resolved = try SavedBarcodeLiveRecords.resolve(selected, in: container.mainContext,
      scope: .allEnabled, preferences: preferences(), cataloguePacks: [:],
      barcode: SavedBarcodeLookupPolicy.barcode("0012345678905"))
    XCTAssertEqual(resolved.persistentModelID, can.persistentModelID)
    XCTAssertFalse(container.mainContext.hasChanges)
    // Clearing identification's derived flag must not change Collection's own Missing Data cache.
    XCTAssertEqual(lookupCapture?.records.first?.hasPhoto, false)
  }

  func testSelectionRevalidatesDeletionChangesDisabledBrandAndDuplicateIdentity() throws {
    let container = try container()
    let can = Can(name: "Owner", brandIDRaw: a.rawValue, manuallyStoredBarcodes: ["012345678905"], status: .bought)
    container.mainContext.insert(can)
    try container.mainContext.save()
    let records = try SavedBarcodeLiveRecords.fetch(in: container.mainContext)
    let selected = try XCTUnwrap(SavedBarcodeLookupPolicy.candidates(scope: .allEnabled,
      preferences: preferences(), records: records, cataloguePacks: [:]).first)
    XCTAssertNoThrow(try SavedBarcodeLookupPolicy.validateSelection(selected, current: records,
      scope: .allEnabled, preferences: preferences(), cataloguePacks: [:]))
    XCTAssertThrowsError(try SavedBarcodeLookupPolicy.validateSelection(selected, current: [],
      scope: .allEnabled, preferences: preferences(), cataloguePacks: [:]))
    can.name = "Changed remotely"
    XCTAssertThrowsError(try SavedBarcodeLiveRecords.resolve(selected, in: container.mainContext,
      scope: .allEnabled, preferences: preferences(), cataloguePacks: [:], barcode: nil))
    can.name = "Owner"
    can.revision += 1 // Even a remote edit to a non-displayed field invalidates this choice.
    XCTAssertThrowsError(try SavedBarcodeLiveRecords.resolve(selected, in: container.mainContext,
      scope: .allEnabled, preferences: preferences(), cataloguePacks: [:], barcode: nil))
    var disabled = preferences()
    disabled.brands[0].isEnabled = false
    XCTAssertThrowsError(try BarcodeAssociationTarget(record: records[0].snapshot).validate(current: records, preferences: disabled))
    // A second owner of the same sync ID is unsafe even when the selected physical row exists.
    let duplicate = Can(syncID: can.syncID, name: "Duplicate", brandIDRaw: a.rawValue)
    container.mainContext.insert(duplicate)
    XCTAssertThrowsError(try BarcodeAssociationTarget(record: records[0].snapshot).validate(
      current: SavedBarcodeLiveRecords.fetch(in: container.mainContext), preferences: preferences()))
    container.mainContext.delete(duplicate)
    try container.mainContext.save()
    // Exercise actual deletion, not only an empty projection, so stale editor guards cannot
    // accidentally resolve a tombstoned model or recreate a deleted association destination.
    container.mainContext.delete(can)
    try container.mainContext.save()
    XCTAssertThrowsError(try BarcodeAssociationTarget(record: records[0].snapshot).validate(
      current: SavedBarcodeLiveRecords.fetch(in: container.mainContext), preferences: preferences()))
    XCTAssertThrowsError(try SavedBarcodeLiveRecords.resolve(selected, in: container.mainContext,
      scope: .allEnabled, preferences: preferences(), cataloguePacks: [:], barcode: nil))
  }

  func testAssociationPreservesLegacyValuesAndCancelChangesNothing() throws {
    let container = try container()
    let old = ["  old-Code!  ", "0012345678904", "01234565"]
    let can = Can(name: "Owner", brandIDRaw: a.rawValue, manuallyStoredBarcodes: old, status: .wishlist)
    container.mainContext.insert(can)
    try container.mainContext.save()
    let code = try SavedBarcodeLookupPolicy.barcode("5901234123457")
    let staged = BarcodeAssociationPolicy.appending(code, to: can.manuallyStoredBarcodes)
    XCTAssertEqual(staged, old + [code.digits])
    XCTAssertEqual(can.manuallyStoredBarcodes, old)
    XCTAssertFalse(container.mainContext.hasChanges)
    XCTAssertNil(ManualBarcodeEntryPolicy.validationMessage(text: staged.joined(separator: "\n"), original: old))
  }

  func testKnownEightDigitAssociationSurvivesDurableReopenAndDoesNotGuessOtherFormat() async throws {
    // Hosted macOS tests inherit the app sandbox; use its writable temporary directory.
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("sipped-barcode-store-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("records.store")
    let code = try SavedBarcodeLookupPolicy.barcode("01234565", symbology: .upce)
    var ownerID: UUID!
    do {
      let store = try container(url: url)
      let can = Can(name: "Learned", brandIDRaw: a.rawValue, status: .bought)
      ownerID = can.backupID
      store.mainContext.insert(can)
      // The production editor uses this same detached append policy; its actual Save is exercised
      // by simulator UI tests rather than replacing that transactional path here.
      can.manuallyStoredBarcodes = BarcodeAssociationPolicy.appending(code, to: nil)
      try store.mainContext.save()
    }
    let reopened = try container(url: url)
    let records = try SavedBarcodeLiveRecords.fetch(in: reopened.mainContext)
    let found = try await SavedBarcodeLookupRepository().matches(barcode: code, scope: .allEnabled,
      preferences: preferences(), records: records, cataloguePacks: [:])
    XCTAssertEqual(found.compactMap { $0.entry.record?.backupID }, [ownerID!])
    let different = try await SavedBarcodeLookupRepository().matches(
      barcode: SavedBarcodeLookupPolicy.barcode("01234565", symbology: .ean8), scope: .allEnabled,
      preferences: preferences(), records: records, cataloguePacks: [:])
    XCTAssertTrue(different.isEmpty)
  }

  func testEquivalentAttachmentIsAlreadyAddedWithoutRewritingOriginal() throws {
    let old = ["  012345678905  ", "old-code"]
    let code = try SavedBarcodeLookupPolicy.barcode("0012345678905")
    XCTAssertEqual(BarcodeAssociationPolicy.appending(code, to: old), old)
  }

  func testAddAnotherCopiesOnlyProductContextAndKeepsNewFormDefaults() throws {
    let entry = BrandCollectionEntry(id: .record(brandID: a, backupID: UUID()), brandID: a,
      definition: nil, record: record(a, code: "012345678905").snapshot, isAdditionalRecordForCatalogueDrink: false)
    let context = BarcodeAssociationPolicy.newContext(from: SavedBarcodeCandidate(entry: entry, revision: 9))
    XCTAssertEqual(context.brandID, a)
    XCTAssertEqual(context.factualName, entry.displayName)
    XCTAssertEqual(context.supportedSizesMillilitres, [500])
    XCTAssertTrue(context.aliases.isEmpty)
    // A tracking context cannot hold status, dates, favourites, prices, media or record identities.
    XCTAssertNil(context.catalogueDrinkID)
  }

  func testCancellationDoesNotPublishMatches() async throws {
    let code = try SavedBarcodeLookupPolicy.barcode("012345678905")
    let repository = SavedBarcodeLookupRepository()
    let prefs = preferences()
    let records = [record(a, code: code.digits)]
    let task = Task { try await repository.matches(barcode: code, scope: .allEnabled,
      preferences: prefs, records: records, cataloguePacks: [:]) }
    task.cancel()
    do { _ = try await task.value; XCTFail("Expected cancelled lookup") }
    catch is CancellationError { }
  }

  private func preferences() -> BrandPreferencesDocument {
    BrandPreferencesDocument(brands: [
      BrandPreference(brandIDRaw: a.rawValue, isEnabled: true, isVisibleInFridge: true, logicalOrder: 0, displayName: "A"),
      BrandPreference(brandIDRaw: b.rawValue, isEnabled: true, isVisibleInFridge: false, logicalOrder: 1, displayName: "B"),
      BrandPreference(brandIDRaw: c.rawValue, isEnabled: false, isVisibleInFridge: false, logicalOrder: 2, displayName: "C")])
  }

  private func record(_ brand: BrandID, code: String, status: CanStatus = .drank, backupID: UUID = UUID()) -> SavedBarcodeRecord {
    SavedBarcodeRecord(snapshot: BrandCollectionRecordSnapshot(brandID: brand, backupID: backupID,
      name: "Same drink", manuallyStoredBarcodes: [code], status: status, sizeMillilitres: 500), revision: 0)
  }

  private func container(url: URL? = nil) throws -> ModelContainer {
    let schema = Schema(SippedSchemaV10.models)
    let configuration: ModelConfiguration
    if let url { configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none) }
    else { configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none) }
    return try ModelContainer(for: schema, configurations: [configuration])
  }

  private func catalogue() -> CataloguePack {
    CataloguePack(schemaVersion: 1, packID: "test", brandID: a, catalogueVersion: "1", market: "GB",
      sourceDate: "2026-10-04", drinks: [DrinkDefinition(id: "catalogue-drink", factualName: "Catalogue",
        availability: .current, verifiedBarcodes: [VerifiedBarcode(value: "012345678905", symbology: "UPC-A",
          market: "GB", verifiedOn: "2026-10-04")], visualTokens: DrinkVisualTokens(silhouette: "can", primaryAccentHex: "#123456"))])
  }
}
