import Foundation
import SwiftData

@MainActor
enum ExpeditionStore {
    private struct StoredBrandMapping {
        let sourceBrandID: BrandID
        let ownerBrandID: BrandID
    }

    private struct BrandAssignmentIndex {
        var sourceToOwner: [BrandID: BrandID] = [:]
        var ownerToSource: [BrandID: BrandID] = [:]
    }

    private struct AssociationKey: Hashable {
        let ownerBrandIDRaw: String
        let globalDrinkKey: String
    }

    private struct AssociationTargetIdentity: Equatable {
        let targetCanSyncID: UUID?
        let targetDrinkBackupID: UUID?
        let targetCanRelationshipSyncID: UUID?
        let targetCanRelationshipBackupID: UUID?
        let requiresResolution: Bool
        let source: GlobalDrinkAssociationSource
        let lastKnownDrinkName: String
    }

    // Resolution is deliberately read-only: preview code can validate a proposed source/owner
    // pairing without changing persistence or trusting an editable display name.
    static func resolveBrandAssignment(
        for analysis: ExpeditionImportAnalysis,
        ownerBrandID: BrandID,
        packs: [ExpeditionPack],
        associations: [GlobalDrinkAssociation]
    ) throws -> ExpeditionBrandAssignment {
        guard let sourceBrandID = analysis.sourceBrandID else {
            throw ExpeditionStoreError.unresolvedPackSource
        }
        let index = try brandAssignmentIndex(
            packs: packs,
            associations: associations,
            allowsLegacyMonsterOwnerCompatibility: true
        )

        if let existingOwner = index.sourceToOwner[sourceBrandID], existingOwner != ownerBrandID {
            throw ExpeditionStoreError.sourceAlreadyAssigned(
                source: sourceBrandID,
                owner: existingOwner
            )
        }
        if let existingSource = index.ownerToSource[ownerBrandID], existingSource != sourceBrandID {
            throw ExpeditionStoreError.ownerAlreadyAssigned(
                owner: ownerBrandID,
                source: existingSource
            )
        }

        let alreadyAssigned = index.sourceToOwner[sourceBrandID] == ownerBrandID
        return ExpeditionBrandAssignment(
            sourceBrandID: sourceBrandID,
            ownerBrandID: ownerBrandID,
            isNewAssignment: !alreadyAssigned
        )
    }

    // Brand moves are preflighted using the same identity ledger as imports. A destination may be
    // unbound or already carry the same source, but two different portable sources cannot be
    // collapsed into one local owner.
    static func validateBrandMove(
        from sourceOwnerBrandID: BrandID,
        to destinationOwnerBrandID: BrandID,
        packs: [ExpeditionPack],
        associations: [GlobalDrinkAssociation]
    ) throws {
        let index = try brandAssignmentIndex(
            packs: packs,
            associations: associations,
            allowedSharedSourceOwners: [sourceOwnerBrandID, destinationOwnerBrandID]
        )
        guard sourceOwnerBrandID != destinationOwnerBrandID else { return }

        if let sourceIdentity = index.ownerToSource[sourceOwnerBrandID],
           let destinationIdentity = index.ownerToSource[destinationOwnerBrandID],
           sourceIdentity != destinationIdentity {
            throw ExpeditionStoreError.ownerAlreadyAssigned(
                owner: destinationOwnerBrandID,
                source: destinationIdentity
            )
        }

        // After owner IDs are rewritten, duplicate owner/key rows can only be merged when their
        // complete link and target identity state is identical. Any other result needs user repair.
        var projectedTargets: [AssociationKey: AssociationTargetIdentity] = [:]
        for association in associations {
            guard let currentOwner = association.resolvedBrandID,
                  currentOwner == sourceOwnerBrandID || currentOwner == destinationOwnerBrandID
            else { continue }
            let projectedOwner = currentOwner == sourceOwnerBrandID
                ? destinationOwnerBrandID
                : currentOwner
            let key = AssociationKey(
                ownerBrandIDRaw: projectedOwner.rawValue,
                globalDrinkKey: association.globalDrinkKey
            )
            let relationshipTarget = association.targetCan
            if let scalarSyncID = association.targetCanSyncID,
               let relationshipSyncID = relationshipTarget?.syncID,
               scalarSyncID != relationshipSyncID {
                throw ExpeditionStoreError.conflictingBrandMoveAssociations
            }
            if let scalarBackupID = association.targetDrinkBackupID,
               let relationshipBackupID = relationshipTarget?.backupID,
               scalarBackupID != relationshipBackupID {
                throw ExpeditionStoreError.conflictingBrandMoveAssociations
            }
            if let relationshipTarget {
                let targetOwner = relationshipTarget.resolvedBrandID
                let projectedTargetOwner = targetOwner == sourceOwnerBrandID
                    ? destinationOwnerBrandID
                    : targetOwner
                guard projectedTargetOwner == projectedOwner else {
                    throw ExpeditionStoreError.conflictingBrandMoveAssociations
                }
            }
            let target = AssociationTargetIdentity(
                targetCanSyncID: association.targetCanSyncID,
                targetDrinkBackupID: association.targetDrinkBackupID,
                targetCanRelationshipSyncID: relationshipTarget?.syncID,
                targetCanRelationshipBackupID: relationshipTarget?.backupID,
                requiresResolution: association.requiresResolution,
                source: association.source,
                lastKnownDrinkName: association.lastKnownDrinkName
            )
            if let existingTarget = projectedTargets[key], existingTarget != target {
                throw ExpeditionStoreError.conflictingBrandMoveAssociations
            }
            projectedTargets[key] = target
        }
    }

