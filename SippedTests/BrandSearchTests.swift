import Foundation
import XCTest

@testable import Sipped

final class BrandSearchTests: XCTestCase {
  func testNormalisationHandlesCaseWidthDiacriticsApostrophesHyphensAndSpacing() {
    XCTAssertEqual(
      BrandSearchNormaliser.text("  ＰÊACH—Nectar’s   Edition  "),
      "peach nectars edition"
    )
    XCTAssertEqual(BrandSearchNormaliser.text("Peach-Nectar's"), "peach nectars")
  }

  func testRankingPrefersBarcodeCanonicalAliasPrefixThenLooseText() async {
    let repository = BrandSearchIndexRepository()
    let documents = [
      document(id: 1, name: "5012345678900", privateTerms: ["peach note"]),
      document(id: 2, name: "Peach", aliases: ["Stone Fruit"]),
      document(id: 3, name: "Peachy Summer"),
      document(id: 4, name: "Original", aliases: ["Peach"]),
      document(id: 5, name: "Original", aliases: ["Peach Edition"]),
      document(id: 6, name: "Original", barcodes: ["5012345678900"]),
    ]

    let barcode = await repository.search(query: "5012 345678900", documents: documents)
    XCTAssertEqual(barcode.indexVersion, BrandSearchIndexVersion.current)
    XCTAssertEqual(barcode.results.map(\.id), [documents[5].id])
    XCTAssertEqual(barcode.results.first?.matchKind, .exactBarcode)

    let peach = await repository.search(query: "peach", documents: documents)
    XCTAssertEqual(peach.results.map(\.matchKind), [
      .exactCanonicalName, .exactAlias, .canonicalPrefix, .aliasPrefix, .text,
    ])
  }

  func testCollectionProjectionIncludesPrivateAndVerifiedCatalogueFields() async {
    let repository = BrandSearchIndexRepository()
    let definition = DrinkDefinition(
      id: "ruby",
      factualName: "Ruby",
      aliases: ["Grapefruit"],
      edition: "Ruby Edition",
      flavour: "Pink Grapefruit",
      availability: .seasonal,
      supportedSizesMillilitres: [250],
      verifiedBarcodes: [
        VerifiedBarcode(
          value: "9000000000052",
          symbology: "EAN-13",
          market: "GB",
          verifiedOn: "2026-07-18"
        )
      ],
      visualTokens: DrinkVisualTokens(
        silhouette: "slim-can",
        primaryAccentHex: "#AA5577"
      )
    )
    let backupID = UUID(uuidString: "00000000-0000-0000-0000-000000000052")!
    let record = BrandCollectionRecordSnapshot(
      brandID: .redBull,
      backupID: backupID,
      catalogueDrinkID: definition.id,
      name: "Ruby",
      aliases: ["Local Ruby"],
      manuallyStoredBarcodes: ["9000000000053"],
      status: .wishlist,
      hasStory: true,
      hasNotes: true,
      notes: "Found at the station",
      story: "A silver launch can",
      occasionNames: ["Night Drive"],
      moodNames: ["Focused"],
      sizeMillilitres: 250
    )
    let entry = BrandCollectionEntry(
      id: .record(brandID: .redBull, backupID: backupID),
      brandID: .redBull,
      definition: definition,
      record: record,
      isAdditionalRecordForCatalogueDrink: false
    )
    let document = BrandSearchDocument(entry: entry)

    for query in [
      "grapefruit", "local ruby", "station", "silver launch", "night drive", "250ml",
      "9000000000052", "9000000000053",
    ] {
      let result = await repository.search(query: query, documents: [document])
      XCTAssertEqual(result.results.map(\.route), [
        .drink(brandID: .redBull, backupID: backupID)
      ], "Projection should match \(query)")
    }
  }

