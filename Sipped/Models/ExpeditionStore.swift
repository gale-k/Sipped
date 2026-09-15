import Foundation
import SwiftData

nonisolated struct ExpeditionImportCommitResult: Sendable, Equatable {
    let packInstanceID: UUID
    let insertedAssociationCount: Int
    let matchingStatistics: ExpeditionAutomaticMatchStatistics
    let didChangeStore: Bool
}

@MainActor
enum ExpeditionStore {
    nonisolated private struct StoredBrandMapping {
        let sourceBrandID: BrandID
        let ownerBrandID: BrandID
    }

    nonisolated private struct BrandAssignmentIndex {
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

    struct IndexedMatchResolution {
        let result: ExpeditionMatchResult
        let can: Can?
    }

    // SwiftUI constructs this once per screen render and then resolves every Expedition item from
    // constant-time owner/key and owner/name lookups. It also validates saved associations against
    // their stable Can relationship without repeating an association x collection scan per row.
    struct MatchingIndex {
        private struct OwnerNameKey: Hashable {
            let ownerBrandIDRaw: String
            let normalizedName: String
        }

        private struct OwnerGlobalKey: Hashable {
            let ownerBrandIDRaw: String
            let globalDrinkKey: String
        }

        private struct OwnerBackupKey: Hashable {
            let ownerBrandIDRaw: String
            let backupID: UUID
        }

        private struct ValidAssociation {
            let association: GlobalDrinkAssociation
            let can: Can
        }

        // Only uniqueness matters to presentation. Collapsing a second record into an ambiguous
        // bucket bounds every lookup regardless of how many rows share a name or legacy ID.
        private enum CanBucket {
            case unique(Can)
            case ambiguous

            mutating func insert(_ can: Can) {
                switch self {
                case .unique:
                    self = .ambiguous
                case .ambiguous:
                    break
                }
            }
        }

        private let cansByOwnerAndName: [OwnerNameKey: CanBucket]
        private let cansByOwnerAndBackupID: [OwnerBackupKey: CanBucket]
        private let validAssociationsByOwnerAndKey: [OwnerGlobalKey: [ValidAssociation]]
        private let validManualAssociationsByKey: [String: [ValidAssociation]]

        init(cans: [Can], associations: [GlobalDrinkAssociation]) {
            var cansBySyncID: [UUID: CanBucket] = [:]
            var ownerAndName: [OwnerNameKey: CanBucket] = [:]
            var ownerAndBackupID: [OwnerBackupKey: CanBucket] = [:]
            cansBySyncID.reserveCapacity(cans.count)
            ownerAndName.reserveCapacity(cans.count)
            ownerAndBackupID.reserveCapacity(cans.count)

            for can in cans {
                if var bucket = cansBySyncID[can.syncID] {
                    bucket.insert(can)
                    cansBySyncID[can.syncID] = bucket
                } else {
                    cansBySyncID[can.syncID] = .unique(can)
                }
                let ownerBrandIDRaw = can.brandIDRaw
                let normalizedName = ExpeditionMatchingEngine.normalizedName(can.name)
                if !normalizedName.isEmpty {
                    let nameKey = OwnerNameKey(
                        ownerBrandIDRaw: ownerBrandIDRaw,
                        normalizedName: normalizedName
                    )
                    if var bucket = ownerAndName[nameKey] {
                        bucket.insert(can)
                        ownerAndName[nameKey] = bucket
                    } else {
                        ownerAndName[nameKey] = .unique(can)
                    }
                }
                let backupKey = OwnerBackupKey(
                    ownerBrandIDRaw: ownerBrandIDRaw,
                    backupID: can.backupID
                )
                if var bucket = ownerAndBackupID[backupKey] {
                    bucket.insert(can)
                    ownerAndBackupID[backupKey] = bucket
                } else {
                    ownerAndBackupID[backupKey] = .unique(can)
                }
            }

            var ownerAssociations: [OwnerGlobalKey: [ValidAssociation]] = [:]
            var manualAssociations: [String: [ValidAssociation]] = [:]
            ownerAssociations.reserveCapacity(associations.count)
            manualAssociations.reserveCapacity(associations.count)
            for association in associations {
                guard let targetCanSyncID = association.targetCanSyncID,
                      case .unique(let target)? = cansBySyncID[targetCanSyncID],
                      association.hasMatchingBrand(with: target) else {
                    continue
                }
                let valid = ValidAssociation(association: association, can: target)
                if let ownerBrandIDRaw = association.brandIDRaw {
                    ownerAssociations[
                        OwnerGlobalKey(
                            ownerBrandIDRaw: ownerBrandIDRaw,
                            globalDrinkKey: association.globalDrinkKey
                        ),
                        default: []
                    ].append(valid)
                }
                if association.source == .manual {
                    manualAssociations[association.globalDrinkKey, default: []].append(valid)
                }
            }

            cansByOwnerAndName = ownerAndName
            cansByOwnerAndBackupID = ownerAndBackupID
            validAssociationsByOwnerAndKey = ownerAssociations
            validManualAssociationsByKey = manualAssociations
        }

        func match(item: ExpeditionItem) -> ExpeditionMatchResult {
            resolve(item: item).result
        }

        func linkedCan(for item: ExpeditionItem) -> Can? {
            resolve(item: item).can
        }

        func resolve(item: ExpeditionItem) -> IndexedMatchResolution {
            let itemSnapshot = ExpeditionStore.snapshot(item)
            if let saved = savedAssociation(for: item) {
                return IndexedMatchResolution(
                    result: ExpeditionMatchingEngine.result(
                        for: ExpeditionStore.drinkSnapshot(saved.can),
                        usedSavedAssociation: true
                    ),
                    can: saved.can
                )
            }

            guard let ownerBrandIDRaw = item.brandIDRaw else {
                // An ownerless item cannot use ordinary name matching; only a proven manual link
                // handled above is sufficient evidence to cross that legacy boundary.
                return IndexedMatchResolution(
                    result: ExpeditionMatchResult(
                        state: .missing,
                        drinkBackupID: nil,
                        usedSavedAssociation: false,
                        isAmbiguous: false
                    ),
                    can: nil
                )
            }

            var candidate: Can?
            var candidatesAreAmbiguous = false
            for candidateName in ExpeditionMatchingEngine.candidateNames(for: itemSnapshot) {
                guard let bucket = cansByOwnerAndName[
                    OwnerNameKey(
                        ownerBrandIDRaw: ownerBrandIDRaw,
                        normalizedName: candidateName
                    )
                ] else {
                    continue
                }
                switch bucket {
                case .unique(let can):
                    if let candidate, candidate !== can {
                        candidatesAreAmbiguous = true
                    } else {
                        candidate = can
                    }
                case .ambiguous:
                    candidatesAreAmbiguous = true
                }
            }
            guard !candidatesAreAmbiguous, let candidate else {
                return IndexedMatchResolution(
                    result: ExpeditionMatchResult(
                        state: .missing,
                        drinkBackupID: nil,
                        usedSavedAssociation: false,
                        isAmbiguous: candidatesAreAmbiguous
                    ),
                    can: nil
                )
            }

            let result = ExpeditionMatchingEngine.result(
                for: ExpeditionStore.drinkSnapshot(candidate),
                usedSavedAssociation: false
            )
            let backupBucket = cansByOwnerAndBackupID[
                OwnerBackupKey(
                    ownerBrandIDRaw: ownerBrandIDRaw,
                    backupID: candidate.backupID
                )
            ]
            let navigableCan: Can?
            if case .unique(let unique)? = backupBucket, unique === candidate {
                navigableCan = unique
            } else {
                navigableCan = nil
            }
            // Until an automatic association is saved, a duplicate legacy backup ID cannot safely
            // identify which Can should open. The visible match remains compatible with the prior
            // matcher, while navigation waits for the stable sync-ID association.
            return IndexedMatchResolution(
                result: result,
                can: navigableCan
            )
        }

        private func savedAssociation(for item: ExpeditionItem) -> ValidAssociation? {
            if let ownerBrandIDRaw = item.brandIDRaw {
                return validAssociationsByOwnerAndKey[
                    OwnerGlobalKey(
                        ownerBrandIDRaw: ownerBrandIDRaw,
                        globalDrinkKey: item.globalDrinkKey
                    )
                ]?.first
            }
            return validManualAssociationsByKey[item.globalDrinkKey]?.first
        }
    }

    // Resolution is deliberately read-only: preview code can validate a proposed source/owner
    // pairing without changing persistence or trusting an editable display name.
    nonisolated static func resolveBrandAssignment(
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
        do {
            let pack = try applyPackImport(
                analysis,
                replacing: existing,
                assignment: assignment,
                context: context
            )
            try context.save()
            return pack
        } catch {
            context.rollback()
            throw error
        }
    }

    // The mutation primitive intentionally does not save. Legacy callers wrap it in their own
    // transaction, while the responsive importer combines pack and association changes into one
    // private-context save so neither half can become durable on its own.
    nonisolated private static func applyPackImport(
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
        return pack
    }

    static func prepareImportInBackground(
        data: Data,
        ownerBrandID: BrandID,
        container: ModelContainer,
        progress: @escaping @Sendable (ExpeditionImportProgress) -> Void = { _ in }
    ) async throws -> PreparedExpeditionImport {
        let worker = Task.detached(priority: .userInitiated) {
            let analysis = try ExpeditionPackParser.analyze(data: data, progress: progress)
            return try prepareImport(
                analysis,
                ownerBrandID: ownerBrandID,
                container: container
            )
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    static func prepareImportInBackground(
        json: String,
        ownerBrandID: BrandID,
        container: ModelContainer,
        progress: @escaping @Sendable (ExpeditionImportProgress) -> Void = { _ in }
    ) async throws -> PreparedExpeditionImport {
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let data = Data(json.utf8)
            let analysis = try ExpeditionPackParser.analyze(data: data, progress: progress)
            return try prepareImport(
                analysis,
                ownerBrandID: ownerBrandID,
                container: container
            )
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    static func prepareImportInBackground(
        at url: URL,
        ownerBrandID: BrandID,
        container: ModelContainer,
        progress: @escaping @Sendable (ExpeditionImportProgress) -> Void = { _ in }
    ) async throws -> PreparedExpeditionImport {
        let worker = Task.detached(priority: .userInitiated) {
            let analysis = try ExpeditionPackParser.analyze(at: url, progress: progress)
            return try prepareImport(
                analysis,
                ownerBrandID: ownerBrandID,
                container: container
            )
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    // The preview's assignment is resolved inside a context owned entirely by the worker. Only
    // the Sendable analysis and source/owner IDs return to MainActor.
    nonisolated private static func prepareImport(
        _ analysis: ExpeditionImportAnalysis,
        ownerBrandID: BrandID,
        container: ModelContainer
    ) throws -> PreparedExpeditionImport {
        try Task.checkCancellation()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let assignment = try resolveBrandAssignment(
            for: analysis,
            ownerBrandID: ownerBrandID,
            packs: context.fetch(FetchDescriptor<ExpeditionPack>()),
            associations: context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        )
        try Task.checkCancellation()
        return PreparedExpeditionImport(analysis: analysis, assignment: assignment)
    }

    static func commitImportInBackground(
        _ prepared: PreparedExpeditionImport,
        replacingPackInstanceID: UUID?,
        container: ModelContainer,
        progress: @escaping @Sendable (ExpeditionImportProgress) -> Void = { _ in },
        willSave: @escaping @Sendable () throws -> Void = {},
        shouldAbort: @escaping @Sendable () -> Bool = { false },
        shouldCancel: @escaping @Sendable () -> Bool = { false }
    ) async throws -> ExpeditionImportCommitResult {
        let worker = Task.detached(priority: .userInitiated) {
            try commitImport(
                prepared,
                replacingPackInstanceID: replacingPackInstanceID,
                container: container,
                progress: progress,
                willSave: willSave,
                shouldAbort: shouldAbort,
                shouldCancel: shouldCancel
            )
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            // The worker observes cancellation only while planning. Once it reports `.applying`,
            // it completes or rolls back the single private-context transaction atomically.
            worker.cancel()
        }
    }

    nonisolated private static func commitImport(
        _ prepared: PreparedExpeditionImport,
        replacingPackInstanceID: UUID?,
        container: ModelContainer,
        progress: @escaping @Sendable (ExpeditionImportProgress) -> Void,
        willSave: @escaping @Sendable () throws -> Void,
        shouldAbort: @escaping @Sendable () -> Bool,
        shouldCancel: @escaping @Sendable () -> Bool
    ) throws -> ExpeditionImportCommitResult {
        try Task.checkCancellation()
        guard !shouldCancel() else { throw CancellationError() }
        guard !shouldAbort() else { throw ExpeditionStoreError.dataChangedDuringImport }
        let context = ModelContext(container)
        context.autosaveEnabled = false

        do {
            let packs = try context.fetch(FetchDescriptor<ExpeditionPack>())
            let associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
            let cans = try context.fetch(FetchDescriptor<Can>())
            let currentAssignment = try resolveBrandAssignment(
                for: prepared.analysis,
                ownerBrandID: prepared.assignment.ownerBrandID,
                packs: packs,
                associations: associations
            )
            guard currentAssignment.sourceBrandID == prepared.assignment.sourceBrandID,
                  currentAssignment.ownerBrandID == prepared.assignment.ownerBrandID else {
                throw ExpeditionStoreError.dataChangedDuringImport
            }

            let replacement: ExpeditionPack?
            if let replacingPackInstanceID {
                let candidates = packs.filter { $0.instanceID == replacingPackInstanceID }
                guard candidates.count == 1,
                      let candidate = candidates.first,
                      candidate.packID == prepared.analysis.document.packID else {
                    throw ExpeditionStoreError.replacementUnavailable
                }
                replacement = candidate
            } else {
                replacement = nil
            }

            let itemInputs = prepared.analysis.document.items.enumerated().map { index, item in
                ExpeditionAutomaticMatchItemInput(
                    ownerBrandIDRaw: prepared.assignment.ownerBrandID.rawValue,
                    item: snapshot(item, originalOrder: index)
                )
            }
            let canInputs = cans.map { can in
                ExpeditionAutomaticMatchCanInput(
                    syncID: can.syncID,
                    backupID: can.backupID,
                    ownerBrandIDRaw: can.brandIDRaw,
                    name: can.name,
                    statusRawValue: can.status.rawValue
                )
            }
            let associationInputs = associations.map { association in
                ExpeditionAutomaticMatchAssociationInput(
                    ownerBrandIDRaw: association.brandIDRaw,
                    globalDrinkKey: association.globalDrinkKey,
                    targetCanSyncID: association.targetCanSyncID,
                    requiresResolution: association.requiresResolution
                )
            }
            let matchingPlan = try ExpeditionAutomaticMatchPlanner.makePlan(
                items: itemInputs,
                cans: canInputs,
                associations: associationInputs,
                progress: progress
            )

            try Task.checkCancellation()
            guard !shouldAbort() else { throw ExpeditionStoreError.dataChangedDuringImport }
            let packIsExact: Bool
            if let replacement {
                packIsExact = try isExactImport(
                    prepared.analysis,
                    assignment: prepared.assignment,
                    existing: replacement
                )
            } else {
                packIsExact = false
            }
            // Exact comparison can be substantial for a large replacement. Recheck every preview
            // invalidation signal before either declaring a no-op or crossing into mutation.
            try Task.checkCancellation()
            guard !shouldCancel() else { throw CancellationError() }
            guard !shouldAbort() else { throw ExpeditionStoreError.dataChangedDuringImport }
            if let replacement, packIsExact, matchingPlan.links.isEmpty {
                return ExpeditionImportCommitResult(
                    packInstanceID: replacement.instanceID,
                    insertedAssociationCount: 0,
                    matchingStatistics: matchingPlan.statistics,
                    didChangeStore: false
                )
            }

            let applyingTotal = max(
                (packIsExact ? 0 : prepared.analysis.document.items.count + 1)
                    + matchingPlan.links.count,
                1
            )
            progress(ExpeditionImportProgress(
                phase: .applying,
                completed: 0,
                total: applyingTotal
            ))
            // A UI cancellation that won the relay lock immediately before applying is observed
            // here. If the phase transition won, the UI can no longer request cancellation.
            guard !shouldCancel() else { throw CancellationError() }
            // From this point onward no cancellation checks occur. Other-context saves still abort
            // before the durable write, and every mutation is rolled back on error.
            let importedPack: ExpeditionPack
            if let replacement, packIsExact {
                importedPack = replacement
            } else {
                importedPack = try applyPackImport(
                    prepared.analysis,
                    replacing: replacement,
                    assignment: currentAssignment,
                    context: context
                )
            }
            try applyAutomaticMatchPlan(
                matchingPlan,
                cans: cans,
                context: context
            )
            progress(ExpeditionImportProgress(
                phase: .applying,
                completed: applyingTotal,
                total: applyingTotal
            ))

            guard !shouldAbort() else { throw ExpeditionStoreError.dataChangedDuringImport }
            progress(ExpeditionImportProgress(phase: .saving, completed: 0, total: 1))
            try willSave()
            guard !shouldAbort() else { throw ExpeditionStoreError.dataChangedDuringImport }
            try context.save()
            progress(ExpeditionImportProgress(phase: .saving, completed: 1, total: 1))
            return ExpeditionImportCommitResult(
                packInstanceID: importedPack.instanceID,
                insertedAssociationCount: matchingPlan.links.count,
                matchingStatistics: matchingPlan.statistics,
                didChangeStore: true
            )
        } catch {
            context.rollback()
            throw error
        }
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
        // Compatibility callers still receive the established result type, while the shared index
        // prevents the old association x collection scan from surviving in one-off code paths.
        MatchingIndex(cans: cans, associations: associations).match(item: item)
    }

    static func linkedCan(
        for item: ExpeditionItem,
        cans: [Can],
        associations: [GlobalDrinkAssociation]
    ) -> Can? {
        MatchingIndex(cans: cans, associations: associations).linkedCan(for: item)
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
        let plan = try automaticMatchPlan(
            items: items,
            cans: cans,
            associations: associations
        )
        guard !plan.links.isEmpty else { return }
        do {
            try applyAutomaticMatchPlan(plan, cans: cans, context: context)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    static func saveAutomaticMatchesInBackground(
        forPackInstanceID packInstanceID: UUID,
        container: ModelContainer,
        shouldAbort: @escaping @Sendable () -> Bool = { false }
    ) async throws -> Int {
        let worker = Task.detached(priority: .utility) {
            try saveAutomaticMatches(
                forPackInstanceID: packInstanceID,
                container: container,
                shouldAbort: shouldAbort
            )
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    // Pack detail uses the same indexed planner as import. Its private context makes an empty plan
    // a true no-op and keeps every potentially large fetch/normalisation step off MainActor.
    nonisolated private static func saveAutomaticMatches(
        forPackInstanceID packInstanceID: UUID,
        container: ModelContainer,
        shouldAbort: @escaping @Sendable () -> Bool
    ) throws -> Int {
        try Task.checkCancellation()
        guard !shouldAbort() else { throw ExpeditionStoreError.dataChangedDuringImport }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        do {
            let packs = try context.fetch(FetchDescriptor<ExpeditionPack>()).filter {
                $0.instanceID == packInstanceID
            }
            guard packs.count == 1, let pack = packs.first else {
                throw ExpeditionStoreError.replacementUnavailable
            }
            let cans = try context.fetch(FetchDescriptor<Can>())
            let associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
            let plan = try automaticMatchPlan(
                items: pack.items,
                cans: cans,
                associations: associations
            )
            try Task.checkCancellation()
            guard !shouldAbort() else { throw ExpeditionStoreError.dataChangedDuringImport }
            guard !plan.links.isEmpty else { return 0 }
            try applyAutomaticMatchPlan(plan, cans: cans, context: context)
            guard !shouldAbort() else { throw ExpeditionStoreError.dataChangedDuringImport }
            try context.save()
            return plan.links.count
        } catch {
            context.rollback()
            throw error
        }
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
                    // Sort captured values so comparisons never repeatedly fault SwiftData rows.
                    items: pack.items.map(makeItemBackup)
                        .sorted { $0.originalOrder < $1.originalOrder }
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
            let items = pack.items
            var itemBackups: [ExpeditionItemBackup] = []
            itemBackups.reserveCapacity(items.count)
            // Project before sorting: comparing live originalOrder properties repeatedly enters
            // SwiftData/CoreData for cold relationship rows. Value sorting keeps the same stable
            // ordering, including ties, while each model is read only in this yielding loop.
            for item in items {
                itemBackups.append(makeItemBackup(from: item))
                completedModels += 1
                if completedModels.isMultiple(of: boundedBatchSize) {
                    // A single imported Expedition may contain many items, so batch inside each
                    // pack as well as between packs to keep checkpoint capture cooperative.
                    try Task.checkCancellation()
                    await Task.yield()
                }
            }
            packBackups.append(makePackBackup(
                from: pack,
                items: itemBackups.sorted { $0.originalOrder < $1.originalOrder }
            ))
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
        // Resolve each association against indexed identity groups instead of repeatedly reading
        // every live model. Groups retain duplicate IDs so ambiguous targets stay unresolved.
        let cansBySyncID = Dictionary(grouping: cans, by: \.syncID)
        let cansByBackupID = Dictionary(grouping: cans, by: \.backupID)
        let existingAssociations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        var byKey = Dictionary(uniqueKeysWithValues: existingAssociations.map { ($0.globalDrinkKey, $0) })
        for backup in payload.associations {
            // V14 uses the immutable can identity. V13 falls back to backupID only when it proves
            // exactly one same-brand target, so legitimate duplicate backup IDs never collapse.
            let targetCandidates: [Can]
            if let targetCanSyncID = backup.targetCanSyncID {
                targetCandidates = cansBySyncID[targetCanSyncID] ?? []
            } else {
                targetCandidates = backup.targetDrinkBackupID.map { targetID in
                    (cansByBackupID[targetID] ?? []).filter {
                        backup.brandIDRaw != nil && $0.brandIDRaw == backup.brandIDRaw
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
                    cansBySyncID[targetID] != nil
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

    nonisolated private static func automaticMatchPlan(
        items: [ExpeditionItem],
        cans: [Can],
        associations: [GlobalDrinkAssociation],
        progress: @escaping @Sendable (ExpeditionImportProgress) -> Void = { _ in }
    ) throws -> ExpeditionAutomaticMatchPlan {
        try ExpeditionAutomaticMatchPlanner.makePlan(
            items: items.map {
                ExpeditionAutomaticMatchItemInput(
                    ownerBrandIDRaw: $0.brandIDRaw,
                    item: snapshot($0)
                )
            },
            cans: cans.map {
                ExpeditionAutomaticMatchCanInput(
                    syncID: $0.syncID,
                    backupID: $0.backupID,
                    ownerBrandIDRaw: $0.brandIDRaw,
                    name: $0.name,
                    statusRawValue: $0.status.rawValue
                )
            },
            associations: associations.map {
                ExpeditionAutomaticMatchAssociationInput(
                    ownerBrandIDRaw: $0.brandIDRaw,
                    globalDrinkKey: $0.globalDrinkKey,
                    targetCanSyncID: $0.targetCanSyncID,
                    requiresResolution: $0.requiresResolution
                )
            },
            progress: progress
        )
    }

    nonisolated private static func applyAutomaticMatchPlan(
        _ plan: ExpeditionAutomaticMatchPlan,
        cans: [Can],
        context: ModelContext
    ) throws {
        var cansBySyncID: [UUID: [Can]] = [:]
        for can in cans {
            cansBySyncID[can.syncID, default: []].append(can)
        }
        for link in plan.links {
            guard let candidates = cansBySyncID[link.targetCanSyncID],
                  candidates.count == 1,
                  let can = candidates.first,
                  can.backupID == link.targetDrinkBackupID,
                  can.brandIDRaw == link.ownerBrandIDRaw else {
                throw ExpeditionStoreError.dataChangedDuringImport
            }
            context.insert(GlobalDrinkAssociation(
                globalDrinkKey: link.globalDrinkKey,
                brandIDRaw: link.ownerBrandIDRaw,
                targetDrinkBackupID: link.targetDrinkBackupID,
                lastKnownDrinkName: link.lastKnownDrinkName,
                source: .automatic,
                requiresResolution: false,
                targetCan: can
            ))
        }
    }

    nonisolated private static func isExactImport(
        _ analysis: ExpeditionImportAnalysis,
        assignment: ExpeditionBrandAssignment,
        existing: ExpeditionPack
    ) throws -> Bool {
        let document = analysis.document
        guard existing.packID == document.packID.trimmingCharacters(in: .whitespacesAndNewlines),
              existing.brandIDRaw == assignment.ownerBrandID.rawValue,
              try sourceBrandID(for: existing) == assignment.sourceBrandID,
              existing.packType == document.packType,
              existing.title == document.title.trimmingCharacters(in: .whitespacesAndNewlines),
              existing.countryOrRegion == normalizedOptional(document.countryOrRegion),
              existing.lastUpdated == analysis.lastUpdated,
              existing.sourceNotes == document.sourceNotes else {
            return false
        }
        let existingItems = existing.items.sorted { lhs, rhs in
            if lhs.originalOrder != rhs.originalOrder {
                return lhs.originalOrder < rhs.originalOrder
            }
            return lhs.globalDrinkKey < rhs.globalDrinkKey
        }
        guard existingItems.count == document.items.count else { return false }
        return zip(existingItems, document.items.enumerated()).allSatisfy { stored, indexed in
            let (index, incoming) = indexed
            return stored.itemID == incoming.itemID.trimmingCharacters(in: .whitespacesAndNewlines)
                && stored.globalDrinkKey == incoming.globalDrinkKey.trimmingCharacters(in: .whitespacesAndNewlines)
                && stored.brandIDRaw == assignment.ownerBrandID.rawValue
                && stored.canonicalName == incoming.canonicalName.trimmingCharacters(in: .whitespacesAndNewlines)
                && stored.brand == incoming.brand.trimmingCharacters(in: .whitespacesAndNewlines)
                && stored.aliases == incoming.aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                && stored.availability == incoming.availability.trimmingCharacters(in: .whitespacesAndNewlines)
                && stored.rarity == incoming.rarity.trimmingCharacters(in: .whitespacesAndNewlines)
                && stored.priority == incoming.priority
                && stored.bestStores == incoming.bestStores.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                && stored.itemNotes == incoming.notes
                && stored.originalOrder == index
        }
    }

    nonisolated static func snapshot(_ item: ExpeditionItem) -> ExpeditionItemSnapshot {
        ExpeditionItemSnapshot(
            globalDrinkKey: item.globalDrinkKey,
            canonicalName: item.canonicalName,
            brand: item.brand,
            aliases: item.aliases,
            priority: item.priority,
            originalOrder: item.originalOrder
        )
    }

    nonisolated private static func snapshot(
        _ item: ExpeditionItemDocument,
        originalOrder: Int
    ) -> ExpeditionItemSnapshot {
        ExpeditionItemSnapshot(
            globalDrinkKey: item.globalDrinkKey.trimmingCharacters(in: .whitespacesAndNewlines),
            canonicalName: item.canonicalName.trimmingCharacters(in: .whitespacesAndNewlines),
            brand: item.brand.trimmingCharacters(in: .whitespacesAndNewlines),
            aliases: item.aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
            priority: item.priority,
            originalOrder: originalOrder
        )
    }

    nonisolated static func drinkSnapshot(_ can: Can) -> ExpeditionDrinkSnapshot {
        ExpeditionDrinkSnapshot(backupID: can.backupID, name: can.name, statusRawValue: can.status.rawValue)
    }

    nonisolated private static func brandAssignmentIndex(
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

    nonisolated private static func storedBrandMappings(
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

    nonisolated private static func compatibleStoredOwnerBrandID(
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

    nonisolated private static func sourceBrandID(for pack: ExpeditionPack) throws -> BrandID {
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

    nonisolated private static func sourceBrandID(fromGlobalDrinkKey globalDrinkKey: String) -> BrandID? {
        guard let encoded = LegacyBrandCompatibility.structurallyEncodedBrandID(
            fromGlobalDrinkKey: globalDrinkKey
        ) else { return nil }
        // `monster:` was the original v1 namespace. It is the sole source alias because its
        // compatibility is structurally proven by app history rather than display-name matching.
        return encoded.rawValue == "monster" ? .monsterEnergy : encoded
    }

    nonisolated private static func normalizedOptional(_ value: String?) -> String? {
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
    case dataChangedDuringImport
    case replacementUnavailable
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
        case .dataChangedDuringImport:
            return "Expedition data changed while this import was being prepared. Preview the pack again before importing."
        case .replacementUnavailable:
            return "The expedition selected for replacement is no longer available. Preview the pack again."
        case .invalidBundledPackIdentity:
            return "The bundled expedition identity does not match its expected brand."
        case .bundledPackConflict(let packID):
            return "An existing expedition already uses '\(packID)' without matching bundled provenance."
        }
    }
}
