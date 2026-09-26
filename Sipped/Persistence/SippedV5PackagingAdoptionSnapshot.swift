import Foundation
import SwiftData

// Initial iCloud adoption predates packaging variants, so its established V4 snapshot remains the
// owner of physical records and preferences. This companion value snapshot extends that verified,
// insert-only boundary without changing any historical V4 entity or cross-store copy contract.
nonisolated struct SippedV5PackagingAdoptionSnapshot: Codable, Equatable, Sendable {
  struct Counts: Codable, Equatable, Sendable {
    let families: Int
    let variants: Int
    let links: Int
  }

  let payload: PackagingVariantBackupPayload

  var counts: Counts {
    Counts(
      families: payload.families.count,
      variants: payload.variants.count,
      links: payload.links.count
    )
  }

  @MainActor
  static func capture(from container: ModelContainer) throws -> Self? {
    let entities = container.schema.entitiesByName
    guard entities["DrinkFamily"] != nil,
      entities["PackagingVariant"] != nil,
      entities["PackagingVariantLink"] != nil
    else { return nil }
    guard !container.mainContext.hasChanges else {
      throw SippedV5PackagingAdoptionError.sourceHasPendingChanges
    }

    // A fresh context proves adoption captures committed values. Deleted definitions and inactive
    // assignment tombstones are not needed when seeding an empty private database; active and
    // archived definitions plus live assignments contain the complete user-visible graph.
    return try capture(from: ModelContext(container))
  }

  // The caller owns this context on its executor; no managed objects cross actors.
  static func capture(from context: ModelContext) throws -> Self? {
    let entities = context.container.schema.entitiesByName
    guard entities["DrinkFamily"] != nil, entities["PackagingVariant"] != nil,
      entities["PackagingVariantLink"] != nil else { return nil }
    let cans = try context.fetch(FetchDescriptor<Can>())
    let families = try context.fetch(FetchDescriptor<DrinkFamily>()).filter { !$0.isTombstoned }
    let variants = try context.fetch(FetchDescriptor<PackagingVariant>()).filter { !$0.isTombstoned }
    let links = try context.fetch(FetchDescriptor<PackagingVariantLink>()).filter(\.isLinked)
    guard !families.isEmpty || !variants.isEmpty || !links.isEmpty else { return nil }

    let payload = PackagingVariantBackupPayload(
      families: families.map(CollectionExporter.familyBackup(for:)).sorted {
        if $0.familyIDRaw != $1.familyIDRaw { return $0.familyIDRaw < $1.familyIDRaw }
        return $0.syncID.uuidString < $1.syncID.uuidString
      },
      variants: variants.map(CollectionExporter.variantBackup(for:)).sorted {
        if $0.familyIDRaw != $1.familyIDRaw { return $0.familyIDRaw < $1.familyIDRaw }
        if $0.logicalOrder != $1.logicalOrder { return $0.logicalOrder < $1.logicalOrder }
        return $0.syncID.uuidString < $1.syncID.uuidString
      },
      links: links.map(CollectionExporter.variantLinkBackup(for:)).sorted {
        if $0.canSyncID != $1.canSyncID {
          return $0.canSyncID.uuidString < $1.canSyncID.uuidString
        }
        return $0.syncID.uuidString < $1.syncID.uuidString
      }
    )
    do {
      try PackagingVariantBackupValidator.validate(
        payload,
        canIdentities: cans.map { ($0.syncID, $0.brandIDRaw) }
      )
    } catch {
      throw SippedV5PackagingAdoptionError.invalidGraph(error.localizedDescription)
    }
    return Self(payload: payload)
  }

  @MainActor
  func preflightInitialSeed(
    in destination: ModelContainer,
    incomingCanIdentities: [(UUID, String)] = []
  ) throws {
    guard destination.schema.entitiesByName["DrinkFamily"] != nil else {
      throw SippedV5PackagingAdoptionError.unsupportedDestination
    }
    let context = ModelContext(destination)
    let cans = try context.fetch(FetchDescriptor<Can>())
    let families = try context.fetch(FetchDescriptor<DrinkFamily>())
    let variants = try context.fetch(FetchDescriptor<PackagingVariant>())
    let links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    let expectedFamiliesByID = Dictionary(uniqueKeysWithValues: payload.families.map {
      ($0.familyIDRaw, $0)
    })
    let expectedVariantsByID = Dictionary(uniqueKeysWithValues: payload.variants.map {
      ($0.syncID, $0)
    })
    let expectedLinksByID = Dictionary(uniqueKeysWithValues: payload.links.map {
      ($0.syncID, $0)
    })
    do {
      try PackagingVariantBackupValidator.validate(
        payload,
        canIdentities: incomingCanIdentities.isEmpty
          ? cans.map { ($0.syncID, $0.brandIDRaw) }
          : incomingCanIdentities
      )
    } catch {
      throw SippedV5PackagingAdoptionError.invalidGraph(error.localizedDescription)
    }

    // Any already-present row must be an exact record from an interrupted attempt. Unrelated or
    // tombstoned collisions fail before the older content/preferences copy mutates the store.
    for family in families {
      let actual = CollectionExporter.familyBackup(for: family)
      guard expectedFamiliesByID[family.familyIDRaw] == actual else {
        throw SippedV5PackagingAdoptionError.conflictingDestinationRecord("drink family")
      }
    }
    for variant in variants {
      let actual = CollectionExporter.variantBackup(for: variant)
      guard expectedVariantsByID[variant.syncID] == actual else {
        throw SippedV5PackagingAdoptionError.conflictingDestinationRecord("packaging variant")
      }
    }
    for link in links {
      let actual = CollectionExporter.variantLinkBackup(for: link)
      guard expectedLinksByID[link.syncID] == actual else {
        throw SippedV5PackagingAdoptionError.conflictingDestinationRecord("packaging assignment")
      }
    }
  }

  @MainActor
  func preflightReviewedInsert(
    in destination: ModelContainer,
    incomingCanIdentities: [(UUID, String)] = []
  ) throws -> Int {
    guard destination.schema.entitiesByName["DrinkFamily"] != nil else {
      throw SippedV5PackagingAdoptionError.unsupportedDestination
    }
    let context = ModelContext(destination)
    let cans = try context.fetch(FetchDescriptor<Can>())
    do {
      try PackagingVariantBackupValidator.validate(
        payload,
        canIdentities: incomingCanIdentities.isEmpty
          ? cans.map { ($0.syncID, $0.brandIDRaw) }
          : incomingCanIdentities
      )
    } catch {
      throw SippedV5PackagingAdoptionError.invalidGraph(error.localizedDescription)
    }

    let families = try context.fetch(FetchDescriptor<DrinkFamily>())
    let variants = try context.fetch(FetchDescriptor<PackagingVariant>())
    let links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
    let familiesByID = Dictionary(grouping: families, by: \.familyIDRaw)
    let familiesBySyncID = Dictionary(grouping: families, by: \.syncID)
    let variantsByID = Dictionary(grouping: variants, by: \.syncID)
    let linksByID = Dictionary(grouping: links, by: \.syncID)
    var matchingCount = 0

    for record in payload.families {
      if let syncCollisions = familiesBySyncID[record.syncID],
        syncCollisions.contains(where: { $0.familyIDRaw != record.familyIDRaw }) {
        throw SippedV5PackagingAdoptionError.conflictingDestinationRecord("drink family")
      }
      guard let matches = familiesByID[record.familyIDRaw] else { continue }
      guard matches.count == 1,
        CollectionExporter.familyBackup(for: matches[0]) == record
      else {
        throw SippedV5PackagingAdoptionError.conflictingDestinationRecord("drink family")
      }
      matchingCount += 1
    }
    for record in payload.variants {
      guard let matches = variantsByID[record.syncID] else { continue }
      guard matches.count == 1,
        CollectionExporter.variantBackup(for: matches[0]) == record
      else {
        throw SippedV5PackagingAdoptionError.conflictingDestinationRecord("packaging variant")
      }
      matchingCount += 1
    }
    for record in payload.links {
      if links.contains(where: {
        $0.isLinked && $0.canSyncID == record.canSyncID && $0.syncID != record.syncID
      }) {
        throw SippedV5PackagingAdoptionError.conflictingDestinationRecord("packaging assignment")
      }
      guard let matches = linksByID[record.syncID] else { continue }
      guard matches.count == 1,
        CollectionExporter.variantLinkBackup(for: matches[0]) == record
      else {
        throw SippedV5PackagingAdoptionError.conflictingDestinationRecord("packaging assignment")
      }
      matchingCount += 1
    }
    return matchingCount
  }

  @MainActor
  func copy(to destination: ModelContainer) throws {
    try preflightInitialSeed(in: destination)
    try insertMissing(into: destination)
    guard try Self.capture(from: destination) == self else {
      throw SippedV5PackagingAdoptionError.verificationMismatch
    }
  }

  @MainActor
  func copyReviewedInsert(to destination: ModelContainer) throws {
    _ = try preflightReviewedInsert(in: destination)
    try insertMissing(into: destination)
    let expectedCount = payload.families.count + payload.variants.count + payload.links.count
    guard try preflightReviewedInsert(in: destination) == expectedCount else {
      throw SippedV5PackagingAdoptionError.verificationMismatch
    }
  }

  @MainActor
  private func insertMissing(into destination: ModelContainer) throws {
    let context = ModelContext(destination)
    context.autosaveEnabled = false
    do {
      var familyIDs = Set(try context.fetch(FetchDescriptor<DrinkFamily>()).map(\.familyIDRaw))
      var variantIDs = Set(try context.fetch(FetchDescriptor<PackagingVariant>()).map(\.syncID))
      var linkIDs = Set(try context.fetch(FetchDescriptor<PackagingVariantLink>()).map(\.syncID))

      for record in payload.families where familyIDs.insert(record.familyIDRaw).inserted {
        context.insert(DrinkFamily(
          syncID: record.syncID,
          familyIDRaw: record.familyIDRaw,
          brandIDRaw: record.brandIDRaw,
          catalogueDrinkIDRaw: record.catalogueDrinkIDRaw,
          displayName: record.displayName,
          sharedProfileIsSet: record.sharedProfileIsSet ?? false,
          sharedAliases: record.sharedAliases,
          sharedRating: record.sharedRating ?? 0,
          sharedTasteRating: record.sharedTasteRating,
          sharedFlavourTagSyncIDRaws: record.sharedFlavourTagSyncIDRaws,
          sharedStory: record.sharedStoryIsSet == true ? (record.sharedStory ?? "") : nil,
          isArchived: record.isArchived,
          isTombstoned: record.isDeleted,
          createdAt: record.createdAt,
          updatedAt: record.updatedAt,
          revision: record.revision
        ))
      }
      for record in payload.variants where variantIDs.insert(record.syncID).inserted {
        context.insert(PackagingVariant(
          syncID: record.syncID,
          familyIDRaw: record.familyIDRaw,
          brandIDRaw: record.brandIDRaw,
          displayLabel: record.displayLabel,
          releaseYear: record.releaseYear,
          periodLabel: record.periodLabel,
          market: record.market,
          distinguishingNote: record.distinguishingNote,
          logicalOrder: record.logicalOrder,
          isArchived: record.isArchived,
          isTombstoned: record.isDeleted,
          createdAt: record.createdAt,
          updatedAt: record.updatedAt,
          revision: record.revision
        ))
      }
      for record in payload.links where linkIDs.insert(record.syncID).inserted {
        context.insert(PackagingVariantLink(
          syncID: record.syncID,
          canSyncID: record.canSyncID,
          variantID: record.variantID,
          familyIDRaw: record.familyIDRaw,
          brandIDRaw: record.brandIDRaw,
          isLinked: record.isLinked,
          requiresResolution: record.requiresResolution,
          createdAt: record.createdAt,
          updatedAt: record.updatedAt,
          revision: record.revision
        ))
      }
      try context.saveWithRollback()
    } catch {
      context.rollback()
      throw error
    }
  }
}

nonisolated enum SippedV5PackagingAdoptionError: LocalizedError, Equatable {
  case sourceHasPendingChanges
  case unsupportedDestination
  case invalidGraph(String)
  case conflictingDestinationRecord(String)
  case verificationMismatch

  var errorDescription: String? {
    switch self {
    case .sourceHasPendingChanges:
      "The V5 packaging source has unsaved changes and cannot be copied safely."
    case .unsupportedDestination:
      "The iCloud destination does not support packaging variants."
    case .invalidGraph(let detail):
      "The V5 packaging graph is incomplete. \(detail)"
    case .conflictingDestinationRecord(let entity):
      "The iCloud destination already contains different \(entity) data."
    case .verificationMismatch:
      "The iCloud packaging copy does not match the preserved local graph."
    }
  }
}
