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
    let hasTexture: Bool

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
    @Published private var state: Snapshot?
    private var activePublicationID: UUID?

    // Unkeyed accessors remain for narrow model tests. CanDetailView uses snapshot(for:) exclusively
    // so a previous route's navigation and record values can never leak into the visible route.
    var display: CanDetailDisplayData? { state?.display }
    var similarDrinks: [Can] { state?.similarDrinks ?? [] }
    var currentIndex: Int? { state?.currentIndex }
    var hasContextNavigation: Bool { state?.hasContextNavigation ?? false }
    var previousCan: Can? { state?.previousCan }
    var nextCan: Can? { state?.nextCan }
    var highestRatedDrinkID: PersistentIdentifier? { state?.highestRatedDrinkID }
    var highestPrice: Double { state?.highestPrice ?? 0 }
    var highestCaffeine: Int { state?.highestCaffeine ?? 0 }
    var highestSugar: Int { state?.highestSugar ?? 0 }

    func snapshot(for routeIdentity: CanDetailRouteIdentity) -> Snapshot? {
        guard state?.routeIdentity == routeIdentity else { return nil }
        return state
    }

    func refresh(
        can: Can,
        cans: [Can],
        allCans: [Can],
        verifiedNutrition: VerifiedNutrition? = nil
    ) {
        activePublicationID = nil
        let input = Self.makeCollectionInput(for: can, allCans: allCans)
        let values = Self.calculateCollectionSummary(input) ?? .empty
        state = Self.makeSnapshot(
            routeIdentity: can.detailRouteIdentity,
            can: can,
            cans: cans,
            allCans: allCans,
            values: values,
            verifiedNutrition: verifiedNutrition
        )
    }

    @discardableResult
    func refreshResponsively(
        routeIdentity: CanDetailRouteIdentity,
        can: Can,
        cans: [Can],
        allCans: [Can],
        verifiedNutrition: VerifiedNutrition? = nil
    ) async -> Bool {
        let publicationID = UUID()
        activePublicationID = publicationID
        let interval = CanDetailPerformanceTrace.beginSecondaryAnalysis(
            routeIdentity: routeIdentity
        )

        // Relationship faulting and value capture remain on ModelContext's owning actor. The
        // collection-wide comparisons then run as pure Sendable work away from the transition.
        let input = Self.makeCollectionInput(for: can, allCans: allCans)
        let analysis = Task.detached(priority: .userInitiated) {
            Self.calculateCollectionSummary(input)
        }
        let values = await withTaskCancellationHandler {
            await analysis.value
        } onCancel: {
            analysis.cancel()
        }
        CanDetailPerformanceTrace.endSecondaryAnalysis(interval, recordCount: allCans.count)

        guard !Task.isCancelled,
              activePublicationID == publicationID,
              can.detailRouteIdentity == routeIdentity,
              let values else { return false }
        state = Self.makeSnapshot(
            routeIdentity: routeIdentity,
            can: can,
            cans: cans,
            allCans: allCans,
            values: values,
            verifiedNutrition: verifiedNutrition
        )
        return true
    }

    func updateDisplay(
        for routeIdentity: CanDetailRouteIdentity,
        can: Can,
        verifiedNutrition: VerifiedNutrition?
    ) {
        guard var current = snapshot(for: routeIdentity) else { return }
        current.display = Self.makeDisplayData(
            for: can,
            verifiedNutrition: verifiedNutrition
        )
        state = current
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
            story: can.story,
            hasTexture: can.hasTexture
        )
    }

    private static func makeCollectionInput(
        for can: Can,
        allCans: [Can]
    ) -> CollectionInput {
        let selectedTagIDs = Set(
            (can.editionTags + can.specialTags + can.flavourTags)
                .map { String(describing: $0.persistentModelID) }
        )
        let records = allCans.enumerated().map { index, other in
            let usesLegacyDefaults = other.resolvedBrandID == .monsterEnergy
            let edition = Can.nutritionEdition(from: other.editionTags)
            return CollectionRecord(
                index: index,
                routeIdentity: other.detailRouteIdentity,
                name: other.name,
                statusRawValue: other.status.rawValue,
                rating: other.rating,
                buyAgainRawValue: other.buyAgain?.rawValue,
                isFavourite: other.isFavourite,
                averageSillyRating: other.averageSillyRating ?? 0,
                dateAdded: other.dateAdded,
                estimatedPrice: other.estimatedPrice,
                caffeineMilligrams: other.customCaffeineMilligrams
                    ?? edition?.caffeineMilligrams
                    ?? (usesLegacyDefaults ? Tag.defaultCaffeineMilligrams : 0),
                sugarGrams: other.customSugarGrams
                    ?? edition?.sugarGrams
                    ?? (usesLegacyDefaults ? Tag.defaultSugarGrams : 0),
                tagIDs: (other.editionTags + other.specialTags + other.flavourTags)
                    .map { String(describing: $0.persistentModelID) }
            )
        }
        return CollectionInput(
            selectedRouteIdentity: can.detailRouteIdentity,
            selectedTagIDs: selectedTagIDs,
            records: records
        )
    }

    nonisolated private static func calculateCollectionSummary(
        _ input: CollectionInput
    ) -> CollectionSummaryValues? {
        var highestRatedRecord: CollectionRecord?
        var highestPrice: Double = 0
        var highestCaffeine: Int = 0
        var highestSugar: Int = 0
        var similarCandidates: [(record: CollectionRecord, overlap: Int)] = []

        // All collection-wide records are calculated in one pass. The five similar-drink slots are
        // maintained incrementally, avoiding a sort of the entire collection on every detail tap.
        for (offset, record) in input.records.enumerated() {
            if offset.isMultiple(of: 64), Task.isCancelled { return nil }
            if record.statusRawValue == "Drank", record.rating > 0,
               highestRatedRecord.map({ topRatedPrecedes(record, $0) }) ?? true {
                highestRatedRecord = record
            }
            highestPrice = max(highestPrice, record.estimatedPrice)
            highestCaffeine = max(highestCaffeine, record.caffeineMilligrams)
            highestSugar = max(highestSugar, record.sugarGrams)

            guard !input.selectedTagIDs.isEmpty,
                  record.routeIdentity != input.selectedRouteIdentity else { continue }
            let overlap = record.tagIDs.reduce(into: 0) { count, tagID in
                if input.selectedTagIDs.contains(tagID) { count += 1 }
            }
            guard overlap > 0 else { continue }

            let candidate = (record: record, overlap: overlap)
            let insertionIndex = similarCandidates.firstIndex { candidatePrecedes(candidate, $0) }
                ?? similarCandidates.endIndex
            similarCandidates.insert(candidate, at: insertionIndex)
            if similarCandidates.count > 5 { similarCandidates.removeLast() }
        }

        return CollectionSummaryValues(
            highestRatedIndex: highestRatedRecord?.index,
            highestPrice: highestPrice,
            highestCaffeine: highestCaffeine,
            highestSugar: highestSugar,
            similarIndices: similarCandidates.map(\.record.index)
        )
    }

    nonisolated private static func candidatePrecedes(
        _ lhs: (record: CollectionRecord, overlap: Int),
        _ rhs: (record: CollectionRecord, overlap: Int)
    ) -> Bool {
        if lhs.overlap != rhs.overlap { return lhs.overlap > rhs.overlap }
        return lhs.record.name.localizedCaseInsensitiveCompare(rhs.record.name) == .orderedAscending
    }

    nonisolated private static func topRatedPrecedes(
        _ lhs: CollectionRecord,
        _ rhs: CollectionRecord
    ) -> Bool {
        if lhs.rating != rhs.rating { return lhs.rating > rhs.rating }
        let lhsBuyAgainRank = buyAgainRank(lhs.buyAgainRawValue)
        let rhsBuyAgainRank = buyAgainRank(rhs.buyAgainRawValue)
        if lhsBuyAgainRank != rhsBuyAgainRank { return lhsBuyAgainRank > rhsBuyAgainRank }
        if lhs.isFavourite != rhs.isFavourite { return lhs.isFavourite }
        if lhs.averageSillyRating != rhs.averageSillyRating {
            return lhs.averageSillyRating > rhs.averageSillyRating
        }
        let nameComparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        if nameComparison != .orderedSame { return nameComparison == .orderedAscending }
        return lhs.dateAdded < rhs.dateAdded
    }

    nonisolated private static func buyAgainRank(_ rawValue: String?) -> Int {
        switch rawValue {
        case "Would Buy Again": 3
        case "Unsure": 2
        case "Wouldn't Buy Again": 1
        default: 0
        }
    }

    private static func makeSnapshot(
        routeIdentity: CanDetailRouteIdentity,
        can: Can,
        cans: [Can],
        allCans: [Can],
        values: CollectionSummaryValues,
        verifiedNutrition: VerifiedNutrition?
    ) -> Snapshot {
        let currentIndex = cans.firstIndex { $0.persistentModelID == can.persistentModelID }
        return Snapshot(
            routeIdentity: routeIdentity,
            display: makeDisplayData(for: can, verifiedNutrition: verifiedNutrition),
            similarDrinks: values.similarIndices.compactMap {
                allCans.indices.contains($0) ? allCans[$0] : nil
            },
            currentIndex: currentIndex,
            hasContextNavigation: cans.count > 1,
            previousCan: currentIndex.flatMap { $0 > 0 ? cans[$0 - 1] : nil },
            nextCan: currentIndex.flatMap { $0 + 1 < cans.endIndex ? cans[$0 + 1] : nil },
            highestRatedDrinkID: values.highestRatedIndex.flatMap {
                allCans.indices.contains($0) ? allCans[$0].persistentModelID : nil
            },
            highestPrice: values.highestPrice,
            highestCaffeine: values.highestCaffeine,
            highestSugar: values.highestSugar
        )
    }

    nonisolated private struct CollectionInput: Sendable {
        let selectedRouteIdentity: CanDetailRouteIdentity
        let selectedTagIDs: Set<String>
        let records: [CollectionRecord]
    }

    nonisolated private struct CollectionRecord: Sendable {
        let index: Int
        let routeIdentity: CanDetailRouteIdentity
        let name: String
        let statusRawValue: String
        let rating: Double
        let buyAgainRawValue: String?
        let isFavourite: Bool
        let averageSillyRating: Double
        let dateAdded: Date
        let estimatedPrice: Double
        let caffeineMilligrams: Int
        let sugarGrams: Int
        let tagIDs: [String]
    }

    nonisolated private struct CollectionSummaryValues: Sendable {
        let highestRatedIndex: Int?
        let highestPrice: Double
        let highestCaffeine: Int
        let highestSugar: Int
        let similarIndices: [Int]

        static let empty = CollectionSummaryValues(
            highestRatedIndex: nil,
            highestPrice: 0,
            highestCaffeine: 0,
            highestSugar: 0,
            similarIndices: []
        )
    }

    struct Snapshot {
        let routeIdentity: CanDetailRouteIdentity
        var display: CanDetailDisplayData
        let similarDrinks: [Can]
        let currentIndex: Int?
        let hasContextNavigation: Bool
        let previousCan: Can?
        let nextCan: Can?
        let highestRatedDrinkID: PersistentIdentifier?
        let highestPrice: Double
        let highestCaffeine: Int
        let highestSugar: Int
    }
}
