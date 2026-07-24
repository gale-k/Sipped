import XCTest

@testable import Sipped

final class BrandTrackingTests: XCTestCase {
  func testCatalogueContextPreservesStableBrandAndDrinkIdentity() {
    let definition = DrinkDefinition(
      id: "original",
      factualName: "Original",
      aliases: ["Energy Drink"],
      availability: .current,
      supportedSizesMillilitres: [355, 250],
      nutrition: [
        VerifiedNutrition(
          sizeMillilitres: 250,
          caffeineMilligrams: 80,
          verifiedOn: "2026-07-13"
        )
      ],
      visualTokens: DrinkVisualTokens(silhouette: "slim-can", primaryAccentHex: "#334455")
    )
    let key = DrinkKey(brandID: .redBull, catalogueDrinkID: definition.id)
    let context = TrackingRecordContext.catalogue(key: key, definition: definition)

    XCTAssertEqual(context.brandID, .redBull)
    XCTAssertEqual(context.catalogueDrinkID, "original")
    XCTAssertEqual(context.factualName, "Original")
    XCTAssertEqual(context.preferredSizeMillilitres, 250)
    XCTAssertEqual(context.exactNutrition(for: 250)?.caffeineMilligrams, 80)
  }

  func testTagScopeIsBrandSpecificExceptForGlobalSpecialTags() {
    let context = TrackingRecordContext(brandID: .redBull)

    XCTAssertEqual(BrandTrackingPolicy.tagBrandIDRaw(kind: .edition, context: context), "red-bull")
    XCTAssertEqual(BrandTrackingPolicy.tagBrandIDRaw(kind: .flavour, context: context), "red-bull")
    XCTAssertNil(BrandTrackingPolicy.tagBrandIDRaw(kind: .special, context: context))
  }

  @MainActor
  func testTagPickerSpecialInventoryTracksOnlyManagedGlobalTags() {
    let discontinued = Tag(name: "Discontinued", kind: .special)
    let imported = Tag(name: "Import", kind: .special)
    let souvenir = Tag(name: "Souvenir", kind: .special)
    let wrongKind = Tag(name: "Limited", kind: .edition, brandIDRaw: BrandID.monsterEnergy.rawValue)
    let malformedScopedSpecial = Tag(name: "Special", kind: .special, brandIDRaw: BrandID.redBull.rawValue)
    var managedTags = [discontinued, imported, souvenir, wrongKind, malformedScopedSpecial]

    // The editor begins with exactly the global Special taxonomy managed in Settings;
    // it must not inject the former editor-only "Special" or "Limited" suggestions.
    XCTAssertEqual(
      TagPickerManagedTagSource.tags(for: .special, brandIDRaw: nil, from: managedTags).map(\.name),
      ["Discontinued", "Import", "Souvenir"]
    )

    let seasonal = Tag(name: "Seasonal", kind: .special)
    managedTags.append(seasonal)
    XCTAssertTrue(
      TagPickerManagedTagSource.tags(for: .special, brandIDRaw: nil, from: managedTags)
        .contains { $0 === seasonal }
    )

    seasonal.name = "Holiday"
    XCTAssertTrue(
      TagPickerManagedTagSource.tags(for: .special, brandIDRaw: nil, from: managedTags)
        .contains { $0.name == "Holiday" }
    )

    managedTags.removeAll { $0 === seasonal }
    XCTAssertFalse(
      TagPickerManagedTagSource.tags(for: .special, brandIDRaw: nil, from: managedTags)
        .contains { $0.name == "Holiday" }
    )
  }

  func testEditionRequirementPreservesMonsterAndAcceptsCatalogueFacts() {
    XCTAssertTrue(BrandTrackingPolicy.requiresEditionTag(context: .monsterUserManaged))
    XCTAssertFalse(BrandTrackingPolicy.requiresEditionTag(context: TrackingRecordContext(
      brandID: .redBull,
      catalogueDrinkID: "original"
    )))
  }

