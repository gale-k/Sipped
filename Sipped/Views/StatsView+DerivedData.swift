import SwiftUI
import SwiftData
import Charts

extension StatsView {
    // Derived analytics are isolated from the view tree so SwiftUI body type-checking stays smaller.
    var statsDataSignature: Int {
        var hasher = Hasher()
        for can in cans {
            hasher.combine(String(describing: can.persistentModelID))
            hasher.combine(can.name)
            hasher.combine(can.status.rawValue)
            hasher.combine(can.rating)
            hasher.combine(can.buyAgain?.rawValue)
            hasher.combine(can.isFavourite)
            hasher.combine(can.dateAdded)
            hasher.combine(can.dateBought)
            hasher.combine(can.dateDrank)
            hasher.combine(can.customPrice)
            hasher.combine(can.customCaffeineMilligrams)
            hasher.combine(can.customTaurineMilligrams)
            hasher.combine(can.customSugarGrams)
            hasher.combine(can.flavourTags.map { String(describing: $0.persistentModelID) }.sorted())
            hasher.combine(can.editionTags.map { String(describing: $0.persistentModelID) }.sorted())
            hasher.combine(can.specialTags.map { String(describing: $0.persistentModelID) }.sorted())
        }
        for tag in allTags {
            hasher.combine(String(describing: tag.persistentModelID))
            hasher.combine(tag.name)
            hasher.combine(tag.kind.rawValue)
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

    func updateDerivedStats() {
        derivedStats.update(
            cans: cans,
            tags: allTags,
            selectedStatus: selectedStatus,
            selectedEditionName: selectedEditionName,
            selectedSpecialName: selectedSpecialName,
            selectedFlavourName: selectedFlavourName,
            allTagSelection: Self.allTagSelection,
            signature: statsDataSignature
        )
    }

    var filteredCans: [Can] {
        if let snapshot = derivedStats.snapshot, snapshot.signature == statsDataSignature {
            return snapshot.filteredCans
        }
        return cans.filter { can in
            if let selectedStatus, can.status != selectedStatus { return false }
            if selectedFlavourName != Self.allTagSelection,
               !can.flavourTags.contains(where: { $0.name == selectedFlavourName }) {
                return false
            }
            if selectedEditionName != Self.allTagSelection,
               !can.editionTags.contains(where: { $0.name == selectedEditionName }) {
                return false
            }
            if selectedSpecialName != Self.allTagSelection,
               !can.specialTags.contains(where: { $0.name == selectedSpecialName }) {
                return false
            }
            return true
        }
    }

    var flavourNames: [String] {
        if let snapshot = derivedStats.snapshot, snapshot.signature == statsDataSignature { return snapshot.flavourNames }
        return tagNames(for: .flavour)
    }

    var editionNames: [String] {
        if let snapshot = derivedStats.snapshot, snapshot.signature == statsDataSignature { return snapshot.editionNames }
        return tagNames(for: .edition)
    }

    var specialNames: [String] {
        if let snapshot = derivedStats.snapshot, snapshot.signature == statsDataSignature { return snapshot.specialNames }
        return tagNames(for: .special)
    }

    var currentStatsSnapshot: StatsSnapshot? {
        guard let snapshot = derivedStats.snapshot, snapshot.signature == statsDataSignature else { return nil }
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
        return filteredCans.reduce(0) { $0 + $1.caffeineMilligrams }
    }

    var totalTaurineMilligrams: Int {
        if let value = currentStatsSnapshot?.totalTaurineMilligrams { return value }
        return filteredCans.reduce(0) { $0 + $1.taurineMilligrams }
    }
    var totalSugarGrams: Int {
        if let value = currentStatsSnapshot?.totalSugarGrams { return value }
        return filteredCans.reduce(0) { $0 + $1.sugarGrams }
    }
    var nutritionAndSpendStats: [MeasurementStatItem] {
        [
            MeasurementStatItem(
                label: "Caffeine",
                systemImage: "bolt.fill",
                value: formattedMilligrams(totalCaffeineMilligrams),
                color: .statRed
            ),
            MeasurementStatItem(
                label: "Taurine",
                systemImage: "drop.fill",
                value: formattedMilligrams(totalTaurineMilligrams),
                color: .flavourTag
            ),
            MeasurementStatItem(
                label: "Sugar",
                systemImage: "cube.fill",
                value: formattedGrams(totalSugarGrams),
                color: .statYellow
            ),
            MeasurementStatItem(
                label: "Spent",
                systemImage: "sterlingsign.circle.fill",
                value: String(format: "£%.2f", totalEstimatedSpend),
                color: .flavourRating
            )
        ]
    }
    var isShowingAllStats: Bool {
        selectedStatus == nil
            && selectedEditionName == Self.allTagSelection
            && selectedSpecialName == Self.allTagSelection
            && selectedFlavourName == Self.allTagSelection
    }

    var defaultPreloadedStats: StatsPreloadSnapshot? {
        // Launch preloading only represents the default unfiltered stats screen; filtered views must
        // keep deriving from the live SwiftData query so their numbers match the chosen controls.
        isShowingAllStats ? launchPreloadedStats : nil
    }

    var statusBreakdown: [StatusBucket] {
        if let value = currentStatsSnapshot?.statusBreakdown { return value }
        return CanStatus.allCases.map { status in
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
               !can.editionTags.contains(where: { $0.name == selectedEditionName }) {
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
            .reduce(0) { $0 + $1.estimatedPrice }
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
        if let preloaded = defaultPreloadedStats {
            return preloaded.ratingHistogram
        }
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
            .map { SillyRatingDrinkValue(can: $0, value: $0.rating, valueLabel: Self.formattedRating($0.rating)) }
            .sorted { $0.can.name.localizedCaseInsensitiveCompare($1.can.name) == .orderedAscending }

        let sillyAverages = sillyRatedCans
            .compactMap { can -> SillyRatingDrinkValue? in
                guard let average = sillyAverage(for: can), round(average * 2) / 2 == rating else { return nil }
                return SillyRatingDrinkValue(can: can, value: average, valueLabel: Self.formattedRating(average))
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
                counts["Unspecified", default: 0] += 1
            } else {
                for tag in tags {
                    counts[tag.name, default: 0] += 1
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

    func averageRatingBuckets(by keyPath: KeyPath<Can, [Tag]>, color: Color) -> [AverageRatingBucket] {
        var ratingsByTag: [String: [Double]] = [:]

        for can in filteredCans where can.status == .drank && can.rating > 0 {
            for tag in can[keyPath: keyPath] {
                ratingsByTag[tag.name, default: []].append(can.rating)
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
        allTags
            .filter { $0.kind == kind }
            .map(\.name)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func drinks(in category: String, by keyPath: KeyPath<Can, [Tag]>) -> [Can] {
        filteredCans
            .filter { can in
                let tags = can[keyPath: keyPath]
                if category == "Unspecified" {
                    return tags.isEmpty
                }
                return tags.contains { $0.name == category }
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
        if let ids = defaultPreloadedStats?.ratedCanIDsByRating[rating] {
            let selectedIDs = Set(ids)
            return cans
                .filter { selectedIDs.contains($0.persistentModelID) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }

        return drankCansForStats
            .filter { $0.rating == rating }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func calendarCans(on day: Date, fallback: [Can]) -> [Can] {
        guard let ids = defaultPreloadedStats?.calendarCanIDsByDay[day] else {
            return fallback
        }

        let selectedIDs = Set(ids)
        return cans
            .filter { selectedIDs.contains($0.persistentModelID) }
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
                    && can[keyPath: keyPath].contains { $0.name == category }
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
            let tag = allTags.first { $0.name == editionName && $0.kind == .edition }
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

    var monthlyReportRows: [MonthlyReportRow] {
        if let value = currentStatsSnapshot?.monthlyReportRows { return value }
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: drankCansForStats) { can in
            calendar.dateInterval(of: .month, for: can.dateDrank ?? can.dateAdded)?.start ?? calendar.startOfDay(for: can.dateAdded)
        }

        return grouped.map { monthStart, cans in
            let ratings = cans.map(\.rating).filter { $0 > 0 }
            let average = ratings.isEmpty ? 0 : ratings.reduce(0, +) / Double(ratings.count)
            let newFlavours = Set(cans.flatMap { $0.flavourTags.map(\.persistentModelID) }).count
            return MonthlyReportRow(
                monthDate: monthStart,
                month: monthStart.formatted(.dateTime.month(.abbreviated).year()),
                count: cans.count,
                averageRating: average,
                newFlavours: newFlavours
            )
        }
        .sorted { $0.monthDate > $1.monthDate }
        .prefix(6)
        .map { $0 }
    }

    func mostCommonTagName(in cans: [Can], keyPath: KeyPath<Can, [Tag]>) -> String? {
        var counts: [String: Int] = [:]
        for can in cans {
            for tag in can[keyPath: keyPath] {
                counts[tag.name, default: 0] += 1
            }
        }
        return counts.max { $0.value < $1.value }?.key
    }

    func longestConsecutiveStreak(_ dates: [Date]) -> Int {
        guard !dates.isEmpty else { return 0 }
        var longest = 1
        var current = 1
        for index in dates.indices.dropFirst() {
            let dayDelta = Calendar.current.dateComponents([.day], from: dates[index - 1], to: dates[index]).day ?? 0
            if dayDelta == 1 {
                current += 1
                longest = max(longest, current)
            } else if dayDelta > 1 {
                current = 1
            }
        }
        return longest
    }

    func heatmapColor(for count: Int) -> Color {
        // Each theme gets its own calendar accent so the heatmap stays legible on similarly tinted backgrounds.
        guard count > 0 else { return Color.monsterCardElevated.opacity(0.92) }
        return Color.calendarHeatmap.opacity(min(0.30 + (Double(count) * 0.18), 1.0))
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
                Text(can.name).tag(Optional(can.persistentModelID))
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func relevantDate(_ can: Can) -> Date {
        if can.status == .drank, let dateDrank = can.dateDrank { return dateDrank }
        return can.dateAdded
    }
}
