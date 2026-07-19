import SwiftUI
import SwiftData
import Charts

extension StatsView {
    // Silly-stat calculations are isolated from the general collection analytics.
    var sillyRatedCans: [Can] {
        drankCansForStats.filter { !$0.vibeRatings.isEmpty }
    }

    var sillyHighlightCategories: [SillyHighlightCategory] {
        SillyHighlightCategory.allCases
    }

    var visibleSillyHighlights: [SillyHighlight] {
        let highlights = sillyHighlights

        guard let selectedSillyHighlightCategory else { return highlights }
        return highlights.filter { $0.categories.contains(selectedSillyHighlightCategory) }
    }

    var shareableSillyHighlights: [SillyHighlight] {
        // Share cards stay readable when they only include awards that actually resolved to a drink.
        visibleSillyHighlights.filter { $0.can != nil }
    }

    var topSillyAverageRows: [SillyDrinkScore] {
        sillyRatedCans
            .compactMap { can in
                sillyAverage(for: can).map { SillyDrinkScore(can: can, score: $0) }
            }
            .sorted(by: sillyScoreSort)
            .prefix(5)
            .map { $0 }
    }

    var topCanDesignRows: [SillyDrinkScore] {
        topSillyRows(for: \.canDesignRating)
    }

    var ratingVsSillyAverageRows: [DrinkRatingComparison] {
        sillyRatedCans
            .filter { $0.rating > 0 }
            .compactMap { can -> [DrinkRatingComparison]? in
                guard let sillyAverage = sillyAverage(for: can) else { return nil }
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

    var sillyScatterRows: [SillyScatterPoint] {
        sillyRatedCans.compactMap { can in
            guard let taste = can.tasteRating,
                  let chaos = can.chaosRating else { return nil }
            return SillyScatterPoint(id: sillyKey(for: can), can: can, taste: taste, chaos: chaos)
        }
    }

    var selectedSillyScatterPoint: SillyScatterPoint? {
        guard let selectedSillyScatterKey else { return nil }
        return sillyScatterRows.first { $0.id == selectedSillyScatterKey }
    }

    var sillyCategoryAverages: [SillyCategoryAverage] {
        var values: [String: (taste: [Double], chaos: [Double], design: [Double], attachment: [Double])] = [:]

        for can in sillyRatedCans {
            let rawCategories = can.editionTags.isEmpty ? ["Unspecified"] : can.editionTags.map(\.name)
            // Edition names are only brand-local. Prefixing them in combined scope prevents two
            // brands with the same label from being aggregated into one misleading series.
            let categories = rawCategories.map { category in
                guard brandScope.brandID == nil else { return category }
                // Combined Silly Stats labels also use the configured brand identity so a rename is
                // reflected consistently across every Stats surface.
                let brandName = BrandScopePresentation.displayName(
                    for: .brand(can.resolvedBrandID),
                    preferences: brandPreferencesController.document
                )
                return "\(brandName) · \(category)"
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
                sillyAverage(ratings.taste).map { SillyCategoryAverage(category: category, metric: "Taste", average: $0, color: .rating) },
                sillyAverage(ratings.chaos).map { SillyCategoryAverage(category: category, metric: "Chaos", average: $0, color: .danger) },
                sillyAverage(ratings.design).map { SillyCategoryAverage(category: category, metric: "Design", average: $0, color: .flavourTag) },
                sillyAverage(ratings.attachment).map { SillyCategoryAverage(category: category, metric: "Attachment", average: $0, color: .warning) }
            ].compactMap { $0 }
        }
        .sorted {
            if $0.category == $1.category { return $0.metric < $1.metric }
            return $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending
        }
    }

    var sillySelectedCan: Can? {
        if let selectedSillyDrinkKey,
           let selected = sillyRatedCans.first(where: { sillyKey(for: $0) == selectedSillyDrinkKey }) {
            return selected
        }
        return topSillyAverageRows.first?.can
    }

    var sillyHighlights: [SillyHighlight] {
        let highestTaste = highestCan(for: \.tasteRating)
        let highestDesign = highestCan(for: \.canDesignRating)
        let highestChaos = highestCan(for: \.chaosRating)
        let mostAttached = highestCan(for: \.emotionalAttachmentRating)
        let topSillyAverage = topSillyAverageRows.first

        return [
            SillyHighlight(title: "Highest Taste", systemImage: "mouth.fill", can: highestTaste, value: highestTaste?.tasteRating, color: .rating, categories: [.taste], unlockPrompt: "Rate at least one drank drink for Taste.", criteria: "Highest Taste rating among drank drinks"),
            SillyHighlight(title: "Best Can Design", systemImage: "paintpalette.fill", can: highestDesign, value: highestDesign?.canDesignRating, color: .flavourTag, categories: [.design], unlockPrompt: "Rate at least one drank drink for Can Design.", criteria: "Highest Can Design rating among drank drinks"),
            SillyHighlight(title: "Highest Chaos", systemImage: "sparkles", can: highestChaos, value: highestChaos?.chaosRating, color: .danger, categories: [.chaos], unlockPrompt: "Give a drank drink a Chaos Level rating.", criteria: "Highest Chaos Level rating among drank drinks"),
            SillyHighlight(title: "Most Attached", systemImage: "heart.fill", can: mostAttached, value: mostAttached?.emotionalAttachmentRating, color: .warning, categories: [.attachment], unlockPrompt: "Rate emotional attachment for a drank drink.", criteria: "Highest Emotional Attachment rating among drank drinks"),
            SillyHighlight(title: "Highest Silly Avg", systemImage: "star.circle.fill", can: topSillyAverage?.can, value: topSillyAverage?.score, color: .accent, categories: [.taste, .chaos, .design, .attachment], unlockPrompt: "Add one or more vibe ratings to a drank drink.", criteria: "Highest average across all vibe ratings"),
            SillyHighlight(title: "Biggest Betrayal", systemImage: "hand.thumbsdown.fill", can: biggestBetrayal, value: biggestBetrayal?.tasteRating, color: .editionTag, categories: [.taste, .betrayal], unlockPrompt: "Find a drink with Taste 4+ and Wouldn't Buy Again.", criteria: "Taste 4+, Wouldn't Buy Again"),
            SillyHighlight(title: "Certified Banger", systemImage: "checkmark.seal.fill", can: certifiedBanger, value: certifiedBanger.flatMap { sillyAverage(for: $0) }, color: .success, categories: [.taste, .chaos, .design, .attachment], unlockPrompt: "Get a drink to an average silly score of 4.5+.", criteria: "Silly average 4.5 or higher"),
            SillyHighlight(title: "Evidence Bag", systemImage: "archivebox.fill", can: evidenceBag, value: evidenceBag.flatMap { sillyAverage(for: $0) }, color: .secondaryText, categories: [.betrayal], unlockPrompt: "Log a drink with an average silly score of 2.0 or lower.", criteria: "Silly average 2.0 or lower"),
            SillyHighlight(title: "Delicious Menace", systemImage: "flame.fill", can: deliciousMenace, value: deliciousMenace.map { (($0.tasteRating ?? 0) + ($0.chaosRating ?? 0)) / 2 }, color: .warning, categories: [.taste, .chaos], unlockPrompt: "Find a drink that tastes good and causes narrative problems.", criteria: "Taste 4+, Chaos 4+"),
            SillyHighlight(title: "Pretty Privilege", systemImage: "wand.and.stars", can: prettyPrivilege, value: prettyPrivilege?.canDesignRating, color: .editionTag, categories: [.design, .betrayal], unlockPrompt: "Rate a gorgeous drink that does not fully deserve its confidence.", criteria: "Can Design 4+, Taste 3 or lower"),
            SillyHighlight(title: "Stockholm Syndrome Can", systemImage: "heart.slash.fill", can: stockholmSyndromeCan, value: stockholmSyndromeCan?.emotionalAttachmentRating, color: .flavourRating, categories: [.attachment, .betrayal], unlockPrompt: "Find a drink you do not like but somehow love.", criteria: "Taste 2 or lower, Emotional Attachment 4+"),
            SillyHighlight(title: "The Safe Choice", systemImage: "shield.fill", can: theSafeChoice, value: theSafeChoice.flatMap { sillyAverage(for: $0) }, color: .success, categories: [.chaos], unlockPrompt: "Find a reliable little guy.", criteria: "Would Buy Again, Chaos 2 or lower"),
            SillyHighlight(title: "Can Crimes", systemImage: "exclamationmark.triangle.fill", can: canCrimes, value: canCrimes?.canDesignRating, color: .danger, categories: [.design, .betrayal], unlockPrompt: "Rate a drink with a visually criminal can.", criteria: "Lowest Can Design rating among drank drinks"),
            SillyHighlight(title: "Main Character Juice", systemImage: "crown.fill", can: mainCharacterJuice, value: mainCharacterJuice?.emotionalAttachmentRating, color: .rating, categories: [.attachment], unlockPrompt: "Find a drink with protagonist energy.", criteria: "Emotional Attachment 4+, Would Buy Again"),
            SillyHighlight(title: "The Beige Threat", systemImage: "minus.circle.fill", can: beigeThreat, value: beigeThreat.flatMap { sillyAverage(for: $0) }, color: .secondaryText, categories: [.taste, .chaos, .design, .attachment], unlockPrompt: "Rate a drink that is aggressively fine.", criteria: "Silly average closest to 3.0"),
            SillyHighlight(title: "Collector's Curse", systemImage: "key.fill", can: collectorsCurse, value: collectorsCurse?.tasteRating, color: .flavourTag, categories: [.taste, .betrayal], unlockPrompt: "Find a rare drink that unfortunately tastes like regret.", criteria: "Edition tag, Taste 2 or lower"),
            SillyHighlight(title: "Shelf Royalty", systemImage: "trophy.fill", can: shelfRoyalty, value: shelfRoyalty?.canDesignRating, color: .accent, categories: [.design], unlockPrompt: "Find a drink that belongs on display.", criteria: "Can Design 4+, Edition tag"),
            SillyHighlight(title: "Goblin Tax", systemImage: "sterlingsign.circle.fill", can: goblinTax, value: goblinTax.flatMap { sillyAverage(for: $0) }, color: .flavourRating, categories: [.betrayal], unlockPrompt: "Log a pricey disappointment.", criteria: "Silly average 2.5 or lower, highest logged price")
        ]
    }

    var selectedSillyHighlight: SillyHighlight? {
        guard let selectedSillyHighlightID else { return nil }
        return visibleSillyHighlights.first { $0.id == selectedSillyHighlightID }
    }

    var biggestBetrayal: Can? {
        sillyRatedCans
            .filter { ($0.tasteRating ?? 0) >= 4 && $0.buyAgain == .no }
            .sorted { ($0.tasteRating ?? 0) > ($1.tasteRating ?? 0) }
            .first
    }

    var certifiedBanger: Can? {
        topSillyAverageRows.first { $0.score >= 4.5 }?.can
    }

    var evidenceBag: Can? {
        sillyRatedCans
            .compactMap { can in sillyAverage(for: can).map { SillyDrinkScore(can: can, score: $0) } }
            .filter { $0.score <= 2 }
            .sorted { $0.score < $1.score }
            .first?.can
    }

    var deliciousMenace: Can? {
        sillyRatedCans
            .filter { ($0.tasteRating ?? 0) >= 4 && ($0.chaosRating ?? 0) >= 4 }
            .max { (($0.tasteRating ?? 0) + ($0.chaosRating ?? 0)) < (($1.tasteRating ?? 0) + ($1.chaosRating ?? 0)) }
    }

    var prettyPrivilege: Can? {
        sillyRatedCans
            .filter { ($0.canDesignRating ?? 0) >= 4 && ($0.tasteRating ?? 5) <= 3 }
            .max { ($0.canDesignRating ?? 0) < ($1.canDesignRating ?? 0) }
    }

    var stockholmSyndromeCan: Can? {
        sillyRatedCans
            .filter { ($0.tasteRating ?? 5) <= 2 && ($0.emotionalAttachmentRating ?? 0) >= 4 }
            .max { ($0.emotionalAttachmentRating ?? 0) < ($1.emotionalAttachmentRating ?? 0) }
    }

    var theSafeChoice: Can? {
        sillyRatedCans
            .filter { $0.buyAgain == .yes && ($0.chaosRating ?? 0) <= 2 }
            .sorted(by: Can.topRatedPrecedes)
            .first
    }

    var canCrimes: Can? {
        sillyRatedCans
            .filter { $0.canDesignRating != nil }
            .min { ($0.canDesignRating ?? 5) < ($1.canDesignRating ?? 5) }
    }

    var mainCharacterJuice: Can? {
        sillyRatedCans
            .filter { ($0.emotionalAttachmentRating ?? 0) >= 4 && $0.buyAgain == .yes }
            .max { ($0.emotionalAttachmentRating ?? 0) < ($1.emotionalAttachmentRating ?? 0) }
    }

    var beigeThreat: Can? {
        sillyRatedCans
            .compactMap { can -> (Can, Double)? in sillyAverage(for: can).map { (can, $0) } }
            .min { abs($0.1 - 3.0) < abs($1.1 - 3.0) }
            .map { $0.0 }
    }

    var collectorsCurse: Can? {
        sillyRatedCans
            .filter { !$0.editionTags.isEmpty && $0.tasteRating != nil && ($0.tasteRating ?? 5) <= 2 }
            .min { ($0.tasteRating ?? 5) < ($1.tasteRating ?? 5) }
    }

    var shelfRoyalty: Can? {
        sillyRatedCans
            .filter { ($0.canDesignRating ?? 0) >= 4 && !$0.editionTags.isEmpty }
            .max { ($0.canDesignRating ?? 0) < ($1.canDesignRating ?? 0) }
    }

    var goblinTax: Can? {
        sillyRatedCans
            .filter {
                let ratings = $0.vibeRatings
                guard !ratings.isEmpty else { return false }
                return ratings.reduce(0, +) / Double(ratings.count) <= 2.5
            }
            .max { $0.estimatedPrice < $1.estimatedPrice }
    }

    func highestCan(for keyPath: KeyPath<Can, Double?>) -> Can? {
        sillyRatedCans.max { ($0[keyPath: keyPath] ?? 0) < ($1[keyPath: keyPath] ?? 0) }
    }

    func topSillyRows(for keyPath: KeyPath<Can, Double?>) -> [SillyDrinkScore] {
        sillyRatedCans
            .compactMap { can in can[keyPath: keyPath].map { SillyDrinkScore(can: can, score: $0) } }
            .sorted(by: sillyScoreSort)
            .prefix(5)
            .map { $0 }
    }

    func sillyAverage(for can: Can) -> Double? {
        sillyAverage(can.vibeRatings)
    }

    func sillyAverage(_ ratings: [Double]) -> Double? {
        guard !ratings.isEmpty else { return nil }
        return ratings.reduce(0, +) / Double(ratings.count)
    }

    func sillyKey(for can: Can) -> String {
        // Brand plus durable record identity cannot collide when equal names and dates are logged.
        "\(can.resolvedBrandID.rawValue)|\(can.backupID.uuidString.lowercased())"
    }

    func sillyScoreSort(_ lhs: SillyDrinkScore, _ rhs: SillyDrinkScore) -> Bool {
        if lhs.score == rhs.score {
            return lhs.can.name.localizedCaseInsensitiveCompare(rhs.can.name) == .orderedAscending
        }
        return lhs.score > rhs.score
    }

    func nearestScatterKey(
        at location: CGPoint,
        proxy: ChartProxy,
        geometry: GeometryProxy
    ) -> String? {
        guard let plotFrame = proxy.plotFrame else { return nil }
        let origin = geometry[plotFrame].origin
        let plotLocation = CGPoint(x: location.x - origin.x, y: location.y - origin.y)
        let plotSize = proxy.plotSize
        guard plotLocation.x >= 0,
              plotLocation.y >= 0,
              plotLocation.x <= plotSize.width,
              plotLocation.y <= plotSize.height,
              let values: (Double, Double) = proxy.value(at: plotLocation, as: (Double, Double).self) else {
            return nil
        }
        return sillyScatterRows.min {
            let lhsDistance = pow($0.taste - values.0, 2) + pow($0.chaos - values.1, 2)
            let rhsDistance = pow($1.taste - values.0, 2) + pow($1.chaos - values.1, 2)
            return lhsDistance < rhsDistance
        }?.id
    }
}
