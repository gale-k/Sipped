import SwiftUI
import SwiftData
import Charts

extension StatsView {
    // Derived analytics are isolated from the view tree so SwiftUI body type-checking stays smaller.
    var statsDataSignature: Int {
        var hasher = Hasher()
        // Scope is a first-class cache dimension even when two scopes currently resolve to the
        // same records. This prevents a later enablement change from reusing the wrong snapshot.
        hasher.combine(brandScope)
        // Brand names are embedded in combined-scope labels, so a Settings rename must publish a
        // fresh derived snapshot even when the underlying cans and tags did not change.
        hasher.combine(brandStatisticsPreferencesRevision)
        hasher.combine(wishlistFeaturesEnabled)
        for can in cans {
            hasher.combine(String(describing: can.persistentModelID))
            hasher.combine(can.backupID)
            hasher.combine(can.brandIDRaw)
            hasher.combine(can.catalogueDrinkIDRaw)
            hasher.combine(can.name)
            hasher.combine(can.status.rawValue)
            hasher.combine(can.rating)
            hasher.combine(can.buyAgain?.rawValue)
            // Silly Stats is rendered from these live fields, so editing any one of them must
            // invalidate the shared Stats signature even when the main rating is unchanged.
            hasher.combine(can.tasteRating)
            hasher.combine(can.canDesignRating)
            hasher.combine(can.chaosRating)
            hasher.combine(can.emotionalAttachmentRating)
            hasher.combine(can.isFavourite)
            hasher.combine(can.dateAdded)
            hasher.combine(can.dateBought)
            hasher.combine(can.dateDrank)
            hasher.combine(can.displayMoodTags)
            hasher.combine(can.displayOccasionTags)
            hasher.combine(can.customPrice)
            hasher.combine(can.customCaffeineMilligrams)
            hasher.combine(can.customTaurineMilligrams)
            hasher.combine(can.customSugarGrams)
            // Nutrition totals are scaled by the effective can size, so size-only edits must
            // invalidate the cached Stats snapshot too.
            hasher.combine(can.size?.rawValue)
            hasher.combine(can.customSizeMilliliters)
            // Relationship order has no analytical meaning. An order-independent fold avoids
            // allocating and sorting three temporary arrays whenever Stats reevaluates its cache.
            hasher.combine(unorderedTagSignature(can.flavourTags))
            hasher.combine(unorderedTagSignature(can.editionTags))
            hasher.combine(unorderedTagSignature(can.specialTags))
        }
        for tag in tags {
            hasher.combine(String(describing: tag.persistentModelID))
            hasher.combine(tag.name)
            hasher.combine(tag.kind.rawValue)
            hasher.combine(tag.brandIDRaw)
            hasher.combine(tag.completionTotal)
            hasher.combine(tag.caffeineMilligrams)
            hasher.combine(tag.taurineMilligrams)
            hasher.combine(tag.sugarGrams)
        }
        hasher.combine(selectedStatus?.rawValue)
        hasher.combine(selectedEditionName)
        hasher.combine(selectedSpecialName)
        hasher.combine(selectedFlavourName)
        return hasher.finalize()
    }

    private func unorderedTagSignature(_ tags: [Tag]) -> Int {
        // XOR makes the fold independent of SwiftData relationship ordering; the count prevents
        // an even number of identical hashes from looking the same as an empty relationship.
        tags.reduce(tags.count) { signature, tag in
            signature ^ tag.persistentModelID.hashValue
        }
    }

    func updateDerivedStats(signature: Int) {
        // Store the already-computed signature before publishing the matching snapshot. Render-time
        // getters can then validate the cache in O(1) rather than rebuilding this hash repeatedly.
        activeStatsSignature = signature
        derivedStats.update(
            cans: cans,
            tags: tags,
            scope: brandScope,
            preferences: brandPreferencesController.document,
            selectedStatus: selectedStatus,
            selectedEditionName: selectedEditionName,
            selectedSpecialName: selectedSpecialName,
            selectedFlavourName: selectedFlavourName,
            allTagSelection: Self.allTagSelection,
            signature: signature
        )
    }

