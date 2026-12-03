import XCTest

@testable import Sipped

final class BrandCollectionTests: XCTestCase {
  func testFilterScrollRestorationMapsTopMiddleAndBottomToResultEntries() {
    // The index policy is independent of card height and can be exercised without simulator UI.
    XCTAssertEqual(BrandCollectionScrollRestoration.targetIndex(progress: 0, entryCount: 9), 0)
    XCTAssertEqual(BrandCollectionScrollRestoration.targetIndex(progress: 0.5, entryCount: 9), 4)
    XCTAssertEqual(BrandCollectionScrollRestoration.targetIndex(progress: 1, entryCount: 9), 8)
  }

  func testFilterScrollRestorationHandlesShortEmptyAndOutOfRangeProgress() {
    // Short results settle at the top; invalid empty targets are ignored and progress is clamped.
    XCTAssertNil(BrandCollectionScrollRestoration.targetIndex(progress: 0.5, entryCount: 0))
    XCTAssertEqual(BrandCollectionScrollRestoration.targetIndex(progress: 1, entryCount: 1), 0)
    XCTAssertEqual(BrandCollectionScrollRestoration.targetIndex(progress: -1, entryCount: 5), 0)
    XCTAssertEqual(BrandCollectionScrollRestoration.targetIndex(progress: 2, entryCount: 5), 4)
  }

  func testSupportedRedBullCatalogueIsUserManagedAndNeverCallsLoader() async {
    let tracker = LockedCatalogueLoads()
    let repository = CatalogueRepository(loader: { brandID in
      tracker.record(brandID)
      throw CataloguePackLoaderError.catalogueUnavailable(brandID)
    })

    let load = await repository.load(
      scope: .brand(.redBull),
      preferences: enabledPreferences()
    )

    XCTAssertTrue(tracker.snapshot().isEmpty)
    XCTAssertTrue(load.packsByBrand.isEmpty)
    XCTAssertEqual(load.statesByBrand[.redBull], .userManaged)
  }

  func testCatalogueRepositoryLoadsOnlyRequestedBundledBrandAndCachesValidatedPack() async throws {
    let tracker = LockedCatalogueLoads()
    let brandID = BrandID(rawValue: "future-energy")
    let pack = catalogue(brandID: brandID, drinks: [drink(id: "original", name: "Original")])
    let repository = CatalogueRepository(registry: try bundledRegistry(brandID: brandID), loader: {
      loadedBrandID in
      tracker.record(loadedBrandID)
      return pack
    })

    let first = await repository.load(
      scope: .brand(brandID),
      preferences: enabledPreferences(including: brandID)
    )
    let second = await repository.load(
      scope: .brand(brandID),
      preferences: enabledPreferences(including: brandID)
    )

    XCTAssertEqual(tracker.snapshot(), [brandID])
    XCTAssertEqual(first.packsByBrand[brandID], pack)
    XCTAssertEqual(second.packsByBrand[brandID], pack)
  }

  func testCatalogueRepositoryRejectsPackLoadedUnderWrongBrand() async throws {
    let brandID = BrandID(rawValue: "future-energy")
    let wrongPack = catalogue(
      brandID: .monsterEnergy,
      drinks: [drink(id: "original", name: "Original")]
    )
    let repository = CatalogueRepository(
      registry: try bundledRegistry(brandID: brandID),
      loader: { _ in wrongPack }
    )

    let load = await repository.load(
      scope: .brand(brandID),
      preferences: enabledPreferences(including: brandID)
    )

    XCTAssertNil(load.packsByBrand[brandID])
    guard case .failed = load.statesByBrand[brandID] else {
      return XCTFail("A wrong-brand pack must fail closed.")
    }
  }

  func testCatalogueDefinitionsAppearWithoutCreatingTrackingRecords() {
    let pack = catalogue(
      brandID: .redBull,
      drinks: (0..<25).map { drink(id: "drink-\($0)", name: "Drink \($0)") }
    )
    let overlay = BrandCollectionOverlayBuilder.build(
      scope: .brand(.redBull),
      preferences: enabledPreferences(),
      records: [],
      cataloguePacks: [.redBull: pack]
    )

    XCTAssertEqual(pack.drinks.count, 25)
    XCTAssertEqual(overlay.entries.count, 25)
    XCTAssertTrue(overlay.entries.allSatisfy { $0.record == nil })
    XCTAssertEqual(overlay.progress.first?.trackedCount, 0)
  }

