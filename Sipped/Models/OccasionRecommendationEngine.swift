import Foundation

// A value-only snapshot keeps the recommendation maths independent from SwiftData and makes the
// same deterministic rules straightforward to exercise in unit tests on both supported platforms.
struct OccasionRecommendationDrink: Equatable, Identifiable {
    let id: UUID
    let name: String
    let occasions: Set<CanOccasion>
    let rating: Double

    init(id: UUID, name: String, occasion: CanOccasion? = nil, rating: Double = 0) {
        self.id = id
        self.name = name
        self.occasions = occasion.map { [$0] } ?? []
        self.rating = rating
    }

    init(id: UUID, name: String, occasions: Set<CanOccasion>, rating: Double = 0) {
        self.id = id
        self.name = name
        self.occasions = occasions
        self.rating = rating
    }
}

struct OccasionRecommendationEvidence: Equatable {
    let averageRating: Double
    let ratedLogCount: Int
    let usageCount: Int
    let score: Double
}

struct OccasionRecommendationResult: Equatable {
    let drinkID: UUID
    let evidence: OccasionRecommendationEvidence?

    var isContextualRecommendation: Bool { evidence != nil }
}

enum OccasionRecommendationEngine {
    // Two rated logs prevent a single unusually good experience from being presented as a strong pattern.
    static let minimumRatedLogCount = 2

    static func pick(
        eligible: [OccasionRecommendationDrink],
        history: [OccasionRecommendationDrink],
        occasion: CanOccasion?,
        excluding previousDrinkID: UUID? = nil,
        randomUnit: Double = Double.random(in: 0..<1)
    ) -> OccasionRecommendationResult? {
        guard !eligible.isEmpty else { return nil }

        // An absent occasion deliberately follows the original uniformly random picker path.
        guard let occasion else {
            return OccasionRecommendationResult(
                drinkID: ordinaryPick(from: eligible, excluding: previousDrinkID, randomUnit: randomUnit).id,
                evidence: nil
            )
        }

        let evidenceByName = contextualEvidence(history: history, occasion: occasion)
        let qualified = eligible.compactMap { drink -> (OccasionRecommendationDrink, OccasionRecommendationEvidence)? in
            guard let evidence = evidenceByName[normalisedName(drink.name)] else { return nil }
            return (drink, evidence)
        }

        // Context never overrides eligibility. When none of the current matches has enough evidence,
        // the selected occasion remains active while selection safely falls back to ordinary random.
        guard !qualified.isEmpty else {
            return OccasionRecommendationResult(
                drinkID: ordinaryPick(from: eligible, excluding: previousDrinkID, randomUnit: randomUnit).id,
                evidence: nil
            )
        }

        let variedPool = removingPreviousIfPossible(qualified, previousDrinkID: previousDrinkID)
        let bestScore = variedPool.map { $0.1.score }.max() ?? 0
        // Keep candidates within a useful band of the best result, then use bounded weighting to stop
        // one frequently logged drink from permanently dominating otherwise similar recommendations.
        let competitive = variedPool.filter { $0.1.score >= bestScore - 0.45 }
        let minimumScore = competitive.map { $0.1.score }.min() ?? bestScore
        let weights = competitive.map { min(max($0.1.score - minimumScore + 1, 1), 1.6) }
        let index = weightedIndex(weights: weights, randomUnit: randomUnit)
        return OccasionRecommendationResult(drinkID: competitive[index].0.id, evidence: competitive[index].1)
    }

    static func contextualEvidence(
        history: [OccasionRecommendationDrink],
        occasion: CanOccasion
    ) -> [String: OccasionRecommendationEvidence] {
        // One logged drink may belong to several contexts; each selected context should receive
        // the same evidence instead of silently falling back to the obsolete singular field.
        let matchingLogs = history.filter { $0.occasions.contains(occasion) }
        return Dictionary(grouping: matchingLogs, by: { normalisedName($0.name) }).compactMapValues { logs in
            let ratings = logs.map(\.rating).filter { $0 > 0 }
            guard ratings.count >= minimumRatedLogCount else { return nil }
            let average = ratings.reduce(0, +) / Double(ratings.count)

            // The Bayesian average gently pulls small samples towards neutral. Usage contributes a
            // small capped bonus, so repeated use supports—but can never replace—positive ratings.
            let priorWeight = 2.0
            let adjustedRating = ((average * Double(ratings.count)) + (3.0 * priorWeight))
                / (Double(ratings.count) + priorWeight)
            let usageBonus = min(log1p(Double(logs.count)) * 0.12, 0.32)
            return OccasionRecommendationEvidence(
                averageRating: average,
                ratedLogCount: ratings.count,
                usageCount: logs.count,
                score: adjustedRating + usageBonus
            )
        }
    }

    static func normalisedName(_ name: String) -> String {
        // Folding and whitespace normalisation let repeat logs match without making fuzzy guesses
        // that could accidentally transfer evidence between genuinely different drinks.
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func ordinaryPick(
        from eligible: [OccasionRecommendationDrink],
        excluding previousDrinkID: UUID?,
        randomUnit: Double
    ) -> OccasionRecommendationDrink {
        let pool = removingPreviousIfPossible(eligible, previousDrinkID: previousDrinkID)
        return pool[index(for: randomUnit, count: pool.count)]
    }

    private static func removingPreviousIfPossible<T>(
        _ values: [(OccasionRecommendationDrink, T)],
        previousDrinkID: UUID?
    ) -> [(OccasionRecommendationDrink, T)] {
        guard values.count > 1, let previousDrinkID else { return values }
        return values.filter { $0.0.id != previousDrinkID }
    }

    private static func removingPreviousIfPossible(
        _ values: [OccasionRecommendationDrink],
        previousDrinkID: UUID?
    ) -> [OccasionRecommendationDrink] {
        guard values.count > 1, let previousDrinkID else { return values }
        return values.filter { $0.id != previousDrinkID }
    }

    private static func weightedIndex(weights: [Double], randomUnit: Double) -> Int {
        let total = weights.reduce(0, +)
        var threshold = clampedRandomUnit(randomUnit) * total
        for (index, weight) in weights.enumerated() {
            threshold -= weight
            if threshold < 0 { return index }
        }
        return max(weights.count - 1, 0)
    }

    private static func index(for randomUnit: Double, count: Int) -> Int {
        min(Int(clampedRandomUnit(randomUnit) * Double(count)), count - 1)
    }

    private static func clampedRandomUnit(_ value: Double) -> Double {
        min(max(value, 0), 0.999_999_999)
    }
}