    var filteredCans: [Can] {
        if let snapshot = derivedStats.snapshot, snapshot.signature == activeStatsSignature {
            return snapshot.filteredCans
        }
        return cans.filter { can in
            if let selectedStatus, can.status != selectedStatus { return false }
            if selectedFlavourName != Self.allTagSelection,
               !can.flavourTags.contains(where: {
                   statsCategoryLabel($0.name, can: can) == selectedFlavourName
               }) {
                return false
            }
            if selectedEditionName != Self.allTagSelection,
               !can.editionTags.contains(where: {
                   statsCategoryLabel($0.name, can: can) == selectedEditionName
               }) {
                return false
            }
            if selectedSpecialName != Self.allTagSelection,
               !can.specialTags.contains(where: { $0.name == selectedSpecialName }) {
                return false
            }
            return true
        }
    }

    var isShowingAllStats: Bool {
        // The collection-total footer is meaningful only when no Stats filter narrows
        // the dataset, so keep that condition in one named derived property.
        selectedStatus == nil
            && selectedEditionName == Self.allTagSelection
            && selectedSpecialName == Self.allTagSelection
            && selectedFlavourName == Self.allTagSelection
    }

    var flavourNames: [String] {
        if let snapshot = derivedStats.snapshot, snapshot.signature == activeStatsSignature { return snapshot.flavourNames }
        return tagNames(for: .flavour)
    }

    var editionNames: [String] {
        if let snapshot = derivedStats.snapshot, snapshot.signature == activeStatsSignature { return snapshot.editionNames }
        return tagNames(for: .edition)
    }

    var specialNames: [String] {
        if let snapshot = derivedStats.snapshot, snapshot.signature == activeStatsSignature { return snapshot.specialNames }
        return tagNames(for: .special)
    }

    var currentStatsSnapshot: StatsSnapshot? {
        guard let snapshot = derivedStats.snapshot, snapshot.signature == activeStatsSignature else { return nil }
        return snapshot
    }

    var drankCount: Int { currentStatsSnapshot?.drankCount ?? filteredCans.filter { $0.status == .drank }.count }
    var boughtCount: Int { currentStatsSnapshot?.boughtCount ?? filteredCans.filter { $0.status == .bought }.count }
    var wishlistCount: Int { currentStatsSnapshot?.wishlistCount ?? filteredCans.filter { $0.status == .wishlist }.count }
    var flavourTagCount: Int { currentStatsSnapshot?.flavourTagCount ?? Set(filteredCans.flatMap { $0.flavourTags.map(\.persistentModelID) }).count }
    var editionTagCount: Int { currentStatsSnapshot?.editionTagCount ?? Set(filteredCans.flatMap { $0.editionTags.map(\.persistentModelID) }).count }
    var specialTagCount: Int { currentStatsSnapshot?.specialTagCount ?? Set(filteredCans.flatMap { $0.specialTags.map(\.persistentModelID) }).count }
    var totalCaffeineMilligrams: Int {
        if let value = currentStatsSnapshot?.totalCaffeineMilligrams { return value }
        return filteredCans.filter { $0.status == .drank }
            .map { BrandStatisticsRecordSnapshot(can: $0) }
            .compactMap(\.caffeineMilligrams).reduce(0, +)
    }

