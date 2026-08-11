import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class BackupRestoreResponsivenessTests: XCTestCase {
    func testLargeV15AnalysisKeepsMainActorResponsive() async throws {
        let snapshot = CollectionExporter.makeSnapshot(
            from: makeCans(count: 1_000, prefix: "Analysis"),
            tags: []
        )
        let archiveURL = try writeArchive(snapshot: snapshot, version: 15)
        defer { try? FileManager.default.removeItem(at: archiveURL) }
        let session = BackupRestoreAnalysisSession(
            existingCans: [],
            existingExpeditionPacks: [],
            existingExpeditionAssociations: []
        )
        let input = session.input
        let heartbeat = MainActorDeliveryHeartbeat()
        let ticker = startHeartbeat(heartbeat)
        try await Task.sleep(for: .milliseconds(15))
        heartbeat.reset()

        let startedAt = CFAbsoluteTimeGetCurrent()
        let worker = Task.detached(priority: .userInitiated) {
            try BackupRestorer.prepareAnalysis(at: archiveURL, input: input)
        }
        let prepared = try await worker.value
        let duration = milliseconds(since: startedAt)
        ticker.cancel()
        await ticker.value
        logAuditMeasurement(
            phase: "analysis",
            records: 1_000,
            duration: duration,
            heartbeat: heartbeat
        )

        XCTAssertEqual(prepared.newCans.count, 1_000)
        XCTAssertGreaterThan(heartbeat.deliveryCount, 0)
        XCTAssertLessThan(
            heartbeat.maximumDeliveryLatencyMilliseconds,
            75,
            "Detached archive work must not recreate the baseline 100+ ms MainActor stall."
        )
    }

    func testLargeRecoverySnapshotKeepsMainActorResponsive() async throws {
        let cans = makeCans(count: 2_500, prefix: "Recovery")
        let heartbeat = MainActorDeliveryHeartbeat()
        let ticker = startHeartbeat(heartbeat)
        try await Task.sleep(for: .milliseconds(15))
        heartbeat.reset()

        let startedAt = CFAbsoluteTimeGetCurrent()
        let snapshot = try await CollectionExporter.makeSnapshotResponsively(
            from: cans,
            tags: []
        )
        let duration = milliseconds(since: startedAt)
        ticker.cancel()
        await ticker.value
        logAuditMeasurement(
            phase: "recovery_snapshot",
            records: 2_500,
            duration: duration,
            heartbeat: heartbeat
        )

        XCTAssertEqual(snapshot.cans.count, 2_500)
        XCTAssertGreaterThan(heartbeat.deliveryCount, 3)
        XCTAssertLessThan(
            heartbeat.maximumDeliveryLatencyMilliseconds,
            75,
            "Recovery capture must yield instead of blocking one animation frame for the collection."
        )
    }

    func testPrivateRestoreIsInvisibleUntilOneResponsiveCommit() async throws {
        let snapshot = CollectionExporter.makeSnapshot(
            from: makeCans(count: 1_000, prefix: "Commit"),
            tags: []
        )
        let archiveURL = try writeArchive(snapshot: snapshot, version: 15)
        defer { try? FileManager.default.removeItem(at: archiveURL) }
        let analysis = try await analyse(archiveURL, existingCans: [])
        let container = try makeContainer()
        let heartbeat = MainActorDeliveryHeartbeat()
        let ticker = startHeartbeat(heartbeat)
        try await Task.sleep(for: .milliseconds(15))
        heartbeat.reset()

        let startedAt = CFAbsoluteTimeGetCurrent()
        let plan = try analysis.makeCommitPlan(
            replacingIDs: [],
            replacingExpeditionPackIDs: [],
            mode: .merge
        )
        let commitTask = Task {
            try await BackupRestorer.commitInBackground(plan, container: container)
        }
        try await Task.sleep(for: .milliseconds(20))
        // A fresh context reads the durable store while the worker is active, proving that
        // background staging has leaked no partial records.
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Can>()), 0)
        _ = try await commitTask.value
        let duration = milliseconds(since: startedAt)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Can>()), 1_000)
        ticker.cancel()
        await ticker.value
        logAuditMeasurement(
            phase: "commit",
            records: 1_000,
            duration: duration,
            heartbeat: heartbeat
        )

        XCTAssertGreaterThan(heartbeat.deliveryCount, 3)
        XCTAssertLessThan(
            heartbeat.maximumDeliveryLatencyMilliseconds,
            75,
            "Large restore staging and its one save must remain below the audited frame-gap bound."
        )
    }

    func testCancellationDuringAnalysisLeavesStoreUnchanged() async throws {
        let snapshot = CollectionExporter.makeSnapshot(
            from: makeCans(count: 2_500, prefix: "Cancellation"),
            tags: []
        )
        let archiveURL = try writeArchive(snapshot: snapshot, version: 15)
        defer { try? FileManager.default.removeItem(at: archiveURL) }
        let session = BackupRestoreAnalysisSession(
            existingCans: [],
            existingExpeditionPacks: [],
            existingExpeditionAssociations: []
        )
        let input = session.input
        let container = try makeContainer()

        let task = Task.detached(priority: .userInitiated) {
            try BackupRestorer.prepareAnalysis(at: archiveURL, input: input)
        }
        try await Task.sleep(for: .milliseconds(2))
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("The deliberately large analysis should observe cancellation.")
        } catch is CancellationError {
            // Analysis owns no context and cannot mutate the durable store before confirmation.
        }
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Can>()), 0)
    }

    func testPreparedAndSynchronousAnalysisAgreeForDrinkPhotoAndExpeditionConflicts() async throws {
        let brandIDRaw = BrandID.monsterEnergy.rawValue
        let syncID = UUID()
        let backupID = UUID()
        let packID = UUID()
        let existingCan = Can(
            syncID: syncID,
            backupID: backupID,
            name: "Local drink",
            brandIDRaw: brandIDRaw,
            photoData: Data([1, 2, 3])
        )
        let incomingCan = Can(
            syncID: syncID,
            backupID: backupID,
            name: "Archived drink",
            brandIDRaw: brandIDRaw,
            photoData: Data([4, 5, 6])
        )
        let existingPack = makePack(instanceID: packID, title: "Local Expedition")
        let incomingPack = makePack(instanceID: packID, title: "Archived Expedition")
        let snapshot = CollectionExporter.makeSnapshot(
            from: [incomingCan],
            tags: [],
            expeditionPacks: [incomingPack]
        )
        let archiveURL = try writeArchive(snapshot: snapshot, version: 15)
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        let synchronous = try BackupRestorer.analyze(
            at: archiveURL,
            existingCans: [existingCan],
            existingExpeditionPacks: [existingPack]
        )
        let responsive = try await analyse(
            archiveURL,
            existingCans: [existingCan],
            existingExpeditionPacks: [existingPack]
        )

        XCTAssertEqual(responsive.newCans.count, synchronous.newCans.count)
        XCTAssertEqual(responsive.exactDuplicateCount, synchronous.exactDuplicateCount)
        XCTAssertEqual(responsive.duplicates.map(\.id), synchronous.duplicates.map(\.id))
        XCTAssertEqual(responsive.duplicates.first?.incoming.name, "Archived drink")
        XCTAssertEqual(responsive.duplicates.first?.photoData, Data([4, 5, 6]))
        XCTAssertEqual(
            responsive.expeditionPackConflicts.map(\.id),
            synchronous.expeditionPackConflicts.map(\.id)
        )
        XCTAssertEqual(responsive.expeditionPackConflicts.first?.incoming.title, "Archived Expedition")
    }

    func testPublishedPreviewRejectsLaterStoreChanges() async throws {
        let brandIDRaw = BrandID.monsterEnergy.rawValue
        let existing = Can(name: "Before", brandIDRaw: brandIDRaw)
        let incoming = Can(
            syncID: existing.syncID,
            backupID: existing.backupID,
            name: "Incoming",
            brandIDRaw: brandIDRaw
        )
        let snapshot = CollectionExporter.makeSnapshot(from: [incoming], tags: [])
        let archiveURL = try writeArchive(snapshot: snapshot, version: 15)
        defer { try? FileManager.default.removeItem(at: archiveURL) }
        let analysis = try await analyse(archiveURL, existingCans: [existing])

        existing.name = "Changed while preview was open"
        do {
            try await analysis.validateCurrentStoreResponsively(
                cans: [existing],
                expeditionPacks: [],
                expeditionAssociations: []
            )
            XCTFail("A stale preview must not remain eligible for commit.")
        } catch BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis {
            // Re-selecting the archive is required so duplicate choices are rebuilt safely.
        }
    }

    func testPublishedPreviewRejectsUnusedTagChanges() async throws {
        let unusedTag = Tag(
            name: "Unused nutrition",
            kind: .edition,
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            caffeineMilligrams: 160
        )
        let snapshot = CollectionExporter.makeSnapshot(from: [], tags: [])
        let archiveURL = try writeArchive(snapshot: snapshot, version: 15)
        defer { try? FileManager.default.removeItem(at: archiveURL) }
        let analysis = try await analyse(
            archiveURL,
            existingCans: [],
            existingTags: [unusedTag]
        )

        unusedTag.caffeineMilligrams = 200
        do {
            try await analysis.validateCurrentStoreResponsively(
                cans: [],
                expeditionPacks: [],
                expeditionAssociations: [],
                tags: [unusedTag]
            )
            XCTFail("An unused tag edit must invalidate the restore preview.")
        } catch BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis {
            // Tag state is part of replacement scope even when no can currently references it.
        }
    }

    func testBackgroundCommitRejectsAStoreChangedAfterPreview() async throws {
        let container = try makeContainer()
        let previewContext = ModelContext(container)
        let existing = Can(
            name: "Preview value",
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        previewContext.insert(existing)
        try previewContext.save()

        let incoming = Can(
            syncID: existing.syncID,
            backupID: existing.backupID,
            name: "Archived value",
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        let snapshot = CollectionExporter.makeSnapshot(from: [incoming], tags: [])
        let archiveURL = try writeArchive(snapshot: snapshot, version: 15)
        defer { try? FileManager.default.removeItem(at: archiveURL) }
        let analysis = try await analyse(archiveURL, existingCans: [existing])
        let plan = try analysis.makeCommitPlan(
            replacingIDs: Set(analysis.duplicates.map(\.id)),
            replacingExpeditionPackIDs: [],
            mode: .merge
        )

        let externalContext = ModelContext(container)
        let externallyChanged = try XCTUnwrap(
            externalContext.fetch(FetchDescriptor<Can>()).first
        )
        externallyChanged.name = "CloudKit-era change"
        try externalContext.save()

        do {
            _ = try await BackupRestorer.commitInBackground(plan, container: container)
            XCTFail("The private worker must reject a plan built from stale store values.")
        } catch BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis {
            // The fresh private context validates the durable fingerprint before any mutation.
        }
        let durable = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<Can>()).first)
        XCTAssertEqual(durable.name, "CloudKit-era change")
    }

    func testObservedSaveAbortsBackgroundCommitBeforeMutation() async throws {
        let snapshot = CollectionExporter.makeSnapshot(
            from: makeCans(count: 1, prefix: "Abort"),
            tags: []
        )
        let archiveURL = try writeArchive(snapshot: snapshot, version: 15)
        defer { try? FileManager.default.removeItem(at: archiveURL) }
        let analysis = try await analyse(archiveURL, existingCans: [])
        let plan = try analysis.makeCommitPlan(
            replacingIDs: [],
            replacingExpeditionPackIDs: [],
            mode: .merge
        )
        let container = try makeContainer()

        do {
            _ = try await BackupRestorer.commitInBackground(
                plan,
                container: container,
                shouldAbort: { true }
            )
            XCTFail("A save observed at the commit boundary must abort the plan.")
        } catch BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis {
            // No private-context mutation is allowed after the save monitor trips.
        }
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Can>()), 0)
    }

    func testManuallyConstructedPlanCannotBypassArchiveValueValidation() async throws {
        let can = Can(
            name: "Invalid raw value",
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        var incoming = CollectionExporter.canExport(
            for: CollectionExporter.canSnapshot(for: can)
        )
        incoming.status = "Not a shelf"
        let export = CollectionExport(
            version: 15,
            exportDate: .now,
            cans: [incoming],
            backupScope: BackupExportScope(kind: .completeApp)
        )
        let analysis = BackupRestoreAnalysis(
            export: export,
            scope: BackupExportScope(kind: .completeApp),
            newCans: [(incoming, nil)],
            duplicates: []
        )
        let plan = try analysis.makeCommitPlan(
            replacingIDs: [],
            replacingExpeditionPackIDs: [],
            mode: .merge
        )
        let container = try makeContainer()

        do {
            _ = try await BackupRestorer.commitInBackground(plan, container: container)
            XCTFail("The background raw-value path must enforce the archive contract.")
        } catch BackupRestorer.BackupRestoreError.invalidFormat {
            // Direct API callers receive the same rejection as prepareAnalysis callers.
        }
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Can>()), 0)
    }

    func testBackgroundSelectedBrandReplacementPreservesScopeAndStableIdentity() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let stableSyncID = UUID()
        let stableBackupID = UUID()
        let existing = Can(
            syncID: stableSyncID,
            backupID: stableBackupID,
            name: "Old value",
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            photoData: Data([1])
        )
        let absentInArchive = Can(
            name: "Delete inside selected scope",
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        let outsideScope = Can(
            name: "Preserve outside selected scope",
            brandIDRaw: "issue-192-other-brand"
        )
        context.insert(existing)
        context.insert(absentInArchive)
        context.insert(outsideScope)
        try context.save()

        let incomingTag = Tag(
            name: "Replacement flavour",
            kind: .flavour,
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        let incoming = Can(
            syncID: stableSyncID,
            backupID: stableBackupID,
            name: "Restored value",
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            notes: "Background replacement",
            photoData: Data([9, 9, 9]),
            occasionTags: ["study", "coding"],
            flavourTags: [incomingTag]
        )
        let snapshot = CollectionExporter.makeSnapshot(
            from: [incoming],
            tags: [incomingTag],
            selection: .selectedBrand(.monsterEnergy)
        )
        let archiveURL = try writeArchive(snapshot: snapshot, version: 15)
        defer { try? FileManager.default.removeItem(at: archiveURL) }
        let analysis = try await analyse(
            archiveURL,
            existingCans: [existing, absentInArchive, outsideScope]
        )
        let plan = try analysis.makeCommitPlan(
            replacingIDs: [],
            replacingExpeditionPackIDs: [],
            mode: .replace
        )
        _ = try await BackupRestorer.commitInBackground(plan, container: container)

        let restoredCans = try ModelContext(container).fetch(FetchDescriptor<Can>())
        XCTAssertEqual(restoredCans.count, 2)
        let restored = try XCTUnwrap(restoredCans.first { $0.syncID == stableSyncID })
        XCTAssertEqual(restored.backupID, stableBackupID)
        XCTAssertEqual(restored.name, "Restored value")
        XCTAssertEqual(restored.notes, "Background replacement")
        XCTAssertEqual(restored.photoData, Data([9, 9, 9]))
        XCTAssertEqual(restored.displayOccasionTags, ["study", "coding"])
        XCTAssertEqual(restored.flavourTags.map(\.name), ["Replacement flavour"])
        XCTAssertFalse(restoredCans.contains { $0.name == absentInArchive.name })
        XCTAssertTrue(restoredCans.contains { $0.name == outsideScope.name })
    }

    func testGeneratedV13V14AndV15ArchivesRestoreValuesAndRelationships() async throws {
        let fixture = makeContractFixture()
        let snapshot = CollectionExporter.makeSnapshot(
            from: [fixture.can],
            tags: [fixture.tag],
            expeditionPacks: [fixture.pack],
            expeditionAssociations: [fixture.association]
        )

        for version in [13, 14, 15] {
            let archiveURL = try writeArchive(snapshot: snapshot, version: version)
            defer { try? FileManager.default.removeItem(at: archiveURL) }
            let analysis = try await analyse(archiveURL, existingCans: [])
            let container = try makeContainer()
            let plan = try analysis.makeCommitPlan(
                replacingIDs: [],
                replacingExpeditionPackIDs: [],
                mode: .merge
            )
            _ = try await BackupRestorer.commitInBackground(plan, container: container)

            let verification = ModelContext(container)
            let restoredCan = try XCTUnwrap(verification.fetch(FetchDescriptor<Can>()).first)
            XCTAssertEqual(restoredCan.backupID, fixture.can.backupID, "v\(version)")
            XCTAssertEqual(restoredCan.name, fixture.can.name, "v\(version)")
            XCTAssertEqual(restoredCan.photoData, fixture.can.photoData, "v\(version)")
            XCTAssertEqual(restoredCan.flavourTags.map(\.name), [fixture.tag.name], "v\(version)")
            // V13 predates CloudKit mutation metadata, while V14 and V15 must preserve it exactly.
            let expectedDate = version >= 14 ? fixture.can.createdAt : fixture.can.dateAdded
            let expectedUpdatedDate = version >= 14 ? fixture.can.updatedAt : fixture.can.dateAdded
            XCTAssertEqual(restoredCan.createdAt, expectedDate, "v\(version)")
            XCTAssertEqual(restoredCan.updatedAt, expectedUpdatedDate, "v\(version)")
            XCTAssertEqual(restoredCan.revision, version >= 14 ? fixture.can.revision : 0, "v\(version)")
            if version >= 14 {
                XCTAssertEqual(restoredCan.photoRevision, fixture.can.photoRevision, "v\(version)")
            }

            let restoredTag = try XCTUnwrap(verification.fetch(FetchDescriptor<Tag>()).first)
            XCTAssertEqual(restoredTag.caffeineMilligrams, 180, "v\(version)")
            XCTAssertEqual(restoredTag.sugarGrams, 12, "v\(version)")

            let restoredPack = try XCTUnwrap(
                verification.fetch(FetchDescriptor<ExpeditionPack>()).first
            )
            XCTAssertEqual(restoredPack.instanceID, fixture.pack.instanceID, "v\(version)")
            XCTAssertEqual(restoredPack.items.map(\.itemID), ["contract-item"], "v\(version)")

            let restoredAssociation = try XCTUnwrap(
                verification.fetch(FetchDescriptor<GlobalDrinkAssociation>()).first
            )
            XCTAssertFalse(restoredAssociation.requiresResolution, "v\(version)")
            XCTAssertEqual(restoredAssociation.targetCan?.backupID, fixture.can.backupID, "v\(version)")
        }
    }

    func testCancelledRecoveryCheckpointRemovesPartialFiles() async throws {
        let snapshot = CollectionExporter.makeSnapshot(
            from: makeCans(count: 5_000, prefix: "Checkpoint cancellation"),
            tags: []
        )
        let directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sipped-issue-192-checkpoint-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        let service = SippedBackupRecoveryCheckpoint(directoryURL: directoryURL)
        let task = Task.detached(priority: .userInitiated) {
            try service.create(snapshot: snapshot)
        }
        try await Task.sleep(for: .milliseconds(2))
        task.cancel()

        do {
            let result = try await task.value
            service.discard(result)
            XCTFail("The large checkpoint should observe cancellation before publication.")
        } catch is CancellationError {
            // create(snapshot:) removes both the ZIP and manifest on every cancellation path.
        }
        let remainingFiles = (try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        )) ?? []
        XCTAssertTrue(remainingFiles.isEmpty)
    }

    func testProgressMakesOnlyPreCommitPhasesCancellable() {
        XCTAssertTrue(BackupRestoreOperationProgress.preparingRestore.isCancellable)
        XCTAssertFalse(BackupRestoreOperationProgress.applying.isCancellable)
        XCTAssertFalse(BackupRestoreOperationProgress.saving.isCancellable)
    }

    private func analyse(
        _ archiveURL: URL,
        existingCans: [Can],
        existingExpeditionPacks: [ExpeditionPack] = [],
        existingTags: [Tag] = []
    ) async throws -> BackupRestoreAnalysis {
        let session = try await BackupRestoreAnalysisSession.capture(
            existingCans: existingCans,
            existingExpeditionPacks: existingExpeditionPacks,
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
            currentExpeditionPacks: existingExpeditionPacks,
            currentExpeditionAssociations: [],
            currentTags: existingTags
        )
    }

    private func makeCans(count: Int, prefix: String) -> [Can] {
        (0..<count).map { index in
            let can = Can(
                name: "\(prefix) drink \(index)",
                brandIDRaw: BrandID.monsterEnergy.rawValue
            )
            can.notes = "Representative issue 192 note \(index)"
            can.rating = Double(index % 6)
            return can
        }
    }

    private func makePack(instanceID: UUID, title: String) -> ExpeditionPack {
        let item = ExpeditionItem(
            itemID: "conflict-item",
            globalDrinkKey: "monster-energy:conflict-item",
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            canonicalName: "Conflict item",
            brand: "Monster Energy",
            aliases: [],
            availability: "current",
            rarity: "common",
            priority: 1,
            bestStores: [],
            itemNotes: "",
            originalOrder: 0
        )
        return ExpeditionPack(
            instanceID: instanceID,
            packID: "issue-192-conflict",
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            packType: .custom,
            title: title,
            lastUpdated: Date(timeIntervalSince1970: 1_800_000_000),
            sourceNotes: "Issue 192",
            items: [item]
        )
    }

    private func makeContractFixture() -> (
        can: Can,
        tag: Tag,
        pack: ExpeditionPack,
        association: GlobalDrinkAssociation
    ) {
        let tag = Tag(
            name: "Contract citrus",
            kind: .flavour,
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            caffeineMilligrams: 180,
            sugarGrams: 12
        )
        let can = Can(
            syncID: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            name: "Contract drink",
            backupID: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!,
            createdAt: Date(timeIntervalSince1970: 1_650_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            revision: 42,
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            photoData: Data([9, 8, 7, 6]),
            photoRevision: UUID(uuidString: "30000000-0000-0000-0000-000000000003")!,
            dateAdded: Date(timeIntervalSince1970: 1_600_000_000),
            flavourTags: [tag]
        )
        let item = ExpeditionItem(
            itemID: "contract-item",
            globalDrinkKey: "monster-energy:contract-item",
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            canonicalName: can.name,
            brand: "Monster Energy",
            aliases: [],
            availability: "current",
            rarity: "common",
            priority: 1,
            bestStores: ["Shop"],
            itemNotes: "Contract note",
            originalOrder: 0
        )
        let pack = ExpeditionPack(
            packID: "issue-192-contract",
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            packType: .custom,
            title: "Issue 192 contract",
            lastUpdated: Date(timeIntervalSince1970: 1_800_000_000),
            sourceNotes: "Contract fixture",
            isActive: true,
            items: [item]
        )
        let association = GlobalDrinkAssociation(
            globalDrinkKey: item.globalDrinkKey,
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            targetDrinkBackupID: can.backupID,
            targetCanSyncID: can.syncID,
            lastKnownDrinkName: can.name,
            source: .manual,
            requiresResolution: false,
            targetCan: can
        )
        return (can, tag, pack, association)
    }

    private func writeArchive(
        snapshot: CollectionExporter.Snapshot,
        version: Int
    ) throws -> URL {
        let data = try CollectionExporter.makeZipData(snapshot: snapshot, version: version)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sipped-issue-192-v\(version)-\(UUID().uuidString).zip")
        try data.write(to: url, options: .atomic)
        return url
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([
            Can.self,
            Tag.self,
            ExpeditionPack.self,
            ExpeditionItem.self,
            GlobalDrinkAssociation.self,
        ])
        return try ModelContainer(
            for: schema,
            configurations: [
                ModelConfiguration(
                    nil,
                    schema: schema,
                    isStoredInMemoryOnly: true,
                    allowsSave: true,
                    groupContainer: .none,
                    cloudKitDatabase: .none
                )
            ]
        )
    }

    private func startHeartbeat(
        _ recorder: MainActorDeliveryHeartbeat
    ) -> Task<Void, Never> {
        Task.detached(priority: .high) {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(5))
                guard !Task.isCancelled else { break }
                let scheduledAt = CFAbsoluteTimeGetCurrent()
                await recorder.recordDelivery(scheduledAt: scheduledAt)
            }
        }
    }

    private func milliseconds(since startedAt: CFAbsoluteTime) -> Double {
        (CFAbsoluteTimeGetCurrent() - startedAt) * 1_000
    }

    private func logAuditMeasurement(
        phase: String,
        records: Int,
        duration: Double,
        heartbeat: MainActorDeliveryHeartbeat
    ) {
        // Stable log keys make the before/after audit reproducible without turning total duration
        // into a hardware-sensitive pass/fail assertion; only the UI delivery bound is enforced.
        print(
            "SIPPED_BACKUP_RESPONSIVENESS phase=\(phase) records=\(records) "
                + "duration_ms=\(String(format: "%.3f", duration)) "
                + "main_actor_max_latency_ms="
                + String(format: "%.3f", heartbeat.maximumDeliveryLatencyMilliseconds)
        )
    }
}

@MainActor
private final class MainActorDeliveryHeartbeat {
    private(set) var maximumDeliveryLatencyMilliseconds: Double = 0
    private(set) var deliveryCount = 0

    func recordDelivery(scheduledAt: CFAbsoluteTime) {
        let latency = (CFAbsoluteTimeGetCurrent() - scheduledAt) * 1_000
        maximumDeliveryLatencyMilliseconds = max(maximumDeliveryLatencyMilliseconds, latency)
        deliveryCount += 1
    }

    func reset() {
        maximumDeliveryLatencyMilliseconds = 0
        deliveryCount = 0
    }
}