    static func importPack(
        _ analysis: ExpeditionImportAnalysis,
        replacing existing: ExpeditionPack?,
        assignment: ExpeditionBrandAssignment,
        context: ModelContext
    ) throws -> ExpeditionPack {
        let document = analysis.document
        guard let importedSourceBrandID = analysis.sourceBrandID else {
            throw ExpeditionStoreError.unresolvedPackSource
        }
        guard importedSourceBrandID == assignment.sourceBrandID else {
            throw ExpeditionStoreError.packBrandMismatch(
                expected: assignment.sourceBrandID,
                actual: importedSourceBrandID
            )
        }
        if let existing {
            // Validate both identity domains before deleting any existing item. Replacement may
            // update pack content, but it cannot move the app-owned instance or change provenance.
            guard existing.resolvedBrandID == assignment.ownerBrandID else {
                throw ExpeditionStoreError.packBrandMismatch(
                    expected: existing.resolvedBrandID,
                    actual: assignment.ownerBrandID
                )
            }
            guard existing.items.allSatisfy({ $0.resolvedBrandID == assignment.ownerBrandID }) else {
                throw ExpeditionStoreError.invalidStoredBrandAssignment
            }
            let existingSourceBrandID = try sourceBrandID(for: existing)
            guard existingSourceBrandID == assignment.sourceBrandID else {
                throw ExpeditionStoreError.packBrandMismatch(
                    expected: existingSourceBrandID,
                    actual: assignment.sourceBrandID
                )
            }
        }
        let pack: ExpeditionPack
        if let existing {
            // Replacement keeps the app-owned instance and active selection while swapping only pack content.
            pack = existing
            for item in existing.items {
                context.delete(item)
            }
            existing.items.removeAll()
            existing.packID = document.packID.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.packType = document.packType
            existing.title = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.countryOrRegion = normalizedOptional(document.countryOrRegion)
            existing.lastUpdated = analysis.lastUpdated
            existing.sourceNotes = document.sourceNotes
            existing.importedAt = .now
        } else {
            pack = ExpeditionPack(
                packID: document.packID.trimmingCharacters(in: .whitespacesAndNewlines),
                packType: document.packType,
                title: document.title.trimmingCharacters(in: .whitespacesAndNewlines),
                countryOrRegion: normalizedOptional(document.countryOrRegion),
                lastUpdated: analysis.lastUpdated,
                sourceNotes: document.sourceNotes
            )
            context.insert(pack)
        }

        pack.items = document.items.enumerated().map { index, item in
            let stored = ExpeditionItem(
                itemID: item.itemID.trimmingCharacters(in: .whitespacesAndNewlines),
                globalDrinkKey: item.globalDrinkKey.trimmingCharacters(in: .whitespacesAndNewlines),
                brandIDRaw: assignment.ownerBrandID.rawValue,
                canonicalName: item.canonicalName.trimmingCharacters(in: .whitespacesAndNewlines),
                brand: item.brand.trimmingCharacters(in: .whitespacesAndNewlines),
                aliases: item.aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                availability: item.availability.trimmingCharacters(in: .whitespacesAndNewlines),
                rarity: item.rarity.trimmingCharacters(in: .whitespacesAndNewlines),
                priority: item.priority,
                bestStores: item.bestStores.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                itemNotes: item.notes,
                originalOrder: index
            )
            context.insert(stored)
            return stored
        }
        // The local owner scopes navigation and matching, while item keys retain the source brand
        // bytes from the imported document for portable provenance and future replacement checks.
        pack.brandIDRaw = assignment.ownerBrandID.rawValue
        if existing != nil { pack.recordMutation() }
        try context.saveWithRollback()
        return pack
    }

    nonisolated static func packs(
        for brandID: BrandID,
        among packs: [ExpeditionPack]
    ) -> [ExpeditionPack] {
        packs.filter { $0.resolvedBrandID == brandID }
    }

    nonisolated static func activePack(
        for brandID: BrandID,
        among packs: [ExpeditionPack]
    ) -> ExpeditionPack? {
        // Deterministic ordering prevents a malformed legacy store with duplicate active rows from
        // changing its visible expedition between launches. The next user selection repairs it.
        self.packs(for: brandID, among: packs)
            .filter(\.isActive)
            .sorted {
                if $0.importedAt != $1.importedAt { return $0.importedAt > $1.importedAt }
                return $0.instanceID.uuidString < $1.instanceID.uuidString
            }
            .first
    }

    static func setActive(
        _ selected: ExpeditionPack?,
        for brandID: BrandID,
        among packs: [ExpeditionPack],
        context: ModelContext
    ) throws {
        if let selected, selected.resolvedBrandID != brandID {
            throw ExpeditionStoreError.packBrandMismatch(
                expected: brandID,
                actual: selected.resolvedBrandID
            )
        }
        for pack in self.packs(for: brandID, among: packs) {
            pack.isActive = pack === selected
        }
        try context.saveWithRollback()
    }