  func testCollectionProjectionExcludesPreservedStoryWhenCanOptsOut() async {
    let repository = BrandSearchIndexRepository()
    let backupID = UUID(uuidString: "00000000-0000-0000-0000-000000000053")!
    let record = BrandCollectionRecordSnapshot(
      brandID: .redBull,
      backupID: backupID,
      catalogueDrinkID: nil,
      name: "Plain package",
      status: .drank,
      hasStory: true,
      storyApplies: false,
      story: "Preserved dormant legend"
    )
    let entry = BrandCollectionEntry(
      id: .record(brandID: .redBull, backupID: backupID),
      brandID: .redBull,
      definition: nil,
      record: record,
      isAdditionalRecordForCatalogueDrink: false
    )

    // Turning the per-can choice off preserves its text for a later re-enable, but that hidden
    // text cannot produce a search result which opens a detail screen where it is unavailable.
    let hidden = await repository.search(
      query: "dormant legend",
      documents: [BrandSearchDocument(entry: entry)]
    )

    XCTAssertTrue(hidden.results.isEmpty)
  }

  func testMonsterSnapshotFeedsAliasesNotesStoriesAndManualBarcodesIntoSharedIndex() async {
    let repository = BrandSearchIndexRepository()
    let can = Can(
      name: "Monster Original",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      aliases: ["Legacy OG"],
      manuallyStoredBarcodes: ["5000000000052"],
      status: .drank,
      notes: "Found in Brighton",
      story: "Black launch can",
      occasionTag: .gaming,
      moodTag: .focused
    )
    let snapshot = CollectionSnapshot(
      (offset: 0, element: can),
      backupIDCount: 1,
      brandSearchTerms: ["Monster Energy"]
    )

    // Legacy singular context values remain searchable until a normal edit writes their plural
    // representation; the collection observation boundary tracks both storage forms.
    for query in ["legacy og", "brighton", "black launch", "5000000000052", "gaming", "focused"] {
      let response = await repository.search(
        query: query,
        documents: [snapshot.searchDocument],
        activeBrandID: .monsterEnergy
      )
      XCTAssertEqual(response.results.map(\.route), [
        .drink(brandID: .monsterEnergy, backupID: can.backupID)
      ], "Monster search should match \(query)")
    }
  }

  @MainActor
  func testLegacyCollectionSnapshotExcludesDormantStoryWhenCanOptsOut() async {
    let repository = BrandSearchIndexRepository()
    let can = Can(
      name: "Plain Monster can",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      story: "Archived hidden legend",
      hasStory: false
    )
    let snapshot = CollectionSnapshot(
      (offset: 0, element: can),
      backupIDCount: 1,
      brandSearchTerms: ["Monster Energy"]
    )

    // This older collection pipeline owns a separate immutable search projection, so it receives
    // the same hidden-content guarantee as the multi-brand collection implementation.
    let response = await repository.search(
      query: "hidden legend",
      documents: [snapshot.searchDocument]
    )

    XCTAssertTrue(response.results.isEmpty)
    XCTAssertEqual(can.story, "Archived hidden legend")
  }

  func testSearchCoversAliasesNotesStoriesTagsContextAndManualBarcodes() async {
    let repository = BrandSearchIndexRepository()
    let source = document(
      id: 1,
      name: "Original",
      aliases: ["OG"],
      detailTerms: ["Cherry", "Summer Edition", "UK", "Night Drive", "Focused"],
      privateTerms: ["Found beside the station", "Silver can story"],
      barcodes: ["5012345678900"]
    )

    for query in [
      "og", "cherry", "summer", "UK", "night drive", "focused", "station", "silver can",
      "5012345678900",
    ] {
      let response = await repository.search(query: query, documents: [source])
      XCTAssertEqual(response.results.map(\.id), [source.id], "Expected a match for \(query)")
    }
  }

