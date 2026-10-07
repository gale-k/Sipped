import Foundation
import SwiftData

nonisolated enum SavedBarcodeLookupError: Error, LocalizedError {
  case chooseEightDigitFormat
  case unavailableScope
  case ambiguousIdentity
  case changedTarget
  case interrupted

  var errorDescription: String? {
    switch self {
    case .chooseEightDigitFormat:
      "Choose EAN-8 or UPC-E from the printed barcode format before identifying this eight-digit code."
    case .unavailableScope:
      "This brand is no longer enabled. Choose an enabled lookup scope."
    case .ambiguousIdentity:
      "This record's identity needs recovery. Open its brand collection to select the exact can."
    case .changedTarget:
      "This drink changed or was deleted. Refresh the results and select it again."
    case .interrupted:
      "The lookup was interrupted. Refresh the results to try again."
    }
  }
}

// These values reuse the Collection's lightweight projection; no photo/audio blobs or models cross
// the lookup actor. The revision supplements visible values when an unrelated remote edit occurs.
nonisolated struct SavedBarcodeRecord: Hashable, Sendable {
  let snapshot: BrandCollectionRecordSnapshot
  let revision: Int64

  init(snapshot: BrandCollectionRecordSnapshot, revision: Int64) {
    // Photo presence is requested lazily by Collection filters and may already be cached. It is
    // irrelevant to barcode identification: normalise that derived flag without reading media so
    // warmed and fresh projections of an unchanged physical can validate identically.
    var identification = snapshot
    identification.hasPhoto = nil
    self.snapshot = identification
    self.revision = revision
  }
}

nonisolated struct SavedBarcodeCandidate: Identifiable, Hashable, Sendable {
  let entry: BrandCollectionEntry
  let revision: Int64
  var id: BrandCollectionEntryID { entry.id }
  var canAct: Bool {
    // A reused legacy backup ID makes portable routes ambiguous, but an explicit selection
    // still identifies a physical can. Live validation also checks that its sync ID is unique.
    entry.record?.persistentModelID != nil && entry.record?.syncID != nil
  }
}

nonisolated enum SavedBarcodeLookupPolicy {
  static func barcode(_ raw: String, symbology: RetailBarcodeSymbology? = nil) throws -> RetailBarcode {
    let code = try RetailBarcode.parse(raw, symbology: symbology)
    guard code.canonicalGTIN14 != nil else { throw SavedBarcodeLookupError.chooseEightDigitFormat }
    return code
  }

  static func validateScope(_ scope: BrandScope, preferences: BrandPreferencesDocument) throws {
    // Historical maintenance scope must never leak disabled records into normal identification.
    guard scope != .allIncludingDisabled else { throw SavedBarcodeLookupError.unavailableScope }
    if let brandID = scope.brandID, preferences.preference(for: brandID)?.isEnabled != true {
      throw SavedBarcodeLookupError.unavailableScope
    }
  }

  static func candidates(
    scope: BrandScope, preferences: BrandPreferencesDocument,
    records: [SavedBarcodeRecord], cataloguePacks: [BrandID: CataloguePack]
  ) throws -> [SavedBarcodeCandidate] {
    try validateScope(scope, preferences: preferences)
    // Fridge visibility, Smart Shelves and all display filters deliberately have no input here.
    let scoped = records.filter { scope.includes(brandID: $0.snapshot.brandID, preferences: preferences) }
    let revisions = Dictionary(scoped.map { ($0.snapshot, $0.revision) }, uniquingKeysWith: { first, _ in first })
    let overlay = BrandCollectionOverlayBuilder.build(scope: scope, preferences: preferences,
      records: scoped.map(\.snapshot), cataloguePacks: cataloguePacks)
    return overlay.entries.compactMap { entry in
      guard let record = entry.record else { return nil } // Catalogue-only rows are not saved cans.
      return SavedBarcodeCandidate(entry: entry, revision: revisions[record] ?? 0)
    }
  }

  static func associationCandidates(_ candidates: [SavedBarcodeCandidate], query: String,
    preferences: BrandPreferencesDocument) -> [SavedBarcodeCandidate] {
    let text = BrandSearchNormaliser.text(query)
    guard !text.isEmpty else { return candidates }
    return candidates.filter {
      // This is explicit selection assistance, not identification. Use the same visible brand,
      // size and packaging descriptions as each row rather than requiring a hidden brand UUID.
      BrandSearchNormaliser.text([$0.entry.displayName, preferences.displayName(for: $0.entry.brandID),
        $0.entry.record.map { "\($0.sizeMillilitres) ml" } ?? "",
        $0.entry.record?.packagingVariantLabel ?? ""].joined(separator: " ")).contains(text)
    }
  }

  static func validateSelection(
    _ selected: SavedBarcodeCandidate, current: [SavedBarcodeRecord],
    scope: BrandScope, preferences: BrandPreferencesDocument,
    cataloguePacks: [BrandID: CataloguePack], requiredBarcode: RetailBarcode? = nil
  ) throws {
    try validateScope(scope, preferences: preferences)
    guard selected.canAct, let expected = selected.entry.record else {
      throw SavedBarcodeLookupError.ambiguousIdentity
    }
    try BarcodeAssociationTarget(record: expected).validate(current: current, preferences: preferences)
    guard let live = current.first(where: { $0.snapshot.persistentModelID == expected.persistentModelID }),
      live.snapshot == expected, live.revision == selected.revision,
      scope.includes(brandID: live.snapshot.brandID, preferences: preferences)
    else { throw SavedBarcodeLookupError.changedTarget }
    let definition = live.snapshot.catalogueKey.flatMap { key in
      cataloguePacks[key.brandID]?.drinks.first { $0.id == key.catalogueDrinkID }
    }
    guard definition == selected.entry.definition else { throw SavedBarcodeLookupError.changedTarget }
    if let requiredBarcode, let canonical = requiredBarcode.canonicalGTIN14,
      !BrandSearchDocument(entry: selected.entry).barcodeComparisonKeys.contains(.gtin14(canonical)) {
      throw SavedBarcodeLookupError.changedTarget
    }
  }
}

