import Foundation
import SwiftData

// Brand identity changes span SwiftData and the existing preference file. Preflight the full
// graph, stage a private transaction, and compensate preferences if its final save fails.
@MainActor
enum BrandDataMutationCoordinator {
  enum Operation {
    case move(to: BrandID)
    case delete(allowsDeletingData: Bool)
  }

  enum MutationError: LocalizedError {
    case invalidDestination
    case conflictingEditionTag(String)
    case catalogueFamily
    case inconsistentPackaging
    case brandNowContainsData
    case unsavedChanges
    case refreshFailed
    case preferenceRecoveryFailed(String)

    var errorDescription: String? {
      switch self {
      case .invalidDestination:
        "Choose another saved brand before moving these records."
      case .conflictingEditionTag(let name):
        "The brands have different defaults for the Edition tag \(name). Rename one in Settings → Tags, then try the move again."
      case .catalogueFamily:
        "This brand contains catalogue-linked packaging with a fixed brand identity. Its data has not been moved."
      case .inconsistentPackaging:
        "Some packaging links are incomplete or have conflicting brand ownership. Resolve them before moving this brand."
      case .brandNowContainsData:
        "This brand now contains saved data. Review its contents and confirm deletion again."
      case .unsavedChanges:
        "Finish saving the current changes before moving or deleting a brand."
      case .refreshFailed:
        "The brand changes were saved, but the collection could not refresh. Reopen Sipped to load the saved result."
      case .preferenceRecoveryFailed(let detail):
        "The brand data was not changed, but its settings could not be restored. Reopen Sipped before editing again. \(detail)"
      }
    }
  }

  static func apply(
    _ operation: Operation,
    sourceID: BrandID,
    preferencesDraft: BrandPreferencesDocument,
    expectedPreferences: BrandPreferencesDocument,
    controller: BrandPreferencesController,
    container: ModelContainer,
    save: (ModelContext) throws -> Void = { try $0.saveWithRollback() }
  ) throws {
    try controller.preflightCommit(expectedSource: expectedPreferences)
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let graph = try Graph(context: context)
    var publishedPreferences: BrandPreferencesDocument?

    do {
      switch operation {
      case .move(let destinationID):
        guard destinationID != sourceID,
          preferencesDraft.preference(for: destinationID) != nil else {
          throw MutationError.invalidDestination
        }
        try graph.validateMove(from: sourceID, to: destinationID)
        graph.move(from: sourceID, to: destinationID, context: context)
      case .delete(let allowsDeletingData):
        // Recheck live data at the commit boundary: an empty-brand confirmation must never
        // silently authorize deleting records which arrived after that confirmation was shown.
        guard allowsDeletingData || !graph.footprint(for: sourceID).hasPreservedData else {
          throw MutationError.brandNowContainsData
        }
        try graph.delete(brandID: sourceID, context: context)
      }

      try controller.commit(preferencesDraft, expectedSource: expectedPreferences)
      publishedPreferences = controller.document
      try save(context)
    } catch {
      context.rollback()
      if let publishedPreferences {
        do {
          try controller.commit(expectedPreferences, expectedSource: publishedPreferences)
        } catch let recoveryError {
          let failure = MutationError.preferenceRecoveryFailed(recoveryError.localizedDescription)
          controller.enterTransactionRecoveryState(
            restoring: expectedPreferences, detail: failure.localizedDescription
          )
          throw failure
        }
      }
      throw error
    }
  }

  static func refreshObservedModels(in context: ModelContext) throws {
    // SwiftData may retain pre-transaction values even after processPendingChanges. Explicit
    // fetches hydrate the existing observed instances from the successful private-context save.
    _ = try context.fetch(FetchDescriptor<Can>())
    _ = try context.fetch(FetchDescriptor<Tag>())
    _ = try context.fetch(FetchDescriptor<ExpeditionPack>())
    _ = try context.fetch(FetchDescriptor<ExpeditionItem>())
    _ = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
    if context.container.schema.entitiesByName["DrinkFamily"] != nil {
      _ = try context.fetch(FetchDescriptor<DrinkFamily>())
      _ = try context.fetch(FetchDescriptor<PackagingVariant>())
      _ = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    }
  }

  private struct Graph {
    let cans: [Can]
    let tags: [Tag]
    let packs: [ExpeditionPack]
    let items: [ExpeditionItem]
    let associations: [GlobalDrinkAssociation]
    let families: [DrinkFamily]
    let variants: [PackagingVariant]
    let links: [PackagingVariantLink]

