import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class CanStoryEditSessionTests: XCTestCase {
    func testRemoteChangeDoesNotMakeUntouchedDraftDirtyOrOverwriteIt() throws {
        let fixture = try makeFixture()
        let session = fixture.session
        let opening = session.base.values
        try changeSavedStory("Newer story", in: fixture)

        XCTAssertFalse(session.hasChanges(opening))
        guard case .unchanged = try CanStoryEditStore.save(
            session: session, draft: opening, context: fixture.context,
            saveChanges: { _ in XCTFail("An untouched draft must not save.") }
        ) else { return XCTFail("Expected an unchanged draft.") }
        XCTAssertEqual(try savedCan(in: fixture).story, "Newer story")
    }

    func testStaleStoryFromAnotherContextRequiresReviewWithoutChangingEitherVersion() throws {
        let fixture = try makeFixture()
        let session = fixture.session
        let draft = CanStoryDraft(story: "My draft", sharesAcrossPackagingVariants: false)
        try changeSavedStory("Newer story", in: fixture)

        let latest = try requireConflict(CanStoryEditStore.save(
            session: session, draft: draft, context: fixture.context
        ))
        XCTAssertEqual(latest.values.story, "Newer story")
        XCTAssertEqual(draft.story, "My draft")
        XCTAssertEqual(try savedCan(in: fixture).story, "Newer story")
        XCTAssertEqual(fixture.can.story, "Newer story")
        XCTAssertFalse(fixture.context.hasChanges)
    }

    func testKeepMineRevalidatesTheExactReviewedVersion() throws {
        let fixture = try makeFixture()
        let session = fixture.session
        let draft = CanStoryDraft(story: "My draft", sharesAcrossPackagingVariants: false)
        try changeSavedStory("First remote version", in: fixture)
        let firstReview = try requireConflict(CanStoryEditStore.save(
            session: session, draft: draft, context: fixture.context
        ))

        // Another save while review is open needs a new decision; approval is not an unlimited
        // override of every subsequent version.
        try changeSavedStory("Second remote version", in: fixture)
        let secondReview = try requireConflict(CanStoryEditStore.save(
            session: session, draft: draft, replacing: firstReview, context: fixture.context
        ))
        XCTAssertEqual(secondReview.values.story, "Second remote version")
        XCTAssertEqual(try savedCan(in: fixture).story, "Second remote version")
        guard case .saved = try CanStoryEditStore.save(
            session: session, draft: draft, replacing: secondReview, context: fixture.context
        ) else { return XCTFail("The exact reviewed version should be replaceable.") }
        XCTAssertEqual(try savedCan(in: fixture).story, "My draft")
    }

    func testUseLatestRefreshesAnotherSaveDuringReviewWithoutWritingTheDraft() throws {
        let fixture = try makeFixture()
        let session = fixture.session
        try changeSavedStory("First remote version", in: fixture)
        _ = try requireConflict(CanStoryEditStore.save(
            session: session, draft: editedDraft, context: fixture.context
        ))
        try changeSavedStory("Newest remote version", in: fixture)
        CanStoryEditStore.refreshObservedStories(in: fixture.context)
        XCTAssertEqual(fixture.can.story, "Newest remote version")
        XCTAssertFalse(fixture.context.hasChanges)
        XCTAssertEqual(try savedCan(in: fixture).story, "Newest remote version")
    }

    func testEqualConcurrentStoryNeedsNoWriteOrEditEvent() throws {
        let fixture = try makeFixture()
        let session = fixture.session
        try changeSavedStory("Same final story", in: fixture)
        guard case .unchanged = try CanStoryEditStore.save(
            session: session,
            draft: CanStoryDraft(story: "Same final story", sharesAcrossPackagingVariants: false),
            context: fixture.context,
            saveChanges: { _ in XCTFail("An equal concurrent value must not save.") }
        ) else { return XCTFail("An equal concurrent value is already saved.") }
    }

    func testStorySavePreservesUnrelatedRemoteFieldsAndLegacyFlags() throws {
        let fixture = try makeFixture()
        let session = fixture.session
        let other = ModelContext(fixture.container)
        let current = try XCTUnwrap(other.fetch(FetchDescriptor<Can>()).first)
        current.notes = "Newer notes"
        current.rating = 5
        current.name = "Newer name"
        current.recordMutation()
        try other.saveWithRollback()
        let revision = current.revision

        guard case .saved = try CanStoryEditStore.save(
            session: session,
            draft: CanStoryDraft(story: "  New story\nSecond paragraph.  ", sharesAcrossPackagingVariants: false),
            context: fixture.context
        ) else { return XCTFail("Unrelated changes must not block a story save.") }
        let saved = try savedCan(in: fixture)
        XCTAssertEqual(saved.story, "  New story\nSecond paragraph.  ")
        XCTAssertEqual(saved.notes, "Newer notes")
        XCTAssertEqual(saved.name, "Newer name")
        XCTAssertEqual(saved.rating, 5)
        XCTAssertEqual(saved.revision, revision)
        XCTAssertFalse(saved.hasStory)
    }

    func testDeletingStoryIsAnExplicitSupportedEdit() throws {
        let fixture = try makeFixture()
        guard case .saved = try CanStoryEditStore.save(
            session: fixture.session,
            draft: CanStoryDraft(story: "", sharesAcrossPackagingVariants: false),
            context: fixture.context
        ) else { return XCTFail("A deliberately cleared story must save.") }
        XCTAssertEqual(try savedCan(in: fixture).story, "")
    }

    func testDeletedCanIsNotRecreatedFromItsDraft() throws {
        let fixture = try makeFixture()
        let session = fixture.session
        let other = ModelContext(fixture.container)
        other.delete(try XCTUnwrap(other.fetch(FetchDescriptor<Can>()).first))
        try other.saveWithRollback()
        XCTAssertThrowsError(try CanStoryEditStore.save(
            session: session, draft: editedDraft, context: fixture.context
        )) { error in
            guard case CanStoryEditStore.SaveError.deleted = error else {
                return XCTFail("Expected deletion protection, got \(error).")
            }
        }
        XCTAssertEqual(try ModelContext(fixture.container).fetchCount(FetchDescriptor<Can>()), 0)
    }

    func testDuplicateLegacyBackupIDsStillSaveOnlyTheIntendedCan() throws {
        let fixture = try makeFixture()
        let duplicate = Can(backupID: fixture.can.backupID, name: "Duplicate", story: "Other story")
        fixture.context.insert(duplicate)
        try fixture.context.saveWithRollback()
        _ = try CanStoryEditStore.save(session: fixture.session, draft: editedDraft, context: fixture.context)
        XCTAssertEqual(try savedCan(in: fixture).story, editedDraft.story)
        XCTAssertEqual(duplicate.story, "Other story")
    }

    func testAmbiguousSyncIdentityCannotSelectAnArbitraryRecord() throws {
        let fixture = try makeFixture()
        let session = fixture.session
        fixture.context.insert(Can(syncID: fixture.can.syncID, name: "Duplicate sync identity"))
        try fixture.context.saveWithRollback()
        XCTAssertThrowsError(try CanStoryEditStore.save(
            session: session, draft: editedDraft, context: fixture.context
        )) { error in
            XCTAssertEqual(error as? SippedCanEditPersistenceError, .ambiguousStableIdentity)
        }
    }

    func testSharedStoryChangeRequiresReviewAndKeepMineUpdatesBothPackages() throws {
        let fixture = try makeFixture(shared: true)
        let session = fixture.session
        try changeSavedStory("New family story", in: fixture, shared: true)
        let draft = CanStoryDraft(story: "My family story", sharesAcrossPackagingVariants: true)
        let latest = try requireConflict(CanStoryEditStore.save(
            session: session, draft: draft, context: fixture.context
        ))
        XCTAssertEqual(latest.values.story, "New family story")
        XCTAssertTrue(latest.values.sharesAcrossPackagingVariants)
        _ = try CanStoryEditStore.save(
            session: session, draft: draft, replacing: latest, context: fixture.context
        )
        XCTAssertEqual(fixture.family?.sharedStory, "My family story")
        XCTAssertEqual(fixture.can.story, "My family story")
        XCTAssertEqual(fixture.sibling?.story, "My family story")
    }

    func testRemoteSharingChangeCannotBeSilentlyUndone() throws {
        let fixture = try makeFixture(shared: true)
        let session = fixture.session
        try changeSavedStory("Opening story", in: fixture, shared: false)
        let latest = try requireConflict(CanStoryEditStore.save(
            session: session,
            draft: CanStoryDraft(story: "My story", sharesAcrossPackagingVariants: true),
            context: fixture.context
        ))
        XCTAssertFalse(latest.values.sharesAcrossPackagingVariants)
        XCTAssertNil(fixture.family?.sharedStory)
    }

    func testDisablingSharingKeepsTheSiblingCopy() throws {
        let fixture = try makeFixture(shared: true)
        _ = try CanStoryEditStore.save(session: fixture.session, draft: editedDraft, context: fixture.context)
        XCTAssertNil(fixture.family?.sharedStory)
        XCTAssertEqual(fixture.can.story, editedDraft.story)
        XCTAssertEqual(fixture.sibling?.story, "Opening story")
    }

    func testChangedPackagingScopeCannotRetargetTheDraft() throws {
        let fixture = try makeFixture(shared: true)
        let session = fixture.session
        let links = try fixture.context.fetch(FetchDescriptor<PackagingVariantLink>())
        PackagingVariantStore.unassign(can: fixture.can, links: links)
        try fixture.context.saveWithRollback()
        XCTAssertThrowsError(try CanStoryEditStore.save(
            session: session, draft: editedDraft, context: fixture.context
        )) { error in
            guard case CanStoryEditStore.SaveError.targetChanged = error else {
                return XCTFail("Expected scope protection, got \(error).")
            }
        }
        XCTAssertEqual(fixture.family?.sharedStory, "Opening story")
        XCTAssertEqual(fixture.can.story, "Opening story")
    }

    func testFailedSharedSaveDoesNotLeakAnyProjectionAndCanBeRetried() throws {
        let fixture = try makeFixture(shared: true)
        let session = fixture.session
        let draft = CanStoryDraft(story: "New family story", sharesAcrossPackagingVariants: true)
        XCTAssertThrowsError(try CanStoryEditStore.save(
            session: session, draft: draft, context: fixture.context,
            saveChanges: { _ in throw CocoaError(.fileWriteOutOfSpace) }
        ))
        XCTAssertEqual(fixture.family?.sharedStory, "Opening story")
        XCTAssertEqual(fixture.can.story, "Opening story")
        XCTAssertEqual(fixture.sibling?.story, "Opening story")
        XCTAssertEqual(try savedCan(in: fixture).story, "Opening story")
        XCTAssertFalse(fixture.context.hasChanges)
        _ = try CanStoryEditStore.save(session: session, draft: draft, context: fixture.context)
        XCTAssertEqual(fixture.sibling?.story, "New family story")
    }

    func testAnotherEditorsPendingChangesAreNeitherSavedNorDiscarded() throws {
        let fixture = try makeFixture()
        let session = fixture.session
        fixture.can.notes = "Unfinished note"
        XCTAssertThrowsError(try CanStoryEditStore.save(
            session: session, draft: editedDraft, context: fixture.context
        ))
        XCTAssertEqual(fixture.can.notes, "Unfinished note")
        XCTAssertTrue(fixture.context.hasChanges)
        XCTAssertEqual(try savedCan(in: fixture).notes, "Original notes")
        XCTAssertEqual(try savedCan(in: fixture).story, "Opening story")
    }

    private var editedDraft: CanStoryDraft {
        CanStoryDraft(story: "Edited story", sharesAcrossPackagingVariants: false)
    }

    private struct Fixture {
        let container: ModelContainer
        let context: ModelContext
        let can: Can
        let family: DrinkFamily?
        let sibling: Can?
        var session: CanStoryEditSession { CanStoryEditSession(can: can, family: family) }
    }

    private func makeFixture(shared: Bool = false) throws -> Fixture {
        let container = try SippedStoreConfiguration.makeV10TestContainer()
        let context = container.mainContext
        context.autosaveEnabled = false
        let can = Can(name: "Story drink", brandIDRaw: BrandID.monsterEnergy.rawValue,
                      notes: "Original notes", story: "Opening story", hasStory: false)
        context.insert(can)
        var family: DrinkFamily?
        var sibling: Can?
        if shared {
            let other = Can(name: "Story drink", brandIDRaw: can.brandIDRaw, story: "Opening story")
            context.insert(other)
            let created = try PackagingVariantStore.createFamily(
                id: .user(UUID()), brandID: .monsterEnergy, catalogueDrinkID: nil,
                displayName: can.name, sharedValues: DrinkFamilySharedValues(can: can), context: context
            )
            let variant = try PackagingVariantStore.createVariant(
                family: created, values: PackagingVariantEditableValues(displayLabel: "Original"),
                logicalOrder: 0, context: context
            )
            for record in [can, other] {
                try PackagingVariantStore.assign(
                    can: record, to: variant, family: created,
                    links: context.fetch(FetchDescriptor<PackagingVariantLink>()), context: context
                )
            }
            created.sharedStory = "Opening story"
            family = created
            sibling = other
        }
        try context.saveWithRollback()
        return Fixture(container: container, context: context, can: can, family: family, sibling: sibling)
    }

    private func savedCan(in fixture: Fixture) throws -> Can {
        let context = ModelContext(fixture.container)
        return try XCTUnwrap(context.fetch(FetchDescriptor<Can>()).first { $0.syncID == fixture.can.syncID })
    }

    private func changeSavedStory(_ story: String, in fixture: Fixture, shared: Bool = false) throws {
        // Separate contexts reproduce an already-open editor with stale registered model values.
        let context = ModelContext(fixture.container)
        context.autosaveEnabled = false
        let current = try XCTUnwrap(context.fetch(FetchDescriptor<Can>()).first { $0.syncID == fixture.can.syncID })
        try PackagingVariantStore.updateStory(
            story, for: current, family: context.fetch(FetchDescriptor<DrinkFamily>()).first,
            shareAcrossVariants: shared, links: context.fetch(FetchDescriptor<PackagingVariantLink>()),
            context: context
        )
        try context.saveWithRollback()
    }

    private func requireConflict(_ result: CanStoryEditStore.SaveResult) throws -> CanStoryEditSnapshot {
        guard case .conflict(let latest) = result else {
            XCTFail("A stale story must require explicit review.")
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        return latest
    }
}