    static func match(
        item: ExpeditionItem,
        cans: [Can],
        associations: [GlobalDrinkAssociation]
    ) -> ExpeditionMatchResult {
        let validAssociations = associations.filter { association in
            guard let can = cans.first(where: association.hasMatchingBrand),
                  association.hasMatchingBrand(with: can) else {
                return false
            }
            if let itemBrandIDRaw = item.brandIDRaw {
                return itemBrandIDRaw == association.brandIDRaw
            }
            // A user can explicitly repair an unproven legacy item, but a nil item brand must
            // never make ordinary name matching search every brand in the collection.
            return association.globalDrinkKey == item.globalDrinkKey && association.source == .manual
        }
        let scopedCans: [Can]
        if let itemBrandIDRaw = item.brandIDRaw {
            scopedCans = cans.filter { $0.brandIDRaw == itemBrandIDRaw }
        } else {
            let manuallyLinkedIDs = Set(validAssociations.compactMap(\.targetCanSyncID))
            scopedCans = cans.filter { manuallyLinkedIDs.contains($0.syncID) }
        }
        return ExpeditionMatchingEngine.match(
            item: snapshot(item),
            drinks: scopedCans.map(drinkSnapshot),
            associations: validAssociations.map(associationSnapshot)
        )
    }

    static func linkedCan(
        for item: ExpeditionItem,
        cans: [Can],
        associations: [GlobalDrinkAssociation]
    ) -> Can? {
        if let association = associations.first(where: {
            $0.globalDrinkKey == item.globalDrinkKey &&
                $0.brandIDRaw == item.brandIDRaw &&
                !$0.requiresResolution
        }), let targetSyncID = association.targetCanSyncID,
           let target = cans.first(where: { $0.syncID == targetSyncID }),
           association.hasMatchingBrand(with: target),
           item.brandIDRaw.map({ $0 == target.brandIDRaw }) != false {
            return target
        }
        guard let targetID = match(item: item, cans: cans, associations: associations).drinkBackupID else { return nil }
        let associatedBrandIDRaw = associations.first {
            $0.globalDrinkKey == item.globalDrinkKey &&
                $0.brandIDRaw == item.brandIDRaw &&
                $0.targetDrinkBackupID == targetID
        }?.brandIDRaw
        let requiredBrandIDRaw = item.brandIDRaw ?? associatedBrandIDRaw
        let candidates = cans.filter { can in
            can.backupID == targetID
                && requiredBrandIDRaw.map { $0 == can.brandIDRaw } != false
        }
        // Automatic matching still emits the legacy backup ID, so duplicate candidates cannot be
        // treated as one identity until a stable association is explicitly created.
        return candidates.count == 1 ? candidates[0] : nil
    }

    static func fuzzyCandidate(for item: ExpeditionItem, cans: [Can]) -> ExpeditionFuzzyMatchCandidate? {
        guard let itemBrandIDRaw = item.brandIDRaw else {
            // Fuzzy suggestions are not evidence of identity for an unresolved imported item.
            return nil
        }
        return ExpeditionMatchingEngine.fuzzyCandidate(
            item: snapshot(item),
            drinks: cans.filter { $0.brandIDRaw == itemBrandIDRaw }.map(drinkSnapshot)
        )
    }

    static func saveAutomaticMatches(
        for items: [ExpeditionItem],
        cans: [Can],
        associations: [GlobalDrinkAssociation],
        context: ModelContext
    ) throws {
        // A valid assignment gives each source one owner. Including that owner in the lookup is a
        // defensive boundary so contradictory restored rows can never leak across local scopes.
        var known = Set(associations.compactMap { association in
            association.brandIDRaw.map {
                AssociationKey(ownerBrandIDRaw: $0, globalDrinkKey: association.globalDrinkKey)
            }
        })
        var linkedTargets = Set(associations.compactMap { association in
            association.requiresResolution ? nil : association.targetCanSyncID
        })
        for item in items {
            guard let itemBrandIDRaw = item.brandIDRaw else {
                // Automatic matching cannot turn an unproven imported display brand into identity.
                continue
            }
            let associationKey = AssociationKey(
                ownerBrandIDRaw: itemBrandIDRaw,
                globalDrinkKey: item.globalDrinkKey
            )
            guard !known.contains(associationKey) else { continue }
            let result = ExpeditionMatchingEngine.match(
                item: snapshot(item),
                drinks: cans.filter { $0.brandIDRaw == itemBrandIDRaw }.map(drinkSnapshot),
                associations: []
            )
            guard !result.isAmbiguous,
                  let targetID = result.drinkBackupID
            else { continue }
            let candidates = cans.filter {
                $0.backupID == targetID && $0.brandIDRaw == itemBrandIDRaw
            }
            guard
                  candidates.count == 1,
                  let can = candidates.first,
                  !linkedTargets.contains(can.syncID)
            else { continue }
            let association = GlobalDrinkAssociation(
                globalDrinkKey: item.globalDrinkKey,
                brandIDRaw: itemBrandIDRaw,
                targetDrinkBackupID: can.backupID,
                lastKnownDrinkName: can.name,
                source: .automatic,
                requiresResolution: false,
                targetCan: can
            )
            context.insert(association)
            known.insert(associationKey)
            linkedTargets.insert(can.syncID)
        }
        try context.saveWithRollback()
    }