    var totalTaurineMilligrams: Int {
        if let value = currentStatsSnapshot?.totalTaurineMilligrams { return value }
        return filteredCans.filter { $0.status == .drank }
            .map { BrandStatisticsRecordSnapshot(can: $0) }
            .compactMap(\.taurineMilligrams).reduce(0, +)
    }
    var totalSugarGrams: Int {
        if let value = currentStatsSnapshot?.totalSugarGrams { return value }
        return filteredCans.filter { $0.status == .drank }
            .map { BrandStatisticsRecordSnapshot(can: $0) }
            .compactMap(\.sugarGrams).reduce(0, +)
    }
    var nutritionAndSpendStats: [MeasurementStatItem] {
        [
            MeasurementStatItem(
                label: "Caffeine Consumed",
                systemImage: "bolt.fill",
                value: formattedMilligrams(totalCaffeineMilligrams),
                color: .danger
            ),
            MeasurementStatItem(
                label: "Taurine Consumed",
                systemImage: "drop.fill",
                value: formattedMilligrams(totalTaurineMilligrams),
                color: .flavourTag
            ),
            MeasurementStatItem(
                label: "Sugar Consumed",
                systemImage: "cube.fill",
                value: formattedGrams(totalSugarGrams),
                color: .rating
            ),
            MeasurementStatItem(
                label: "Spent",
                systemImage: "sterlingsign.circle.fill",
                value: String(format: "£%.2f", totalEstimatedSpend),
                color: .flavourRating
            )
        ]
    }
    var statusBreakdown: [StatusBucket] {
        if let value = currentStatsSnapshot?.statusBreakdown {
            return value.filter {
                WishlistFeatureVisibility.presents(
                    status: $0.status,
                    isEnabled: wishlistFeaturesEnabled
                )
            }
        }
        return WishlistFeatureVisibility.statuses(isEnabled: wishlistFeaturesEnabled).map { status in
            StatusBucket(status: status, count: filteredCans.filter { $0.status == status }.count)
        }
    }

    var flavourBreakdown: [CategoryBucket] {
        if let value = currentStatsSnapshot?.flavourBreakdown { return value }
        return Array(bucket(by: \.flavourTags).prefix(5))
    }

    var flavourTagCloudSourceCans: [Can] {
        // The cloud should stay comparative after a chip is tapped, so it mirrors the other
        // high-level filters but intentionally ignores the currently selected flavour.
        cans.filter { can in
            if let selectedStatus, can.status != selectedStatus { return false }
            if selectedEditionName != Self.allTagSelection,
               !can.editionTags.contains(where: {
                   statsCategoryLabel($0.name, can: can) == selectedEditionName
               }) {
                return false
            }
            if selectedSpecialName != Self.allTagSelection,
               !can.specialTags.contains(where: { $0.name == selectedSpecialName }) {
                return false
            }
            return true
        }
    }

    var flavourTagCloudItems: [FlavourTagCloudItem] {
        FlavourTagCloudCalculator.items(for: selectedFlavourTagCloudMode, cans: flavourTagCloudSourceCans)
    }

    var selectedFlavourTagCloudItem: FlavourTagCloudItem? {
        guard selectedFlavourName != Self.allTagSelection else { return nil }
        return flavourTagCloudItems.first { $0.name == selectedFlavourName }
    }

