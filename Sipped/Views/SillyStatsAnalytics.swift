import Foundation
import SwiftData

// This value-only analytics layer keeps every Silly Stats eligibility rule testable without
// constructing the SwiftUI page. It retains live Can references only for navigation and display.
@MainActor
struct SillyStatsAnalytics {
    let ratedCans: [Can]

    init(cans: [Can]) {
        // Silly Stats describe consumed drinks only; bought and wishlist metadata must never leak
        // into rankings merely because an old status transition retained its historical ratings.
        ratedCans = cans.filter { $0.status == .drank && !$0.vibeRatings.isEmpty }
    }

    var topSillyAverageRows: [SillyDrinkScore] {
        ratedCans
            .compactMap { can in
                average(for: can).map { SillyDrinkScore(can: can, score: $0) }
            }
            .sorted(by: scorePrecedes)
            .prefix(5)
            .map { $0 }
    }

    var topCanDesignRows: [SillyDrinkScore] {
        topRows(for: \.canDesignRating)
    }

    var ratingVsSillyAverageRows: [DrinkRatingComparison] {
        ratedCans
            .filter { $0.rating > 0 }
            .compactMap { can -> [DrinkRatingComparison]? in
                guard let sillyAverage = average(for: can) else { return nil }
                return [
                    DrinkRatingComparison(can: can, series: "Rating", score: can.rating),
                    DrinkRatingComparison(can: can, series: "Silly Avg", score: sillyAverage)
                ]
            }
            .flatMap { $0 }
            .sorted {
                let nameComparison = $0.can.name.localizedCaseInsensitiveCompare($1.can.name)
                if nameComparison == .orderedSame { return $0.series < $1.series }
                return nameComparison == .orderedAscending
            }
    }

    var scatterRows: [SillyScatterPoint] {
        ratedCans.compactMap { can in
            guard let taste = can.tasteRating,
                  let chaos = can.chaosRating else { return nil }
            return SillyScatterPoint(can: can, taste: taste, chaos: chaos)
        }
    }

    func categoryAverages(
        labelsBrands: Bool,
        preferences: BrandPreferencesDocument
    ) -> [SillyCategoryAverage] {
        var values: [String: (taste: [Double], chaos: [Double], design: [Double], attachment: [Double])] = [:]

        for can in ratedCans {
            let rawCategories = can.editionTags.isEmpty ? ["Unspecified"] : can.editionTags.map(\.name)
            // Edition names are brand-local. Combined scopes prefix the saved brand name so equal
            // edition labels never collapse into one cross-brand average.
            let categories = rawCategories.map { category in
                guard labelsBrands else { return category }
                return "\(preferences.displayName(for: can.resolvedBrandID)) · \(category)"
            }

            for category in categories {
                if let taste = can.tasteRating { values[category, default: ([], [], [], [])].taste.append(taste) }
                if let chaos = can.chaosRating { values[category, default: ([], [], [], [])].chaos.append(chaos) }
                if let design = can.canDesignRating { values[category, default: ([], [], [], [])].design.append(design) }
                if let attachment = can.emotionalAttachmentRating { values[category, default: ([], [], [], [])].attachment.append(attachment) }
            }
        }

        return values.flatMap { category, ratings in
            [
                average(ratings.taste).map { SillyCategoryAverage(category: category, metric: "Taste", average: $0, color: .rating) },
                average(ratings.chaos).map { SillyCategoryAverage(category: category, metric: "Chaos", average: $0, color: .danger) },
                average(ratings.design).map { SillyCategoryAverage(category: category, metric: "Design", average: $0, color: .flavourTag) },
                average(ratings.attachment).map { SillyCategoryAverage(category: category, metric: "Attachment", average: $0, color: .warning) }
            ].compactMap { $0 }
        }
        .sorted {
            if $0.category == $1.category { return $0.metric < $1.metric }
            return $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending
        }
    }