    static func link(
        globalDrinkKey: String,
        ownerBrandID: BrandID,
        to can: Can,
        source: GlobalDrinkAssociationSource,
        associations: [GlobalDrinkAssociation],
        context: ModelContext
    ) throws {
        guard can.resolvedBrandID == ownerBrandID else {
            throw ExpeditionStoreError.crossBrandAssociation
        }
        // The key prefix describes the portable source, not the selected Can's local owner. The
        // explicit owner argument prevents either display text or provenance from choosing scope.
        let associationBrandIDRaw = ownerBrandID.rawValue
        // A collection drink represents one identity within its owner. Moving it to a new key
        // keeps older keys visible for repair without disturbing another owner's associations.
        for association in associations where
            association.brandIDRaw == associationBrandIDRaw &&
            association.globalDrinkKey != globalDrinkKey &&
            (association.targetCanSyncID == can.syncID ||
                (association.targetCanSyncID == nil && association.targetDrinkBackupID == can.backupID)) &&
            !association.requiresResolution {
            association.targetDrinkBackupID = nil
            association.targetCan = nil
            association.lastKnownDrinkName = can.name
            association.requiresResolution = true
            association.updatedAt = .now
        }
        if let existing = associations.first(where: {
            $0.globalDrinkKey == globalDrinkKey && $0.brandIDRaw == associationBrandIDRaw
        }) {
            existing.brandIDRaw = associationBrandIDRaw
            existing.targetDrinkBackupID = can.backupID
            existing.targetCan = can
            existing.lastKnownDrinkName = can.name
            existing.source = source
            existing.requiresResolution = false
            existing.updatedAt = .now
        } else {
            context.insert(GlobalDrinkAssociation(
                globalDrinkKey: globalDrinkKey,
                brandIDRaw: associationBrandIDRaw,
                targetDrinkBackupID: can.backupID,
                lastKnownDrinkName: can.name,
                source: source,
                requiresResolution: false,
                targetCan: can
            ))
        }
        try context.saveWithRollback()
    }

    static func remove(
        globalDrinkKey: String,
        ownerBrandID: BrandID,
        associations: [GlobalDrinkAssociation],
        context: ModelContext
    ) throws {
        try remove(
            globalDrinkKey: globalDrinkKey,
            ownerBrandIDRaw: ownerBrandID.rawValue,
            associations: associations,
            context: context
        )
    }

    private static func remove(
        globalDrinkKey: String,
        ownerBrandIDRaw: String?,
        associations: [GlobalDrinkAssociation],
        context: ModelContext
    ) throws {
        associations.filter {
            $0.globalDrinkKey == globalDrinkKey && $0.brandIDRaw == ownerBrandIDRaw
        }.forEach(context.delete)
        try context.saveWithRollback()
    }

    static func invalidateAssociations(targeting cans: [Can], context: ModelContext) throws {
        let syncIDs = Set(cans.map(\.syncID))
        guard !syncIDs.isEmpty else { return }
        let associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        for association in associations where association.targetCanSyncID.map(syncIDs.contains) == true {
            // Keep the global key and last-known name so a deleted drink remains visible and repairable.
            association.targetDrinkBackupID = nil
            association.targetCan = nil
            association.requiresResolution = true
            association.updatedAt = .now
        }
        // The caller saves this alongside its Can deletions so links cannot become stale independently.
    }

    @discardableResult
    static func rerunAutomaticMatch(
        for item: ExpeditionItem,
        cans: [Can],
        associations: [GlobalDrinkAssociation],
        context: ModelContext
    ) throws -> ExpeditionMatchResult {
        try remove(
            globalDrinkKey: item.globalDrinkKey,
            ownerBrandIDRaw: item.brandIDRaw,
            associations: associations,
            context: context
        )
        guard let itemBrandIDRaw = item.brandIDRaw else {
            // Fuzzy names cannot assign identity to an unproven imported expedition item.
            return ExpeditionMatchingEngine.match(
                item: snapshot(item),
                drinks: [],
                associations: []
            )
        }
        let result = ExpeditionMatchingEngine.match(
            item: snapshot(item),
            drinks: cans.filter { $0.brandIDRaw == itemBrandIDRaw }.map(drinkSnapshot),
            associations: []
        )
        if let targetID = result.drinkBackupID, !result.isAmbiguous {
            let candidates = cans.filter {
                $0.backupID == targetID && $0.brandIDRaw == itemBrandIDRaw
            }
            let targetAlreadyLinked = associations.contains {
                $0.brandIDRaw == itemBrandIDRaw &&
                $0.globalDrinkKey != item.globalDrinkKey &&
                    $0.targetCanSyncID.map { targetSyncID in
                        cans.contains {
                            $0.syncID == targetSyncID && $0.backupID == targetID
                        }
                    } == true &&
                    !$0.requiresResolution
            }
            if !targetAlreadyLinked, candidates.count == 1, let can = candidates.first {
                try link(
                    globalDrinkKey: item.globalDrinkKey,
                    ownerBrandID: BrandID(rawValue: itemBrandIDRaw),
                    to: can,
                    source: .automatic,
                    associations: [],
                    context: context
                )
            }
        }
        return result
    }

    nonisolated static func makeBackup(
        packs: [ExpeditionPack],
        associations: [GlobalDrinkAssociation]
    ) -> ExpeditionBackupPayload {
        makeBackupPayload(
            packs: packs,
            packBackups: packs.map { pack in
                makePackBackup(
                    from: pack,
                    items: pack.items
                        .sorted { $0.originalOrder < $1.originalOrder }
                        .map(makeItemBackup)
                )
            },
            associationBackups: associations.map(makeAssociationBackup)
        )
    }

