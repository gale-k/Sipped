import SwiftData
import XCTest
import os
@testable import Sipped

@MainActor
final class ExpeditionImportResponsivenessTests: XCTestCase {
    func testLargeFileAnalysisKeepsMainActorResponsive() async throws {
        let itemCount = 5_000
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("issue-193-large-file-\(UUID().uuidString).json")
        try makePackData(itemCount: itemCount).write(to: fileURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let container = try makeContainer()
        let progressRecorder = ExpeditionImportProgressRecorder()
        let heartbeat = ExpeditionImportMainActorHeartbeat()
        let ticker = startHeartbeat(heartbeat)
        try await Task.sleep(for: .milliseconds(15))
        heartbeat.reset()

        // File I/O, decode and validation all stay in the worker; only value-only progress hops
        // back to MainActor while the security-scoped caller retains access to the URL.
        let startedAt = CFAbsoluteTimeGetCurrent()
        let prepared = try await ExpeditionStore.prepareImportInBackground(
            at: fileURL,
            ownerBrandID: .redBull,
            container: container,
            progress: progressRecorder.record
        )
        let duration = milliseconds(since: startedAt)
        ticker.cancel()
        await ticker.value

        logMeasurement(
            phase: "file_analysis",
            itemCount: itemCount,
            canCount: 0,
            duration: duration,
            heartbeat: heartbeat
        )
        XCTAssertEqual(prepared.analysis.document.items.count, itemCount)
        XCTAssertTrue(progressRecorder.phases.contains(.readingFile))
        XCTAssertTrue(progressRecorder.phases.contains(.parsing))
        XCTAssertTrue(progressRecorder.phases.contains(.validating))
        XCTAssertGreaterThan(heartbeat.deliveryCount, 0)
        XCTAssertLessThan(heartbeat.maximumDeliveryLatencyMilliseconds, 75)
    }

    func testLargePasteAnalysisKeepsMainActorResponsive() async throws {
        let itemCount = 5_000
        let data = try makePackData(itemCount: itemCount)
        let container = try makeContainer()
        let progressRecorder = ExpeditionImportProgressRecorder()
        let heartbeat = ExpeditionImportMainActorHeartbeat()
        let ticker = startHeartbeat(heartbeat)
        try await Task.sleep(for: .milliseconds(15))
        heartbeat.reset()

        // The pre-fix paste path took 52.195 ms and delayed MainActor delivery by 50.827 ms for
        // this exact fixture. The same decode and validation now execute on a detached worker.
        let startedAt = CFAbsoluteTimeGetCurrent()
        let prepared = try await ExpeditionStore.prepareImportInBackground(
            data: data,
            ownerBrandID: .redBull,
            container: container,
            progress: progressRecorder.record
        )
        let duration = milliseconds(since: startedAt)
        ticker.cancel()
        await ticker.value

        logMeasurement(
            phase: "analysis",
            itemCount: itemCount,
            canCount: 0,
            duration: duration,
            heartbeat: heartbeat
        )
        XCTAssertEqual(prepared.analysis.document.items.count, itemCount)
        XCTAssertEqual(prepared.assignment.sourceBrandID, .redBull)
        XCTAssertTrue(progressRecorder.phases.contains(.parsing))
        XCTAssertTrue(progressRecorder.phases.contains(.validating))
        XCTAssertGreaterThan(heartbeat.deliveryCount, 0)
        XCTAssertLessThan(heartbeat.maximumDeliveryLatencyMilliseconds, 75)
    }

    func testIndexedAutomaticMatchingCommitKeepsMainActorResponsive() async throws {
        let itemCount = 300
        let canCount = 2_000
        let container = try makeContainer()
        let context = container.mainContext
        let cans = makeCans(count: canCount, matchingItemCount: itemCount)
        cans.forEach(context.insert)
        try context.save()
        let prepared = try await ExpeditionStore.prepareImportInBackground(
            data: makePackData(itemCount: itemCount),
            ownerBrandID: .redBull,
            container: container
        )
        let progressRecorder = ExpeditionImportProgressRecorder()
        let heartbeat = ExpeditionImportMainActorHeartbeat()
        let ticker = startHeartbeat(heartbeat)
        try await Task.sleep(for: .milliseconds(15))
        heartbeat.reset()

        // The pre-fix path spent 4,523.635 ms matching this fixture and blocked MainActor delivery
        // for 4,599.861 ms. Indexed planning and the single save now stay inside a private context.
        let startedAt = CFAbsoluteTimeGetCurrent()
        let result = try await ExpeditionStore.commitImportInBackground(
            prepared,
            replacingPackInstanceID: nil,
            container: container,
            progress: progressRecorder.record
        )
        let duration = milliseconds(since: startedAt)
        ticker.cancel()
        await ticker.value

        logMeasurement(
            phase: "automatic_matching_commit",
            itemCount: itemCount,
            canCount: canCount,
            duration: duration,
            heartbeat: heartbeat
        )
        let verificationContext = ModelContext(container)
        XCTAssertEqual(result.insertedAssociationCount, itemCount)
        XCTAssertEqual(result.matchingStatistics.matchedCount, itemCount)
        XCTAssertTrue(result.didChangeStore)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionPack>()), 1)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()), itemCount)
        XCTAssertEqual(progressRecorder.phases, [.matching, .applying, .saving])
        XCTAssertGreaterThan(heartbeat.deliveryCount, 0)
        XCTAssertLessThan(heartbeat.maximumDeliveryLatencyMilliseconds, 75)
    }

    func testFileAndPastePreparationProduceTheSamePreview() async throws {
        let data = try makePackData(itemCount: 100)
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("issue-193-expedition-\(UUID().uuidString).json")
        try data.write(to: fileURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let container = try makeContainer()
        let fileProgress = ExpeditionImportProgressRecorder()

        let file = try await ExpeditionStore.prepareImportInBackground(
            at: fileURL,
            ownerBrandID: .redBull,
            container: container,
            progress: fileProgress.record
        )
        let pasted = try await ExpeditionStore.prepareImportInBackground(
            json: String(decoding: data, as: UTF8.self),
            ownerBrandID: .redBull,
            container: container
        )

        XCTAssertTrue(fileProgress.phases.contains(.readingFile))
        XCTAssertEqual(file.analysis.document.packID, pasted.analysis.document.packID)
        XCTAssertEqual(
            file.analysis.document.items.map(\.globalDrinkKey),
            pasted.analysis.document.items.map(\.globalDrinkKey)
        )
        XCTAssertEqual(file.assignment, pasted.assignment)
    }

    func testIndexedPlannerPreservesUniqueAmbiguousNoMatchAndOwnerScopes() throws {
        let owner = BrandID.redBull.rawValue
        let otherOwner = BrandID.monsterEnergy.rawValue
        let items = [
            plannerItem(key: "red-bull:unique", name: "Unique", owner: owner, order: 0),
            plannerItem(key: "red-bull:ambiguous", name: "Ambiguous", owner: owner, order: 1),
            plannerItem(key: "red-bull:missing", name: "Missing", owner: owner, order: 2),
        ]
        let unique = plannerCan(name: "Unique", owner: owner)
        let plan = try ExpeditionAutomaticMatchPlanner.makePlan(
            items: items,
            cans: [
                unique,
                plannerCan(name: "Unique", owner: otherOwner),
                plannerCan(name: "Ambiguous", owner: owner),
                plannerCan(name: "Ambiguous", owner: owner),
            ],
            associations: []
        )

        XCTAssertEqual(plan.links.map(\.globalDrinkKey), ["red-bull:unique"])
        XCTAssertEqual(plan.links.first?.targetCanSyncID, unique.syncID)
        XCTAssertEqual(plan.statistics.matchedCount, 1)
        XCTAssertEqual(plan.statistics.ambiguousCount, 1)
        XCTAssertEqual(plan.statistics.noMatchCount, 1)
        XCTAssertEqual(plan.statistics.candidateLookupCount, 6)
        XCTAssertLessThan(plan.statistics.candidateLookupCount, items.count * 4)

        let duplicatedSyncID = UUID()
        let duplicateIdentityPlan = try ExpeditionAutomaticMatchPlanner.makePlan(
            items: [
                plannerItem(
                    key: "red-bull:duplicate-sync-id",
                    name: "Duplicated Identity",
                    owner: owner,
                    order: 0
                )
            ],
            cans: [
                ExpeditionAutomaticMatchCanInput(
                    syncID: duplicatedSyncID,
                    backupID: UUID(),
                    ownerBrandIDRaw: owner,
                    name: "Duplicated Identity",
                    statusRawValue: CanStatus.drank.rawValue
                ),
                ExpeditionAutomaticMatchCanInput(
                    syncID: duplicatedSyncID,
                    backupID: UUID(),
                    ownerBrandIDRaw: owner,
                    name: "Duplicated Identity",
                    statusRawValue: CanStatus.drank.rawValue
                ),
            ],
            associations: []
        )
        // Two stored records remain ambiguous even if corrupt data reused one stable identity.
        XCTAssertTrue(duplicateIdentityPlan.links.isEmpty)
        XCTAssertEqual(duplicateIdentityPlan.statistics.ambiguousCount, 1)
    }

    func testGeneratedPlannerBenchmarksScaleWithInputNotCrossProduct() throws {
        for itemCount in [1, 100, 1_000, 5_000] {
            let canCount = itemCount * 2
            let items = (0..<itemCount).map { index in
                plannerItem(
                    key: "red-bull:item-\(index)",
                    name: "Benchmark Drink \(index)",
                    owner: BrandID.redBull.rawValue,
                    order: index
                )
            }
            let cans = (0..<canCount).map { index in
                plannerCan(
                    name: index < itemCount
                        ? "Benchmark Drink \(index)"
                        : "Unrelated Drink \(index)",
                    owner: BrandID.redBull.rawValue
                )
            }
            let startedAt = CFAbsoluteTimeGetCurrent()
            let plan = try ExpeditionAutomaticMatchPlanner.makePlan(
                items: items,
                cans: cans,
                associations: []
            )
            let duration = milliseconds(since: startedAt)
            print(
                "SIPPED_EXPEDITION_RESPONSIVENESS phase=indexed_plan items=\(itemCount) "
                    + "cans=\(canCount) duration_ms=\(String(format: "%.3f", duration)) "
                    + "candidate_lookups=\(plan.statistics.candidateLookupCount)"
            )

            XCTAssertEqual(plan.links.count, itemCount)
            XCTAssertEqual(plan.statistics.candidateLookupCount, itemCount * 2)
            XCTAssertLessThan(
                plan.statistics.candidateLookupCount,
                max(itemCount * canCount, 3)
            )
        }
    }

    func testGeneratedAmbiguousAndNoMatchBenchmarksStayIndexed() throws {
        for itemCount in [100, 1_000, 5_000] {
            let ambiguousCount = itemCount / 2
            let items = (0..<itemCount).map { index in
                plannerItem(
                    key: "red-bull:mixed-\(index)",
                    name: index < ambiguousCount
                        ? "Repeated Ambiguous Benchmark"
                        : "Absent Benchmark \(index)",
                    owner: BrandID.redBull.rawValue,
                    order: index
                )
            }
            var cans: [ExpeditionAutomaticMatchCanInput] = []
            cans.reserveCapacity(itemCount * 2)
            for _ in 0..<ambiguousCount {
                // Two same-owner identities deliberately keep this item ambiguous.
                cans.append(plannerCan(
                    name: "Repeated Ambiguous Benchmark",
                    owner: BrandID.redBull.rawValue
                ))
                cans.append(plannerCan(
                    name: "Repeated Ambiguous Benchmark",
                    owner: BrandID.redBull.rawValue
                ))
            }
            for index in 0..<itemCount {
                cans.append(plannerCan(
                    name: "Unrelated Benchmark \(index)",
                    owner: BrandID.redBull.rawValue
                ))
            }

            let startedAt = CFAbsoluteTimeGetCurrent()
            let plan = try ExpeditionAutomaticMatchPlanner.makePlan(
                items: items,
                cans: cans,
                associations: []
            )
            let duration = milliseconds(since: startedAt)
            print(
                "SIPPED_EXPEDITION_RESPONSIVENESS phase=indexed_plan_ambiguous_no_match "
                    + "items=\(itemCount) cans=\(cans.count) "
                    + "duration_ms=\(String(format: "%.3f", duration)) "
                    + "candidate_lookups=\(plan.statistics.candidateLookupCount)"
            )

            XCTAssertTrue(plan.links.isEmpty)
            XCTAssertEqual(plan.statistics.ambiguousCount, ambiguousCount)
            XCTAssertEqual(plan.statistics.noMatchCount, itemCount - ambiguousCount)
            XCTAssertEqual(plan.statistics.candidateLookupCount, itemCount * 2)
            XCTAssertLessThan(
                plan.statistics.candidateLookupCount,
                itemCount * cans.count
            )
        }
    }

    func testIndexedScreenProjectionAvoidsPerItemCollectionScans() {
        let itemCount = 300
        let canCount = 2_000
        let items = (0..<itemCount).map { index in
            ExpeditionItem(
                itemID: "screen-item-\(index)",
                globalDrinkKey: "red-bull:screen-item-\(index)",
                brandIDRaw: BrandID.redBull.rawValue,
                canonicalName: "Benchmark Drink \(index)",
                brand: "Red Bull",
                aliases: [],
                availability: "Current",
                rarity: "Common",
                priority: 1,
                bestStores: [],
                itemNotes: "",
                originalOrder: index
            )
        }
        let cans = makeCans(count: canCount, matchingItemCount: itemCount)

        // Pack cards and Pack Detail now build this index once, then each row performs only its
        // small alias-key lookups instead of filtering every association and Can again.
        let startedAt = CFAbsoluteTimeGetCurrent()
        let index = ExpeditionStore.MatchingIndex(cans: cans, associations: [])
        let results = items.map { index.match(item: $0) }
        let duration = milliseconds(since: startedAt)
        print(
            "SIPPED_EXPEDITION_RESPONSIVENESS phase=screen_projection items=\(itemCount) "
                + "cans=\(canCount) duration_ms=\(String(format: "%.3f", duration))"
        )

        XCTAssertEqual(results.filter { $0.state == .found }.count, itemCount)
        XCTAssertTrue(results.allSatisfy { !$0.isAmbiguous })
    }

    func testCancellationDuringMatchingLeavesStoreUnchanged() async throws {
        let itemCount = 1_000
        let container = try makeContainer()
        let context = container.mainContext
        let cans = makeCans(count: 4_000, matchingItemCount: itemCount)
        cans.forEach(context.insert)
        try context.save()
        let prepared = try await ExpeditionStore.prepareImportInBackground(
            data: makePackData(itemCount: itemCount),
            ownerBrandID: .redBull,
            container: container
        )
        let gate = ExpeditionImportProgressGate()
        let task = Task {
            try await ExpeditionStore.commitImportInBackground(
                prepared,
                replacingPackInstanceID: nil,
                container: container,
                progress: gate.pauseAtFirstMatchingProgress
            )
        }
        await Task.detached { gate.waitUntilPaused() }.value
        task.cancel()
        gate.resume()

        do {
            _ = try await task.value
            XCTFail("The matching worker should observe cancellation before mutation.")
        } catch is CancellationError {
            // Planning owns no durable models, so cancellation cannot expose a partial pack.
        }
        let verificationContext = ModelContext(container)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionPack>()), 0)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionItem>()), 0)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()), 0)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<Can>()), 4_000)
    }

    func testCancellationDuringValidationLeavesStoreUnchanged() async throws {
        let container = try makeContainer()
        let gate = ExpeditionImportValidationGate()
        let task = Task {
            try await ExpeditionStore.prepareImportInBackground(
                data: makePackData(itemCount: 5_000),
                ownerBrandID: .redBull,
                container: container,
                progress: gate.pauseAtValidationStart
            )
        }
        await Task.detached { gate.waitUntilPaused() }.value
        task.cancel()
        gate.resume()

        do {
            _ = try await task.value
            XCTFail("The validation worker should propagate cancellation before preview.")
        } catch is CancellationError {
            // Analysis owns only immutable values, so there is no transaction to unwind.
        }

        let verificationContext = ModelContext(container)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionPack>()), 0)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionItem>()), 0)
        XCTAssertEqual(
            try verificationContext.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()),
            0
        )
    }

    func testProgressRelayEstablishesNonCancellableBoundarySynchronously() {
        let relay = ExpeditionImportProgressRelay()
        let cancelledOperationID = UUID()
        relay.begin(
            cancelledOperationID,
            progress: ExpeditionImportProgress(phase: .matching, completed: 0, total: 1)
        )
        XCTAssertTrue(relay.requestCancellation())
        XCTAssertTrue(relay.cancellationWasRequested(for: cancelledOperationID))
        relay.finish(cancelledOperationID)

        let applyingOperationID = UUID()
        relay.begin(
            applyingOperationID,
            progress: ExpeditionImportProgress(phase: .matching, completed: 0, total: 1)
        )
        relay.report(
            ExpeditionImportProgress(phase: .applying, completed: 0, total: 1),
            operationID: applyingOperationID
        )

        // The worker-side report closes the lock-backed boundary before its MainActor publication,
        // so a still-visible Cancel button cannot cancel an operation that has begun mutation.
        XCTAssertFalse(relay.requestCancellation())
        XCTAssertFalse(relay.cancellationWasRequested(for: applyingOperationID))
        relay.finish(applyingOperationID)
    }

    func testCancellationWinningApplyingBoundaryLeavesStoreUnchanged() async throws {
        let container = try makeContainer()
        let prepared = try await ExpeditionStore.prepareImportInBackground(
            data: makePackData(itemCount: 100),
            ownerBrandID: .redBull,
            container: container
        )
        let gate = ExpeditionImportApplyingCancellationGate()

        do {
            _ = try await ExpeditionStore.commitImportInBackground(
                prepared,
                replacingPackInstanceID: nil,
                container: container,
                progress: gate.requestCancellationAtApplying,
                shouldCancel: gate.isCancellationRequested
            )
            XCTFail("Cancellation that wins the applying boundary must stop before mutation.")
        } catch is CancellationError {
            // The post-progress boundary check observes the synchronised request.
        }

        let verificationContext = ModelContext(container)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionPack>()), 0)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionItem>()), 0)
        XCTAssertEqual(
            try verificationContext.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()),
            0
        )
    }

    func testStoreChangeAfterExactComparisonRejectsStaleNoOp() async throws {
        let container = try makeContainer()
        let data = try makePackData(itemCount: 100)
        let prepared = try await ExpeditionStore.prepareImportInBackground(
            data: data,
            ownerBrandID: .redBull,
            container: container
        )
        let first = try await ExpeditionStore.commitImportInBackground(
            prepared,
            replacingPackInstanceID: nil,
            container: container
        )
        let beforeContext = ModelContext(container)
        let before = ExpeditionStore.makeBackup(
            packs: try beforeContext.fetch(FetchDescriptor<ExpeditionPack>()),
            associations: try beforeContext.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        )
        let exactPrepared = try await ExpeditionStore.prepareImportInBackground(
            data: data,
            ownerBrandID: .redBull,
            container: container
        )
        let abortGate = ExpeditionImportNthAbortGate(abortOnCall: 3)

        do {
            _ = try await ExpeditionStore.commitImportInBackground(
                exactPrepared,
                replacingPackInstanceID: first.packInstanceID,
                container: container,
                shouldAbort: abortGate.shouldAbort
            )
            XCTFail("A save observed during exact comparison must invalidate the no-op result.")
        } catch ExpeditionStoreError.dataChangedDuringImport {
            // The third check occurs after exact comparison and before the no-op return.
        }

        let afterContext = ModelContext(container)
        let after = ExpeditionStore.makeBackup(
            packs: try afterContext.fetch(FetchDescriptor<ExpeditionPack>()),
            associations: try afterContext.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        )
        XCTAssertEqual(after, before)
    }

    func testPrivateCommitPublishesPackAndAssociationsOnlyAtOneSave() async throws {
        let itemCount = 100
        let container = try makeContainer()
        let context = container.mainContext
        makeCans(count: itemCount, matchingItemCount: itemCount).forEach(context.insert)
        try context.save()
        let prepared = try await ExpeditionStore.prepareImportInBackground(
            data: makePackData(itemCount: itemCount),
            ownerBrandID: .redBull,
            container: container
        )
        let gate = ExpeditionImportSaveGate()
        let task = Task {
            try await ExpeditionStore.commitImportInBackground(
                prepared,
                replacingPackInstanceID: nil,
                container: container,
                willSave: gate.pauseBeforeSave
            )
        }
        await Task.detached { gate.waitUntilPaused() }.value

        let beforeSave = ModelContext(container)
        XCTAssertEqual(try beforeSave.fetchCount(FetchDescriptor<ExpeditionPack>()), 0)
        XCTAssertEqual(try beforeSave.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()), 0)
        gate.resume()
        _ = try await task.value

        let afterSave = ModelContext(container)
        XCTAssertEqual(try afterSave.fetchCount(FetchDescriptor<ExpeditionPack>()), 1)
        XCTAssertEqual(try afterSave.fetchCount(FetchDescriptor<ExpeditionItem>()), itemCount)
        XCTAssertEqual(
            try afterSave.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()),
            itemCount
        )
    }

    func testInjectedSaveFailureRollsBackPackItemsAndAssociations() async throws {
        enum InjectedFailure: Error { case beforeSave }
        let itemCount = 50
        let container = try makeContainer()
        let context = container.mainContext
        makeCans(count: itemCount, matchingItemCount: itemCount).forEach(context.insert)
        try context.save()
        let prepared = try await ExpeditionStore.prepareImportInBackground(
            data: makePackData(itemCount: itemCount),
            ownerBrandID: .redBull,
            container: container
        )

        do {
            _ = try await ExpeditionStore.commitImportInBackground(
                prepared,
                replacingPackInstanceID: nil,
                container: container,
                willSave: { throw InjectedFailure.beforeSave }
            )
            XCTFail("The injected pre-save failure should escape the worker.")
        } catch InjectedFailure.beforeSave {
            // The worker catches the error, rolls back its context, and rethrows the root cause.
        }

        let verificationContext = ModelContext(container)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionPack>()), 0)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionItem>()), 0)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()), 0)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<Can>()), itemCount)
    }

    func testInjectedReplacementFailurePreservesCompleteExistingState() async throws {
        enum InjectedReplacementFailure: Error { case beforeSave }
        let itemCount = 25
        let container = try makeContainer()
        let seedContext = container.mainContext
        makeCans(count: itemCount, matchingItemCount: itemCount).forEach(seedContext.insert)
        try seedContext.save()
        let originalData = try makePackData(itemCount: itemCount)
        let originalPrepared = try await ExpeditionStore.prepareImportInBackground(
            data: originalData,
            ownerBrandID: .redBull,
            container: container
        )
        let original = try await ExpeditionStore.commitImportInBackground(
            originalPrepared,
            replacingPackInstanceID: nil,
            container: container
        )
        let customizationContext = ModelContext(container)
        let customizedPack = try XCTUnwrap(
            customizationContext.fetch(FetchDescriptor<ExpeditionPack>()).first
        )
        customizedPack.customIcon = "🧭"
        customizedPack.isActive = true
        try customizationContext.save()
        let beforeContext = ModelContext(container)
        let before = ExpeditionStore.makeBackup(
            packs: try beforeContext.fetch(FetchDescriptor<ExpeditionPack>()),
            associations: try beforeContext.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        )

        let changedPrepared = try await ExpeditionStore.prepareImportInBackground(
            data: makePackData(itemCount: itemCount + 5, title: "Changed Replacement"),
            ownerBrandID: .redBull,
            container: container
        )
        do {
            _ = try await ExpeditionStore.commitImportInBackground(
                changedPrepared,
                replacingPackInstanceID: original.packInstanceID,
                container: container,
                willSave: { throw InjectedReplacementFailure.beforeSave }
            )
            XCTFail("The injected replacement failure should roll back the private context.")
        } catch InjectedReplacementFailure.beforeSave {
            // The original pack, app-owned metadata, items and links must all remain durable.
        }

        let afterContext = ModelContext(container)
        let after = ExpeditionStore.makeBackup(
            packs: try afterContext.fetch(FetchDescriptor<ExpeditionPack>()),
            associations: try afterContext.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        )
        XCTAssertEqual(after, before)
        XCTAssertEqual(try afterContext.fetchCount(FetchDescriptor<Can>()), itemCount)
    }

    func testExactReplacementIsIdempotent() async throws {
        let container = try makeContainer()
        let data = try makePackData(itemCount: 25)
        let firstPrepared = try await ExpeditionStore.prepareImportInBackground(
            data: data,
            ownerBrandID: .redBull,
            container: container
        )
        let first = try await ExpeditionStore.commitImportInBackground(
            firstPrepared,
            replacingPackInstanceID: nil,
            container: container
        )
        let customizationContext = ModelContext(container)
        let customizedPack = try XCTUnwrap(
            customizationContext.fetch(FetchDescriptor<ExpeditionPack>()).first
        )
        customizedPack.customIcon = "🧭"
        customizedPack.isActive = true
        try customizationContext.save()

        let beforeContext = ModelContext(container)
        let beforePack = try XCTUnwrap(beforeContext.fetch(FetchDescriptor<ExpeditionPack>()).first)
        let beforeCreatedAt = beforePack.createdAt
        let beforeRevision = beforePack.revision
        let beforeUpdatedAt = beforePack.updatedAt
        let beforeImportedAt = beforePack.importedAt
        let beforeCustomIcon = beforePack.customIcon
        let beforeIsActive = beforePack.isActive
        let beforeItemIDs = beforePack.items.map(\.syncID).sorted { $0.uuidString < $1.uuidString }

        let secondPrepared = try await ExpeditionStore.prepareImportInBackground(
            data: data,
            ownerBrandID: .redBull,
            container: container
        )
        let second = try await ExpeditionStore.commitImportInBackground(
            secondPrepared,
            replacingPackInstanceID: first.packInstanceID,
            container: container
        )

        XCTAssertFalse(second.didChangeStore)
        let afterPack = try XCTUnwrap(
            ModelContext(container).fetch(FetchDescriptor<ExpeditionPack>()).first
        )
        XCTAssertEqual(afterPack.createdAt, beforeCreatedAt)
        XCTAssertEqual(afterPack.revision, beforeRevision)
        XCTAssertEqual(afterPack.updatedAt, beforeUpdatedAt)
        XCTAssertEqual(afterPack.importedAt, beforeImportedAt)
        XCTAssertEqual(afterPack.customIcon, beforeCustomIcon)
        XCTAssertEqual(afterPack.isActive, beforeIsActive)
        XCTAssertEqual(
            afterPack.items.map(\.syncID).sorted { $0.uuidString < $1.uuidString },
            beforeItemIDs
        )

        let canContext = ModelContext(container)
        canContext.insert(Can(
            name: "Benchmark Drink 0",
            brandIDRaw: BrandID.redBull.rawValue,
            status: .drank
        ))
        try canContext.save()
        let thirdPrepared = try await ExpeditionStore.prepareImportInBackground(
            data: data,
            ownerBrandID: .redBull,
            container: container
        )
        let third = try await ExpeditionStore.commitImportInBackground(
            thirdPrepared,
            replacingPackInstanceID: first.packInstanceID,
            container: container
        )

        // An exact document may still need newly available automatic links. Only that association
        // is saved; the app-owned pack, clocks, active state, icon and item identities stay intact.
        XCTAssertTrue(third.didChangeStore)
        XCTAssertEqual(third.insertedAssociationCount, 1)
        let linkedContext = ModelContext(container)
        let linkedPack = try XCTUnwrap(
            linkedContext.fetch(FetchDescriptor<ExpeditionPack>()).first
        )
        XCTAssertEqual(linkedPack.createdAt, beforeCreatedAt)
        XCTAssertEqual(linkedPack.revision, beforeRevision)
        XCTAssertEqual(linkedPack.updatedAt, beforeUpdatedAt)
        XCTAssertEqual(linkedPack.importedAt, beforeImportedAt)
        XCTAssertEqual(linkedPack.customIcon, beforeCustomIcon)
        XCTAssertEqual(linkedPack.isActive, beforeIsActive)
        XCTAssertEqual(
            linkedPack.items.map(\.syncID).sorted { $0.uuidString < $1.uuidString },
            beforeItemIDs
        )
        XCTAssertEqual(
            try linkedContext.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()),
            1
        )
    }

    func testCommitRevalidatesAssignmentAfterPreview() async throws {
        let container = try makeContainer()
        let previewOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let prepared = try await ExpeditionStore.prepareImportInBackground(
            data: makePackData(itemCount: 10),
            ownerBrandID: previewOwner,
            container: container
        )
        let conflictingOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let conflictingPack = makeStoredPack(
            ownerBrandID: conflictingOwner,
            sourceBrandID: .redBull
        )
        container.mainContext.insert(conflictingPack)
        try container.mainContext.save()

        do {
            _ = try await ExpeditionStore.commitImportInBackground(
                prepared,
                replacingPackInstanceID: nil,
                container: container
            )
            XCTFail("A stale assignment must be rejected before mutation.")
        } catch ExpeditionStoreError.sourceAlreadyAssigned(let source, let owner) {
            XCTAssertEqual(source, .redBull)
            XCTAssertEqual(owner, conflictingOwner)
        }
        let verificationContext = ModelContext(container)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionPack>()), 1)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<ExpeditionItem>()), 1)
        XCTAssertEqual(try verificationContext.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()), 0)
    }

    private func makePackData(
        itemCount: Int,
        title: String = "Issue 193 Benchmark"
    ) throws -> Data {
        let items = (0..<itemCount).map { index in
            ExpeditionItemDocument(
                itemID: "item-\(index)",
                globalDrinkKey: "red-bull:item-\(index)",
                canonicalName: "Benchmark Drink \(index)",
                brand: "Red Bull",
                aliases: ["Benchmark Alias \(index)"],
                availability: "Current",
                rarity: "Common",
                priority: (index % 5) + 1,
                bestStores: ["Benchmark Shop"],
                notes: ""
            )
        }
        let document = ExpeditionPackDocument(
            schemaVersion: ExpeditionPackParser.currentSchemaVersion,
            brandID: .redBull,
            packID: "red-bull:issue-193-benchmark",
            packType: .custom,
            title: title,
            countryOrRegion: nil,
            lastUpdated: "2026-08-11",
            sourceNotes: "Generated disposable performance fixture.",
            items: items
        )
        return try JSONEncoder().encode(document)
    }

    private func plannerItem(
        key: String,
        name: String,
        owner: String,
        order: Int
    ) -> ExpeditionAutomaticMatchItemInput {
        ExpeditionAutomaticMatchItemInput(
            ownerBrandIDRaw: owner,
            item: ExpeditionItemSnapshot(
                globalDrinkKey: key,
                canonicalName: name,
                brand: "Red Bull",
                aliases: [],
                priority: 1,
                originalOrder: order
            )
        )
    }

    private func plannerCan(
        name: String,
        owner: String
    ) -> ExpeditionAutomaticMatchCanInput {
        ExpeditionAutomaticMatchCanInput(
            syncID: UUID(),
            backupID: UUID(),
            ownerBrandIDRaw: owner,
            name: name,
            statusRawValue: CanStatus.drank.rawValue
        )
    }

    private func makeCans(count: Int, matchingItemCount: Int) -> [Can] {
        (0..<count).map { index in
            let name = index < matchingItemCount
                ? "Benchmark Drink \(index)"
                : "Unrelated Collection Drink \(index)"
            return Can(
                name: name,
                brandIDRaw: BrandID.redBull.rawValue,
                status: index.isMultiple(of: 2) ? .drank : .bought
            )
        }
    }

    private func makeStoredPack(
        ownerBrandID: BrandID,
        sourceBrandID: BrandID
    ) -> ExpeditionPack {
        let item = ExpeditionItem(
            itemID: "stored-item",
            globalDrinkKey: "\(sourceBrandID.rawValue):stored-item",
            brandIDRaw: ownerBrandID.rawValue,
            canonicalName: "Stored Item",
            brand: "Stored Brand",
            aliases: [],
            availability: "Current",
            rarity: "Common",
            priority: 1,
            bestStores: [],
            itemNotes: "",
            originalOrder: 0
        )
        return ExpeditionPack(
            packID: "\(sourceBrandID.rawValue):stored-pack",
            brandIDRaw: ownerBrandID.rawValue,
            packType: .custom,
            title: "Stored Pack",
            countryOrRegion: nil,
            lastUpdated: .now,
            sourceNotes: "",
            items: [item]
        )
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
        _ recorder: ExpeditionImportMainActorHeartbeat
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

    private func logMeasurement(
        phase: String,
        itemCount: Int,
        canCount: Int,
        duration: Double,
        heartbeat: ExpeditionImportMainActorHeartbeat
    ) {
        // Stable keys make before/after evidence reproducible without hardware-specific totals.
        print(
            "SIPPED_EXPEDITION_RESPONSIVENESS phase=\(phase) items=\(itemCount) cans=\(canCount) "
                + "duration_ms=\(String(format: "%.3f", duration)) "
                + "main_actor_max_latency_ms="
                + String(format: "%.3f", heartbeat.maximumDeliveryLatencyMilliseconds)
        )
    }
}

