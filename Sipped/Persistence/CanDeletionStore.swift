import Foundation
import SwiftData

// All drink deletion entry points share one transaction. The observed context is never used to
// stage a deletion, so attachment-fetch errors cannot leak half an operation into a later save.
@MainActor
enum CanDeletionStore {
    enum Selection {
        case records([UUID])
        case entireCollection
    }

    enum DeletionError: LocalizedError {
        case unsavedChanges
        case ambiguousIdentity

        var errorDescription: String? {
            switch self {
            case .unsavedChanges:
                "Finish saving or cancel the current changes before deleting drinks. Your changes have been kept."
            case .ambiguousIdentity:
                "A drink's identity is ambiguous. No drinks were deleted. Reopen the collection after its data has finished updating."
            }
        }
    }

    // Inject the actual fallible storage boundaries so tests exercise this production transaction,
    // including an attachment fetch failing after earlier records have already been staged.
    struct Dependencies {
        var removeGallery: (UUID, ModelContext) throws -> Void = {
            try CanPhotoGalleryStore.removeGallery(for: $0, in: $1)
        }
        var removeVoiceNotes: (UUID, ModelContext) throws -> Void = {
            try CanVoiceNoteStore.removeRows(for: $0, in: $1)
        }
        var save: (ModelContext) throws -> Void = { try $0.saveWithRollback() }
        var invalidateThumbnail: (PersistentIdentifier) -> Void = {
            ThumbnailCache.invalidate(for: $0)
        }
    }

    @discardableResult
    static func delete(
        _ selection: Selection,
        in observedContext: ModelContext,
        dependencies: Dependencies? = nil
    ) throws -> [TrackingActivityEvent] {
        // Construct live storage dependencies on this actor, rather than in a default argument's
        // nonisolated evaluation context.
        let dependencies = dependencies ?? Dependencies()
        // Refusing an operation with pending edits is safer than committing or rolling back work
        // owned by another editor. A clean caller can be refreshed safely after our private save.
        guard !observedContext.hasChanges else { throw DeletionError.unsavedChanges }
        let transaction = ModelContext(observedContext.container)
        transaction.autosaveEnabled = false
        var events: [TrackingActivityEvent] = []
        var thumbnailIDs: [PersistentIdentifier] = []

        do {
            try Task.checkCancellation()
            let stored = try transaction.fetch(FetchDescriptor<Can>())
            let cans: [Can]
            let tags: [Tag]
            switch selection {
            case .records(let requestedIDs):
                // Re-fetch the newest saved versions. A remote deletion stays deleted, while a
                // remote edit does not redirect the selected physical can to a backup-ID sibling.
                let requested = Set(requestedIDs)
                cans = stored.filter { requested.contains($0.syncID) }
                tags = []
            case .entireCollection:
                cans = stored
                tags = try transaction.fetch(FetchDescriptor<Tag>())
            }
            guard Set(cans.map(\.syncID)).count == cans.count else {
                throw DeletionError.ambiguousIdentity
            }
            guard !cans.isEmpty || !tags.isEmpty else { return [] }
            let links = try transaction.fetch(FetchDescriptor<PackagingVariantLink>())
            try ExpeditionStore.invalidateAssociations(targeting: cans, context: transaction)

            // Stable processing order also makes cancellation/failure retries independent of the
            // database's unspecified fetch order. Only value snapshots escape the transaction.
            for can in cans.sorted(by: { $0.syncID.uuidString < $1.syncID.uuidString }) {
                try Task.checkCancellation()
                events.append(TrackingActivityEvent(
                    brandID: can.resolvedBrandID, backupID: can.backupID, kind: .deleted,
                    drinkNameSnapshot: can.name, statusRaw: can.status.rawValue
                ))
                thumbnailIDs.append(can.persistentModelID)
                PackagingVariantStore.unassign(can: can, links: links)
                try dependencies.removeGallery(can.syncID, transaction)
                try dependencies.removeVoiceNotes(can.syncID, transaction)
                transaction.delete(can)
                #if DEBUG
                // Only isolated UI-test launches can fail this real pre-save boundary. The
                // one-shot marker survives sheet recreation so the next user retry can succeed.
                try failUITestDeletionOnceIfRequested()
                #endif
            }
            for tag in tags { transaction.delete(tag) }
            try Task.checkCancellation()
            try dependencies.save(transaction)
        } catch {
            transaction.rollback()
            throw error
        }

        // Cache eviction and returned activity occur only after the single commit succeeds.
        // Refresh failures must not turn a committed deletion into a misleading failure/retry.
        for id in thumbnailIDs { dependencies.invalidateThumbnail(id) }
        observedContext.processPendingChanges()
        try? BrandDataMutationCoordinator.refreshObservedModels(in: observedContext)
        _ = try? observedContext.fetch(FetchDescriptor<CanPhotoAttachment>())
        _ = try? observedContext.fetch(FetchDescriptor<CanVoiceNoteAttachment>())
        return events
    }

    #if DEBUG
    private static func failUITestDeletionOnceIfRequested() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["SIPPED_UI_TESTING"] == "1",
              environment["SIPPED_TEST_SESSION_ID"] != nil,
              environment["SIPPED_TEST_CAN_DELETE_FAILURE"] == "once" else { return }
        let key = "canDeletionInjectedFailureConsumed"
        let defaults = SippedProcessDefaults.current
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        throw NSError(domain: "SippedDeletionUITest", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "The deletion could not finish. No drinks were deleted. Please try again."
        ])
    }
    #endif
}