    static func makeBackupResponsively(
        packs: [ExpeditionPack],
        associations: [GlobalDrinkAssociation],
        batchSize: Int = 24
    ) async throws -> ExpeditionBackupPayload {
        let boundedBatchSize = max(1, batchSize)
        var completedModels = 0
        var packBackups: [ExpeditionPackBackup] = []
        packBackups.reserveCapacity(packs.count)

        for pack in packs {
            var itemBackups: [ExpeditionItemBackup] = []
            itemBackups.reserveCapacity(pack.items.count)
            for item in pack.items.sorted(by: { $0.originalOrder < $1.originalOrder }) {
                itemBackups.append(makeItemBackup(from: item))
                completedModels += 1
                if completedModels.isMultiple(of: boundedBatchSize) {
                    // A single imported Expedition may contain many items, so batch inside each
                    // pack as well as between packs to keep checkpoint capture cooperative.
                    try Task.checkCancellation()
                    await Task.yield()
                }
            }
            packBackups.append(makePackBackup(from: pack, items: itemBackups))
            completedModels += 1
            if completedModels.isMultiple(of: boundedBatchSize) {
                try Task.checkCancellation()
                await Task.yield()
            }
        }

        var associationBackups: [ExpeditionAssociationBackup] = []
        associationBackups.reserveCapacity(associations.count)
        for association in associations {
            associationBackups.append(makeAssociationBackup(from: association))
            completedModels += 1
            if completedModels.isMultiple(of: boundedBatchSize) {
                try Task.checkCancellation()
                await Task.yield()
            }
        }
        try Task.checkCancellation()
        return makeBackupPayload(
            packs: packs,
            packBackups: packBackups,
            associationBackups: associationBackups
        )
    }

    nonisolated private static func makeBackupPayload(
        packs: [ExpeditionPack],
        packBackups: [ExpeditionPackBackup],
        associationBackups: [ExpeditionAssociationBackup]
    ) -> ExpeditionBackupPayload {
        let provenBrandIDs = Set(packs.compactMap(\.resolvedBrandID))
        let activePackIDsByBrand = Dictionary(uniqueKeysWithValues: provenBrandIDs.compactMap {
            brandID in
            activePack(for: brandID, among: packs).map { (brandID.rawValue, $0.instanceID) }
        })
        return ExpeditionBackupPayload(
            packs: packBackups,
            activePackInstanceIDsByBrand: activePackIDsByBrand,
            // The compatibility scalar is deliberately Monster-only. Older readers retain the
            // original collection's selection instead of receiving an arbitrary brand.
            activePackInstanceID: activePack(
                for: .monsterEnergy,
                among: packs
            )?.instanceID,
            associations: associationBackups
        )
    }

    nonisolated private static func makePackBackup(
        from pack: ExpeditionPack,
        items: [ExpeditionItemBackup]
    ) -> ExpeditionPackBackup {
        ExpeditionPackBackup(
            instanceID: pack.instanceID,
            packID: pack.packID,
            packType: pack.packType,
            title: pack.title,
            countryOrRegion: pack.countryOrRegion,
            lastUpdated: pack.lastUpdated,
            sourceNotes: pack.sourceNotes,
            customIcon: pack.customIcon,
            importedAt: pack.importedAt,
            items: items,
            brandIDRaw: exportedBrandIDRaw(for: pack),
            createdAt: pack.createdAt,
            updatedAt: pack.updatedAt,
            revision: pack.revision
        )
    }

    nonisolated private static func makeItemBackup(
        from item: ExpeditionItem
    ) -> ExpeditionItemBackup {
        ExpeditionItemBackup(
            syncID: item.syncID,
            createdAt: item.createdAt,
            updatedAt: item.updatedAt,
            revision: item.revision,
            itemID: item.itemID,
            globalDrinkKey: item.globalDrinkKey,
            canonicalName: item.canonicalName,
            brand: item.brand,
            aliases: item.aliases,
            availability: item.availability,
            rarity: item.rarity,
            priority: item.priority,
            bestStores: item.bestStores,
            notes: item.itemNotes,
            originalOrder: item.originalOrder,
            brandIDRaw: exportedBrandIDRaw(for: item)
        )
    }

    nonisolated private static func makeAssociationBackup(
        from association: GlobalDrinkAssociation
    ) -> ExpeditionAssociationBackup {
        ExpeditionAssociationBackup(
            syncID: association.syncID,
            createdAt: association.createdAt,
            revision: association.revision,
            globalDrinkKey: association.globalDrinkKey,
            targetDrinkBackupID: association.targetDrinkBackupID,
            lastKnownDrinkName: association.lastKnownDrinkName,
            source: association.source,
            requiresResolution: association.requiresResolution,
            updatedAt: association.updatedAt,
            brandIDRaw: association.brandIDRaw
                ?? LegacyBrandCompatibility.provenBrandID(
                    fromGlobalDrinkKey: association.globalDrinkKey
                )?.rawValue,
            targetCanSyncID: association.targetCanSyncID
        )
    }