    init(context: ModelContext) throws {
      cans = try context.fetch(FetchDescriptor<Can>())
      tags = try context.fetch(FetchDescriptor<Tag>())
      packs = try context.fetch(FetchDescriptor<ExpeditionPack>())
      items = try context.fetch(FetchDescriptor<ExpeditionItem>())
      associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
      let supportsPackaging = context.container.schema.entitiesByName["DrinkFamily"] != nil
      families = supportsPackaging ? try context.fetch(FetchDescriptor<DrinkFamily>()) : []
      variants = supportsPackaging ? try context.fetch(FetchDescriptor<PackagingVariant>()) : []
      links = supportsPackaging ? try context.fetch(FetchDescriptor<PackagingVariantLink>()) : []
    }

    func footprint(for brandID: BrandID) -> BrandDataFootprint {
      BrandDataFootprint.makeIndex(
        cans: cans, tags: tags, expeditionPacks: packs, expeditionItems: items,
        associations: associations, drinkFamilies: families, packagingVariants: variants,
        packagingVariantLinks: links
      )[brandID] ?? BrandDataFootprint(brandID: brandID)
    }

    func validateMove(from sourceID: BrandID, to destinationID: BrandID) throws {
      // Restore and iCloud collapse Edition tags that share the destination reconciliation key.
      // Require a rename only when that would discard distinct nutrition or completion overrides.
      let destinationEditions = Dictionary(grouping: tags.filter {
        $0.kind == .edition && $0.resolvedBrandID == destinationID
      }, by: \.reconciliationKey)
      for tag in tags where tag.kind == .edition && tag.resolvedBrandID == sourceID {
        let movedKey = SippedV4IdentityCanonicalizer.tagKey(
          kindRaw: tag.kindRaw, brandIDRaw: destinationID.rawValue, name: tag.name
        )
        if destinationEditions[movedKey]?.contains(where: {
          $0.caffeineMilligrams != tag.caffeineMilligrams || $0.taurineMilligrams != tag.taurineMilligrams
            || $0.sugarGrams != tag.sugarGrams || $0.completionTotal != tag.completionTotal
        }) == true {
          throw MutationError.conflictingEditionTag(tag.name)
        }
      }
      try ExpeditionStore.validateBrandMove(
        from: sourceID, to: destinationID, packs: packs, associations: associations
      )
      let sourceFamilies = families.filter { $0.brandIDRaw == sourceID.rawValue }
      // A catalogue family encodes its brand in its immutable ID. Reassigning that ID or
      // inventing a new catalogue identity would damage provenance, so fail before any mutation.
      guard !sourceFamilies.contains(where: { $0.familyID.isCatalogueBacked }) else {
        throw MutationError.catalogueFamily
      }
      guard sourceFamilies.allSatisfy({ family in
        guard let id = family.familyID.userUUID else { return false }
        return family.familyID == .user(id) && family.catalogueDrinkIDRaw == nil
      }) else { throw MutationError.inconsistentPackaging }
      let familyIDs = Set(sourceFamilies.map(\.familyIDRaw))
      let sourceVariants = variants.filter { $0.brandIDRaw == sourceID.rawValue }
      let variantIDs = Set(sourceVariants.map(\.syncID))
      let sourceCans = cans.filter { $0.brandIDRaw == sourceID.rawValue }
      let canIDs = Set(sourceCans.map(\.syncID))
      // Exact duplicate ties remain intentionally unreconciled. A brand move must not erase their
      // ordering evidence by assigning both live candidates one new timestamp.
      guard Dictionary(grouping: sourceFamilies, by: \.familyIDRaw).values.allSatisfy({
        group in
        let live = group.filter { !$0.isTombstoned }
        guard live.count <= 1 else { return false }
        guard let winner = live.first else { return true }
        return group.allSatisfy { $0 === winner || PackagingVariantStore.familyMutationPrecedes($0, winner) }
      }), Dictionary(grouping: sourceVariants, by: \.syncID).values.allSatisfy({
        group in
        let live = group.filter { !$0.isTombstoned }
        guard live.count <= 1 else { return false }
        guard let winner = live.first else { return true }
        return group.allSatisfy { $0 === winner || PackagingVariantStore.variantMutationPrecedes($0, winner) }
      }), !families.contains(where: {
        familyIDs.contains($0.familyIDRaw) && $0.brandIDRaw != sourceID.rawValue
      }), !variants.contains(where: {
        (familyIDs.contains($0.familyIDRaw) || variantIDs.contains($0.syncID))
          && $0.brandIDRaw != sourceID.rawValue
      }), sourceVariants.allSatisfy({ familyIDs.contains($0.familyIDRaw) }),
        links.filter(\.isLinked).allSatisfy({ link in
          let touchesSource = canIDs.contains(link.canSyncID)
            || familyIDs.contains(link.familyIDRaw) || variantIDs.contains(link.variantID)
            || link.brandIDRaw == sourceID.rawValue
          guard touchesSource else { return true }
          guard link.brandIDRaw == sourceID.rawValue,
            let owner = sourceCans.first(where: { $0.syncID == link.canSyncID }),
            familyIDs.contains(link.familyIDRaw), variantIDs.contains(link.variantID) else { return false }
          if case .resolved = PackagingVariantStore.resolve(
            can: owner, families: sourceFamilies, variants: sourceVariants, links: [link]
          ) { return true }
          return false
        }) else {
        throw MutationError.inconsistentPackaging
      }
    }

