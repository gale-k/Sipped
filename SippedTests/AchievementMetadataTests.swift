import XCTest
@testable import Sipped

@MainActor
final class AchievementMetadataTests: XCTestCase {
    func testAchievementIdentifiersAreUnique() {
        // Persisted notification history depends on every achievement retaining one unique stable key.
        XCTAssertEqual(Set(AchievementID.allCases.map(\.rawValue)).count, AchievementID.allCases.count)
    }

    func testEveryDefinitionHasOneExplicitScopeClassification() {
        let global = AchievementID.allCases.filter { $0.definitionScope == .global }
        let reusable = AchievementID.allCases.filter { $0.definitionScope == .reusablePerBrand }
        let monsterSpecific = AchievementID.allCases.filter {
            $0.definitionScope == .brandSpecific(.monsterEnergy)
        }

        XCTAssertEqual(global.count, 46)
        XCTAssertEqual(reusable.count, 13)
        XCTAssertEqual(monsterSpecific, [.editionHunter, .varietyPack])
        XCTAssertEqual(global.count + reusable.count + monsterSpecific.count, AchievementID.allCases.count)
    }

    func testSillyAchievementClassificationMatchesExistingSillyRatings() {
        let expectedSillyIDs: Set<AchievementID> = [
            .noSugarStillDramatic,
            .fiveStarFreak,
            .noSkipButton,
            .tasteProfessional,
            .graphicDesignIsMyPassion,
            .chaosResearcher,
            .sentimentalLittleGuy
        ]

        let actualSillyIDs = Set(AchievementID.allCases.filter { $0.notificationCategory == .silly })
        XCTAssertEqual(actualSillyIDs, expectedSillyIDs)
    }

    func testDisplayCategoryDependsOnStableIdentifierRatherThanName() {
        // A future copy edit must not move a tracking achievement into the fallback collection group.
        let renamed = Achievement(
            id: .receiptKeeper,
            name: "Receipts, Please",
            description: "Renamed for this regression test.",
            systemImage: "receipt.fill",
            unlockedAt: nil
        )

        XCTAssertEqual(renamed.category, .tracking)
    }

    func testDedicatedStreakCrossesFiftyTwoWeekYearBoundary() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        let formatter = ISO8601DateFormatter()
        let dates = try ["2025-12-15T12:00:00Z", "2025-12-22T12:00:00Z", "2025-12-29T12:00:00Z", "2026-01-05T12:00:00Z"]
            .map { try XCTUnwrap(formatter.date(from: $0)) }
        let cans = dates.enumerated().map { index, date in
            Can(
                name: "Week \(index + 1)",
                brandIDRaw: "test-achievement-brand",
                status: .drank,
                dateAdded: date,
                dateDrank: date
            )
        }

        let dedicated = try XCTUnwrap(
            AchievementEngine.makeSnapshot(cans: cans, allTags: [], calendar: calendar)
                .achievements.first(where: { $0.definitionID == .dedicated })
        )

        XCTAssertTrue(dedicated.isUnlocked)
        // Achievement evidence is normalised to a calendar day, so time-of-day cannot make the
        // same drinking streak produce different persisted notification timestamps.
        XCTAssertEqual(dedicated.unlockedAt, dates.last.map { calendar.startOfDay(for: $0) })
    }

    func testReusableAchievementsAreIndependentAndMonsterRulesStayMonsterOnly() throws {
        let cans = (0..<10).flatMap { index in
            [
                Can(name: "Monster \(index)", brandIDRaw: BrandID.monsterEnergy.rawValue),
                Can(name: "Red Bull \(index)", brandIDRaw: BrandID.redBull.rawValue),
            ]
        }
        let preferences = BrandPreferencesDocument(brands: [
            BrandPreference(
                brandIDRaw: BrandID.monsterEnergy.rawValue,
                isEnabled: true,
                isVisibleInFridge: true,
                logicalOrder: 0
            ),
            BrandPreference(
                brandIDRaw: BrandID.redBull.rawValue,
                isEnabled: true,
                isVisibleInFridge: true,
                logicalOrder: 1
            ),
        ])

        let snapshot = AchievementEngine.makeSnapshot(
            cans: cans,
            allTags: [],
            scope: .allEnabled,
            preferences: preferences
        )
        let collectorInstances = snapshot.achievements.filter { $0.definitionID == .collector }

        XCTAssertEqual(Set(collectorInstances.map(\.scope)), [
            .brand(.monsterEnergy), .brand(.redBull),
        ])
        XCTAssertTrue(collectorInstances.allSatisfy(\.isUnlocked))
        XCTAssertEqual(
            snapshot.achievements.filter { $0.definitionID == .editionHunter }.map(\.scope),
            [.brand(.monsterEnergy)]
        )
        XCTAssertEqual(snapshot.achievements.filter { $0.definitionID == .firstSip }.count, 1)
    }

    func testDisabledBrandDoesNotChangeAllInstanceTruth() {
        let redBullCans = (0..<10).map {
            Can(name: "Red Bull \($0)", brandIDRaw: BrandID.redBull.rawValue)
        }

        let truth = AchievementEngine.makeAllInstancesSnapshot(cans: redBullCans, allTags: [])
        let redBullCollector = truth.achievements.first {
            $0.definitionID == .collector && $0.scope == .brand(.redBull)
        }

        XCTAssertEqual(redBullCollector?.progress?.current, 10)
        XCTAssertTrue(redBullCollector?.isUnlocked == true)
    }

    func testSnapshotCacheReusesNavigationRedrawAndInvalidatesEvidenceEdit() {
        let cache = AchievementSnapshotCache()
        let can = Can(name: "Cached", brandIDRaw: BrandID.monsterEnergy.rawValue)
        let firstRevision = AchievementSnapshotCache.revision(cans: [can], tags: [])

        _ = cache.snapshot(revision: firstRevision) {
            AchievementEngine.makeAllInstancesSnapshot(cans: [can], allTags: [])
        }
        _ = cache.snapshot(revision: firstRevision) {
            XCTFail("An unchanged navigation redraw must reuse the achievement snapshot")
            return .empty
        }
        XCTAssertEqual(cache.calculationCount, 1)

        can.notes = "This edit changes achievement evidence."
        let editedRevision = AchievementSnapshotCache.revision(cans: [can], tags: [])
        _ = cache.snapshot(revision: editedRevision) {
            AchievementEngine.makeAllInstancesSnapshot(cans: [can], allTags: [])
        }
        XCTAssertNotEqual(editedRevision, firstRevision)
        XCTAssertEqual(cache.calculationCount, 2)
    }
}