  func testAggregateDoesNotInventUnknownBrandDefaults() {
    let snapshots = [
      snapshot(brandID: .monsterEnergy, status: .drank, rating: 4, price: 2),
      snapshot(brandID: .redBull, status: .drank, rating: 5),
      snapshot(brandID: .redBull, status: .wishlist, favourite: true, price: 1.75),
    ]

    let aggregate = BrandTrackingCalculator.aggregate(snapshots)

    XCTAssertEqual(aggregate.recordCount, 3)
    XCTAssertEqual(aggregate.drankCount, 2)
    XCTAssertEqual(aggregate.wishlistCount, 1)
    XCTAssertEqual(aggregate.favouriteCount, 1)
    XCTAssertEqual(aggregate.averageRating, 4.5)
    XCTAssertEqual(aggregate.knownSpend, 3.75)
    XCTAssertEqual(aggregate.spendRecordCount, 2)
  }

  func testAllEnabledIncludesHiddenButNotDisabledRecords() {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    preferences.setVisibleInFridge(false, for: .redBull)
    let disabled = BrandID(rawValue: "disabled")
    preferences.brands.append(BrandPreference(
      brandIDRaw: disabled.rawValue,
      isEnabled: false,
      isVisibleInFridge: false,
      logicalOrder: 2
    ))
    let snapshots = [
      snapshot(brandID: .monsterEnergy, status: .drank),
      snapshot(brandID: .redBull, status: .bought),
      snapshot(brandID: disabled, status: .wishlist),
    ]

    let scoped = BrandTrackingCalculator.scopedSnapshots(
      snapshots,
      scope: .allEnabled,
      preferences: preferences
    )

    XCTAssertEqual(Set(scoped.map(\.brandID)), [.monsterEnergy, .redBull])
  }

  func testLogSelectorCanExposeDeliberateIncludeDisabledScope() {
    let scopes = AppNavigationPolicy.selectorScopes(
      preferences: BrandPreferencesDocument.legacySeedDocument(),
      includesAllEnabled: true,
      includesAllIncludingDisabled: true
    )

    XCTAssertEqual(scopes.first, .allIncludingDisabled)
    XCTAssertTrue(scopes.contains(.allEnabled))
  }

  func testMutationValidationRejectsCrossBrandRecord() {
    XCTAssertFalse(BrandTrackingPolicy.validatesMutation(
      recordBrandID: .monsterEnergy,
      context: TrackingRecordContext(brandID: .redBull)
    ))
  }

  func testActivityStoreRecordsUserChangesAndKeepsSystemChangesSilent() async throws {
    let store = TrackingActivityStore(fileURL: nil)
    let event = TrackingActivityEvent(
      brandID: .redBull,
      backupID: UUID(),
      kind: .created,
      drinkNameSnapshot: "Original"
    )

    try await store.record(event, source: .silentSystem)
    let silentSnapshot = await store.snapshot()
    XCTAssertTrue(silentSnapshot.events.isEmpty)

    try await store.record(event, source: .user)
    let userSnapshot = await store.snapshot()
    XCTAssertEqual(userSnapshot.events, [event])
  }

  func testActivityScopeIncludesHiddenEnabledBrandsAndExcludesDisabledBrands() async throws {
    let store = TrackingActivityStore(fileURL: nil)
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    preferences.setVisibleInFridge(false, for: .redBull)
    let disabled = BrandID(rawValue: "disabled")
    preferences.brands.append(BrandPreference(
      brandIDRaw: disabled.rawValue,
      isEnabled: false,
      isVisibleInFridge: false,
      logicalOrder: 2
    ))
    for brandID in [BrandID.monsterEnergy, .redBull, disabled] {
      try await store.record(TrackingActivityEvent(
        brandID: brandID,
        backupID: UUID(),
        kind: .edited,
        drinkNameSnapshot: brandID.rawValue
      ))
    }

    let events = await store.events(scope: .allEnabled, preferences: preferences)
    XCTAssertEqual(Set(events.map(\.brandID)), [.monsterEnergy, .redBull])
  }

