import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class NutritionSafetyTests: XCTestCase {
    func testSharedInputContractPreservesMissingZeroUnitsAndLargeValidValues() {
        // The exact boundaries are a public data contract, rather than an implementation detail.
        let maxima: [(NutritionMetric, Int, String)] = [
            (.caffeine, 10_000, "mg"), (.taurine, 100_000, "mg"), (.sugar, 1_000, "g")
        ]
        for (metric, maximum, unit) in maxima {
            XCTAssertTrue(metric.isValid(nil))
            XCTAssertTrue(metric.isValidInput(" \n"))
            XCTAssertTrue(metric.isValidInput("0"))
            XCTAssertTrue(metric.isValidInput(" \(maximum)\(unit.uppercased()) "))
            XCTAssertEqual(metric.parsedInput("\(maximum)\(unit)"), maximum)
            XCTAssertEqual(metric.total([nil, 0, maximum, 1]), maximum + 1)
            XCTAssertEqual(metric.total([nil, nil]), 0)
            for invalid in [Int.min, -1, maximum + 1, Int.max] {
                XCTAssertFalse(metric.isValid(invalid))
                XCTAssertFalse(metric.isValidInput(String(invalid)))
                XCTAssertNil(metric.total([0, invalid, 1]))
            }
            for malformed in ["1.5", "NaN", "12ml", String(Int.max) + "0"] {
                XCTAssertFalse(metric.isValidInput(malformed))
            }
        }
    }

    func testAggregateOverflowAndUnavailableSubtotalsNeverWrapOrPublishPartialValues() {
        // Brand subtotals have no per-drink ceiling. Exercise the representable limit directly,
        // including exact Int.max, to distinguish overflow rejection from arbitrary saturation.
        XCTAssertEqual(NutritionTotals.combine([Int.max - 1, 1]), Int.max)
        XCTAssertNil(NutritionTotals.combine([Int.max, 1]))
        XCTAssertNil(NutritionTotals.combine([1, nil, 2]))
        XCTAssertNil(NutritionTotals.combine([Int.min, Int.max]))
        XCTAssertNil(NutritionTotals.add(1, to: Int.max))
        XCTAssertEqual(NutritionTotals.combine([]), 0)
    }

    func testPersistedUnsafeNutritionLeavesStatsBrandSummariesAndAchievementsUsable() async throws {
        for unsafe in [Int.min, -1, Int.max] {
            // Deliberately save through SwiftData to model data that predates the import limits.
            let container = try SippedStoreConfiguration.makeV9TestContainer()
            let first = drankCan("Unsafe", value: unsafe)
            let second = drankCan("One", value: 1)
            container.mainContext.insert(first)
            container.mainContext.insert(second)
            try container.mainContext.save()
            let cans = try ModelContext(container).fetch(FetchDescriptor<Can>())

            let stats = statsOutput(cans: cans)
            XCTAssertEqual(stats.drankCount, 2)
            XCTAssertNil(stats.totalCaffeineMilligrams)
            XCTAssertNil(stats.totalTaurineMilligrams)
            XCTAssertNil(stats.totalSugarGrams)

            let brands = await brandResult(cans: cans)
            let summary = try XCTUnwrap(brands.brandSummaries.first)
            XCTAssertEqual(summary.drankCount, 2)
            XCTAssertNil(summary.knownCaffeineMilligrams)
            XCTAssertNil(summary.knownTaurineMilligrams)
            XCTAssertNil(summary.knownSugarGrams)
            XCTAssertNil(brands.knownCaffeineMilligrams)
            XCTAssertNil(BrandTrackingCalculator.aggregate(cans.map(BrandTrackingSnapshot.init(can:))).knownCaffeineMilligrams)

            let achievements = AchievementEngine.makeSnapshot(cans: cans, allTags: []).achievements
            for id in [AchievementID.caffeineAddict, .sugarRush, .sweetReceipt, .syrupLedger] {
                let achievement = try XCTUnwrap(achievements.first { $0.definitionID == id })
                XCTAssertFalse(achievement.isUnlocked)
                XCTAssertNil(achievement.progress)
            }
            XCTAssertTrue(try XCTUnwrap(achievements.first { $0.definitionID == .firstSip }).isUnlocked)
            XCTAssertTrue(cans.contains { $0.customCaffeineMilligrams == unsafe })
        }
    }

    func testUnsafeEditionDefaultDoesNotFallThroughButExplicitOverrideStillWins() async throws {
        let edition = Tag(name: "Unsafe Edition", kind: .edition, brandIDRaw: BrandID.monsterEnergy.rawValue,
                          caffeineMilligrams: Int.max, taurineMilligrams: 2_000, sugarGrams: 55)
        let inherited = Can(name: "Inherited", brandIDRaw: BrandID.monsterEnergy.rawValue,
                            status: .drank, dateDrank: .now, editionTags: [edition])
        let explicit = drankCan("Explicit", value: 0)
        explicit.editionTags = [edition]

        // An invalid inherited value is evidence of an unavailable total, not permission to
        // substitute Monster's fallback. Independent taurine/sugar values remain usable.
        let stats = statsOutput(cans: [inherited, explicit], tags: [edition])
        XCTAssertNil(stats.totalCaffeineMilligrams)
        XCTAssertEqual(stats.totalTaurineMilligrams, 2_000)
        XCTAssertEqual(stats.totalSugarGrams, 55)
        XCTAssertEqual(statsOutput(cans: [explicit], tags: [edition]).totalCaffeineMilligrams, 0)
        let brands = await brandResult(cans: [inherited, explicit])
        XCTAssertNil(brands.knownCaffeineMilligrams)
    }

    func testLargeValidZeroAndMissingNutritionRetainNormalConsumerSemantics() async throws {
        let largest = drankCan("Large", value: nil)
        largest.customCaffeineMilligrams = 10_000
        largest.customTaurineMilligrams = 100_000
        largest.customSugarGrams = 1_000
        let zero = drankCan("Zero", value: 0)
        let legacy = drankCan("Monster fallback", value: nil)
        let missing = drankCan("Unknown Red Bull", value: nil)
        missing.brandIDRaw = BrandID.redBull.rawValue
        let bought = drankCan("Not consumed", value: Int.max)
        bought.status = .bought

        // Preserve Drank-only totals, Monster's fallback, and missing Red Bull metadata. A valid
        // explicit zero does not become either a fallback or an unavailable measurement.
        let cans = [largest, zero, legacy, missing, bought]
        let stats = statsOutput(cans: cans)
        XCTAssertEqual(stats.totalCaffeineMilligrams, 10_160)
        XCTAssertEqual(stats.totalTaurineMilligrams, 102_000)
        XCTAssertEqual(stats.totalSugarGrams, 1_055)
        let brands = await brandResult(cans: cans)
        XCTAssertEqual(brands.knownCaffeineMilligrams, 10_160)
        let achievements = AchievementEngine.makeSnapshot(cans: cans, allTags: []).achievements
        XCTAssertTrue(try XCTUnwrap(achievements.first { $0.definitionID == .caffeineAddict }).isUnlocked)
        XCTAssertTrue(try XCTUnwrap(achievements.first { $0.definitionID == .syrupLedger }).isUnlocked)
    }

    func testUnsafeV18DrinkOrTagIsRejectedBeforeTargetAndPreferencesChange() async throws {
        let canKeys: [ReferenceWritableKeyPath<Can, Int?>] = [
            \.customCaffeineMilligrams, \.customTaurineMilligrams, \.customSugarGrams
        ]
        let tagKeys: [ReferenceWritableKeyPath<Tag, Int?>] = [\.caffeineMilligrams, \.taurineMilligrams, \.sugarGrams]
        for index in canKeys.indices {
            for invalid in [Int.max, NutritionMetric.allCases[index].range.upperBound + 1, -1] {
                for invalidTag in [false, true] {
                    let container = try SippedStoreConfiguration.makeV9TestContainer()
                    let target = drankCan("Existing target", value: 42)
                    let preference = SippedSchemaV4.PortableBrandPreference(brandIDRaw: BrandID.monsterEnergy.rawValue,
                                                             isEnabled: true, displayName: "Keep this name")
                    container.mainContext.insert(target)
                    container.mainContext.insert(preference)
                    try container.mainContext.save()

                    let first = drankCan("Incoming extreme", value: 0)
                    let second = drankCan("Incoming one", value: 1)
                    let tag = Tag(name: "Incoming Edition", kind: .edition, brandIDRaw: BrandID.monsterEnergy.rawValue)
                    if invalidTag { tag[keyPath: tagKeys[index]] = invalid }
                    else { first[keyPath: canKeys[index]] = invalid }
                    var incomingPreferences = BrandPreferencesDocument.defaultDocument()
                    incomingPreferences.setEnabled(true, for: .redBull)
                    let snapshot = CollectionExporter.makeSnapshot(
                        from: [first, second], tags: [tag],
                        brandPreferences: incomingPreferences
                    )
                    let url = try writeArchive(snapshot, version: 18)
                    defer { try? FileManager.default.removeItem(at: url) }

                    // This is the audit's production-exported Int.max + 1 fixture. Also cover each
                    // metric's first rejected value and negative detached tag defaults.
                    XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [target]))
                    let export = try decodedExport(at: url)
                    let analysis = BackupRestoreAnalysis(export: export, scope: try XCTUnwrap(export.backupScope),
                                                         newCans: export.cans.map { ($0, nil) }, duplicates: [])
                    XCTAssertThrowsError(try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .replace))
                    XCTAssertThrowsError(try BackupRestorer.restore(analysis, replacingIDs: [], mode: .replace,
                                                                   context: container.mainContext, existingTags: []))

                    // A fabricated commit plan must fail too, before the worker deletes existing
                    // records, updates defaults, or saves anything to the isolated V9 destination.
                    let plan = BackupRestoreCommitPlan(export: export, scope: analysis.scope,
                        newCans: export.cans.map { PreparedBackupRestoreCan(incoming: $0, photoData: nil) },
                        replacements: [], expeditions: export.expeditions, mode: .replace,
                        sourceFingerprint: nil, replacingPackagingConflictIDs: [],
                        photoGalleriesByCanID: [:], voiceNotesByCanID: [:])
                    do {
                        _ = try await BackupRestorer.commitInBackground(plan, container: container)
                        XCTFail("Unsafe nutrition must not reach the save boundary")
                    } catch {
                        XCTAssertTrue(error.localizedDescription.contains("nutrition"))
                    }
                    XCTAssertFalse(container.mainContext.hasChanges)
                    let saved = try ModelContext(container).fetch(FetchDescriptor<Can>())
                    XCTAssertEqual(saved.map(\.name), ["Existing target"])
                    XCTAssertEqual(saved.first?.customCaffeineMilligrams, 42)
                    XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Tag>()), 0)
                    let savedPreferences = try ModelContext(container).fetch(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>())
                    XCTAssertEqual(savedPreferences.count, 1)
                    XCTAssertEqual(savedPreferences.first?.displayName, "Keep this name")
                    XCTAssertEqual(savedPreferences.first?.isEnabled, true)
                }
            }
        }
    }

    func testValidNutritionRoundTripsEverySupportedBackupVersion() throws {
        let largest = drankCan("Largest valid", value: 0)
        largest.customCaffeineMilligrams = 10_000
        largest.customTaurineMilligrams = 100_000
        largest.customSugarGrams = 1_000
        let zero = drankCan("Explicit zero", value: 0)
        let inherited = drankCan("Inherited", value: nil)
        let edition = Tag(name: "Large defaults", kind: .edition, brandIDRaw: BrandID.monsterEnergy.rawValue,
                          caffeineMilligrams: 10_000, taurineMilligrams: 100_000, sugarGrams: 1_000)
        inherited.editionTags = [edition]
        let snapshot = CollectionExporter.makeSnapshot(from: [largest, zero, inherited], tags: [edition])

        // Round-trip via the real ZIP writer, analyzer, restore and saved V9 models for v13–v18.
        for version in CollectionExporter.readableVersions.sorted() {
            let url = try writeArchive(snapshot, version: version)
            defer { try? FileManager.default.removeItem(at: url) }
            let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
            let container = try SippedStoreConfiguration.makeV9TestContainer()
            XCTAssertEqual(try BackupRestorer.restore(analysis, replacingIDs: [], context: container.mainContext, existingTags: []), 3)
            try container.mainContext.save()
            let restored = try ModelContext(container).fetch(FetchDescriptor<Can>())
            XCTAssertEqual(restored.first { $0.name == "Largest valid" }?.customTaurineMilligrams, 100_000)
            XCTAssertEqual(restored.first { $0.name == "Explicit zero" }?.customSugarGrams, 0)
            XCTAssertNil(restored.first { $0.name == "Inherited" }?.customCaffeineMilligrams)
            XCTAssertEqual(statsOutput(cans: restored).totalCaffeineMilligrams, 20_000)
        }
    }

    // All fixtures carry dates and unique identities so nutrition is the only malformed field.
    private func drankCan(_ name: String, value: Int?) -> Can {
        Can(name: name, brandIDRaw: BrandID.monsterEnergy.rawValue, status: .drank, dateDrank: .now,
            customCaffeineMilligrams: value, customTaurineMilligrams: value, customSugarGrams: value)
    }

    private func statsOutput(cans: [Can], tags: [Tag] = []) -> StatsAnalysisOutput {
        let request = StatsAnalysisRequest(scope: .allIncludingDisabled,
            sourceRevision: StatsSourceRevision(brands: [], globalSpecialMembership: StatsMembershipFingerprint(), globalSpecialMutation: 0),
            preferencesRevision: 0, defaultsRevision: 0, calendar: .current, calendarReferenceDay: .now,
            wishlistFeaturesEnabled: true, selectedStatus: nil, selectedEditionName: "All",
            selectedSpecialName: "All", selectedFlavourName: "All")
        return StatsAnalysisCalculator.calculate(StatsAnalysisInput(request: request,
            records: cans.map(StatsAnalysisRecord.init(can:)), tags: tags.map(StatsAnalysisTag.init(tag:)),
            brandNames: [:], allTagSelection: "All"))
    }

    private func brandResult(cans: [Can]) async -> BrandStatisticsResult {
        await BrandStatisticsRepository().statistics(scope: .allIncludingDisabled,
            preferences: .defaultDocument(), records: cans.map(BrandStatisticsRecordSnapshot.init(can:)),
            timeRange: .allTime, filter: .all, revision: .init(records: 1, preferences: 1))
    }

    private func writeArchive(_ snapshot: CollectionExporter.Snapshot, version: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nutrition-safety-\(UUID()).zip")
        try CollectionExporter.makeZipData(snapshot: snapshot, version: version).write(to: url, options: .atomic)
        return url
    }

    private func decodedExport(at url: URL) throws -> CollectionExport {
        let entries = try StoredZipArchive.readEntries(from: Data(contentsOf: url))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(CollectionExport.self, from: XCTUnwrap(entries["collection.json"]))
    }
}