// This dedicated result excludes every text match and every unsaved catalogue definition. The
// existing actor still owns indexing, canonical matching, invalidation and cancellation.
actor SavedBarcodeLookupRepository {
  private let search = BrandSearchIndexRepository()

  func matches(
    barcode: RetailBarcode, scope: BrandScope, preferences: BrandPreferencesDocument,
    records: [SavedBarcodeRecord], cataloguePacks: [BrandID: CataloguePack]
  ) async throws -> [SavedBarcodeCandidate] {
    try Task.checkCancellation()
    guard barcode.canonicalGTIN14 != nil, let format = barcode.symbology else {
      throw SavedBarcodeLookupError.chooseEightDigitFormat
    }
    let candidates = try SavedBarcodeLookupPolicy.candidates(scope: scope, preferences: preferences,
      records: records, cataloguePacks: cataloguePacks)
    let response = await search.search(query: barcode.digits,
      documents: candidates.map { BrandSearchDocument(entry: $0.entry) }, barcodeSymbology: format)
    try Task.checkCancellation()
    let exact = Set(response.results.filter { $0.matchKind == .exactBarcode }.map(\.id))
    return candidates.filter { exact.contains(BrandSearchDocument(entry: $0.entry).id) }
  }
}

// The editor keeps only a session-local physical identity guard. Neither backupID nor syncID alone
// grants permission to mutate a record, and no store-local identity is persisted in barcode data.
nonisolated struct BarcodeAssociationTarget: Hashable, Sendable {
  let record: BrandCollectionRecordSnapshot

  func validateForSave(current: [SavedBarcodeRecord], preferences: BrandPreferencesDocument) throws {
    guard preferences.preference(for: record.brandID)?.isEnabled == true else {
      throw SavedBarcodeLookupError.unavailableScope
    }
    guard let physicalID = record.persistentModelID, let syncID = record.syncID else {
      throw SavedBarcodeLookupError.ambiguousIdentity
    }
    // Only a completely absent target falls through to the editor's deleted-record review.
    // A replacement row with the same sync ID, or a reidentified physical row, still fails the
    // strict identity check. Lookup selection itself continues to reject every missing target.
    if !current.contains(where: {
      $0.snapshot.persistentModelID == physicalID || $0.snapshot.syncID == syncID
    }) { return }
    try validate(current: current, preferences: preferences)
  }

  func validate(current: [SavedBarcodeRecord], preferences: BrandPreferencesDocument) throws {
    guard preferences.preference(for: record.brandID)?.isEnabled == true else {
      throw SavedBarcodeLookupError.unavailableScope
    }
    guard let physicalID = record.persistentModelID, let syncID = record.syncID else {
      throw SavedBarcodeLookupError.ambiguousIdentity
    }
    // Resolve the session's exact physical row before checking portable metadata. Legacy backup
    // IDs may be shared; they must still match this row, but cannot select a different owner.
    let physical = current.filter { $0.snapshot.persistentModelID == physicalID }
    let sync = current.filter { $0.snapshot.syncID == syncID }
    guard !physical.isEmpty, !sync.isEmpty else { throw SavedBarcodeLookupError.changedTarget }
    guard physical.count == 1, sync.count == 1 else { throw SavedBarcodeLookupError.ambiguousIdentity }
    guard let live = physical.first?.snapshot,
      live.brandID == record.brandID, live.backupID == record.backupID,
      live.syncID == syncID, sync.first?.snapshot.persistentModelID == physicalID else {
      throw SavedBarcodeLookupError.changedTarget
    }
  }
}

