import Foundation
import Combine
import SwiftData
import SwiftUI

struct CanDetailDisplayData {
    let name: String
    let status: CanStatus
    let buyAgain: BuyAgain?
    let rating: Double
    let averageCatalogueRating: Double?
    let averageSillyRating: Double?
    let tasteRating: Double?
    let canDesignRating: Double?
    let chaosRating: Double?
    let emotionalAttachmentRating: Double?
    let editionTags: [Tag]
    let specialTags: [Tag]
    let flavourTags: [Tag]
    let occasionTags: [String]
    let moodTags: [String]
    let dateAdded: Date
    let dateBought: Date?
    let dateDrank: Date?
    let temperature: DrinkTemperature?
    let displaySizeDescription: String
    let estimatedPrice: Double?
    let caffeineMilligrams: Int?
    let taurineMilligrams: Int?
    let sugarGrams: Int?
    let notes: String
    let story: String

    var trimmedNotes: String {
        notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedStory: String {
        story.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasVisibleRating: Bool {
        status == .drank && (rating > 0 || averageCatalogueRating != nil)
    }

    var hasBuyAgainBadge: Bool {
        status == .drank && buyAgain != nil
    }

    var detailHeaderTags: [Tag] {
        editionTags + specialTags + flavourTags
    }

}

@MainActor
final class CanDetailCache: ObservableObject {
    // Publishing one immutable state prevents a refresh from invalidating the detail view once for
    // every individual field while a navigation animation is still in progress.
    @Published private var state = State.empty

    var display: CanDetailDisplayData? { state.display }
    var similarDrinks: [Can] { state.similarDrinks }
    var currentIndex: Int? { state.currentIndex }
    var hasContextNavigation: Bool { state.hasContextNavigation }
    var previousCan: Can? { state.previousCan }
    var nextCan: Can? { state.nextCan }
    var highestRatedDrinkID: PersistentIdentifier? { state.highestRatedDrinkID }
    var highestPrice: Double { state.highestPrice }
    var highestCaffeine: Int { state.highestCaffeine }
    var highestSugar: Int { state.highestSugar }

    func refresh(
        can: Can,
        cans: [Can],
        allCans: [Can],
        verifiedNutrition: VerifiedNutrition? = nil
    ) {
        let currentIndex = cans.firstIndex { $0.persistentModelID == can.persistentModelID }
        let collectionSummary = Self.collectionSummary(for: can, allCans: allCans)

        state = State(
            display: Self.makeDisplayData(for: can, verifiedNutrition: verifiedNutrition),
            similarDrinks: collectionSummary.similarDrinks,
            currentIndex: currentIndex,
            hasContextNavigation: cans.count > 1,
            previousCan: currentIndex.flatMap { $0 > 0 ? cans[$0 - 1] : nil },
            nextCan: currentIndex.flatMap { $0 + 1 < cans.endIndex ? cans[$0 + 1] : nil },
            highestRatedDrinkID: collectionSummary.highestRatedDrinkID,
            highestPrice: collectionSummary.highestPrice,
            highestCaffeine: collectionSummary.highestCaffeine,
            highestSugar: collectionSummary.highestSugar
        )
    }

    private static func makeDisplayData(
        for can: Can,
        verifiedNutrition: VerifiedNutrition?
    ) -> CanDetailDisplayData {
        // Every brand uses its own overall price and explicit edition values. Only Monster keeps
        // the historical nutrition constants when its selected edition has no saved values.
        let usesLegacyDefaults = can.resolvedBrandID == .monsterEnergy
        let edition = Can.nutritionEdition(from: can.editionTags)
        return CanDetailDisplayData(
            name: can.name,
            status: can.status,
            buyAgain: can.buyAgain,
            rating: can.rating,
            averageCatalogueRating: can.averageCatalogueRating,
            averageSillyRating: can.averageSillyRating,
            tasteRating: can.tasteRating,
            canDesignRating: can.canDesignRating,
            chaosRating: can.chaosRating,
            emotionalAttachmentRating: can.emotionalAttachmentRating,
            editionTags: can.editionTags,
            specialTags: can.specialTags,
            flavourTags: can.flavourTags,
            occasionTags: can.displayOccasionTags,
            moodTags: can.displayMoodTags,
            dateAdded: can.dateAdded,
            dateBought: can.displayDateBought,
            dateDrank: can.dateDrank,
            temperature: can.temperature,
            displaySizeDescription: can.displaySizeDescription,
            estimatedPrice: can.estimatedPrice,
            caffeineMilligrams: can.customCaffeineMilligrams
                ?? edition?.caffeineMilligrams
                ?? verifiedNutrition?.caffeineMilligrams
                ?? (usesLegacyDefaults ? Tag.defaultCaffeineMilligrams : nil),
            taurineMilligrams: can.customTaurineMilligrams
                ?? edition?.taurineMilligrams
                ?? verifiedNutrition?.taurineMilligrams
                ?? (usesLegacyDefaults ? Tag.defaultTaurineMilligrams : nil),
            sugarGrams: can.customSugarGrams
                ?? edition?.sugarGrams
                ?? verifiedNutrition?.sugarGrams.map { Int($0.rounded()) }
                ?? (usesLegacyDefaults ? Tag.defaultSugarGrams : nil),
            notes: can.notes,
            story: can.story
        )
    }

    private static func collectionSummary(for can: Can, allCans: [Can]) -> CollectionSummary {
        let tagIDs = Set((can.editionTags + can.specialTags + can.flavourTags).map(\.persistentModelID))
        var highestRatedDrink: Can?
        var highestPrice: Double = 0
        var highestCaffeine: Int = 0
        var highestSugar: Int = 0
        var similarCandidates: [(can: Can, overlap: Int)] = []

        // All collection-wide records are calculated in one pass. The five similar-drink slots are
        // maintained incrementally, avoiding a sort of the entire collection on every detail tap.
        for other in allCans {
            if other.status == .drank, other.rating > 0,
               highestRatedDrink.map({ Can.topRatedPrecedes(other, $0) }) ?? true {
                highestRatedDrink = other
            }
            let usesLegacyDefaults = other.resolvedBrandID == .monsterEnergy
            let edition = Can.nutritionEdition(from: other.editionTags)
            highestPrice = max(highestPrice, other.estimatedPrice)
            highestCaffeine = max(
                highestCaffeine,
                other.customCaffeineMilligrams
                    ?? edition?.caffeineMilligrams
                    ?? (usesLegacyDefaults ? Tag.defaultCaffeineMilligrams : 0)
            )
            highestSugar = max(
                highestSugar,
                other.customSugarGrams
                    ?? edition?.sugarGrams
                    ?? (usesLegacyDefaults ? Tag.defaultSugarGrams : 0)
            )

            guard !tagIDs.isEmpty, other.persistentModelID != can.persistentModelID else { continue }
            let overlap = (other.editionTags + other.specialTags + other.flavourTags)
                .reduce(into: 0) { count, tag in
                    if tagIDs.contains(tag.persistentModelID) { count += 1 }
                }
            guard overlap > 0 else { continue }

            let candidate = (can: other, overlap: overlap)
            let insertionIndex = similarCandidates.firstIndex { candidatePrecedes(candidate, $0) }
                ?? similarCandidates.endIndex
            similarCandidates.insert(candidate, at: insertionIndex)
            if similarCandidates.count > 5 { similarCandidates.removeLast() }
        }

        return CollectionSummary(
            highestRatedDrinkID: highestRatedDrink?.persistentModelID,
            highestPrice: highestPrice,
            highestCaffeine: highestCaffeine,
            highestSugar: highestSugar,
            similarDrinks: similarCandidates.map(\.can)
        )
    }

    private static func candidatePrecedes(
        _ lhs: (can: Can, overlap: Int),
        _ rhs: (can: Can, overlap: Int)
    ) -> Bool {
        if lhs.overlap != rhs.overlap { return lhs.overlap > rhs.overlap }
        return lhs.can.name.localizedCaseInsensitiveCompare(rhs.can.name) == .orderedAscending
    }

    private struct CollectionSummary {
        let highestRatedDrinkID: PersistentIdentifier?
        let highestPrice: Double
        let highestCaffeine: Int
        let highestSugar: Int
        let similarDrinks: [Can]
    }

    private struct State {
        let display: CanDetailDisplayData?
        let similarDrinks: [Can]
        let currentIndex: Int?
        let hasContextNavigation: Bool
        let previousCan: Can?
        let nextCan: Can?
        let highestRatedDrinkID: PersistentIdentifier?
        let highestPrice: Double
        let highestCaffeine: Int
        let highestSugar: Int

        static let empty = State(
            display: nil,
            similarDrinks: [],
            currentIndex: nil,
            hasContextNavigation: false,
            previousCan: nil,
            nextCan: nil,
            highestRatedDrinkID: nil,
            highestPrice: 0,
            highestCaffeine: 0,
            highestSugar: 0
        )
    }
}
