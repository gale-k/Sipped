import SwiftUI
import SwiftData
import Charts

extension StatsView {
    // One shared analytics value keeps the screen and its tests on the same eligibility rules.
    var sillyStatsAnalytics: SillyStatsAnalytics {
        SillyStatsAnalytics(cans: drankCansForStats)
    }

    var sillyRatedCans: [Can] {
        sillyStatsAnalytics.ratedCans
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
        sillyStatsAnalytics.topSillyAverageRows
    }

    var topCanDesignRows: [SillyDrinkScore] {
        sillyStatsAnalytics.topCanDesignRows
    }

    var ratingVsSillyAverageRows: [DrinkRatingComparison] {
        // Combined scopes need a saved brand label to distinguish equal product names in both the
        // live chart and its exported share image.
        sillyStatsAnalytics.ratingVsSillyAverageRows.map { row in
            DrinkRatingComparison(
                can: row.can,
                series: row.series,
                score: row.score,
                displayName: statsDrinkDisplayName(for: row.can)
            )
        }
    }

    var sillyScatterRows: [SillyScatterPoint] {
        sillyStatsAnalytics.scatterRows
    }

    var selectedSillyScatterPoint: SillyScatterPoint? {
        guard let selectedSillyScatterKey else { return nil }
        return sillyScatterRows.first { $0.id == selectedSillyScatterKey }
    }

    var sillyCategoryAverages: [SillyCategoryAverage] {
        sillyStatsAnalytics.categoryAverages(
            labelsBrands: brandScope.brandID == nil,
            preferences: brandPreferencesController.document
        )
    }

    var sillySelectedCan: Can? {
        if let selectedSillyDrinkKey,
           let selected = sillyRatedCans.first(where: { sillyKey(for: $0) == selectedSillyDrinkKey }) {
            return selected
        }
        return topSillyAverageRows.first?.can
    }