  func testSameNameAcrossBrandsRemainsDistinctAndBrandSearchIsExplicit() async {
    let repository = BrandSearchIndexRepository()
    let monster = document(id: 1, brandID: .monsterEnergy, name: "Original")
    let redBull = document(id: 2, brandID: .redBull, name: "Original")
    let response = await repository.search(query: "Original", documents: [redBull, monster])

    XCTAssertEqual(response.results.count, 2)
    XCTAssertEqual(Set(response.results.map(\.brandID)), [.monsterEnergy, .redBull])
    XCTAssertNotEqual(response.results[0].id, response.results[1].id)

    let brandResponse = await repository.search(query: "RedBull", documents: [redBull, monster])
    XCTAssertEqual(brandResponse.results.map(\.brandID), [.redBull])
    XCTAssertEqual(brandResponse.results.first?.matchKind, .brand)
  }

  func testExactBarcodeConflictReturnsEveryOwnerWithoutGuessing() async {
    let repository = BrandSearchIndexRepository()
    let monster = document(
      id: 1,
      brandID: .monsterEnergy,
      name: "Monster Original",
      barcodes: ["5012345678900"]
    )
    let redBull = document(
      id: 2,
      brandID: .redBull,
      name: "Red Bull Original",
      barcodes: ["5012345678900"]
    )

    let response = await repository.search(
      query: "5012345678900",
      documents: [monster, redBull]
    )

    XCTAssertEqual(response.results.count, 2)
    XCTAssertEqual(response.barcodeConflict?.normalisedBarcode, "5012345678900")
    XCTAssertEqual(response.barcodeConflict?.results.map(\.id), response.results.map(\.id))
  }

  func testPartialBarcodeAndMisspellingDoNotFuzzyMatch() async {
    let repository = BrandSearchIndexRepository()
    let source = document(
      id: 1,
      name: "Peach",
      barcodes: ["5012345678900"]
    )

    let partialBarcode = await repository.search(query: "501234", documents: [source])
    let misspelling = await repository.search(query: "pech", documents: [source])
    XCTAssertTrue(partialBarcode.results.isEmpty)
    XCTAssertTrue(misspelling.results.isEmpty)
  }

  func testEquivalentFormatsReturnEveryOwnerAndConflictInBothDirections() async {
    let repository = BrandSearchIndexRepository()
    let codes = ["012345678905", "0012345678905", "00012345678905"]
    let sources = codes.enumerated().map {
      document(id: $0.offset, brandID: $0.offset == 1 ? .redBull : .monsterEnergy,
        name: "Owner \($0.offset)", barcodes: [$0.element])
    }
    for query in codes + ["0123 4567 8905"] {
      let response = await repository.search(query: query, documents: sources)
      XCTAssertEqual(Set(response.results.map(\.id)), Set(sources.map(\.id)), query)
      XCTAssertTrue(response.results.allSatisfy { $0.matchKind == .exactBarcode })
      XCTAssertEqual(response.barcodeConflict?.results.count, 3)
    }
    XCTAssertEqual(sources.map(\.barcodes), codes.map { [$0] })
  }

  func testPaddingDoesNotMergePackagingIndicatorsOrDifferentProducts() async {
    let repository = BrandSearchIndexRepository()
    let sources = [
      document(id: 1, name: "Single", barcodes: ["012345678905"]),
      document(id: 2, name: "Multipack", barcodes: ["10123456789057"]),
      document(id: 3, name: "Different", barcodes: ["012345678912"]),
    ]
    for (query, expected) in [("00012345678905", 0), ("10123456789057", 1), ("0012345678912", 2)] {
      let result = await repository.search(query: query, documents: sources)
      XCTAssertEqual(result.results.map(\.id), [sources[expected].id])
      XCTAssertNil(result.barcodeConflict)
    }
  }

  func testMalformedAndPartialQueriesDoNotRepairIntoValidBarcodes() async {
    let repository = BrandSearchIndexRepository()
    let source = document(id: 1, name: "Original", barcodes: ["012345678905"])
    for query in ["0123-45678905", "+012345678905", "012345678905.0", "012345",
      "０１２３４５６７８９０５", "012345\n678905", "0012345678904"]
    {
      let response = await repository.search(query: query, documents: [source])
      XCTAssertTrue(response.results.isEmpty, query)
    }
  }

