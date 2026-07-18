import Foundation
import SwiftData

@MainActor
enum ExpeditionStore {
    static func importPack(
        _ analysis: ExpeditionImportAnalysis,
        replacing existing: ExpeditionPack?,
        expectedBrandID: BrandID? = nil,
        context: ModelContext
    ) throws -> ExpeditionPack {
        let document = analysis.document
        let importedBrandID = analysis.resolvedBrandID
        if let expectedBrandID, importedBrandID != expectedBrandID {
            throw ExpeditionStoreError.packBrandMismatch(
                expected: expectedBrandID,
                actual: importedBrandID
            )
        }
        if let existing, existing.resolvedBrandID != importedBrandID {
            // Replacement cannot move an app-owned instance between brands or erase proven
            // identity with an unresolved v1 document.
            throw ExpeditionStoreError.packBrandMismatch(
                expected: existing.resolvedBrandID,
                actual: importedBrandID
            )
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
            let brandIDRaw = document.schemaVersion == ExpeditionPackParser.currentSchemaVersion
                ? importedBrandID?.rawValue
                : LegacyBrandCompatibility.provenBrandID(
                    fromGlobalDrinkKey: item.globalDrinkKey.trimmingCharacters(in: .whitespacesAndNewlines)
                )?.rawValue
            let stored = ExpeditionItem(
                itemID: item.itemID.trimmingCharacters(in: .whitespacesAndNewlines),
                globalDrinkKey: item.globalDrinkKey.trimmingCharacters(in: .whitespacesAndNewlines),
                brandIDRaw: brandIDRaw,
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
        // V2 uses explicit identity. V1 derives Monster only when every structured key proves it;
        // display brand remains compatibility text and never participates.
        pack.brandIDRaw = importedBrandID?.rawValue
        try context.saveWithRollback()
        return pack
    }

    static func installBundledRedBullPack(
        _ analysis: ExpeditionImportAnalysis,
        existingPacks: [ExpeditionPack],
        context: ModelContext
    ) throws -> ExpeditionPack {
        let expectedBrandID = BrandID.redBull
        let expectedPackID = BundledRedBullExpeditionPackLoader.packID
        let document = analysis.document
        guard document.packID == expectedPackID,
              document.schemaVersion == ExpeditionPackParser.currentSchemaVersion,
              analysis.resolvedBrandID == expectedBrandID else {
            throw ExpeditionStoreError.invalidBundledPackIdentity
        }
        for item in document.items {
            let expectedKey = "\(expectedBrandID.rawValue):\(item.itemID)"
            guard item.globalDrinkKey == expectedKey else {
                throw ExpeditionStoreError.invalidBundledPackIdentity
            }
        }

        let bundledInstanceID = BundledRedBullExpeditionPackLoader.instanceID
        let collidingUserPacks = existingPacks.filter {
            $0.packID == expectedPackID && $0.instanceID != bundledInstanceID
        }
        let matchingPacks = existingPacks.filter { $0.instanceID == bundledInstanceID }
        guard collidingUserPacks.isEmpty, matchingPacks.count <= 1 else {
            throw ExpeditionStoreError.bundledPackConflict(expectedPackID)
        }
        let pack: ExpeditionPack
        let existingItemsByID: [String: [ExpeditionItem]]
        if let existing = matchingPacks.first {
            // The reserved deterministic instance ID is durable app-owned provenance. Pack ID
            // plus brand fields alone can also occur in an ordinary imported v1 checklist.
            guard existing.packID == expectedPackID,
                  existing.brandIDRaw == expectedBrandID.rawValue,
                  existing.items.allSatisfy({ $0.brandIDRaw == expectedBrandID.rawValue }) else {
                throw ExpeditionStoreError.bundledPackConflict(expectedPackID)
            }
            let groupedItems = Dictionary(grouping: existing.items, by: \.itemID)
            guard groupedItems.values.allSatisfy({ $0.count == 1 }) else {
                throw ExpeditionStoreError.bundledPackConflict(expectedPackID)
            }
            existingItemsByID = groupedItems
            pack = existing
            existing.packType = document.packType
            existing.title = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.countryOrRegion = normalizedOptional(document.countryOrRegion)
            existing.lastUpdated = analysis.lastUpdated
            existing.sourceNotes = document.sourceNotes
            // Refreshing or re-enabling the bundled checklist is not new user activity.
            // Preserve the first installation timestamp.
        } else {
            pack = ExpeditionPack(
                instanceID: bundledInstanceID,
                packID: expectedPackID,
                brandIDRaw: expectedBrandID.rawValue,
                packType: document.packType,
                title: document.title.trimmingCharacters(in: .whitespacesAndNewlines),
                countryOrRegion: normalizedOptional(document.countryOrRegion),
                lastUpdated: analysis.lastUpdated,
                sourceNotes: document.sourceNotes
            )
            context.insert(pack)
            existingItemsByID = [:]
        }

        pack.brandIDRaw = expectedBrandID.rawValue
        var retainedStorageIDs: Set<UUID> = []
        pack.items = document.items.enumerated().map { index, item in
            let itemID = item.itemID.trimmingCharacters(in: .whitespacesAndNewlines)
            let stored = existingItemsByID[itemID]?.first ?? ExpeditionItem(
                itemID: itemID,
                globalDrinkKey: item.globalDrinkKey,
                brandIDRaw: expectedBrandID.rawValue,
                canonicalName: item.canonicalName,
                brand: item.brand,
                aliases: item.aliases,
                availability: item.availability,
                rarity: item.rarity,
                priority: item.priority,
                bestStores: item.bestStores,
                itemNotes: item.notes,
                originalOrder: index
            )
            if existingItemsByID[itemID] == nil { context.insert(stored) }
            stored.globalDrinkKey = item.globalDrinkKey.trimmingCharacters(in: .whitespacesAndNewlines)
            stored.brandIDRaw = expectedBrandID.rawValue
            stored.canonicalName = item.canonicalName.trimmingCharacters(in: .whitespacesAndNewlines)
            stored.brand = item.brand.trimmingCharacters(in: .whitespacesAndNewlines)
            stored.aliases = item.aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            stored.availability = item.availability.trimmingCharacters(in: .whitespacesAndNewlines)
            stored.rarity = item.rarity.trimmingCharacters(in: .whitespacesAndNewlines)
            stored.priority = item.priority
            stored.bestStores = item.bestStores.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            stored.itemNotes = item.notes
            stored.originalOrder = index
            retainedStorageIDs.insert(stored.storageID)
            return stored
        }
        for staleItem in existingItemsByID.values.flatMap({ $0 })
        where !retainedStorageIDs.contains(staleItem.storageID) {
            context.delete(staleItem)
        }
        try context.saveWithRollback()
        return pack
    }

    static func packs(for brandID: BrandID, among packs: [ExpeditionPack]) -> [ExpeditionPack] {
        packs.filter { $0.resolvedBrandID == brandID }
    }

    static func activePack(for brandID: BrandID, among packs: [ExpeditionPack]) -> ExpeditionPack? {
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
            guard let targetID = association.targetDrinkBackupID,
                  let associationBrandIDRaw = association.brandIDRaw,
                  let can = cans.first(where: {
                      $0.backupID == targetID && $0.brandIDRaw == associationBrandIDRaw
                  }),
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
            let manuallyLinkedIDs = Set(validAssociations.compactMap(\.targetDrinkBackupID))
            scopedCans = cans.filter { manuallyLinkedIDs.contains($0.backupID) }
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
        guard let targetID = match(item: item, cans: cans, associations: associations).drinkBackupID else { return nil }
        let associatedBrandIDRaw = associations.first {
            $0.globalDrinkKey == item.globalDrinkKey && $0.targetDrinkBackupID == targetID
        }?.brandIDRaw
        let requiredBrandIDRaw = item.brandIDRaw ?? associatedBrandIDRaw
        return cans.first { can in
            can.backupID == targetID
                && requiredBrandIDRaw.map { $0 == can.brandIDRaw } != false
        }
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
        var known = Dictionary(uniqueKeysWithValues: associations.map { ($0.globalDrinkKey, $0) })
        var linkedTargets = Set(associations.compactMap { association in
            association.requiresResolution ? nil : association.targetDrinkBackupID
        })
        for item in items where known[item.globalDrinkKey] == nil {
            guard let itemBrandIDRaw = item.brandIDRaw else {
                // Automatic matching cannot turn an unproven imported display brand into identity.
                continue
            }
            guard LegacyBrandCompatibility.structurallyEncodedBrandID(
                fromGlobalDrinkKey: item.globalDrinkKey
            ).map({ $0.rawValue == itemBrandIDRaw }) ?? true else {
                continue
            }
            let result = ExpeditionMatchingEngine.match(
                item: snapshot(item),
                drinks: cans.filter { $0.brandIDRaw == itemBrandIDRaw }.map(drinkSnapshot),
                associations: []
            )
            guard !result.isAmbiguous,
                  let targetID = result.drinkBackupID,
                  let can = cans.first(where: { $0.backupID == targetID }),
                  !linkedTargets.contains(targetID)
            else { continue }
            let association = GlobalDrinkAssociation(
                globalDrinkKey: item.globalDrinkKey,
                brandIDRaw: itemBrandIDRaw,
                targetDrinkBackupID: can.backupID,
                lastKnownDrinkName: can.name,
                source: .automatic
            )
            context.insert(association)
            known[item.globalDrinkKey] = association
            linkedTargets.insert(targetID)
        }
        try context.saveWithRollback()
    }

    static func link(
        globalDrinkKey: String,
        to can: Can,
        source: GlobalDrinkAssociationSource,
        associations: [GlobalDrinkAssociation],
        context: ModelContext
    ) throws {
        if let provenKeyBrand = LegacyBrandCompatibility.structurallyEncodedBrandID(
            fromGlobalDrinkKey: globalDrinkKey
        ), provenKeyBrand.rawValue != can.brandIDRaw {
            throw ExpeditionStoreError.crossBrandAssociation
        }
        // A manual selection is explicit user evidence for an otherwise unstructured key. Exact
        // structured keys still win and are checked above before any existing link is modified.
        let associationBrandIDRaw = LegacyBrandCompatibility.structurallyEncodedBrandID(
            fromGlobalDrinkKey: globalDrinkKey
        )?.rawValue ?? can.brandIDRaw
        // A collection drink represents one global identity. Moving it to a new key keeps older keys visible for repair.
        for association in associations where
            association.globalDrinkKey != globalDrinkKey &&
            association.targetDrinkBackupID == can.backupID &&
            !association.requiresResolution {
            association.targetDrinkBackupID = nil
            association.lastKnownDrinkName = can.name
            association.requiresResolution = true
            association.updatedAt = .now
        }
        if let existing = associations.first(where: { $0.globalDrinkKey == globalDrinkKey }) {
            existing.brandIDRaw = associationBrandIDRaw
            existing.targetDrinkBackupID = can.backupID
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
                source: source
            ))
        }
        try context.saveWithRollback()
    }

