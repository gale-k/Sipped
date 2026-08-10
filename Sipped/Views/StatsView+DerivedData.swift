import SwiftUI
import SwiftData
import Charts

nonisolated struct StatsAnalysisTaskIdentity: Hashable {
    let request: StatsAnalysisRequest
}

extension StatsView {
    // The request performs one scalar membership pass and incorporates the store's per-brand
    // Observation counters. It never walks a Can relationship during SwiftUI view evaluation.
    func statsAnalysisRequest(cans scopedCans: [Can], tags scopedTags: [Tag]) -> StatsAnalysisRequest {
        let sourceRevision = derivedStats.sourceRevision(cans: scopedCans, tags: scopedTags)
        let brandIDs = Set(sourceRevision.brands.map(\.brandID))
        var calendar = environmentCalendar
        calendar.timeZone = environmentTimeZone
        return StatsAnalysisRequest(
            scope: brandScope,
            sourceRevision: sourceRevision,
            preferencesRevision: statsPreferencesRevision(brandIDs: brandIDs),
            defaultsRevision: statsDefaultsRevision(brandIDs: brandIDs),
            // Calendar projections are cached with the analytical output. Day and zone therefore
            // participate explicitly so a next-day or travel re-entry cannot reuse stale weeks.
            calendar: calendar,
            calendarReferenceDay: calendar.startOfDay(for: .now),
            wishlistFeaturesEnabled: wishlistFeaturesEnabled,
            selectedStatus: selectedStatus,
            selectedEditionName: selectedEditionName,
            selectedSpecialName: selectedSpecialName,
            selectedFlavourName: selectedFlavourName
        )
    }

    func statsAnalysisTaskIdentity(cans: [Can], tags: [Tag]) -> StatsAnalysisTaskIdentity {
        StatsAnalysisTaskIdentity(request: statsAnalysisRequest(cans: cans, tags: tags))
    }

    // Legacy Brand Statistics cache APIs accept an integer revision. Hashing the already-bounded
    // request is O(1) with respect to relationships and remains stable for this process lifetime.
    var statsDataSignature: Int {
        (activeStatsRequest ?? currentStatsSnapshot?.request)?.hashValue
            ?? statsAnalysisRequest(cans: cans, tags: tags).hashValue
    }

    private func statsPreferencesRevision(brandIDs: Set<BrandID>) -> Int {
        var hasher = Hasher()
        hasher.combine(brandScope)
        for brandID in brandIDs.sorted(by: { $0.rawValue < $1.rawValue }) {
            hasher.combine(brandID)
            // Only configured copy used by this scope participates; a theme or unrelated brand
            // preference therefore cannot rebuild an individual brand's analytics.
            hasher.combine(brandPreferencesController.document.displayName(for: brandID))
        }
        return hasher.finalize()
    }

    private func statsDefaultsRevision(brandIDs: Set<BrandID>) -> Int {
        var hasher = Hasher()
        for brandID in brandIDs.sorted(by: { $0.rawValue < $1.rawValue }) {
            let values = BrandDefaultsStore.values(for: brandID)
            hasher.combine(brandID)
            hasher.combine(values.estimatedPrice)
            hasher.combine(values.sizeRaw)
        }
        // Reading the complete document wakes this view when any default changes, but only the
        // effective values above enter the request. An unrelated brand's edit therefore does not
        // invalidate this scope. Legacy Monster defaults participate only when Monster is scoped.
        _ = brandDefaultsData.count
        if brandIDs.contains(.monsterEnergy) {
            hasher.combine(legacyDefaultEstimatedPrice)
            hasher.combine(legacyDefaultSizeRaw)
        }
        return hasher.finalize()
    }

    var statsBrandNames: [BrandID: String] {
        let brandIDs = Set(cans.map(\.resolvedBrandID)).union(tags.compactMap(\.resolvedBrandID))
        return Dictionary(uniqueKeysWithValues: brandIDs.map { brandID in
            (brandID, brandPreferencesController.document.displayName(for: brandID))
        })
    }

