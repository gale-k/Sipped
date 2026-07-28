import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class SippedSchemaV4Tests: XCTestCase {
  func testV4VersionEntitiesAndCloudKitSafeConstraints() throws {
    let schema = SippedStoreConfiguration.v4Schema

    XCTAssertEqual(schema.version, Schema.Version(4, 0, 0))
    XCTAssertEqual(
      Set(schema.entities.map(\.name)),
      Set([
        "Can",
        "Tag",
        "ExpeditionPack",
        "ExpeditionItem",
        "GlobalDrinkAssociation",
        "PortableBrandPreference",
        "PortableAppPreference",
        "FridgeLayout",
      ])
    )

    // CloudKit does not support Core Data uniqueness constraints. V4 keeps every physical
    // attribute non-unique and delegates logical duplicate handling to SippedV4Reconciler.
    for entity in schema.entities {
      for attribute in entity.attributes {
        XCTAssertFalse(
          attribute.isUnique,
          "\(entity.name).\(attribute.name) unexpectedly has a uniqueness constraint"
        )
        if !attribute.isOptional {
          XCTAssertNotNil(
            attribute.defaultValue,
            "\(entity.name).\(attribute.name) must have a schema default for CloudKit"
          )
        }
      }
      for relationship in entity.relationships {
        XCTAssertTrue(
          relationship.isOptional,
          "\(entity.name).\(relationship.name) must be optional for CloudKit"
        )
        XCTAssertNotNil(
          relationship.inverseName,
          "\(entity.name).\(relationship.name) must declare an inverse for CloudKit"
        )
        XCTAssertNotEqual(
          relationship.deleteRule,
          .deny,
          "\(entity.name).\(relationship.name) cannot use a deny delete rule with CloudKit"
        )
      }
    }

    let can = try XCTUnwrap(schema.entitiesByName["Can"])
    XCTAssertTrue(
      try XCTUnwrap(can.attributesByName["photoData"]).debugDescription.contains("external")
    )
    XCTAssertEqual(
      Set(can.relationshipsByName.keys),
      Set([
        "associationRecords",
        "editionTagRecords",
        "flavourTagRecords",
        "specialTagRecords",
      ])
    )
    XCTAssertEqual(can.relationshipsByName["flavourTagRecords"]?.inverseName, "flavourCanRecords")
    XCTAssertEqual(can.relationshipsByName["editionTagRecords"]?.inverseName, "editionCanRecords")
    XCTAssertEqual(can.relationshipsByName["specialTagRecords"]?.inverseName, "specialCanRecords")
    XCTAssertEqual(can.relationshipsByName["associationRecords"]?.inverseName, "targetCanRecord")

    let pack = try XCTUnwrap(schema.entitiesByName["ExpeditionPack"])
    let item = try XCTUnwrap(schema.entitiesByName["ExpeditionItem"])
    XCTAssertEqual(pack.relationshipsByName["itemRecords"]?.deleteRule, .cascade)
    XCTAssertEqual(pack.relationshipsByName["itemRecords"]?.inverseName, "packRecord")
    XCTAssertEqual(item.relationshipsByName["packRecord"]?.inverseName, "itemRecords")

  }

  func testRemovingPhotoClearsExternalPayloadAndAdvancesMutationEvidence() throws {
    let originalPhoto = Data([0xFF, 0xD8, 0x53, 0x49, 0x50, 0x50, 0x45, 0x44])
    let can = Can(
      name: "Photo removal",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      photoData: originalPhoto
    )
    let originalPhotoRevision = can.photoRevision
    let originalRecordRevision = can.revision

    XCTAssertTrue(can.replacePhotoData(with: nil))

    // External storage follows the SwiftData attribute lifecycle; the new photo revision also
    // invalidates every local thumbnail key without retaining the removed full-size bytes.
    XCTAssertNil(can.photoData)
    XCTAssertNotEqual(can.photoRevision, originalPhotoRevision)
    XCTAssertEqual(can.revision, originalRecordRevision + 1)
    XCTAssertFalse(can.replacePhotoData(with: nil))
  }

  func testHistoricalPreviewAndV4LocalFactoriesOpenTogether() throws {
    // Runtime source-tree enumeration is unavailable to a sandboxed XCTest host. Opening every
    // reviewed factory together instead proves that frozen, preview and V4 schemas remain isolated
    // local stores; the focused verification command separately lints source for implicit forms.
    let v1 = try SippedStoreConfiguration.makeV1Container(isStoredInMemoryOnly: true)
    let v2 = try SippedStoreConfiguration.makeV2Container(isStoredInMemoryOnly: true)
    let v3 = try SippedStoreConfiguration.makeCurrentContainer(isStoredInMemoryOnly: true)
    let preview = SippedStoreConfiguration.makePreviewContainer()
    let v4 = try SippedStoreConfiguration.makeV4TestContainer()

    XCTAssertEqual(
      try v1.mainContext.fetchCount(FetchDescriptor<SippedSchemaV1.Can>()),
      0
    )
    XCTAssertEqual(
      try v2.mainContext.fetchCount(FetchDescriptor<SippedSchemaV2.Can>()),
      0
    )
    XCTAssertEqual(
      try v3.mainContext.fetchCount(FetchDescriptor<SippedSchemaV3.Can>()),
      0
    )
    XCTAssertEqual(
      try preview.mainContext.fetchCount(FetchDescriptor<SippedSchemaV3.Can>()),
      0
    )
    XCTAssertEqual(
      try v4.mainContext.fetchCount(FetchDescriptor<SippedSchemaV4.Can>()),
      0
    )
  }

  func testV4DefaultRecordsCanSaveWithoutRelationships() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let can = SippedSchemaV4.Can()
    let tag = SippedSchemaV4.Tag()
    let pack = SippedSchemaV4.ExpeditionPack()
    let item = SippedSchemaV4.ExpeditionItem()
    let association = SippedSchemaV4.GlobalDrinkAssociation()
    let preference = SippedSchemaV4.PortableBrandPreference()
    let appPreference = SippedSchemaV4.PortableAppPreference()
    let layout = SippedSchemaV4.FridgeLayout()

    context.insert(can)
    context.insert(tag)
    context.insert(pack)
    context.insert(item)
    context.insert(association)
    context.insert(preference)
    context.insert(appPreference)
    context.insert(layout)
    try context.save()

    // SwiftData materialises optional to-many relationships as empty arrays after save; the
    // declarations remain optional in schema metadata and are safe when first hydrated as nil.
    XCTAssertEqual(can.flavourTagRecords?.count ?? 0, 0)
    XCTAssertEqual(tag.flavourCanRecords?.count ?? 0, 0)
    XCTAssertEqual(pack.itemRecords?.count ?? 0, 0)
    XCTAssertNil(item.packRecord)
    XCTAssertNil(association.targetCanRecord)
    XCTAssertTrue(association.requiresResolution)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<SippedSchemaV4.Can>()), 1)
    XCTAssertEqual(
      try context.fetchCount(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()),
      1
    )
    XCTAssertEqual(
      try context.fetchCount(FetchDescriptor<SippedSchemaV4.PortableAppPreference>()),
      1
    )
  }

  func testFridgeLayoutMutationValidatesBeforeChangingStoredState() throws {
    let initialDate = Date(timeIntervalSince1970: 1_700_000_000)
    let rejectedDate = Date(timeIntervalSince1970: 1_800_000_000)
    let layout = SippedSchemaV4.FridgeLayout(
      createdAt: initialDate,
      updatedAt: initialDate
    )
    try layout.setPlacements(
      [FridgePlacement(brandIDRaw: "valid", shelf: 0, slot: 0)],
      at: initialDate
    )
    let originalData = try XCTUnwrap(layout.placementsData)
    let originalRevision = layout.revision
    let originalUpdatedAt = layout.updatedAt

    let invalidCases: [([FridgePlacement], FridgeLayoutDocumentError)] = [
      (
        [
          FridgePlacement(brandIDRaw: "duplicate", shelf: 0, slot: 0),
          FridgePlacement(brandIDRaw: "duplicate", shelf: 1, slot: 0),
        ],
        .duplicateBrandID("duplicate")
      ),
      (
        [FridgePlacement(brandIDRaw: "negative", shelf: -1, slot: 0)],
        .negativePosition("negative")
      ),
      (
        [FridgePlacement(brandIDRaw: "span", shelf: 0, slot: 0, span: 0)],
        .invalidSpan("span")
      ),
    ]

    for (placements, expectedError) in invalidCases {
      XCTAssertThrowsError(try layout.setPlacements(placements, at: rejectedDate)) { error in
        XCTAssertEqual(error as? FridgeLayoutDocumentError, expectedError)
      }
      XCTAssertEqual(layout.placementsData, originalData)
      XCTAssertEqual(layout.revision, originalRevision)
      XCTAssertEqual(layout.updatedAt, originalUpdatedAt)
    }

    XCTAssertEqual(
      try layout.decodedDocument()?.placements,
      [FridgePlacement(brandIDRaw: "valid", shelf: 0, slot: 0)]
    )

    // Raw CloudKit hydration may temporarily supply corrupt data. The read seam validates it
    // rather than presenting the payload as a usable fridge arrangement.
    let encoder = JSONEncoder()
    let corruptData = try encoder.encode([
      FridgePlacement(brandIDRaw: "duplicate", shelf: 0, slot: 0),
      FridgePlacement(brandIDRaw: "duplicate", shelf: 1, slot: 0),
    ])
    let corruptLayout = SippedSchemaV4.FridgeLayout(placementsData: corruptData)
    XCTAssertThrowsError(try corruptLayout.decodedDocument()) { error in
      XCTAssertEqual(
        error as? FridgeLayoutDocumentError,
        .duplicateBrandID("duplicate")
      )
    }
    XCTAssertNil(try SippedSchemaV4.FridgeLayout().decodedDocument())
  }

  func testStableIdentityKeysDoNotCollapseLegitimateCanRecords() {
    let sharedBackupID = UUID()
    let first = SippedSchemaV4.Can(syncID: UUID(), backupID: sharedBackupID)
    let second = SippedSchemaV4.Can(syncID: UUID(), backupID: sharedBackupID)

    XCTAssertNotEqual(first.syncID, second.syncID)
    XCTAssertEqual(first.backupID, second.backupID)
    XCTAssertEqual(
      SippedV4IdentityCanonicalizer.tagKey(
        kindRaw: "flavour",
        brandIDRaw: "monster-energy",
        name: "  Citrus  "
      ),
      SippedV4IdentityCanonicalizer.tagKey(
        kindRaw: "FLAVOUR",
        brandIDRaw: "monster-energy",
        name: "citrus"
      )
    )
    // Free-form association and expedition identifiers retain case, accents and inner spacing.
    XCTAssertEqual(
      SippedV4IdentityCanonicalizer.trimmed("  Custom:Élite  Mix  "),
      "Custom:Élite  Mix"
    )

    let globalSpecial = SippedSchemaV4.Tag(
      name: "Gaming",
      kindRaw: TagKind.special.rawValue
    )
    let malformedBrandedSpecial = SippedSchemaV4.Tag(
      name: " gaming ",
      kindRaw: TagKind.special.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let otherBrandFlavour = SippedSchemaV4.Tag(
      name: "Citrus",
      kindRaw: TagKind.flavour.rawValue,
      brandIDRaw: "other-brand"
    )
    XCTAssertEqual(globalSpecial.reconciliationKey, malformedBrandedSpecial.reconciliationKey)
    XCTAssertNotEqual(
      otherBrandFlavour.reconciliationKey,
      SippedSchemaV4.Tag(
        name: "Citrus",
        kindRaw: TagKind.flavour.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue
      ).reconciliationKey
    )
    XCTAssertNotEqual(
      SippedV4IdentityCanonicalizer.tagKey(
        kindRaw: "flavour",
        brandIDRaw: "a|b",
        name: "c"
      ),
      SippedV4IdentityCanonicalizer.tagKey(
        kindRaw: "flavour",
        brandIDRaw: "a",
        name: "b|c"
      )
    )
    XCTAssertNotEqual(
      SippedV4IdentityCanonicalizer.tagKey(
        kindRaw: "flavour",
        brandIDRaw: nil,
        name: "global"
      ),
      SippedV4IdentityCanonicalizer.tagKey(
        kindRaw: "flavour",
        brandIDRaw: "global",
        name: "global"
      )
    )
  }

  func testV4LocalDiskStoreReopensWithoutCloudKit() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v4-local-\(UUID().uuidString)", isDirectory: true)
    let storeURL = directory.appendingPathComponent("staging.store")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let syncID = UUID()
    do {
      let container = try SippedStoreConfiguration.makeV4FixtureContainer(at: storeURL)
      container.mainContext.insert(
        SippedSchemaV4.Can(
          syncID: syncID,
          name: "Local staging record",
          brandIDRaw: BrandID.monsterEnergy.rawValue
        )
      )
      try container.mainContext.save()
    }

    let reopened = try SippedStoreConfiguration.makeV4FixtureContainer(at: storeURL)
    let cans = try reopened.mainContext.fetch(FetchDescriptor<SippedSchemaV4.Can>())
    XCTAssertEqual(cans.map(\.syncID), [syncID])
    XCTAssertEqual(cans.map(\.name), ["Local staging record"])
  }

  func testV3IdentityLedgerSurvivesSourceStoreReopen() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v3-ledger-\(UUID().uuidString)", isDirectory: true)
    let storeURL = directory.appendingPathComponent("source.store")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let backupID = UUID()
    do {
      let container = try SippedStoreConfiguration.makeCurrentContainer(at: storeURL)
      let tag = SippedSchemaV3.Tag(
        name: "Stable tag",
        kind: .flavour,
        brandIDRaw: BrandID.monsterEnergy.rawValue
      )
      let can = SippedSchemaV3.Can(
        name: "Stable can",
        backupID: backupID,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        flavourTags: [tag]
      )
      let association = SippedSchemaV3.GlobalDrinkAssociation(
        globalDrinkKey: "monster-energy:stable",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        targetDrinkBackupID: backupID,
        lastKnownDrinkName: can.name,
        source: .manual
      )
      container.mainContext.insert(tag)
      container.mainContext.insert(can)
      container.mainContext.insert(association)
      try container.mainContext.save()
    }

    var assignments = SippedV4MigrationIdentityAssignments()
    let firstSnapshot: SippedV3ToV4Snapshot = try {
      let container = try SippedStoreConfiguration.makeCurrentContainer(at: storeURL)
      return try SippedV3ToV4Copy.snapshot(
        from: container,
        identityAssignments: &assignments
      )
    }()
    let persistedLedger = try JSONEncoder().encode(assignments)
    var restoredAssignments = try JSONDecoder().decode(
      SippedV4MigrationIdentityAssignments.self,
      from: persistedLedger
    )
    let secondSnapshot: SippedV3ToV4Snapshot = try {
      let container = try SippedStoreConfiguration.makeCurrentContainer(at: storeURL)
      return try SippedV3ToV4Copy.snapshot(
        from: container,
        identityAssignments: &restoredAssignments
      )
    }()

    XCTAssertEqual(Set(firstSnapshot.cans.map(\.syncID)), Set(secondSnapshot.cans.map(\.syncID)))
    XCTAssertEqual(Set(firstSnapshot.tags.map(\.syncID)), Set(secondSnapshot.tags.map(\.syncID)))
    XCTAssertEqual(
      Set(firstSnapshot.associations.map(\.syncID)),
      Set(secondSnapshot.associations.map(\.syncID))
    )
    XCTAssertEqual(assignments, restoredAssignments)
    XCTAssertEqual(assignments.assignmentsBySourceKey.count, 3)
  }

  func testV3IdentityAllocationAbortsWhenPersistentIdentifierCannotBeEncoded() throws {
    let container = try SippedStoreConfiguration.makeCurrentContainer(
      isStoredInMemoryOnly: true
    )
    let tag = SippedSchemaV3.Tag(
      name: "Encoding boundary",
      kind: .flavour,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    container.mainContext.insert(tag)
    try container.mainContext.save()
    var assignments = SippedV4MigrationIdentityAssignments()

    XCTAssertThrowsError(
      try assignments.syncID(
        for: tag,
        entityName: "tag",
        persistentIdentifierEncoder: { _ in
          throw CocoaError(.coderInvalidValue)
        }
      )
    ) { error in
      XCTAssertEqual(
        error as? SippedV4MigrationIdentityError,
        .sourceIdentifierEncodingFailed(entityName: "tag")
      )
    }
    XCTAssertTrue(assignments.assignmentsBySourceKey.isEmpty)
  }

  func testV3SnapshotRejectsUnsavedLiveContextChanges() throws {
    let container = try SippedStoreConfiguration.makeCurrentContainer(
      isStoredInMemoryOnly: true
    )
    container.mainContext.autosaveEnabled = false
    container.mainContext.insert(
      SippedSchemaV3.Can(
        name: "Unsaved user edit",
        brandIDRaw: BrandID.monsterEnergy.rawValue
      )
    )
    var assignments = SippedV4MigrationIdentityAssignments()

    XCTAssertThrowsError(
      try SippedV3ToV4Copy.snapshot(
        from: container,
        identityAssignments: &assignments
      )
    ) { error in
      XCTAssertEqual(error as? SippedV3ToV4CopyError, .sourceHasPendingChanges)
    }
    XCTAssertTrue(assignments.assignmentsBySourceKey.isEmpty)
    container.mainContext.rollback()
  }

  func testV3CopyPreservesValuesRelationshipsAndStableIdentities() throws {
    let sharedBackupID = UUID()
    let uniqueBackupID = UUID()
    let photo = Data([0x43, 0x4B, 0x41])
    let photoRevision = UUID()
    let added = Date(timeIntervalSince1970: 1_700_100_000)
    let bought = Date(timeIntervalSince1970: 1_700_150_000)
    let drank = Date(timeIntervalSince1970: 1_700_175_000)
    let updated = Date(timeIntervalSince1970: 1_700_200_000)
    let itemStorageID = UUID()
    let packInstanceID = UUID()
    let orphanStorageID = UUID()
    var assignments = SippedV4MigrationIdentityAssignments()

    // V3 is fully snapshotted and released before V4 opens. Keeping this source work inside a
    // closure makes the lifetime boundary executable rather than relying on documentation alone.
    let snapshot: SippedV3ToV4Snapshot = try {
      let sourceContainer = try SippedStoreConfiguration.makeCurrentContainer(
        isStoredInMemoryOnly: true
      )
      let source = sourceContainer.mainContext

      let flavour = SippedSchemaV3.Tag(
        name: "Citrus",
        kind: .flavour,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        caffeineMilligrams: 160,
        taurineMilligrams: 2_000,
        sugarGrams: 55,
        completionTotal: 12
      )
      let edition = SippedSchemaV3.Tag(
        name: "Ultra",
        kind: .edition,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        caffeineMilligrams: 150,
        taurineMilligrams: 1_500,
        sugarGrams: 0,
        completionTotal: 8
      )
      let special = SippedSchemaV3.Tag(
        name: "Signed",
        kind: .special,
        completionTotal: 1
      )
      let firstDuplicate = SippedSchemaV3.Can(
        name: "Shared identity one",
        backupID: sharedBackupID,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        catalogueDrinkIDRaw: "catalogue-one",
        aliases: ["First alias"],
        manuallyStoredBarcodes: ["5012345678900"],
        status: .drank,
        buyAgain: .yes,
        notes: "Keep the first record",
        story: "A story",
        hasStory: true,
        hasTexture: true,
        rating: 4.5,
        tasteRating: 4,
        canDesignRating: 3.5,
        chaosRating: 2.5,
        emotionalAttachmentRating: 5,
        photoData: photo,
        photoRevision: photoRevision,
        dateAdded: added,
        dateBought: bought,
        dateDrank: drank,
        customPrice: 3.25,
        customCaffeineMilligrams: 175,
        customTaurineMilligrams: 2_100,
        customSugarGrams: 48,
        customSizeMilliliters: 568,
        isFavourite: true,
        shelfNames: ["Top"],
        contextTags: ["Weekend"],
        occasionTag: .gaming,
        moodTag: .focused,
        occasionTags: ["Gaming", "Social"],
        moodTags: ["Focused", "Excited"],
        temperature: .iced,
        size: .mega,
        flavourTags: [flavour],
        editionTags: [edition],
        specialTags: [special]
      )
      let secondDuplicate = SippedSchemaV3.Can(
        name: "Shared identity two",
        backupID: sharedBackupID,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        status: .bought,
        notes: "Keep the second record",
        dateAdded: updated
      )
      let uniqueCan = SippedSchemaV3.Can(
        name: "Unique target",
        backupID: uniqueBackupID,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        status: .wishlist,
        notes: "Association target",
        dateAdded: updated
      )

      let item = SippedSchemaV3.ExpeditionItem(
        storageID: itemStorageID,
        itemID: "item-1",
        globalDrinkKey: "monster-energy:item-1",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        canonicalName: "Item One",
        brand: "Monster Energy",
        aliases: ["One"],
        availability: "current",
        rarity: "common",
        priority: 3,
        bestStores: ["Shop"],
        itemNotes: "Pack item",
        originalOrder: 1
      )
      let pack = SippedSchemaV3.ExpeditionPack(
        instanceID: packInstanceID,
        packID: "public-pack",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        packType: .country,
        title: "Pack",
        countryOrRegion: "GB",
        lastUpdated: updated,
        sourceNotes: "Source",
        customIcon: "shippingbox.fill",
        importedAt: added,
        isActive: true,
        items: [item]
      )
      let orphan = SippedSchemaV3.ExpeditionItem(
        storageID: orphanStorageID,
        itemID: "orphan",
        globalDrinkKey: "monster-energy:orphan",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        canonicalName: "Orphan",
        brand: "Monster Energy",
        aliases: [],
        availability: "",
        rarity: "",
        priority: 0,
        bestStores: [],
        itemNotes: "",
        originalOrder: 2
      )
      let ambiguousAssociation = SippedSchemaV3.GlobalDrinkAssociation(
        globalDrinkKey: "monster-energy:ambiguous",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        targetDrinkBackupID: sharedBackupID,
        lastKnownDrinkName: "Ambiguous",
        source: .restored,
        updatedAt: updated
      )
      let resolvedAssociation = SippedSchemaV3.GlobalDrinkAssociation(
        globalDrinkKey: "monster-energy:unique",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        targetDrinkBackupID: uniqueBackupID,
        lastKnownDrinkName: "Unique target",
        source: .manual,
        updatedAt: updated
      )

      source.insert(flavour)
      source.insert(edition)
      source.insert(special)
      source.insert(firstDuplicate)
      source.insert(secondDuplicate)
      source.insert(uniqueCan)
      source.insert(pack)
      source.insert(orphan)
      source.insert(ambiguousAssociation)
      source.insert(resolvedAssociation)
      try source.save()

      let result = try SippedV3ToV4Copy.snapshot(
        from: sourceContainer,
        identityAssignments: &assignments,
        migrationDate: updated
      )
      // Snapshotting is read-only; these assertions run before the V3 container is released.
      XCTAssertEqual(try source.fetchCount(FetchDescriptor<SippedSchemaV3.Can>()), 3)
      XCTAssertEqual(firstDuplicate.photoData, photo)
      return result
    }()

    let incompleteSnapshot = SippedV3ToV4Snapshot(
      cans: snapshot.cans,
      tags: [],
      expeditionPacks: snapshot.expeditionPacks,
      expeditionItems: snapshot.expeditionItems,
      associations: snapshot.associations
    )
    let rollbackContainer = try SippedStoreConfiguration.makeV4TestContainer()
    XCTAssertThrowsError(try SippedV3ToV4Copy.copy(incompleteSnapshot, to: rollbackContainer))
    XCTAssertEqual(
      try rollbackContainer.mainContext.fetchCount(FetchDescriptor<SippedSchemaV4.Can>()),
      0,
      "A failed staging copy must roll back records inserted before the missing relationship"
    )

    let destinationContainer = try SippedStoreConfiguration.makeV4TestContainer()
    let report = try SippedV3ToV4Copy.copy(snapshot, to: destinationContainer)

    XCTAssertEqual(
      report,
      SippedV3ToV4CopyReport(
        canCount: 3,
        tagCount: 3,
        expeditionPackCount: 1,
        expeditionItemCount: 2,
        associationCount: 2,
        unresolvedAssociationCount: 1
      )
    )

    let destination = destinationContainer.mainContext
    let copiedCans = try destination.fetch(FetchDescriptor<SippedSchemaV4.Can>())
    let copiedSharedCans = copiedCans.filter { $0.backupID == sharedBackupID }
    XCTAssertEqual(copiedSharedCans.count, 2)
    XCTAssertEqual(Set(copiedSharedCans.map(\.syncID)).count, 2)
    let copiedFirst = try XCTUnwrap(
      copiedSharedCans.first { $0.name == "Shared identity one" }
    )
    XCTAssertEqual(copiedFirst.photoData, photo)
    XCTAssertEqual(copiedFirst.photoRevision, photoRevision)
    XCTAssertEqual(copiedFirst.createdAt, added)
    XCTAssertEqual(copiedFirst.updatedAt, added)
    XCTAssertEqual(copiedFirst.revision, 0)
    XCTAssertEqual(copiedFirst.backupID, sharedBackupID)
    XCTAssertEqual(copiedFirst.brandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertEqual(copiedFirst.catalogueDrinkIDRaw, "catalogue-one")
    XCTAssertEqual(copiedFirst.aliases, ["First alias"])
    XCTAssertEqual(copiedFirst.manuallyStoredBarcodes, ["5012345678900"])
    XCTAssertEqual(copiedFirst.statusRaw, CanStatus.drank.rawValue)
    XCTAssertEqual(copiedFirst.notes, "Keep the first record")
    XCTAssertEqual(copiedFirst.story, "A story")
    XCTAssertTrue(copiedFirst.hasStory)
    XCTAssertTrue(copiedFirst.hasTexture)
    XCTAssertEqual(copiedFirst.rating, 4.5)
    XCTAssertEqual(copiedFirst.tasteRating, 4)
    XCTAssertEqual(copiedFirst.canDesignRating, 3.5)
    XCTAssertEqual(copiedFirst.chaosRating, 2.5)
    XCTAssertEqual(copiedFirst.emotionalAttachmentRating, 5)
    XCTAssertEqual(copiedFirst.dateAdded, added)
    XCTAssertEqual(copiedFirst.dateBought, bought)
    XCTAssertEqual(copiedFirst.dateDrank, drank)
    XCTAssertEqual(copiedFirst.customPrice, 3.25)
    XCTAssertEqual(copiedFirst.customCaffeineMilligrams, 175)
    XCTAssertEqual(copiedFirst.customTaurineMilligrams, 2_100)
    XCTAssertEqual(copiedFirst.customSugarGrams, 48)
    XCTAssertEqual(copiedFirst.customSizeMilliliters, 568)
    XCTAssertTrue(copiedFirst.isFavourite)
    XCTAssertEqual(copiedFirst.shelfNames, ["Top"])
    XCTAssertEqual(copiedFirst.contextTags, ["Weekend"])
    XCTAssertEqual(copiedFirst.occasionTagRaw, CanOccasion.gaming.rawValue)
    XCTAssertEqual(copiedFirst.moodTagRaw, CanMood.focused.rawValue)
    XCTAssertEqual(copiedFirst.occasionTags, ["Gaming", "Social"])
    XCTAssertEqual(copiedFirst.moodTags, ["Focused", "Excited"])
    XCTAssertEqual(copiedFirst.temperatureRaw, DrinkTemperature.iced.rawValue)
    XCTAssertEqual(copiedFirst.sizeRaw, CanSize.mega.rawValue)
    XCTAssertEqual(copiedFirst.buyAgainRaw, BuyAgain.yes.rawValue)
    XCTAssertEqual(copiedFirst.flavourTags.map(\.name), ["Citrus"])
    XCTAssertEqual(copiedFirst.editionTags.map(\.name), ["Ultra"])
    XCTAssertEqual(copiedFirst.specialTags.map(\.name), ["Signed"])

    let copiedTags = try destination.fetch(FetchDescriptor<SippedSchemaV4.Tag>())
    let copiedFlavour = try XCTUnwrap(copiedTags.first { $0.name == "Citrus" })
    XCTAssertEqual(copiedFlavour.createdAt, updated)
    XCTAssertEqual(copiedFlavour.updatedAt, updated)
    XCTAssertEqual(copiedFlavour.revision, 0)
    XCTAssertEqual(copiedFlavour.kindRaw, TagKind.flavour.rawValue)
    XCTAssertEqual(copiedFlavour.brandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertEqual(copiedFlavour.caffeineMilligrams, 160)
    XCTAssertEqual(copiedFlavour.taurineMilligrams, 2_000)
    XCTAssertEqual(copiedFlavour.sugarGrams, 55)
    XCTAssertEqual(copiedFlavour.completionTotal, 12)
    XCTAssertEqual(copiedFlavour.flavourCans.map(\.syncID), [copiedFirst.syncID])
    let copiedEdition = try XCTUnwrap(copiedTags.first { $0.name == "Ultra" })
    XCTAssertEqual(copiedEdition.editionCans.map(\.syncID), [copiedFirst.syncID])
    let copiedSpecial = try XCTUnwrap(copiedTags.first { $0.name == "Signed" })
    XCTAssertNil(copiedSpecial.brandIDRaw)
    XCTAssertEqual(copiedSpecial.specialCans.map(\.syncID), [copiedFirst.syncID])

    let copiedPacks = try destination.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionPack>())
    let copiedItems = try destination.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionItem>())
    XCTAssertEqual(copiedPacks.map(\.syncID), [packInstanceID])
    let copiedPack = try XCTUnwrap(copiedPacks.first)
    XCTAssertEqual(copiedPack.createdAt, added)
    XCTAssertEqual(copiedPack.updatedAt, updated)
    XCTAssertEqual(copiedPack.revision, 0)
    XCTAssertEqual(copiedPack.packID, "public-pack")
    XCTAssertEqual(copiedPack.brandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertEqual(copiedPack.packTypeRaw, ExpeditionPackType.country.rawValue)
    XCTAssertEqual(copiedPack.title, "Pack")
    XCTAssertEqual(copiedPack.countryOrRegion, "GB")
    XCTAssertEqual(copiedPack.lastUpdated, updated)
    XCTAssertEqual(copiedPack.sourceNotes, "Source")
    XCTAssertEqual(copiedPack.customIcon, "shippingbox.fill")
    XCTAssertEqual(copiedPack.importedAt, added)
    XCTAssertTrue(copiedPack.isActive)
    XCTAssertEqual(Set(copiedItems.map(\.syncID)), Set([itemStorageID, orphanStorageID]))
    let copiedItem = try XCTUnwrap(copiedItems.first { $0.syncID == itemStorageID })
    XCTAssertEqual(copiedItem.createdAt, added)
    XCTAssertEqual(copiedItem.updatedAt, updated)
    XCTAssertEqual(copiedItem.revision, 0)
    XCTAssertEqual(copiedItem.itemID, "item-1")
    XCTAssertEqual(copiedItem.globalDrinkKey, "monster-energy:item-1")
    XCTAssertEqual(copiedItem.brandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertEqual(copiedItem.canonicalName, "Item One")
    XCTAssertEqual(copiedItem.brand, "Monster Energy")
    XCTAssertEqual(copiedItem.aliases, ["One"])
    XCTAssertEqual(copiedItem.availability, "current")
    XCTAssertEqual(copiedItem.rarity, "common")
    XCTAssertEqual(copiedItem.priority, 3)
    XCTAssertEqual(copiedItem.bestStores, ["Shop"])
    XCTAssertEqual(copiedItem.itemNotes, "Pack item")
    XCTAssertEqual(copiedItem.originalOrder, 1)
    XCTAssertEqual(copiedItem.pack?.syncID, packInstanceID)
    XCTAssertNil(copiedItems.first { $0.syncID == orphanStorageID }?.pack)

    let copiedAssociations = try destination.fetch(
      FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()
    )
    let ambiguous = try XCTUnwrap(
      copiedAssociations.first { $0.globalDrinkKey == "monster-energy:ambiguous" }
    )
    XCTAssertTrue(ambiguous.requiresResolution)
    XCTAssertEqual(ambiguous.createdAt, updated)
    XCTAssertEqual(ambiguous.updatedAt, updated)
    XCTAssertEqual(ambiguous.revision, 0)
    XCTAssertEqual(ambiguous.brandIDRaw, BrandID.monsterEnergy.rawValue)
    XCTAssertEqual(ambiguous.targetDrinkBackupID, sharedBackupID)
    XCTAssertEqual(ambiguous.lastKnownDrinkName, "Ambiguous")
    XCTAssertEqual(ambiguous.sourceRaw, GlobalDrinkAssociationSource.restored.rawValue)
    XCTAssertNil(ambiguous.targetCanSyncID)
    XCTAssertNil(ambiguous.targetCan)
    let resolved = try XCTUnwrap(
      copiedAssociations.first { $0.globalDrinkKey == "monster-energy:unique" }
    )
    XCTAssertFalse(resolved.requiresResolution)
    XCTAssertEqual(resolved.targetDrinkBackupID, uniqueBackupID)
    XCTAssertEqual(resolved.lastKnownDrinkName, "Unique target")
    XCTAssertEqual(resolved.sourceRaw, GlobalDrinkAssociationSource.manual.rawValue)
    XCTAssertEqual(resolved.targetCan?.backupID, uniqueBackupID)
    XCTAssertEqual(resolved.targetCanSyncID, resolved.targetCan?.syncID)

    // Rewriting the same value snapshot models an interrupted seed retry and must be idempotent.
    let assignedIDs = assignments.assignmentsBySourceKey
    _ = try SippedV3ToV4Copy.copy(snapshot, to: destinationContainer)
    XCTAssertEqual(assignments.assignmentsBySourceKey, assignedIDs)
    XCTAssertEqual(try destination.fetchCount(FetchDescriptor<SippedSchemaV4.Can>()), 3)
    XCTAssertEqual(
      try destination.fetchCount(FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()),
      2
    )
  }

  func testInitialSeedCopyPreservesV4MetadataAndRejectsAConflictingRetry() throws {
    let createdAt = Date(timeIntervalSince1970: 1_800_200_000)
    let updatedAt = Date(timeIntervalSince1970: 1_800_200_500)
    let sourceContainer = try SippedStoreConfiguration.makeV4TestContainer()
    let source = sourceContainer.mainContext
    let tag = SippedSchemaV4.Tag(
      syncID: UUID(uuidString: "71000000-0000-4000-8000-000000000001")!,
      createdAt: createdAt,
      updatedAt: updatedAt,
      revision: 7,
      name: "Cloud-safe tag",
      kind: .flavour,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let can = SippedSchemaV4.Can(
      syncID: UUID(uuidString: "72000000-0000-4000-8000-000000000001")!,
      backupID: UUID(uuidString: "72000000-0000-4000-8000-000000000002")!,
      createdAt: createdAt,
      updatedAt: updatedAt,
      revision: 8,
      name: "Cloud-safe can",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      notes: "Preserve this payload",
      photoRevision: UUID(uuidString: "72000000-0000-4000-8000-000000000003")!,
      dateAdded: createdAt,
      flavourTagRecords: [tag],
      editionTagRecords: [],
      specialTagRecords: []
    )
    let pack = SippedSchemaV4.ExpeditionPack(
      syncID: UUID(uuidString: "73000000-0000-4000-8000-000000000001")!,
      createdAt: createdAt,
      updatedAt: updatedAt,
      revision: 9,
      packID: "metadata-pack",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      packType: .custom,
      title: "Metadata pack",
      lastUpdated: updatedAt,
      importedAt: createdAt,
      isActive: true
    )
    let item = SippedSchemaV4.ExpeditionItem(
      syncID: UUID(uuidString: "73000000-0000-4000-8000-000000000002")!,
      createdAt: createdAt,
      updatedAt: updatedAt,
      revision: 10,
      itemID: "metadata-item",
      globalDrinkKey: "monster-energy:metadata-item",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      canonicalName: "Metadata item",
      brand: "Monster Energy",
      aliasValues: nil,
      availability: "current",
      rarity: "common",
      priority: 1,
      bestStoreValues: nil,
      itemNotes: "Nil arrays must remain nil",
      originalOrder: 0,
      packRecord: pack
    )
    let association = SippedSchemaV4.GlobalDrinkAssociation(
      syncID: UUID(uuidString: "74000000-0000-4000-8000-000000000001")!,
      createdAt: createdAt,
      updatedAt: updatedAt,
      revision: 11,
      globalDrinkKey: item.globalDrinkKey,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      targetDrinkBackupID: can.backupID,
      targetCanSyncID: can.syncID,
      lastKnownDrinkName: can.name,
      source: .manual,
      requiresResolution: false,
      targetCanRecord: can
    )
    let brandIDRaw = BrandID.monsterEnergy.rawValue
    let portableBrand = SippedSchemaV4.PortableBrandPreference(
      syncID: SippedPortablePreferenceIdentity.brand(brandIDRaw),
      createdAt: createdAt,
      updatedAt: updatedAt,
      revision: 12,
      brandIDRaw: brandIDRaw,
      isEnabled: true,
      isVisibleInFridge: true,
      logicalOrder: 0,
      displayName: "Monster Energy"
    )
    let appPreference = SippedSchemaV4.PortableAppPreference(
      syncID: SippedPortablePreferenceIdentity.appPreference(
        SippedAppTheme.storageKey
      ),
      createdAt: createdAt,
      updatedAt: updatedAt,
      revision: 13,
      keyRaw: SippedAppTheme.storageKey,
      valueData: try PortablePreferenceValueDocument.text("berry").encoded()
    )
    let layout = SippedSchemaV4.FridgeLayout(
      syncID: SippedPortablePreferenceIdentity.fridgeLayout(),
      createdAt: createdAt,
      updatedAt: updatedAt,
      revision: 14,
      placementsData: try JSONEncoder().encode([
        FridgePlacement(brandIDRaw: brandIDRaw, shelf: 0, slot: 0)
      ])
    )
    // Every domain participates so the bridge proves mutation metadata, optional payload storage
    // and relationships together rather than as isolated happy paths.
    for model: any PersistentModel in [
      tag, can, pack, item, association, portableBrand, appPreference, layout,
    ] {
      source.insert(model)
    }
    try source.save()

    let expected = try SippedV4AdoptionSnapshot.capture(from: sourceContainer)
    XCTAssertNil(expected.content.expeditionItems.first?.aliases)
    XCTAssertNil(expected.content.expeditionItems.first?.bestStores)
    let destinationContainer = try SippedStoreConfiguration.makeV4TestContainer()
    try expected.copy(to: destinationContainer)
    let firstCopy = try SippedV4AdoptionSnapshot.capture(from: destinationContainer)
    XCTAssertEqual(firstCopy.content, expected.content)
    XCTAssertEqual(firstCopy.portable, expected.portable)

    // An exact retry is a no-op. A different same-ID record is rejected before either content or
    // portable rows can be changed.
    try expected.copy(to: destinationContainer)
    let destination = ModelContext(destinationContainer)
    let copiedCan = try XCTUnwrap(
      try destination.fetch(FetchDescriptor<SippedSchemaV4.Can>()).first
    )
    copiedCan.notes = "Newer independent edit"
    copiedCan.recordMutation(at: updatedAt.addingTimeInterval(100))
    try destination.save()
    let beforeRejectedRetry = try SippedV4AdoptionSnapshot.capture(
      from: destinationContainer
    )
    XCTAssertThrowsError(try expected.copy(to: destinationContainer)) { error in
      guard case SippedV3ToV4CopyError.conflictingDestinationRecord(
        entityName: "can",
        syncID: copiedCan.syncID
      ) = error else {
        return XCTFail("Unexpected error: \(error)")
      }
    }
    XCTAssertEqual(
      try SippedV4AdoptionSnapshot.capture(from: destinationContainer).content,
      beforeRejectedRetry.content
    )
  }
}