  func testLegacyLiteralLookupPreservesInvalidAndAmbiguousStoredValues() async {
    let repository = BrandSearchIndexRepository()
    let values = ["old-Code!", "123", "0012345678904", "01234565", "---"]
    let sources = values.enumerated().map {
      document(id: $0.offset, name: "Legacy \($0.offset)", barcodes: [$0.element])
    }
    for (index, query) in values.enumerated() {
      let result = await repository.search(query: query, documents: sources)
      XCTAssertEqual(result.results.map(\.id), [sources[index].id], query)
    }
    for query in ["oldCode", "00012345678904", "00000001234565", "00012345000065"] {
      let result = await repository.search(query: query, documents: sources)
      XCTAssertTrue(result.results.isEmpty, query)
    }
  }

  func testKnownUPCEAndEAN8StayDistinctWhileUnlabelledLookupShowsAllLiteralOwners() async {
    let repository = BrandSearchIndexRepository()
    let raw = "01234565" // Valid under both formats, with different expanded identities.
    let ean = document(id: 1, name: "EAN", verifiedBarcodes: [verified(raw, .ean8)])
    let upc = document(id: 2, name: "UPC", verifiedBarcodes: [verified(raw, .upce)])
    let legacy = document(id: 3, name: "Unlabelled", barcodes: [raw])
    let sources = [ean, upc, legacy]
    for (format, expected) in [(RetailBarcodeSymbology.ean8, ean), (.upce, upc)] {
      let result = await repository.search(query: raw, documents: sources, barcodeSymbology: format)
      XCTAssertEqual(result.results.map(\.id), [expected.id])
      XCTAssertNil(result.barcodeConflict)
    }
    let unlabelled = await repository.search(query: raw, documents: sources)
    XCTAssertEqual(unlabelled.results.count, 3)
    XCTAssertEqual(unlabelled.barcodeConflict?.results.count, 3)
    let expanded = await repository.search(query: "012345000065", documents: sources)
    XCTAssertEqual(expanded.results.map(\.id), [upc.id])
  }

  func testKnownFormatLookupNeverFallsBackToLegacyOrText() async {
    let repository = BrandSearchIndexRepository()
    let sources = [document(id: 1, name: "0012345678904", barcodes: ["0012345678904"])]
    let strict = await repository.search(query: "0012345678904", documents: sources, barcodeSymbology: .ean13)
    XCTAssertTrue(strict.results.isEmpty)
    let text = await repository.search(query: "0012345678904", documents: sources)
    XCTAssertEqual(text.results.map(\.id), [sources[0].id])
  }

  func testKnownSymbologyChangeInvalidatesTheBrandIndex() async {
    let repository = BrandSearchIndexRepository()
    let ean = document(id: 1, name: "Owner", verifiedBarcodes: [verified("01234565", .ean8)])
    let upc = document(id: 1, name: "Owner", verifiedBarcodes: [verified("01234565", .upce)])
    let first = await repository.search(query: "00000001234565", documents: [ean])
    XCTAssertEqual(first.results.count, 1)
    let changed = await repository.search(query: "00000001234565", documents: [upc])
    XCTAssertTrue(changed.results.isEmpty)
    let count = await repository.buildCount(for: .monsterEnergy)
    XCTAssertEqual(count, 2)
  }

  private func verified(_ value: String, _ symbology: RetailBarcodeSymbology) -> VerifiedBarcode {
    VerifiedBarcode(value: value, symbology: symbology.rawValue, market: "GB", verifiedOn: "2026-10-04")
  }