  func testExactDrinkKeyOverlaysRecordsAndPreservesDuplicateTrackingRows() {
    let definition = drink(id: "same-name", name: "Original")
    let pack = catalogue(brandID: .redBull, drinks: [definition])
    let first = record(
      brandID: .redBull,
      backupID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
      catalogueID: definition.id,
      name: "Original",
      status: .drank
    )
    let second = record(
      brandID: .redBull,
      backupID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
      catalogueID: definition.id,
      name: "Original",
      status: .wishlist
    )

    let overlay = BrandCollectionOverlayBuilder.build(
      scope: .brand(.redBull),
      preferences: enabledPreferences(),
      records: [first, second],
      cataloguePacks: [.redBull: pack]
    )

    XCTAssertEqual(overlay.entries.count, 2)
    XCTAssertEqual(Set(overlay.entries.compactMap(\.record?.backupID)), [first.backupID, second.backupID])
    XCTAssertEqual(overlay.entries.filter(\.isAdditionalRecordForCatalogueDrink).count, 1)
  }

  func testDuplicateBackupIDsRemainVisibleWithDistinctNonRoutableEntryIDs() {
    let duplicateID = UUID()
    let definition = drink(id: "original", name: "Original")
    let pack = catalogue(brandID: .redBull, drinks: [definition])
    let linked = record(
      brandID: .redBull,
      backupID: duplicateID,
      catalogueID: definition.id,
      name: "Linked duplicate",
      status: .drank
    )
    let custom = record(
      brandID: .redBull,
      backupID: duplicateID,
      name: "Custom duplicate",
      status: .wishlist
    )

    let overlay = BrandCollectionOverlayBuilder.build(
      scope: .brand(.redBull),
      preferences: enabledPreferences(),
      records: [linked, custom],
      cataloguePacks: [.redBull: pack]
    )

    XCTAssertEqual(overlay.entries.count, 2)
    XCTAssertEqual(Set(overlay.entries.map(\.id)).count, 2)
    XCTAssertTrue(overlay.entries.allSatisfy(\.hasAmbiguousRecordIdentity))
    XCTAssertEqual(Set(overlay.entries.compactMap(\.record?.name)), ["Linked duplicate", "Custom duplicate"])
  }