@MainActor
private final class ExpeditionImportMainActorHeartbeat {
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

nonisolated private final class ExpeditionImportProgressRecorder: @unchecked Sendable {
    private let recorded = OSAllocatedUnfairLock(initialState: [ExpeditionImportProgress]())

    func record(_ progress: ExpeditionImportProgress) {
        recorded.withLock { $0.append(progress) }
    }

    var phases: [ExpeditionImportProgress.Phase] {
        recorded.withLock { values in
            var result: [ExpeditionImportProgress.Phase] = []
            for phase in values.map(\.phase) where !result.contains(phase) {
                result.append(phase)
            }
            return result
        }
    }
}

nonisolated private final class ExpeditionImportProgressGate: @unchecked Sendable {
    private let didPause = OSAllocatedUnfairLock(initialState: false)
    private let paused = DispatchSemaphore(value: 0)
    private let continuation = DispatchSemaphore(value: 0)

    func pauseAtFirstMatchingProgress(_ progress: ExpeditionImportProgress) {
        guard progress.phase == .matching, progress.completed == 0 else { return }
        let shouldPause = didPause.withLock { didPause in
            guard !didPause else { return false }
            didPause = true
            return true
        }
        guard shouldPause else { return }
        paused.signal()
        continuation.wait()
    }

    func waitUntilPaused() {
        paused.wait()
    }

    func resume() {
        continuation.signal()
    }
}

nonisolated private final class ExpeditionImportValidationGate: @unchecked Sendable {
    private let didPause = OSAllocatedUnfairLock(initialState: false)
    private let paused = DispatchSemaphore(value: 0)
    private let continuation = DispatchSemaphore(value: 0)

    func pauseAtValidationStart(_ progress: ExpeditionImportProgress) {
        guard progress.phase == .validating, progress.completed == 0 else { return }
        let shouldPause = didPause.withLock { didPause in
            guard !didPause else { return false }
            didPause = true
            return true
        }
        guard shouldPause else { return }
        paused.signal()
        continuation.wait()
    }

    func waitUntilPaused() {
        paused.wait()
    }

    func resume() {
        continuation.signal()
    }
}

nonisolated private final class ExpeditionImportApplyingCancellationGate: @unchecked Sendable {
    private let requested = OSAllocatedUnfairLock(initialState: false)

    func requestCancellationAtApplying(_ progress: ExpeditionImportProgress) {
        guard progress.phase == .applying, progress.completed == 0 else { return }
        requested.withLock { $0 = true }
    }

    func isCancellationRequested() -> Bool {
        requested.withLock { $0 }
    }
}

nonisolated private final class ExpeditionImportNthAbortGate: @unchecked Sendable {
    nonisolated private struct State: Sendable {
        var callCount = 0
        let abortOnCall: Int
    }

    private let state: OSAllocatedUnfairLock<State>

    init(abortOnCall: Int) {
        state = OSAllocatedUnfairLock(
            initialState: State(callCount: 0, abortOnCall: abortOnCall)
        )
    }

    func shouldAbort() -> Bool {
        state.withLock { state in
            state.callCount += 1
            return state.callCount >= state.abortOnCall
        }
    }
}

nonisolated private final class ExpeditionImportSaveGate: @unchecked Sendable {
    private let paused = DispatchSemaphore(value: 0)
    private let continuation = DispatchSemaphore(value: 0)

    func pauseBeforeSave() throws {
        paused.signal()
        continuation.wait()
    }

    func waitUntilPaused() {
        paused.wait()
    }

    func resume() {
        continuation.signal()
    }
}