nonisolated enum BarcodeAssociationPolicy {
  static func appending(_ barcode: RetailBarcode, to original: [String]?) -> [String] {
    let values = original ?? []
    guard let canonical = barcode.canonicalGTIN14 else { return values }
    if values.contains(where: { BarcodeComparisonPolicy.storedKeys($0).contains(.gtin14(canonical)) }) {
      return values
    }
    var staged = values
    if !staged.contains(barcode.digits) { staged.append(barcode.digits) }
    // Existing strings have no format field. A reviewed eight-digit association retains both the
    // printed value and its validated full GTIN so known-format lookup survives save/relaunch.
    // This adds evidence; it never guesses or rewrites an old eight-digit value.
    if barcode.digits.count == 8, !staged.contains(canonical) { staged.append(canonical) }
    return staged
  }

  static func newContext(from candidate: SavedBarcodeCandidate) -> TrackingRecordContext {
    let size = candidate.entry.record?.sizeMillilitres ?? 0
    return TrackingRecordContext(brandID: candidate.entry.brandID,
      catalogueDrinkID: candidate.entry.record?.catalogueDrinkID,
      factualName: candidate.entry.displayName,
      supportedSizesMillilitres: size > 0 ? [size] : [],
      verifiedNutrition: candidate.entry.definition?.nutrition ?? [])
  }

  static func onlineURL(for barcode: RetailBarcode) -> URL {
    // Explicit browser handoff only: local lookup never performs a network request or imports data.
    // UPC-E is compressed UPC-A: expand it so an untyped eight-digit web route cannot identify
    // the different EAN-8 product with the same printed digits.
    let value = barcode.symbology == .upce
      ? barcode.canonicalGTIN14.map { String($0.suffix(12)) } ?? barcode.digits
      : barcode.digits
    return URL(string: "https://world.openfoodfacts.org/product/\(value)")!
  }
}

@MainActor
enum SavedBarcodeLiveRecords {
  static func capture(
    cans: [Can], families: [DrinkFamily], variants: [PackagingVariant], links: [PackagingVariantLink]
  ) -> [SavedBarcodeRecord] {
    // Reuse Collection's packaging projection, including its ambiguity/hydration safeguards.
    let revisions = Dictionary(cans.map { ($0.persistentModelID, $0.revision) }, uniquingKeysWith: { first, _ in first })
    let snapshots = BrandCollectionPackagingProjection.apply(
      to: cans.map { BrandCollectionRecordSnapshot(can: $0, hasPhoto: nil) },
      families: families, variants: variants, links: links)
    return snapshots.map { snapshot in
      SavedBarcodeRecord(snapshot: snapshot, revision: snapshot.persistentModelID.flatMap { revisions[$0] } ?? 0)
    }
  }

  static func fetch(in context: ModelContext) throws -> [SavedBarcodeRecord] {
    capture(cans: try context.fetch(FetchDescriptor<Can>()),
      families: try context.fetch(FetchDescriptor<DrinkFamily>()),
      variants: try context.fetch(FetchDescriptor<PackagingVariant>()),
      links: try context.fetch(FetchDescriptor<PackagingVariantLink>()))
  }

  static func resolve(
    _ candidate: SavedBarcodeCandidate, in context: ModelContext, scope: BrandScope,
    preferences: BrandPreferencesDocument, cataloguePacks: [BrandID: CataloguePack], barcode: RetailBarcode?
  ) throws -> Can {
    let records = try fetch(in: context)
    try SavedBarcodeLookupPolicy.validateSelection(candidate, current: records, scope: scope,
      preferences: preferences, cataloguePacks: cataloguePacks, requiredBarcode: barcode)
    let cans = try context.fetch(FetchDescriptor<Can>())
    guard let can = cans.first(where: { $0.persistentModelID == candidate.entry.record?.persistentModelID }) else {
      throw SavedBarcodeLookupError.changedTarget
    }
    return can
  }
}