    nonisolated private static func exportedBrandIDRaw(for item: ExpeditionItem) -> String? {
        // V1-compatible documents may still create a V2 item without the new field. Only the
        // exact app-owned key grammar may fill that omission; display-brand text is never used.
        item.brandIDRaw
            ?? LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: item.globalDrinkKey)?.rawValue
    }

    nonisolated private static func exportedBrandIDRaw(for pack: ExpeditionPack) -> String? {
        if let brandIDRaw = pack.brandIDRaw { return brandIDRaw }
        let itemBrands = pack.items.map { exportedBrandIDRaw(for: $0) }
        let provenBrands = Set(itemBrands.compactMap { $0 })
        guard !itemBrands.isEmpty,
              itemBrands.allSatisfy({ $0 != nil }),
              provenBrands.count == 1 else {
            return nil
        }
        return provenBrands.first
    }

    nonisolated static func restore(
        _ payload: ExpeditionBackupPayload,
        context: ModelContext,
        progress: () -> Void = {}
    ) throws {
        let existingPacks = try context.fetch(FetchDescriptor<ExpeditionPack>())
        let existingActivePackIDsByBrand = Dictionary(uniqueKeysWithValues:
            Set(existingPacks.compactMap(\.resolvedBrandID)).compactMap { brandID in
                activePack(for: brandID, among: existingPacks).map {
                    (brandID.rawValue, $0.instanceID)
                }
            }
        )
        let packsByID = Dictionary(uniqueKeysWithValues: existingPacks.map { ($0.instanceID, $0) })

        for backup in payload.packs {
            if let existing = packsByID[backup.instanceID],
               existing.brandIDRaw != backup.brandIDRaw {
                // A stable instance ID never authorises a pack to move between brands. Backup
                // analysis normally catches this before mutation; this guard protects every
                // direct restore caller too.
                throw ExpeditionStoreError.packBrandMismatch(
                    expected: existing.resolvedBrandID,
                    actual: backup.brandIDRaw.map { BrandID(rawValue: $0) }
                )
            }
            let pack = packsByID[backup.instanceID] ?? ExpeditionPack(
                createdAt: backup.createdAt ?? backup.importedAt,
                updatedAt: backup.updatedAt ?? backup.lastUpdated,
                revision: backup.revision ?? 0,
                instanceID: backup.instanceID,
                packID: backup.packID,
                brandIDRaw: backup.brandIDRaw,
                packType: backup.packType,
                title: backup.title,
                countryOrRegion: backup.countryOrRegion,
                lastUpdated: backup.lastUpdated,
                sourceNotes: backup.sourceNotes,
                customIcon: backup.customIcon,
                importedAt: backup.importedAt
            )
            if packsByID[backup.instanceID] == nil { context.insert(pack) }
            pack.packID = backup.packID
            pack.brandIDRaw = backup.brandIDRaw
            pack.packType = backup.packType
            pack.title = backup.title
            pack.countryOrRegion = backup.countryOrRegion
            pack.lastUpdated = backup.lastUpdated
            pack.sourceNotes = backup.sourceNotes
            pack.customIcon = backup.customIcon
            pack.importedAt = backup.importedAt
            if let createdAt = backup.createdAt { pack.createdAt = createdAt }
            if let updatedAt = backup.updatedAt { pack.updatedAt = updatedAt }
            if let revision = backup.revision { pack.revision = revision }
            for item in pack.items { context.delete(item) }
            pack.items = backup.items.map { item in
                let stored = ExpeditionItem(
                    syncID: item.syncID ?? UUID(),
                    createdAt: item.createdAt ?? backup.importedAt,
                    updatedAt: item.updatedAt ?? backup.lastUpdated,
                    revision: item.revision ?? 0,
                    itemID: item.itemID,
                    globalDrinkKey: item.globalDrinkKey,
                    brandIDRaw: item.brandIDRaw,
                    canonicalName: item.canonicalName,
                    brand: item.brand,
                    aliases: item.aliases,
                    availability: item.availability,
                    rarity: item.rarity,
                    priority: item.priority,
                    bestStores: item.bestStores,
                    itemNotes: item.notes,
                    originalOrder: item.originalOrder
                )
                context.insert(stored)
                progress()
                return stored
            }
            progress()
        }

        let cans = try context.fetch(FetchDescriptor<Can>())
        let existingAssociations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        var byKey = Dictionary(uniqueKeysWithValues: existingAssociations.map { ($0.globalDrinkKey, $0) })
        for backup in payload.associations {
            // V14 uses the immutable can identity. V13 falls back to backupID only when it proves
            // exactly one same-brand target, so legitimate duplicate backup IDs never collapse.
            let targetCandidates: [Can]
            if let targetCanSyncID = backup.targetCanSyncID {
                targetCandidates = cans.filter { $0.syncID == targetCanSyncID }
            } else {
                targetCandidates = backup.targetDrinkBackupID.map { targetID in
                    cans.filter {
                        $0.backupID == targetID &&
                            backup.brandIDRaw != nil &&
                            $0.brandIDRaw == backup.brandIDRaw
                    }
                } ?? []
            }
            // A stable target ID is necessary but not sufficient: the local Can must also belong
            // to the association's confirmed owner before restore may publish a resolved link.
            let resolvedTarget = targetCandidates.count == 1
                && targetCandidates[0].brandIDRaw == backup.brandIDRaw
                ? targetCandidates[0]
                : nil
            let targetIsResolved = resolvedTarget != nil && !backup.requiresResolution
            if let existing = byKey[backup.globalDrinkKey] {
                let existingTargetExists = existing.targetCanSyncID.map { targetID in
                    cans.contains { $0.syncID == targetID }
                } ?? false
                // A healthy local link wins a conflict; otherwise the restored record remains available for repair.
                if !existingTargetExists || existing.targetDrinkBackupID == backup.targetDrinkBackupID {
                    existing.targetDrinkBackupID = backup.targetDrinkBackupID
                    existing.targetCan = targetIsResolved ? resolvedTarget : nil
                    existing.brandIDRaw = backup.brandIDRaw
                    existing.lastKnownDrinkName = backup.lastKnownDrinkName
                    existing.source = backup.source
                    existing.requiresResolution = !targetIsResolved
                    existing.updatedAt = backup.updatedAt
                    if let createdAt = backup.createdAt { existing.createdAt = createdAt }
                    if let revision = backup.revision { existing.revision = revision }
                }
            } else {
                let association = GlobalDrinkAssociation(
                    syncID: backup.syncID ?? UUID(),
                    createdAt: backup.createdAt ?? backup.updatedAt,
                    updatedAt: backup.updatedAt,
                    revision: backup.revision ?? 0,
                    globalDrinkKey: backup.globalDrinkKey,
                    brandIDRaw: backup.brandIDRaw,
                    targetDrinkBackupID: backup.targetDrinkBackupID,
                    targetCanSyncID: backup.targetCanSyncID,
                    lastKnownDrinkName: backup.lastKnownDrinkName,
                    source: backup.source,
                    requiresResolution: !targetIsResolved,
                    targetCan: targetIsResolved ? resolvedTarget : nil
                )
                context.insert(association)
                byKey[backup.globalDrinkKey] = association
            }
            progress()
        }

        // Backups from external or older builds may contain two keys for one drink; keep the strongest link only.
        let restoredAssociations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        let groupedByTarget = Dictionary(grouping: restoredAssociations.filter {
            !$0.requiresResolution && $0.targetCanSyncID != nil
        }, by: \GlobalDrinkAssociation.targetCanSyncID)
        for group in groupedByTarget.values where group.count > 1 {
            let winner = group.sorted {
                let lhsRank = $0.source == .manual ? 1 : 0
                let rhsRank = $1.source == .manual ? 1 : 0
                return lhsRank == rhsRank ? $0.updatedAt > $1.updatedAt : lhsRank > rhsRank
            }.first
            for association in group where association !== winner {
                association.targetDrinkBackupID = nil
                association.targetCan = nil
                association.requiresResolution = true
            }
        }

        let allPacks = try context.fetch(FetchDescriptor<ExpeditionPack>())
        var selectedPackIDsByBrand = existingActivePackIDsByBrand
        if let incomingByBrand = payload.activePackInstanceIDsByBrand {
            for (brandIDRaw, incomingID) in incomingByBrand {
                let matchingPack = allPacks.first {
                    $0.instanceID == incomingID && $0.brandIDRaw == brandIDRaw
                }
                // Stale or contradictory imported selections leave healthy local state intact.
                if let matchingPack {
                    selectedPackIDsByBrand[brandIDRaw] = matchingPack.instanceID
                }
            }
        } else if let legacyID = payload.activePackInstanceID,
                  let legacyPack = allPacks.first(where: { $0.instanceID == legacyID }),
                  let legacyBrandIDRaw = legacyPack.brandIDRaw {
            // A legacy scalar affects only the proven brand of its selected pack. Other brand
            // selections survive additive restore unchanged.
            selectedPackIDsByBrand[legacyBrandIDRaw] = legacyID
        }
        for pack in allPacks {
            guard let brandIDRaw = pack.brandIDRaw,
                  let selectedID = selectedPackIDsByBrand[brandIDRaw] else { continue }
            pack.isActive = pack.instanceID == selectedID
        }
        // Backup restore owns this transaction and performs one durable save after every
        // collection and expedition mutation has completed successfully.
    }

    static func snapshot(_ item: ExpeditionItem) -> ExpeditionItemSnapshot {
        ExpeditionItemSnapshot(
            globalDrinkKey: item.globalDrinkKey,
            canonicalName: item.canonicalName,
            brand: item.brand,
            aliases: item.aliases,
            priority: item.priority,
            originalOrder: item.originalOrder
        )
    }

    static func drinkSnapshot(_ can: Can) -> ExpeditionDrinkSnapshot {
        ExpeditionDrinkSnapshot(backupID: can.backupID, name: can.name, statusRawValue: can.status.rawValue)
    }

    static func associationSnapshot(_ association: GlobalDrinkAssociation) -> ExpeditionAssociationSnapshot {
        ExpeditionAssociationSnapshot(
            globalDrinkKey: association.globalDrinkKey,
            targetDrinkBackupID: association.targetDrinkBackupID,
            requiresResolution: association.requiresResolution
        )
    }

    private static func brandAssignmentIndex(
        packs: [ExpeditionPack],
        associations: [GlobalDrinkAssociation],
        allowedSharedSourceOwners: Set<BrandID> = [],
        allowsLegacyMonsterOwnerCompatibility: Bool = false
    ) throws -> BrandAssignmentIndex {
        let mappings = try storedBrandMappings(
            packs: packs,
            associations: associations,
            allowsLegacyMonsterOwnerCompatibility: allowsLegacyMonsterOwnerCompatibility
        )
        var index = BrandAssignmentIndex()
        for mapping in mappings {
            if let existingOwner = index.sourceToOwner[mapping.sourceBrandID],
               existingOwner != mapping.ownerBrandID,
               !(allowedSharedSourceOwners.contains(existingOwner) &&
                    allowedSharedSourceOwners.contains(mapping.ownerBrandID)) {
                throw ExpeditionStoreError.sourceAlreadyAssigned(
                    source: mapping.sourceBrandID,
                    owner: existingOwner
                )
            }
            if let existingSource = index.ownerToSource[mapping.ownerBrandID],
               existingSource != mapping.sourceBrandID {
                throw ExpeditionStoreError.ownerAlreadyAssigned(
                    owner: mapping.ownerBrandID,
                    source: existingSource
                )
            }
            index.sourceToOwner[mapping.sourceBrandID] = mapping.ownerBrandID
            index.ownerToSource[mapping.ownerBrandID] = mapping.sourceBrandID
        }
        return index
    }

    private static func storedBrandMappings(
        packs: [ExpeditionPack],
        associations: [GlobalDrinkAssociation],
        allowsLegacyMonsterOwnerCompatibility: Bool
    ) throws -> [StoredBrandMapping] {
        var mappings: [StoredBrandMapping] = []
        for pack in packs {
            let sourceBrandID = try sourceBrandID(for: pack)
            guard let ownerBrandID = compatibleStoredOwnerBrandID(
                explicitOwnerBrandID: pack.resolvedBrandID,
                sourceBrandID: sourceBrandID,
                isEnabled: allowsLegacyMonsterOwnerCompatibility
            ) else {
                throw ExpeditionStoreError.invalidStoredBrandAssignment
            }
            guard pack.items.allSatisfy({ item in
                compatibleStoredOwnerBrandID(
                    explicitOwnerBrandID: item.resolvedBrandID,
                    sourceBrandID: sourceBrandID,
                    isEnabled: allowsLegacyMonsterOwnerCompatibility
                ) == ownerBrandID
            }) else {
                throw ExpeditionStoreError.invalidStoredBrandAssignment
            }
            mappings.append(StoredBrandMapping(
                sourceBrandID: sourceBrandID,
                ownerBrandID: ownerBrandID
            ))
        }

        for association in associations {
            // Free-form legacy repair keys cannot prove portable identity, so they remain locally
            // scoped without creating or blocking a source assignment.
            guard let sourceBrandID = sourceBrandID(fromGlobalDrinkKey: association.globalDrinkKey)
            else { continue }
            guard let ownerBrandID = compatibleStoredOwnerBrandID(
                explicitOwnerBrandID: association.resolvedBrandID,
                sourceBrandID: sourceBrandID,
                isEnabled: allowsLegacyMonsterOwnerCompatibility
            ) else {
                throw ExpeditionStoreError.invalidStoredBrandAssignment
            }
            mappings.append(StoredBrandMapping(
                sourceBrandID: sourceBrandID,
                ownerBrandID: ownerBrandID
            ))
        }
        return mappings
    }

    private static func compatibleStoredOwnerBrandID(
        explicitOwnerBrandID: BrandID?,
        sourceBrandID: BrandID,
        isEnabled: Bool
    ) -> BrandID? {
        if let explicitOwnerBrandID { return explicitOwnerBrandID }
        // V1 Sipped supported only Monster and persisted no owner field. Its two app-owned key
        // namespaces therefore prove the built-in Monster owner without consulting display text.
        // Every other source remains fail-closed because its local owner cannot be reconstructed.
        guard isEnabled, sourceBrandID == .monsterEnergy else { return nil }
        return .monsterEnergy
    }

    private static func sourceBrandID(for pack: ExpeditionPack) throws -> BrandID {
        let sources = pack.items.compactMap {
            sourceBrandID(fromGlobalDrinkKey: $0.globalDrinkKey)
        }
        guard !pack.items.isEmpty,
              sources.count == pack.items.count,
              Set(sources).count == 1,
              let sourceBrandID = sources.first
        else {
            throw ExpeditionStoreError.invalidStoredBrandAssignment
        }
        return sourceBrandID
    }

    private static func sourceBrandID(fromGlobalDrinkKey globalDrinkKey: String) -> BrandID? {
        guard let encoded = LegacyBrandCompatibility.structurallyEncodedBrandID(
            fromGlobalDrinkKey: globalDrinkKey
        ) else { return nil }
        // `monster:` was the original v1 namespace. It is the sole source alias because its
        // compatibility is structurally proven by app history rather than display-name matching.
        return encoded.rawValue == "monster" ? .monsterEnergy : encoded
    }

    private static func normalizedOptional(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

nonisolated enum ExpeditionStoreError: LocalizedError, Equatable {
    case crossBrandAssociation
    case packBrandMismatch(expected: BrandID?, actual: BrandID?)
    case unresolvedPackSource
    case invalidStoredBrandAssignment
    case sourceAlreadyAssigned(source: BrandID, owner: BrandID)
    case ownerAlreadyAssigned(owner: BrandID, source: BrandID)
    case conflictingBrandMoveAssociations
    case invalidBundledPackIdentity
    case bundledPackConflict(String)

    var errorDescription: String? {
        switch self {
        case .crossBrandAssociation:
            return "This expedition drink belongs to a different brand and cannot be linked."
        case .packBrandMismatch(let expected, let actual):
            let expectedName = expected?.rawValue ?? "an unresolved brand"
            let actualName = actual?.rawValue ?? "an unresolved brand"
            return "This expedition belongs to \(actualName), not \(expectedName)."
        case .unresolvedPackSource:
            return "This expedition does not contain a proven source brand identity."
        case .invalidStoredBrandAssignment:
            return "Stored expedition data contains an incomplete or mixed brand assignment."
        case .sourceAlreadyAssigned(let source, _):
            return "The expedition source '\(source.rawValue)' is already assigned to another local brand."
        case .ownerAlreadyAssigned(_, let source):
            return "This local brand is already assigned to expedition source '\(source.rawValue)'."
        case .conflictingBrandMoveAssociations:
            return "The destination brand contains a different saved link for the same expedition drink."
        case .invalidBundledPackIdentity:
            return "The bundled expedition identity does not match its expected brand."
        case .bundledPackConflict(let packID):
            return "An existing expedition already uses '\(packID)' without matching bundled provenance."
        }
    }
}