    var sillyHighlights: [SillyHighlight] {
        let analytics = sillyStatsAnalytics
        let winners = analytics.awardWinners
        let topSillyAverage = analytics.topSillyAverageRows.first

        // Award cards and share images carry the same scope-aware drink label as the charts.
        func highlight(
            _ title: String,
            _ systemImage: String,
            _ can: Can?,
            _ value: Double?,
            _ color: SippedThemeColor.Role,
            _ categories: [SillyHighlightCategory],
            _ unlockPrompt: String,
            _ criteria: String
        ) -> SillyHighlight {
            SillyHighlight(
                title: title,
                systemImage: systemImage,
                can: can,
                canDisplayName: can.map(statsDrinkDisplayName(for:)),
                value: value,
                color: color,
                categories: categories,
                unlockPrompt: unlockPrompt,
                criteria: criteria
            )
        }

        return [
            highlight(
                "Highest Taste", "mouth.fill", winners.highestTaste,
                winners.highestTaste?.tasteRating, .rating, [.taste],
                "Rate at least one drank drink for Taste.",
                "Highest Taste rating among drank drinks"
            ),
            highlight(
                "Best Can Design", "paintpalette.fill", winners.highestDesign,
                winners.highestDesign?.canDesignRating, .flavourTag, [.design],
                "Rate at least one drank drink for Can Design.",
                "Highest Can Design rating among drank drinks"
            ),
            highlight(
                "Highest Chaos", "sparkles", winners.highestChaos,
                winners.highestChaos?.chaosRating, .danger, [.chaos],
                "Give a drank drink a Chaos Level rating.",
                "Highest Chaos Level rating among drank drinks"
            ),
            highlight(
                "Most Attached", "heart.fill", winners.mostAttached,
                winners.mostAttached?.emotionalAttachmentRating, .warning, [.attachment],
                "Rate emotional attachment for a drank drink.",
                "Highest Emotional Attachment rating among drank drinks"
            ),
            highlight(
                "Highest Silly Avg", "star.circle.fill", topSillyAverage?.can,
                topSillyAverage?.score, .accent, [.taste, .chaos, .design, .attachment],
                "Add one or more vibe ratings to a drank drink.",
                "Highest average across all vibe ratings"
            ),
            highlight(
                "Biggest Betrayal", "hand.thumbsdown.fill", winners.biggestBetrayal,
                winners.biggestBetrayal?.tasteRating, .editionTag, [.taste, .betrayal],
                "Find a drink with Taste 4+ and Wouldn't Buy Again.",
                "Taste 4+, Wouldn't Buy Again"
            ),
            highlight(
                "Certified Banger", "checkmark.seal.fill", winners.certifiedBanger,
                winners.certifiedBanger.flatMap(analytics.average(for:)), .success,
                [.taste, .chaos, .design, .attachment],
                "Get a drink to an average silly score of 4.5+.",
                "Silly average 4.5 or higher"
            ),
            highlight(
                "Evidence Bag", "archivebox.fill", winners.evidenceBag,
                winners.evidenceBag.flatMap(analytics.average(for:)), .secondaryText, [.betrayal],
                "Log a drink with an average silly score of 2.0 or lower.",
                "Silly average 2.0 or lower"
            ),
            highlight(
                "Delicious Menace", "flame.fill", winners.deliciousMenace,
                winners.deliciousMenace.map {
                    (($0.tasteRating ?? 0) + ($0.chaosRating ?? 0)) / 2
                },
                .warning, [.taste, .chaos],
                "Find a drink that tastes good and causes narrative problems.",
                "Taste 4+, Chaos 4+"
            ),
            highlight(
                "Pretty Privilege", "wand.and.stars", winners.prettyPrivilege,
                winners.prettyPrivilege?.canDesignRating, .editionTag, [.design, .betrayal],
                "Rate a gorgeous drink that does not fully deserve its confidence.",
                "Can Design 4+, Taste 3 or lower"
            ),
            highlight(
                "Stockholm Syndrome Can", "heart.slash.fill", winners.stockholmSyndromeCan,
                winners.stockholmSyndromeCan?.emotionalAttachmentRating, .flavourRating,
                [.attachment, .betrayal],
                "Find a drink you do not like but somehow love.",
                "Taste 2 or lower, Emotional Attachment 4+"
            ),
            highlight(
                "The Safe Choice", "shield.fill", winners.safeChoice,
                winners.safeChoice.flatMap(analytics.average(for:)), .success, [.chaos],
                "Find a reliable little guy.",
                "Would Buy Again, Chaos 2 or lower"
            ),
            highlight(
                "Can Crimes", "exclamationmark.triangle.fill", winners.canCrimes,
                winners.canCrimes?.canDesignRating, .danger, [.design, .betrayal],
                "Rate a drink with a visually criminal can.",
                "Lowest Can Design rating among drank drinks"
            ),
            highlight(
                "Main Character Juice", "crown.fill", winners.mainCharacterJuice,
                winners.mainCharacterJuice?.emotionalAttachmentRating, .rating, [.attachment],
                "Find a drink with protagonist energy.",
                "Emotional Attachment 4+, Would Buy Again"
            ),
            highlight(
                "The Beige Threat", "minus.circle.fill", winners.beigeThreat,
                winners.beigeThreat.flatMap(analytics.average(for:)), .secondaryText,
                [.taste, .chaos, .design, .attachment],
                "Rate a drink that is aggressively fine.",
                "Silly average closest to 3.0"
            ),
            highlight(
                "Collector's Curse", "key.fill", winners.collectorsCurse,
                winners.collectorsCurse?.tasteRating, .flavourTag, [.taste, .betrayal],
                "Find a rare drink that unfortunately tastes like regret.",
                "Edition tag, Taste 2 or lower"
            ),
            highlight(
                "Shelf Royalty", "trophy.fill", winners.shelfRoyalty,
                winners.shelfRoyalty?.canDesignRating, .accent, [.design],
                "Find a drink that belongs on display.",
                "Can Design 4+, Edition tag"
            ),
            highlight(
                "Goblin Tax", "sterlingsign.circle.fill", winners.goblinTax,
                winners.goblinTax.flatMap(analytics.average(for:)), .flavourRating, [.betrayal],
                "Log a pricey disappointment.",
                "Silly average 2.5 or lower, highest logged price"
            )
        ]
    }

    var selectedSillyHighlight: SillyHighlight? {
        guard let selectedSillyHighlightID else { return nil }
        return visibleSillyHighlights.first { $0.id == selectedSillyHighlightID }
    }

    func sillyAverage(for can: Can) -> Double? {
        sillyStatsAnalytics.average(for: can)
    }

    func sillyAverage(_ ratings: [Double]) -> Double? {
        sillyStatsAnalytics.average(ratings)
    }

    func sillyKey(for can: Can) -> PersistentIdentifier {
        // Store identity remains unique even when migrated records share a brand and backup UUID.
        can.persistentModelID
    }

    func nearestScatterKey(
        at location: CGPoint,
        proxy: ChartProxy,
        geometry: GeometryProxy
    ) -> PersistentIdentifier? {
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