  func testDuplicateDurableRecordIdentityCanRemainVisibleButNonRoutable() async {
    let repository = BrandSearchIndexRepository()
    let backupID = UUID(uuidString: "00000000-0000-0000-0000-000000000052")!
    let first = BrandSearchDocument(
      identity: .ambiguousRecord(brandID: .monsterEnergy, backupID: backupID, occurrence: 0),
      kind: .trackedDrink,
      canonicalName: "Duplicate",
      aliases: [],
      brandTerms: ["Monster Energy"],
      detailTerms: [],
      privateTerms: [],
      barcodes: [],
      isCollected: true,
      isFavourite: false
    )
    let second = BrandSearchDocument(
      identity: .ambiguousRecord(brandID: .monsterEnergy, backupID: backupID, occurrence: 1),
      kind: .trackedDrink,
      canonicalName: "Duplicate",
      aliases: [],
      brandTerms: ["Monster Energy"],
      detailTerms: [],
      privateTerms: [],
      barcodes: [],
      isCollected: true,
      isFavourite: false
    )

    let response = await repository.search(query: "Duplicate", documents: [first, second])
    XCTAssertEqual(response.results.count, 2)
    XCTAssertTrue(response.results.allSatisfy { $0.route == nil })
  }

  func testIndexCacheInvalidatesOnlyTheChangedBrandPartition() async {
    let repository = BrandSearchIndexRepository()
    let monster = document(id: 1, brandID: .monsterEnergy, name: "Monster")
    let redBull = document(id: 2, brandID: .redBull, name: "Red Bull")
    _ = await repository.search(query: "drink", documents: [monster, redBull])

    let changedRedBull = document(
      id: 2,
      brandID: .redBull,
      name: "Red Bull",
      privateTerms: ["Changed private note"]
    )
    _ = await repository.search(query: "changed", documents: [monster, changedRedBull])
    let firstMonsterCount = await repository.buildCount(for: .monsterEnergy)
    let firstRedBullCount = await repository.buildCount(for: .redBull)
    XCTAssertEqual(firstMonsterCount, 1)
    XCTAssertEqual(firstRedBullCount, 2)

    // Reusing the same immutable values proves a warm query does not rebuild either partition.
    _ = await repository.search(query: "red", documents: [monster, changedRedBull])
    let warmMonsterCount = await repository.buildCount(for: .monsterEnergy)
    let warmRedBullCount = await repository.buildCount(for: .redBull)
    XCTAssertEqual(warmMonsterCount, 1)
    XCTAssertEqual(warmRedBullCount, 2)
  }

  func testExplicitInvalidationRebuildsMemoryOnlyIndex() async {
    let repository = BrandSearchIndexRepository()
    let source = document(id: 1, name: "Original")
    _ = await repository.search(query: "Original", documents: [source])
    await repository.invalidate(brandID: .monsterEnergy)
    _ = await repository.search(query: "Original", documents: [source])
    let buildCount = await repository.buildCount(for: .monsterEnergy)
    XCTAssertEqual(buildCount, 2)
  }

  func testUnknownBrandIdentityIsPreservedWhenExplicitlySearched() async {
    let repository = BrandSearchIndexRepository()
    let unknown = BrandID(rawValue: "future-energy")
    let source = document(id: 1, brandID: unknown, name: "Future Drink")

    let response = await repository.search(query: "Future", documents: [source])
    XCTAssertEqual(response.results.map(\.brandID), [unknown])
    guard let route = response.results.first?.route,
      case .drink(let brandID, _) = route
    else {
      return XCTFail("Expected a stable tracked-drink route.")
    }
    XCTAssertEqual(brandID, unknown)
  }

  func testAllEnabledSearchIncludesHiddenBrandAndExcludesDisabledBrand() async {
    let repository = BrandCollectionResultsRepository()
    let monster = record(brandID: .monsterEnergy, name: "Monster", notes: "ordinary")
    let redBull = record(brandID: .redBull, name: "Red Bull", notes: "hidden private note")
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    preferences.setVisibleInFridge(false, for: .redBull)

    let hiddenResult = await repository.results(
      scope: .allEnabled,
      preferences: preferences,
      records: [monster, redBull],
      cataloguePacks: [:],
      catalogueErrorsByBrand: [:],
      filter: BrandCollectionFilter(),
      searchText: "hidden private"
    )
    XCTAssertEqual(hiddenResult.visibleEntries.map(\.brandID), [.redBull])

    preferences.setEnabled(false, for: .redBull)
    let disabledResult = await repository.results(
      scope: .allEnabled,
      preferences: preferences,
      records: [monster, redBull],
      cataloguePacks: [:],
      catalogueErrorsByBrand: [:],
      filter: BrandCollectionFilter(),
      searchText: "hidden private"
    )
    XCTAssertTrue(disabledResult.visibleEntries.isEmpty)
  }

