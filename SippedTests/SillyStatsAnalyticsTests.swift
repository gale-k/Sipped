import SwiftData
import XCTest
@testable import Sipped

final class SillyStatsAnalyticsTests: XCTestCase {
    @MainActor
    func testCoreChartsUseOnlyDrankSillyRatedRecordsAndKeepEveryBuyAgainSeries() {
        let yes = makeCan(
            name: "Yes",
            brandID: .monsterEnergy,
            buyAgain: .yes,
            rating: 4,
            taste: 4,
            design: 3,
            chaos: 1,
            attachment: 2
        )
        let no = makeCan(
            name: "No",
            brandID: .redBull,
            buyAgain: .no,
            rating: 3,
            taste: 3,
            design: 5,
            chaos: 4,
            attachment: 3
        )
        let unsure = makeCan(
            name: "Unsure",
            brandID: .monsterEnergy,
            buyAgain: .unsure,
            rating: 2,
            taste: 2,
            design: 2,
            chaos: 2,
            attachment: 2
        )
        let bought = makeCan(
            name: "Bought",
            brandID: .monsterEnergy,
            status: .bought,
            buyAgain: .yes,
            taste: 5,
            chaos: 5
        )
        let noSillyRatings = makeCan(
            name: "No Silly Ratings",
            brandID: .monsterEnergy,
            buyAgain: .yes,
            rating: 5
        )

        let analytics = SillyStatsAnalytics(cans: [yes, no, unsure, bought, noSillyRatings])

        XCTAssertEqual(Set(analytics.ratedCans.map(\.name)), ["Yes", "No", "Unsure"])
        XCTAssertEqual(analytics.topSillyAverageRows.map(\.can.name), ["No", "Yes", "Unsure"])
        XCTAssertEqual(analytics.topCanDesignRows.first?.can.name, "No")
        XCTAssertEqual(analytics.ratingVsSillyAverageRows.count, 6)
        XCTAssertEqual(analytics.scatterRows.count, 3)
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: analytics.scatterRows.map { ($0.buyAgainLabel, $0.buyAgainColorRole) }),
            ["Yes": .success, "No": .danger, "Unsure": .warning]
        )
    }

    @MainActor
    func testMigratedDuplicateBackupIDsRetainDistinctInteractiveIdentities() throws {
        // Behaviour tests follow the live V4 aliases without ever discovering CloudKit.
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let context = ModelContext(container)
        let sharedBackupID = UUID()
        let first = makeCan(
            name: "Shared",
            brandID: .monsterEnergy,
            backupID: sharedBackupID,
            buyAgain: .yes,
            taste: 4,
            chaos: 1
        )
        let second = makeCan(
            name: "Shared",
            brandID: .monsterEnergy,
            backupID: sharedBackupID,
            buyAgain: .no,
            taste: 2,
            chaos: 5
        )
        context.insert(first)
        context.insert(second)
        try context.save()

        let analytics = SillyStatsAnalytics(cans: [first, second])

        XCTAssertEqual(analytics.scatterRows.count, 2)
        XCTAssertEqual(Set(analytics.scatterRows.map(\.id)).count, 2)
        XCTAssertEqual(Set(analytics.topSillyAverageRows.map(\.id)).count, 2)
    }

    @MainActor
    func testMetricAwardsRequireTheirOwnRatingAndSafeChoiceRequiresChaos() {
        let tasteOnly = makeCan(
            name: "Taste Only",
            brandID: .monsterEnergy,
            buyAgain: .yes,
            rating: 5,
            taste: 5
        )
        let validSafeChoice = makeCan(
            name: "Actually Safe",
            brandID: .redBull,
            buyAgain: .yes,
            rating: 1,
            taste: 1,
            chaos: 2
        )

        let winners = SillyStatsAnalytics(cans: [tasteOnly, validSafeChoice]).awardWinners

        XCTAssertEqual(winners.highestTaste?.name, "Taste Only")
        XCTAssertNil(winners.highestDesign)
        XCTAssertEqual(winners.highestChaos?.name, "Actually Safe")
        XCTAssertNil(winners.mostAttached)
        XCTAssertEqual(winners.safeChoice?.name, "Actually Safe")
    }

    @MainActor
    func testAllSpecialAwardEligibilityRulesResolveTheirCandidate() {
        let edition = Tag(
            name: "Reserve",
            kind: .edition,
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        let cases: [(String, Can, (SillyStatsAwardWinners) -> Can?)] = [
            (
                "Biggest Betrayal",
                makeCan(name: "Biggest Betrayal", brandID: .monsterEnergy, buyAgain: .no, taste: 4),
                \.biggestBetrayal
            ),
            (
                "Certified Banger",
                makeCan(name: "Certified Banger", brandID: .monsterEnergy, taste: 5, design: 5, chaos: 5, attachment: 5),
                \.certifiedBanger
            ),
            (
                "Evidence Bag",
                makeCan(name: "Evidence Bag", brandID: .monsterEnergy, taste: 2),
                \.evidenceBag
            ),
            (
                "Delicious Menace",
                makeCan(name: "Delicious Menace", brandID: .monsterEnergy, taste: 4, chaos: 4),
                \.deliciousMenace
            ),
            (
                "Pretty Privilege",
                makeCan(name: "Pretty Privilege", brandID: .monsterEnergy, taste: 3, design: 4),
                \.prettyPrivilege
            ),
            (
                "Stockholm Syndrome Can",
                makeCan(name: "Stockholm Syndrome Can", brandID: .monsterEnergy, taste: 2, attachment: 4),
                \.stockholmSyndromeCan
            ),
            (
                "The Safe Choice",
                makeCan(name: "The Safe Choice", brandID: .monsterEnergy, buyAgain: .yes, chaos: 2),
                \.safeChoice
            ),
            (
                "Can Crimes",
                makeCan(name: "Can Crimes", brandID: .monsterEnergy, design: 1),
                \.canCrimes
            ),
            (
                "Main Character Juice",
                makeCan(name: "Main Character Juice", brandID: .monsterEnergy, buyAgain: .yes, attachment: 4),
                \.mainCharacterJuice
            ),
            (
                "The Beige Threat",
                makeCan(name: "The Beige Threat", brandID: .monsterEnergy, taste: 3),
                \.beigeThreat
            ),
            (
                "Collector's Curse",
                makeCan(name: "Collector's Curse", brandID: .monsterEnergy, taste: 2, editions: [edition]),
                \.collectorsCurse
            ),
            (
                "Shelf Royalty",
                makeCan(name: "Shelf Royalty", brandID: .monsterEnergy, design: 4, editions: [edition]),
                \.shelfRoyalty
            ),
            (
                "Goblin Tax",
                makeCan(name: "Goblin Tax", brandID: .redBull, taste: 2, customPrice: 4),
                \.goblinTax
            )
        ]

        for (expectedName, can, winner) in cases {
            let winners = SillyStatsAnalytics(cans: [can]).awardWinners
            XCTAssertEqual(winner(winners)?.name, expectedName, "Incorrect eligibility for \(expectedName)")
        }
    }

    @MainActor
    func testGoblinTaxUsesEachBrandsScopedOverallPriceDefault() {
        let unpricedCustomBrand = makeCan(
            name: "Unknown Price",
            brandID: .redBull,
            taste: 1
        )
        let pricedMonster = makeCan(
            name: "Known Price",
            brandID: .monsterEnergy,
            taste: 1,
            customPrice: 1
        )

        let winner = SillyStatsAnalytics(cans: [unpricedCustomBrand, pricedMonster])
            .awardWinners
            .goblinTax

        XCTAssertEqual(winner?.name, "Unknown Price")
    }

    @MainActor
    func testCombinedEditionAveragesKeepEqualNamesSeparateByBrand() {
        let monsterEdition = Tag(
            name: "Reserve",
            kind: .edition,
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        let redBullEdition = Tag(
            name: "Reserve",
            kind: .edition,
            brandIDRaw: BrandID.redBull.rawValue
        )
        let monster = makeCan(
            name: "Monster Reserve",
            brandID: .monsterEnergy,
            taste: 5,
            editions: [monsterEdition]
        )
        let redBull = makeCan(
            name: "Red Bull Reserve",
            brandID: .redBull,
            taste: 1,
            editions: [redBullEdition]
        )

        let averages = SillyStatsAnalytics(cans: [monster, redBull]).categoryAverages(
            labelsBrands: true,
            preferences: .legacySeedDocument()
        )

        XCTAssertEqual(Set(averages.map(\.category)), ["Monster Energy · Reserve", "Red Bull · Reserve"])
        XCTAssertEqual(averages.first { $0.category == "Monster Energy · Reserve" }?.average, 5)
        XCTAssertEqual(averages.first { $0.category == "Red Bull · Reserve" }?.average, 1)
    }

    @MainActor
    private func makeCan(
        name: String,
        brandID: BrandID,
        backupID: UUID = UUID(),
        status: CanStatus = .drank,
        buyAgain: BuyAgain? = .unsure,
        rating: Double = 0,
        taste: Double? = nil,
        design: Double? = nil,
        chaos: Double? = nil,
        attachment: Double? = nil,
        customPrice: Double? = nil,
        editions: [Tag] = []
    ) -> Can {
        // One fixture factory keeps every test explicit about the fields used by Silly Stats.
        Can(
            name: name,
            backupID: backupID,
            brandIDRaw: brandID.rawValue,
            status: status,
            buyAgain: buyAgain,
            rating: rating,
            tasteRating: taste,
            canDesignRating: design,
            chaosRating: chaos,
            emotionalAttachmentRating: attachment,
            customPrice: customPrice,
            editionTags: editions
        )
    }
}