    var awardWinners: SillyStatsAwardWinners {
        let scoredCans = ratedCans.compactMap { can in
            average(for: can).map { SillyDrinkScore(can: can, score: $0) }
        }
        let lowScoringPricedCans = scoredCans.compactMap { row -> (can: Can, price: Double)? in
            guard row.score <= 2.5,
                  let price = BrandStatisticsRecordSnapshot(can: row.can).price else { return nil }
            return (row.can, price)
        }

        return SillyStatsAwardWinners(
            highestTaste: highestCan(for: \.tasteRating),
            highestDesign: highestCan(for: \.canDesignRating),
            highestChaos: highestCan(for: \.chaosRating),
            mostAttached: highestCan(for: \.emotionalAttachmentRating),
            biggestBetrayal: ratedCans
                .filter { ($0.tasteRating ?? 0) >= 4 && $0.buyAgain == .no }
                .max { ($0.tasteRating ?? 0) < ($1.tasteRating ?? 0) },
            certifiedBanger: scoredCans
                .filter { $0.score >= 4.5 }
                .sorted(by: scorePrecedes)
                .first?.can,
            evidenceBag: scoredCans
                .filter { $0.score <= 2 }
                .min { $0.score < $1.score }?.can,
            deliciousMenace: ratedCans
                .filter { ($0.tasteRating ?? 0) >= 4 && ($0.chaosRating ?? 0) >= 4 }
                .max { (($0.tasteRating ?? 0) + ($0.chaosRating ?? 0)) < (($1.tasteRating ?? 0) + ($1.chaosRating ?? 0)) },
            prettyPrivilege: ratedCans
                .filter { ($0.canDesignRating ?? 0) >= 4 && ($0.tasteRating ?? 5) <= 3 }
                .max { ($0.canDesignRating ?? 0) < ($1.canDesignRating ?? 0) },
            stockholmSyndromeCan: ratedCans
                .filter { ($0.tasteRating ?? 5) <= 2 && ($0.emotionalAttachmentRating ?? 0) >= 4 }
                .max { ($0.emotionalAttachmentRating ?? 0) < ($1.emotionalAttachmentRating ?? 0) },
            // A missing Chaos score is unknown, not a zero. Requiring the value keeps this award's
            // displayed criteria aligned with the actual eligibility rule.
            safeChoice: ratedCans
                .filter { $0.buyAgain == .yes && $0.chaosRating.map { $0 <= 2 } == true }
                .sorted(by: Can.topRatedPrecedes)
                .first,
            canCrimes: ratedCans
                .filter { $0.canDesignRating != nil }
                .min { ($0.canDesignRating ?? 5) < ($1.canDesignRating ?? 5) },
            mainCharacterJuice: ratedCans
                .filter { ($0.emotionalAttachmentRating ?? 0) >= 4 && $0.buyAgain == .yes }
                .max { ($0.emotionalAttachmentRating ?? 0) < ($1.emotionalAttachmentRating ?? 0) },
            beigeThreat: scoredCans
                .min { abs($0.score - 3.0) < abs($1.score - 3.0) }?.can,
            collectorsCurse: ratedCans
                .filter { !$0.editionTags.isEmpty && $0.tasteRating.map { $0 <= 2 } == true }
                .min { ($0.tasteRating ?? 5) < ($1.tasteRating ?? 5) },
            shelfRoyalty: ratedCans
                .filter { ($0.canDesignRating ?? 0) >= 4 && !$0.editionTags.isEmpty }
                .max { ($0.canDesignRating ?? 0) < ($1.canDesignRating ?? 0) },
            // BrandStatisticsRecordSnapshot applies the established multi-brand price contract:
            // Monster may inherit its legacy default, while other brands need a real logged price.
            goblinTax: lowScoringPricedCans.max { $0.price < $1.price }?.can
        )
    }

    func average(for can: Can) -> Double? {
        average(can.vibeRatings)
    }

    func average(_ ratings: [Double]) -> Double? {
        guard !ratings.isEmpty else { return nil }
        return ratings.reduce(0, +) / Double(ratings.count)
    }

    private func highestCan(for keyPath: KeyPath<Can, Double?>) -> Can? {
        // Compacting first prevents a drink rated only on another metric from unlocking this award.
        ratedCans
            .compactMap { can in can[keyPath: keyPath].map { (can, $0) } }
            .max { $0.1 < $1.1 }?
            .0
    }

    private func topRows(for keyPath: KeyPath<Can, Double?>) -> [SillyDrinkScore] {
        ratedCans
            .compactMap { can in can[keyPath: keyPath].map { SillyDrinkScore(can: can, score: $0) } }
            .sorted(by: scorePrecedes)
            .prefix(5)
            .map { $0 }
    }

    private func scorePrecedes(_ lhs: SillyDrinkScore, _ rhs: SillyDrinkScore) -> Bool {
        if lhs.score != rhs.score { return lhs.score > rhs.score }
        let nameComparison = lhs.can.name.localizedCaseInsensitiveCompare(rhs.can.name)
        if nameComparison != .orderedSame { return nameComparison == .orderedAscending }
        if lhs.can.resolvedBrandID != rhs.can.resolvedBrandID {
            return lhs.can.resolvedBrandID.rawValue < rhs.can.resolvedBrandID.rawValue
        }
        return lhs.can.backupID.uuidString < rhs.can.backupID.uuidString
    }
}

// Keeping named fields makes each award's eligibility independently inspectable in unit tests.
struct SillyStatsAwardWinners {
    let highestTaste: Can?
    let highestDesign: Can?
    let highestChaos: Can?
    let mostAttached: Can?
    let biggestBetrayal: Can?
    let certifiedBanger: Can?
    let evidenceBag: Can?
    let deliciousMenace: Can?
    let prettyPrivilege: Can?
    let stockholmSyndromeCan: Can?
    let safeChoice: Can?
    let canCrimes: Can?
    let mainCharacterJuice: Can?
    let beigeThreat: Can?
    let collectorsCurse: Can?
    let shelfRoyalty: Can?
    let goblinTax: Can?
}
