import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class SippedMigrationTests: XCTestCase {
  func testV2SchemaContainsOnlyTheIntendedAdditiveBrandFields() throws {
    let schema = SippedStoreConfiguration.v2Schema
    XCTAssertEqual(schema.version, Schema.Version(2, 0, 0))
    XCTAssertEqual(
      Set(schema.entities.map(\.name)),
      Set(["Can", "Tag", "ExpeditionPack", "ExpeditionItem", "GlobalDrinkAssociation"])
    )

    try assertAddedAttributes(
      ["brandIDRaw", "catalogueDrinkIDRaw", "aliases", "manuallyStoredBarcodes"],
      on: "Can",
      from: SippedStoreConfiguration.v1Schema,
      to: schema
    )
    for entityName in ["Tag", "ExpeditionPack", "ExpeditionItem", "GlobalDrinkAssociation"] {
      try assertAddedAttributes(
        ["brandIDRaw"],
        on: entityName,
        from: SippedStoreConfiguration.v1Schema,
        to: schema
      )
    }

    let can = try XCTUnwrap(schema.entitiesByName["Can"])
    XCTAssertTrue(
      try XCTUnwrap(can.attributesByName["photoData"]).debugDescription.contains("external")
    )
    XCTAssertTrue(
      try XCTUnwrap(schema.entitiesByName["ExpeditionPack"]?.attributesByName["instanceID"])
        .isUnique
    )
    XCTAssertTrue(
      try XCTUnwrap(schema.entitiesByName["ExpeditionItem"]?.attributesByName["storageID"])
        .isUnique
    )
    XCTAssertTrue(
      try XCTUnwrap(
        schema.entitiesByName["GlobalDrinkAssociation"]?.attributesByName["globalDrinkKey"]
      ).isUnique
    )
    // backupID intentionally remains non-unique so malformed legacy duplicates can migrate.
    XCTAssertFalse(try XCTUnwrap(can.attributesByName["backupID"]).isUnique)
  }

  func testExistingV2CanMigratesToV3WithSafeOptionalFieldDefaults() throws {
    let fixture = makeFixtureDirectory()
    defer { fixture.cleanUp() }
    try FileManager.default.createDirectory(at: fixture.root, withIntermediateDirectories: true)

    let backupID = UUID()
    do {
      let v2Container = try SippedStoreConfiguration.makeV2Container(at: fixture.store)
      let can = SippedSchemaV2.Can(
        name: "Existing V2 can",
        backupID: backupID,
        brandIDRaw: BrandID.redBull.rawValue,
        story: "Preserved story"
      )
      v2Container.mainContext.insert(can)
      try v2Container.mainContext.save()
    }

    let currentContainer = try SippedStoreConfiguration.makeCurrentContainer(at: fixture.store)
    let migrated = try XCTUnwrap(
      currentContainer.mainContext.fetch(FetchDescriptor<SippedSchemaV3.Can>()).first
    )
    XCTAssertEqual(migrated.backupID, backupID)
    XCTAssertEqual(migrated.brandIDRaw, BrandID.redBull.rawValue)
    XCTAssertEqual(migrated.story, "Preserved story")
    XCTAssertTrue(migrated.hasStory)
    XCTAssertFalse(migrated.hasTexture)
  }

  func testCoordinatorMigratesEveryLegacyFieldAndRelationshipLosslessly() async throws {
    let fixture = makeFixtureDirectory()
    defer { fixture.cleanUp() }
    let evidence = try createComprehensiveV1Fixture(at: fixture.store)
    let defaults = fixture.userDefaults
    for (index, key) in SippedDefaultsSnapshot.preservedKeys.enumerated() {
      // Mixed property-list types prove the comparison is not merely string based.
      let value: Any = index.isMultiple(of: 3)
        ? index
        : (index.isMultiple(of: 2) ? Double(index) + 0.25 : "value-\(index)")
      defaults.set(value, forKey: key)
    }
    defaults.set(
      [AchievementID.firstSip.rawValue, "future-achievement"],
      forKey: "achievementNotifications.history.handledIDs"
    )
    defaults.set(1, forKey: "achievementNotifications.history.version")

    let coordinator = SippedMigrationCoordinator(
      storeURL: fixture.store,
      recoveryDirectoryURL: fixture.recovery,
      migrationDirectoryURL: fixture.migration,
      userDefaults: defaults
    )
    let result = try await coordinator.prepareContainer()
    let context = result.container.mainContext
    let cans = try context.fetch(FetchDescriptor<SippedSchemaV3.Can>())
    let tags = try context.fetch(FetchDescriptor<SippedSchemaV3.Tag>())
    let packs = try context.fetch(FetchDescriptor<SippedSchemaV3.ExpeditionPack>())
    let items = try context.fetch(FetchDescriptor<SippedSchemaV3.ExpeditionItem>())
    let associations = try context.fetch(
      FetchDescriptor<SippedSchemaV3.GlobalDrinkAssociation>()
    )

    XCTAssertEqual(cans.count, 2)
    XCTAssertEqual(cans.map(\.backupID), [evidence.duplicateBackupID, evidence.duplicateBackupID])
    let primary = try XCTUnwrap(cans.first(where: { $0.name == "Dormant legacy record" }))
    XCTAssertEqual(primary.brandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertNil(primary.catalogueDrinkIDRaw)
    XCTAssertNil(primary.aliases)
    XCTAssertNil(primary.manuallyStoredBarcodes)
    XCTAssertEqual(primary.status, .wishlist)
    XCTAssertEqual(primary.buyAgain, .no)
    XCTAssertEqual(primary.notes, "Personal notes")
    XCTAssertEqual(primary.story, "Printed story")
    XCTAssertTrue(primary.hasStory)
    XCTAssertFalse(primary.hasTexture)
    XCTAssertEqual(primary.rating, 4.75)
    XCTAssertEqual(primary.tasteRating, 1.25)
    XCTAssertEqual(primary.canDesignRating, 2.5)
    XCTAssertEqual(primary.chaosRating, 3.75)
    XCTAssertEqual(primary.emotionalAttachmentRating, 4.5)
    XCTAssertEqual(primary.photoData, evidence.photoData)
    XCTAssertEqual(primary.photoRevision, evidence.photoRevision)
    XCTAssertEqual(primary.dateAdded, evidence.added)
    XCTAssertEqual(primary.dateBought, evidence.bought)
    XCTAssertEqual(primary.dateDrank, evidence.drank)
    XCTAssertEqual(primary.customPrice, 3.45)
    XCTAssertEqual(primary.customCaffeineMilligrams, 177)
    XCTAssertEqual(primary.customTaurineMilligrams, 2_222)
    XCTAssertEqual(primary.customSugarGrams, 61)
    XCTAssertEqual(primary.customSizeMilliliters, 568)
    XCTAssertTrue(primary.isFavourite)
    XCTAssertNil(primary.shelfNames)
    XCTAssertEqual(primary.contextTags, [])
    XCTAssertEqual(primary.occasionTag, .coding)
    XCTAssertEqual(primary.moodTag, .focused)
    XCTAssertNil(primary.occasionTags)
    XCTAssertEqual(primary.moodTags, [])
    XCTAssertEqual(primary.temperature, .iced)
    XCTAssertEqual(primary.size, .mega)
    XCTAssertEqual(primary.flavourTags.map(\.name), ["Citrus"])
    XCTAssertEqual(Set(primary.editionTags.map(\.name)), Set(["Ultra", "ultra"]))
    XCTAssertEqual(primary.specialTags.map(\.name), ["Imported"])

    XCTAssertEqual(tags.count, 5) // Includes one unused duplicate-capable tag.
    XCTAssertTrue(tags.filter { $0.kind == .special }.allSatisfy { $0.brandIDRaw == nil })
    XCTAssertTrue(
      tags.filter { $0.kind != .special }.allSatisfy {
        $0.brandIDRaw == BrandID.monsterEnergy.rawValue
      }
    )
    let unused = try XCTUnwrap(tags.first(where: { $0.name == "Unused" }))
    XCTAssertEqual(unused.caffeineMilligrams, 99)
    XCTAssertEqual(unused.completionTotal, 7)

    XCTAssertEqual(packs.count, 3)
    let provenPack = try XCTUnwrap(packs.first(where: { $0.packID == "proven-pack" }))
    XCTAssertEqual(provenPack.brandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertEqual(provenPack.items.count, 1)
    XCTAssertTrue(provenPack.isActive)
    XCTAssertEqual(provenPack.customIcon, "shippingbox.fill")
    let mixedPack = try XCTUnwrap(packs.first(where: { $0.packID == "mixed-pack" }))
    XCTAssertNil(mixedPack.brandIDRaw)
    XCTAssertTrue(mixedPack.isActive) // Migration never repairs malformed multiple-active state.
    XCTAssertNil(try XCTUnwrap(packs.first(where: { $0.packID == "empty-pack" })).brandIDRaw)
    XCTAssertEqual(items.count, 4)
    XCTAssertEqual(items.filter { $0.pack == nil }.count, 1) // The orphan remains an orphan.
    XCTAssertEqual(
      items.first(where: { $0.globalDrinkKey == "monster-energy:proven" })?.brandIDRaw,
      BrandID.monsterEnergy.rawValue
    )
    XCTAssertNil(
      items.first(where: { $0.globalDrinkKey == "unknown:display-monster" })?.brandIDRaw
    )

    XCTAssertEqual(associations.count, 2)
    let provenAssociation = try XCTUnwrap(
      associations.first(where: { $0.globalDrinkKey == "monster-energy:proven" })
    )
    XCTAssertEqual(provenAssociation.brandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertTrue(provenAssociation.hasMatchingBrand(with: primary))
    let unresolved = try XCTUnwrap(
      associations.first(where: { $0.globalDrinkKey == "imported:key:shape" })
    )
    XCTAssertNil(unresolved.brandIDRaw)
    XCTAssertTrue(unresolved.requiresResolution)
    XCTAssertEqual(unresolved.targetDrinkBackupID, evidence.missingTargetID)

    let ledgerStore = try SippedMigrationLedgerStore(directoryURL: fixture.migration)
    let firstLedger = try XCTUnwrap(ledgerStore.read())
    XCTAssertEqual(firstLedger.state, .verified)
    XCTAssertEqual(firstLedger.before, firstLedger.after)
    XCTAssertEqual(firstLedger.attemptCount, 1)
    XCTAssertEqual(firstLedger.preservedDefaultsBefore, firstLedger.preservedDefaultsAfter)
    XCTAssertNotEqual(firstLedger.notificationHistoryBefore, firstLedger.notificationHistoryAfter)
    let migratedHistory = AchievementNotificationHistory(
      defaults: defaults,
      keyPrefix: "achievementNotifications.history"
    )
    XCTAssertEqual(
      migratedHistory.handledAchievementIDRawValues,
      [AchievementID.firstSip.rawValue, "future-achievement"]
    )

    // The production evidence gate must detect payload loss even when all IDs and counts survive.
    let baselinePayloadHash = firstLedger.before.legacyPayloadHash
    primary.rating = 4.5
    XCTAssertNotEqual(
      try SippedMigrationIdentitySnapshot.makeAfterMigration(from: result.container)
        .legacyPayloadHash,
      baselinePayloadHash
    )
    primary.rating = 4.75
    unused.completionTotal = 8
    XCTAssertNotEqual(
      try SippedMigrationIdentitySnapshot.makeAfterMigration(from: result.container)
        .legacyPayloadHash,
      baselinePayloadHash
    )
    unused.completionTotal = 7
    provenPack.isActive = false
    XCTAssertNotEqual(
      try SippedMigrationIdentitySnapshot.makeAfterMigration(from: result.container)
        .legacyPayloadHash,
      baselinePayloadHash
    )
    provenPack.isActive = true
    provenAssociation.requiresResolution = true
    XCTAssertNotEqual(
      try SippedMigrationIdentitySnapshot.makeAfterMigration(from: result.container)
        .legacyPayloadHash,
      baselinePayloadHash
    )
    provenAssociation.requiresResolution = false
    XCTAssertEqual(
      try SippedMigrationIdentitySnapshot.makeAfterMigration(from: result.container)
        .legacyPayloadHash,
      baselinePayloadHash
    )

    // The user-visible recovery archive remains frozen at v12 even though normal exports are v13.
    let entries = try StoredZipArchive.readEntries(from: Data(contentsOf: result.safetyBackupURL))
    let collection = try XCTUnwrap(entries["collection.json"])
    let object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: collection) as? [String: Any]
    )
    XCTAssertEqual(object["version"] as? Int, 12)

    // A verified retry opens V2 without comparing stale pre-migration hashes to later user edits.
    primary.notes = "Edited after migration"
    try context.save()
    _ = try await coordinator.prepareContainer()
    XCTAssertEqual(try ledgerStore.read(), firstLedger)

    // The coordinator's verified-ledger path above proves this build never reopens V1 after the
    // transition. Installing an older binary remains prohibited because it cannot read the ledger.
  }

  func testMigratingLedgerResumesWhenStoreIsStillV1() async throws {
    let fixture = makeFixtureDirectory()
    defer { fixture.cleanUp() }
    _ = try createComprehensiveV1Fixture(at: fixture.store)
    try await prepareInterruptedLedger(for: fixture)

    let coordinator = SippedMigrationCoordinator(
      storeURL: fixture.store,
      recoveryDirectoryURL: fixture.recovery,
      migrationDirectoryURL: fixture.migration,
      userDefaults: fixture.userDefaults
    )
    _ = try await coordinator.prepareContainer()

    let ledger = try XCTUnwrap(
      SippedMigrationLedgerStore(directoryURL: fixture.migration).read()
    )
    XCTAssertEqual(ledger.state, .verified)
    XCTAssertEqual(ledger.attemptCount, 2)
    XCTAssertEqual(ledger.before, ledger.after)
  }

  func testMissingSafetyBackupStopsVerifiedStoreFromOpening() async throws {
    let fixture = makeFixtureDirectory()
    defer { fixture.cleanUp() }
    _ = try createComprehensiveV1Fixture(at: fixture.store)
    let coordinator = SippedMigrationCoordinator(
      storeURL: fixture.store,
      recoveryDirectoryURL: fixture.recovery,
      migrationDirectoryURL: fixture.migration,
      userDefaults: fixture.userDefaults
    )
    let first = try await coordinator.prepareContainer()
    try FileManager.default.removeItem(at: first.safetyBackupURL)

    do {
      _ = try await coordinator.prepareContainer()
      XCTFail("A verified V2 store must remain gated when its recovery archive disappears")
    } catch let error as SippedMigrationLaunchError {
      XCTAssertTrue(error.localizedDescription.contains("no longer available"))
      XCTAssertNil(error.safetyBackupURL)
    }
  }

  func testEmptyStoreMigrationPublishesVerifiedZeroCounts() async throws {
    let fixture = makeFixtureDirectory()
    defer { fixture.cleanUp() }
    try FileManager.default.createDirectory(at: fixture.root, withIntermediateDirectories: true)
    // Opening and releasing an empty V1 store creates the exact source state used by a fresh install.
    _ = try SippedStoreConfiguration.makeV1Container(at: fixture.store)

    let result = try await SippedMigrationCoordinator(
      storeURL: fixture.store,
      recoveryDirectoryURL: fixture.recovery,
      migrationDirectoryURL: fixture.migration,
      userDefaults: fixture.userDefaults
    ).prepareContainer()
    let context = result.container.mainContext
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<SippedSchemaV3.Can>()), 0)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<SippedSchemaV3.Tag>()), 0)
    let ledger = try XCTUnwrap(
      SippedMigrationLedgerStore(directoryURL: fixture.migration).read()
    )
    XCTAssertEqual(ledger.state, .verified)
    XCTAssertEqual(ledger.before.counts.cans, 0)
    XCTAssertEqual(ledger.before, ledger.after)
  }

  func testThousandRecordFixtureMigratesWithoutIdentityLoss() async throws {
    let fixture = makeFixtureDirectory()
    defer { fixture.cleanUp() }
    let expectedIDs = try createLargeV1Fixture(at: fixture.store, count: 1_000)

    let result = try await SippedMigrationCoordinator(
      storeURL: fixture.store,
      recoveryDirectoryURL: fixture.recovery,
      migrationDirectoryURL: fixture.migration,
      userDefaults: fixture.userDefaults
    ).prepareContainer()
    let cans = try result.container.mainContext.fetch(FetchDescriptor<SippedSchemaV3.Can>())
    XCTAssertEqual(cans.count, 1_000)
    XCTAssertEqual(Set(cans.map(\.backupID)), expectedIDs)
    XCTAssertTrue(cans.allSatisfy { $0.brandIDRaw == BrandID.monsterEnergy.rawValue })
    let ledger = try XCTUnwrap(
      SippedMigrationLedgerStore(directoryURL: fixture.migration).read()
    )
    XCTAssertEqual(ledger.before.counts.cans, 1_000)
    XCTAssertEqual(ledger.before, ledger.after)
  }

  func testCorruptLedgerStopsBeforeOpeningOrMigratingStore() async throws {
    let fixture = makeFixtureDirectory()
    defer { fixture.cleanUp() }
    let evidence = try createComprehensiveV1Fixture(at: fixture.store)
    try FileManager.default.createDirectory(
      at: fixture.migration,
      withIntermediateDirectories: true
    )
    try Data("not a ledger".utf8).write(
      to: fixture.migration.appendingPathComponent("sipped-v1-to-v2-ledger.json"),
      options: .atomic
    )

    do {
      _ = try await SippedMigrationCoordinator(
        storeURL: fixture.store,
        recoveryDirectoryURL: fixture.recovery,
        migrationDirectoryURL: fixture.migration,
        userDefaults: fixture.userDefaults
      ).prepareContainer()
      XCTFail("A corrupt external ledger must stop launch")
    } catch let error as SippedMigrationLaunchError {
      XCTAssertFalse(error.localizedDescription.isEmpty)
      XCTAssertNil(error.safetyBackupURL)
    }

    // The unchanged V1 source remains readable and retains its duplicate durable IDs.
    let source = try SippedStoreConfiguration.makeV1Container(at: fixture.store)
    let cans = try source.mainContext.fetch(FetchDescriptor<SippedSchemaV1.Can>())
    XCTAssertEqual(cans.map(\.backupID), [evidence.duplicateBackupID, evidence.duplicateBackupID])
  }

  func testV1ExpeditionImportAndLinksUseStableBrandEvidence() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let document = ExpeditionPackDocument(
      schemaVersion: 1,
      packID: "legacy-v1-pack",
      packType: .country,
      title: "Legacy pack",
      countryOrRegion: "United Kingdom",
      lastUpdated: "2026-07-12",
      sourceNotes: "Test",
      items: [
        ExpeditionItemDocument(
          itemID: "proven",
          globalDrinkKey: "monster-energy:proven",
          canonicalName: "Proven",
          brand: "Display text is not evidence",
          aliases: [],
          availability: "Current",
          rarity: "Common",
          priority: 1,
          bestStores: [],
          notes: ""
        )
      ]
    )
    let analysis = ExpeditionImportAnalysis(
      document: document,
      lastUpdated: Date(timeIntervalSince1970: 1_700_000_000),
      warnings: []
    )
    let assignment = try ExpeditionStore.resolveBrandAssignment(
      for: analysis,
      ownerBrandID: .monsterEnergy,
      packs: [],
      associations: []
    )
    let pack = try ExpeditionStore.importPack(
      analysis,
      replacing: nil,
      assignment: assignment,
      context: context
    )
    XCTAssertEqual(pack.brandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertEqual(pack.items.first?.brandIDRaw, BrandID.monsterEnergy.rawValue)

    let redBullCan = SippedSchemaV4.Can(
      name: "Red Bull record",
      brandIDRaw: BrandID.redBull.rawValue
    )
    context.insert(redBullCan)
    XCTAssertThrowsError(
      try ExpeditionStore.link(
        globalDrinkKey: "monster-energy:proven",
        ownerBrandID: .monsterEnergy,
        to: redBullCan,
        source: .manual,
        associations: [],
        context: context
      )
    ) { error in
      XCTAssertEqual(error as? ExpeditionStoreError, .crossBrandAssociation)
    }

    let monsterTarget = SippedSchemaV4.Can(
      name: "Monster target",
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    context.insert(monsterTarget)
    XCTAssertThrowsError(
      try ExpeditionStore.link(
        globalDrinkKey: "red-bull:original",
        ownerBrandID: .redBull,
        to: monsterTarget,
        source: .manual,
        associations: [],
        context: context
      )
    ) { error in
      XCTAssertEqual(error as? ExpeditionStoreError, .crossBrandAssociation)
    }

    try ExpeditionStore.link(
      globalDrinkKey: "external-unstructured-key",
      ownerBrandID: .redBull,
      to: redBullCan,
      source: .manual,
      associations: [],
      context: context
    )
    let association = try XCTUnwrap(
      context.fetch(FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()).first
    )
    XCTAssertEqual(association.brandIDRaw, BrandID.redBull.rawValue)
    XCTAssertTrue(association.hasMatchingBrand(with: redBullCan))

    let monsterCan = SippedSchemaV4.Can(
      name: "Shared fuzzy name",
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    context.insert(monsterCan)
    let unprovenItem = SippedSchemaV4.ExpeditionItem(
      itemID: "unproven",
      globalDrinkKey: "unproven-key",
      canonicalName: "Shared fuzzy name",
      brand: "Display only",
      aliases: [],
      availability: "Current",
      rarity: "Common",
      priority: 1,
      bestStores: [],
      itemNotes: "",
      originalOrder: 0
    )
    context.insert(unprovenItem)
    let unprovenReadResult = ExpeditionStore.match(
      item: unprovenItem,
      cans: [monsterCan, redBullCan],
      associations: []
    )
    XCTAssertNil(unprovenReadResult.drinkBackupID)
    XCTAssertNil(ExpeditionStore.fuzzyCandidate(for: unprovenItem, cans: [monsterCan, redBullCan]))
    _ = try ExpeditionStore.rerunAutomaticMatch(
      for: unprovenItem,
      cans: [monsterCan, redBullCan],
      associations: [association],
      context: context
    )
    XCTAssertFalse(
      try context.fetch(FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>())
        .contains { $0.globalDrinkKey == unprovenItem.globalDrinkKey }
    )

    let secondRedBullCan = SippedSchemaV4.Can(
      name: "Separate Red Bull record",
      brandIDRaw: BrandID.redBull.rawValue
    )
    context.insert(secondRedBullCan)
    let scopedRedBullItem = SippedSchemaV4.ExpeditionItem(
      itemID: "red-bull-scoped",
      globalDrinkKey: "unstructured-red-bull-key",
      brandIDRaw: BrandID.redBull.rawValue,
      canonicalName: secondRedBullCan.name,
      brand: "Ignored display",
      aliases: [],
      availability: "Current",
      rarity: "Common",
      priority: 1,
      bestStores: [],
      itemNotes: "",
      originalOrder: 1
    )
    context.insert(scopedRedBullItem)
    _ = try ExpeditionStore.rerunAutomaticMatch(
      for: scopedRedBullItem,
      cans: [monsterCan, redBullCan, secondRedBullCan],
      associations: [association],
      context: context
    )
    let scopedAssociation = try XCTUnwrap(
      context.fetch(FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>())
        .first(where: { $0.globalDrinkKey == scopedRedBullItem.globalDrinkKey })
    )
    XCTAssertEqual(scopedAssociation.targetDrinkBackupID, secondRedBullCan.backupID)
    XCTAssertEqual(scopedAssociation.brandIDRaw, BrandID.redBull.rawValue)
  }

  func testCurrentTagCreationKeepsBrandScopeExplicit() {
    // Current-schema callers choose scope directly; only frozen legacy schemas infer Monster.
    let flavour = SippedSchemaV4.Tag(name: "Citrus", kind: .flavour, brandIDRaw: "test-brand")
    let special = SippedSchemaV4.Tag(name: "Limited", kind: .special, brandIDRaw: nil)

    XCTAssertEqual(flavour.brandIDRaw, "test-brand")
    XCTAssertNil(special.brandIDRaw)
  }

  private func assertAddedAttributes(
    _ expectedAdded: Set<String>,
    on entityName: String,
    from v1: Schema,
    to v2: Schema
  ) throws {
    let source = try XCTUnwrap(v1.entitiesByName[entityName])
    let destination = try XCTUnwrap(v2.entitiesByName[entityName])
    XCTAssertEqual(
      Set(destination.attributesByName.keys).subtracting(source.attributesByName.keys),
      expectedAdded
    )
    XCTAssertEqual(
      Set(destination.relationshipsByName.keys),
      Set(source.relationshipsByName.keys)
    )
  }

  private struct FixtureDirectory {
    let root: URL
    let store: URL
    let recovery: URL
    let migration: URL
    let defaultsSuite: String
    let userDefaults: UserDefaults

    func cleanUp() {
      // Every migration test owns both its files and preferences so the app-host process cannot
      // race a snapshot comparison and no synthetic defaults leak into another test.
      try? FileManager.default.removeItem(at: root)
      userDefaults.removePersistentDomain(forName: defaultsSuite)
    }
  }

  private struct FixtureEvidence {
    let duplicateBackupID: UUID
    let missingTargetID: UUID
    let photoData: Data
    let photoRevision: UUID
    let added: Date
    let bought: Date
    let drank: Date
  }

  private func makeFixtureDirectory() -> FixtureDirectory {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "sipped-v1-v2-migration-\(UUID().uuidString)",
      isDirectory: true
    )
    let defaultsSuite = "SippedMigrationTests-\(UUID().uuidString)"
    guard let userDefaults = UserDefaults(suiteName: defaultsSuite) else {
      preconditionFailure("Could not create an isolated migration-test defaults suite.")
    }
    return FixtureDirectory(
      root: root,
      store: root.appendingPathComponent("fixture.store"),
      recovery: root.appendingPathComponent("Recovery", isDirectory: true),
      migration: root.appendingPathComponent("Migration", isDirectory: true),
      defaultsSuite: defaultsSuite,
      userDefaults: userDefaults
    )
  }

  private func createComprehensiveV1Fixture(at storeURL: URL) throws -> FixtureEvidence {
    try FileManager.default.createDirectory(
      at: storeURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    let container = try SippedStoreConfiguration.makeV1Container(at: storeURL)
    let context = container.mainContext
    let duplicateBackupID = UUID()
    let missingTargetID = UUID()
    let photoData = Data([0x00, 0x53, 0x49, 0x50, 0x50, 0x45, 0x44, 0xff])
    let photoRevision = UUID()
    let added = Date(timeIntervalSince1970: 1_650_000_001)
    let bought = Date(timeIntervalSince1970: 1_650_000_002)
    let drank = Date(timeIntervalSince1970: 1_650_000_003)

    let flavour = SippedSchemaV1.Tag(
      name: "Citrus",
      kind: .flavour,
      caffeineMilligrams: 160,
      taurineMilligrams: 2_000,
      sugarGrams: 55,
      completionTotal: 12
    )
    let editionUpper = SippedSchemaV1.Tag(name: "Ultra", kind: .edition)
    let editionLower = SippedSchemaV1.Tag(name: "ultra", kind: .edition)
    let special = SippedSchemaV1.Tag(name: "Imported", kind: .special)
    let unused = SippedSchemaV1.Tag(
      name: "Unused", kind: .flavour, caffeineMilligrams: 99, completionTotal: 7)
    let primary = SippedSchemaV1.Can(
      name: "Dormant legacy record",
      backupID: duplicateBackupID,
      status: .wishlist,
      buyAgain: .no,
      notes: "Personal notes",
      story: "Printed story",
      rating: 4.75,
      tasteRating: 1.25,
      canDesignRating: 2.5,
      chaosRating: 3.75,
      emotionalAttachmentRating: 4.5,
      photoData: photoData,
      photoRevision: photoRevision,
      dateAdded: added,
      dateBought: bought,
      dateDrank: drank,
      customPrice: 3.45,
      customCaffeineMilligrams: 177,
      customTaurineMilligrams: 2_222,
      customSugarGrams: 61,
      customSizeMilliliters: 568,
      isFavourite: true,
      shelfNames: [],
      contextTags: [],
      occasionTag: .coding,
      moodTag: .focused,
      occasionTags: nil,
      moodTags: [],
      temperature: .iced,
      size: .mega,
      flavourTags: [flavour],
      editionTags: [editionUpper, editionLower],
      specialTags: [special]
    )
    // Explicit nil/empty distinctions and dormant dates are migration data, not values to normalise.
    primary.shelfNames = nil
    primary.contextTags = []
    let duplicate = SippedSchemaV1.Can(
      name: "Duplicate identity row",
      backupID: duplicateBackupID,
      status: .bought,
      notes: "Keep this separate",
      rating: 0,
      dateAdded: added.addingTimeInterval(10),
      shelfNames: [],
      contextTags: []
    )

    let provenItem = makeV1Item(
      globalKey: "monster-energy:proven",
      canonicalName: "Proven",
      displayBrand: "Display text is irrelevant",
      order: 0
    )
    let provenPack = SippedSchemaV1.ExpeditionPack(
      packID: "proven-pack",
      packType: .country,
      title: "Proven pack",
      countryOrRegion: "United Kingdom",
      lastUpdated: drank,
      sourceNotes: "Source evidence",
      customIcon: "shippingbox.fill",
      importedAt: bought,
      isActive: true,
      items: [provenItem]
    )
    let mixedProven = makeV1Item(
      globalKey: "monster-energy:mixed",
      canonicalName: "Mixed proven",
      displayBrand: "Monster Energy",
      order: 0
    )
    let mixedUnknown = makeV1Item(
      globalKey: "unknown:display-monster",
      canonicalName: "Mixed unknown",
      displayBrand: "Monster Energy",
      order: 1
    )
    let mixedPack = SippedSchemaV1.ExpeditionPack(
      packID: "mixed-pack",
      packType: .region,
      title: "Mixed pack",
      countryOrRegion: nil,
      lastUpdated: drank,
      sourceNotes: "Must remain unresolved",
      importedAt: bought,
      isActive: true,
      items: [mixedProven, mixedUnknown]
    )
    let emptyPack = SippedSchemaV1.ExpeditionPack(
      packID: "empty-pack",
      packType: .custom,
      title: "Empty pack",
      countryOrRegion: nil,
      lastUpdated: drank,
      sourceNotes: "No identity evidence"
    )
    let orphan = makeV1Item(
      globalKey: "unstructured-key",
      canonicalName: "Orphan",
      displayBrand: "Monster Energy",
      order: 99
    )
    let provenAssociation = SippedSchemaV1.GlobalDrinkAssociation(
      globalDrinkKey: "monster-energy:proven",
      targetDrinkBackupID: duplicateBackupID,
      lastKnownDrinkName: "Dormant legacy record",
      source: .manual,
      updatedAt: drank
    )
    let unresolvedAssociation = SippedSchemaV1.GlobalDrinkAssociation(
      globalDrinkKey: "imported:key:shape",
      targetDrinkBackupID: missingTargetID,
      lastKnownDrinkName: "Monster Energy display only",
      source: .restored,
      requiresResolution: true,
      updatedAt: bought
    )

    [flavour, editionUpper, editionLower, special, unused].forEach(context.insert)
    context.insert(primary)
    context.insert(duplicate)
    context.insert(provenPack)
    context.insert(mixedPack)
    context.insert(emptyPack)
    context.insert(orphan)
    context.insert(provenAssociation)
    context.insert(unresolvedAssociation)
    try context.save()

    return FixtureEvidence(
      duplicateBackupID: duplicateBackupID,
      missingTargetID: missingTargetID,
      photoData: photoData,
      photoRevision: photoRevision,
      added: added,
      bought: bought,
      drank: drank
    )
  }

  private func makeV1Item(
    globalKey: String,
    canonicalName: String,
    displayBrand: String,
    order: Int
  ) -> SippedSchemaV1.ExpeditionItem {
    SippedSchemaV1.ExpeditionItem(
      itemID: "item-\(order)-\(canonicalName)",
      globalDrinkKey: globalKey,
      canonicalName: canonicalName,
      brand: displayBrand,
      aliases: ["Alias", "alias"],
      availability: "Current",
      rarity: "Rare",
      priority: 7 - order,
      bestStores: ["Shop B", "Shop A"],
      itemNotes: "Keep raw item notes",
      originalOrder: order
    )
  }

  private func createLargeV1Fixture(at storeURL: URL, count: Int) throws -> Set<UUID> {
    try FileManager.default.createDirectory(
      at: storeURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    let container = try SippedStoreConfiguration.makeV1Container(at: storeURL)
    let context = container.mainContext
    let flavour = SippedSchemaV1.Tag(name: "Synthetic", kind: .flavour)
    context.insert(flavour)
    var expectedIDs: Set<UUID> = []
    expectedIDs.reserveCapacity(count)
    for index in 0..<count {
      let backupID = UUID()
      expectedIDs.insert(backupID)
      let can = SippedSchemaV1.Can(
        name: "Synthetic record \(index)",
        backupID: backupID,
        status: CanStatus.allCases[index % CanStatus.allCases.count],
        notes: "Fixture \(index)",
        rating: Double(index % 6),
        dateAdded: Date(timeIntervalSince1970: Double(1_600_000_000 + index)),
        shelfNames: index.isMultiple(of: 2) ? [] : ["Shelf \(index % 5)"],
        contextTags: index.isMultiple(of: 3) ? [] : ["Context \(index % 7)"],
        flavourTags: [flavour]
      )
      context.insert(can)
    }
    try context.save()
    return expectedIDs
  }

  private func prepareInterruptedLedger(for fixture: FixtureDirectory) async throws {
    // This helper returns without exposing its V1 container, mirroring a process that published
    // `migrating` immediately before SwiftData opened the destination schema.
    let container = try SippedStoreConfiguration.makeV1Container(at: fixture.store)
    let backup = try await V1SafetyBackupCoordinator(
      recoveryDirectoryURL: fixture.recovery
    ).ensureVerifiedBackup(for: container, forceRefresh: true)
    let before = try SippedMigrationIdentitySnapshot.makeBeforeMigration(
      fromSafetyBackupAt: backup.backupURL
    )
    var ledger = SippedMigrationLedger(
      preparedAt: Date(timeIntervalSince1970: 1_700_000_000),
      safetyBackupFilename: backup.manifest.backupFilename,
      safetyBackupSHA256: backup.manifest.sha256,
      before: before,
      preservedDefaultsBefore: try SippedDefaultsSnapshot.capture(
        SippedDefaultsSnapshot.preservedKeys,
        from: fixture.userDefaults
      ),
      notificationHistoryBefore: try SippedDefaultsSnapshot.capture(
        SippedDefaultsSnapshot.notificationHistoryKeys,
        from: fixture.userDefaults
      )
    )
    ledger.state = .migrating
    ledger.attemptCount = 1
    ledger.migrationStartedAt = Date(timeIntervalSince1970: 1_700_000_001)
    try SippedMigrationLedgerStore(directoryURL: fixture.migration).write(ledger)
  }
}