  func testActivityStoreLeavesCorruptRecoveryEvidenceUntouched() async throws {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("tracking-corrupt-\(UUID().uuidString).json")
    let corruptData = Data("not valid JSON".utf8)
    try corruptData.write(to: url, options: .atomic)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = TrackingActivityStore(fileURL: url)

    do {
      try await store.record(TrackingActivityEvent(
        brandID: .monsterEnergy,
        backupID: UUID(),
        kind: .edited,
        drinkNameSnapshot: "Recovery fixture"
      ))
      XCTFail("A corrupt ledger must fail closed instead of being overwritten.")
    } catch {
      XCTAssertEqual(try Data(contentsOf: url), corruptData)
      let snapshot = await store.snapshot()
      XCTAssertTrue(snapshot.events.isEmpty)
    }
  }

  func testFailedActivityWriteDoesNotPublishStagedEvent() async throws {
    // The child of /dev/null cannot be created, but does not exist at initial load. This reaches
    // the persistence failure after staging instead of exercising the separate corrupt-file guard.
    let unwritableURL = URL(fileURLWithPath: "/dev/null/tracking-\(UUID().uuidString).json")
    let store = TrackingActivityStore(fileURL: unwritableURL)

    await XCTAssertThrowsErrorAsync {
      try await store.record(TrackingActivityEvent(
        brandID: .redBull,
        backupID: UUID(),
        kind: .created,
        drinkNameSnapshot: "Atomic fixture"
      ))
    }
    let snapshot = await store.snapshot()
    XCTAssertTrue(snapshot.events.isEmpty)
  }

  @MainActor
  func testDuplicateStableIDsFailClosedDuringRouteResolution() {
    let duplicateID = UUID()
    let first = Can(name: "First", backupID: duplicateID, brandIDRaw: BrandID.monsterEnergy.rawValue)
    let second = Can(name: "Second", backupID: duplicateID, brandIDRaw: BrandID.monsterEnergy.rawValue)

    XCTAssertNil(uniqueTrackingRecord(
      brandID: .monsterEnergy,
      backupID: duplicateID,
      in: [first, second]
    ))
    XCTAssertTrue(uniqueTrackingRecord(
      brandID: .monsterEnergy,
      backupID: duplicateID,
      selectionHint: TrackingRouteSelectionHint(can: first),
      in: [first, second]
    ) === first)
    XCTAssertTrue(uniqueTrackingRecord(
      brandID: .monsterEnergy,
      backupID: duplicateID,
      selectionHint: TrackingRouteSelectionHint(can: second),
      in: [first, second]
    ) === second)

    let unrelated = Can(
      name: "Unrelated",
      backupID: UUID(),
      brandIDRaw: "test-unrelated-brand"
    )
    XCTAssertNil(uniqueTrackingRecord(
      brandID: .monsterEnergy,
      backupID: duplicateID,
      selectionHint: TrackingRouteSelectionHint(can: unrelated),
      in: [first, second, unrelated]
    ))
  }

