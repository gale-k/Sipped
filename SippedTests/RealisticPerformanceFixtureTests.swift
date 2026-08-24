import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class RealisticPerformanceFixtureTests: XCTestCase {
    func testSupportedScaleIdentifiersAndUpperBoundAreExplicit() {
        XCTAssertEqual(
            SippedRealisticPerformanceFixtureSpecification.supportedCanCounts,
            [1, 100, 1_000, 5_000]
        )
        XCTAssertEqual(
            SippedRealisticPerformanceFixtureSpecification(
                fixtureIdentifier: "realistic-performance-5000"
            )?.canCount,
            5_000
        )
        XCTAssertNil(SippedRealisticPerformanceFixtureSpecification(
            fixtureIdentifier: "realistic-performance-5001"
        ))
        XCTAssertNil(SippedRealisticPerformanceFixtureSpecification(
            fixtureIdentifier: "unrelated-fixture"
        ))
    }

    func testGeneratedFixtureCountsRelationshipsAndIdentityAtEveryScale() throws {
        for canCount in SippedRealisticPerformanceFixtureSpecification.supportedCanCounts {
            let specification = try XCTUnwrap(
                SippedRealisticPerformanceFixtureSpecification(canCount: canCount)
            )
            let container = try SippedStoreConfiguration.makeV4TestContainer()
            let context = ModelContext(container)
            SippedRealisticPerformanceFixture.install(
                specification: specification,
                in: context,
                thumbnailPhotoData: Data([0x19, 0x80]),
                largePhotoData: Data([0x19, 0x81, 0x98])
            )
            try context.save()

            let cans = try context.fetch(FetchDescriptor<Can>())
            let tags = try context.fetch(FetchDescriptor<Tag>())
            let packs = try context.fetch(FetchDescriptor<ExpeditionPack>())
            let items = try context.fetch(FetchDescriptor<ExpeditionItem>())
            let associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())

            XCTAssertEqual(cans.count, specification.canCount)
            XCTAssertEqual(tags.count, specification.tagCount)
            XCTAssertEqual(packs.count, specification.expeditionPackCount)
            XCTAssertEqual(items.count, specification.expeditionItemCount)
            XCTAssertEqual(associations.count, specification.associationCount)
            XCTAssertEqual(packs.flatMap(\.items).count, specification.expeditionItemCount)
            XCTAssertEqual(Set(cans.map(\.syncID)).count, specification.canCount)
            XCTAssertEqual(Set(cans.map(\.backupID)).count, specification.canCount)

            let fixtureAuditDate = Date(timeIntervalSince1970: 1_786_579_200)
            XCTAssertLessThanOrEqual(
                try XCTUnwrap(cans.map(\.updatedAt).max()),
                fixtureAuditDate,
                "A realistic history fixture must not contain future activity."
            )
            if canCount >= 1_000 {
                let oldest = try XCTUnwrap(cans.map(\.updatedAt).min())
                let newest = try XCTUnwrap(cans.map(\.updatedAt).max())
                XCTAssertGreaterThanOrEqual(
                    newest.timeIntervalSince(oldest),
                    9 * 365 * 86_400,
                    "The large fixtures must exercise at least nine years of history."
                )
            }

            for index in 0..<specification.canCount {
                let expectedID = SippedRealisticPerformanceFixture.deterministicUUID(
                    namespace: 0x198C,
                    index: index
                )
                let can = try XCTUnwrap(cans.first { $0.syncID == expectedID })
                XCTAssertEqual(
                    can.brandIDRaw,
                    SippedRealisticPerformanceFixture.brandIDs[
                        specification.brandOffset(forCanAt: index)
                    ]
                )
                XCTAssertEqual(can.flavourTags.count, 3)
                XCTAssertEqual(can.editionTags.count, 2)
                XCTAssertEqual(can.specialTags.count, 2)
                XCTAssertEqual(can.displayOccasionTags.count, 2)
                XCTAssertEqual(can.displayMoodTags.count, 2)
                XCTAssertEqual(
                    can.photoData,
                    expectedPhotoData(specification.photoKind(forCanAt: index))
                )
            }

            XCTAssertTrue(associations.allSatisfy { association in
                guard let target = association.targetCan else { return false }
                return association.hasMatchingBrand(with: target)
            })
            XCTAssertEqual(
                packs.filter(\.isActive).count,
                1,
                "Exactly one synthetic Expedition Pack should own active selection."
            )
        }
    }

    func testGeneratedFixtureIsByteForByteDeterministicForPortableValues() throws {
        let specification = try XCTUnwrap(
            SippedRealisticPerformanceFixtureSpecification(canCount: 100)
        )
        let first = try makePortableSnapshot(specification: specification)
        let second = try makePortableSnapshot(specification: specification)

        XCTAssertEqual(first, second)
    }

    func testDenseContextCatalogueUsesStableSyntheticPresetIdentity() throws {
        let first = SippedRealisticPerformanceFixture.contextCatalogueDocument()
        let second = SippedRealisticPerformanceFixture.contextCatalogueDocument()

        XCTAssertEqual(first, second)
        XCTAssertEqual(first.presets(for: .occasion).count, 24)
        XCTAssertEqual(first.presets(for: .mood).count, 24)
        XCTAssertTrue(first.presets.allSatisfy {
            $0.name.contains("Occasion") || $0.name.contains("Mood")
        })
        XCTAssertNoThrow(try first.validated())
    }

    func testProductionStatsCalculatorReturnsExactResultsAtEveryScale() throws {
        let allTagSelection = "__all__"
        for canCount in SippedRealisticPerformanceFixtureSpecification.supportedCanCounts {
            let specification = try XCTUnwrap(
                SippedRealisticPerformanceFixtureSpecification(canCount: canCount)
            )
            let store = try makeFixtureStore(specification: specification)
            let request = statsRequest(scope: .allIncludingDisabled, allTagSelection: allTagSelection)
            let output = StatsAnalysisCalculator.calculate(StatsAnalysisInput(
                request: request,
                records: store.cans.map(StatsAnalysisRecord.init(can:)),
                tags: store.tags.map(StatsAnalysisTag.init(tag:)),
                brandNames: brandNames(),
                allTagSelection: allTagSelection
            ))

            // These expectations come from the fixture's index formulas rather than from Stats,
            // so a future filter/count regression cannot make both sides fail in the same way.
            XCTAssertEqual(output.filteredCanIDs.count, canCount)
            XCTAssertEqual(output.drankCount, (canCount + 2) / 3)
            XCTAssertEqual(output.boughtCount, (canCount + 1) / 3)
            XCTAssertEqual(output.wishlistCount, canCount / 3)
            XCTAssertEqual(
                output.flavourTagCount,
                Set(store.cans.flatMap(\.flavourTags).map(\.persistentModelID)).count
            )
            XCTAssertEqual(
                output.editionTagCount,
                Set(store.cans.flatMap(\.editionTags).map(\.persistentModelID)).count
            )
            XCTAssertEqual(
                output.specialTagCount,
                Set(store.cans.flatMap(\.specialTags).map(\.persistentModelID)).count
            )
        }
    }

    func testV13V14AndV15ArchivesRestoreTheRealisticContract() async throws {
        let specification = try XCTUnwrap(
            SippedRealisticPerformanceFixtureSpecification(canCount: 100)
        )
        let source = try makeFixtureStore(specification: specification)
        let snapshot = CollectionExporter.makeSnapshot(
            from: source.cans,
            tags: source.tags,
            expeditionPacks: source.packs,
            expeditionAssociations: source.associations,
            brandPreferences: SippedRealisticPerformanceFixture.brandPreferencesDocument()
        )
        var metrics: [ArchiveValidationMetric] = []

        for version in CollectionExporter.readableVersions.sorted() {
            let exportStartedAt = CFAbsoluteTimeGetCurrent()
            let archiveData = try CollectionExporter.makeZipData(
                snapshot: snapshot,
                version: version
            )
            let exportMilliseconds = elapsedMilliseconds(since: exportStartedAt)
            let archiveURL = FileManager.default.temporaryDirectory.appendingPathComponent(
                "sipped-issue-198-v\(version)-\(UUID().uuidString).zip"
            )
            try archiveData.write(to: archiveURL, options: .atomic)
            defer { try? FileManager.default.removeItem(at: archiveURL) }

            let analysisStartedAt = CFAbsoluteTimeGetCurrent()
            let analysis = try BackupRestorer.analyze(at: archiveURL, existingCans: [])
            let analysisMilliseconds = elapsedMilliseconds(since: analysisStartedAt)
            XCTAssertEqual(analysis.export.version, version)
            XCTAssertEqual(analysis.newCans.count, specification.canCount)
            XCTAssertEqual(analysis.export.tagNutrition.count, specification.tagCount)
            XCTAssertEqual(
                analysis.export.expeditions?.packs.count,
                specification.expeditionPackCount
            )

            let targetContainer = try SippedStoreConfiguration.makeV4TestContainer()
            let plan = try analysis.makeCommitPlan(
                replacingIDs: [],
                replacingExpeditionPackIDs: [],
                mode: .merge
            )
            let commitStartedAt = CFAbsoluteTimeGetCurrent()
            _ = try await BackupRestorer.commitInBackground(
                plan,
                container: targetContainer
            )
            let commitMilliseconds = elapsedMilliseconds(since: commitStartedAt)
            let target = ModelContext(targetContainer)

            // Verify durable outcomes, not only successful decoding. This catches legacy metadata
            // changes that parse but fail to reconstruct relationships or Expedition state.
            XCTAssertEqual(try target.fetchCount(FetchDescriptor<Can>()), specification.canCount)
            XCTAssertEqual(try target.fetchCount(FetchDescriptor<Tag>()), specification.tagCount)
            XCTAssertEqual(
                try target.fetchCount(FetchDescriptor<ExpeditionPack>()),
                specification.expeditionPackCount
            )
            XCTAssertEqual(
                try target.fetchCount(FetchDescriptor<ExpeditionItem>()),
                specification.expeditionItemCount
            )
            XCTAssertEqual(
                try target.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()),
                specification.associationCount
            )
            metrics.append(ArchiveValidationMetric(
                version: version,
                records: specification.canCount,
                archiveBytes: archiveData.count,
                exportMilliseconds: exportMilliseconds,
                analysisMilliseconds: analysisMilliseconds,
                commitMilliseconds: commitMilliseconds
            ))
        }

        // Keep exact phase timings in the xcresult so the audit report can distinguish archive
        // creation, validation/matching and the one atomic restore commit for every readable version.
        let attachment = XCTAttachment(
            data: try JSONEncoder().encode(metrics),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "issue-198-backup-v13-v14-v15-v16-realistic-100.json"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testV16UpperBoundBackupPhasesRestoreExactDurableState() async throws {
        let specification = try XCTUnwrap(
            SippedRealisticPerformanceFixtureSpecification(canCount: 5_000)
        )
        let source = try makeFixtureStore(specification: specification)

        let snapshotStartedAt = CFAbsoluteTimeGetCurrent()
        let snapshot = try await CollectionExporter.makeSnapshotResponsively(
            from: source.cans,
            tags: source.tags,
            expeditionPacks: source.packs,
            expeditionAssociations: source.associations,
            brandPreferences: SippedRealisticPerformanceFixture.brandPreferencesDocument()
        )
        let snapshotMilliseconds = elapsedMilliseconds(since: snapshotStartedAt)

        let archiveStartedAt = CFAbsoluteTimeGetCurrent()
        let archiveWorker = Task.detached(priority: .userInitiated) {
            try CollectionExporter.makeZipData(
                snapshot: snapshot,
                version: CollectionExporter.currentVersion
            )
        }
        let archiveData = try await archiveWorker.value
        let archiveMilliseconds = elapsedMilliseconds(since: archiveStartedAt)
        let archiveURL = FileManager.default.temporaryDirectory.appendingPathComponent(
            "sipped-issue-198-upper-bound-\(UUID().uuidString).zip"
        )
        try archiveData.write(to: archiveURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        let analysisSession = BackupRestoreAnalysisSession(
            existingCans: [],
            existingExpeditionPacks: [],
            existingExpeditionAssociations: []
        )
        let analysisInput = analysisSession.input
        let analysisStartedAt = CFAbsoluteTimeGetCurrent()
        let analysisWorker = Task.detached(priority: .userInitiated) {
            try BackupRestorer.prepareAnalysis(at: archiveURL, input: analysisInput)
        }
        let preparedAnalysis = try await analysisWorker.value
        let analysis = try await analysisSession.materializeResponsively(
            preparedAnalysis,
            currentCans: [],
            currentExpeditionPacks: [],
            currentExpeditionAssociations: []
        )
        let analysisMilliseconds = elapsedMilliseconds(since: analysisStartedAt)
        XCTAssertEqual(analysis.newCans.count, specification.canCount)

        let targetContainer = try SippedStoreConfiguration.makeV7TestContainer()
        let plan = try analysis.makeCommitPlan(
            replacingIDs: [],
            replacingExpeditionPackIDs: [],
            mode: .merge
        )
        let commitStartedAt = CFAbsoluteTimeGetCurrent()
        _ = try await BackupRestorer.commitInBackground(plan, container: targetContainer)
        let commitMilliseconds = elapsedMilliseconds(since: commitStartedAt)
        let target = ModelContext(targetContainer)

        // Counts cover every persisted graph boundary in the fixture. Legacy field parity remains
        // covered by the v13-v18 test above, while this case proves current-format scale.
        XCTAssertEqual(try target.fetchCount(FetchDescriptor<Can>()), specification.canCount)
        XCTAssertEqual(try target.fetchCount(FetchDescriptor<Tag>()), specification.tagCount)
        XCTAssertEqual(
            try target.fetchCount(FetchDescriptor<ExpeditionPack>()),
            specification.expeditionPackCount
        )
        XCTAssertEqual(
            try target.fetchCount(FetchDescriptor<ExpeditionItem>()),
            specification.expeditionItemCount
        )
        XCTAssertEqual(
            try target.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()),
            specification.associationCount
        )

        // The first clean macOS baseline was 660/1,085/4,900/8,139 ms. These approximately
        // three-times ceilings tolerate shared CI hardware while catching an accidental return to
        // repeated scans, main-actor serialization or per-record saves at the 5,000-record bound.
        XCTAssertLessThanOrEqual(snapshotMilliseconds, 2_500)
        XCTAssertLessThanOrEqual(archiveMilliseconds, 4_000)
        XCTAssertLessThanOrEqual(analysisMilliseconds, 15_000)
        XCTAssertLessThanOrEqual(commitMilliseconds, 25_000)

        let metric = UpperBoundBackupMetric(
            version: CollectionExporter.currentVersion,
            records: specification.canCount,
            tags: specification.tagCount,
            expeditionItems: specification.expeditionItemCount,
            associations: specification.associationCount,
            archiveBytes: archiveData.count,
            snapshotMilliseconds: snapshotMilliseconds,
            archiveMilliseconds: archiveMilliseconds,
            analysisMilliseconds: analysisMilliseconds,
            commitMilliseconds: commitMilliseconds
        )
        let attachment = XCTAttachment(
            data: try JSONEncoder().encode(metric),
            uniformTypeIdentifier: "public.json"
        )
        attachment.name = "issue-233-backup-v16-realistic-5000.json"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private struct PortableCan: Equatable {
        let syncID: UUID
        let backupID: UUID
        let name: String
        let brandIDRaw: String
        let status: CanStatus
        let flavourIDs: [UUID]
        let editionIDs: [UUID]
        let specialIDs: [UUID]
        let occasions: [String]
        let moods: [String]
    }

    private struct FixtureStore {
        let cans: [Can]
        let tags: [Tag]
        let packs: [ExpeditionPack]
        let associations: [GlobalDrinkAssociation]
    }

    private struct ArchiveValidationMetric: Codable {
        let version: Int
        let records: Int
        let archiveBytes: Int
        let exportMilliseconds: Double
        let analysisMilliseconds: Double
        let commitMilliseconds: Double
    }

    private struct UpperBoundBackupMetric: Codable {
        let version: Int
        let records: Int
        let tags: Int
        let expeditionItems: Int
        let associations: Int
        let archiveBytes: Int
        let snapshotMilliseconds: Double
        let archiveMilliseconds: Double
        let analysisMilliseconds: Double
        let commitMilliseconds: Double
    }

    private func makeFixtureStore(
        specification: SippedRealisticPerformanceFixtureSpecification
    ) throws -> FixtureStore {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let context = ModelContext(container)
        SippedRealisticPerformanceFixture.install(
            specification: specification,
            in: context,
            thumbnailPhotoData: Data([0x19, 0x80]),
            largePhotoData: Data([0x19, 0x81, 0x98])
        )
        try context.save()
        return FixtureStore(
            cans: try context.fetch(FetchDescriptor<Can>()),
            tags: try context.fetch(FetchDescriptor<Tag>()),
            packs: try context.fetch(FetchDescriptor<ExpeditionPack>()),
            associations: try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        )
    }

    private func statsRequest(
        scope: BrandScope,
        allTagSelection: String
    ) -> StatsAnalysisRequest {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return StatsAnalysisRequest(
            scope: scope,
            sourceRevision: StatsSourceRevision(
                brands: [],
                globalSpecialMembership: StatsMembershipFingerprint(),
                globalSpecialMutation: 0
            ),
            preferencesRevision: 1,
            defaultsRevision: 1,
            calendar: calendar,
            calendarReferenceDay: Date(timeIntervalSince1970: 1_800_000_000),
            wishlistFeaturesEnabled: true,
            selectedStatus: nil,
            selectedEditionName: allTagSelection,
            selectedSpecialName: allTagSelection,
            selectedFlavourName: allTagSelection
        )
    }

    private func brandNames() -> [BrandID: String] {
        Dictionary(uniqueKeysWithValues:
            SippedRealisticPerformanceFixture.brandPreferencesDocument().brands.map {
                (BrandID(rawValue: $0.brandIDRaw), $0.displayName ?? $0.brandIDRaw)
            }
        )
    }

    private func elapsedMilliseconds(since start: CFAbsoluteTime) -> Double {
        (CFAbsoluteTimeGetCurrent() - start) * 1_000
    }

    private func makePortableSnapshot(
        specification: SippedRealisticPerformanceFixtureSpecification
    ) throws -> [PortableCan] {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let context = ModelContext(container)
        SippedRealisticPerformanceFixture.install(
            specification: specification,
            in: context,
            thumbnailPhotoData: Data([0x19, 0x80]),
            largePhotoData: Data([0x19, 0x81, 0x98])
        )
        try context.save()
        return try context.fetch(FetchDescriptor<Can>())
            .map { can in
                PortableCan(
                    syncID: can.syncID,
                    backupID: can.backupID,
                    name: can.name,
                    brandIDRaw: can.brandIDRaw,
                    status: can.status,
                    flavourIDs: can.flavourTags.map(\.syncID).sorted(by: uuidPrecedes),
                    editionIDs: can.editionTags.map(\.syncID).sorted(by: uuidPrecedes),
                    specialIDs: can.specialTags.map(\.syncID).sorted(by: uuidPrecedes),
                    occasions: can.displayOccasionTags,
                    moods: can.displayMoodTags
                )
            }
            .sorted { uuidPrecedes($0.syncID, $1.syncID) }
    }

    private func expectedPhotoData(_ kind: SippedRealisticPerformancePhotoKind) -> Data? {
        switch kind {
        case .none: nil
        case .thumbnail: Data([0x19, 0x80])
        case .large: Data([0x19, 0x81, 0x98])
        }
    }

    private func uuidPrecedes(_ lhs: UUID, _ rhs: UUID) -> Bool {
        lhs.uuidString < rhs.uuidString
    }
}
