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

    func testAchievementScopeNameUsesSavedCustomBrandIdentity() {
        let customBrandID = BrandID(rawValue: "aurora-fizz")
        let preferences = BrandPreferencesDocument(brands: [
            BrandPreference(
                brandIDRaw: customBrandID.rawValue,
                isEnabled: true,
                isVisibleInFridge: true,
                logicalOrder: 0,
                displayName: "Aurora Fizz"
            )
        ])
        let brandAchievement = Achievement(
            id: .collector,
            name: "Collector",
            description: "Test",
            systemImage: "square.grid.2x2.fill",
            unlockedAt: nil,
            scope: .brand(customBrandID)
        )
        let globalAchievement = Achievement(
            id: .firstSip,
            name: "First Sip",
            description: "Test",
            systemImage: "cup.and.saucer.fill",
            unlockedAt: nil
        )

        // Cards, search and detail sheets all use this shared label, so testing it protects every
        // achievement surface from falling back to "Unknown brand" for a configured custom brand.
        XCTAssertEqual(
            achievementScopeName(brandAchievement, preferences: preferences),
            "Aurora Fizz"
        )
        XCTAssertEqual(
            achievementScopeName(globalAchievement, preferences: preferences),
            "Lifetime global"
        )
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

    func testBuyAgainAchievementsIgnoreHistoricalValuesOutsideDrankStatus() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let currentUnsure = (0..<4).map {
            Can(
                name: "Current Unsure \($0)",
                brandIDRaw: BrandID.monsterEnergy.rawValue,
                status: .drank,
                buyAgain: .unsure,
                dateAdded: date,
                dateDrank: date
            )
        }
        let currentYes = (0..<9).map {
            Can(
                name: "Current Yes \($0)",
                brandIDRaw: BrandID.monsterEnergy.rawValue,
                status: .drank,
                buyAgain: .yes,
                dateAdded: date,
                dateDrank: date
            )
        }
        let currentNo = (0..<9).map {
            Can(
                name: "Current No \($0)",
                brandIDRaw: BrandID.monsterEnergy.rawValue,
                status: .drank,
                buyAgain: .no,
                dateAdded: date,
                dateDrank: date
            )
        }
        // Status edits deliberately retain these values, but hidden history must not advance a
        // current-state achievement or make its displayed progress disagree with the collection.
        let historical = [
            Can(
                name: "Bought Unsure",
                brandIDRaw: BrandID.monsterEnergy.rawValue,
                status: .bought,
                buyAgain: .unsure,
                dateAdded: date,
                dateDrank: date
            ),
            Can(
                name: "Wishlist Yes",
                brandIDRaw: BrandID.monsterEnergy.rawValue,
                status: .wishlist,
                buyAgain: .yes,
                dateAdded: date,
                dateDrank: date
            ),
            Can(
                name: "Bought No",
                brandIDRaw: BrandID.monsterEnergy.rawValue,
                status: .bought,
                buyAgain: .no,
                dateAdded: date,
                dateDrank: date
            ),
        ]

        let snapshot = AchievementEngine.makeSnapshot(
            cans: currentUnsure + currentYes + currentNo + historical,
            allTags: []
        )
        let onTheFence = try achievement(.onTheFence, in: snapshot)
        let loyalCustomer = try achievement(.loyalCustomer, in: snapshot)
        let neverAgain = try achievement(.neverAgain, in: snapshot)

        XCTAssertEqual(onTheFence.progress?.current, 4)
        XCTAssertFalse(onTheFence.isUnlocked)
        XCTAssertEqual(loyalCustomer.progress?.current, 9)
        XCTAssertFalse(loyalCustomer.isUnlocked)
        XCTAssertEqual(neverAgain.progress?.current, 9)
        XCTAssertFalse(neverAgain.isUnlocked)
    }

    func testSingleBuyAgainAchievementsRequireCurrentDrankEvidence() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let historicalNo = Can(
            name: "Historical No",
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            status: .bought,
            buyAgain: .no,
            dateAdded: date,
            dateDrank: date
        )
        let historicalZeroSugarYes = Can(
            name: "Historical Zero Sugar Yes",
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            status: .wishlist,
            buyAgain: .yes,
            dateAdded: date,
            dateDrank: date,
            customSugarGrams: 0
        )

        let historicalSnapshot = AchievementEngine.makeSnapshot(
            cans: [historicalNo, historicalZeroSugarYes],
            allTags: []
        )
        XCTAssertFalse(try achievement(.zeroStars, in: historicalSnapshot).isUnlocked)
        XCTAssertFalse(try achievement(.sweetNothing, in: historicalSnapshot).isUnlocked)

        historicalNo.status = .drank
        historicalZeroSugarYes.status = .drank
        let currentSnapshot = AchievementEngine.makeSnapshot(
            cans: [historicalNo, historicalZeroSugarYes],
            allTags: []
        )
        XCTAssertTrue(try achievement(.zeroStars, in: currentSnapshot).isUnlocked)
        XCTAssertTrue(try achievement(.sweetNothing, in: currentSnapshot).isUnlocked)
    }

    func testCountBasedNormalAchievementsUnlockWithoutAnExplicitDrankDate() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let rated = (0..<25).map {
            Can(
                name: "Rated \($0)",
                brandIDRaw: BrandID.monsterEnergy.rawValue,
                status: .drank,
                rating: 4,
                dateAdded: date,
                dateDrank: nil
            )
        }
        let snapshot = AchievementEngine.makeSnapshot(cans: rated, allTags: [])

        // These rules count current Drank records, so an optional calendar date must not leave a
        // full progress bar locked when the underlying action is already present.
        for id in [
            AchievementID.firstSip,
            .critic,
            .generousCritic,
            .extremelyOpinionated,
        ] {
            let value = try achievement(id, in: snapshot)
            XCTAssertTrue(value.isUnlocked, "\(id.rawValue) should unlock at its displayed target")
            XCTAssertEqual(value.progress?.fraction, 1)
        }
    }

    private func achievement(
        _ id: AchievementID,
        in snapshot: AchievementSnapshot
    ) throws -> Achievement {
        try XCTUnwrap(
            snapshot.achievements.first {
                $0.definitionID == id && $0.scope == .global
            }
        )
    }
}