    static func remove(
        globalDrinkKey: String,
        associations: [GlobalDrinkAssociation],
        context: ModelContext
    ) throws {
        associations.filter { $0.globalDrinkKey == globalDrinkKey }.forEach(context.delete)
        try context.saveWithRollback()
    }

    static func invalidateAssociations(targeting backupIDs: Set<UUID>, context: ModelContext) throws {
        guard !backupIDs.isEmpty else { return }
        let associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        for association in associations where association.targetDrinkBackupID.map(backupIDs.contains) == true {
            // Keep the global key and last-known name so a deleted drink remains visible and repairable.
            association.targetDrinkBackupID = nil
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
        try remove(globalDrinkKey: item.globalDrinkKey, associations: associations, context: context)
        guard let itemBrandIDRaw = item.brandIDRaw else {
            // Fuzzy names cannot assign identity to an unproven imported expedition item.
            return ExpeditionMatchingEngine.match(
                item: snapshot(item),
                drinks: [],
                associations: []
            )
        }
        guard LegacyBrandCompatibility.structurallyEncodedBrandID(
            fromGlobalDrinkKey: item.globalDrinkKey
        ).map({ $0.rawValue == itemBrandIDRaw }) ?? true else {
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
        if let targetID = result.drinkBackupID,
           !result.isAmbiguous,
           !associations.contains(where: {
               $0.globalDrinkKey != item.globalDrinkKey &&
               $0.targetDrinkBackupID == targetID &&
               !$0.requiresResolution
           }),
           let can = cans.first(where: { $0.backupID == targetID }) {
            try link(globalDrinkKey: item.globalDrinkKey, to: can, source: .automatic, associations: [], context: context)
        }
        return result
    }

    static func makeBackup(
        packs: [ExpeditionPack],
        associations: [GlobalDrinkAssociation]
    ) -> ExpeditionBackupPayload {
        let provenBrandIDs = Set(packs.compactMap(\.resolvedBrandID))
        let activePackIDsByBrand = Dictionary(uniqueKeysWithValues: provenBrandIDs.compactMap {
            brandID in
            activePack(for: brandID, among: packs).map { (brandID.rawValue, $0.instanceID) }
        })
        return ExpeditionBackupPayload(
            packs: packs.map { pack in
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
                    items: pack.items.sorted { $0.originalOrder < $1.originalOrder }.map { item in
                        ExpeditionItemBackup(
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
                    },
                    brandIDRaw: exportedBrandIDRaw(for: pack)
                )
            },
            activePackInstanceIDsByBrand: activePackIDsByBrand,
            // The compatibility scalar is deliberately Monster-only. Older readers retain the
            // original collection's selection instead of receiving an arbitrary brand.
            activePackInstanceID: activePack(
                for: .monsterEnergy,
                among: packs
            )?.instanceID,
            associations: associations.map { association in
                ExpeditionAssociationBackup(
                    globalDrinkKey: association.globalDrinkKey,
                    targetDrinkBackupID: association.targetDrinkBackupID,
                    lastKnownDrinkName: association.lastKnownDrinkName,
                    source: association.source,
                    requiresResolution: association.requiresResolution,
                    updatedAt: association.updatedAt,
                    brandIDRaw: association.brandIDRaw
                        ?? LegacyBrandCompatibility.provenBrandID(
                            fromGlobalDrinkKey: association.globalDrinkKey
                        )?.rawValue
                )
            }
        )
    }

    private static func exportedBrandIDRaw(for item: ExpeditionItem) -> String? {
        // V1-compatible documents may still create a V2 item without the new field. Only the
        // exact app-owned key grammar may fill that omission; display-brand text is never used.
        item.brandIDRaw
            ?? LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: item.globalDrinkKey)?.rawValue
    }

    private static func exportedBrandIDRaw(for pack: ExpeditionPack) -> String? {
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

    static func restore(
        _ payload: ExpeditionBackupPayload,
        context: ModelContext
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
            for item in pack.items { context.delete(item) }
            pack.items = backup.items.map { item in
                let stored = ExpeditionItem(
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
                return stored
            }
        }

        let cans = try context.fetch(FetchDescriptor<Can>())
        let existingAssociations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        var byKey = Dictionary(uniqueKeysWithValues: existingAssociations.map { ($0.globalDrinkKey, $0) })
        for backup in payload.associations {
            let targetExists = backup.targetDrinkBackupID.map { id in cans.contains { $0.backupID == id } } ?? false
            let targetMatchesBrand = backup.targetDrinkBackupID.flatMap { targetID in
                cans.first(where: { $0.backupID == targetID })
            }.map { linkedCan in
                backup.brandIDRaw != nil && backup.brandIDRaw == linkedCan.brandIDRaw
            } ?? false
            if let existing = byKey[backup.globalDrinkKey] {
                let existingTargetExists = existing.targetDrinkBackupID.map { id in cans.contains { $0.backupID == id } } ?? false
                // A healthy local link wins a conflict; otherwise the restored record remains available for repair.
                if !existingTargetExists || existing.targetDrinkBackupID == backup.targetDrinkBackupID {
                    existing.targetDrinkBackupID = backup.targetDrinkBackupID
                    existing.brandIDRaw = backup.brandIDRaw
                    existing.lastKnownDrinkName = backup.lastKnownDrinkName
                    existing.source = backup.source
                    existing.requiresResolution = backup.requiresResolution || !targetExists || !targetMatchesBrand
                    existing.updatedAt = backup.updatedAt
                }
            } else {
                let association = GlobalDrinkAssociation(
                    globalDrinkKey: backup.globalDrinkKey,
                    brandIDRaw: backup.brandIDRaw,
                    targetDrinkBackupID: backup.targetDrinkBackupID,
                    lastKnownDrinkName: backup.lastKnownDrinkName,
                    source: backup.source,
                    requiresResolution: backup.requiresResolution || !targetExists || !targetMatchesBrand,
                    updatedAt: backup.updatedAt
                )
                context.insert(association)
                byKey[backup.globalDrinkKey] = association
            }
        }

        // Backups from external or older builds may contain two keys for one drink; keep the strongest link only.
        let restoredAssociations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        let groupedByTarget = Dictionary(grouping: restoredAssociations.filter {
            !$0.requiresResolution && $0.targetDrinkBackupID != nil
        }, by: \GlobalDrinkAssociation.targetDrinkBackupID)
        for group in groupedByTarget.values where group.count > 1 {
            let winner = group.sorted {
                let lhsRank = $0.source == .manual ? 1 : 0
                let rhsRank = $1.source == .manual ? 1 : 0
                return lhsRank == rhsRank ? $0.updatedAt > $1.updatedAt : lhsRank > rhsRank
            }.first
            for association in group where association !== winner {
                association.targetDrinkBackupID = nil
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
        // Collection import owns this transaction and performs one durable save after every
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

    private static func normalizedOptional(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

nonisolated enum ExpeditionStoreError: LocalizedError, Equatable {
    case crossBrandAssociation
    case packBrandMismatch(expected: BrandID?, actual: BrandID?)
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
        case .invalidBundledPackIdentity:
            return "The bundled expedition identity does not match its expected brand."
        case .bundledPackConflict(let packID):
            return "An existing expedition already uses '\(packID)' without matching bundled provenance."
        }
    }
}