    func updateDerivedStats(
        request: StatsAnalysisRequest,
        scopedCans: [Can],
        scopedTags: [Tag],
        allCans: [Can],
        allTags: [Tag]
    ) async {
        if activeStatsRequest == request,
           let snapshot = derivedStats.snapshot,
           snapshot.request == request {
            // The first-frame gate deliberately restarts a cold task. A warm cache hit may have
            // completed before that frame, so reuse its published snapshot without rebinding or
            // resetting the independently owned Scoped Overview readiness state.
            // The retained warm path already owns this exact request. Avoid assigning an equivalent
            // value to view state because that would invalidate every visible chart solely to
            // republish the same immutable frame. A cold task still installs its first snapshot.
            if presentedStatsSnapshot?.request != snapshot.request {
                presentedStatsSnapshot = snapshot
            }
            presentationReadiness.markInteractiveContentReady()
            presentationReadiness.markCoreAnalyticsReady()
            return
        }
        activeStatsRequest = request
        presentationReadiness.markAnalyticsPending()

        let didActivateCache = await derivedStats.activateCached(
            request: request,
            liveCans: scopedCans,
            liveTags: scopedTags,
            allCans: allCans,
            allTags: allTags
        )
        // A frame, filter, or source revision can cancel this task while observer reconciliation
        // is suspended. Only the task that still owns the visible request may publish readiness or
        // rotate the store's calculation generation.
        guard !Task.isCancelled, activeStatsRequest == request else { return }
        if didActivateCache {
            guard let snapshot = derivedStats.snapshot,
                  snapshot.request == request else { return }
            presentedStatsSnapshot = snapshot
            presentationReadiness.markInteractiveContentReady()
            presentationReadiness.markCoreAnalyticsReady()
            return
        }
        // A cold request never executes fallback analytics during the mount frame. The frame probe
        // resumes this task, after which bounded source chunks and the calculator may safely start.
        await presentationReadiness.waitForMaterialFrame()
        guard !Task.isCancelled, activeStatsRequest == request else { return }

        await derivedStats.update(
            request: request,
            scopedCans: scopedCans,
            scopedTags: scopedTags,
            allCans: allCans,
            allTags: allTags,
            brandNames: statsBrandNames,
            allTagSelection: Self.allTagSelection
        )
        guard !Task.isCancelled,
              let snapshot = derivedStats.snapshot,
              snapshot.request == request,
              activeStatsRequest == request else { return }
        presentedStatsSnapshot = snapshot
        presentationReadiness.markInteractiveContentReady()
        presentationReadiness.markCoreAnalyticsReady()
    }

    var filteredCans: [Can] {
        currentStatsSnapshot?.filteredCans ?? []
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
        currentStatsSnapshot?.flavourNames ?? []
    }

    var editionNames: [String] {
        currentStatsSnapshot?.editionNames ?? []
    }

    var specialNames: [String] {
        currentStatsSnapshot?.specialNames ?? []
    }

    var currentStatsSnapshot: StatsSnapshot? {
        Self.resolvedPresentationSnapshot(
            activeRequest: activeStatsRequest,
            publishedSnapshot: derivedStats.snapshot,
            retainedSnapshot: presentedStatsSnapshot
        )
    }

    static func resolvedPresentationSnapshot(
        activeRequest: StatsAnalysisRequest?,
        publishedSnapshot: StatsSnapshot?,
        retainedSnapshot: StatsSnapshot?
    ) -> StatsSnapshot? {
        if let activeRequest,
           let snapshot = publishedSnapshot,
           snapshot.request == activeRequest {
            return snapshot
        }
        // A retained snapshot belongs only to this mounted StatsView identity. It therefore bridges
        // an outgoing tab frame or an in-place refresh, but cannot leak into the next Stats entry.
        return retainedSnapshot
    }

    var drankCount: Int { currentStatsSnapshot?.drankCount ?? 0 }
    var boughtCount: Int { currentStatsSnapshot?.boughtCount ?? 0 }
    var wishlistCount: Int { currentStatsSnapshot?.wishlistCount ?? 0 }
    var flavourTagCount: Int { currentStatsSnapshot?.flavourTagCount ?? 0 }
    var editionTagCount: Int { currentStatsSnapshot?.editionTagCount ?? 0 }
    var specialTagCount: Int { currentStatsSnapshot?.specialTagCount ?? 0 }
    var totalCaffeineMilligrams: Int {
        currentStatsSnapshot?.totalCaffeineMilligrams ?? 0
    }

    var totalTaurineMilligrams: Int {
        currentStatsSnapshot?.totalTaurineMilligrams ?? 0
    }
    var totalSugarGrams: Int {
        currentStatsSnapshot?.totalSugarGrams ?? 0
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
        return []
    }