  @MainActor
  func testMissingDataTapResolvesExactRecordFromCompleteStore() {
    let duplicateID = UUID()
    let listedDrink = Can(
      name: "Missing notes",
      backupID: duplicateID,
      brandIDRaw: BrandID.redBull.rawValue
    )
    let legacyDuplicate = Can(
      name: "Legacy duplicate",
      backupID: duplicateID,
      brandIDRaw: BrandID.redBull.rawValue
    )
    let otherBrand = Can(
      name: "Other brand",
      backupID: duplicateID,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let completeStore = [otherBrand, legacyDuplicate, listedDrink]

    // The durable brand-plus-backup route is intentionally ambiguous by itself, but a live
    // Missing Data tap carries the SwiftData identity needed to select the displayed row.
    XCTAssertNil(uniqueTrackingRecord(
      brandID: .redBull,
      backupID: duplicateID,
      in: completeStore
    ))
    XCTAssertTrue(uniqueTrackingRecord(
      brandID: .redBull,
      backupID: duplicateID,
      selectionHint: TrackingRouteSelectionHint(can: listedDrink),
      in: completeStore
    ) === listedDrink)
  }

  @MainActor
  func testDetailOrderKeepsEveryRecordWhenStableIDsAreDuplicated() {
    let uniqueID = UUID()
    let duplicateID = UUID()
    let unique = Can(
      name: "Tap target",
      backupID: uniqueID,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let duplicateOne = Can(
      name: "Duplicate one",
      backupID: duplicateID,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let duplicateTwo = Can(
      name: "Duplicate two",
      backupID: duplicateID,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )

    let resolved = uniqueTrackingRecords(
      brandID: .monsterEnergy,
      preferredPersistentIDOrder: [
        unique.persistentModelID,
        duplicateOne.persistentModelID,
        duplicateTwo.persistentModelID
      ],
      in: [duplicateOne, unique, duplicateTwo]
    )

    XCTAssertEqual(resolved.map(\.name), ["Tap target", "Duplicate one", "Duplicate two"])
  }

  @MainActor
  func testSharedDetailUsesTheRecordsOwnBrandPriceDefaultWithoutInventingNutrition() throws {
    let can = Can(
      name: "Unlinked personal drink",
      brandIDRaw: BrandID.redBull.rawValue,
      size: .ml250
    )
    let cache = CanDetailCache()

    cache.refresh(can: can, cans: [can], allCans: [can])
    let display = try XCTUnwrap(cache.display)

    XCTAssertEqual(display.displaySizeDescription, "250ml")
    XCTAssertEqual(display.estimatedPrice, can.estimatedPrice)
    XCTAssertNil(display.caffeineMilligrams)
    XCTAssertNil(display.taurineMilligrams)
    XCTAssertNil(display.sugarGrams)
  }

  @MainActor
  func testSharedDetailUsesPersonalValuesBeforeExactCatalogueNutrition() throws {
    let can = Can(
      name: "Catalogue-linked drink",
      brandIDRaw: BrandID.redBull.rawValue,
      customPrice: 2.25,
      customCaffeineMilligrams: 90,
      customSizeMilliliters: 250,
      size: .ml250
    )
    let verified = VerifiedNutrition(
      sizeMillilitres: 250,
      caffeineMilligrams: 80,
      taurineMilligrams: 1_000,
      sugarGrams: 27,
      verifiedOn: "2026-07-19"
    )
    let cache = CanDetailCache()

    cache.refresh(
      can: can,
      cans: [can],
      allCans: [can],
      verifiedNutrition: verified
    )
    let display = try XCTUnwrap(cache.display)

    XCTAssertEqual(display.estimatedPrice, 2.25)
    XCTAssertEqual(display.caffeineMilligrams, 90)
    XCTAssertEqual(display.taurineMilligrams, 1_000)
    XCTAssertEqual(display.sugarGrams, 27)
  }

  @MainActor
  func testSharedDetailPreservesLegacyMonsterFallbacks() throws {
    let can = Can(name: "Legacy Monster", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let cache = CanDetailCache()

    cache.refresh(can: can, cans: [can], allCans: [can])
    let display = try XCTUnwrap(cache.display)

    XCTAssertEqual(display.estimatedPrice, can.estimatedPrice)
    XCTAssertEqual(display.caffeineMilligrams, can.caffeineMilligrams)
    XCTAssertEqual(display.taurineMilligrams, can.taurineMilligrams)
    XCTAssertEqual(display.sugarGrams, can.sugarGrams)
  }

  private func snapshot(
    brandID: BrandID,
    status: CanStatus,
    rating: Double = 0,
    favourite: Bool = false,
    price: Double? = nil
  ) -> BrandTrackingSnapshot {
    BrandTrackingSnapshot(
      brandID: brandID,
      backupID: UUID(),
      status: status,
      rating: rating,
      isFavourite: favourite,
      dateAdded: .now,
      dateBought: nil,
      dateDrank: nil,
      explicitPrice: price,
      explicitCaffeineMilligrams: nil,
      explicitTaurineMilligrams: nil,
      explicitSugarGrams: nil
    )
  }
}

private extension XCTestCase {
  func XCTAssertThrowsErrorAsync(
    _ expression: () async throws -> Void,
    file: StaticString = #filePath,
    line: UInt = #line
  ) async {
    // XCTest's synchronous helper cannot await actor calls, so this local equivalent keeps async
    // failure assertions concise while still reporting at the originating test line.
    do {
      try await expression()
      XCTFail("Expected expression to throw.", file: file, line: line)
    } catch {
      // Throwing is the expected result.
    }
  }
}
