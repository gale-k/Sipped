import Foundation
import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class SettingsTaxonomyIndexTests: XCTestCase {
    func testLegacySettingsTaxonomyBaseline() {
        // The fixture is intentionally dense enough to expose the old per-row relationship scans
        // without depending on a developer's personal store or CloudKit account.
        let fixture = makeRealisticFixture(canCount: 5_000)
        let started = CFAbsoluteTimeGetCurrent()

        let brandCans = fixture.cans.filter { $0.brandIDRaw == fixture.measuredBrandID.rawValue }
        let missingCounts = MissingDataCategory.allCases.map { category in
            category.matchingCans(in: brandCans).count
        }
        let drinkTagUsageTotal = fixture.tags.reduce(into: 0) { total, tag in
            total += fixture.cans.reduce(into: 0) { count, can in
                let isUsed: Bool
                switch tag.kind {
                case .edition:
                    isUsed = can.editionTags.contains { $0.persistentModelID == tag.persistentModelID }
                case .flavour:
                    isUsed = can.flavourTags.contains { $0.persistentModelID == tag.persistentModelID }
                case .special:
                    isUsed = can.specialTags.contains { $0.persistentModelID == tag.persistentModelID }
                }
                if isUsed { count += 1 }
            }
        }
        let contextUsageTotal = fixture.contextNames.reduce(into: 0) { total, name in
            total += fixture.cans.filter { can in
                (can.displayMoodTags + can.displayOccasionTags).contains {
                    $0.compare(name, options: .caseInsensitive) == .orderedSame
                }
            }.count
        }

        let legacyMilliseconds = (CFAbsoluteTimeGetCurrent() - started) * 1_000
        let indexedStarted = CFAbsoluteTimeGetCurrent()
        let indexed = makeIndex(cans: fixture.cans, tags: fixture.tags)
        let indexedMilliseconds = (CFAbsoluteTimeGetCurrent() - indexedStarted) * 1_000
        let legacyText = String(format: "%.3f", legacyMilliseconds)
        let indexedText = String(format: "%.3f", indexedMilliseconds)
        print(
            "SettingsTaxonomy legacy cans=\(fixture.cans.count) tags=\(fixture.tags.count) "
                + "elapsed=\(legacyText)ms indexed=\(indexedText)ms"
        )

        // Non-zero results stop an optimiser or future fixture edit from turning the benchmark into
        // a no-op while the exact category parity is covered by the focused contract tests below.
        XCTAssertGreaterThan(missingCounts.reduce(0, +), 0)
        XCTAssertGreaterThan(drinkTagUsageTotal, 0)
        XCTAssertGreaterThan(contextUsageTotal, 0)
        XCTAssertTrue(indexed.isReady)
        XCTAssertLessThan(
            indexedMilliseconds,
            legacyMilliseconds,
            "A single value-index pass should stay cheaper than the repeated legacy scans."
        )
    }

    func testIndexBenchmarkCoversRealisticCollectionSizesAndRelationshipDensity() {
        for canCount in [30, 300, 1_000] {
            let fixture = makeRealisticFixture(canCount: canCount)
            let relationshipCount = fixture.cans.reduce(into: 0) { count, can in
                // Keep each relationship contribution explicit so the benchmark fixture remains
                // easy for the compiler to type-check as its SwiftData model surface evolves.
                count += can.editionTags.count
                count += can.flavourTags.count
                count += can.specialTags.count
                count += can.displayMoodTags.count
                count += can.displayOccasionTags.count
            }
            let started = CFAbsoluteTimeGetCurrent()
            let snapshot = makeIndex(cans: fixture.cans, tags: fixture.tags)
            let elapsedMilliseconds = (CFAbsoluteTimeGetCurrent() - started) * 1_000

            print(
                "SettingsTaxonomy indexed cans=\(canCount) tags=\(fixture.tags.count) "
                    + "relationships=\(relationshipCount) "
                    + "elapsed=\(String(format: "%.3f", elapsedMilliseconds))ms"
            )
            XCTAssertTrue(snapshot.isReady)
            XCTAssertGreaterThan(relationshipCount, canCount)
            // This ceiling is intentionally broad enough for shared CI while still catching an
            // accidental return to nested per-tag/per-category scans at the accepted 1,000 rows.
            XCTAssertLessThan(elapsedMilliseconds, 1_000)
        }
    }

    func testIndexExactlyMatchesEveryLegacyMissingDataCategory() {
        let fixture = makeRealisticFixture(canCount: 1_000)
        let indexed = makeIndex(cans: fixture.cans, tags: fixture.tags)
        let brandIDs = Set(fixture.cans.map(\.resolvedBrandID))

        for brandID in brandIDs {
            let brandCans = fixture.cans.filter { $0.resolvedBrandID == brandID }
            for category in MissingDataCategory.allCases {
                let expected = category.matchingCans(in: brandCans).map(\.persistentModelID)
                XCTAssertEqual(
                    indexed.missingCanIDs(brandID: brandID, category: category),
                    expected,
                    "Indexed \(category.rawValue) membership must match the established rule."
                )
            }
        }

        XCTAssertFalse(indexed.missingRows(
            brandID: fixture.measuredBrandID,
            showsStories: false
        ).contains { $0.category == .story })
    }

    func testIndexPreservesTagOwnershipRoleUsageAndContextSemantics() {
        let alpha = BrandID(rawValue: "taxonomy-alpha")
        let beta = BrandID(rawValue: "taxonomy-beta")
        let alphaEdition = Tag(name: "Original", kind: .edition, brandIDRaw: alpha.rawValue)
        let betaEdition = Tag(name: "Original", kind: .edition, brandIDRaw: beta.rawValue)
        let globalSpecial = Tag(name: "Import", kind: .special)
        let malformedSpecial = Tag(
            name: "Scoped Special",
            kind: .special,
            brandIDRaw: alpha.rawValue
        )
        let alphaDrink = Can(
            name: "Alpha",
            brandIDRaw: alpha.rawValue,
            status: .drank,
            occasionTags: ["Study"],
            moodTags: ["FOCUSED", "focused"],
            editionTags: [alphaEdition],
            specialTags: [globalSpecial]
        )
        // A malformed cross-brand relationship still counts for the exact role, matching the old
        // delete-warning scan rather than inferring ownership from either record's brand.
        let betaDrink = Can(
            name: "Beta",
            brandIDRaw: beta.rawValue,
            status: .drank,
            editionTags: [alphaEdition]
        )
        let tags = [alphaEdition, betaEdition, globalSpecial, malformedSpecial]
        let indexed = makeIndex(cans: [alphaDrink, betaDrink], tags: tags)

        XCTAssertEqual(indexed.tagIDs(kind: .edition, brandID: alpha), [alphaEdition.persistentModelID])
        XCTAssertEqual(indexed.tagIDs(kind: .edition, brandID: beta), [betaEdition.persistentModelID])
        XCTAssertEqual(indexed.tagIDs(kind: .special, brandID: alpha), [globalSpecial.persistentModelID])
        XCTAssertFalse(indexed.tagIDs(kind: .special, brandID: alpha).contains(
            malformedSpecial.persistentModelID
        ))
        XCTAssertEqual(
            indexed.usageCount(tagID: alphaEdition.persistentModelID, kind: .edition),
            2
        )
        XCTAssertEqual(indexed.contextUsageCount(name: "Focused", kind: .mood), 1)
        XCTAssertEqual(indexed.contextUsageCount(name: "focused", kind: .occasion), 0)
        XCTAssertEqual(indexed.contextUsageCount(name: "study", kind: .occasion), 1)
        XCTAssertEqual(indexed.ownedTagBrandIDs, [alpha, beta])
    }

    func testDuplicateSyncIDsRemainSeparateMissingDataRows() {
        let sharedSyncID = UUID()
        let brandID = BrandID(rawValue: "taxonomy-duplicates")
        let first = Can(
            syncID: sharedSyncID,
            name: "Duplicate A",
            brandIDRaw: brandID.rawValue,
            status: .drank
        )
        let second = Can(
            syncID: sharedSyncID,
            name: "Duplicate B",
            brandIDRaw: brandID.rawValue,
            status: .drank
        )
        let indexed = makeIndex(cans: [first, second], tags: [])

        XCTAssertNotEqual(first.persistentModelID, second.persistentModelID)
        XCTAssertEqual(
            indexed.missingCanIDs(brandID: brandID, category: .image),
            [first.persistentModelID, second.persistentModelID]
        )
    }

    func testStoreReusesWarmIndexAndAppliesFieldDeltasWithoutAnotherPass() async throws {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let context = ModelContext(container)
        let alpha = BrandID(rawValue: "taxonomy-live-alpha")
        let beta = BrandID(rawValue: "taxonomy-live-beta")
        let edition = Tag(name: "Zulu", kind: .edition, brandIDRaw: alpha.rawValue)
        let flavour = Tag(name: "Citrus", kind: .flavour, brandIDRaw: alpha.rawValue)
        let can = Can(
            name: "Live Can",
            brandIDRaw: alpha.rawValue,
            status: .drank,
            story: "",
            editionTags: [edition]
        )
        context.insert(edition)
        context.insert(flavour)
        context.insert(can)
        try context.save()

        let store = SettingsTaxonomyIndexStore()
        await synchronize(store, cans: [can], tags: [edition, flavour])
        XCTAssertEqual(store.indexedPassCount, 1)
        XCTAssertEqual(
            store.snapshot.missingCanIDs(brandID: alpha, category: .story),
            [can.persistentModelID]
        )

        // An equivalent request is a true warm hit and does not construct another indexed pass.
        await synchronize(store, cans: [can], tags: [edition, flavour])
        XCTAssertEqual(store.indexedPassCount, 1)

        can.hasStory = false
        try context.save()
        await waitUntil { store.incrementalUpdateCount >= 1 }
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: alpha, category: .story).isEmpty)

        can.hasStory = true
        try context.save()
        await waitUntil { store.incrementalUpdateCount >= 2 }
        XCTAssertEqual(
            store.snapshot.missingCanIDs(brandID: alpha, category: .story),
            [can.persistentModelID]
        )

        // One observation callback captures the final transaction and incrementally updates every
        // affected category, relationship count and context count without another indexed pass.
        can.story = "Now complete"
        can.notes = "Tasting note"
        can.rating = 4
        can.displayMoodTags = ["Focused"]
        can.flavourTags = [flavour]
        can.editionTags = []
        _ = can.replacePhotoData(with: Data([0x1]))
        try context.save()
        await waitUntil { store.incrementalUpdateCount >= 3 }
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: alpha, category: .story).isEmpty)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: alpha, category: .notes).isEmpty)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: alpha, category: .rating).isEmpty)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: alpha, category: .contextTags).isEmpty)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: alpha, category: .flavourTags).isEmpty)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: alpha, category: .image).isEmpty)
        XCTAssertEqual(
            store.snapshot.missingCanIDs(brandID: alpha, category: .originMarket),
            [can.persistentModelID]
        )
        XCTAssertEqual(store.snapshot.contextUsageCount(name: "focused", kind: .mood), 1)
        XCTAssertEqual(
            store.snapshot.usageCount(tagID: flavour.persistentModelID, kind: .flavour),
            1
        )
        XCTAssertEqual(store.indexedPassCount, 1)

        can.brandIDRaw = beta.rawValue
        try context.save()
        await waitUntil { store.incrementalUpdateCount >= 4 }
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: alpha, category: .originMarket).isEmpty)
        XCTAssertEqual(
            store.snapshot.missingCanIDs(brandID: beta, category: .originMarket),
            [can.persistentModelID]
        )
        // Looking up another brand consumes the same all-brand revision and performs no work.
        XCTAssertEqual(store.indexedPassCount, 1)

        edition.name = "Alpha"
        try context.save()
        await waitUntil { store.incrementalUpdateCount >= 5 }
        XCTAssertEqual(
            store.snapshot.tagIDs(kind: .edition, brandID: alpha),
            [edition.persistentModelID]
        )
        XCTAssertEqual(store.indexedPassCount, 1)

        context.delete(flavour)
        try context.save()
        await synchronize(store, cans: [can], tags: [edition])
        XCTAssertEqual(
            store.snapshot.missingCanIDs(brandID: beta, category: .flavourTags),
            [can.persistentModelID]
        )
        XCTAssertEqual(store.indexedPassCount, 2)
    }

    func testMembershipReplacementWithSameSyncIDForcesOneNewPass() async throws {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let context = ModelContext(container)
        let brandID = BrandID(rawValue: "taxonomy-replacement")
        let sharedSyncID = UUID()
        let original = Can(
            syncID: sharedSyncID,
            name: "Original",
            brandIDRaw: brandID.rawValue,
            status: .drank
        )
        context.insert(original)
        try context.save()

        let store = SettingsTaxonomyIndexStore()
        await synchronize(store, cans: [original], tags: [])
        let originalID = original.persistentModelID
        context.delete(original)
        try context.save()
        let replacement = Can(
            syncID: sharedSyncID,
            name: "Replacement",
            brandIDRaw: brandID.rawValue,
            status: .drank
        )
        context.insert(replacement)
        try context.save()

        await synchronize(store, cans: [replacement], tags: [])

        XCTAssertNotEqual(originalID, replacement.persistentModelID)
        XCTAssertEqual(store.indexedPassCount, 2)
        XCTAssertEqual(
            store.snapshot.missingCanIDs(brandID: brandID, category: .image),
            [replacement.persistentModelID]
        )
    }

    func testSecondaryContextInsertionIsDetectedWithoutViewOwnedSaveCallbacks() async throws {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let mainContext = ModelContext(container)
        let store = SettingsTaxonomyIndexStore()
        store.bindPrimaryContext(mainContext)
        await synchronize(store, cans: [], tags: [])
        XCTAssertEqual(store.indexedPassCount, 1)

        let brandID = BrandID(rawValue: "taxonomy-secondary-context")
        let secondaryContext = ModelContext(container)
        secondaryContext.insert(Can(
            name: "Cloud-style insert",
            brandIDRaw: brandID.rawValue,
            status: .drank
        ))
        try secondaryContext.save()

        // Restore and CloudKit paths save through a different context. Fetching the settled
        // membership mirrors the parent @Query update and must be sufficient to invalidate cache.
        mainContext.processPendingChanges()
        let cans = try mainContext.fetch(FetchDescriptor<Can>())
        await synchronize(store, cans: cans, tags: [])

        XCTAssertEqual(store.indexedPassCount, 2)
        XCTAssertEqual(
            store.snapshot.missingCanIDs(brandID: brandID, category: .image),
            cans.map(\.persistentModelID)
        )
    }

    func testSecondaryContextSameRecordUpdatesInvalidateFieldsTagsAndPhotoPresence() async throws {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let mainContext = ModelContext(container)
        let brandID = BrandID(rawValue: "taxonomy-secondary-update")
        let movedBrandID = BrandID(rawValue: "taxonomy-secondary-moved")
        let canSyncID = UUID()
        let tagSyncID = UUID()
        let can = Can(
            syncID: canSyncID,
            name: "Needs details",
            brandIDRaw: brandID.rawValue,
            status: .drank
        )
        let tag = Tag(
            syncID: tagSyncID,
            name: "Zulu",
            kind: .edition,
            brandIDRaw: brandID.rawValue
        )
        mainContext.insert(can)
        mainContext.insert(tag)
        try mainContext.save()

        let store = SettingsTaxonomyIndexStore()
        store.bindPrimaryContext(mainContext)
        await synchronize(store, cans: [can], tags: [tag])
        XCTAssertEqual(store.indexedPassCount, 1)
        XCTAssertEqual(
            store.snapshot.missingCanIDs(brandID: brandID, category: .image),
            [can.persistentModelID]
        )

        let secondaryContext = ModelContext(container)
        let secondaryCan = try XCTUnwrap(
            secondaryContext.fetch(FetchDescriptor<Can>()).first { $0.syncID == canSyncID }
        )
        let secondaryTag = try XCTUnwrap(
            secondaryContext.fetch(FetchDescriptor<Tag>()).first { $0.syncID == tagSyncID }
        )
        secondaryCan.name = "Complete details"
        secondaryCan.rating = 5
        secondaryCan.notes = "Done"
        secondaryCan.story = "Done"
        secondaryCan.displayMoodTags = ["Focused"]
        // Simulate Cloud hydration, which can update external storage without using the UI helper
        // that rotates photoRevision.
        secondaryCan.photoData = Data([0x1, 0x2])
        secondaryTag.name = "Alpha"
        secondaryTag.brandIDRaw = movedBrandID.rawValue
        try secondaryContext.save()

        mainContext.processPendingChanges()
        let refreshedCans = try mainContext.fetch(FetchDescriptor<Can>())
        let refreshedTags = try mainContext.fetch(FetchDescriptor<Tag>())
        await synchronize(store, cans: refreshedCans, tags: refreshedTags)

        XCTAssertEqual(store.indexedPassCount, 2)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: brandID, category: .image).isEmpty)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: brandID, category: .rating).isEmpty)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: brandID, category: .notes).isEmpty)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: brandID, category: .story).isEmpty)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: brandID, category: .contextTags).isEmpty)
        XCTAssertTrue(store.snapshot.tagIDs(kind: .edition, brandID: brandID).isEmpty)
        XCTAssertEqual(
            store.snapshot.tagIDs(kind: .edition, brandID: movedBrandID),
            [tag.persistentModelID]
        )
    }

    func testCancelledOlderPassCannotPublishAfterGenerationAdvances() async throws {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let context = ModelContext(container)
        let brandID = BrandID(rawValue: "taxonomy-stale-pass")
        let cans = (0..<400).map { index in
            Can(name: "Can \(index)", brandIDRaw: brandID.rawValue, status: .drank)
        }
        for can in cans { context.insert(can) }
        try context.save()

        let store = SettingsTaxonomyIndexStore()
        store.bindPrimaryContext(context)
        let staleRequest = store.synchronizationRequest(canCount: cans.count, tagCount: 0)
        let staleTask = Task { @MainActor in
            await store.synchronize(
                cans: cans,
                tags: [],
                photoRecordIDs: [],
                request: staleRequest
            )
        }
        await Task.yield()
        store.invalidateAfterExternalStoreCommit()
        await staleTask.value

        XCTAssertFalse(store.snapshot.isReady)
        XCTAssertEqual(store.indexedPassCount, 0)
        await synchronize(store, cans: cans, tags: [])
        XCTAssertTrue(store.snapshot.isReady)
        XCTAssertEqual(store.indexedPassCount, 1)
    }

    func testInvalidatedObserversCannotRepublishBeforeTheReplacementPass() async throws {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let context = ModelContext(container)
        let brandID = BrandID(rawValue: "taxonomy-invalidated-observer")
        let can = Can(
            name: "Observed",
            brandIDRaw: brandID.rawValue,
            status: .drank,
            story: ""
        )
        context.insert(can)
        try context.save()

        let store = SettingsTaxonomyIndexStore()
        store.bindPrimaryContext(context)
        await synchronize(store, cans: [can], tags: [])
        XCTAssertTrue(store.snapshot.isReady)

        store.invalidateAfterExternalStoreCommit()
        let firstPendingRequest = store.synchronizationRequest(canCount: 1, tagCount: 0)
        store.invalidateAfterExternalStoreCommit()
        XCTAssertEqual(
            store.synchronizationRequest(canCount: 1, tagCount: 0),
            firstPendingRequest,
            "Duplicate restore signals should coalesce into one pending generation."
        )

        // The retained observer can receive a queued callback after invalidation, but the old
        // generation must remain non-authoritative until a complete replacement pass publishes.
        can.story = "Late callback"
        try context.save()
        for _ in 0..<8 { await Task.yield() }
        XCTAssertFalse(store.snapshot.isReady)

        await synchronize(store, cans: [can], tags: [])
        XCTAssertTrue(store.snapshot.isReady)
        XCTAssertEqual(store.indexedPassCount, 2)
        XCTAssertTrue(store.snapshot.missingCanIDs(brandID: brandID, category: .story).isEmpty)
    }

    func testSaveFromAnotherContainerDoesNotInvalidateTheMountedIndex() async throws {
        let mountedContainer = try SippedStoreConfiguration.makeV4TestContainer()
        let mountedContext = ModelContext(mountedContainer)
        let mountedCan = Can(name: "Mounted", status: .drank)
        mountedContext.insert(mountedCan)
        try mountedContext.save()

        let store = SettingsTaxonomyIndexStore()
        store.bindPrimaryContext(mountedContext)
        await synchronize(store, cans: [mountedCan], tags: [])
        let settledRequest = store.synchronizationRequest(canCount: 1, tagCount: 0)

        let unrelatedContainer = try SippedStoreConfiguration.makeV4TestContainer()
        let unrelatedContext = ModelContext(unrelatedContainer)
        unrelatedContext.insert(Can(name: "Recovery container", status: .drank))
        try unrelatedContext.save()
        for _ in 0..<8 { await Task.yield() }

        XCTAssertTrue(store.snapshot.isReady)
        XCTAssertEqual(store.synchronizationRequest(canCount: 1, tagCount: 0), settledRequest)
        XCTAssertEqual(store.indexedPassCount, 1)
    }

    func testSecondaryContextDeletionAndRelationshipRewireRemoveOldContributions() async throws {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let mainContext = ModelContext(container)
        let brandID = BrandID(rawValue: "taxonomy-secondary-delete")
        let flavour = Tag(name: "Citrus", kind: .flavour, brandIDRaw: brandID.rawValue)
        let deletedCan = Can(
            name: "Delete me",
            brandIDRaw: brandID.rawValue,
            status: .drank,
            moodTags: ["Focused"],
            flavourTags: [flavour]
        )
        let survivingCan = Can(
            name: "Keep me",
            brandIDRaw: brandID.rawValue,
            status: .drank,
            flavourTags: [flavour]
        )
        mainContext.insert(flavour)
        mainContext.insert(deletedCan)
        mainContext.insert(survivingCan)
        try mainContext.save()

        let store = SettingsTaxonomyIndexStore()
        store.bindPrimaryContext(mainContext)
        await synchronize(store, cans: [deletedCan, survivingCan], tags: [flavour])
        XCTAssertEqual(
            store.snapshot.usageCount(tagID: flavour.persistentModelID, kind: .flavour),
            2
        )
        XCTAssertEqual(store.snapshot.contextUsageCount(name: "focused", kind: .mood), 1)

        let secondaryContext = ModelContext(container)
        let secondaryCans = try secondaryContext.fetch(FetchDescriptor<Can>())
        let secondaryFlavour = try XCTUnwrap(
            secondaryContext.fetch(FetchDescriptor<Tag>()).first
        )
        let secondaryDeletedCan = try XCTUnwrap(
            secondaryCans.first { $0.name == "Delete me" }
        )
        secondaryContext.delete(secondaryDeletedCan)
        secondaryContext.delete(secondaryFlavour)
        try secondaryContext.save()

        mainContext.processPendingChanges()
        let refreshedCans = try mainContext.fetch(FetchDescriptor<Can>())
        let refreshedTags = try mainContext.fetch(FetchDescriptor<Tag>())
        await synchronize(store, cans: refreshedCans, tags: refreshedTags)

        XCTAssertEqual(store.indexedPassCount, 2)
        XCTAssertNil(store.can(for: deletedCan.persistentModelID))
        XCTAssertNil(store.tag(for: flavour.persistentModelID))
        XCTAssertEqual(store.snapshot.contextUsageCount(name: "focused", kind: .mood), 0)
        XCTAssertEqual(
            store.snapshot.missingCanIDs(brandID: brandID, category: .flavourTags),
            refreshedCans.map(\.persistentModelID)
        )
    }

    func testProductionBackupReplacementPublishesOneSettledIndexPass() async throws {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let context = ModelContext(container)
        let brandID = BrandID.monsterEnergy
        let stableSyncID = UUID()
        let stableBackupID = UUID()
        let oldTag = Tag(
            name: "Old flavour",
            kind: .flavour,
            brandIDRaw: brandID.rawValue
        )
        let existing = Can(
            syncID: stableSyncID,
            backupID: stableBackupID,
            name: "Old value",
            brandIDRaw: brandID.rawValue,
            status: .drank,
            flavourTags: [oldTag]
        )
        let absentInArchive = Can(
            name: "Delete inside selected scope",
            brandIDRaw: brandID.rawValue,
            status: .drank
        )
        let outsideScope = Can(
            name: "Preserve outside selected scope",
            brandIDRaw: "taxonomy-restore-other-brand",
            status: .drank
        )
        context.insert(oldTag)
        context.insert(existing)
        context.insert(absentInArchive)
        context.insert(outsideScope)
        try context.save()

        let existingPersistentID = existing.persistentModelID
        let absentPersistentID = absentInArchive.persistentModelID
        let oldTagPersistentID = oldTag.persistentModelID
        let store = SettingsTaxonomyIndexStore()
        store.bindPrimaryContext(context)
        await synchronize(
            store,
            cans: [existing, absentInArchive, outsideScope],
            tags: [oldTag]
        )
        let passesBeforeRestore = store.indexedPassCount

        let replacementTag = Tag(
            name: "Replacement flavour",
            kind: .flavour,
            brandIDRaw: brandID.rawValue
        )
        let replacementEdition = Tag(
            name: "Replacement edition",
            kind: .edition,
            brandIDRaw: brandID.rawValue
        )
        let replacement = Can(
            syncID: stableSyncID,
            backupID: stableBackupID,
            name: "Restored value",
            brandIDRaw: brandID.rawValue,
            status: .drank,
            notes: "Restored note",
            story: "Restored story",
            rating: 5,
            photoData: Data([0x9, 0x9]),
            moodTags: ["Focused"],
            flavourTags: [replacementTag],
            editionTags: [replacementEdition]
        )
        let snapshot = CollectionExporter.makeSnapshot(
            from: [replacement],
            tags: [replacementTag, replacementEdition],
            selection: .selectedBrand(brandID)
        )
        let archiveURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("taxonomy-restore-\(UUID().uuidString).zip")
        try CollectionExporter.makeZipData(snapshot: snapshot, version: 15)
            .write(to: archiveURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        // Exercise the same portable analysis, commit and post-commit invalidation sequence as
        // Settings rather than approximating restore with direct test-context mutations.
        let currentCans = [existing, absentInArchive, outsideScope]
        let analysis = try await analyseBackup(
            archiveURL,
            existingCans: currentCans,
            existingTags: [oldTag]
        )
        let plan = try analysis.makeCommitPlan(
            replacingIDs: [],
            replacingExpeditionPackIDs: [],
            mode: .replace
        )
        _ = try await BackupRestorer.commitInBackground(plan, container: container)
        context.processPendingChanges()
        store.invalidateAfterExternalStoreCommit()

        let restoredCans = try context.fetch(FetchDescriptor<Can>())
        let restoredTags = try context.fetch(FetchDescriptor<Tag>())
        await synchronize(store, cans: restoredCans, tags: restoredTags)
        // An unchanged warm request must reuse the settled restore revision without a second pass.
        await synchronize(store, cans: restoredCans, tags: restoredTags)

        XCTAssertTrue(store.snapshot.isReady)
        XCTAssertEqual(store.indexedPassCount, passesBeforeRestore + 1)
        XCTAssertNil(store.can(for: absentPersistentID))
        XCTAssertNil(store.tag(for: oldTagPersistentID))
        let restored = try XCTUnwrap(restoredCans.first { $0.syncID == stableSyncID })
        XCTAssertEqual(restored.persistentModelID, existingPersistentID)
        let restoredTag = try XCTUnwrap(restoredTags.first { $0.name == "Replacement flavour" })
        XCTAssertEqual(
            store.snapshot.tagIDs(kind: .flavour, brandID: brandID),
            [restoredTag.persistentModelID]
        )
        XCTAssertEqual(
            store.snapshot.usageCount(
                tagID: restoredTag.persistentModelID,
                kind: .flavour
            ),
            1
        )
        for category in MissingDataCategory.allCases {
            XCTAssertFalse(
                store.snapshot.missingCanIDs(brandID: brandID, category: category)
                    .contains(restored.persistentModelID)
            )
        }
        XCTAssertNotNil(restoredCans.first { $0.persistentModelID == outsideScope.persistentModelID })
    }

    private struct Fixture {
        let cans: [Can]
        let tags: [Tag]
        let contextNames: [String]
        let measuredBrandID: BrandID
    }

    private func makeIndex(
        cans: [Can],
        tags: [Tag]
    ) -> SettingsTaxonomyIndexSnapshot {
        SettingsTaxonomyIndexBuilder.build(
            cans: cans.map {
                SettingsTaxonomyCanValue(can: $0, hasPhoto: $0.photoData != nil)
            },
            tags: tags.map(SettingsTaxonomyTagValue.init(tag:))
        )
    }

    private func synchronize(
        _ store: SettingsTaxonomyIndexStore,
        cans: [Can],
        tags: [Tag]
    ) async {
        if let context = cans.first?.modelContext ?? tags.first?.modelContext {
            store.bindPrimaryContext(context)
        }
        // Save notifications cross back to MainActor asynchronously. Mirror SwiftUI's task(id:)
        // restart by yielding for that event and retrying if it advances the store generation.
        for _ in 0..<8 {
            await Task.yield()
            let request = store.synchronizationRequest(
                canCount: cans.count,
                tagCount: tags.count
            )
            await store.synchronize(
                cans: cans,
                tags: tags,
                photoRecordIDs: Set(cans.filter { $0.photoData != nil }.map(\.persistentModelID)),
                request: request
            )
            await Task.yield()
            let latest = store.synchronizationRequest(
                canCount: cans.count,
                tagCount: tags.count
            )
            if latest == request, !store.needsSynchronization(for: latest) { return }
        }
        XCTFail("Taxonomy index did not settle after save-driven task restarts.")
    }

    private func analyseBackup(
        _ archiveURL: URL,
        existingCans: [Can],
        existingTags: [Tag]
    ) async throws -> BackupRestoreAnalysis {
        let session = try await BackupRestoreAnalysisSession.capture(
            existingCans: existingCans,
            existingExpeditionPacks: [],
            existingExpeditionAssociations: [],
            existingTags: existingTags
        )
        let input = session.input
        let prepared = try await Task.detached(priority: .userInitiated) {
            try BackupRestorer.prepareAnalysis(at: archiveURL, input: input)
        }.value
        return try await session.materializeResponsively(
            prepared,
            currentCans: existingCans,
            currentExpeditionPacks: [],
            currentExpeditionAssociations: [],
            currentTags: existingTags
        )
    }

    private func waitUntil(
        _ condition: @MainActor () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for _ in 0..<200 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("Timed out waiting for the indexed observation update.", file: file, line: line)
    }

    private func makeRealisticFixture(canCount: Int) -> Fixture {
        let brandIDs = [BrandID(rawValue: "taxonomy-a"), BrandID(rawValue: "taxonomy-b")]
        var tags: [Tag] = []
        var editionsByBrand: [BrandID: [Tag]] = [:]
        var flavoursByBrand: [BrandID: [Tag]] = [:]

        for brandID in brandIDs {
            let editions = (0..<60).map {
                Tag(name: "Edition \($0)", kind: .edition, brandIDRaw: brandID.rawValue)
            }
            let flavours = (0..<60).map {
                Tag(name: "Flavour \($0)", kind: .flavour, brandIDRaw: brandID.rawValue)
            }
            editionsByBrand[brandID] = editions
            flavoursByBrand[brandID] = flavours
            tags.append(contentsOf: editions)
            tags.append(contentsOf: flavours)
        }
        let specials = (0..<40).map { Tag(name: "Special \($0)", kind: .special) }
        tags.append(contentsOf: specials)

        let contextNames = (0..<20).map { "Context \($0)" }
        let cans = (0..<canCount).map { index in
            let brandID = brandIDs[index % brandIDs.count]
            let editions = editionsByBrand[brandID] ?? []
            let flavours = flavoursByBrand[brandID] ?? []
            return Can(
                name: String(format: "Drink %05d", index),
                brandIDRaw: brandID.rawValue,
                status: index.isMultiple(of: 5) ? .bought : .drank,
                notes: index.isMultiple(of: 7) ? "" : "Tasting note",
                story: index.isMultiple(of: 11) ? "" : "Printed story",
                rating: index.isMultiple(of: 3) ? 0 : 4,
                photoData: index.isMultiple(of: 4) ? nil : Data([0x1]),
                occasionTags: index.isMultiple(of: 6) ? [] : [contextNames[index % contextNames.count]],
                moodTags: index.isMultiple(of: 8) ? [] : [contextNames[(index + 3) % contextNames.count]],
                flavourTags: flavours.isEmpty ? [] : [
                    flavours[index % flavours.count],
                    flavours[(index + 1) % flavours.count]
                ],
                editionTags: editions.isEmpty ? [] : [editions[index % editions.count]],
                specialTags: [specials[index % specials.count]]
            )
        }

        return Fixture(
            cans: cans,
            tags: tags,
            contextNames: contextNames,
            measuredBrandID: brandIDs[0]
        )
    }
}
