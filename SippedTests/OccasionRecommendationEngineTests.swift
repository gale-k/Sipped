import XCTest
@testable import Sipped

final class OccasionRecommendationEngineTests: XCTestCase {
    func testPositiveContextualRatingsOutrankFrequencyAlone() throws {
        let favourite = drink("Ultra White")
        let frequent = drink("Original")
        let history = [
            drink("Ultra White", occasion: .study, rating: 5),
            drink("Ultra White", occasion: .study, rating: 4.5),
            drink("Original", occasion: .study, rating: 2.5),
            drink("Original", occasion: .study, rating: 3),
            drink("Original", occasion: .study),
            drink("Original", occasion: .study),
            drink("Original", occasion: .study),
            drink("Original", occasion: .study)
        ]

        // A zero random unit selects from the highest competitive weight, making this assertion
        // deterministic while still exercising the production weighted-selection path.
        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [favourite, frequent],
            history: history,
            occasion: .study,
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
                drink("Ultra White", occasion: .gaming, rating: 5),
                drink("Ultra White", occasion: .gaming)
            ],
            occasion: .gaming,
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
            drink("Eligible Drink", occasion: .work, rating: 4),
            drink("Eligible Drink", occasion: .work, rating: 4),
            drink("Filtered Out Favourite", occasion: .work, rating: 5),
            drink("Filtered Out Favourite", occasion: .work, rating: 5)
        ]

        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [eligible],
            history: history,
            occasion: .work,
            randomUnit: 0.99
        ))
        XCTAssertEqual(result.drinkID, eligible.id)
        XCTAssertNotEqual(result.drinkID, filteredOut.id)
    }

    func testRepeatedPickUsesAnotherQualifiedDrinkWhenAvailable() throws {
        let first = drink("Ultra White")
        let second = drink("Strawberry Dreams")
        let history = [
            drink("Ultra White", occasion: .social, rating: 4.5),
            drink("Ultra White", occasion: .social, rating: 4.5),
            drink("Strawberry Dreams", occasion: .social, rating: 4.5),
            drink("Strawberry Dreams", occasion: .social, rating: 4.5)
        ]

        let result = try XCTUnwrap(OccasionRecommendationEngine.pick(
            eligible: [first, second],
            history: history,
            occasion: .social,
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
                occasions: [.gaming, .study],
                rating: 5
            ),
            OccasionRecommendationDrink(
                id: UUID(),
                name: "Ultra White",
                occasions: [.gaming, .study],
                rating: 4
            )
        ]

        XCTAssertEqual(
            OccasionRecommendationEngine.contextualEvidence(history: history, occasion: .gaming)["ultra white"]?.ratedLogCount,
            2
        )
        XCTAssertEqual(
            OccasionRecommendationEngine.contextualEvidence(history: history, occasion: .study)["ultra white"]?.ratedLogCount,
            2
        )
    }

    private func drink(
        _ name: String,
        occasion: CanOccasion? = nil,
        rating: Double = 0
    ) -> OccasionRecommendationDrink {
        OccasionRecommendationDrink(id: UUID(), name: name, occasion: occasion, rating: rating)
    }
}