    var selectedFlavourTagCloudMatches: [Can] {
        guard selectedFlavourName != Self.allTagSelection else { return [] }

        if let item = selectedFlavourTagCloudItem {
            return FlavourTagCloudCalculator.matchingCans(for: item, in: flavourTagCloudSourceCans)
        }

        // If the flavour is selected from somewhere outside the cloud, fall back to the same source
        // filter the cloud itself uses so the menu still shows a consistent set of monsters.
        return flavourTagCloudSourceCans
            .filter { can in can.flavourTags.contains { $0.name == selectedFlavourName } }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var selectedFlavourTagCloudDisplayStyle: Binding<FlavourTagCloudDisplayStyle> {
        Binding(
            get: { FlavourTagCloudDisplayStyle(rawValue: flavourTagCloudDisplayStyleRaw) ?? .wordCloud },
            set: { flavourTagCloudDisplayStyleRaw = $0.rawValue }
        )
    }

    var editionRatingBreakdown: [AverageRatingBucket] {
        if let value = currentStatsSnapshot?.editionRatingBreakdown { return value }
        return averageRatingBuckets(by: \.editionTags, color: .editionTag)
    }

    var flavourRatingBreakdown: [AverageRatingBucket] {
        if let value = currentStatsSnapshot?.flavourRatingBreakdown { return value }
        return Array(averageRatingBuckets(by: \.flavourTags, color: .flavourTag).prefix(5))
    }

    var topEditionRating: AverageRatingBucket? {
        editionRatingBreakdown.first
    }

    var topFlavourRating: AverageRatingBucket? {
        flavourRatingBreakdown.first
    }

    var drankCansForStats: [Can] {
        if let value = currentStatsSnapshot?.drankCansForStats { return value }
        return filteredCans.filter { $0.status == .drank }
    }

    var totalEstimatedSpend: Double {
        if let value = currentStatsSnapshot?.totalEstimatedSpend { return value }
        return filteredCans
            .filter { $0.status != .wishlist }
            .map { BrandStatisticsRecordSnapshot(can: $0) }
            .compactMap(\.price)
            .reduce(0, +)
    }

    var growthTimeline: [GrowthPoint] {
        if let value = currentStatsSnapshot?.growthTimeline { return value }
        let sorted = filteredCans
            .filter { $0.status == .bought || $0.status == .drank }
            .sorted { $0.dateAdded < $1.dateAdded }
        let points = sorted.enumerated().map { idx, can in
            GrowthPoint(id: "bought-\(idx)", date: can.dateAdded, count: idx + 1)
        }
        return timelineWithBaseline(points, prefix: "bought")
    }

    var drankGrowthTimeline: [GrowthPoint] {
        if let value = currentStatsSnapshot?.drankGrowthTimeline { return value }
        let sorted = filteredCans
            .filter { $0.status == .drank }
            .compactMap { can -> (Can, Date)? in
                guard let date = can.dateDrank else { return nil }
                return (can, date)
            }
            .sorted { $0.1 < $1.1 }
        let points = sorted.enumerated().map { idx, pair in
            GrowthPoint(id: "drank-\(idx)", date: pair.1, count: idx + 1)
        }
        return timelineWithBaseline(points, prefix: "drank")
    }

    var showDrankLine: Bool { !drankGrowthTimeline.isEmpty }
    var showBoughtLine: Bool { !growthTimeline.isEmpty }

    var ratingHistogram: [RatingBucket] {
        if let value = currentStatsSnapshot?.ratingHistogram { return value }

        let rated = drankCansForStats.filter { $0.rating > 0 }
        return stride(from: 0.5, through: 5.0, by: 0.5).map { r in
            RatingBucket(rating: r, count: rated.filter { $0.rating == r }.count)
        }
    }

    var sillyRatingComparison: [DualRatingBucket] {
        let cans = sillyRatedCans
        return Self.ratingBreakdownValues.flatMap { r -> [DualRatingBucket] in
            let label = String(format: "%.1f★", r)
            let normalCount = cans.filter { $0.rating == r }.count
            let sillyCount = cans.compactMap { sillyAverage(for: $0) }
                .filter { round($0 * 2) / 2 == r }.count
            return [
                DualRatingBucket(rating: r, ratingLabel: label, series: "Rating", count: normalCount),
                DualRatingBucket(rating: r, ratingLabel: label, series: "Silly Avg", count: sillyCount)
            ]
        }
    }

    static let ratingBreakdownValues = Array(stride(from: 0.5, through: 5.0, by: 0.5))

    var selectedSillyRatingBreakdown: SillyRatingBreakdownDetails? {
        guard
            let selectedSillyRatingLabel,
            let rating = Self.ratingValue(from: selectedSillyRatingLabel)
        else { return nil }

        let mainRatings = sillyRatedCans
            .filter { $0.rating == rating }
            .map {
                SillyRatingDrinkValue(
                    can: $0,
                    value: $0.rating,
                    valueLabel: Self.formattedRating($0.rating),
                    displayName: statsDrinkDisplayName(for: $0)
                )
            }
            .sorted { $0.can.name.localizedCaseInsensitiveCompare($1.can.name) == .orderedAscending }

        let sillyAverages = sillyRatedCans
            .compactMap { can -> SillyRatingDrinkValue? in
                guard let average = sillyAverage(for: can), round(average * 2) / 2 == rating else { return nil }
                return SillyRatingDrinkValue(
                    can: can,
                    value: average,
                    valueLabel: Self.formattedRating(average),
                    displayName: statsDrinkDisplayName(for: can)
                )
            }
            .sorted { $0.can.name.localizedCaseInsensitiveCompare($1.can.name) == .orderedAscending }

        guard !mainRatings.isEmpty || !sillyAverages.isEmpty else { return nil }
        return SillyRatingBreakdownDetails(
            ratingLabel: selectedSillyRatingLabel,
            mainRatings: mainRatings,
            sillyAverages: sillyAverages
        )
    }

    var timelineBoundaries: [TimelineBoundary] {
        let allDates = (growthTimeline + drankGrowthTimeline).map(\.date)
        guard let firstDate = allDates.min(),
              let lastDate = allDates.max() else { return [] }
        let calendar = Calendar.current
        var boundaries: [TimelineBoundary] = []
        var comps = calendar.dateComponents([.year, .month], from: firstDate)
        comps.day = 1
        comps.month = (comps.month ?? 1) + 1
        var current = calendar.date(from: comps) ?? firstDate
        while current <= lastDate {
            let month = calendar.component(.month, from: current)
            let year = calendar.component(.year, from: current)
            let isYear = month == 1
            let label = isYear ? "\(year)" : current.formatted(.dateTime.month(.abbreviated))
            boundaries.append(TimelineBoundary(date: current, label: label, isYear: isYear))
            current = calendar.date(byAdding: .month, value: 1, to: current) ?? current
        }
        return boundaries
    }

    var selectedTimelineSummary: TimelineSelection? {
        guard let selectedGrowthDate else { return nil }
        guard let point = (growthTimeline + drankGrowthTimeline).min(by: {
            abs($0.date.timeIntervalSince(selectedGrowthDate)) < abs($1.date.timeIntervalSince(selectedGrowthDate))
        }) else { return nil }
        return TimelineSelection(
            date: point.date,
            boughtCount: growthTimeline.last { $0.date <= point.date }?.count ?? 0,
            drankCount: drankGrowthTimeline.last { $0.date <= point.date }?.count ?? 0
        )
    }

    var timelineBaselineDate: Date? {
        let boughtFirst = filteredCans
            .filter { $0.status == .bought || $0.status == .drank }
            .map(\.dateAdded)
            .min()
        let drankFirst = filteredCans
            .filter { $0.status == .drank }
            .compactMap(\.dateDrank)
            .min()

        return [boughtFirst, drankFirst].compactMap { $0 }.min()
    }

    func timelineWithBaseline(_ points: [GrowthPoint], prefix: String) -> [GrowthPoint] {
        guard let baseline = timelineBaselineDate else { return points }
        if let first = points.first, first.date <= baseline, first.count == 0 {
            return points
        }
        return [GrowthPoint(id: "\(prefix)-baseline", date: baseline, count: 0)] + points
    }

    func bucket(by keyPath: KeyPath<Can, [Tag]>) -> [CategoryBucket] {
        var counts: [String: Int] = [:]

        for can in filteredCans {
            let tags = can[keyPath: keyPath]
            if tags.isEmpty {
                counts[statsCategoryLabel("Unspecified", can: can), default: 0] += 1
            } else {
                for tag in tags {
                    counts[statsCategoryLabel(tag.name, can: can), default: 0] += 1
                }
            }
        }

        return counts.map { CategoryBucket(category: $0.key, count: $0.value) }
            .sorted {
                if $0.count == $1.count {
                    return $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending
                }
                return $0.count > $1.count
            }
    }

    func averageRatingBuckets(
        by keyPath: KeyPath<Can, [Tag]>,
        color: SippedThemeColor.Role
    ) -> [AverageRatingBucket] {
        var ratingsByTag: [String: [Double]] = [:]

        for can in filteredCans where can.status == .drank && can.rating > 0 {
            for tag in can[keyPath: keyPath] {
                ratingsByTag[statsCategoryLabel(tag.name, can: can), default: []].append(can.rating)
            }
        }

        return ratingsByTag.compactMap { name, ratings in
            guard !ratings.isEmpty else { return nil }
            let average = ratings.reduce(0, +) / Double(ratings.count)
            return AverageRatingBucket(category: name, average: average, count: ratings.count, color: color)
        }
        .sorted {
            if $0.average == $1.average {
                if $0.count == $1.count {
                    return $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending
                }
                return $0.count > $1.count
            }
            return $0.average > $1.average
        }
    }

    func tagNames(for kind: TagKind) -> [String] {
        Set(tags.filter { $0.kind == kind }.map { statsTagDisplayName($0) })
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func drinks(in category: String, by keyPath: KeyPath<Can, [Tag]>) -> [Can] {
        filteredCans
            .filter { can in
                let tags = can[keyPath: keyPath]
                if statsCategoryLabel("Unspecified", can: can) == category {
                    return tags.isEmpty
                }
                return tags.contains { statsCategoryLabel($0.name, can: can) == category }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func selectFlavourFromCloud(_ item: FlavourTagCloudItem) {
        // The stats screen already owns a flavour filter, so cloud taps reuse that shared state.
        // Tapping the selected chip again clears the filter and returns the stats page to all flavours.
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            selectedFlavourName = selectedFlavourName == item.name ? Self.allTagSelection : item.name
        }
    }

    var snappedRatingSelection: Double? {
        guard let v = selectedRatingValue else { return nil }
        let snapped = round(v * 2) / 2
        return ratingHistogram.contains { $0.rating == snapped && $0.count > 0 } ? snapped : nil
    }

    func cans(ratedAt rating: Double) -> [Can] {
        return drankCansForStats
            .filter { $0.rating == rating }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func sillyRatingBreakdownOpacity(for bucket: DualRatingBucket) -> Double {
        let baseOpacity = bucket.count == 0 ? 0.35 : 1.0
        guard let selectedSillyRatingLabel else { return baseOpacity }
        return selectedSillyRatingLabel == bucket.ratingLabel ? baseOpacity : 0.22
    }

    func updateSelectedSillyRatingLabel(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        guard let plotFrame = proxy.plotFrame else {
            selectedSillyRatingLabel = nil
            return
        }

        let frame = geometry[plotFrame]
        guard frame.contains(location) else {
            selectedSillyRatingLabel = nil
            return
        }

        let bucketWidth = frame.width / CGFloat(Self.ratingBreakdownValues.count)
        guard bucketWidth > 0 else {
            selectedSillyRatingLabel = nil
            return
        }

        let bucketIndex = min(
            max(Int((location.x - frame.minX) / bucketWidth), 0),
            Self.ratingBreakdownValues.count - 1
        )
        let rating = Self.ratingBreakdownValues[bucketIndex]
        let label = String(format: "%.1f★", rating)

        guard sillyRatingComparison.contains(where: { $0.ratingLabel == label && $0.count > 0 }) else {
            selectedSillyRatingLabel = nil
            return
        }
        selectedSillyRatingLabel = label
    }

    static func ratingValue(from label: String) -> Double? {
        Double(label.replacingOccurrences(of: "★", with: ""))
    }

    static func formattedRating(_ rating: Double) -> String {
        let rounded = (rating * 100).rounded() / 100
        return rounded.formatted(.number.precision(.fractionLength(rounded.truncatingRemainder(dividingBy: 1) == 0 ? 1 : 2)))
    }

    func ratedDrinks(in category: String, by keyPath: KeyPath<Can, [Tag]>) -> [Can] {
        filteredCans
            .filter { can in
                can.status == .drank
                    && can.rating > 0
                    && can[keyPath: keyPath].contains {
                        statsCategoryLabel($0.name, can: can) == category
                    }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func formattedMilligrams(_ milligrams: Int) -> String {
        if milligrams >= 1000 {
            let grams = Double(milligrams) / 1000.0
            return grams == floor(grams) ? "\(Int(grams))g" : String(format: "%.1fg", grams)
        }
        return "\(milligrams)mg"
    }

    func formattedGrams(_ grams: Int) -> String {
        if grams >= 1000 {
            let kilograms = Double(grams) / 1000.0
            return kilograms == floor(kilograms) ? "\(Int(kilograms))kg" : String(format: "%.1fkg", kilograms)
        }
        return "\(grams)g"
    }

    var editionCompletionRows: [EditionCompletionRow] {
        if let value = currentStatsSnapshot?.editionCompletionRows { return value }
        return editionNames.map { editionName in
            let tag = tags.first { $0.name == editionName && $0.kind == .edition }
            let cansInEdition = cans.filter { $0.editionTags.contains { $0.name == editionName } }
            let tried = cansInEdition.filter { $0.status == (selectedStatus ?? .drank) }.count
            let total: Int
            if let custom = tag?.completionTotal {
                total = max(custom, tried)
            } else {
                total = max(cansInEdition.count, tried, 1)
            }
            return EditionCompletionRow(name: editionName, tried: tried, total: total)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func heatmapColor(for count: Int) -> SippedThemeColor {
        // Each theme gets its own calendar accent so the heatmap stays legible on similarly tinted backgrounds.
        guard count > 0 else { return SippedThemeColor.elevatedCard.opacity(0.92) }
        return SippedThemeColor.calendarHeatmap.opacity(min(0.30 + (Double(count) * 0.18), 1.0))
    }

    func monthAxisLabel(for date: Date?, previous: Date?) -> String {
        guard let date else { return "" }
        let calendar = Calendar.current
        if let previous,
           calendar.component(.month, from: previous) == calendar.component(.month, from: date) {
            return ""
        }
        return date.formatted(.dateTime.month(.narrow))
    }

    func comparisonCan(for id: PersistentIdentifier?) -> Can? {
        guard let id else { return nil }
        return cans.first { $0.persistentModelID == id }
    }

    func comparisonPicker(title: String, selection: Binding<PersistentIdentifier?>) -> some View {
        Picker(title, selection: selection) {
            Text(title).tag(PersistentIdentifier?.none)
            ForEach(cans.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { can in
                Text(statsDrinkDisplayName(for: can)).tag(Optional(can.persistentModelID))
            }
        }
        .pickerStyle(.menu)
        // Stable identifiers let UI coverage pick both comparison sides without depending on the
        // currently selected drink name that SwiftUI presents as the menu button's visible value.
        .accessibilityIdentifier(
            title == "Drink A" ? "stats.head-to-head.picker-a" : "stats.head-to-head.picker-b"
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func statsDrinkDisplayName(for can: Can) -> String {
        guard brandScope.brandID == nil else { return can.name }
        // Combined scopes keep equal product names distinct without relying on a chart colour.
        let brandName = BrandScopePresentation.displayName(
            for: .brand(can.resolvedBrandID),
            preferences: brandPreferencesController.document
        )
        return "\(can.name) · \(brandName)"
    }

    func statsCategoryLabel(_ name: String, can: Can) -> String {
        guard brandScope.brandID == nil else { return name }
        let brandName = BrandScopePresentation.displayName(
            for: .brand(can.resolvedBrandID),
            preferences: brandPreferencesController.document
        )
        return "\(brandName) · \(name)"
    }

    func statsTagDisplayName(_ tag: Tag) -> String {
        guard tag.kind != .special, brandScope.brandID == nil, let brandID = tag.resolvedBrandID else {
            return tag.name
        }
        let brandName = BrandScopePresentation.displayName(
            for: .brand(brandID),
            preferences: brandPreferencesController.document
        )
        return "\(brandName) · \(tag.name)"
    }

    func relevantDate(_ can: Can) -> Date {
        if can.status == .drank, let dateDrank = can.dateDrank { return dateDrank }
        return can.dateAdded
    }
}
