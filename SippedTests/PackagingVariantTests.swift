import CoreData
import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class PackagingVariantTests: XCTestCase {
  // V7 keeps the packaging graph additive while adding CloudKit-safe story and tombstone state.
  func testV7SchemaIsAdditiveAndCloudKitSafe() throws {
    let schema = SippedStoreConfiguration.v7Schema

    XCTAssertEqual(schema.version, Schema.Version(7, 0, 0))
    XCTAssertEqual(
      Set(schema.entities.map(\.name)),
      Set(SippedStoreConfiguration.v4Schema.entities.map(\.name)).union([
        "DrinkFamily", "PackagingVariant", "PackagingVariantLink",
      ])
    )
    for entityName in ["DrinkFamily", "PackagingVariant", "PackagingVariantLink"] {
      let entity = try XCTUnwrap(schema.entitiesByName[entityName])
      XCTAssertTrue(entity.relationships.isEmpty)
      for attribute in entity.attributes {
        XCTAssertFalse(attribute.isUnique)
        if !attribute.isOptional {
          XCTAssertNotNil(
            attribute.defaultValue,
            "\(entityName).\(attribute.name) needs a CloudKit-safe default"
          )
        }
      }
    }
    XCTAssertTrue(try XCTUnwrap(schema.entitiesByName["DrinkFamily"])
      .attributes.first(where: { $0.name == "sharedStory" })?.isOptional == true)

    // CloudKit-backed stores reject property renames during migration. V7 must retain the frozen
    // legacy field and add its durable application tombstone as a genuinely new attribute.
    for entityName in ["DrinkFamily", "PackagingVariant"] {
      let entity = try XCTUnwrap(schema.entitiesByName[entityName])
      XCTAssertNotNil(entity.attributes.first(where: { $0.name == "isDeleted" }))
      XCTAssertNotNil(entity.attributes.first(where: { $0.name == "isTombstoned" }))
    }

    #if DEBUG && !os(visionOS)
    let managedModel = try XCTUnwrap(NSManagedObjectModel.makeManagedObjectModel(for: schema))
    for entityName in ["DrinkFamily", "PackagingVariant"] {
      let managedEntity = try XCTUnwrap(managedModel.entitiesByName[entityName])
      let tombstone = try XCTUnwrap(managedEntity.attributesByName["isTombstoned"])
      XCTAssertEqual(
        tombstone.renamingIdentifier,
        "isTombstoned",
        "\(entityName).isTombstoned must not rename the frozen isDeleted field"
      )
    }
    #endif
  }

  // Opening the existing physical V4 store through V5 proves migration retains Can identity and
  // does not invent a family, variant, or assignment for any historical physical record.
  func testV4StoreMigratesToV5WithoutInventingVariants() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v5-migration-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let storeURL = directory.appendingPathComponent("store.sqlite")
    let canSyncID = UUID()
    let backupID = UUID()

    do {
      let v4 = try SippedStoreConfiguration.makeV4LocalApplicationContainer(at: storeURL)
      v4.mainContext.insert(Can(
        syncID: canSyncID,
        name: "Migration record",
        backupID: backupID,
        brandIDRaw: BrandID.monsterEnergy.rawValue
      ))
      try v4.mainContext.save()
    }

    let v5 = try SippedStoreConfiguration.makeV5LocalApplicationContainer(at: storeURL)
    let cans = try v5.mainContext.fetch(FetchDescriptor<Can>())
    XCTAssertEqual(cans.map(\.syncID), [canSyncID])
    XCTAssertEqual(cans.map(\.backupID), [backupID])
    XCTAssertEqual(
      try v5.mainContext.fetchCount(FetchDescriptor<SippedSchemaV5.DrinkFamily>()),
      0
    )
    XCTAssertEqual(
      try v5.mainContext.fetchCount(FetchDescriptor<SippedSchemaV5.PackagingVariant>()),
      0
    )
    XCTAssertEqual(try v5.mainContext.fetchCount(FetchDescriptor<PackagingVariantLink>()), 0)
  }

  // A phone which opened the first V5 packaging build must migrate its exact graph before V7
  // seeds shared details; changing the V5 model in place would make that store unreadable.
  func testV5StoreMigratesToV7AndSeedsSharedProfileFromEarliestLinkedRecord() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v7-from-v5-migration-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let storeURL = directory.appendingPathComponent("store.sqlite")
    let familyID = DrinkFamilyID.user(UUID())
    let familySyncID = UUID()
    let variantID = UUID()
    let canID = UUID()

    do {
      let v5 = try SippedStoreConfiguration.makeV5LocalApplicationContainer(at: storeURL)
      let can = Can(
        syncID: canID,
        name: "Earliest shared source",
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        aliases: ["Legacy alias"],
        rating: 4.25,
        tasteRating: 4.5,
        dateAdded: Date(timeIntervalSince1970: 100)
      )
      v5.mainContext.insert(can)
      v5.mainContext.insert(SippedSchemaV5.DrinkFamily(
        syncID: familySyncID,
        familyIDRaw: familyID.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        displayName: "Canonical family name"
      ))
      v5.mainContext.insert(SippedSchemaV5.PackagingVariant(
        syncID: variantID,
        familyIDRaw: familyID.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        displayLabel: "Legacy package"
      ))
      v5.mainContext.insert(PackagingVariantLink(
        canSyncID: canID,
        variantID: variantID,
        familyIDRaw: familyID.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        isLinked: true,
        requiresResolution: false
      ))
      try v5.mainContext.save()
    }

    let v7 = try SippedStoreConfiguration.makeV7LocalApplicationContainer(at: storeURL)
    let family = try XCTUnwrap(v7.mainContext.fetch(FetchDescriptor<DrinkFamily>()).first)
    XCTAssertEqual(family.syncID, familySyncID)
    XCTAssertFalse(family.sharedProfileIsSet)
    try PackagingVariantStore.reconcile(in: v7.mainContext)
    XCTAssertTrue(family.sharedProfileIsSet)
    XCTAssertEqual(family.displayName, "Canonical family name")
    XCTAssertEqual(family.sharedAliases, ["Legacy alias"])
    XCTAssertEqual(family.sharedRating, 4.25)
    XCTAssertEqual(family.sharedTasteRating, 4.5)
    XCTAssertEqual(
      try v7.mainContext.fetch(FetchDescriptor<PackagingVariant>()).map(\.syncID),
      [variantID]
    )
    XCTAssertEqual(
      try v7.mainContext.fetch(FetchDescriptor<PackagingVariantLink>()).map(\.canSyncID),
      [canID]
    )
    XCTAssertNil(family.sharedStory)
    // A second pass should be a true no-op, allowing launch hydration to reuse its verified
    // snapshot instead of fetching and validating the entire graph again.
    XCTAssertFalse(try PackagingVariantStore.reconcile(in: v7.mainContext))
  }

  // A device which already opened V6 must retain the exact family profile and packaging graph
  // while the new optional story authority starts disabled.
  func testV6StoreMigratesToV7WithoutInventingSharedStory() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-v7-from-v6-migration-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let storeURL = directory.appendingPathComponent("store.sqlite")
    let familyID = DrinkFamilyID.user(UUID())
    let familySyncID = UUID()
    let variantID = UUID()
    let canID = UUID()

    do {
      let v6 = try SippedStoreConfiguration.makeV6LocalApplicationContainer(at: storeURL)
      v6.mainContext.insert(Can(
        syncID: canID,
        name: "Existing V6 drink",
        brandIDRaw: BrandID.redBull.rawValue,
        story: "Package-specific story"
      ))
      v6.mainContext.insert(SippedSchemaV6.DrinkFamily(
        syncID: familySyncID,
        familyIDRaw: familyID.rawValue,
        brandIDRaw: BrandID.redBull.rawValue,
        displayName: "Existing V6 drink",
        sharedProfileIsSet: true,
        sharedAliases: ["Existing alias"],
        sharedRating: 4.5,
        sharedFlavourTagSyncIDRaws: []
      ))
      v6.mainContext.insert(SippedSchemaV5.PackagingVariant(
        syncID: variantID,
        familyIDRaw: familyID.rawValue,
        brandIDRaw: BrandID.redBull.rawValue,
        displayLabel: "Existing package"
      ))
      v6.mainContext.insert(PackagingVariantLink(
        canSyncID: canID,
        variantID: variantID,
        familyIDRaw: familyID.rawValue,
        brandIDRaw: BrandID.redBull.rawValue,
        requiresResolution: false
      ))
      try v6.mainContext.save()
    }

    let v7 = try SippedStoreConfiguration.makeV7LocalApplicationContainer(at: storeURL)
    let family = try XCTUnwrap(v7.mainContext.fetch(FetchDescriptor<DrinkFamily>()).first)
    XCTAssertEqual(family.syncID, familySyncID)
    XCTAssertEqual(family.sharedAliases, ["Existing alias"])
    XCTAssertEqual(family.sharedRating, 4.5)
    XCTAssertNil(family.sharedStory)
    XCTAssertEqual(try v7.mainContext.fetch(FetchDescriptor<Can>()).first?.story,
      "Package-specific story")
    XCTAssertEqual(try v7.mainContext.fetch(FetchDescriptor<PackagingVariant>()).first?.syncID,
      variantID)
    XCTAssertFalse(family.isTombstoned)
    XCTAssertFalse(try XCTUnwrap(
      v7.mainContext.fetch(FetchDescriptor<PackagingVariant>()).first
    ).isTombstoned)
  }

  // Enabling iCloud after local authoring must seed the packaging graph through the same exact,
  // insert-only snapshot boundary as the established physical collection records.
  func testV5PackagingAdoptionSnapshotCopiesAndVerifiesExactGraph() throws {
    let source = try SippedStoreConfiguration.makeV7TestContainer()
    let sourceContext = source.mainContext
    let can = Can(name: "Seeded record", brandIDRaw: BrandID.monsterEnergy.rawValue)
    sourceContext.insert(can)
    let family = try PackagingVariantStore.createFamily(
      id: .user(UUID()),
      brandID: .monsterEnergy,
      catalogueDrinkID: nil,
      displayName: "Seeded family",
      context: sourceContext
    )
    let variant = try PackagingVariantStore.createVariant(
      family: family,
      values: values("Seeded package", year: 2026, market: "UK"),
      logicalOrder: 0,
      context: sourceContext
    )
    try PackagingVariantStore.assign(
      can: can,
      to: variant,
      family: family,
      links: [],
      context: sourceContext
    )
    try sourceContext.save()

    let snapshot = try XCTUnwrap(SippedV5PackagingAdoptionSnapshot.capture(from: source))
    XCTAssertEqual(snapshot.counts, .init(families: 1, variants: 1, links: 1))
    let sourceVerification = try SippedV4VerificationSnapshot.capture(from: source)
    XCTAssertEqual(sourceVerification.packagingCounts, snapshot.counts)
    XCTAssertEqual(sourceVerification.packagingHash?.count, 64)

    let destination = try SippedStoreConfiguration.makeV7TestContainer()
    destination.mainContext.insert(Can(
      syncID: can.syncID,
      name: can.name,
      brandIDRaw: can.brandIDRaw
    ))
    try destination.mainContext.save()
    try snapshot.copy(to: destination)
    XCTAssertEqual(try SippedV5PackagingAdoptionSnapshot.capture(from: destination), snapshot)
    XCTAssertEqual(
      try SippedV4VerificationSnapshot.capture(from: destination).packagingHash,
      sourceVerification.packagingHash
    )
  }

  // Reviewed recovery can add an exact local packaging graph beside unrelated cloud content, then
  // resume idempotently without replacing either graph or inventing a cross-family assignment.
  func testReviewedPackagingInsertPreservesUnrelatedCloudGraphAndResumesExactly() throws {
    let source = try SippedStoreConfiguration.makeV7TestContainer()
    let sourceContext = source.mainContext
    let sourceCan = Can(name: "Recovered record", brandIDRaw: BrandID.monsterEnergy.rawValue)
    sourceContext.insert(sourceCan)
    let sourceFamily = try PackagingVariantStore.createFamily(
      id: .user(UUID()),
      brandID: .monsterEnergy,
      catalogueDrinkID: nil,
      displayName: "Recovered family",
      context: sourceContext
    )
    let sourceVariant = try PackagingVariantStore.createVariant(
      family: sourceFamily,
      values: values("Recovered package"),
      logicalOrder: 0,
      context: sourceContext
    )
    try PackagingVariantStore.assign(
      can: sourceCan,
      to: sourceVariant,
      family: sourceFamily,
      links: [],
      context: sourceContext
    )
    try sourceContext.save()
    let snapshot = try XCTUnwrap(SippedV5PackagingAdoptionSnapshot.capture(from: source))

    let destination = try SippedStoreConfiguration.makeV7TestContainer()
    let destinationContext = destination.mainContext
    destinationContext.insert(Can(
      syncID: sourceCan.syncID,
      name: sourceCan.name,
      brandIDRaw: sourceCan.brandIDRaw
    ))
    let cloudCan = Can(name: "Cloud record", brandIDRaw: BrandID.redBull.rawValue)
    destinationContext.insert(cloudCan)
    let cloudFamily = try PackagingVariantStore.createFamily(
      id: .user(UUID()),
      brandID: .redBull,
      catalogueDrinkID: nil,
      displayName: "Cloud family",
      context: destinationContext
    )
    let cloudVariant = try PackagingVariantStore.createVariant(
      family: cloudFamily,
      values: values("Cloud package"),
      logicalOrder: 0,
      context: destinationContext
    )
    try PackagingVariantStore.assign(
      can: cloudCan,
      to: cloudVariant,
      family: cloudFamily,
      links: [],
      context: destinationContext
    )
    try destinationContext.save()

    XCTAssertEqual(try snapshot.preflightReviewedInsert(in: destination), 0)
    try snapshot.copyReviewedInsert(to: destination)
    XCTAssertEqual(try snapshot.preflightReviewedInsert(in: destination), 3)
    XCTAssertEqual(try destinationContext.fetchCount(FetchDescriptor<DrinkFamily>()), 2)
    XCTAssertEqual(try destinationContext.fetchCount(FetchDescriptor<PackagingVariant>()), 2)
    XCTAssertEqual(
      try destinationContext.fetch(FetchDescriptor<PackagingVariantLink>()).filter(\.isLinked).count,
      2
    )
    XCTAssertEqual(
      PackagingVariantStore.resolve(
        can: cloudCan,
        families: [cloudFamily],
        variants: [cloudVariant],
        links: try destinationContext.fetch(FetchDescriptor<PackagingVariantLink>())
      ),
      .resolved(cloudVariant.presentation)
    )
  }

  // Family identity uses only an exact catalogue key or an explicit UUID. Matching mutable
  // names, barcodes, and photo bytes therefore cannot silently merge unrelated user records.
  func testFamilyIdentityNeverInfersFromMutableCanMetadata() {
    let sharedPhoto = Data([0x53, 0x49, 0x50])
    let first = Can(
      name: "Same visible name",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      manuallyStoredBarcodes: ["5000000000000"],
      photoData: sharedPhoto
    )
    let second = Can(
      name: "Same visible name",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      manuallyStoredBarcodes: ["5000000000000"],
      photoData: sharedPhoto
    )
    XCTAssertNil(PackagingVariantStore.catalogueFamilyID(for: first))
    XCTAssertNil(PackagingVariantStore.catalogueFamilyID(for: second))

    first.catalogueDrinkIDRaw = "exact-a"
    second.catalogueDrinkIDRaw = "exact-b"
    XCTAssertNotEqual(
      PackagingVariantStore.catalogueFamilyID(for: first),
      PackagingVariantStore.catalogueFamilyID(for: second)
    )
    XCTAssertNotEqual(DrinkFamilyID.user(UUID()), DrinkFamilyID.user(UUID()))
    XCTAssertNotEqual(
      DrinkFamilyID.catalogue(brandID: .monsterEnergy, catalogueDrinkID: "original"),
      DrinkFamilyID.catalogue(brandID: .redBull, catalogueDrinkID: "original")
    )
  }

  // Authoring validates the same canonical ownership contract as backup restore, and refuses a
  // second live family or variant identity before either could become a CloudKit ambiguity.
  func testStoreRejectsInvalidAndDuplicateStableIdentities() throws {
    let container = try SippedStoreConfiguration.makeV7TestContainer()
    let context = container.mainContext
    let catalogueID = DrinkFamilyID.catalogue(
      brandID: .monsterEnergy,
      catalogueDrinkID: "exact-drink"
    )
    XCTAssertThrowsError(try PackagingVariantStore.createFamily(
      id: catalogueID,
      brandID: .monsterEnergy,
      catalogueDrinkID: nil,
      displayName: "Missing catalogue ownership",
      context: context
    ))
    XCTAssertThrowsError(try PackagingVariantStore.createFamily(
      id: catalogueID,
      brandID: .redBull,
      catalogueDrinkID: "exact-drink",
      displayName: "Wrong brand ownership",
      context: context
    ))

    let familyID = DrinkFamilyID.user(UUID())
    let family = try PackagingVariantStore.createFamily(
      id: familyID,
      brandID: .monsterEnergy,
      catalogueDrinkID: nil,
      displayName: "Stable family",
      context: context
    )
    try context.save()
    XCTAssertThrowsError(try PackagingVariantStore.createFamily(
      id: familyID,
      brandID: .monsterEnergy,
      catalogueDrinkID: nil,
      displayName: "Duplicate family",
      context: context
    ))

    let variantID = UUID()
    _ = try PackagingVariantStore.createVariant(
      id: variantID,
      family: family,
      values: values("Stable variant"),
      logicalOrder: 0,
      context: context
    )
    try context.save()
    XCTAssertThrowsError(try PackagingVariantStore.createVariant(
      id: variantID,
      family: family,
      values: values("Duplicate variant"),
      logicalOrder: 1,
      context: context
    ))
  }

  // Assignment lives outside Can, so moving, archiving, ordering and unlinking variants cannot
  // alter physical-record identity, dates, status, notes, or collection counts. Shared drink
  // values change only when a family is seeded or a linked drink-level edit is saved.
  func testAssignmentLifecyclePreservesCanMetadataAndEnforcesSafeDeletion() throws {
    let container = try SippedStoreConfiguration.makeV7TestContainer()
    let context = container.mainContext
    let can = Can(
      name: "Original",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      status: .drank,
      notes: "Physical metadata",
      rating: 4.5
    )
    let other = Can(name: "Second", brandIDRaw: BrandID.monsterEnergy.rawValue)
    context.insert(can)
    context.insert(other)
    let family = try PackagingVariantStore.createFamily(
      id: .user(UUID()),
      brandID: .monsterEnergy,
      catalogueDrinkID: nil,
      displayName: "Original",
      context: context
    )
    let first = try PackagingVariantStore.createVariant(
      family: family,
      values: values("Launch can", year: 2002),
      logicalOrder: 0,
      context: context
    )
    let second = try PackagingVariantStore.createVariant(
      family: family,
      values: values("Refresh can", year: 2006),
      logicalOrder: 1,
      context: context
    )
    try context.save()
    let originalRevision = can.revision
    let originalBackupID = can.backupID
    let originalSyncID = can.syncID

    try PackagingVariantStore.assign(
      can: can,
      to: first,
      family: family,
      links: [],
      context: context
    )
    var links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    try PackagingVariantStore.assign(
      can: can,
      to: second,
      family: family,
      links: links,
      context: context
    )
    PackagingVariantStore.setArchived(second, isArchived: true)
    PackagingVariantStore.reorder([second, first])
    try context.save()

    links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<Can>()), 2)
    XCTAssertEqual(can.syncID, originalSyncID)
    XCTAssertEqual(can.backupID, originalBackupID)
    XCTAssertEqual(can.revision, originalRevision)
    XCTAssertEqual(can.status, .drank)
    XCTAssertEqual(can.notes, "Physical metadata")
    XCTAssertEqual(can.rating, 4.5)
    XCTAssertEqual(PackagingVariantStore.activeLink(for: can, links: links)?.variantID, second.syncID)
    XCTAssertEqual(first.logicalOrder, 1)
    XCTAssertEqual(second.logicalOrder, 0)
    XCTAssertThrowsError(try PackagingVariantStore.deleteVariant(second, links: links))

    // The explicit destructive path deactivates only the scalar assignment before deleting the
    // variant. The physical Can identity, metadata and tracking fields must survive unchanged.
    XCTAssertEqual(
      try PackagingVariantStore.deleteVariantUnlinkingRecords(second, links: links),
      1
    )
    XCTAssertNil(PackagingVariantStore.activeLink(for: can, links: links))
    XCTAssertTrue(second.isTombstoned)
    XCTAssertTrue(second.isArchived)
    // The reserved `PersistentModel.isDeleted` name used by V5 reset on Save. Persisting and
    // re-fetching proves the additive V7 tombstone fixes the exact resurrection reported in-app.
    try context.save()
    XCTAssertTrue(try XCTUnwrap(
      context.fetch(FetchDescriptor<PackagingVariant>()).first { $0.syncID == second.syncID }
    ).isTombstoned)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<Can>()), 2)
    XCTAssertEqual(can.syncID, originalSyncID)
    XCTAssertEqual(can.backupID, originalBackupID)
    XCTAssertEqual(can.revision, originalRevision)
    XCTAssertEqual(can.status, .drank)
    XCTAssertEqual(can.notes, "Physical metadata")
    XCTAssertEqual(can.rating, 4.5)
    try PackagingVariantStore.assign(
      can: other,
      to: first,
      family: family,
      links: links,
      context: context
    )
    links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    XCTAssertThrowsError(
      try PackagingVariantStore.deleteFamily(family, variants: [first, second], links: links)
    )
  }

  // One family owns taste-level values, while the exact packaging and context fields requested by
  // the feature remain independent on every physical Can record.
  func testSharedDrinkProfilePropagatesWithoutReplacingVariantSpecificDetails() throws {
    let container = try SippedStoreConfiguration.makeV7TestContainer()
    let context = container.mainContext
    let citrus = Tag(
      name: "Citrus",
      kind: .flavour,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let berry = Tag(
      name: "Berry",
      kind: .flavour,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let launchEdition = Tag(
      name: "Launch",
      kind: .edition,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let refreshEdition = Tag(
      name: "Refresh",
      kind: .edition,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let launchSpecial = Tag(name: "Signed", kind: .special)
    let refreshSpecial = Tag(name: "Promo", kind: .special)
    let first = Can(
      name: "Shared Original",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      aliases: ["Shared alias"],
      notes: "Launch notes",
      hasTexture: true,
      rating: 4,
      tasteRating: 4.5,
      canDesignRating: 2,
      chaosRating: 1,
      emotionalAttachmentRating: 3,
      photoData: Data([0x01]),
      occasionTags: ["At home"],
      moodTags: ["Focused"],
      temperature: .cold,
      flavourTags: [citrus],
      editionTags: [launchEdition],
      specialTags: [launchSpecial]
    )
    let second = Can(
      name: "Previously different",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      aliases: ["Old alias"],
      notes: "Refresh notes",
      hasTexture: false,
      rating: 1,
      tasteRating: 1.5,
      canDesignRating: 5,
      chaosRating: 4,
      emotionalAttachmentRating: 2,
      photoData: Data([0x02]),
      occasionTags: ["Festival"],
      moodTags: ["Excited"],
      temperature: .roomTemperature,
      flavourTags: [berry],
      editionTags: [refreshEdition],
      specialTags: [refreshSpecial]
    )
    for model in [
      citrus, berry, launchEdition, refreshEdition, launchSpecial, refreshSpecial,
    ] { context.insert(model) }
    context.insert(first)
    context.insert(second)
    let family = try PackagingVariantStore.createFamily(
      id: .user(UUID()),
      brandID: .monsterEnergy,
      catalogueDrinkID: nil,
      displayName: first.name,
      sharedValues: DrinkFamilySharedValues(can: first),
      context: context
    )
    let launch = try PackagingVariantStore.createVariant(
      family: family,
      values: values("Launch can"),
      logicalOrder: 0,
      context: context
    )
    let refresh = try PackagingVariantStore.createVariant(
      family: family,
      values: values("Refresh can"),
      logicalOrder: 1,
      context: context
    )
    try PackagingVariantStore.assign(
      can: first,
      to: launch,
      family: family,
      links: [],
      context: context
    )
    var links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    try PackagingVariantStore.assign(
      can: second,
      to: refresh,
      family: family,
      links: links,
      context: context
    )

    // An archived sibling remains useful historical context in the editor, while the current
    // package is excluded so its solid editable score is never duplicated as a faded preview.
    refresh.isArchived = true
    links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    let sillyScoreReferences = PackagingVariantStore.sillyScoreReferences(
      familyID: family.familyID,
      excludingCanSyncID: first.syncID,
      excludingVariantID: launch.syncID,
      brandID: .monsterEnergy,
      cans: [first, second],
      variants: [launch, refresh],
      links: links
    )
    XCTAssertEqual(sillyScoreReferences.count, 1)
    XCTAssertEqual(sillyScoreReferences.first?.variantID, refresh.syncID)
    XCTAssertEqual(sillyScoreReferences.first?.displayLabel, "Refresh can")
    XCTAssertEqual(sillyScoreReferences.first?.canDesignRating, 5)
    XCTAssertEqual(sillyScoreReferences.first?.chaosRating, 4)
    XCTAssertEqual(sillyScoreReferences.first?.emotionalAttachmentRating, 2)

    XCTAssertEqual(second.name, "Shared Original")
    XCTAssertEqual(second.aliases, ["Shared alias"])
    XCTAssertEqual(second.rating, 4)
    XCTAssertEqual(second.tasteRating, 4.5)
    XCTAssertEqual(second.flavourTags.map(\.syncID), [citrus.syncID])
    XCTAssertEqual(second.notes, "Refresh notes")
    XCTAssertFalse(second.hasTexture)
    XCTAssertEqual(second.canDesignRating, 5)
    XCTAssertEqual(second.chaosRating, 4)
    XCTAssertEqual(second.emotionalAttachmentRating, 2)
    XCTAssertEqual(second.photoData, Data([0x02]))
    XCTAssertEqual(second.displayOccasionTags, ["Festival"])
    XCTAssertEqual(second.displayMoodTags, ["Excited"])
    XCTAssertEqual(second.temperature, .roomTemperature)
    XCTAssertEqual(second.editionTags.map(\.syncID), [refreshEdition.syncID])
    XCTAssertEqual(second.specialTags.map(\.syncID), [refreshSpecial.syncID])

    second.name = "Shared Refresh"
    second.aliases = ["New shared alias"]
    second.rating = 4.75
    second.tasteRating = 5
    second.flavourTags = [berry]
    second.notes = "Still package-specific"
    try PackagingVariantStore.updateSharedProfile(from: second, context: context)

    XCTAssertEqual(first.name, "Shared Refresh")
    XCTAssertEqual(first.aliases, ["New shared alias"])
    XCTAssertEqual(first.rating, 4.75)
    XCTAssertEqual(first.tasteRating, 5)
    XCTAssertEqual(first.flavourTags.map(\.syncID), [berry.syncID])
    XCTAssertEqual(first.notes, "Launch notes")
    XCTAssertTrue(first.hasTexture)
    XCTAssertEqual(first.canDesignRating, 2)
    XCTAssertEqual(first.chaosRating, 1)
    XCTAssertEqual(first.emotionalAttachmentRating, 3)
    XCTAssertEqual(first.photoData, Data([0x01]))
    XCTAssertEqual(first.editionTags.map(\.syncID), [launchEdition.syncID])
    XCTAssertEqual(first.specialTags.map(\.syncID), [launchSpecial.syncID])
    XCTAssertEqual(second.notes, "Still package-specific")
    links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    XCTAssertEqual(links.filter(\.isLinked).count, 2)
  }

  // The sheet's save boundary includes family authority, sibling projections, unlinked drinks,
  // and package-specific changes. Test rollback first, then persistence through a real reopen.
  func testBulkFlavourTagsSaveAtomicallyAndSurviveReconciliationAndReopen() throws {
    enum InjectedFailure: Error { case save }
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-bulk-flavour-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let storeURL = directory.appendingPathComponent("store.sqlite")
    let firstID = UUID()
    let siblingID = UUID()
    let unlinkedID = UUID()
    let otherBrandID = UUID()
    let citrusID = UUID()
    let berryID = UUID()
    let familyID = DrinkFamilyID.user(UUID())

    do {
      let container = try SippedStoreConfiguration.makeV7LocalApplicationContainer(at: storeURL)
      let context = container.mainContext
      let citrus = Tag(syncID: citrusID, name: "Citrus", kind: .flavour, brandIDRaw: BrandID.monsterEnergy.rawValue)
      let berry = Tag(syncID: berryID, name: "Berry", kind: .flavour, brandIDRaw: BrandID.monsterEnergy.rawValue)
      let edition = Tag(name: "Launch", kind: .edition, brandIDRaw: BrandID.monsterEnergy.rawValue)
      let special = Tag(name: "Signed", kind: .special)
      [citrus, berry, edition, special].forEach(context.insert)
      let first = Can(syncID: firstID, name: "Shared", brandIDRaw: BrandID.monsterEnergy.rawValue, flavourTags: [citrus])
      let sibling = Can(syncID: siblingID, name: "Shared", brandIDRaw: BrandID.monsterEnergy.rawValue)
      let unlinked = Can(syncID: unlinkedID, name: "Individual", brandIDRaw: BrandID.monsterEnergy.rawValue)
      let other = Can(syncID: otherBrandID, name: "Other brand", brandIDRaw: BrandID.redBull.rawValue)
      [first, sibling, unlinked, other].forEach(context.insert)
      let family = try PackagingVariantStore.createFamily(
        id: familyID, brandID: .monsterEnergy, catalogueDrinkID: nil, displayName: first.name,
        sharedValues: DrinkFamilySharedValues(can: first), context: context
      )
      for (index, can) in [first, sibling].enumerated() {
        let variant = try PackagingVariantStore.createVariant(
          family: family, values: values("Package \(index)"), logicalOrder: index, context: context
        )
        try PackagingVariantStore.assign(
          can: can, to: variant, family: family,
          links: context.fetch(FetchDescriptor<PackagingVariantLink>()), context: context
        )
      }
      try context.save()
      let originalRevision = family.revision
      let staged = Tag(name: "New flavour", kind: .flavour, brandIDRaw: first.brandIDRaw)
      XCTAssertThrowsError(try MassEditTagMutation.save(
        cans: [first, unlinked, other], editionTags: [edition], specialTags: [special],
        flavourTags: [berry, staged], stagedTags: [staged], context: context,
        applyEdits: { $0.first { $0.syncID == firstID }?.customPrice = 9.5 },
        willSave: { throw InjectedFailure.save }
      ))
      XCTAssertEqual(family.revision, originalRevision)
      XCTAssertEqual(family.sharedValues?.flavourTagSyncIDs, [citrusID])
      XCTAssertEqual(first.flavourTags.map(\.syncID), [citrusID])
      XCTAssertEqual(sibling.flavourTags.map(\.syncID), [citrusID])
      XCTAssertTrue(unlinked.flavourTags.isEmpty)
      XCTAssertTrue(first.editionTags.isEmpty)
      XCTAssertTrue(other.specialTags.isEmpty)
      XCTAssertNil(first.customPrice)
      XCTAssertFalse(context.hasChanges)
      XCTAssertNil(staged.modelContext)
      XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Tag>()), 4)

      // A stale projection must not replace the family's existing tags, name, or scores.
      first.flavourTags = []
      first.name = "Stale projection"
      try context.save()
      try MassEditTagMutation.save(
        cans: [first, sibling, unlinked, other], editionTags: [edition], specialTags: [special],
        flavourTags: [berry, berry], context: context,
        applyEdits: { $0.first { $0.syncID == firstID }?.customPrice = 3.25 }
      )
      XCTAssertEqual(Set(first.flavourTags.map(\.syncID)), [citrusID, berryID])
      XCTAssertEqual(Set(sibling.flavourTags.map(\.syncID)), [citrusID, berryID])
      XCTAssertEqual(unlinked.flavourTags.map(\.syncID), [berryID])
      XCTAssertTrue(other.flavourTags.isEmpty)
      XCTAssertTrue(other.editionTags.isEmpty)
      XCTAssertEqual(other.specialTags.map(\.syncID), [special.syncID])
      XCTAssertEqual(first.name, "Shared")
      XCTAssertEqual(first.customPrice, 3.25)
      XCTAssertFalse(try PackagingVariantStore.reconcile(in: context))
    }

    let reopened = try SippedStoreConfiguration.makeV7LocalApplicationContainer(at: storeURL)
    let cans = try reopened.mainContext.fetch(FetchDescriptor<Can>())
    let family = try XCTUnwrap(reopened.mainContext.fetch(FetchDescriptor<DrinkFamily>()).first)
    XCTAssertEqual(Set(family.sharedValues?.flavourTagSyncIDs ?? []), [citrusID, berryID])
    for id in [firstID, siblingID] {
      let can = try XCTUnwrap(cans.first { $0.syncID == id })
      XCTAssertEqual(Set(can.flavourTags.map(\.syncID)), [citrusID, berryID])
    }
    XCTAssertEqual(try XCTUnwrap(cans.first { $0.syncID == unlinkedID }).flavourTags.map(\.syncID), [berryID])
    XCTAssertTrue(try XCTUnwrap(cans.first { $0.syncID == otherBrandID }).flavourTags.isEmpty)
    XCTAssertFalse(try PackagingVariantStore.reconcile(in: reopened.mainContext))
  }

  // A partially hydrated family can fail before save. That error must also undo earlier records
  // in the bulk selection, rather than leaving them available for a later autosave.
  func testBulkFlavourTagsRollBackEarlierChangesWhenFamilyIsUnavailable() throws {
    let container = try SippedStoreConfiguration.makeV7TestContainer()
    let context = container.mainContext
    let tag = Tag(name: "Citrus", kind: .flavour, brandIDRaw: BrandID.monsterEnergy.rawValue)
    let first = Can(name: "Unlinked", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let pending = Can(name: "Pending", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let link = PackagingVariantLink(
      canSyncID: pending.syncID, variantID: UUID(), familyIDRaw: DrinkFamilyID.user(UUID()).rawValue,
      brandIDRaw: pending.brandIDRaw, requiresResolution: true
    )
    context.insert(tag)
    context.insert(first)
    context.insert(pending)
    context.insert(link)
    try context.save()
    XCTAssertThrowsError(try MassEditTagMutation.save(
      cans: [first, pending], editionTags: [], specialTags: [], flavourTags: [tag], context: context,
      applyEdits: { $0.first { $0.syncID == first.syncID }?.customPrice = 4 }
    )) { error in
      XCTAssertEqual(error as? PackagingVariantStore.StoreError, .missingFamily)
    }
    XCTAssertTrue(first.flavourTags.isEmpty)
    XCTAssertTrue(pending.flavourTags.isEmpty)
    XCTAssertNil(first.customPrice)
    XCTAssertFalse(context.hasChanges)
  }

  // A separate unfinished editor's context must never be saved or discarded by bulk editing.
  func testBulkFlavourTagsRejectUnrelatedPendingChanges() throws {
    let container = try SippedStoreConfiguration.makeV7TestContainer()
    let context = container.mainContext
    let can = Can(name: "Original", brandIDRaw: BrandID.monsterEnergy.rawValue)
    context.insert(can)
    try context.save()
    can.notes = "Unfinished elsewhere"
    XCTAssertThrowsError(try MassEditTagMutation.save(
      cans: [can], editionTags: [], specialTags: [], flavourTags: [], context: context
    ))
    XCTAssertEqual(can.notes, "Unfinished elsewhere")
    XCTAssertTrue(context.hasChanges)
    XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<Can>()).first?.notes, "")
  }

  // Story sharing is an explicit family choice: enabling projects one canonical story, later
  // assignments inherit it, and disabling preserves every package's last copy without data loss.
  func testCanStoryCanBeSharedThenMadePackageSpecificAgain() throws {
    let container = try SippedStoreConfiguration.makeV7TestContainer()
    let context = container.mainContext
    let first = Can(
      name: "Shared story drink",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      notes: "First notes",
      story: "First package story"
    )
    let second = Can(
      name: "Shared story drink",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      notes: "Second notes",
      story: "Second package story"
    )
    let later = Can(
      name: "Shared story drink",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      notes: "Later notes",
      story: "Later package story"
    )
    for can in [first, second, later] {
      context.insert(can)
    }
    let family = try PackagingVariantStore.createFamily(
      id: .user(UUID()),
      brandID: .monsterEnergy,
      catalogueDrinkID: nil,
      displayName: first.name,
      sharedValues: DrinkFamilySharedValues(can: first),
      context: context
    )
    let launch = try PackagingVariantStore.createVariant(
      family: family,
      values: values("Launch package"),
      logicalOrder: 0,
      context: context
    )
    let refresh = try PackagingVariantStore.createVariant(
      family: family,
      values: values("Refresh package"),
      logicalOrder: 1,
      context: context
    )
    try PackagingVariantStore.assign(
      can: first,
      to: launch,
      family: family,
      links: [],
      context: context
    )
    var links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    try PackagingVariantStore.assign(
      can: second,
      to: refresh,
      family: family,
      links: links,
      context: context
    )
    links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    let firstRevision = first.revision
    let secondRevision = second.revision

    try PackagingVariantStore.updateStory(
      "One family story",
      for: first,
      family: family,
      shareAcrossVariants: true,
      links: links,
      context: context
    )
    XCTAssertEqual(family.sharedStory, "One family story")
    XCTAssertEqual(first.story, "One family story")
    XCTAssertEqual(second.story, "One family story")
    XCTAssertEqual(first.revision, firstRevision)
    XCTAssertEqual(second.revision, secondRevision)

    try PackagingVariantStore.assign(
      can: later,
      to: refresh,
      family: family,
      links: links,
      context: context
    )
    XCTAssertEqual(later.story, "One family story")
    links = try context.fetch(FetchDescriptor<PackagingVariantLink>())

    try PackagingVariantStore.updateStory(
      "Updated everywhere",
      for: second,
      family: family,
      shareAcrossVariants: true,
      links: links,
      context: context
    )
    later.story = "Delayed replica"
    try PackagingVariantStore.reconcile(in: context)
    XCTAssertEqual(
      [first.story, second.story, later.story],
      Array(repeating: "Updated everywhere", count: 3)
    )

    try PackagingVariantStore.updateStory(
      "Only the second package",
      for: second,
      family: family,
      shareAcrossVariants: false,
      links: links,
      context: context
    )
    XCTAssertNil(family.sharedStory)
    XCTAssertEqual(first.story, "Updated everywhere")
    XCTAssertEqual(second.story, "Only the second package")
    XCTAssertEqual(later.story, "Updated everywhere")
    XCTAssertEqual(
      [first.notes, second.notes, later.notes],
      ["First notes", "Second notes", "Later notes"]
    )
  }

  // Scalar IDs keep a partially hydrated CloudKit assignment visible as downloading; once its
  // definitions arrive it resolves, but a later variant deletion tombstone deactivates a stale link.
  func testPartialHydrationResolvesThenDeletedVariantTombstoneWins() throws {
    let container = try SippedStoreConfiguration.makeV7TestContainer()
    let context = container.mainContext
    let can = Can(name: "Hydrating", brandIDRaw: BrandID.redBull.rawValue)
    let familyID = DrinkFamilyID.user(UUID())
    let variantID = UUID()
    let link = PackagingVariantLink(
      canSyncID: can.syncID,
      variantID: variantID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.redBull.rawValue,
      isLinked: true,
      requiresResolution: false
    )
    context.insert(can)
    context.insert(link)
    try context.save()

    XCTAssertEqual(
      PackagingVariantStore.resolve(can: can, families: [], variants: [], links: [link]),
      .downloading(variantID: variantID)
    )
    try PackagingVariantStore.reconcile(in: context)
    XCTAssertTrue(link.requiresResolution)

    let variant = PackagingVariant(
      syncID: variantID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.redBull.rawValue,
      displayLabel: "First edition"
    )
    context.insert(variant)
    try context.save()
    try PackagingVariantStore.reconcile(in: context)
    XCTAssertEqual(
      PackagingVariantStore.resolve(
        can: can,
        families: [],
        variants: [variant],
        links: [link]
      ),
      .downloading(variantID: variantID)
    )

    let family = DrinkFamily(
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.redBull.rawValue,
      displayName: "Hydrating"
    )
    context.insert(family)
    try context.save()
    try PackagingVariantStore.reconcile(in: context)

    XCTAssertFalse(link.requiresResolution)
    XCTAssertEqual(
      PackagingVariantStore.resolve(
        can: can,
        families: [family],
        variants: [variant],
        links: [link]
      ),
      .resolved(variant.presentation)
    )

    // This is the cross-device race which previously resurrected the user's deleted variant as
    // archived. The explicit deletion must remain authoritative over the delayed live link.
    variant.isArchived = true
    variant.isTombstoned = true
    variant.recordMutation()
    try context.save()
    XCTAssertTrue(variant.isTombstoned)
    try PackagingVariantStore.reconcile(in: context)

    XCTAssertTrue(variant.isTombstoned)
    XCTAssertTrue(variant.isArchived)
    XCTAssertFalse(link.isLinked)
    XCTAssertFalse(link.requiresResolution)
    XCTAssertNil(PackagingVariantStore.activeLink(for: can, links: [link]))
  }

  // Cleanup must preserve the chosen clock even when a loser is only one revision behind, or
  // shares the revision and is ordered by timestamp or an archived-state tie-break instead.
  func testDuplicateCleanupPreservesWinnersAcrossRepeatedPassesAndDelayedArrivals() throws {
    let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
    for ordering in 0..<3 {
      let container = try SippedStoreConfiguration.makeV7TestContainer()
      let context = container.mainContext
      let familyID = DrinkFamilyID.user(UUID())
      let familySyncID = UUID()
      let variantID = UUID()
      let winnerRevision: Int64 = ordering == 0 ? 2 : 1
      let winnerDate = ordering == 1 ? fixedDate.addingTimeInterval(1) : fixedDate
      let winnerArchived = ordering == 2
      let can = Can(name: "Duplicate family", brandIDRaw: BrandID.monsterEnergy.rawValue)
      let olderFamily = DrinkFamily(
        syncID: familySyncID, familyIDRaw: familyID.rawValue,
        brandIDRaw: can.brandIDRaw, displayName: can.name, sharedProfileIsSet: true,
        createdAt: fixedDate, updatedAt: fixedDate, revision: 1
      )
      let winnerFamily = DrinkFamily(
        syncID: familySyncID, familyIDRaw: familyID.rawValue,
        brandIDRaw: can.brandIDRaw, displayName: can.name, sharedProfileIsSet: true,
        isArchived: winnerArchived, createdAt: fixedDate, updatedAt: winnerDate,
        revision: winnerRevision
      )
      let olderVariant = PackagingVariant(
        syncID: variantID, familyIDRaw: familyID.rawValue, brandIDRaw: can.brandIDRaw,
        displayLabel: "Same package", createdAt: fixedDate, updatedAt: fixedDate, revision: 1
      )
      let winnerVariant = PackagingVariant(
        syncID: variantID, familyIDRaw: familyID.rawValue, brandIDRaw: can.brandIDRaw,
        displayLabel: "Same package", isArchived: winnerArchived,
        createdAt: fixedDate, updatedAt: winnerDate, revision: winnerRevision
      )
      let link = PackagingVariantLink(
        canSyncID: can.syncID, variantID: variantID, familyIDRaw: familyID.rawValue,
        brandIDRaw: can.brandIDRaw, requiresResolution: false
      )
      context.insert(can)
      [olderFamily, winnerFamily].forEach(context.insert)
      [olderVariant, winnerVariant].forEach(context.insert)
      context.insert(link)
      try context.save()

      XCTAssertTrue(try PackagingVariantStore.reconcile(in: context))
      XCTAssertTrue(olderFamily.isTombstoned)
      XCTAssertTrue(olderVariant.isTombstoned)
      XCTAssertEqual(olderFamily.revision, 1)
      XCTAssertEqual(olderVariant.revision, 1)
      XCTAssertEqual(olderVariant.updatedAt, fixedDate)
      XCTAssertFalse(olderVariant.isArchived)
      XCTAssertFalse(winnerFamily.isTombstoned)
      XCTAssertFalse(winnerVariant.isTombstoned)
      XCTAssertTrue(link.isLinked)
      XCTAssertFalse(try PackagingVariantStore.reconcile(in: context))

      // An older physical replica may arrive after cleanup. It still loses, without turning
      // its cleanup marker into a newer intentional deletion of the canonical package.
      let delayedFamily = DrinkFamily(
        syncID: familySyncID, familyIDRaw: familyID.rawValue,
        brandIDRaw: can.brandIDRaw, displayName: can.name, sharedProfileIsSet: true,
        createdAt: fixedDate, updatedAt: fixedDate, revision: 1
      )
      let delayedVariant = PackagingVariant(
        syncID: variantID, familyIDRaw: familyID.rawValue, brandIDRaw: can.brandIDRaw,
        displayLabel: "Same package", createdAt: fixedDate, updatedAt: fixedDate, revision: 1
      )
      context.insert(delayedFamily)
      context.insert(delayedVariant)
      try context.save()
      XCTAssertTrue(try PackagingVariantStore.reconcile(in: context))
      XCTAssertTrue(delayedFamily.isTombstoned)
      XCTAssertTrue(delayedVariant.isTombstoned)
      XCTAssertFalse(try PackagingVariantStore.reconcile(in: context))
      XCTAssertEqual(
        PackagingVariantStore.resolve(
          can: can, families: [olderFamily, winnerFamily, delayedFamily],
          variants: [olderVariant, winnerVariant, delayedVariant], links: [link]
        ), .resolved(winnerVariant.presentation)
      )

      // A real deletion advances the clock, so it must still win over every stale live replica.
      winnerVariant.isTombstoned = true
      winnerVariant.isArchived = true
      winnerVariant.recordMutation(at: fixedDate.addingTimeInterval(10))
      try context.save()
      XCTAssertTrue(try PackagingVariantStore.reconcile(in: context))
      XCTAssertFalse(link.isLinked)
      XCTAssertTrue(winnerVariant.isTombstoned)
      XCTAssertFalse(try PackagingVariantStore.reconcile(in: context))
    }
  }

  // Managed SwiftData does not expose a cross-device physical record identifier. Exact duplicate
  // ties must therefore stay available for recovery instead of devices tombstoning opposite rows.
  func testReconciliationPreservesExactPhysicalTiesAndRejectsMalformedFamilyIdentity() throws {
    let container = try SippedStoreConfiguration.makeV7TestContainer()
    let context = container.mainContext
    let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
    let can = Can(
      syncID: UUID(),
      name: "Tie",
      createdAt: fixedDate,
      updatedAt: fixedDate,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let familyID = DrinkFamilyID.user(UUID())
    let familySyncID = UUID()
    let variantID = UUID()
    let linkID = UUID()
    let tiedFamilies = (0..<2).map { _ in
      DrinkFamily(
        syncID: familySyncID,
        familyIDRaw: familyID.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        displayName: "Tie",
        createdAt: fixedDate,
        updatedAt: fixedDate,
        revision: 1
      )
    }
    let tiedVariants = (0..<2).map { _ in
      PackagingVariant(
        syncID: variantID,
        familyIDRaw: familyID.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        displayLabel: "Tie package",
        createdAt: fixedDate,
        updatedAt: fixedDate,
        revision: 1
      )
    }
    let tiedLinks = (0..<2).map { _ in
      PackagingVariantLink(
        syncID: linkID,
        canSyncID: can.syncID,
        variantID: variantID,
        familyIDRaw: familyID.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        requiresResolution: false,
        createdAt: fixedDate,
        updatedAt: fixedDate,
        revision: 1
      )
    }
    context.insert(can)
    tiedFamilies.forEach(context.insert)
    tiedVariants.forEach(context.insert)
    tiedLinks.forEach(context.insert)
    try context.save()

    try PackagingVariantStore.reconcile(in: context)
    XCTAssertTrue(tiedFamilies.allSatisfy { !$0.isTombstoned })
    XCTAssertTrue(tiedVariants.allSatisfy { !$0.isTombstoned })
    XCTAssertTrue(tiedLinks.allSatisfy(\.isLinked))

    let malformedFamilyID = "user|not-a-canonical-uuid"
    let malformedCan = Can(name: "Malformed", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let malformedFamily = DrinkFamily(
      familyIDRaw: malformedFamilyID,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      displayName: "Malformed"
    )
    let malformedVariant = PackagingVariant(
      familyIDRaw: malformedFamilyID,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      displayLabel: "Malformed package"
    )
    let malformedLink = PackagingVariantLink(
      canSyncID: malformedCan.syncID,
      variantID: malformedVariant.syncID,
      familyIDRaw: malformedFamilyID,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      requiresResolution: false
    )
    context.insert(malformedCan)
    context.insert(malformedFamily)
    context.insert(malformedVariant)
    context.insert(malformedLink)
    try context.save()
    try PackagingVariantStore.reconcile(in: context)
    XCTAssertTrue(malformedLink.requiresResolution)
  }

  // Variant metadata merges independent fields but reports a same-field race for explicit user
  // resolution, while a Can edit remains structurally independent on its own entity.
  func testVariantMetadataMergeSeparatesNonOverlappingAndConflictingEdits() {
    let base = values("Launch", year: 2002, market: "UK")
    var local = base
    local.note = "Matte tab"
    var remote = base
    remote.market = "Europe"
    let merged = PackagingVariantEditMergePolicy.merge(base: base, local: local, remote: remote)
    XCTAssertTrue(merged.conflictingFields.isEmpty)
    XCTAssertEqual(merged.values.market, "Europe")
    XCTAssertEqual(merged.values.note, "Matte tab")

    remote.note = "Gloss tab"
    let conflict = PackagingVariantEditMergePolicy.merge(base: base, local: local, remote: remote)
    XCTAssertEqual(conflict.conflictingFields, [.note])
    XCTAssertEqual(conflict.values.note, "Gloss tab")
  }

  // Collection projection exposes presence and exact-variant filters, while search indexes the
  // public label and private distinguishing note without changing the physical result route.
  func testCollectionFilterAndSearchUseVariantMetadata() async {
    let variantID = UUID()
    let assignedRecord = BrandCollectionRecordSnapshot(
      syncID: UUID(),
      brandID: .monsterEnergy,
      backupID: UUID(),
      name: "Original",
      status: .drank,
      packagingFamilyIDRaw: DrinkFamilyID.user(UUID()).rawValue,
      packagingVariantID: variantID,
      packagingVariantLabel: "Black tab launch",
      packagingVariantNote: "Short-lived silver rim",
      hasPackagingVariant: true
    )
    let unassignedRecord = BrandCollectionRecordSnapshot(
      syncID: UUID(),
      brandID: .monsterEnergy,
      backupID: UUID(),
      name: "Second",
      status: .bought
    )
    let overlay = BrandCollectionOverlayBuilder.build(
      scope: .brand(.monsterEnergy),
      preferences: BrandPreferencesDocument.defaultDocument(),
      records: [assignedRecord, unassignedRecord],
      cataloguePacks: [:]
    )
    var filter = BrandCollectionFilter()
    filter.packagingVariantFilter = .hasValue
    XCTAssertEqual(filter.apply(to: overlay.entries).count, 1)
    filter.packagingVariantFilter = .any
    filter.exactPackagingVariantID = variantID
    XCTAssertEqual(filter.apply(to: overlay.entries).first?.record?.backupID, assignedRecord.backupID)

    let documents = overlay.entries.map { BrandSearchDocument(entry: $0) }
    let repository = BrandSearchIndexRepository()
    for query in ["black tab", "silver rim"] {
      let response = await repository.search(query: query, documents: documents)
      XCTAssertEqual(response.results.map(\.document.identity), [
        .record(brandID: .monsterEnergy, backupID: assignedRecord.backupID),
      ])
    }
  }

  // V16 round-trips every stable definition and assignment. A v15 rendering of the same snapshot
  // omits that graph and restores the physical record as explicitly unassigned.
  func testV16BackupRoundTripsAndV15RestoresUnassigned() throws {
    let source = try SippedStoreConfiguration.makeV7TestContainer()
    let sourceContext = source.mainContext
    let can = Can(name: "Backup", brandIDRaw: BrandID.redBull.rawValue)
    sourceContext.insert(can)
    let family = try PackagingVariantStore.createFamily(
      id: .user(UUID()),
      brandID: .redBull,
      catalogueDrinkID: nil,
      displayName: "Backup",
      context: sourceContext
    )
    let variant = try PackagingVariantStore.createVariant(
      family: family,
      values: values("UK launch", year: 1987, market: "UK"),
      logicalOrder: 0,
      context: sourceContext
    )
    try PackagingVariantStore.assign(
      can: can,
      to: variant,
      family: family,
      links: [],
      context: sourceContext
    )
    let links = try sourceContext.fetch(FetchDescriptor<PackagingVariantLink>())
    try PackagingVariantStore.updateStory(
      "Shared backup story",
      for: can,
      family: family,
      shareAcrossVariants: true,
      links: links,
      context: sourceContext
    )
    try sourceContext.save()
    let snapshot = CollectionExporter.makeSnapshot(
      from: [can],
      tags: [],
      drinkFamilies: [family],
      packagingVariants: [variant],
      packagingVariantLinks: links
    )

    let v16URL = try writeArchive(snapshot: snapshot, version: 16)
    let v15URL = try writeArchive(snapshot: snapshot, version: 15)
    defer {
      try? FileManager.default.removeItem(at: v16URL)
      try? FileManager.default.removeItem(at: v15URL)
    }

    let v16Destination = try SippedStoreConfiguration.makeV7TestContainer()
    let v16Analysis = try BackupRestorer.analyze(at: v16URL, existingCans: [])
    _ = try BackupRestorer.restore(
      v16Analysis,
      replacingIDs: [],
      context: v16Destination.mainContext,
      existingTags: []
    )
    try v16Destination.mainContext.save()
    XCTAssertEqual(try v16Destination.mainContext.fetchCount(FetchDescriptor<Can>()), 1)
    XCTAssertEqual(try v16Destination.mainContext.fetchCount(FetchDescriptor<DrinkFamily>()), 1)
    XCTAssertEqual(try v16Destination.mainContext.fetchCount(FetchDescriptor<PackagingVariant>()), 1)
    XCTAssertEqual(
      try v16Destination.mainContext.fetch(FetchDescriptor<PackagingVariantLink>())
        .filter(\.isLinked).map(\.variantID),
      [variant.syncID]
    )
    XCTAssertEqual(
      try v16Destination.mainContext.fetch(FetchDescriptor<DrinkFamily>()).first?.sharedStory,
      "Shared backup story"
    )
    XCTAssertEqual(
      try v16Destination.mainContext.fetch(FetchDescriptor<Can>()).first?.story,
      "Shared backup story"
    )

    let v15Destination = try SippedStoreConfiguration.makeV7TestContainer()
    let v15Analysis = try BackupRestorer.analyze(at: v15URL, existingCans: [])
    XCTAssertNil(v15Analysis.export.packagingVariants)
    _ = try BackupRestorer.restore(
      v15Analysis,
      replacingIDs: [],
      context: v15Destination.mainContext,
      existingTags: []
    )
    try v15Destination.mainContext.save()
    XCTAssertEqual(try v15Destination.mainContext.fetchCount(FetchDescriptor<Can>()), 1)
    XCTAssertEqual(try v15Destination.mainContext.fetchCount(FetchDescriptor<PackagingVariantLink>()), 0)
  }

  // Restore analysis presents family metadata, variant metadata and physical assignment changes as
  // independent choices. Skipping keeps every local value; selecting all three applies the archive
  // exactly without changing the physical Can through a packaging-only decision.
  func testV16RestoreConflictsCanBeSkippedOrReplacedIndependently() throws {
    let canSyncID = UUID()
    let canBackupID = UUID()
    let familySyncID = UUID()
    let familyID = DrinkFamilyID.user(UUID())
    let incomingVariantID = UUID()
    let localVariantID = UUID()
    let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

    let source = try SippedStoreConfiguration.makeV7TestContainer()
    let sourceContext = source.mainContext
    let incomingCan = Can(
      syncID: canSyncID,
      name: "Restore record",
      backupID: canBackupID,
      createdAt: fixedDate,
      updatedAt: fixedDate,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      dateAdded: fixedDate
    )
    let incomingFamily = DrinkFamily(
      syncID: familySyncID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      displayName: "Incoming family",
      createdAt: fixedDate,
      updatedAt: fixedDate,
      revision: 2
    )
    let incomingVariant = PackagingVariant(
      syncID: incomingVariantID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      displayLabel: "Incoming package",
      logicalOrder: 0,
      createdAt: fixedDate,
      updatedAt: fixedDate,
      revision: 2
    )
    let incomingLink = PackagingVariantLink(
      canSyncID: canSyncID,
      variantID: incomingVariantID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      requiresResolution: false,
      createdAt: fixedDate,
      updatedAt: fixedDate,
      revision: 2
    )
    sourceContext.insert(incomingCan)
    sourceContext.insert(incomingFamily)
    sourceContext.insert(incomingVariant)
    sourceContext.insert(incomingLink)
    try sourceContext.save()
    let archiveURL = try writeArchive(
      snapshot: CollectionExporter.makeSnapshot(
        from: [incomingCan],
        tags: [],
        drinkFamilies: [incomingFamily],
        packagingVariants: [incomingVariant],
        packagingVariantLinks: [incomingLink]
      ),
      version: 16
    )
    defer { try? FileManager.default.removeItem(at: archiveURL) }

    let destination = try SippedStoreConfiguration.makeV7TestContainer()
    let destinationContext = destination.mainContext
    let localCan = Can(
      syncID: canSyncID,
      name: "Restore record",
      backupID: canBackupID,
      createdAt: fixedDate,
      updatedAt: fixedDate,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      dateAdded: fixedDate
    )
    let localFamily = DrinkFamily(
      syncID: familySyncID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      displayName: "Local family",
      createdAt: fixedDate,
      updatedAt: fixedDate,
      revision: 1
    )
    let localIncomingVariant = PackagingVariant(
      syncID: incomingVariantID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      displayLabel: "Local package metadata",
      logicalOrder: 0,
      createdAt: fixedDate,
      updatedAt: fixedDate,
      revision: 1
    )
    let localAssignedVariant = PackagingVariant(
      syncID: localVariantID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      displayLabel: "Locally assigned package",
      logicalOrder: 1,
      createdAt: fixedDate,
      updatedAt: fixedDate,
      revision: 1
    )
    let localLink = PackagingVariantLink(
      canSyncID: canSyncID,
      variantID: localVariantID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      requiresResolution: false,
      createdAt: fixedDate,
      updatedAt: fixedDate,
      revision: 1
    )
    destinationContext.insert(localCan)
    destinationContext.insert(localFamily)
    destinationContext.insert(localIncomingVariant)
    destinationContext.insert(localAssignedVariant)
    destinationContext.insert(localLink)
    try destinationContext.save()
    let canRevisionBeforeRestore = localCan.revision

    let analysis = try BackupRestorer.analyze(
      at: archiveURL,
      existingCans: [localCan],
      existingDrinkFamilies: [localFamily],
      existingPackagingVariants: [localIncomingVariant, localAssignedVariant],
      existingPackagingVariantLinks: [localLink]
    )
    XCTAssertEqual(Set(analysis.packagingConflicts.map(\.kind)), [.family, .variant, .assignment])

    _ = try BackupRestorer.restore(
      analysis,
      replacingIDs: [],
      replacingPackagingConflictIDs: [],
      context: destinationContext,
      existingTags: []
    )
    XCTAssertEqual(localFamily.displayName, "Local family")
    XCTAssertEqual(localIncomingVariant.displayLabel, "Local package metadata")
    XCTAssertTrue(localLink.isLinked)
    XCTAssertEqual(localLink.variantID, localVariantID)

    _ = try BackupRestorer.restore(
      analysis,
      replacingIDs: [],
      replacingPackagingConflictIDs: Set(analysis.packagingConflicts.map(\.id)),
      context: destinationContext,
      existingTags: []
    )
    XCTAssertEqual(localFamily.displayName, "Incoming family")
    XCTAssertEqual(localIncomingVariant.displayLabel, "Incoming package")
    XCTAssertFalse(localLink.isLinked)
    XCTAssertEqual(
      try destinationContext.fetch(FetchDescriptor<PackagingVariantLink>())
        .filter(\.isLinked).map(\.variantID),
      [incomingVariantID]
    )
    XCTAssertEqual(localCan.name, "Incoming family")
    XCTAssertGreaterThan(localCan.revision, canRevisionBeforeRestore)
  }

  // The first v16 packaging archives did not contain V6's shared-profile keys. A higher metadata
  // revision in one of those archives must not erase a canonical profile already saved locally.
  func testEarlyV16RestorePreservesExistingSharedProfileWhenKeysAreAbsent() throws {
    let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
    let familyID = DrinkFamilyID.user(UUID())
    let variantID = UUID()
    let container = try SippedStoreConfiguration.makeV7TestContainer()
    let context = container.mainContext
    let can = Can(
      name: "Shared drink",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      aliases: ["Canonical alias"],
      rating: 4.25,
      tasteRating: 4.5,
      dateAdded: fixedDate
    )
    let family = DrinkFamily(
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      displayName: "Shared drink",
      sharedProfileIsSet: true,
      sharedAliases: ["Canonical alias"],
      sharedRating: 4.25,
      sharedTasteRating: 4.5,
      sharedFlavourTagSyncIDRaws: [],
      sharedStory: "Local shared story",
      createdAt: fixedDate,
      updatedAt: fixedDate,
      revision: 1
    )
    let variant = PackagingVariant(
      syncID: variantID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      displayLabel: "Original design",
      createdAt: fixedDate,
      updatedAt: fixedDate,
      revision: 1
    )
    let link = PackagingVariantLink(
      canSyncID: can.syncID,
      variantID: variantID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      requiresResolution: false,
      createdAt: fixedDate,
      updatedAt: fixedDate,
      revision: 1
    )
    context.insert(can)
    context.insert(family)
    context.insert(variant)
    context.insert(link)
    try context.save()

    let currentArchive = try CollectionExporter.makeZipData(
      snapshot: CollectionExporter.makeSnapshot(
        from: [can],
        tags: [],
        drinkFamilies: [family],
        packagingVariants: [variant],
        packagingVariantLinks: [link]
      ),
      version: 16
    )
    let currentEntries = try StoredZipArchive.readEntries(from: currentArchive)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    var export = try decoder.decode(
      CollectionExport.self,
      from: XCTUnwrap(currentEntries["collection.json"])
    )
    var earlyPayload = try XCTUnwrap(export.packagingVariants)
    earlyPayload.families[0].sharedProfileIsSet = nil
    earlyPayload.families[0].sharedAliases = nil
    earlyPayload.families[0].sharedRating = nil
    earlyPayload.families[0].sharedTasteRating = nil
    earlyPayload.families[0].sharedFlavourTagSyncIDRaws = nil
    earlyPayload.families[0].sharedStoryIsSet = nil
    earlyPayload.families[0].sharedStory = nil
    earlyPayload.families[0].revision = 9
    export.packagingVariants = earlyPayload

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let earlyArchive = try StoredZipArchive.makeData(
      entries: [("collection.json", try encoder.encode(export))]
    )
    let archiveURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-early-v16-\(UUID().uuidString).zip")
    try earlyArchive.write(to: archiveURL, options: .atomic)
    defer { try? FileManager.default.removeItem(at: archiveURL) }

    let analysis = try BackupRestorer.analyze(
      at: archiveURL,
      existingCans: [can],
      existingDrinkFamilies: [family],
      existingPackagingVariants: [variant],
      existingPackagingVariantLinks: [link]
    )
    XCTAssertFalse(analysis.packagingConflicts.contains { $0.kind == .family })
    _ = try BackupRestorer.restore(
      analysis,
      replacingIDs: [],
      context: context,
      existingTags: []
    )

    XCTAssertTrue(family.sharedProfileIsSet)
    XCTAssertEqual(family.sharedAliases, ["Canonical alias"])
    XCTAssertEqual(family.sharedRating, 4.25)
    XCTAssertEqual(family.sharedTasteRating, 4.5)
    XCTAssertEqual(family.sharedFlavourTagSyncIDRaws, [])
    XCTAssertEqual(family.sharedStory, "Local shared story")
    XCTAssertEqual(can.name, "Shared drink")
    XCTAssertEqual(can.rating, 4.25)
    XCTAssertEqual(can.tasteRating, 4.5)
  }

  // Structural validator failures occur while analysing the ZIP, before a destination context is
  // available to mutate, and cover duplicate IDs, missing definitions and cross-brand links.
  func testMalformedPackagingGraphsFailBeforeRestoreMutation() throws {
    let canID = UUID()
    let familyID = DrinkFamilyID.user(UUID())
    let variantID = UUID()
    let can = Can(name: "Sentinel", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let canExport = CollectionExporter.makeSnapshot(from: [can], tags: []).cans[0]
    let exportedCan = CanExport(
      syncID: canID,
      createdAt: canExport.createdAt,
      updatedAt: canExport.updatedAt,
      revision: canExport.revision,
      photoRevision: canExport.photoRevision,
      id: canExport.id,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      name: canExport.name,
      flavourTags: [],
      editionTags: [],
      specialTags: [],
      status: canExport.status,
      buyAgain: canExport.buyAgain,
      rating: canExport.rating,
      tasteRating: nil,
      canDesignRating: nil,
      chaosRating: nil,
      emotionalAttachmentRating: nil,
      notes: "",
      story: "",
      dateAdded: canExport.dateAdded,
      dateBought: nil,
      dateDrank: nil,
      customPrice: nil,
      customCaffeineMilligrams: nil,
      customTaurineMilligrams: nil,
      customSugarGrams: nil,
      customSizeMilliliters: nil,
      isFavourite: false,
      shelfNames: [],
      contextTags: [],
      occasionTag: nil,
      moodTag: nil,
      temperature: nil,
      size: nil,
      photoFilename: nil,
      photoBase64: nil
    )
    let family = familyBackup(id: familyID, brandID: .monsterEnergy)
    let variant = variantBackup(id: variantID, familyID: familyID, brandID: .monsterEnergy)
    let link = linkBackup(
      canID: canID,
      variantID: variantID,
      familyID: familyID,
      brandID: .monsterEnergy
    )
    var nonCanonicalUserFamily = family
    nonCanonicalUserFamily.familyIDRaw = "user|\(UUID().uuidString)"
    var userFamilyWithCatalogueOwnership = family
    userFamilyWithCatalogueOwnership.catalogueDrinkIDRaw = "catalogue-id"
    var storyWithoutSharingState = family
    storyWithoutSharingState.sharedStory = "Incomplete shared story"
    let malformedPayloads = [
      PackagingVariantBackupPayload(families: [family], variants: [], links: [link]),
      PackagingVariantBackupPayload(
        families: [family],
        variants: [variant, variant],
        links: [link]
      ),
      PackagingVariantBackupPayload(
        families: [family],
        variants: [variant],
        links: [linkBackup(
          canID: canID,
          variantID: variantID,
          familyID: familyID,
          brandID: .redBull
        )]
      ),
      PackagingVariantBackupPayload(
        families: [nonCanonicalUserFamily],
        variants: [],
        links: []
      ),
      PackagingVariantBackupPayload(
        families: [userFamilyWithCatalogueOwnership],
        variants: [],
        links: []
      ),
      PackagingVariantBackupPayload(
        families: [storyWithoutSharingState],
        variants: [],
        links: []
      ),
    ]

    for payload in malformedPayloads {
      XCTAssertThrowsError(try PackagingVariantBackupValidator.validate(payload, cans: [exportedCan]))
    }

    // Export uses the same validator, so a partial graph cannot be written as a deceptively valid
    // v16 ZIP which would fail only after the user attempts recovery.
    var malformedSnapshot = CollectionExporter.makeSnapshot(from: [can], tags: [])
    malformedSnapshot.packagingVariants = malformedPayloads[0]
    XCTAssertThrowsError(try CollectionExporter.makeZipData(snapshot: malformedSnapshot))
  }

  private func values(
    _ label: String,
    year: Int? = nil,
    market: String? = nil
  ) -> PackagingVariantEditableValues {
    PackagingVariantEditableValues(
      displayLabel: label,
      releaseYear: year,
      periodLabel: nil,
      market: market,
      note: nil
    )
  }

  private func writeArchive(
    snapshot: CollectionExporter.Snapshot,
    version: Int
  ) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("sipped-packaging-v\(version)-\(UUID().uuidString).zip")
    try CollectionExporter.makeZipData(snapshot: snapshot, version: version)
      .write(to: url, options: .atomic)
    return url
  }

  private func familyBackup(id: DrinkFamilyID, brandID: BrandID) -> DrinkFamilyBackup {
    DrinkFamilyBackup(
      syncID: UUID(),
      familyIDRaw: id.rawValue,
      brandIDRaw: brandID.rawValue,
      catalogueDrinkIDRaw: nil,
      displayName: "Family",
      isArchived: false,
      isDeleted: false,
      createdAt: .now,
      updatedAt: .now,
      revision: 0
    )
  }

  private func variantBackup(
    id: UUID,
    familyID: DrinkFamilyID,
    brandID: BrandID
  ) -> PackagingVariantBackup {
    PackagingVariantBackup(
      syncID: id,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: brandID.rawValue,
      displayLabel: "Variant",
      releaseYear: nil,
      periodLabel: nil,
      market: nil,
      distinguishingNote: nil,
      logicalOrder: 0,
      isArchived: false,
      isDeleted: false,
      createdAt: .now,
      updatedAt: .now,
      revision: 0
    )
  }

  private func linkBackup(
    canID: UUID,
    variantID: UUID,
    familyID: DrinkFamilyID,
    brandID: BrandID
  ) -> PackagingVariantLinkBackup {
    PackagingVariantLinkBackup(
      syncID: UUID(),
      canSyncID: canID,
      variantID: variantID,
      familyIDRaw: familyID.rawValue,
      brandIDRaw: brandID.rawValue,
      isLinked: true,
      requiresResolution: false,
      createdAt: .now,
      updatedAt: .now,
      revision: 0
    )
  }
}
