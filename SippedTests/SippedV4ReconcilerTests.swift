import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class SippedV4ReconcilerTests: XCTestCase {
  func testHydrationGuardMergesSafeTagsAndPreservesConflictingRecords() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let sharedBackupID = UUID()
    let duplicateSyncID = UUID()
    let oldest = Date(timeIntervalSince1970: 1_700_000_000)
    let newest = Date(timeIntervalSince1970: 1_800_000_000)

    let losingTag = SippedSchemaV4.Tag(
      createdAt: oldest,
      updatedAt: oldest,
      name: "citrus",
      kindRaw: TagKind.flavour.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      caffeineMilligrams: 160
    )
    let winningTag = SippedSchemaV4.Tag(
      createdAt: newest,
      updatedAt: newest,
      revision: 2,
      name: "citrus",
      kindRaw: TagKind.flavour.rawValue,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      caffeineMilligrams: 160
    )
    let losingCan = SippedSchemaV4.Can(
      syncID: duplicateSyncID,
      backupID: UUID(),
      createdAt: oldest,
      updatedAt: oldest,
      name: "Old physical duplicate",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      flavourTagRecords: [losingTag]
    )
    let winningCan = SippedSchemaV4.Can(
      syncID: duplicateSyncID,
      backupID: UUID(),
      createdAt: newest,
      updatedAt: newest,
      revision: 3,
      name: "Winning physical duplicate",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      flavourTagRecords: [winningTag]
    )
    let legitimateFirst = SippedSchemaV4.Can(
      backupID: sharedBackupID,
      name: "Legitimate one",
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let legitimateSecond = SippedSchemaV4.Can(
      backupID: sharedBackupID,
      name: "Legitimate two",
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )

    let firstAssociation = SippedSchemaV4.GlobalDrinkAssociation(
      createdAt: oldest,
      updatedAt: oldest,
      globalDrinkKey: " Custom:Key ",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      targetCanSyncID: legitimateFirst.syncID,
      lastKnownDrinkName: legitimateFirst.name,
      requiresResolution: false,
      targetCanRecord: legitimateFirst
    )
    let secondAssociation = SippedSchemaV4.GlobalDrinkAssociation(
      createdAt: newest,
      updatedAt: newest,
      revision: 2,
      globalDrinkKey: "Custom:Key",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      targetCanSyncID: legitimateSecond.syncID,
      lastKnownDrinkName: legitimateSecond.name,
      requiresResolution: false,
      targetCanRecord: legitimateSecond
    )

    context.insert(losingTag)
    context.insert(winningTag)
    context.insert(losingCan)
    context.insert(winningCan)
    context.insert(legitimateFirst)
    context.insert(legitimateSecond)
    context.insert(firstAssociation)
    context.insert(secondAssociation)
    try context.save()

    let hydrationReport = try SippedV4Reconciler.reconcile(in: container, scope: .hydrating)
    XCTAssertEqual(hydrationReport.totalChanges, 0)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<SippedSchemaV4.Tag>()), 2)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<SippedSchemaV4.Can>()), 4)

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.mergedCans, 1)
    XCTAssertEqual(report.mergedTags, 1)
    XCTAssertEqual(report.mergedAssociations, 0)
    XCTAssertEqual(report.unresolvedAssociations, 2)

    let verification = ModelContext(container)
    let remainingCans = try verification.fetch(FetchDescriptor<SippedSchemaV4.Can>())
    XCTAssertEqual(remainingCans.filter { $0.backupID == sharedBackupID }.count, 2)
    // Stable sync identity collapses causally ordered physical duplicates, while two separate cans
    // sharing only backupID remain independent.
    XCTAssertEqual(remainingCans.filter { $0.syncID == duplicateSyncID }.count, 1)
    let rewiredCan = try XCTUnwrap(
      remainingCans.first { $0.name == "Winning physical duplicate" }
    )
    XCTAssertEqual(rewiredCan.flavourTags.map(\.syncID), [winningTag.syncID])
    let remainingTags = try verification.fetch(FetchDescriptor<SippedSchemaV4.Tag>())
    XCTAssertEqual(remainingTags.map(\.caffeineMilligrams), [160])

    let remainingAssociations = try verification.fetch(
      FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()
    )
    XCTAssertEqual(remainingAssociations.count, 2)
    XCTAssertTrue(remainingAssociations.allSatisfy(\.requiresResolution))
    XCTAssertEqual(
      Set(remainingAssociations.compactMap(\.targetCanSyncID)),
      Set([legitimateFirst.syncID, legitimateSecond.syncID])
    )
    XCTAssertEqual(
      Set(remainingAssociations.compactMap { $0.targetCanRecord?.syncID }),
      Set([legitimateFirst.syncID, legitimateSecond.syncID])
    )

    // A second complete pass proves that deterministic reconciliation reaches a fixed point.
    XCTAssertEqual(
      try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph).totalChanges,
      0
    )
  }

  func testConflictingTagMetadataUsesDeterministicNewestWinner() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
    let newDate = Date(timeIntervalSince1970: 1_800_000_000)
    context.insert(
      SippedSchemaV4.Tag(
        createdAt: oldDate,
        updatedAt: oldDate,
        name: "Citrus",
        kindRaw: TagKind.flavour.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        caffeineMilligrams: 160
      )
    )
    context.insert(
      SippedSchemaV4.Tag(
        createdAt: newDate,
        updatedAt: newDate,
        revision: 1,
        name: " citrus ",
        kindRaw: TagKind.flavour.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        caffeineMilligrams: 200
      )
    )
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.mergedTags, 1)
    let verification = ModelContext(container)
    XCTAssertEqual(
      try verification.fetch(FetchDescriptor<SippedSchemaV4.Tag>())
        .compactMap(\.caffeineMilligrams),
      [200]
    )
  }

  func testAssociationOwnerConflictKeepsBothCandidatesForExplicitRepair() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let correctOwner = BrandID(rawValue: "4bcbe66e-1938-4d9a-9dfc-64d68bac32c1")
    let conflictingOwner = BrandID(rawValue: "230565e4-4006-48f8-b6d4-72345d226cab")
    let target = SippedSchemaV4.Can(
      name: "Locally owned Red Bull",
      brandIDRaw: correctOwner.rawValue
    )
    let correctAssociation = SippedSchemaV4.GlobalDrinkAssociation(
      revision: 1,
      globalDrinkKey: "red-bull:original",
      brandIDRaw: correctOwner.rawValue,
      targetCanSyncID: target.syncID,
      lastKnownDrinkName: target.name,
      source: .manual,
      requiresResolution: false,
      targetCanRecord: target
    )
    let conflictingAssociation = SippedSchemaV4.GlobalDrinkAssociation(
      revision: 2,
      globalDrinkKey: "red-bull:original",
      brandIDRaw: conflictingOwner.rawValue,
      targetCanSyncID: target.syncID,
      lastKnownDrinkName: target.name,
      source: .manual,
      requiresResolution: false,
      targetCanRecord: target
    )
    context.insert(target)
    context.insert(correctAssociation)
    context.insert(conflictingAssociation)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)

    XCTAssertEqual(report.mergedAssociations, 0)
    XCTAssertEqual(report.unresolvedAssociations, 2)
    let verification = ModelContext(container)
    let remaining = try verification.fetch(
      FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()
    )
    XCTAssertEqual(remaining.count, 2)
    XCTAssertEqual(Set(remaining.compactMap(\.brandIDRaw)), [
      correctOwner.rawValue,
      conflictingOwner.rawValue,
    ])
    XCTAssertTrue(remaining.allSatisfy(\.requiresResolution))
  }

  func testAssociationWithWrongOwnerTargetBecomesUnresolved() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let associationOwner = BrandID(rawValue: "e769f56f-bc4b-43f8-8474-feb89b9975fb")
    let targetOwner = BrandID(rawValue: "bb893ce3-c829-4e48-9fc7-00be26fa6fc8")
    let target = SippedSchemaV4.Can(
      name: "Wrong-owner target",
      brandIDRaw: targetOwner.rawValue
    )
    let association = SippedSchemaV4.GlobalDrinkAssociation(
      globalDrinkKey: "red-bull:wrong-owner",
      brandIDRaw: associationOwner.rawValue,
      targetCanSyncID: target.syncID,
      lastKnownDrinkName: target.name,
      source: .manual,
      requiresResolution: false,
      targetCanRecord: target
    )
    context.insert(target)
    context.insert(association)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)

    XCTAssertEqual(report.unresolvedAssociations, 1)
    let preserved = try XCTUnwrap(
      ModelContext(container).fetch(
        FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()
      ).first
    )
    XCTAssertEqual(preserved.brandIDRaw, associationOwner.rawValue)
    XCTAssertEqual(preserved.targetCanSyncID, target.syncID)
    XCTAssertTrue(preserved.requiresResolution)
  }

  func testCanDuplicatesMergeWhenOnlyOneCopyHasHydratedTheSharedPhotoRevision() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let syncID = UUID()
    let sharedPhotoRevision = UUID()
    let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
    let newDate = Date(timeIntervalSince1970: 1_800_000_000)
    context.insert(
      SippedSchemaV4.Can(
        syncID: syncID,
        createdAt: oldDate,
        updatedAt: oldDate,
        name: "Hydrated photo",
        photoData: Data([1, 2, 3]),
        photoRevision: sharedPhotoRevision
      )
    )
    context.insert(
      SippedSchemaV4.Can(
        syncID: syncID,
        createdAt: oldDate,
        updatedAt: newDate,
        revision: 2,
        name: "Metadata arrived first",
        photoData: nil,
        photoRevision: sharedPhotoRevision
      )
    )
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.mergedCans, 1)
    XCTAssertEqual(report.hydratedPhotoAssets, 1)
    let reconciled = try XCTUnwrap(
      ModelContext(container).fetch(FetchDescriptor<SippedSchemaV4.Can>()).first
    )
    XCTAssertEqual(reconciled.name, "Metadata arrived first")
    XCTAssertEqual(reconciled.photoRevision, sharedPhotoRevision)
    XCTAssertEqual(reconciled.photoData, Data([1, 2, 3]))
  }

  func testCanDuplicatesDoNotResurrectPhotoAcrossDifferentRevisions() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let syncID = UUID()
    context.insert(
      SippedSchemaV4.Can(
        syncID: syncID,
        revision: 1,
        name: "Older photo",
        photoData: Data([1, 2, 3]),
        photoRevision: UUID()
      )
    )
    context.insert(
      SippedSchemaV4.Can(
        syncID: syncID,
        revision: 2,
        name: "Newer removal",
        photoData: nil,
        photoRevision: UUID()
      )
    )
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)

    XCTAssertEqual(report.mergedCans, 0)
    XCTAssertEqual(report.hydratedPhotoAssets, 0)
    XCTAssertEqual(
      try ModelContext(container).fetchCount(FetchDescriptor<SippedSchemaV4.Can>()),
      2
    )
  }

  func testNewerClearedTagMetadataIsNotRefilledFromAnOlderDuplicate() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
    let newDate = Date(timeIntervalSince1970: 1_800_000_000)
    context.insert(
      SippedSchemaV4.Tag(
        createdAt: oldDate,
        updatedAt: oldDate,
        name: "Citrus",
        kindRaw: TagKind.flavour.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        caffeineMilligrams: 160
      )
    )
    context.insert(
      SippedSchemaV4.Tag(
        createdAt: newDate,
        updatedAt: newDate,
        revision: 1,
        name: "Citrus",
        kindRaw: TagKind.flavour.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue,
        caffeineMilligrams: nil
      )
    )
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.mergedTags, 1)
    let tags = try ModelContext(container).fetch(FetchDescriptor<SippedSchemaV4.Tag>())
    XCTAssertEqual(tags.count, 1)
    XCTAssertNil(tags[0].caffeineMilligrams)
  }

  func testAssociationRepairAndSameTargetMergeArePersisted() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let target = SippedSchemaV4.Can(
      name: "Stable target",
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    let older = SippedSchemaV4.GlobalDrinkAssociation(
      createdAt: Date(timeIntervalSince1970: 1_700_000_000),
      updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
      globalDrinkKey: "monster-energy:stable",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      targetCanSyncID: target.syncID,
      requiresResolution: false,
      targetCanRecord: target
    )
    let newer = SippedSchemaV4.GlobalDrinkAssociation(
      createdAt: Date(timeIntervalSince1970: 1_800_000_000),
      updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
      revision: 2,
      globalDrinkKey: "monster-energy:stable",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      targetCanSyncID: target.syncID,
      requiresResolution: true
    )
    context.insert(target)
    context.insert(older)
    context.insert(newer)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.mergedAssociations, 1)
    XCTAssertEqual(report.repairedAssociations, 1)
    let verification = ModelContext(container)
    let remaining = try XCTUnwrap(
      verification.fetch(FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()).first
    )
    XCTAssertEqual(
      try verification.fetchCount(
        FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()
      ),
      1
    )
    XCTAssertEqual(remaining.targetCanRecord?.syncID, target.syncID)
    XCTAssertFalse(remaining.requiresResolution)
    XCTAssertEqual(
      try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph).totalChanges,
      0
    )
  }

  func testAssociationContradictingItsScalarAndRelationshipTargetsIsPreserved() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let scalarTarget = SippedSchemaV4.Can(name: "Scalar target")
    let relationshipTarget = SippedSchemaV4.Can(name: "Relationship target")
    let association = SippedSchemaV4.GlobalDrinkAssociation(
      globalDrinkKey: "contradictory:target",
      targetCanSyncID: scalarTarget.syncID,
      requiresResolution: false,
      targetCanRecord: relationshipTarget
    )
    context.insert(scalarTarget)
    context.insert(relationshipTarget)
    context.insert(association)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.unresolvedAssociations, 1)
    XCTAssertEqual(report.mergedAssociations, 0)
    let verification = ModelContext(container)
    let preserved = try XCTUnwrap(
      verification.fetch(FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()).first
    )
    XCTAssertTrue(preserved.requiresResolution)
    XCTAssertEqual(preserved.targetCanSyncID, scalarTarget.syncID)
    XCTAssertEqual(preserved.targetCanRecord?.syncID, relationshipTarget.syncID)
  }

  func testNewerClearedAssociationTargetIsNotResurrected() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
    let newDate = Date(timeIntervalSince1970: 1_800_000_000)
    let sharedSyncID = UUID()
    let target = SippedSchemaV4.Can(name: "Old target")
    let targeted = SippedSchemaV4.GlobalDrinkAssociation(
      syncID: sharedSyncID,
      createdAt: oldDate,
      updatedAt: oldDate,
      globalDrinkKey: "cleared:target",
      targetCanSyncID: target.syncID,
      requiresResolution: false,
      targetCanRecord: target
    )
    let cleared = SippedSchemaV4.GlobalDrinkAssociation(
      syncID: sharedSyncID,
      createdAt: oldDate,
      updatedAt: newDate,
      revision: 1,
      globalDrinkKey: "cleared:target",
      requiresResolution: false
    )
    context.insert(target)
    context.insert(targeted)
    context.insert(cleared)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.mergedAssociations, 0)
    XCTAssertEqual(report.unresolvedAssociations, 2)
    let associations = try ModelContext(container).fetch(
      FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()
    )
    XCTAssertEqual(associations.count, 2)
    XCTAssertTrue(associations.allSatisfy(\.requiresResolution))
    XCTAssertEqual(associations.filter { $0.targetCanSyncID == nil }.count, 1)
    XCTAssertEqual(associations.compactMap(\.targetCanSyncID), [target.syncID])
  }

  func testExpeditionReconciliationUsesPackScopedIdentityAndKeepsOrphans() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
    let newDate = Date(timeIntervalSince1970: 1_800_000_000)
    let duplicatePackSyncID = UUID()

    let losingDuplicatePack = SippedSchemaV4.ExpeditionPack(
      syncID: duplicatePackSyncID,
      createdAt: oldDate,
      updatedAt: oldDate,
      packID: "duplicate",
      brandIDRaw: "duplicate-brand",
      title: "Old duplicate",
      importedAt: newDate,
      isActive: true
    )
    let winningDuplicatePack = SippedSchemaV4.ExpeditionPack(
      syncID: duplicatePackSyncID,
      createdAt: newDate,
      updatedAt: newDate,
      revision: 2,
      packID: "duplicate",
      brandIDRaw: "duplicate-brand",
      title: "Winning duplicate",
      importedAt: newDate,
      isActive: true
    )
    let reparentedItem = SippedSchemaV4.ExpeditionItem(
      itemID: "reparent",
      globalDrinkKey: "duplicate-brand:reparent",
      brandIDRaw: "duplicate-brand",
      canonicalName: "Reparent me",
      packRecord: losingDuplicatePack
    )

    let olderActivePack = SippedSchemaV4.ExpeditionPack(
      packID: "active-old",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      title: "Old active",
      importedAt: oldDate,
      isActive: true
    )
    let newerActivePack = SippedSchemaV4.ExpeditionPack(
      packID: "active-new",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      title: "New active",
      importedAt: newDate,
      isActive: true
    )
    let losingSemanticItem = SippedSchemaV4.ExpeditionItem(
      createdAt: oldDate,
      updatedAt: oldDate,
      itemID: "scoped-item",
      globalDrinkKey: "monster-energy:scoped-item",
      canonicalName: "Same item",
      packRecord: newerActivePack
    )
    let winningSemanticItem = SippedSchemaV4.ExpeditionItem(
      createdAt: newDate,
      updatedAt: newDate,
      revision: 1,
      itemID: "scoped-item",
      globalDrinkKey: "monster-energy:scoped-item",
      canonicalName: "Same item",
      packRecord: newerActivePack
    )
    let firstOrphan = SippedSchemaV4.ExpeditionItem(
      itemID: "scoped-item",
      canonicalName: "Orphan one"
    )
    let secondOrphan = SippedSchemaV4.ExpeditionItem(
      itemID: "scoped-item",
      canonicalName: "Orphan two"
    )
    let relationshipConflictSyncID = UUID()
    let firstRelationshipConflict = SippedSchemaV4.ExpeditionItem(
      syncID: relationshipConflictSyncID,
      itemID: "relationship-conflict",
      globalDrinkKey: "monster-energy:relationship-conflict",
      canonicalName: "First relationship",
      packRecord: olderActivePack
    )
    let secondRelationshipConflict = SippedSchemaV4.ExpeditionItem(
      syncID: relationshipConflictSyncID,
      revision: 2,
      itemID: "relationship-conflict",
      globalDrinkKey: "monster-energy:relationship-conflict",
      canonicalName: "Second relationship",
      packRecord: newerActivePack
    )
    let firstDrinkConflict = SippedSchemaV4.ExpeditionItem(
      itemID: "drink-conflict",
      globalDrinkKey: "monster-energy:first",
      canonicalName: "First drink link",
      packRecord: newerActivePack
    )
    let secondDrinkConflict = SippedSchemaV4.ExpeditionItem(
      itemID: "drink-conflict",
      globalDrinkKey: "monster-energy:second",
      canonicalName: "Second drink link",
      packRecord: newerActivePack
    )
    let clearedRelationshipSyncID = UUID()
    let olderRelatedItem = SippedSchemaV4.ExpeditionItem(
      syncID: clearedRelationshipSyncID,
      createdAt: oldDate,
      updatedAt: oldDate,
      itemID: "cleared-parent",
      globalDrinkKey: "monster-energy:cleared-parent",
      canonicalName: "Cleared parent",
      packRecord: newerActivePack
    )
    let newerClearedItem = SippedSchemaV4.ExpeditionItem(
      syncID: clearedRelationshipSyncID,
      createdAt: oldDate,
      updatedAt: newDate,
      revision: 2,
      itemID: "cleared-parent",
      globalDrinkKey: "monster-energy:cleared-parent",
      canonicalName: "Cleared parent"
    )

    context.insert(losingDuplicatePack)
    context.insert(winningDuplicatePack)
    context.insert(reparentedItem)
    context.insert(olderActivePack)
    context.insert(newerActivePack)
    context.insert(losingSemanticItem)
    context.insert(winningSemanticItem)
    context.insert(firstOrphan)
    context.insert(secondOrphan)
    context.insert(firstRelationshipConflict)
    context.insert(secondRelationshipConflict)
    context.insert(firstDrinkConflict)
    context.insert(secondDrinkConflict)
    context.insert(olderRelatedItem)
    context.insert(newerClearedItem)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.mergedExpeditionPacks, 1)
    XCTAssertEqual(report.mergedExpeditionItems, 1)
    XCTAssertEqual(report.correctedActivePacks, 1)

    let verification = ModelContext(container)
    let packs = try verification.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionPack>())
    XCTAssertEqual(packs.filter { $0.syncID == duplicatePackSyncID }.count, 1)
    XCTAssertTrue(try XCTUnwrap(packs.first { $0.syncID == duplicatePackSyncID }).isActive)
    XCTAssertFalse(try XCTUnwrap(packs.first { $0.title == "Old active" }).isActive)
    XCTAssertTrue(try XCTUnwrap(packs.first { $0.title == "New active" }).isActive)

    let items = try verification.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionItem>())
    XCTAssertEqual(
      items.first { $0.canonicalName == "Reparent me" }?.pack?.syncID,
      duplicatePackSyncID
    )
    XCTAssertEqual(items.filter { $0.pack == nil && $0.itemID == "scoped-item" }.count, 2)
    XCTAssertEqual(items.filter { $0.syncID == relationshipConflictSyncID }.count, 2)
    XCTAssertEqual(items.filter { $0.syncID == clearedRelationshipSyncID }.count, 2)
    XCTAssertEqual(
      items.filter { $0.syncID == clearedRelationshipSyncID && $0.pack == nil }.count,
      1
    )
    XCTAssertEqual(
      items.filter { $0.itemID == "drink-conflict" }.count,
      2,
      "Competing global drink links must be retained for issue #151 to resolve"
    )
    XCTAssertEqual(
      items.filter {
        $0.pack?.syncID == newerActivePack.syncID
          && SippedV4IdentityCanonicalizer.trimmed($0.itemID) == "scoped-item"
      }.map(\.canonicalName),
      ["Same item"]
    )
    XCTAssertEqual(
      try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph).totalChanges,
      0
    )
  }

  func testPackOwnerConflictIsNotCollapsedByStableIdentityReconciliation() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let sharedSyncID = UUID()
    let firstOwner = BrandID(rawValue: "728912c1-5b38-48ac-89df-42c4911fc44d")
    let secondOwner = BrandID(rawValue: "3a91ed38-1912-44e9-a179-d68fae0fd012")
    let firstPack = SippedSchemaV4.ExpeditionPack(
      syncID: sharedSyncID,
      revision: 1,
      packID: "red-bull:cloud-conflict",
      brandIDRaw: firstOwner.rawValue,
      title: "First local owner"
    )
    let secondPack = SippedSchemaV4.ExpeditionPack(
      syncID: sharedSyncID,
      revision: 2,
      packID: "red-bull:cloud-conflict",
      brandIDRaw: secondOwner.rawValue,
      title: "Second local owner"
    )
    let firstItem = SippedSchemaV4.ExpeditionItem(
      itemID: "original",
      globalDrinkKey: "red-bull:original",
      brandIDRaw: firstOwner.rawValue,
      canonicalName: "Original",
      packRecord: firstPack
    )
    let secondItem = SippedSchemaV4.ExpeditionItem(
      itemID: "original",
      globalDrinkKey: "red-bull:original",
      brandIDRaw: secondOwner.rawValue,
      canonicalName: "Original",
      packRecord: secondPack
    )
    context.insert(firstPack)
    context.insert(secondPack)
    context.insert(firstItem)
    context.insert(secondItem)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)

    XCTAssertEqual(report.mergedExpeditionPacks, 0)
    let verification = ModelContext(container)
    let remainingPacks = try verification.fetch(
      FetchDescriptor<SippedSchemaV4.ExpeditionPack>()
    )
    XCTAssertEqual(remainingPacks.count, 2)
    XCTAssertEqual(Set(remainingPacks.compactMap(\.brandIDRaw)), [
      firstOwner.rawValue,
      secondOwner.rawValue,
    ])
    let remainingItems = try verification.fetch(
      FetchDescriptor<SippedSchemaV4.ExpeditionItem>()
    )
    XCTAssertEqual(remainingItems.count, 2)
    XCTAssertEqual(Set(remainingItems.compactMap { $0.pack?.brandIDRaw }), [
      firstOwner.rawValue,
      secondOwner.rawValue,
    ])
  }

  func testPortablePreferenceAndLayoutLogicalKeysReconcileIndependently() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
    let newDate = Date(timeIntervalSince1970: 1_800_000_000)
    let oldPreference = SippedSchemaV4.PortableBrandPreference(
      createdAt: oldDate,
      updatedAt: oldDate,
      brandIDRaw: "custom-brand",
      displayName: "Same"
    )
    let newPreference = SippedSchemaV4.PortableBrandPreference(
      createdAt: newDate,
      updatedAt: newDate,
      revision: 1,
      brandIDRaw: "custom-brand",
      displayName: "Same"
    )
    let appValue = try PortablePreferenceValueDocument.boolean(true).encoded()
    let oldAppPreference = SippedSchemaV4.PortableAppPreference(
      createdAt: oldDate,
      updatedAt: oldDate,
      keyRaw: CollectionShelfPreference.storageKey,
      valueData: appValue
    )
    let newAppPreference = SippedSchemaV4.PortableAppPreference(
      createdAt: newDate,
      updatedAt: newDate,
      revision: 1,
      keyRaw: CollectionShelfPreference.storageKey,
      valueData: appValue
    )
    let partialAppPreference = SippedSchemaV4.PortableAppPreference(
      createdAt: newDate.addingTimeInterval(100),
      updatedAt: newDate.addingTimeInterval(100),
      revision: 99,
      keyRaw: CollectionShelfPreference.storageKey
    )
    let oldLayout = SippedSchemaV4.FridgeLayout(
      createdAt: oldDate,
      updatedAt: oldDate,
      roleRaw: "primary"
    )
    let newLayout = SippedSchemaV4.FridgeLayout(
      createdAt: newDate,
      updatedAt: newDate,
      revision: 1,
      roleRaw: "primary"
    )
    let partialLayout = SippedSchemaV4.FridgeLayout(
      createdAt: newDate.addingTimeInterval(100),
      updatedAt: newDate.addingTimeInterval(100),
      revision: 99,
      roleRaw: "primary"
    )
    // Encoded [] means an intentional empty layout, while nil on partialLayout remains a
    // hydration state that cannot displace or be collapsed with complete records.
    try oldLayout.setPlacements(
      [FridgePlacement(brandIDRaw: "custom-brand", shelf: 0, slot: 0)],
      at: oldDate
    )
    try newLayout.setPlacements(
      [FridgePlacement(brandIDRaw: "custom-brand", shelf: 0, slot: 0)],
      at: newDate
    )

    context.insert(oldPreference)
    context.insert(newPreference)
    context.insert(oldAppPreference)
    context.insert(newAppPreference)
    context.insert(partialAppPreference)
    context.insert(oldLayout)
    context.insert(newLayout)
    context.insert(partialLayout)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.mergedPortableBrandPreferences, 1)
    XCTAssertEqual(report.mergedPortableAppPreferences, 1)
    XCTAssertEqual(report.mergedFridgeLayouts, 1)
    let verification = ModelContext(container)
    XCTAssertEqual(
      try verification.fetch(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>())
        .map(\.displayName),
      ["Same"]
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.FridgeLayout>()),
      2
    )
    let appPreferences = try verification.fetch(
      FetchDescriptor<SippedSchemaV4.PortableAppPreference>()
    )
    XCTAssertEqual(appPreferences.count, 2)
    XCTAssertEqual(appPreferences.filter { $0.valueData == nil }.count, 1)
    let layouts = try verification.fetch(FetchDescriptor<SippedSchemaV4.FridgeLayout>())
    XCTAssertEqual(layouts.filter { $0.placementsData == nil }.count, 1)
    XCTAssertEqual(
      try XCTUnwrap(layouts.first { $0.placementsData != nil })
        .decodedDocument()?.placements,
      [FridgePlacement(brandIDRaw: "custom-brand", shelf: 0, slot: 0)]
    )
  }

  func testIndistinguishablePhysicalRowsAreNeverResolvedByFetchOrder() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let tieDate = Date(timeIntervalSince1970: 1_750_000_000)

    let tagSyncID = UUID()
    for _ in 0..<2 {
      context.insert(
        SippedSchemaV4.Tag(
          syncID: tagSyncID,
          createdAt: tieDate,
          updatedAt: tieDate,
          name: "Tie",
          kindRaw: TagKind.flavour.rawValue,
          brandIDRaw: BrandID.monsterEnergy.rawValue
        )
      )
    }
    context.insert(
      SippedSchemaV4.ExpeditionPack(
        syncID: UUID(),
        createdAt: tieDate.addingTimeInterval(-10),
        updatedAt: tieDate.addingTimeInterval(-10),
        packID: "older-active-pack",
        brandIDRaw: "tie-brand",
        title: "Older active pack",
        lastUpdated: tieDate.addingTimeInterval(-10),
        importedAt: tieDate.addingTimeInterval(-10),
        isActive: true
      )
    )

    let packSyncID = UUID()
    for _ in 0..<2 {
      context.insert(
        SippedSchemaV4.ExpeditionPack(
          syncID: packSyncID,
          createdAt: tieDate,
          updatedAt: tieDate,
          packID: "tie-pack",
          brandIDRaw: "tie-brand",
          title: "Tie pack",
          lastUpdated: tieDate,
          importedAt: tieDate,
          isActive: true
        )
      )
    }

    let itemSyncID = UUID()
    for _ in 0..<2 {
      context.insert(
        SippedSchemaV4.ExpeditionItem(
          syncID: itemSyncID,
          createdAt: tieDate,
          updatedAt: tieDate,
          itemID: "tie-item",
          globalDrinkKey: "tie:item",
          canonicalName: "Tie item"
        )
      )
    }

    let associationSyncID = UUID()
    for _ in 0..<2 {
      context.insert(
        SippedSchemaV4.GlobalDrinkAssociation(
          syncID: associationSyncID,
          createdAt: tieDate,
          updatedAt: tieDate,
          globalDrinkKey: "tie:association",
          requiresResolution: true
        )
      )
    }

    let preferenceSyncID = UUID()
    for _ in 0..<2 {
      context.insert(
        SippedSchemaV4.PortableBrandPreference(
          syncID: preferenceSyncID,
          createdAt: tieDate,
          updatedAt: tieDate,
          brandIDRaw: "tie-brand",
          displayName: "Tie brand"
        )
      )
    }

    let layoutSyncID = UUID()
    let firstLayout = SippedSchemaV4.FridgeLayout(
      syncID: layoutSyncID,
      createdAt: tieDate,
      updatedAt: tieDate,
      roleRaw: "tie-role"
    )
    try firstLayout.setPlacements([], at: tieDate)
    let secondLayout = SippedSchemaV4.FridgeLayout(
      syncID: layoutSyncID,
      createdAt: tieDate,
      updatedAt: tieDate,
      revision: firstLayout.revision,
      roleRaw: "tie-role",
      placementsData: firstLayout.placementsData
    )
    context.insert(firstLayout)
    context.insert(secondLayout)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.correctedActivePacks, 3)
    let verification = ModelContext(container)
    XCTAssertEqual(try verification.fetchCount(FetchDescriptor<SippedSchemaV4.Tag>()), 2)
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.ExpeditionPack>()),
      3
    )
    XCTAssertTrue(
      try verification.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionPack>())
        .allSatisfy { !$0.isActive }
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.ExpeditionItem>()),
      2
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()),
      2
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()),
      2
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.FridgeLayout>()),
      2
    )
  }

  func testConcurrentPayloadsWithOneSyncIdentityResolveDeterministically() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let tieDate = Date(timeIntervalSince1970: 1_760_000_000)

    let tagSyncID = UUID()
    context.insert(
      SippedSchemaV4.Tag(
        syncID: tagSyncID,
        createdAt: tieDate,
        updatedAt: tieDate,
        name: "Concurrent",
        kindRaw: TagKind.flavour.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue
      )
    )
    context.insert(
      SippedSchemaV4.Tag(
        syncID: tagSyncID,
        createdAt: tieDate,
        updatedAt: tieDate,
        name: " concurrent ",
        kindRaw: TagKind.flavour.rawValue,
        brandIDRaw: BrandID.monsterEnergy.rawValue
      )
    )

    let packSyncID = UUID()
    for title in ["First pack edit", "Second pack edit"] {
      context.insert(
        SippedSchemaV4.ExpeditionPack(
          syncID: packSyncID,
          createdAt: tieDate,
          updatedAt: tieDate,
          packID: "concurrent-pack",
          brandIDRaw: "concurrent-brand",
          title: title,
          importedAt: tieDate,
          isActive: true
        )
      )
    }

    let itemSyncID = UUID()
    for name in ["First item edit", "Second item edit"] {
      context.insert(
        SippedSchemaV4.ExpeditionItem(
          syncID: itemSyncID,
          createdAt: tieDate,
          updatedAt: tieDate,
          itemID: "concurrent-item",
          globalDrinkKey: "concurrent:item",
          canonicalName: name
        )
      )
    }

    let associationSyncID = UUID()
    for name in ["First association edit", "Second association edit"] {
      context.insert(
        SippedSchemaV4.GlobalDrinkAssociation(
          syncID: associationSyncID,
          createdAt: tieDate,
          updatedAt: tieDate,
          globalDrinkKey: "concurrent:association",
          lastKnownDrinkName: name,
          requiresResolution: true
        )
      )
    }

    let preferenceSyncID = UUID()
    for name in ["First preference edit", "Second preference edit"] {
      context.insert(
        SippedSchemaV4.PortableBrandPreference(
          syncID: preferenceSyncID,
          createdAt: tieDate,
          updatedAt: tieDate,
          brandIDRaw: "concurrent-brand",
          displayName: name
        )
      )
    }

    let layoutSyncID = UUID()
    let firstLayout = SippedSchemaV4.FridgeLayout(
      syncID: layoutSyncID,
      createdAt: tieDate,
      updatedAt: tieDate,
      roleRaw: "concurrent-role"
    )
    let secondLayout = SippedSchemaV4.FridgeLayout(
      syncID: layoutSyncID,
      createdAt: tieDate,
      updatedAt: tieDate,
      roleRaw: "concurrent-role"
    )
    try firstLayout.setPlacements(
      [FridgePlacement(brandIDRaw: "first", shelf: 0, slot: 0)],
      at: tieDate
    )
    try secondLayout.setPlacements(
      [FridgePlacement(brandIDRaw: "second", shelf: 0, slot: 0)],
      at: tieDate
    )
    context.insert(firstLayout)
    context.insert(secondLayout)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.mergedTags, 1)
    XCTAssertEqual(report.mergedExpeditionPacks, 1)
    XCTAssertEqual(report.mergedExpeditionItems, 1)
    XCTAssertEqual(report.mergedAssociations, 1)
    XCTAssertEqual(report.mergedPortableBrandPreferences, 1)
    XCTAssertEqual(report.mergedFridgeLayouts, 1)
    let verification = ModelContext(container)
    XCTAssertEqual(try verification.fetchCount(FetchDescriptor<SippedSchemaV4.Tag>()), 1)
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.ExpeditionPack>()),
      1
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.ExpeditionItem>()),
      1
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()),
      1
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()),
      1
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.FridgeLayout>()),
      1
    )
    XCTAssertEqual(
      try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph).totalChanges,
      0
    )
  }

  func testIncompleteLogicalKeysRemainSeparateDuringCompleteGraphRepair() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    let pack = SippedSchemaV4.ExpeditionPack(packID: "partial-pack")
    let firstItem = SippedSchemaV4.ExpeditionItem(packRecord: pack)
    let secondItem = SippedSchemaV4.ExpeditionItem(packRecord: pack)

    // Empty defaults can exist while a remote record is only partially materialised. They are
    // retained by immutable sync identity instead of being mistaken for the same logical record.
    context.insert(SippedSchemaV4.Tag())
    context.insert(SippedSchemaV4.Tag())
    context.insert(SippedSchemaV4.GlobalDrinkAssociation())
    context.insert(SippedSchemaV4.GlobalDrinkAssociation())
    context.insert(SippedSchemaV4.PortableBrandPreference())
    context.insert(SippedSchemaV4.PortableBrandPreference())
    context.insert(pack)
    context.insert(firstItem)
    context.insert(secondItem)
    try context.save()

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.totalChanges, 0)
    let verification = ModelContext(container)
    XCTAssertEqual(try verification.fetchCount(FetchDescriptor<SippedSchemaV4.Tag>()), 2)
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()),
      2
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()),
      2
    )
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.ExpeditionItem>()),
      2
    )
  }

  func testReconciliationDoesNotSaveOrRollBackCallerPendingEdits() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    context.autosaveEnabled = false
    context.insert(
      SippedSchemaV4.PortableBrandPreference(
        brandIDRaw: "custom-brand",
        displayName: "Same"
      )
    )
    context.insert(
      SippedSchemaV4.PortableBrandPreference(
        revision: 1,
        brandIDRaw: "custom-brand",
        displayName: "Same"
      )
    )
    try context.save()

    let pendingCan = SippedSchemaV4.Can(
      name: "Unsaved editor draft",
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )
    context.insert(pendingCan)
    XCTAssertTrue(context.hasChanges)

    let report = try SippedV4Reconciler.reconcile(in: container, scope: .completeGraph)
    XCTAssertEqual(report.mergedPortableBrandPreferences, 1)
    XCTAssertTrue(context.hasChanges)
    XCTAssertEqual(pendingCan.name, "Unsaved editor draft")

    // A fresh transaction sees the reconciled saved records but not the caller's pending can.
    let verification = ModelContext(container)
    XCTAssertEqual(
      try verification.fetchCount(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()),
      1
    )
    XCTAssertEqual(try verification.fetchCount(FetchDescriptor<SippedSchemaV4.Can>()), 0)
    context.rollback()
  }
}