  func testCapabilityReconciliationRemovesUnavailableCatalogueFilters() {
    var filter = BrandCollectionFilter()
    filter.availabilities = [.seasonal]
    filter.includesUntracked = false

    let reconciled = filter.reconciled(
      scope: .brand(.redBull),
      availableBrandIDs: [.redBull],
      availableAvailabilities: [],
      hasCatalogueEntries: false
    )
    XCTAssertTrue(reconciled.availabilities.isEmpty)
    XCTAssertTrue(reconciled.includesUntracked)
    XCTAssertEqual(reconciled.activeFilterCount, 0)
  }

  func testCancelledSearchPublishesNoStaleResults() async {
    let repository = BrandSearchIndexRepository()
    let documents = (0..<2_000).map { index in
      document(id: index, name: "Synthetic \(index)")
    }
    let task = Task {
      await repository.search(query: "synthetic", documents: documents)
    }
    task.cancel()
    let response = await task.value
    XCTAssertTrue(response.results.isEmpty)
  }

  func testTwoBrandWarmSearchP95StaysBelowReleaseGate() async {
    let repository = BrandSearchIndexRepository()
    let documents = (0..<1_000).map { index in
      document(
        id: index,
        brandID: index.isMultiple(of: 2) ? .monsterEnergy : .redBull,
        name: "Synthetic drink \(index)",
        aliases: ["Alias \(index)"],
        privateTerms: ["Private note \(index)"]
      )
    }
    _ = await repository.search(query: "synthetic", documents: documents)

    var samples: [TimeInterval] = []
    for index in 0..<20 {
      let start = CFAbsoluteTimeGetCurrent()
      _ = await repository.search(query: "synthetic \(index)", documents: documents)
      samples.append(CFAbsoluteTimeGetCurrent() - start)
    }
    let p95 = samples.sorted()[18]
    print("PERF BrandSearch two-brand 1,000-record warm-query p95=\(p95)s")
    XCTAssertLessThan(p95, 0.250, "Two-brand warm search p95 was \(p95)s")
  }

  private func document(
    id: Int,
    brandID: BrandID = .monsterEnergy,
    name: String,
    aliases: [String] = [],
    detailTerms: [String] = [],
    privateTerms: [String] = [],
    barcodes: [String] = [],
    verifiedBarcodes: [VerifiedBarcode] = []
  ) -> BrandSearchDocument {
    let backupID = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", id + 1))!
    let brand = BrandRegistry.legacyCompatibility.definition(for: brandID)
    return BrandSearchDocument(
      identity: .record(brandID: brandID, backupID: backupID),
      kind: .trackedDrink,
      canonicalName: name,
      aliases: aliases,
      brandTerms: [brandID.rawValue, brand?.displayName, brand?.shortDisplayName]
        .compactMap { $0 } + (brand?.aliases ?? []),
      detailTerms: detailTerms,
      privateTerms: privateTerms,
      barcodes: barcodes,
      isCollected: true,
      isFavourite: false,
      verifiedBarcodes: verifiedBarcodes
    )
  }

  private func record(
    brandID: BrandID,
    name: String,
    notes: String
  ) -> BrandCollectionRecordSnapshot {
    BrandCollectionRecordSnapshot(
      brandID: brandID,
      backupID: UUID(),
      name: name,
      status: .drank,
      hasNotes: !notes.isEmpty,
      notes: notes
    )
  }
}