  @MainActor
  func testLiveRecordIndexResolvesExactDuplicateWithoutMakingDurableRouteUnique() throws {
    let duplicateID = UUID()
    let first = Can(
      name: "First duplicate",
      backupID: duplicateID,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let second = Can(
      name: "Second duplicate",
      backupID: duplicateID,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let index = BrandCollectionLiveRecordIndex(cans: [first, second])
    let snapshot = BrandCollectionRecordSnapshot(can: second, hasPhoto: false)
    let entry = BrandCollectionEntry(
      id: .ambiguousRecord(
        brandID: .monsterEnergy,
        backupID: duplicateID,
        occurrence: 1
      ),
      brandID: .monsterEnergy,
      definition: nil,
      record: snapshot,
      isAdditionalRecordForCatalogueDrink: false
    )

    XCTAssertTrue(try XCTUnwrap(index.record(for: entry)) === second)
    // Deep links still carry only brand plus backup ID, so duplicate durable routes remain closed.
    XCTAssertNil(uniqueTrackingRecord(
      brandID: .monsterEnergy,
      backupID: duplicateID,
      in: [first, second]
    ))
  }

  @MainActor
  func testRecordSnapshotUsesLightweightPhotoPresenceInsteadOfImagePayload() {
    let can = Can(
      name: "Photo-heavy record",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      photoData: Data(repeating: 0xAB, count: 2_000_000)
    )

    // The caller's predicate-derived membership is authoritative. Snapshot construction therefore
    // does not need to inspect or copy the large external-storage payload to answer this filter.
    XCTAssertEqual(BrandCollectionRecordSnapshot(can: can, hasPhoto: false).hasPhoto, false)
    XCTAssertEqual(BrandCollectionRecordSnapshot(can: can, hasPhoto: true).hasPhoto, true)
  }

  func testSameNameAcrossBrandsNeverCrossMatches() {
    let monster = record(
      brandID: .monsterEnergy,
      catalogueID: "original",
      name: "Original",
      status: .drank
    )
    let redBullPack = catalogue(
      brandID: .redBull,
      drinks: [drink(id: "original", name: "Original")]
    )

    let overlay = BrandCollectionOverlayBuilder.build(
      scope: .allEnabled,
      preferences: enabledPreferences(),
      records: [monster],
      cataloguePacks: [.redBull: redBullPack]
    )

    XCTAssertEqual(overlay.entries.count, 2)
    XCTAssertNotEqual(overlay.entries[0].brandID, overlay.entries[1].brandID)
    XCTAssertEqual(overlay.entries.first(where: { $0.brandID == .redBull })?.record, nil)
  }

  func testAllEnabledIncludesHiddenBrandsAndExcludesDisabledBrands() {
    var preferences = enabledPreferences()
    preferences.setVisibleInFridge(false, for: .redBull)
    let disabled = BrandID(rawValue: "disabled-brand")
    preferences.brands.append(BrandPreference(
      brandIDRaw: disabled.rawValue,
      isEnabled: false,
      isVisibleInFridge: false,
      logicalOrder: 2
    ))
    let records = [
      record(brandID: .monsterEnergy, name: "Monster", status: .drank),
      record(brandID: .redBull, name: "Hidden Red Bull", status: .wishlist),
      record(brandID: disabled, name: "Disabled", status: .bought),
    ]

    let overlay = BrandCollectionOverlayBuilder.build(
      scope: .allEnabled,
      preferences: preferences,
      records: records,
      cataloguePacks: [:]
    )

    XCTAssertEqual(Set(overlay.entries.map(\.brandID)), [.monsterEnergy, .redBull])
    XCTAssertFalse(overlay.entries.contains { $0.brandID == disabled })
  }

  func testBrokenCatalogueReferencesAndCustomRecordsRemainVisible() {
    let dangling = record(
      brandID: .redBull,
      catalogueID: "removed-product",
      name: "Imported record",
      status: .bought
    )
    let custom = record(brandID: .redBull, name: "My custom drink", status: .wishlist)
    let pack = catalogue(brandID: .redBull, drinks: [drink(id: "original", name: "Original")])

    let overlay = BrandCollectionOverlayBuilder.build(
      scope: .brand(.redBull),
      preferences: enabledPreferences(),
      records: [dangling, custom],
      cataloguePacks: [.redBull: pack]
    )

    XCTAssertEqual(overlay.entries.count, 3)
    XCTAssertEqual(overlay.progress.first?.customRecordCount, 2)
    XCTAssertTrue(overlay.entries.contains { $0.record?.backupID == dangling.backupID })
    XCTAssertTrue(overlay.entries.contains { $0.record?.backupID == custom.backupID })
  }

  func testCatalogueBackedProgressKeepsTrackedAndDrankRecordTotals() {
    let current = drink(id: "current", name: "Current")
    let discontinued = drink(id: "old", name: "Old", availability: .discontinued)
    let pack = catalogue(brandID: .redBull, drinks: [current, discontinued])
    let records = [
      record(brandID: .redBull, catalogueID: current.id, name: current.factualName, status: .drank),
      record(brandID: .redBull, catalogueID: current.id, name: current.factualName, status: .drank),
      record(brandID: .redBull, catalogueID: discontinued.id, name: discontinued.factualName, status: .drank),
      record(brandID: .redBull, name: "Custom", status: .drank),
    ]

    let progress = BrandCollectionOverlayBuilder.build(
      scope: .brand(.redBull),
      preferences: enabledPreferences(),
      records: records,
      cataloguePacks: [.redBull: pack]
    ).progress.first

    // Installed definitions do not change the user-owned record totals shown in Collection.
    XCTAssertEqual(progress?.trackedCount, 4)
    XCTAssertEqual(progress?.drankCount, 4)
    XCTAssertEqual(progress?.customRecordCount, 1)
  }

  func testUserManagedBrandProgressUsesTrackedAndDrankRecordTotals() {
    let records = [
      record(brandID: .monsterEnergy, name: "One", status: .drank),
      record(brandID: .monsterEnergy, name: "Two", status: .wishlist),
    ]
    let progress = BrandCollectionOverlayBuilder.build(
      scope: .brand(.monsterEnergy),
      preferences: enabledPreferences(),
      records: records,
      cataloguePacks: [:]
    ).progress.first

    XCTAssertEqual(progress?.trackedCount, 2)
    XCTAssertEqual(progress?.drankCount, 1)
  }

  func testFiltersReconcileScopeAndApplyCatalogueAwareCriteria() {
    let definition = drink(id: "seasonal", name: "Summer", availability: .seasonal)
    let tracked = BrandCollectionEntry(
      id: .record(brandID: .redBull, backupID: UUID()),
      brandID: .redBull,
      definition: definition,
      record: record(
        brandID: .redBull,
        catalogueID: definition.id,
        name: "Summer",
        status: .drank,
        isFavourite: true
      ),
      isAdditionalRecordForCatalogueDrink: false
    )
    let untracked = BrandCollectionEntry(
      id: .catalogue(DrinkKey(brandID: .monsterEnergy, catalogueDrinkID: "summer")),
      brandID: .monsterEnergy,
      definition: definition,
      record: nil,
      isAdditionalRecordForCatalogueDrink: false
    )
    var filter = BrandCollectionFilter()
    filter.brandIDs = [.redBull]
    filter.statuses = [.drank]
    filter.availabilities = [.seasonal]
    filter.favouritesOnly = true

    XCTAssertEqual(filter.apply(to: [untracked, tracked]).map(\.id), [tracked.id])
    XCTAssertTrue(filter.reconciled(scope: .brand(.redBull), availableBrandIDs: [.redBull]).brandIDs.isEmpty)
  }

  func testTrackingFiltersPreserveRatingBuyAgainTagsAndDateCriteria() {
    let drankDate = Date(timeIntervalSince1970: 1_750_000_000)
    let record = BrandCollectionRecordSnapshot(
      brandID: .redBull,
      backupID: UUID(),
      name: "Tagged drink",
      status: .drank,
      buyAgainRaw: BuyAgain.yes.rawValue,
      rating: 4,
      flavourNames: ["Berry"],
      editionNames: ["Summer"],
      specialTagNames: ["UK"],
      dateDrank: drankDate
    )
    let entry = BrandCollectionEntry(
      id: .record(brandID: .redBull, backupID: record.backupID),
      brandID: .redBull,
      definition: nil,
      record: record,
      isAdditionalRecordForCatalogueDrink: false
    )
    var filter = BrandCollectionFilter()
    filter.buyAgainRaw = BuyAgain.yes.rawValue
    filter.minimumRating = 4
    filter.flavourTokens = [BrandCollectionTagToken(brandID: .redBull, name: "Berry")]
    filter.editionTokens = [BrandCollectionTagToken(brandID: .redBull, name: "Summer")]
    filter.specialTagNames = ["UK"]
    filter.dateDrankAfter = drankDate.addingTimeInterval(-60)
    filter.dateDrankBefore = drankDate.addingTimeInterval(60)

    XCTAssertEqual(filter.apply(to: [entry]).map(\.id), [entry.id])
    filter.minimumRating = 5
    XCTAssertTrue(filter.apply(to: [entry]).isEmpty)
  }

  func testMissingDataFilterWaitsForResolvedPhotoPresence() {
    func entry(name: String, hasPhoto: Bool?) -> BrandCollectionEntry {
      let record = BrandCollectionRecordSnapshot(
        brandID: .redBull,
        backupID: UUID(),
        name: name,
        status: .drank,
        rating: 4,
        hasPhoto: hasPhoto,
        hasStory: true,
        hasNotes: true
      )
      return BrandCollectionEntry(
        id: .record(brandID: .redBull, backupID: record.backupID),
        brandID: .redBull,
        definition: nil,
        record: record,
        isAdditionalRecordForCatalogueDrink: false
      )
    }
    let unknown = entry(name: "Unknown", hasPhoto: nil)
    let complete = entry(name: "Complete", hasPhoto: true)
    let missing = entry(name: "Missing", hasPhoto: false)
    var filter = BrandCollectionFilter()
    filter.missingDataOnly = true

    // Unknown presence is never guessed to be missing; production resolves the predicate-derived
    // membership before publishing a Missing Data result.
    XCTAssertEqual(filter.apply(to: [unknown, complete, missing]).map(\.id), [missing.id])
  }

  func testDefaultSortShowsMostRecentlyDrunkCansBeforeMissingDates() {
    // A catalogue-only row exercises the nil-date path that must remain below tracked drinks.
    let undated = BrandCollectionEntry(
      id: .catalogue(DrinkKey(brandID: .redBull, catalogueDrinkID: "undated")),
      brandID: .redBull,
      definition: drink(id: "undated", name: "Undated"),
      record: nil,
      isAdditionalRecordForCatalogueDrink: false
    )
    let older = BrandCollectionRecordSnapshot(
      brandID: .redBull,
      backupID: UUID(),
      name: "Older",
      status: .drank,
      dateDrank: Date(timeIntervalSince1970: 100)
    )
    let newer = BrandCollectionRecordSnapshot(
      brandID: .redBull,
      backupID: UUID(),
      name: "Newer",
      status: .drank,
      dateDrank: Date(timeIntervalSince1970: 200)
    )
    let tracked = [older, newer].map { record in
      BrandCollectionEntry(
        id: .record(brandID: record.brandID, backupID: record.backupID),
        brandID: record.brandID,
        definition: nil,
        record: record,
        isAdditionalRecordForCatalogueDrink: false
      )
    }

    let filter = BrandCollectionFilter()

    XCTAssertEqual(filter.sortField, .dateDrank)
    XCTAssertEqual(filter.sortDirection, .descending)
    XCTAssertEqual(
      filter.apply(to: [undated] + tracked).map(\.displayName),
      ["Newer", "Older", "Undated"]
    )
  }

  func testTextureAndContextFiltersUseTrackedCanMetadata() {
    let matchingRecord = BrandCollectionRecordSnapshot(
      brandID: .redBull,
      backupID: UUID(),
      name: "Textured gaming drink",
      status: .drank,
      hasStory: true,
      hasTexture: true,
      occasionNames: ["Gaming"]
    )
    let otherRecord = BrandCollectionRecordSnapshot(
      brandID: .redBull,
      backupID: UUID(),
      name: "Smooth relaxed drink",
      status: .drank,
      moodNames: ["Relaxed"]
    )
    let noStoryRecord = BrandCollectionRecordSnapshot(
      brandID: .redBull,
      backupID: UUID(),
      name: "No printed story",
      status: .drank,
      hasStory: false,
      storyApplies: false
    )
    let entries = [matchingRecord, otherRecord, noStoryRecord].map { record in
      BrandCollectionEntry(
        id: .record(brandID: record.brandID, backupID: record.backupID),
        brandID: record.brandID,
        definition: nil,
        record: record,
        isAdditionalRecordForCatalogueDrink: false
      )
    }
    var filter = BrandCollectionFilter()
    filter.textureFilter = .hasValue
    filter.storyFilter = .hasValue
    filter.contextTagNames = ["Gaming"]

    XCTAssertEqual(filter.apply(to: entries).map(\.displayName), ["Textured gaming drink"])

    // The inverse choice returns only tracked cans whose saved texture value is false.
    filter.textureFilter = .hasNoValue
    filter.storyFilter = .hasNoValue
    filter.contextTagNames.removeAll()
    XCTAssertEqual(filter.apply(to: entries).map(\.displayName), ["Smooth relaxed drink"])

    // A can explicitly marked as having no printed story is neither Has nor Missing Story.
    filter.textureFilter = .any
    filter.storyFilter = .hasValue
    XCTAssertEqual(filter.apply(to: entries).map(\.displayName), ["Textured gaming drink"])

    // Scope reconciliation removes selections that are no longer available or supported.
    let reconciled = filter.reconciled(
      scope: .brand(.redBull),
      availableBrandIDs: [.redBull],
      availableContextTagNames: ["Relaxed"],
      supportsTextureFilter: false,
      supportsStoryFilter: false
    )
    XCTAssertTrue(reconciled.contextTagNames.isEmpty)
    XCTAssertEqual(reconciled.textureFilter, .any)
    XCTAssertEqual(reconciled.storyFilter, .any)
  }

  func testFilterNamesCombineCapitalisationVariantsAndMatchAllRecords() {
    // Variants from different records must produce one choice without rewriting either record.
    XCTAssertEqual(BrandCollectionFilterNames.options(["calm", "Calm", "Relaxing", "relaxing"]), ["Calm", "Relaxing"])
    let records = ["calm", "Calm"].map { name in
      BrandCollectionRecordSnapshot(
        brandID: .redBull, backupID: UUID(), name: name, status: .drank,
        occasionNames: [name], flavourNames: [name], editionNames: [name], specialTagNames: [name]
      )
    }
    let entries = records.map { record in
      BrandCollectionEntry(id: .record(brandID: record.brandID, backupID: record.backupID),
        brandID: record.brandID, definition: nil, record: record,
        isAdditionalRecordForCatalogueDrink: false)
    }
    var filter = BrandCollectionFilter()
    filter.contextTagNames = ["Calm"]
    filter.specialTagNames = ["Calm"]
    filter.flavourTokens = [.init(brandID: .redBull, name: "Calm")]
    filter.editionTokens = [.init(brandID: .redBull, name: "Calm")]
    XCTAssertEqual(Set(filter.apply(to: entries).map(\.displayName)), ["Calm", "calm"])
    XCTAssertEqual(Set([BrandCollectionTagToken(brandID: .redBull, name: "Calm"),
                        BrandCollectionTagToken(brandID: .redBull, name: "calm")]).count, 1)
    let reconciled = filter.reconciled(scope: .brand(.redBull), availableBrandIDs: [.redBull],
      availableFlavourTokens: [.init(brandID: .redBull, name: "calm")],
      availableEditionTokens: [.init(brandID: .redBull, name: "calm")],
      availableContextTagNames: ["calm"])
    XCTAssertEqual(reconciled.contextTagNames, ["Calm"])
    XCTAssertEqual(reconciled.flavourTokens.count, 1)
    XCTAssertEqual(reconciled.editionTokens.count, 1)
  }

  func testEqualFlavourNamesRemainBrandQualifiedInCombinedFilters() {
    let monsterRecord = BrandCollectionRecordSnapshot(
      brandID: .monsterEnergy,
      backupID: UUID(),
      name: "Monster berry",
      status: .drank,
      flavourNames: ["Berry"]
    )
    let redBullRecord = BrandCollectionRecordSnapshot(
      brandID: .redBull,
      backupID: UUID(),
      name: "Red Bull berry",
      status: .drank,
      flavourNames: ["Berry"]
    )
    let entries = [monsterRecord, redBullRecord].map { record in
      BrandCollectionEntry(
        id: .record(brandID: record.brandID, backupID: record.backupID),
        brandID: record.brandID,
        definition: nil,
        record: record,
        isAdditionalRecordForCatalogueDrink: false
      )
    }
    var filter = BrandCollectionFilter()
    filter.flavourTokens = [BrandCollectionTagToken(brandID: .redBull, name: "Berry")]

    XCTAssertEqual(filter.apply(to: entries).map(\.brandID), [.redBull])
  }

  func testCombinedResultCacheInvalidatesOnlyChangedBrandComponent() async {
    let repository = BrandCollectionResultsRepository()
    let preferences = enabledPreferences()
    let monster = record(brandID: .monsterEnergy, name: "Monster", status: .drank)
    let redBull = record(brandID: .redBull, name: "Red Bull", status: .wishlist)

    let first = await repository.results(
      scope: .allEnabled,
      preferences: preferences,
      records: [monster, redBull],
      cataloguePacks: [:],
      catalogueErrorsByBrand: [:],
      filter: BrandCollectionFilter(),
      searchText: ""
    )
    let unchanged = await repository.results(
      scope: .allEnabled,
      preferences: preferences,
      records: [monster, redBull],
      cataloguePacks: [:],
      catalogueErrorsByBrand: [:],
      filter: BrandCollectionFilter(),
      searchText: ""
    )
    XCTAssertFalse(first.wasCacheHit)
    XCTAssertTrue(unchanged.wasCacheHit)
    let changedRedBull = record(
      brandID: .redBull,
      backupID: redBull.backupID,
      name: "Changed Red Bull",
      status: .wishlist
    )
    _ = await repository.results(
      scope: .allEnabled,
      preferences: preferences,
      records: [monster, changedRedBull],
      cataloguePacks: [:],
      catalogueErrorsByBrand: [:],
      filter: BrandCollectionFilter(),
      searchText: ""
    )

    let monsterBuildCount = await repository.buildCount(for: .monsterEnergy)
    let redBullBuildCount = await repository.buildCount(for: .redBull)
    XCTAssertEqual(monsterBuildCount, 1)
    XCTAssertEqual(redBullBuildCount, 2)
  }

  func testCombinedSearchUsesSavedCustomBrandNameAndInvalidatesAfterRename() async throws {
    let repository = BrandCollectionResultsRepository()
    var preferences = BrandPreferencesDocument.newInstallDocument()
    let aurora = try preferences.addBrand(.init(name: "Aurora Energy"))
    let summit = try preferences.addBrand(.init(name: "Summit Charge"))
    let lime = record(brandID: aurora, name: "Lime Soda", status: .drank)
    let cherry = record(brandID: summit, name: "Cherry Fizz", status: .drank)

    func search(_ query: String, in current: BrandPreferencesDocument) async -> BrandCollectionComputedResults {
      await repository.results(scope: .allEnabled, preferences: current, records: [lime, cherry],
        cataloguePacks: [:], catalogueErrorsByBrand: [:], filter: .init(), searchText: query)
    }

    // Prime both the old-name hit and the future-name miss for the same stable drink.
    let oldName = await search("Aurora Energy", in: preferences)
    let newNameBeforeRename = await search("Northern Lights", in: preferences)
    let otherBrand = await search("Summit Charge", in: preferences)
    XCTAssertEqual(oldName.visibleEntries.map(\.id), [.record(brandID: aurora, backupID: lime.backupID)])
    XCTAssertTrue(newNameBeforeRename.visibleEntries.isEmpty)
    XCTAssertEqual(otherBrand.visibleEntries.map(\.id), [.record(brandID: summit, backupID: cherry.backupID)])

    try preferences.updateBrand(aurora, with: .init(name: "Northern Lights"))
    let oldNameAfterRename = await search("Aurora Energy", in: preferences)
    let newName = await search("Northern Lights", in: preferences)
    XCTAssertTrue(oldNameAfterRename.visibleEntries.isEmpty)
    XCTAssertEqual(newName.visibleEntries.map(\.id), oldName.visibleEntries.map(\.id))
    let unchangedOverlayBuildCount = await repository.buildCount(for: aurora)
    XCTAssertEqual(unchangedOverlayBuildCount, 1)
  }

  func testBeforeDateIncludesTheWholeSelectedCalendarDay() {
    let calendar = Calendar(identifier: .gregorian)
    let selectedDay = Date(timeIntervalSince1970: 1_750_032_000)
    let start = calendar.startOfDay(for: selectedDay)
    let lateSameDay = calendar.date(byAdding: .hour, value: 23, to: start)!
    let record = BrandCollectionRecordSnapshot(
      brandID: .redBull,
      backupID: UUID(),
      name: "Late drink",
      status: .drank,
      dateDrank: lateSameDay
    )
    let entry = BrandCollectionEntry(
      id: .record(brandID: .redBull, backupID: record.backupID),
      brandID: .redBull,
      definition: nil,
      record: record,
      isAdditionalRecordForCatalogueDrink: false
    )
    var filter = BrandCollectionFilter()
    filter.dateDrankBefore = start

    XCTAssertEqual(filter.apply(to: [entry]).map(\.id), [entry.id])
  }

  func testInvalidDateRangeIsExplicitlyDetected() {
    var filter = BrandCollectionFilter()
    filter.dateDrankAfter = Date(timeIntervalSince1970: 200_000)
    filter.dateDrankBefore = Date(timeIntervalSince1970: 100)

    XCTAssertTrue(filter.hasInvalidDateRange)
  }

  func testThousandRecordOverlayAndFilterStayBelowPostDebounceGate() throws {
    let pack = catalogue(
      brandID: .redBull,
      drinks: (0..<25).map { drink(id: "drink-\($0)", name: "Drink \($0)") }
    )
    let records = (0..<1_000).map { index in
      record(
        brandID: .redBull,
        catalogueID: pack.drinks[index % pack.drinks.count].id,
        name: "Synthetic drink \(index)",
        status: index.isMultiple(of: 2) ? .drank : .wishlist
      )
    }
    var samples: [TimeInterval] = []
    for _ in 0..<20 {
      let start = CFAbsoluteTimeGetCurrent()
      let overlay = BrandCollectionOverlayBuilder.build(
        scope: .brand(.redBull),
        preferences: enabledPreferences(),
        records: records,
        cataloguePacks: [.redBull: pack]
      )
      let results = BrandCollectionFilter().apply(to: overlay.entries)
      XCTAssertEqual(results.count, 1_000)
      samples.append(CFAbsoluteTimeGetCurrent() - start)
    }
    let p95 = samples.sorted()[18]
    print("PERF BrandCollection 1,000-record overlay/filter p95=\(p95)s")
    XCTAssertLessThan(p95, 0.250, "1,000-record overlay and filter p95 was \(p95)s")
  }

  private func enabledPreferences(
    including additionalBrandID: BrandID? = nil
  ) -> BrandPreferencesDocument {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    if let additionalBrandID {
      preferences.brands.append(
        BrandPreference(
          brandIDRaw: additionalBrandID.rawValue,
          isEnabled: true,
          isVisibleInFridge: false,
          logicalOrder: preferences.brands.count
        )
      )
    }
    return preferences
  }

  // A synthetic brand preserves repository coverage for future bundled providers without making
  // either supported user-managed brand depend on a shipped product list.
  private func bundledRegistry(brandID: BrandID) throws -> BrandRegistry {
    try BrandRegistry(definitions: [
      BrandDefinition(
        id: brandID,
        displayName: "Future Energy",
        defaultOrder: 0,
        readiness: .fullySupported,
        catalogueAvailability: .bundled,
        cataloguePackID: "\(brandID.rawValue):test",
        capabilities: [.bundledCatalogue],
        themeRecommendations: BrandThemeRecommendations(
          availableThemeIDs: [.classic],
          recommendedThemeID: .classic
        ),
        fallbackVisual: .unknown
      )
    ])
  }

  private func catalogue(
    brandID: BrandID,
    drinks: [DrinkDefinition]
  ) -> CataloguePack {
    CataloguePack(
      schemaVersion: 1,
      packID: "\(brandID.rawValue):test",
      brandID: brandID,
      catalogueVersion: "test",
      market: "GB",
      sourceDate: "2026-07-13",
      drinks: drinks
    )
  }

  private func drink(
    id: String,
    name: String,
    availability: DrinkAvailability = .current
  ) -> DrinkDefinition {
    DrinkDefinition(
      id: id,
      factualName: name,
      availability: availability,
      supportedSizesMillilitres: [250],
      nutrition: [
        VerifiedNutrition(
          sizeMillilitres: 250,
          caffeineMilligrams: 80,
          verifiedOn: "2026-07-13"
        )
      ],
      visualTokens: DrinkVisualTokens(silhouette: "slim-can", primaryAccentHex: "#5577B8")
    )
  }

  private func record(
    brandID: BrandID,
    backupID: UUID = UUID(),
    catalogueID: String? = nil,
    name: String,
    status: CanStatus,
    isFavourite: Bool = false
  ) -> BrandCollectionRecordSnapshot {
    BrandCollectionRecordSnapshot(
      brandID: brandID,
      backupID: backupID,
      catalogueDrinkID: catalogueID,
      name: name,
      status: status,
      isFavourite: isFavourite
    )
  }
}

// The repository loader is synchronous by design, so this tiny lock-backed recorder provides a
// Sendable test spy without weakening actor isolation or introducing timing-dependent assertions.
private nonisolated final class LockedCatalogueLoads: @unchecked Sendable {
  private let lock = NSLock()
  private var brandIDs: [BrandID] = []

  func record(_ brandID: BrandID) {
    lock.lock()
    brandIDs.append(brandID)
    lock.unlock()
  }

  func snapshot() -> [BrandID] {
    lock.lock()
    defer { lock.unlock() }
    return brandIDs
  }
}
