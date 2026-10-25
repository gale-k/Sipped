import SwiftData
import XCTest
@testable import Sipped

final class OccasionRecommendationEngineTests: XCTestCase {
    func testPositiveContextualRatingsOutrankFrequencyAlone() throws {
        let favourite = drink("Ultra White")
        let frequent = drink("Original")
        let history = [
            drink("Ultra White", occasion: "study", rating: 5),
            drink("Ultra White", occasion: "study", rating: 4.5),
            drink("Original", occasion: "study", rating: 2.5),
            drink("Original", occasion: "study", rating: 3),
            drink("Original", occasion: "study"),
            drink("Original", occasion: "study"),
            drink("Original", occasion: "study"),
            drink("Original", occasion: "study")
        ]

        // A zero random unit selects from the highest competitive weight, making this assertion
        // deterministic while still exercising the production weighted-selection path.
        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [favourite, frequent],
            history: history,
            occasion: "study",
            randomUnit: 0
        ))
        XCTAssertEqual(result.drinkID, favourite.id)
        XCTAssertEqual(result.evidence?.ratedLogCount, 2)
        XCTAssertEqual(result.evidence?.averageRating, 4.75)
    }

    func testInsufficientRatedHistoryFallsBackWithoutDroppingContext() throws {
        let first = drink("Ultra White")
        let second = drink("Original")
        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [first, second],
            history: [
                drink("Ultra White", occasion: "gaming", rating: 5),
                drink("Ultra White", occasion: "gaming")
            ],
            occasion: "gaming",
            randomUnit: 0.75
        ))

        // A fallback still returns an ordinary eligible pick; nil evidence tells the UI to explain
        // that the selected occasion lacked enough history rather than inventing a recommendation.
        XCTAssertEqual(result.drinkID, second.id)
        XCTAssertFalse(result.isContextualRecommendation)
    }

    func testRecommendationNeverEscapesEligibleFilterResults() throws {
        let eligible = drink("Eligible Drink")
        let filteredOut = drink("Filtered Out Favourite")
        let history = [
            drink("Eligible Drink", occasion: "work", rating: 4),
            drink("Eligible Drink", occasion: "work", rating: 4),
            drink("Filtered Out Favourite", occasion: "work", rating: 5),
            drink("Filtered Out Favourite", occasion: "work", rating: 5)
        ]

        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [eligible],
            history: history,
            occasion: "work",
            randomUnit: 0.99
        ))
        XCTAssertEqual(result.drinkID, eligible.id)
        XCTAssertNotEqual(result.drinkID, filteredOut.id)
    }

    func testRepeatedPickUsesAnotherQualifiedDrinkWhenAvailable() throws {
        let first = drink("Ultra White")
        let second = drink("Strawberry Dreams")
        let history = [
            drink("Ultra White", occasion: "social", rating: 4.5),
            drink("Ultra White", occasion: "social", rating: 4.5),
            drink("Strawberry Dreams", occasion: "social", rating: 4.5),
            drink("Strawberry Dreams", occasion: "social", rating: 4.5)
        ]

        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [first, second],
            history: history,
            occasion: "social",
            excluding: first.id,
            randomUnit: 0
        ))
        XCTAssertEqual(result.drinkID, second.id)
    }

    func testNoContextUsesOrdinaryRandomSelection() throws {
        let first = drink("First")
        let second = drink("Second")
        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [first, second],
            history: [],
            occasion: nil,
            randomUnit: 0.75
        ))
        XCTAssertEqual(result.drinkID, second.id)
        XCTAssertNil(result.evidence)
    }

    func testOneLogContributesEvidenceToEveryStoredOccasion() throws {
        let drinkID = UUID()
        let history = [
            OccasionRecommendationDrink(
                id: drinkID,
                name: "Ultra White",
                occasions: ["gaming", "study"],
                rating: 5
            ),
            OccasionRecommendationDrink(
                id: UUID(),
                name: "Ultra White",
                occasions: ["gaming", "study"],
                rating: 4
            )
        ]

        XCTAssertEqual(
            OccasionRecommendationEngine.contextualEvidence(history: history, occasion: "gaming")["ultra white"]?.ratedLogCount,
            2
        )
        XCTAssertEqual(
            OccasionRecommendationEngine.contextualEvidence(history: history, occasion: "study")["ultra white"]?.ratedLogCount,
            2
        )
    }

    func testOrdinaryRerollRetainsAPoolWhenEveryIdentityMatches() throws {
        let repeatedID = UUID()
        let candidates = [
            OccasionRecommendationDrink(id: repeatedID, name: "First"),
            OccasionRecommendationDrink(id: repeatedID, name: "Second")
        ]
        // Excluding a repeated identity used to remove every element before the ordinary index.
        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: candidates, history: [], occasion: nil,
            excluding: repeatedID, randomUnit: 0.99
        ))
        XCTAssertEqual(result.drinkID, repeatedID)
        XCTAssertNil(result.evidence)
    }

    func testContextualRerollRetainsAPoolWhenEveryQualifiedIdentityMatches() throws {
        let repeatedID = UUID()
        let candidates = [
            OccasionRecommendationDrink(id: repeatedID, name: "Twin", occasion: "gaming", rating: 4),
            OccasionRecommendationDrink(id: repeatedID, name: "Twin", occasion: "gaming", rating: 5)
        ]
        // Both candidates qualify, exercising the weighted branch that previously indexed an empty pool.
        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: candidates, history: candidates, occasion: "gaming",
            excluding: repeatedID, randomUnit: 0.99
        ))
        XCTAssertEqual(result.drinkID, repeatedID)
        XCTAssertEqual(result.evidence?.ratedLogCount, 2)
        XCTAssertEqual(result.evidence?.averageRating, 4.5)
    }

    func testInsufficientContextualEvidenceSafelyRerollsRepeatedIdentities() throws {
        let candidate = drink("Twin", occasion: "gaming", rating: 5)
        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [candidate, candidate], history: [candidate], occasion: "gaming",
            excluding: candidate.id, randomUnit: 0
        ))
        // One rated log cannot qualify; the contextual fallback must share ordinary pool safety.
        XCTAssertEqual(result.drinkID, candidate.id)
        XCTAssertNil(result.evidence)
    }

    func testOrdinaryRerollExcludesPreviousRecordWhenAnAlternativeExists() throws {
        let first = drink("First")
        let second = drink("Second")
        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [first, first, second], history: [], occasion: nil,
            excluding: first.id, randomUnit: 0
        ))
        XCTAssertEqual(result.drinkID, second.id)
    }

    func testSingleEligibleRecordRemainsSelectableWithAndWithoutContext() throws {
        let candidate = drink("Only match", occasion: "gaming", rating: 4)
        let history = [candidate, drink("Only match", occasion: "gaming", rating: 5)]
        for occasion in [nil, "gaming"] {
            let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
                eligible: [candidate], history: history, occasion: occasion,
                excluding: candidate.id, randomUnit: 0.99
            ))
            XCTAssertEqual(result.drinkID, candidate.id)
            XCTAssertEqual(result.isContextualRecommendation, occasion != nil)
        }
    }

    func testEmptyEligibilityReturnsNoSelectionWithAndWithoutContext() {
        let history = [drink("Filtered out", occasion: "gaming", rating: 5)]
        for occasion in [nil, "gaming"] {
            XCTAssertNil(OccasionRecommendationEngine.pick(
                eligible: [], history: history, occasion: occasion, randomUnit: 0
            ))
        }
    }

    @MainActor
    func testLegacyDuplicateRecordsRemainIndividuallySelectableWithoutMutatingTheirIDs() throws {
        let container = try SippedStoreConfiguration.makeV10TestContainer()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let backupID = UUID()
        let records = ["Random Twin", "RANDOM TWIN"].map { name in
            Can(backupID: backupID, name: name, brandIDRaw: "test-brand",
                rating: 4, occasionTags: [CanOccasion.gaming.rawValue])
        }
        records.forEach { context.insert($0) }
        try context.saveWithRollback()
        let originalSyncIDs = records.map(\.syncID)
        let candidates = records.map { OccasionRecommendationDrink(can: $0) }
        XCTAssertNotEqual(candidates[0].id, candidates[1].id)

        // Case-normalised names supply two rated logs for the same context, while physical row
        // identity must still distinguish the selected record and its reroll in both picker modes.
        for occasion in [nil, "gaming"] {
            for index in records.indices {
                let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
                    eligible: candidates, history: candidates, occasion: occasion,
                    randomUnit: index == 0 ? 0 : 0.99
                ))
                XCTAssertTrue(records.first { $0.persistentModelID == result.drinkID } === records[index])
                let reroll = try XCTUnwrap(OccasionRecommendationEngine.pick(
                    eligible: candidates, history: candidates, occasion: occasion,
                    excluding: result.drinkID, randomUnit: 0
                ))
                XCTAssertEqual(reroll.drinkID, records[1 - index].persistentModelID)
                XCTAssertEqual(reroll.isContextualRecommendation, occasion != nil)
            }
        }
        XCTAssertEqual(records.map(\.backupID), [backupID, backupID])
        XCTAssertEqual(records.map(\.syncID), originalSyncIDs)
        XCTAssertFalse(context.hasChanges)
    }

    @MainActor
    func testCurrentPresetAndLegacyNamesShareRecommendationHistoryWithoutRewritingTags() throws {
        let container = try SippedStoreConfiguration.makeV10TestContainer()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let current = Can(name: "After hours", brandIDRaw: "test-brand",
                          rating: 5, occasionTags: ["Gaming"])
        let legacy = Can(name: "After hours", brandIDRaw: "test-brand", rating: 4)
        legacy.occasionTagRaw = "gaming"
        context.insert(current)
        context.insert(legacy)
        try context.saveWithRollback()
        let history = [current, legacy].map { OccasionRecommendationDrink(can: $0) }

        // Current capitalised presets and the legacy singular value describe the same context.
        // Both logs must contribute without migrating or rewriting the user's saved strings.
        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [history[0]], history: history, occasion: "gaming", randomUnit: 0
        ))
        XCTAssertEqual(result.evidence?.ratedLogCount, 2)
        XCTAssertEqual(result.evidence?.averageRating, 4.5)
        XCTAssertEqual(current.occasionTags, ["Gaming"])
        XCTAssertNil(legacy.occasionTags)
        XCTAssertEqual(legacy.occasionTagRaw, "gaming")
        XCTAssertFalse(context.hasChanges)
    }

    func testEveryCurrentPresetSuppliesContextualEvidence() throws {
        for preset in CanOccasion.allCases {
            let candidate = drink("Preset drink")
            let history = [
                drink("Preset drink", occasion: preset.displayName, rating: 5),
                drink("Preset drink", occasion: preset.rawValue, rating: 4)
            ]
            let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
                eligible: [candidate], history: history, occasion: preset.displayName, randomUnit: 0
            ))
            XCTAssertEqual(result.evidence?.ratedLogCount, 2, preset.displayName)
            XCTAssertEqual(result.evidence?.averageRating, 4.5, preset.displayName)
        }
    }

    func testCustomOccasionMatchingTrimsCaseAndCountsEachLogOnce() throws {
        let candidate = drink("Night can")
        let history = [
            OccasionRecommendationDrink(id: UUID(), name: "Night can",
                occasions: ["Late shift", " late SHIFT ", "Gaming"], rating: 5),
            drink("Night can", occasion: "LATE SHIFT", rating: 4),
            drink("Night can", occasion: "Night shift", rating: 1)
        ]
        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [candidate], history: history, occasion: " late shift\n", randomUnit: 0
        ))
        XCTAssertEqual(result.evidence?.ratedLogCount, 2)
        XCTAssertEqual(result.evidence?.usageCount, 2)
        XCTAssertEqual(result.evidence?.averageRating, 4.5)
        XCTAssertEqual(OccasionRecommendationEngine.contextualEvidence(
            history: history, occasion: "Gaming"
        ).count, 0, "A different occasion must meet the rated-history threshold independently.")
    }

    func testLoggedChoicesDeduplicateCaseVariantsAndRetainCustomNamesWithoutPresets() {
        let names = ["Gaming", "gaming", " Gaming ", " Late shift ", "Late shift", "Fête 🎲", "", " \n"]
        let choices = OccasionRecommendationEngine.loggedOccasions(in: names)
        XCTAssertEqual(Set(choices), ["Gaming", "Late shift", "Fête 🎲"])
        XCTAssertEqual(choices.count, 3)
        // SwiftData query order must not change which saved spelling the picker shows.
        XCTAssertEqual(choices, OccasionRecommendationEngine.loggedOccasions(in: names.reversed()))
        XCTAssertTrue(OccasionRecommendationEngine.loggedOccasions(in: []).isEmpty)
    }

    func testRenamedOccasionsRetainSeparateHistoryAndFallback() throws {
        let candidate = drink("Night can")
        let history = [
            drink("Night can", occasion: "Late shift", rating: 5),
            drink("Night can", occasion: "Late shift", rating: 4),
            drink("Night can", occasion: "Overnight", rating: 5)
        ]
        // Preset renaming changes future selections, not historical strings. Keep both names
        // available and never claim the new name has inherited two rated logs from the old one.
        XCTAssertEqual(Set(OccasionRecommendationEngine.loggedOccasions(
            in: ["Late shift", "Overnight"]
        )), ["Late shift", "Overnight"])
        let historical = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [candidate], history: history, occasion: "Late shift", randomUnit: 0
        ))
        let renamed = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [candidate], history: history, occasion: "Overnight", randomUnit: 0
        ))
        XCTAssertEqual(historical.evidence?.ratedLogCount, 2)
        XCTAssertEqual(renamed.drinkID, candidate.id)
        XCTAssertNil(renamed.evidence)
    }

    func testBlankOccasionsCannotSupplyRecommendationEvidence() {
        let history = [
            drink("No occasion", occasion: "", rating: 5),
            drink("No occasion", occasion: " \n", rating: 5)
        ]
        XCTAssertTrue(history.allSatisfy { $0.occasions.isEmpty })
        XCTAssertTrue(OccasionRecommendationEngine.contextualEvidence(
            history: history, occasion: " \n"
        ).isEmpty)
    }

    private func drink(
        _ name: String,
        occasion: String? = nil,
        rating: Double = 0
    ) -> OccasionRecommendationDrink<UUID> {
        OccasionRecommendationDrink(id: UUID(), name: name, occasion: occasion, rating: rating)
    }
}
