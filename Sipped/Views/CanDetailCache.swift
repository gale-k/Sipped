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
    let tasteRating: Double?
    let canDesignRating: Double?
    let chaosRating: Double?
    let emotionalAttachmentRating: Double?
    let editionTags: [Tag]
    let specialTags: [Tag]
    let flavourTags: [Tag]
    let occasionTag: CanOccasion?
    let moodTag: CanMood?
    let dateAdded: Date
    let dateBought: Date?
    let dateDrank: Date?
    let temperature: DrinkTemperature?
    let displaySizeDescription: String
    let estimatedPrice: Double
    let caffeineMilligrams: Int
    let taurineMilligrams: Int
    let sugarGrams: Int
    let notes: String

    var trimmedNotes: String {
        notes.trimmingCharacters(in: .whitespacesAndNewlines)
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
    @Published private(set) var display: CanDetailDisplayData?
    @Published private(set) var similarDrinks: [Can] = []
    @Published private(set) var currentIndex: Int?
    @Published private(set) var hasContextNavigation: Bool = false
    @Published private(set) var previousCan: Can?
    @Published private(set) var nextCan: Can?
    @Published private(set) var highestRatedDrinkID: PersistentIdentifier?
    @Published private(set) var highestPrice: Double = 0
    @Published private(set) var highestCaffeine: Int = 0
    @Published private(set) var highestSugar: Int = 0

    func refresh(can: Can, cans: [Can], allCans: [Can], allowsPreloadedSnapshot: Bool = true) {
        // The preload cache is useful when the detail view first opens, but after an edit or
        // status change we want the live model to win so the action buttons and badges stay honest.
        let preloadedSnapshot = allowsPreloadedSnapshot ? CanDetailPreloadCache.currentSnapshot() : nil
        display = preloadedSnapshot?.displayByID[can.persistentModelID] ?? Self.makeDisplayData(for: can)

        currentIndex = cans.firstIndex { $0.persistentModelID == can.persistentModelID }
        previousCan = currentIndex.flatMap { $0 > 0 ? cans[$0 - 1] : nil }
        nextCan = currentIndex.flatMap { $0 + 1 < cans.endIndex ? cans[$0 + 1] : nil }
        hasContextNavigation = cans.count > 1

        if let preloadedSnapshot {
            highestRatedDrinkID = preloadedSnapshot.highestRatedDrinkID
            highestPrice = preloadedSnapshot.highestPrice
            highestCaffeine = preloadedSnapshot.highestCaffeine
            highestSugar = preloadedSnapshot.highestSugar
        } else {
            highestRatedDrinkID = allCans
                .filter { $0.status == .drank && $0.rating > 0 }
                .sorted(by: Can.topRatedPrecedes)
                .first?
                .persistentModelID

            highestPrice = allCans.compactMap(\.customPrice).max() ?? allCans.map(\.estimatedPrice).max() ?? 0
            highestCaffeine = allCans.map(\.caffeineMilligrams).max() ?? 0
            highestSugar = allCans.map(\.sugarGrams).max() ?? 0
        }
        similarDrinks = Self.similarDrinks(for: can, allCans: allCans)
    }

    private static func makeDisplayData(for can: Can) -> CanDetailDisplayData {
        CanDetailDisplayData(
            name: can.name,
            status: can.status,
            buyAgain: can.buyAgain,
            rating: can.rating,
            averageCatalogueRating: can.averageCatalogueRating,
            tasteRating: can.tasteRating,
            canDesignRating: can.canDesignRating,
            chaosRating: can.chaosRating,
            emotionalAttachmentRating: can.emotionalAttachmentRating,
            editionTags: can.editionTags,
            specialTags: can.specialTags,
            flavourTags: can.flavourTags,
            occasionTag: can.occasionTag,
            moodTag: can.moodTag,
            dateAdded: can.dateAdded,
            dateBought: can.displayDateBought,
            dateDrank: can.dateDrank,
            temperature: can.temperature,
            displaySizeDescription: can.displaySizeDescription,
            estimatedPrice: can.estimatedPrice,
            caffeineMilligrams: can.caffeineMilligrams,
            taurineMilligrams: can.taurineMilligrams,
            sugarGrams: can.sugarGrams,
            notes: can.notes
        )
    }

    private static func similarDrinks(for can: Can, allCans: [Can]) -> [Can] {
        let tagIDs = Set((can.editionTags + can.specialTags + can.flavourTags).map(\.persistentModelID))
        guard !tagIDs.isEmpty else { return [] }

        return allCans
            .compactMap { other -> (Can, Int)? in
                guard other.persistentModelID != can.persistentModelID else { return nil }
                let otherTagIDs = Set((other.editionTags + other.specialTags + other.flavourTags).map(\.persistentModelID))
                let overlap = otherTagIDs.intersection(tagIDs).count
                guard overlap > 0 else { return nil }
                return (other, overlap)
            }
            .sorted {
                if $0.1 != $1.1 { return $0.1 > $1.1 }
                return $0.0.name.localizedCaseInsensitiveCompare($1.0.name) == .orderedAscending
            }
            .prefix(5)
            .map(\.0)
    }
}
