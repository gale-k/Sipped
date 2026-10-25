import Foundation
import SwiftData

// Text and sharing form one edit: changing either may replace the family's canonical story.
nonisolated struct CanStoryDraft: Equatable {
    var story: String
    var sharesAcrossPackagingVariants: Bool
}

nonisolated struct CanStoryEditSnapshot: Equatable {
    let brandIDRaw: String
    let familySyncID: UUID?
    let values: CanStoryDraft

    @MainActor
    init(can: Can, family: DrinkFamily?) {
        brandIDRaw = can.brandIDRaw
        familySyncID = family?.syncID
        values = CanStoryDraft(
            story: family?.sharedStory ?? can.story,
            sharesAcrossPackagingVariants: family?.sharedStory != nil
        )
    }

    func hasSameTarget(as other: Self) -> Bool {
        brandIDRaw == other.brandIDRaw && familySyncID == other.familySyncID
    }
}

// The opening snapshot stays detached from live models. A remote edit must not make an untouched
// draft look locally changed, and story comparisons cannot rely on the unrelated Can revision.
nonisolated struct CanStoryEditSession {
    let syncID: UUID
    let base: CanStoryEditSnapshot

    @MainActor
    init(can: Can, family: DrinkFamily?) {
        syncID = can.syncID
        base = CanStoryEditSnapshot(can: can, family: family)
    }

    func hasChanges(_ draft: CanStoryDraft) -> Bool {
        draft != base.values
    }
}

@MainActor
enum CanStoryEditStore {
    enum SaveResult {
        case unchanged
        case saved(TrackingActivityEvent)
        case conflict(CanStoryEditSnapshot)
    }

    enum SaveError: LocalizedError {
        case deleted
        case targetChanged
        case unsavedChanges

        var errorDescription: String? {
            switch self {
            case .deleted:
                "This can was deleted while you were editing. Your draft has been kept, but the deleted can will not be recreated."
            case .targetChanged:
                "This can's brand or packaging family changed while you were editing. Your draft has been kept. Reopen the story editor to review where it will be saved."
            case .unsavedChanges:
                "Finish saving the current changes before saving this story. Your draft has been kept."
            }
        }
    }

    static func save(
        session: CanStoryEditSession,
        draft: CanStoryDraft,
        replacing reviewed: CanStoryEditSnapshot? = nil,
        context: ModelContext,
        saveChanges: (ModelContext) throws -> Void = { try $0.saveWithRollback() }
    ) throws -> SaveResult {
        guard session.hasChanges(draft) else { return .unchanged }
        // A private context reads the newest saved row and keeps failed family projections out of
        // the observed models. It must not commit or discard another editor's unfinished changes.
        guard !context.hasChanges else { throw SaveError.unsavedChanges }
        let transaction = ModelContext(context.container)
        transaction.autosaveEnabled = false
        let syncID = session.syncID
        let matches = try transaction.fetch(FetchDescriptor<Can>(
            predicate: #Predicate { $0.syncID == syncID }
        ))
        guard matches.count <= 1 else { throw SippedCanEditPersistenceError.ambiguousStableIdentity }
        guard let current = matches.first else { throw SaveError.deleted }

        // Resolve the current graph instead of saving through the editor's captured links/family.
        let links = try transaction.fetch(FetchDescriptor<PackagingVariantLink>())
        let families = try transaction.fetch(FetchDescriptor<DrinkFamily>())
        let variants = try transaction.fetch(FetchDescriptor<PackagingVariant>())
        let family: DrinkFamily?
        if case .resolved = PackagingVariantStore.resolve(
            can: current, families: families, variants: variants, links: links
        ), let link = PackagingVariantStore.activeLink(for: current, links: links) {
            family = PackagingVariantStore.canonicalFamily(id: link.familyID, families: families)
        } else {
            family = nil
        }
        let latest = CanStoryEditSnapshot(can: current, family: family)
        guard latest.hasSameTarget(as: session.base) else { throw SaveError.targetChanged }
        defer { refreshObservedStories(in: context) }
        guard latest.values != draft else { return .unchanged }

        // Keep Mine authorises only the exact saved values shown in the review. A later change
        // opens another review, even when the person already approved an earlier overwrite.
        if latest != (reviewed ?? session.base) { return .conflict(latest) }

        do {
            try PackagingVariantStore.updateStory(
                draft.story, for: current, family: family,
                shareAcrossVariants: draft.sharesAcrossPackagingVariants,
                links: links, context: transaction
            )
            try saveChanges(transaction)
        } catch {
            transaction.rollback()
            throw error
        }
        return .saved(TrackingActivityEvent(
            brandID: current.resolvedBrandID, backupID: current.backupID, kind: .edited,
            drinkNameSnapshot: current.name, statusRaw: current.status.rawValue
        ))
    }

    static func refreshObservedStories(in context: ModelContext) {
        // Re-fetch on Use Latest as well as after save: another context may have committed again
        // while review was open. This updates retained display models without writing the draft.
        // Refresh failure must not turn an already committed save into a reported failure.
        _ = try? context.fetch(FetchDescriptor<DrinkFamily>())
        _ = try? context.fetch(FetchDescriptor<Can>())
    }
}
