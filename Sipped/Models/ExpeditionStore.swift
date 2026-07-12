import Foundation
import SwiftData

@MainActor
enum ExpeditionStore {
    static func importPack(
        _ analysis: ExpeditionImportAnalysis,
        replacing existing: ExpeditionPack?,
        context: ModelContext
    ) throws -> ExpeditionPack {
        let document = analysis.document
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
        try context.saveWithRollback()
        return pack
    }

    static func setActive(_ selected: ExpeditionPack?, among packs: [ExpeditionPack], context: ModelContext) throws {
        for pack in packs {
            pack.isActive = pack === selected
        }
        try context.saveWithRollback()
    }

    static func match(
        item: ExpeditionItem,
        cans: [Can],
        associations: [GlobalDrinkAssociation]
    ) -> ExpeditionMatchResult {
        ExpeditionMatchingEngine.match(
            item: snapshot(item),
            drinks: cans.map(drinkSnapshot),
            associations: associations.map(associationSnapshot)
        )
    }

    static func linkedCan(
        for item: ExpeditionItem,
        cans: [Can],
        associations: [GlobalDrinkAssociation]
    ) -> Can? {
        guard let targetID = match(item: item, cans: cans, associations: associations).drinkBackupID else { return nil }
        return cans.first { $0.backupID == targetID }
    }

    static func fuzzyCandidate(for item: ExpeditionItem, cans: [Can]) -> ExpeditionFuzzyMatchCandidate? {
        ExpeditionMatchingEngine.fuzzyCandidate(
            item: snapshot(item),
            drinks: cans.map(drinkSnapshot)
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
            let result = ExpeditionMatchingEngine.match(
                item: snapshot(item),
                drinks: cans.map(drinkSnapshot),
                associations: []
            )
            guard !result.isAmbiguous,
                  let targetID = result.drinkBackupID,
                  let can = cans.first(where: { $0.backupID == targetID }),
                  !linkedTargets.contains(targetID)
            else { continue }
            let association = GlobalDrinkAssociation(
                globalDrinkKey: item.globalDrinkKey,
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
            existing.targetDrinkBackupID = can.backupID
            existing.lastKnownDrinkName = can.name
            existing.source = source
            existing.requiresResolution = false
            existing.updatedAt = .now
        } else {
            context.insert(GlobalDrinkAssociation(
                globalDrinkKey: globalDrinkKey,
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
        let result = ExpeditionMatchingEngine.match(
            item: snapshot(item),
            drinks: cans.map(drinkSnapshot),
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
        ExpeditionBackupPayload(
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
                            originalOrder: item.originalOrder
                        )
                    }
                )
            },
            activePackInstanceID: packs.first(where: \ExpeditionPack.isActive)?.instanceID,
            associations: associations.map { association in
                ExpeditionAssociationBackup(
                    globalDrinkKey: association.globalDrinkKey,
                    targetDrinkBackupID: association.targetDrinkBackupID,
                    lastKnownDrinkName: association.lastKnownDrinkName,
                    source: association.source,
                    requiresResolution: association.requiresResolution,
                    updatedAt: association.updatedAt
                )
            }
        )
    }

    static func restore(
        _ payload: ExpeditionBackupPayload,
        context: ModelContext
    ) throws {
        let existingPacks = try context.fetch(FetchDescriptor<ExpeditionPack>())
        let existingActivePackID = existingPacks.first(where: \.isActive)?.instanceID
        let packsByID = Dictionary(uniqueKeysWithValues: existingPacks.map { ($0.instanceID, $0) })

        for backup in payload.packs {
            let pack = packsByID[backup.instanceID] ?? ExpeditionPack(
                instanceID: backup.instanceID,
                packID: backup.packID,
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
            if let existing = byKey[backup.globalDrinkKey] {
                let existingTargetExists = existing.targetDrinkBackupID.map { id in cans.contains { $0.backupID == id } } ?? false
                // A healthy local link wins a conflict; otherwise the restored record remains available for repair.
                if !existingTargetExists || existing.targetDrinkBackupID == backup.targetDrinkBackupID {
                    existing.targetDrinkBackupID = backup.targetDrinkBackupID
                    existing.lastKnownDrinkName = backup.lastKnownDrinkName
                    existing.source = backup.source
                    existing.requiresResolution = backup.requiresResolution || !targetExists
                    existing.updatedAt = backup.updatedAt
                }
            } else {
                let association = GlobalDrinkAssociation(
                    globalDrinkKey: backup.globalDrinkKey,
                    targetDrinkBackupID: backup.targetDrinkBackupID,
                    lastKnownDrinkName: backup.lastKnownDrinkName,
                    source: backup.source,
                    requiresResolution: backup.requiresResolution || !targetExists,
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
        // An imported active selection wins only when it resolves. A nil or stale incoming ID must
        // not silently clear a healthy local selection during an otherwise additive restore.
        let selectedPackID = payload.activePackInstanceID.flatMap { incomingID in
            allPacks.contains(where: { $0.instanceID == incomingID }) ? incomingID : nil
        } ?? existingActivePackID
        if let selectedPackID {
            for pack in allPacks {
                pack.isActive = pack.instanceID == selectedPackID
            }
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
