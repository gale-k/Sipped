import Foundation

// A value-only snapshot keeps the recommendation maths independent from SwiftData and makes the
// same deterministic rules straightforward to exercise in unit tests on both supported platforms.
// The caller supplies record identity: the live picker uses SwiftData's exact store row, while
// pure value tests can use UUIDs without treating a legacy backup UUID as a uniqueness guarantee.
struct OccasionRecommendationDrink<ID: Hashable>: Equatable, Identifiable {
    let id: ID
    let name: String
    let occasions: Set<String>
    let rating: Double

    init(id: ID, name: String, occasion: String? = nil, rating: Double = 0) {
        self.init(id: id, name: name, occasions: occasion.map { [$0] } ?? [], rating: rating)
    }

    init(id: ID, name: String, occasions: Set<String>, rating: Double = 0) {
        self.id = id
        self.name = name
        // Only transient comparison keys are normalised. Saved tags and their display spelling
        // remain untouched, and repeated case variants on one log still count as one occasion.
        self.occasions = Set(occasions.map(OccasionRecommendationEngine.normalisedOccasion)
            .filter { !$0.isEmpty })
        self.rating = rating
    }
}

struct OccasionRecommendationEvidence: Equatable {
    let averageRating: Double
    let ratedLogCount: Int
    let usageCount: Int
    let score: Double
}

struct OccasionRecommendationResult<ID: Hashable>: Equatable {
    let drinkID: ID
    let evidence: OccasionRecommendationEvidence?

    var isContextualRecommendation: Bool { evidence != nil }
}

enum OccasionRecommendationEngine {
    // Two rated logs prevent a single unusually good experience from being presented as a strong pattern.
    static let minimumRatedLogCount = 2

    static func pick<ID: Hashable>(
        eligible: [OccasionRecommendationDrink<ID>],
        history: [OccasionRecommendationDrink<ID>],
        occasion: String?,
        excluding previousDrinkID: ID? = nil,
        randomUnit: Double = Double.random(in: 0..<1)
    ) -> OccasionRecommendationResult<ID>? {
        guard !eligible.isEmpty else { return nil }

        // An absent occasion deliberately follows the original uniformly random picker path.
        guard let occasion else {
            return OccasionRecommendationResult(
                drinkID: ordinaryPick(from: eligible, excluding: previousDrinkID, randomUnit: randomUnit).id,
                evidence: nil
            )
        }

        let evidenceByName = contextualEvidence(history: history, occasion: occasion)
        let qualified = eligible.compactMap { drink -> (OccasionRecommendationDrink<ID>, OccasionRecommendationEvidence)? in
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

    static func contextualEvidence<ID: Hashable>(
        history: [OccasionRecommendationDrink<ID>],
        occasion: String
    ) -> [String: OccasionRecommendationEvidence] {
        // One logged drink may belong to several contexts; each selected context should receive
        // the same evidence instead of silently falling back to the obsolete singular field.
        let key = normalisedOccasion(occasion)
        guard !key.isEmpty else { return [:] }
        let matchingLogs = history.filter { $0.occasions.contains(key) }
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

    static func loggedOccasions(in names: [String]) -> [String] {
        var namesByKey: [String: String] = [:]
        // Choose a stable saved spelling for case variants regardless of SwiftData query order.
        // No catalogue lookup is needed: renamed/deleted presets leave their historical tags valid.
        for name in names.sorted() {
            let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = normalisedOccasion(displayName)
            guard !key.isEmpty, namesByKey[key] == nil else { continue }
            namesByKey[key] = displayName
        }
        return namesByKey.values.sorted {
            let comparison = $0.localizedStandardCompare($1)
            return comparison == .orderedSame ? $0 < $1 : comparison == .orderedAscending
        }
    }

    nonisolated static func normalisedOccasion(_ name: String) -> String {
        // Match the string-based log's case/edge-whitespace semantics. Distinct names, including
        // a renamed preset's new name, never borrow evidence from a different historical context.
        name.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase
    }

    static func normalisedName(_ name: String) -> String {
        // Folding and whitespace normalisation let repeat logs match without making fuzzy guesses
        // that could accidentally transfer evidence between genuinely different drinks.
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func ordinaryPick<ID: Hashable>(
        from eligible: [OccasionRecommendationDrink<ID>],
        excluding previousDrinkID: ID?,
        randomUnit: Double
    ) -> OccasionRecommendationDrink<ID> {
        let pool = removingPreviousIfPossible(eligible, previousDrinkID: previousDrinkID)
        return pool[index(for: randomUnit, count: pool.count)]
    }

    private static func removingPreviousIfPossible<ID: Hashable, T>(
        _ values: [(OccasionRecommendationDrink<ID>, T)],
        previousDrinkID: ID?
    ) -> [(OccasionRecommendationDrink<ID>, T)] {
        guard values.count > 1, let previousDrinkID else { return values }
        let alternatives = values.filter { $0.0.id != previousDrinkID }
        // Repeated identities must never turn a nonempty qualified pool into an empty selection.
        return alternatives.isEmpty ? values : alternatives
    }

    private static func removingPreviousIfPossible<ID: Hashable>(
        _ values: [OccasionRecommendationDrink<ID>],
        previousDrinkID: ID?
    ) -> [OccasionRecommendationDrink<ID>] {
        guard values.count > 1, let previousDrinkID else { return values }
        let alternatives = values.filter { $0.id != previousDrinkID }
        // Ordinary picks and contextual fallbacks must also retain a usable pool when all IDs match.
        return alternatives.isEmpty ? values : alternatives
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
