import Foundation
import SwiftData

// Reconciliation is deliberately disabled while a CloudKit relationship graph may still be
// hydrating. Callers request the destructive pass only for a complete cache or after a successful
// managed import; they cannot infer completion merely from a temporary nil relation.
nonisolated enum SippedV4ReconciliationScope: Sendable {
  case hydrating
  case completeGraph
}

nonisolated struct SippedV4ReconciliationReport: Equatable, Sendable {
  var mergedCans = 0
  var hydratedPhotoAssets = 0
  var mergedTags = 0
  var mergedExpeditionPacks = 0
  var mergedExpeditionItems = 0
  var mergedAssociations = 0
  var mergedPortableBrandPreferences = 0
  var mergedPortableAppPreferences = 0
  var mergedFridgeLayouts = 0
  var correctedActivePacks = 0
  var repairedAssociations = 0
  var unresolvedAssociations = 0

  var totalChanges: Int {
    mergedCans
      + hydratedPhotoAssets
      + mergedTags
      + mergedExpeditionPacks
      + mergedExpeditionItems
      + mergedAssociations
      + mergedPortableBrandPreferences
      + mergedPortableAppPreferences
      + mergedFridgeLayouts
      + correctedActivePacks
      + repairedAssociations
      + unresolvedAssociations
  }
}