    var flavourBreakdown: [CategoryBucket] {
        if let value = currentStatsSnapshot?.flavourBreakdown { return value }
        return []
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
        return []
    }

    var flavourRatingBreakdown: [AverageRatingBucket] {
        if let value = currentStatsSnapshot?.flavourRatingBreakdown { return value }
        return []
    }

    var topEditionRating: AverageRatingBucket? {
        editionRatingBreakdown.first
    }

    var topFlavourRating: AverageRatingBucket? {
        flavourRatingBreakdown.first
    }

    var drankCansForStats: [Can] {
        if let value = currentStatsSnapshot?.drankCansForStats { return value }
        return []
    }

    var totalEstimatedSpend: Double {
        if let value = currentStatsSnapshot?.totalEstimatedSpend { return value }
        return 0
    }

    var growthTimeline: [GrowthPoint] {
        if let value = currentStatsSnapshot?.growthTimeline { return value }
        return []
    }

    var drankGrowthTimeline: [GrowthPoint] {
        if let value = currentStatsSnapshot?.drankGrowthTimeline { return value }
        return []
    }

    var showDrankLine: Bool { !drankGrowthTimeline.isEmpty }
    var showBoughtLine: Bool { !growthTimeline.isEmpty }

    var ratingHistogram: [RatingBucket] {
        if let value = currentStatsSnapshot?.ratingHistogram { return value }

        return []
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
        currentStatsSnapshot?.editionCompletionRows ?? []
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

    var comparisonPickerOptions: [StatsComparisonPickerOption] {
        // Building and sorting this projection is deliberately deferred until the user opens the
        // selection sheet. Head-to-Head can now enter the scroll without materialising two complete
        // 800-row UIKit menus on the main thread.
        cans
            .map { can in
                StatsComparisonPickerOption(
                    id: can.persistentModelID,
                    displayName: statsDrinkDisplayName(for: can)
                )
            }
            .sorted {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
    }

    func comparisonSelection(for side: StatsComparisonPickerSide) -> PersistentIdentifier? {
        switch side {
        case .drinkA: comparisonCanAID
        case .drinkB: comparisonCanBID
        }
    }

    func setComparisonSelection(
        _ selectedID: PersistentIdentifier?,
        for side: StatsComparisonPickerSide
    ) {
        switch side {
        case .drinkA: comparisonCanAID = selectedID
        case .drinkB: comparisonCanBID = selectedID
        }
    }

    func comparisonPicker(side: StatsComparisonPickerSide) -> some View {
        let selectedName = comparisonCan(for: comparisonSelection(for: side))
            .map(statsDrinkDisplayName(for:))

        return Button {
            comparisonPickerSide = side
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(side.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    Text(selectedName ?? "Choose drink")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.accentText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(SippedThemeColor.elevatedCard.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        // Preserve the established UI-test and Voice Control identifier across the menu-to-sheet
        // presentation change.
        .accessibilityIdentifier(side.accessibilityIdentifier)
        .accessibilityLabel(side.title)
        .accessibilityValue(selectedName ?? "No drink selected")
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

struct StatsComparisonPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let options: [StatsComparisonPickerOption]
    let selectedID: PersistentIdentifier?
    let select: (PersistentIdentifier?) -> Void
    @State private var searchText = ""

    private var visibleOptions: [StatsComparisonPickerOption] {
        guard !searchText.isEmpty else { return options }
        return options.filter {
            $0.displayName.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                SippedThemeBackground()

                List {
                    Button {
                        select(nil)
                    } label: {
                        selectionRow(title: "No selection", isSelected: selectedID == nil)
                    }
                    .buttonStyle(.plain)

                    // List creates only the visible option rows. This replaces the eager Picker
                    // menu that constructed every option twice as Head-to-Head entered the scroll.
                    ForEach(visibleOptions) { option in
                        Button {
                            select(option.id)
                        } label: {
                            selectionRow(
                                title: option.displayName,
                                isSelected: selectedID == option.id
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle(title)
            .sippedInlineNavigationTitle()
            .sippedNavBarStyle()
            .searchable(text: $searchText, prompt: "Search drinks")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
    }

    private func selectionRow(title: String, isSelected: Bool) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .foregroundStyle(SippedThemeColor.primaryText)
            Spacer(minLength: 8)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.accentText)
            }
        }
        .contentShape(Rectangle())
    }
}