    func move(from sourceID: BrandID, to destinationID: BrandID, context: ModelContext) {
      let date = Date.now
      for can in cans where can.resolvedBrandID == sourceID {
        can.brandIDRaw = destinationID.rawValue
        can.recordMutation(at: date)
      }
      for tag in tags where tag.kind != .special && tag.resolvedBrandID == sourceID {
        tag.brandIDRaw = destinationID.rawValue
        tag.recordMutation(at: date)
      }
      for pack in packs where pack.resolvedBrandID == sourceID {
        pack.brandIDRaw = destinationID.rawValue
        pack.recordMutation(at: date)
      }
      // Include independently stored items as well as relationship-hydrated pack contents.
      for item in items where item.brandIDRaw == sourceID.rawValue {
        item.brandIDRaw = destinationID.rawValue
        item.recordMutation(at: date)
      }
      var retainedKeys = Set<String>()
      for association in associations where association.resolvedBrandID == destinationID {
        if !retainedKeys.insert(association.globalDrinkKey).inserted { context.delete(association) }
      }
      for association in associations where association.resolvedBrandID == sourceID {
        if !retainedKeys.insert(association.globalDrinkKey).inserted {
          context.delete(association)
        } else {
          association.brandIDRaw = destinationID.rawValue
          association.recordMutation(at: date)
        }
      }
      // User family IDs and attachment owner IDs are independent of brand. Preserve their exact
      // identities, archived state, shared profile/story and photo/audio ownership during the move.
      // Tombstone clocks stay unchanged so a cleanup loser cannot catch up with the live winner.
      for family in families where family.brandIDRaw == sourceID.rawValue {
        family.brandIDRaw = destinationID.rawValue
        if !family.isTombstoned { family.recordMutation(at: date) }
      }
      for variant in variants where variant.brandIDRaw == sourceID.rawValue {
        variant.brandIDRaw = destinationID.rawValue
        if !variant.isTombstoned { variant.recordMutation(at: date) }
      }
      for link in links where link.brandIDRaw == sourceID.rawValue {
        link.brandIDRaw = destinationID.rawValue
        if link.isLinked { link.recordMutation(at: date) }
      }
    }

    func delete(brandID: BrandID, context: ModelContext) throws {
      let date = Date.now
      for can in cans where can.resolvedBrandID == brandID {
        if context.container.schema.entitiesByName["PhotoAttachment"] != nil {
          try CanPhotoGalleryStore.removeGallery(for: can.syncID, in: context)
        }
        try CanVoiceNoteStore.removeRows(for: can.syncID, in: context)
        context.delete(can)
      }
      for tag in tags where tag.kind != .special && tag.resolvedBrandID == brandID {
        context.delete(tag)
      }
      for item in items where item.brandIDRaw == brandID.rawValue { context.delete(item) }
      for pack in packs where pack.resolvedBrandID == brandID { context.delete(pack) }
      for association in associations where association.resolvedBrandID == brandID {
        context.delete(association)
      }
      // Keep durable deletion intent so delayed CloudKit rows cannot revive deleted packaging.
      for family in families where family.brandIDRaw == brandID.rawValue && !family.isTombstoned {
        family.isTombstoned = true
        family.isArchived = true
        family.recordMutation(at: date)
      }
      for variant in variants where variant.brandIDRaw == brandID.rawValue && !variant.isTombstoned {
        variant.isTombstoned = true
        variant.isArchived = true
        variant.recordMutation(at: date)
      }
      for link in links where link.brandIDRaw == brandID.rawValue && link.isLinked {
        link.isLinked = false
        link.requiresResolution = false
        link.recordMutation(at: date)
      }
    }
  }
}