// SwiftData uniqueness constraints are not compatible with CloudKit. This reconciler applies the
// documented logical keys after hydration and always chooses the same winner on every device.
@MainActor
enum SippedV4Reconciler {
  static func reconcile(
    in container: ModelContainer,
    scope: SippedV4ReconciliationScope
  ) throws -> SippedV4ReconciliationReport {
    guard scope == .completeGraph else { return SippedV4ReconciliationReport() }

    // Reconciliation owns an isolated transaction. It cannot save or roll back an editor's
    // unrelated pending mutations even if the caller invokes it while a sheet is open.
    let context = ModelContext(container)
    let previousAutosaveEnabled = context.autosaveEnabled
    context.autosaveEnabled = false
    defer {
      // Restore the isolated context's setting even when validation or save throws.
      context.autosaveEnabled = previousAutosaveEnabled
    }
    var report = SippedV4ReconciliationReport()

    let cans = try context.fetch(FetchDescriptor<SippedSchemaV4.Can>())
    let tags = try context.fetch(FetchDescriptor<SippedSchemaV4.Tag>())
    let packs = try context.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionPack>())
    let items = try context.fetch(FetchDescriptor<SippedSchemaV4.ExpeditionItem>())
    let associations = try context.fetch(
      FetchDescriptor<SippedSchemaV4.GlobalDrinkAssociation>()
    )
    let preferences = try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    )
    let appPreferences = try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableAppPreference>()
    )
    let layouts = try context.fetch(FetchDescriptor<SippedSchemaV4.FridgeLayout>())

    let reconciledCans = reconcileCans(
      cans,
      associations: associations,
      in: context,
      report: &report
    )
    reconcileTags(tags, cans: reconciledCans, in: context, report: &report)
    let reconciledPacks = reconcilePacks(packs, items: items, in: context, report: &report)
    reconcileActivePacks(reconciledPacks, report: &report)
    reconcileItems(items, in: context, report: &report)
    reconcileAssociations(
      associations,
      cans: reconciledCans,
      in: context,
      report: &report
    )
    reconcilePortableBrandPreferences(preferences, in: context, report: &report)
    reconcilePortableAppPreferences(appPreferences, in: context, report: &report)
    reconcileFridgeLayouts(layouts, in: context, report: &report)

    if context.hasChanges {
      try context.saveWithRollback()
    }
    return report
  }

  private static func reconcileCans(
    _ cans: [SippedSchemaV4.Can],
    associations: [SippedSchemaV4.GlobalDrinkAssociation],
    in context: ModelContext,
    report: inout SippedV4ReconciliationReport
  ) -> [SippedSchemaV4.Can] {
    var remaining = cans
    for group in Dictionary(grouping: remaining, by: \.syncID).values where group.count > 1 {
      let hydratedPayloads = Set(group.compactMap(\.photoData))
      if !hydratedPayloads.isEmpty {
        // A single payload plus one revision is the managed-asset partial-hydration shape:
        // metadata may exist in one row while another already has the external bytes. A different
        // revision means a real replacement/removal conflict and two payloads mean corrupt or
        // divergent edits, so both cases remain separate for later evidence.
        guard hydratedPayloads.count == 1 else { continue }
        guard Set(group.map(\.photoRevision)).count == 1 else { continue }
      }
      guard
        let winner = rankedWinner(
          group,
          revision: \.revision,
          updatedAt: \.updatedAt,
          createdAt: \.createdAt,
          syncID: \.syncID,
          completeness: canCompleteness,
          payloadKey: canPayloadKey
        )
      else { continue }

      if winner.photoData == nil, let hydratedPhoto = hydratedPayloads.first {
        // Copy the canonical payload before deleting its temporary hydrated peer. The shared
        // revision proves this is completion of the same edit rather than resurrection after a
        // newer removal.
        winner.photoData = hydratedPhoto
        report.hydratedPhotoAssets += 1
      }
      for loser in group where loser !== winner {
        for association in associations where association.targetCanRecord === loser {
          association.targetCanRecord = winner
          association.targetCanSyncID = winner.syncID
        }
        context.delete(loser)
        report.mergedCans += 1
      }
      let loserIDs = Set(group.filter { $0 !== winner }.map(\.persistentModelID))
      remaining.removeAll { loserIDs.contains($0.persistentModelID) }
    }
    return remaining
  }

  private static func reconcileTags(
    _ tags: [SippedSchemaV4.Tag],
    cans: [SippedSchemaV4.Can],
    in context: ModelContext,
    report: inout SippedV4ReconciliationReport
  ) {
    let groups = Dictionary(grouping: tags) { tag in
      let hasCompleteKey =
        !SippedV4IdentityCanonicalizer.trimmed(tag.kindRaw).isEmpty
        && !SippedV4IdentityCanonicalizer.trimmed(tag.name).isEmpty
      return hasCompleteKey
        ? "logical|\(tag.reconciliationKey)"
        : "sync|\(stableUUID(tag.syncID))"
    }
    for group in groups.values where group.count > 1 {
      guard
        let winner = rankedWinner(
          group,
          revision: \.revision,
          updatedAt: \.updatedAt,
          createdAt: \.createdAt,
          syncID: \.syncID,
          completeness: tagCompleteness,
          payloadKey: tagPayloadKey
        )
      else { continue }
      for loser in group where loser !== winner {
        // Rewire every relationship role independently. A malformed record may occur in more than
        // one role, and retaining all links is safer than inferring one role from its scalar kind.
        for can in cans {
          can.flavourTagRecords = replacing(
            loser,
            with: winner,
            in: can.flavourTagRecords
          )
          can.editionTagRecords = replacing(
            loser,
            with: winner,
            in: can.editionTagRecords
          )
          can.specialTagRecords = replacing(
            loser,
            with: winner,
            in: can.specialTagRecords
          )
        }
        context.delete(loser)
        report.mergedTags += 1
      }
    }
  }

  private static func reconcilePacks(
    _ packs: [SippedSchemaV4.ExpeditionPack],
    items: [SippedSchemaV4.ExpeditionItem],
    in context: ModelContext,
    report: inout SippedV4ReconciliationReport
  ) -> [SippedSchemaV4.ExpeditionPack] {
    var remaining = packs
    for group in Dictionary(grouping: remaining, by: \.syncID).values where group.count > 1 {
      let ownerStates = Set(group.map(\.brandIDRaw))
      var provenSourceStates: Set<String> = []
      var hasInvalidIdentityEvidence = false
      for pack in group {
        let relatedItems = items.filter { $0.packRecord === pack }
        let sources = relatedItems.compactMap {
          expeditionSourceBrandIDRaw(from: $0.globalDrinkKey)
        }
        let sourceSet = Set(sources)
        if relatedItems.contains(where: { $0.brandIDRaw != pack.brandIDRaw })
          || sources.count != relatedItems.count
          || sourceSet.count > 1
        {
          hasInvalidIdentityEvidence = true
        }
        provenSourceStates.formUnion(sourceSet)
      }
      // Stable pack IDs cannot authorise an owner or provenance change. Preserve every candidate
      // when CloudKit delivers contradictory identity evidence instead of ranking one claim away or
      // rewiring its items into a mixed-source pack.
      guard ownerStates.count <= 1,
        provenSourceStates.count <= 1,
        !hasInvalidIdentityEvidence
      else { continue }
      guard
        let winner = rankedWinner(
          group,
          revision: \.revision,
          updatedAt: \.updatedAt,
          createdAt: \.createdAt,
          syncID: \.syncID,
          completeness: packCompleteness,
          payloadKey: packPayloadKey
        )
      else { continue }
      for loser in group where loser !== winner {
        for item in items where item.packRecord === loser {
          item.packRecord = winner
        }
        context.delete(loser)
        report.mergedExpeditionPacks += 1
      }
      let loserIDs = Set(group.filter { $0 !== winner }.map(\.persistentModelID))
      remaining.removeAll { loserIDs.contains($0.persistentModelID) }
    }
    return remaining
  }

  private static func reconcileItems(
    _ items: [SippedSchemaV4.ExpeditionItem],
    in context: ModelContext,
    report: inout SippedV4ReconciliationReport
  ) {
    var remaining = items
    for group in Dictionary(grouping: remaining, by: \.syncID).values where group.count > 1 {
      let relatedPackStates = Set(group.map { $0.packRecord?.syncID })
      // A nil parent can be an intentional clear, not a missing value. Any relationship-state
      // disagreement remains unresolved rather than reattaching an older parent.
      guard relatedPackStates.count <= 1 else { continue }
      guard
        let winner = rankedWinner(
          group,
          revision: \.revision,
          updatedAt: \.updatedAt,
          createdAt: \.createdAt,
          syncID: \.syncID,
          completeness: itemCompleteness,
          payloadKey: itemPayloadKey
        )
      else { continue }
      for loser in group where loser !== winner {
        context.delete(loser)
        report.mergedExpeditionItems += 1
      }
      let loserIDs = Set(group.filter { $0 !== winner }.map(\.persistentModelID))
      remaining.removeAll { loserIDs.contains($0.persistentModelID) }
    }

    // itemID is meaningful only inside a hydrated pack. Orphans remain separate until their
    // relationship arrives, even when their human-readable fields happen to match.
    let relatedItems = remaining.filter {
      $0.packRecord != nil
        && !SippedV4IdentityCanonicalizer.trimmed($0.itemID).isEmpty
    }
    for group in Dictionary(grouping: relatedItems, by: \.reconciliationKey).values
    where group.count > 1 {
      let parentRecords = Set(group.compactMap { $0.packRecord?.persistentModelID })
      // Two preserved parent candidates can intentionally share one sync ID after an owner/source
      // conflict. Their children must remain attached to each candidate for explicit repair.
      guard parentRecords.count <= 1 else { continue }
      let globalDrinkKeys = Set(
        group.map { SippedV4IdentityCanonicalizer.trimmed($0.globalDrinkKey) }
      )
      // The item key alone cannot resolve contradictory drink links or an incomplete empty link.
      // Preserve every candidate for explicit repair rather than silently retargeting it.
      guard globalDrinkKeys.count == 1, globalDrinkKeys.first?.isEmpty == false else { continue }
      guard
        let winner = rankedWinner(
          group,
          revision: \.revision,
          updatedAt: \.updatedAt,
          createdAt: \.createdAt,
          syncID: \.syncID,
          completeness: itemCompleteness,
          payloadKey: itemPayloadKey
        )
      else { continue }
      for loser in group where loser !== winner {
        context.delete(loser)
        report.mergedExpeditionItems += 1
      }
    }
  }

  private static func reconcileActivePacks(
    _ packs: [SippedSchemaV4.ExpeditionPack],
    report: inout SippedV4ReconciliationReport
  ) {
    let activePacks = packs.filter {
      $0.isActive
        && !SippedV4IdentityCanonicalizer.trimmed($0.brandIDRaw ?? "").isEmpty
    }
    for group in Dictionary(grouping: activePacks, by: \.activeSelectionKey).values
    where group.count > 1 {
      // Active-pack selection is a product rule, not record conflict ranking: the latest import
      // wins, with immutable sync identity as the locale-independent tie-breaker.
      let winner = group.sorted {
        if $0.importedAt != $1.importedAt { return $0.importedAt > $1.importedAt }
        return stableUUID($0.syncID) < stableUUID($1.syncID)
      }[0]
      let tiedWinners = group.filter {
        $0.importedAt == winner.importedAt && $0.syncID == winner.syncID
      }
      if tiedWinners.count > 1 {
        // Managed SwiftData exposes no cross-device physical-record ID. Deactivating every
        // candidate in this brand is the only fetch-order-independent repair; retaining an older
        // active loser could otherwise leave another multi-active group after this pass.
        for candidate in group where candidate.isActive {
          candidate.isActive = false
          report.correctedActivePacks += 1
        }
        continue
      }
      for loser in group where loser !== winner && loser.isActive {
        loser.isActive = false
        report.correctedActivePacks += 1
      }
    }
  }

  private static func reconcileAssociations(
    _ associations: [SippedSchemaV4.GlobalDrinkAssociation],
    cans: [SippedSchemaV4.Can],
    in context: ModelContext,
    report: inout SippedV4ReconciliationReport
  ) {
    let cansBySyncID = Dictionary(grouping: cans, by: \.syncID).compactMapValues { group in
      group.count == 1 ? group[0] : unambiguousCanWinner(group)
    }

    let groups = Dictionary(grouping: associations) { association in
      let key = association.reconciliationKey
      return key.isEmpty
        ? "sync|\(stableUUID(association.syncID))"
        : "logical|\(key)"
    }
    for group in groups.values {
      let targetStates = group.map { association in
        Set(
          // Scalar identity and hydrated relationship are independent evidence. A malformed row
          // can contradict itself, so never let nil-coalescing hide the relationship candidate.
          [association.targetCanSyncID, association.targetCanRecord?.syncID].compactMap { $0 }
        )
      }
      let distinctTargetStates = Set(targetStates)
      let backupIDStates = Set(group.map(\.targetDrinkBackupID))
      let ownerStates = Set(group.map(\.brandIDRaw))

      if ownerStates.count > 1
        || distinctTargetStates.count > 1
        || targetStates.contains(where: { $0.count > 1 })
        || backupIDStates.count > 1
      {
        // Competing owners or targets cannot be collapsed into one row without losing the
        // candidate that explicit repair must show. Absence is also a state because it may be a
        // newer clear. Keep every row and all identity evidence, marking each unresolved.
        for association in group where !association.requiresResolution {
          association.requiresResolution = true
          report.unresolvedAssociations += 1
        }
        continue
      }

      guard
        let winner = rankedWinner(
          group,
          revision: \.revision,
          updatedAt: \.updatedAt,
          createdAt: \.createdAt,
          syncID: \.syncID,
          completeness: associationCompleteness,
          payloadKey: associationPayloadKey
        )
      else { continue }

      if let targetSyncID = targetStates.first?.first {
        let resolvedCan = cansBySyncID[targetSyncID]
        var didRepair = false
        if winner.targetCanSyncID != targetSyncID {
          winner.targetCanSyncID = targetSyncID
          didRepair = true
        }
        if winner.targetCanRecord?.syncID != resolvedCan?.syncID {
          winner.targetCanRecord = resolvedCan
          didRepair = true
        }
        // A hydrated target is not usable evidence when its local owner disagrees with the saved
        // link owner. Keep the relationship for repair, but never publish it as a resolved link.
        let shouldRequireResolution = resolvedCan == nil
          || winner.brandIDRaw == nil
          || winner.brandIDRaw != resolvedCan?.brandIDRaw
        if winner.requiresResolution != shouldRequireResolution {
          winner.requiresResolution = shouldRequireResolution
          if shouldRequireResolution { report.unresolvedAssociations += 1 }
          didRepair = true
        }
        if didRepair { report.repairedAssociations += 1 }
      } else if winner.targetDrinkBackupID != nil && !winner.requiresResolution {
        // A legacy backup ID without a stable V4 target remains evidence, not a merge instruction.
        winner.requiresResolution = true
        report.unresolvedAssociations += 1
      }

      for loser in group where loser !== winner {
        context.delete(loser)
        report.mergedAssociations += 1
      }
    }
  }

  private static func reconcilePortableBrandPreferences(
    _ preferences: [SippedSchemaV4.PortableBrandPreference],
    in context: ModelContext,
    report: inout SippedV4ReconciliationReport
  ) {
    let groups = Dictionary(grouping: preferences) { preference in
      let key = preference.reconciliationKey
      return key.isEmpty
        ? "sync|\(stableUUID(preference.syncID))"
        : "logical|\(key)"
    }
    for group in groups.values
    where group.count > 1 {
      guard
        let winner = rankedWinner(
          group,
          revision: \.revision,
          updatedAt: \.updatedAt,
          createdAt: \.createdAt,
          syncID: \.syncID,
          completeness: preferenceCompleteness,
          payloadKey: preferencePayloadKey
        )
      else { continue }
      for loser in group where loser !== winner {
        context.delete(loser)
        report.mergedPortableBrandPreferences += 1
      }
    }
  }

  private static func reconcileFridgeLayouts(
    _ layouts: [SippedSchemaV4.FridgeLayout],
    in context: ModelContext,
    report: inout SippedV4ReconciliationReport
  ) {
    let groups = Dictionary(grouping: layouts) { layout in
      let key = layout.reconciliationKey
      return key.isEmpty
        ? "sync|\(stableUUID(layout.syncID))"
        : "logical|\(key)"
    }
    for group in groups.values
    where group.count > 1 {
      let validLayouts = group.filter(isValidLayout)
      // An incomplete or corrupt payload cannot displace the last valid complete layout. When no
      // valid candidate exists, retain all rows for recovery rather than deleting evidence.
      guard !validLayouts.isEmpty else { continue }
      guard
        let winner = rankedWinner(
          validLayouts,
          revision: \.revision,
          updatedAt: \.updatedAt,
          createdAt: \.createdAt,
          syncID: \.syncID,
          completeness: layoutCompleteness,
          payloadKey: layoutPayloadKey
        )
      else { continue }
      // Invalid or absent payloads may still be hydrating, so only collapse other candidates that
      // have independently passed full document validation.
      for loser in validLayouts where loser !== winner {
        context.delete(loser)
        report.mergedFridgeLayouts += 1
      }
    }
  }

  private static func reconcilePortableAppPreferences(
    _ preferences: [SippedSchemaV4.PortableAppPreference],
    in context: ModelContext,
    report: inout SippedV4ReconciliationReport
  ) {
    let groups = Dictionary(grouping: preferences) { preference in
      let key = preference.reconciliationKey
      return key.isEmpty
        ? "sync|\(stableUUID(preference.syncID))"
        : "logical|\(key)"
    }
    for group in groups.values where group.count > 1 {
      let validPreferences = group.filter(isValidAppPreference)
      // Nil, malformed and future-version payloads may be delayed or need a newer app. Keep them
      // available instead of letting a locally decodable record erase their recovery evidence.
      guard !validPreferences.isEmpty else { continue }
      guard
        let winner = rankedWinner(
          validPreferences,
          revision: \.revision,
          updatedAt: \.updatedAt,
          createdAt: \.createdAt,
          syncID: \.syncID,
          completeness: appPreferenceCompleteness,
          payloadKey: appPreferencePayloadKey
        )
      else { continue }
      for loser in validPreferences where loser !== winner {
        context.delete(loser)
        report.mergedPortableAppPreferences += 1
      }
    }
  }

  private static func unambiguousCanWinner(
    _ cans: [SippedSchemaV4.Can]
  ) -> SippedSchemaV4.Can? {
    let ranked = cans.sorted { lhs, rhs in
      if lhs.revision != rhs.revision { return lhs.revision > rhs.revision }
      if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
      if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
      return false
    }
    guard let winner = ranked.first else { return nil }
    guard ranked.count > 1 else { return winner }
    let runnerUp = ranked[1]
    guard
      winner.revision != runnerUp.revision
        || winner.updatedAt != runnerUp.updatedAt
        || winner.createdAt != runnerUp.createdAt
    else {
      return nil
    }
    return winner
  }

  private static func rankedWinner<Model: PersistentModel>(
    _ models: [Model],
    revision: KeyPath<Model, Int64>,
    updatedAt: KeyPath<Model, Date>,
    createdAt: KeyPath<Model, Date>,
    syncID: KeyPath<Model, UUID>,
    completeness: (Model) -> Int,
    payloadKey: (Model) -> String
  ) -> Model? {
    let ranked = models.sorted { lhs, rhs in
      if lhs[keyPath: revision] != rhs[keyPath: revision] {
        return lhs[keyPath: revision] > rhs[keyPath: revision]
      }
      if lhs[keyPath: updatedAt] != rhs[keyPath: updatedAt] {
        return lhs[keyPath: updatedAt] > rhs[keyPath: updatedAt]
      }
      if lhs[keyPath: createdAt] != rhs[keyPath: createdAt] {
        return lhs[keyPath: createdAt] < rhs[keyPath: createdAt]
      }
      if completeness(lhs) != completeness(rhs) {
        return completeness(lhs) > completeness(rhs)
      }
      let lhsSyncID = stableUUID(lhs[keyPath: syncID])
      let rhsSyncID = stableUUID(rhs[keyPath: syncID])
      if lhsSyncID != rhsSyncID { return lhsSyncID < rhsSyncID }
      return payloadKey(lhs) < payloadKey(rhs)
    }
    guard let winner = ranked.first else { return nil }
    guard ranked.count > 1 else { return winner }
    let runnerUp = ranked[1]
    // If every stable comparison value ties, managed SwiftData offers no cross-device physical
    // identifier with which to choose. Returning nil preserves both rows instead of relying on
    // fetch order and risking that different devices delete opposite CloudKit records.
    guard
      winner[keyPath: revision] != runnerUp[keyPath: revision]
        || winner[keyPath: updatedAt] != runnerUp[keyPath: updatedAt]
        || winner[keyPath: createdAt] != runnerUp[keyPath: createdAt]
        || completeness(winner) != completeness(runnerUp)
        || winner[keyPath: syncID] != runnerUp[keyPath: syncID]
        || payloadKey(winner) != payloadKey(runnerUp)
    else {
      return nil
    }
    return winner
  }

  private static func replacing(
    _ loser: SippedSchemaV4.Tag,
    with winner: SippedSchemaV4.Tag,
    in tags: [SippedSchemaV4.Tag]?
  ) -> [SippedSchemaV4.Tag]? {
    guard let tags else { return nil }
    var result: [SippedSchemaV4.Tag] = []
    var seen: Set<PersistentIdentifier> = []
    for tag in tags {
      let replacement = tag === loser ? winner : tag
      if seen.insert(replacement.persistentModelID).inserted {
        result.append(replacement)
      }
    }
    return result
  }

  private static func stableUUID(_ value: UUID) -> String {
    value.uuidString.lowercased()
  }

  private static func isValidLayout(_ layout: SippedSchemaV4.FridgeLayout) -> Bool {
    // nil is reserved for an absent/partially hydrated payload. An intentionally empty layout is
    // encoded as "[]" and therefore remains distinguishable and valid.
    guard layout.placementsData != nil else { return false }
    do {
      return try layout.decodedDocument() != nil
    } catch {
      return false
    }
  }

  private static func isValidAppPreference(
    _ preference: SippedSchemaV4.PortableAppPreference
  ) -> Bool {
    guard preference.valueData != nil else { return false }
    do {
      return try preference.decodedValue() != nil
    } catch {
      return false
    }
  }

  // Payload keys provide the final deterministic ordering for concurrent logical duplicates
  // without consulting the device-local PersistentIdentifier.
  private static func tagCompleteness(_ tag: SippedSchemaV4.Tag) -> Int {
    presentCount([
      tag.caffeineMilligrams != nil,
      tag.taurineMilligrams != nil,
      tag.sugarGrams != nil,
      tag.completionTotal != nil,
    ])
  }

  private static func canCompleteness(_ can: SippedSchemaV4.Can) -> Int {
    presentCount([
      can.catalogueDrinkIDRaw != nil,
      can.aliases != nil,
      can.manuallyStoredBarcodes != nil,
      can.photoData != nil,
      can.dateBought != nil,
      can.dateDrank != nil,
      can.flavourTagRecords != nil,
      can.editionTagRecords != nil,
      can.specialTagRecords != nil,
    ])
  }

  private static func packCompleteness(_ pack: SippedSchemaV4.ExpeditionPack) -> Int {
    presentCount([
      pack.brandIDRaw != nil,
      pack.countryOrRegion != nil,
      pack.customIcon != nil,
      pack.itemRecords != nil,
    ])
  }

  private static func itemCompleteness(_ item: SippedSchemaV4.ExpeditionItem) -> Int {
    presentCount([
      item.brandIDRaw != nil,
      item.aliasValues != nil,
      item.bestStoreValues != nil,
      item.packRecord != nil,
    ])
  }

  private static func associationCompleteness(
    _ association: SippedSchemaV4.GlobalDrinkAssociation
  ) -> Int {
    presentCount([
      association.brandIDRaw != nil,
      association.targetDrinkBackupID != nil,
      association.targetCanSyncID != nil,
      association.targetCanRecord != nil,
    ])
  }

  private static func preferenceCompleteness(
    _ preference: SippedSchemaV4.PortableBrandPreference
  ) -> Int {
    presentCount([
      preference.selectedThemeRawID != nil,
      preference.selectedCanDesignRawID != nil,
      preference.selectedCanDesignSecondaryColourRawID != nil,
      preference.showsCanTexture != nil,
      preference.showsStories != nil,
      preference.displayName != nil,
      preference.colourHex != nil,
      preference.symbolName != nil,
      preference.customEmoji != nil,
      preference.brandDescription != nil,
      preference.defaultShelfStyleRaw != nil,
    ])
  }

  private static func layoutCompleteness(_ layout: SippedSchemaV4.FridgeLayout) -> Int {
    layout.placementsData == nil ? 0 : 1
  }

  private static func appPreferenceCompleteness(
    _ preference: SippedSchemaV4.PortableAppPreference
  ) -> Int {
    preference.valueData == nil ? 0 : 1
  }

  private static func presentCount(_ values: [Bool]) -> Int {
    values.filter { $0 }.count
  }

  private static func tagPayloadKey(_ tag: SippedSchemaV4.Tag) -> String {
    stablePayload([
      tag.name,
      tag.kindRaw,
      stableOptionalString(tag.brandIDRaw),
      stableOptionalInt(tag.caffeineMilligrams),
      stableOptionalInt(tag.taurineMilligrams),
      stableOptionalInt(tag.sugarGrams),
      stableOptionalInt(tag.completionTotal),
      stableUUIDs(tag.flavourCanRecords?.map(\.syncID)),
      stableUUIDs(tag.editionCanRecords?.map(\.syncID)),
      stableUUIDs(tag.specialCanRecords?.map(\.syncID)),
    ])
  }

  private static func canPayloadKey(_ can: SippedSchemaV4.Can) -> String {
    stablePayload([
      stableUUID(can.backupID),
      can.name,
      can.brandIDRaw,
      stableOptionalString(can.catalogueDrinkIDRaw),
      stableOptionalStrings(can.aliases),
      stableOptionalStrings(can.manuallyStoredBarcodes),
      can.statusRaw,
      can.notes,
      can.story,
      stableBool(can.hasStory),
      stableBool(can.hasTexture),
      stableDouble(can.rating),
      stableOptionalDouble(can.tasteRating),
      stableOptionalDouble(can.canDesignRating),
      stableOptionalDouble(can.chaosRating),
      stableOptionalDouble(can.emotionalAttachmentRating),
      stableUUID(can.photoRevision),
      stableDate(can.dateAdded),
      stableOptionalDate(can.dateBought),
      stableOptionalDate(can.dateDrank),
      stableOptionalDouble(can.customPrice),
      stableOptionalInt(can.customCaffeineMilligrams),
      stableOptionalInt(can.customTaurineMilligrams),
      stableOptionalInt(can.customSugarGrams),
      stableOptionalInt(can.customSizeMilliliters),
      stableBool(can.isFavourite),
      stableOptionalStrings(can.shelfNames),
      stableOptionalStrings(can.contextTags),
      stableOptionalString(can.occasionTagRaw),
      stableOptionalString(can.moodTagRaw),
      stableOptionalStrings(can.occasionTags),
      stableOptionalStrings(can.moodTags),
      stableOptionalString(can.temperatureRaw),
      stableOptionalString(can.sizeRaw),
      stableOptionalString(can.buyAgainRaw),
      stableUUIDs(can.flavourTagRecords?.map(\.syncID)),
      stableUUIDs(can.editionTagRecords?.map(\.syncID)),
      stableUUIDs(can.specialTagRecords?.map(\.syncID)),
    ])
  }

  private static func packPayloadKey(_ pack: SippedSchemaV4.ExpeditionPack) -> String {
    stablePayload([
      pack.packID,
      stableOptionalString(pack.brandIDRaw),
      pack.packTypeRaw,
      pack.title,
      stableOptionalString(pack.countryOrRegion),
      stableDate(pack.lastUpdated),
      pack.sourceNotes,
      stableOptionalString(pack.customIcon),
      stableDate(pack.importedAt),
      stableBool(pack.isActive),
    ])
  }

  private static func itemPayloadKey(_ item: SippedSchemaV4.ExpeditionItem) -> String {
    stablePayload([
      item.itemID,
      item.globalDrinkKey,
      stableOptionalString(item.brandIDRaw),
      item.canonicalName,
      item.brand,
      stableOptionalStrings(item.aliasValues),
      item.availability,
      item.rarity,
      String(item.priority),
      stableOptionalStrings(item.bestStoreValues),
      item.itemNotes,
      String(item.originalOrder),
      stableOptionalUUID(item.packRecord?.syncID),
    ])
  }

  private static func expeditionSourceBrandIDRaw(from globalDrinkKey: String) -> String? {
    guard let source = LegacyBrandCompatibility.structurallyEncodedBrandID(
      fromGlobalDrinkKey: SippedV4IdentityCanonicalizer.trimmed(globalDrinkKey)
    ) else { return nil }
    // The original Monster namespace is the sole structural source alias retained by V4.
    return source.rawValue == "monster" ? BrandID.monsterEnergy.rawValue : source.rawValue
  }

  private static func associationPayloadKey(
    _ association: SippedSchemaV4.GlobalDrinkAssociation
  ) -> String {
    stablePayload([
      association.globalDrinkKey,
      stableOptionalString(association.brandIDRaw),
      stableOptionalUUID(association.targetDrinkBackupID),
      stableOptionalUUID(association.targetCanSyncID),
      association.lastKnownDrinkName,
      association.sourceRaw,
    ])
  }

  private static func preferencePayloadKey(
    _ preference: SippedSchemaV4.PortableBrandPreference
  ) -> String {
    stablePayload([
      preference.brandIDRaw,
      stableBool(preference.isEnabled),
      stableBool(preference.isVisibleInFridge),
      String(preference.logicalOrder),
      stableOptionalString(preference.selectedThemeRawID),
      stableOptionalString(preference.selectedCanDesignRawID),
      stableOptionalString(preference.selectedCanDesignSecondaryColourRawID),
      stableOptionalBool(preference.showsCanTexture),
      stableOptionalBool(preference.showsStories),
      stableOptionalString(preference.displayName),
      stableOptionalString(preference.colourHex),
      stableOptionalString(preference.symbolName),
      stableOptionalString(preference.customEmoji),
      stableOptionalString(preference.brandDescription),
      stableOptionalString(preference.defaultShelfStyleRaw),
    ])
  }

  private static func layoutPayloadKey(_ layout: SippedSchemaV4.FridgeLayout) -> String {
    stablePayload([
      layout.roleRaw,
      String(layout.formatVersion),
      String(layout.layoutVersion),
      stableOptionalData(layout.placementsData),
    ])
  }

  private static func appPreferencePayloadKey(
    _ preference: SippedSchemaV4.PortableAppPreference
  ) -> String {
    stablePayload([
      preference.keyRaw,
      stableOptionalData(preference.valueData),
    ])
  }

  // Length prefixes make this encoding injective even when a user-controlled component contains
  // punctuation that resembles a separator.
  private static func stablePayload(_ components: [String]) -> String {
    components.map { component in
      "\(component.utf8.count)#\(component)"
    }.joined()
  }

  private static func stableBool(_ value: Bool) -> String {
    value ? "1" : "0"
  }

  private static func stableOptionalBool(_ value: Bool?) -> String {
    value.map { "1\(stableBool($0))" } ?? "0"
  }

  private static func stableDouble(_ value: Double) -> String {
    String(value.bitPattern)
  }

  private static func stableOptionalInt(_ value: Int?) -> String {
    value.map { "1\($0)" } ?? "0"
  }

  private static func stableOptionalDouble(_ value: Double?) -> String {
    value.map { "1\(stableDouble($0))" } ?? "0"
  }

  private static func stableDate(_ value: Date) -> String {
    stableDouble(value.timeIntervalSinceReferenceDate)
  }

  private static func stableOptionalDate(_ value: Date?) -> String {
    value.map { "1\(stableDate($0))" } ?? "0"
  }

  private static func stableOptionalString(_ value: String?) -> String {
    value.map { "1\(stablePayload([$0]))" } ?? "0"
  }

  private static func stableOptionalStrings(_ value: [String]?) -> String {
    value.map { "1\(stablePayload($0))" } ?? "0"
  }

  private static func stableOptionalUUID(_ value: UUID?) -> String {
    value.map { "1\(stableUUID($0))" } ?? "0"
  }

  private static func stableUUIDs(_ value: [UUID]?) -> String {
    value.map { values in
      "1\(stablePayload(values.map(stableUUID).sorted()))"
    } ?? "0"
  }

  private static func stableOptionalData(_ value: Data?) -> String {
    value.map { "1\($0.base64EncodedString())" } ?? "0"
  }
}
