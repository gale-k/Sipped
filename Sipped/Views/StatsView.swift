import SwiftUI
import SwiftData
import Charts
#if canImport(AppKit)
import AppKit
#endif

struct StatsView: View {
    @Query private var cans: [Can]
    @Query(sort: \Tag.name) private var allTags: [Tag]

    @State private var selectedStatus: CanStatus?
    @State private var selectedEditionName: String = Self.allTagSelection
    @State private var selectedSpecialName: String = Self.allTagSelection
    @State private var selectedFlavourName: String = Self.allTagSelection
    @State private var selectedGrowthDate: Date?
    @State private var selectedFlavourCategory: String?
    @State private var selectedRatingFlavourCategory: String?
    @State private var selectedStatusAngle: Int?
    @State private var comparisonCanAID: PersistentIdentifier?
    @State private var comparisonCanBID: PersistentIdentifier?
    @State private var calendarSelectedDay: Date? = nil
    @State private var calendarYear: Int = Calendar.current.component(.year, from: .now)
    @State private var selectedRatingValue: Double?
    @State private var selectedSillyRatingLabel: String?
    @State private var selectedSillyHighlightID: String?
    @State private var selectedSillyDrinkKey: String?
    @State private var selectedSillyScatterKey: String?

    private static let allTagSelection = "All"

    @Binding var navigationPath: [Can]

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                Color.monsterBackground.ignoresSafeArea()

                if cans.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(spacing: 18) {
                            statsFilters
                            summaryCard
                            ratingHighlightsCard
                            if selectedStatus == nil || selectedStatus == .drank {
                                yearReviewCard
                            }
                            if selectedStatus == nil {
                                statusChartCard
                            }
                            if selectedStatus == nil || selectedStatus == .drank {
                                drinkingCalendarCard
                            }
                            editionCompletionCard
                            flavourChartCard
                            if selectedStatus == nil || selectedStatus == .drank {
                                flavourRatingChartCard
                                ratingHistogramCard
                                headToHeadCard
                                monthlyReportCard
                            }
                            timelineChartCard
                        }
                        .padding()
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Stats")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        sillyStatsPage
                    } label: {
                        Image(systemName: "party.popper.fill")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        AchievementsView()
                    } label: {
                        Image(systemName: "rosette")
                    }
                }
            }
            .sippedNavBarStyle()
            .navigationDestination(for: Can.self) { can in
                CanDetailView(can: can, cans: filteredCans, navigationPath: $navigationPath)
            }
        }
        .tint(.monsterGreen)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 64))
                .foregroundStyle(Color.monsterGreen)
            Text("No stats yet")
                .font(.title2.weight(.bold))
                .foregroundStyle(.primary)
            Text("Add some cans to see your collection breakdown.")
                .font(.subheadline)
                .foregroundStyle(Color.monsterSecondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }

    // MARK: - Derived data

    private var filteredCans: [Can] {
        cans.filter { can in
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

    private var flavourNames: [String] {
        tagNames(for: .flavour)
    }

    private var editionNames: [String] {
        tagNames(for: .edition)
    }

    private var specialNames: [String] {
        tagNames(for: .special)
    }

    private var drankCount: Int { filteredCans.filter { $0.status == .drank }.count }
    private var boughtCount: Int { filteredCans.filter { $0.status == .bought }.count }
    private var wishlistCount: Int { filteredCans.filter { $0.status == .wishlist }.count }
    private var flavourTagCount: Int { Set(filteredCans.flatMap { $0.flavourTags.map(\.persistentModelID) }).count }
    private var editionTagCount: Int { Set(filteredCans.flatMap { $0.editionTags.map(\.persistentModelID) }).count }
    private var specialTagCount: Int { Set(filteredCans.flatMap { $0.specialTags.map(\.persistentModelID) }).count }
    private var totalCaffeineMilligrams: Int {
        filteredCans.reduce(0) { $0 + $1.caffeineMilligrams }
    }

    private var totalTaurineMilligrams: Int {
        filteredCans.reduce(0) { $0 + $1.taurineMilligrams }
    }
    private var totalSugarGrams: Int {
        filteredCans.reduce(0) { $0 + $1.sugarGrams }
    }
    private var nutritionAndSpendStats: [MeasurementStatItem] {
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
    private var isShowingAllStats: Bool {
        selectedStatus == nil
            && selectedEditionName == Self.allTagSelection
            && selectedSpecialName == Self.allTagSelection
            && selectedFlavourName == Self.allTagSelection
    }

    private var statusBreakdown: [StatusBucket] {
        CanStatus.allCases.map { status in
            StatusBucket(status: status, count: filteredCans.filter { $0.status == status }.count)
        }
    }

    private var flavourBreakdown: [CategoryBucket] {
        Array(bucket(by: \.flavourTags).prefix(5))
    }

    private var editionRatingBreakdown: [AverageRatingBucket] {
        averageRatingBuckets(by: \.editionTags, color: .editionTag)
    }

    private var flavourRatingBreakdown: [AverageRatingBucket] {
        Array(averageRatingBuckets(by: \.flavourTags, color: .flavourTag).prefix(5))
    }

    private var topEditionRating: AverageRatingBucket? {
        editionRatingBreakdown.first
    }

    private var topFlavourRating: AverageRatingBucket? {
        flavourRatingBreakdown.first
    }

    private var drankCansForStats: [Can] {
        filteredCans.filter { $0.status == .drank }
    }

    private var totalEstimatedSpend: Double {
        filteredCans
            .filter { $0.status != .wishlist }
            .reduce(0) { $0 + $1.estimatedPrice }
    }

    private var growthTimeline: [GrowthPoint] {
        let sorted = filteredCans
            .filter { $0.status == .bought || $0.status == .drank }
            .sorted { $0.dateAdded < $1.dateAdded }
        let points = sorted.enumerated().map { idx, can in
            GrowthPoint(id: "bought-\(idx)", date: can.dateAdded, count: idx + 1)
        }
        return timelineWithBaseline(points, prefix: "bought")
    }

    private var drankGrowthTimeline: [GrowthPoint] {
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

    private var showDrankLine: Bool { !drankGrowthTimeline.isEmpty }
    private var showBoughtLine: Bool { !growthTimeline.isEmpty }

    private var ratingHistogram: [RatingBucket] {
        let rated = drankCansForStats.filter { $0.rating > 0 }
        return stride(from: 0.5, through: 5.0, by: 0.5).map { r in
            RatingBucket(rating: r, count: rated.filter { $0.rating == r }.count)
        }
    }

    private var sillyRatingComparison: [DualRatingBucket] {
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

    private static let ratingBreakdownValues = Array(stride(from: 0.5, through: 5.0, by: 0.5))

    private var selectedSillyRatingBreakdown: SillyRatingBreakdownDetails? {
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

    private var timelineBoundaries: [TimelineBoundary] {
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

    private var selectedTimelineSummary: TimelineSelection? {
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

    private var timelineBaselineDate: Date? {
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

    private func timelineWithBaseline(_ points: [GrowthPoint], prefix: String) -> [GrowthPoint] {
        guard let baseline = timelineBaselineDate else { return points }
        if let first = points.first, first.date <= baseline, first.count == 0 {
            return points
        }
        return [GrowthPoint(id: "\(prefix)-baseline", date: baseline, count: 0)] + points
    }

    private func bucket(by keyPath: KeyPath<Can, [Tag]>) -> [CategoryBucket] {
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

    private func averageRatingBuckets(by keyPath: KeyPath<Can, [Tag]>, color: Color) -> [AverageRatingBucket] {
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

    private func tagNames(for kind: TagKind) -> [String] {
        allTags
            .filter { $0.kind == kind }
            .map(\.name)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private func drinks(in category: String, by keyPath: KeyPath<Can, [Tag]>) -> [Can] {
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

    private var snappedRatingSelection: Double? {
        guard let v = selectedRatingValue else { return nil }
        let snapped = round(v * 2) / 2
        return ratingHistogram.contains { $0.rating == snapped && $0.count > 0 } ? snapped : nil
    }

    private func cans(ratedAt rating: Double) -> [Can] {
        drankCansForStats
            .filter { $0.rating == rating }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func sillyRatingBreakdownOpacity(for bucket: DualRatingBucket) -> Double {
        let baseOpacity = bucket.count == 0 ? 0.35 : 1.0
        guard let selectedSillyRatingLabel else { return baseOpacity }
        return selectedSillyRatingLabel == bucket.ratingLabel ? baseOpacity : 0.22
    }

    private func updateSelectedSillyRatingLabel(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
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

    private static func ratingValue(from label: String) -> Double? {
        Double(label.replacingOccurrences(of: "★", with: ""))
    }

    private static func formattedRating(_ rating: Double) -> String {
        let rounded = (rating * 100).rounded() / 100
        return rounded.formatted(.number.precision(.fractionLength(rounded.truncatingRemainder(dividingBy: 1) == 0 ? 1 : 2)))
    }

    private func ratedDrinks(in category: String, by keyPath: KeyPath<Can, [Tag]>) -> [Can] {
        filteredCans
            .filter { can in
                can.status == .drank
                    && can.rating > 0
                    && can[keyPath: keyPath].contains { $0.name == category }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func formattedMilligrams(_ milligrams: Int) -> String {
        if milligrams >= 1000 {
            let grams = Double(milligrams) / 1000.0
            return grams == floor(grams) ? "\(Int(grams))g" : String(format: "%.1fg", grams)
        }
        return "\(milligrams)mg"
    }

    private func formattedGrams(_ grams: Int) -> String {
        if grams >= 1000 {
            let kilograms = Double(grams) / 1000.0
            return kilograms == floor(kilograms) ? "\(Int(kilograms))kg" : String(format: "%.1fkg", kilograms)
        }
        return "\(grams)g"
    }

    private var editionCompletionRows: [EditionCompletionRow] {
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

    private var monthlyReportRows: [MonthlyReportRow] {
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

    private var sillyRatedCans: [Can] {
        drankCansForStats.filter { !$0.vibeRatings.isEmpty }
    }

    private var topSillyAverageRows: [SillyDrinkScore] {
        sillyRatedCans
            .compactMap { can in
                sillyAverage(for: can).map { SillyDrinkScore(can: can, score: $0) }
            }
            .sorted(by: sillyScoreSort)
            .prefix(5)
            .map { $0 }
    }

    private var topCanDesignRows: [SillyDrinkScore] {
        topSillyRows(for: \.canDesignRating)
    }

    private var ratingVsSillyAverageRows: [DrinkRatingComparison] {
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

    private var sillyScatterRows: [SillyScatterPoint] {
        sillyRatedCans.compactMap { can in
            guard let taste = can.tasteRating,
                  let chaos = can.chaosRating else { return nil }
            return SillyScatterPoint(id: sillyKey(for: can), can: can, taste: taste, chaos: chaos)
        }
    }

    private var selectedSillyScatterPoint: SillyScatterPoint? {
        guard let selectedSillyScatterKey else { return nil }
        return sillyScatterRows.first { $0.id == selectedSillyScatterKey }
    }

    private var sillyCategoryAverages: [SillyCategoryAverage] {
        var values: [String: (taste: [Double], chaos: [Double], design: [Double], attachment: [Double])] = [:]

        for can in sillyRatedCans {
            let categories = can.editionTags.isEmpty ? ["Unspecified"] : can.editionTags.map(\.name)
            for category in categories {
                if let taste = can.tasteRating { values[category, default: ([], [], [], [])].taste.append(taste) }
                if let chaos = can.chaosRating { values[category, default: ([], [], [], [])].chaos.append(chaos) }
                if let design = can.canDesignRating { values[category, default: ([], [], [], [])].design.append(design) }
                if let attachment = can.emotionalAttachmentRating { values[category, default: ([], [], [], [])].attachment.append(attachment) }
            }
        }

        return values.flatMap { category, ratings in
            [
                sillyAverage(ratings.taste).map { SillyCategoryAverage(category: category, metric: "Taste", average: $0, color: .statYellow) },
                sillyAverage(ratings.chaos).map { SillyCategoryAverage(category: category, metric: "Chaos", average: $0, color: .statRed) },
                sillyAverage(ratings.design).map { SillyCategoryAverage(category: category, metric: "Design", average: $0, color: .flavourTag) },
                sillyAverage(ratings.attachment).map { SillyCategoryAverage(category: category, metric: "Attachment", average: $0, color: .statOrange) }
            ].compactMap { $0 }
        }
        .sorted {
            if $0.category == $1.category { return $0.metric < $1.metric }
            return $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending
        }
    }

    private var sillySelectedCan: Can? {
        if let selectedSillyDrinkKey,
           let selected = sillyRatedCans.first(where: { sillyKey(for: $0) == selectedSillyDrinkKey }) {
            return selected
        }
        return topSillyAverageRows.first?.can
    }

    private var sillyHighlights: [SillyHighlight] {
        let highestTaste = highestCan(for: \.tasteRating)
        let highestDesign = highestCan(for: \.canDesignRating)
        let highestChaos = highestCan(for: \.chaosRating)
        let mostAttached = highestCan(for: \.emotionalAttachmentRating)
        let topSillyAverage = topSillyAverageRows.first

        return [
            SillyHighlight(title: "Highest Taste", systemImage: "mouth.fill", can: highestTaste, value: highestTaste?.tasteRating, color: .statYellow, unlockPrompt: "Rate at least one drank drink for Taste.", criteria: "Highest Taste rating among drank drinks"),
            SillyHighlight(title: "Best Can Design", systemImage: "paintpalette.fill", can: highestDesign, value: highestDesign?.canDesignRating, color: .flavourTag, unlockPrompt: "Rate at least one drank drink for Can Design.", criteria: "Highest Can Design rating among drank drinks"),
            SillyHighlight(title: "Highest Chaos", systemImage: "sparkles", can: highestChaos, value: highestChaos?.chaosRating, color: .statRed, unlockPrompt: "Give a drank drink a Chaos Level rating.", criteria: "Highest Chaos Level rating among drank drinks"),
            SillyHighlight(title: "Most Attached", systemImage: "heart.fill", can: mostAttached, value: mostAttached?.emotionalAttachmentRating, color: .statOrange, unlockPrompt: "Rate emotional attachment for a drank drink.", criteria: "Highest Emotional Attachment rating among drank drinks"),
            SillyHighlight(title: "Highest Silly Avg", systemImage: "star.circle.fill", can: topSillyAverage?.can, value: topSillyAverage?.score, color: .monsterGreen, unlockPrompt: "Add one or more vibe ratings to a drank drink.", criteria: "Highest average across all vibe ratings"),
            SillyHighlight(title: "Biggest Betrayal", systemImage: "hand.thumbsdown.fill", can: biggestBetrayal, value: biggestBetrayal?.tasteRating, color: .editionTag, unlockPrompt: "Find a drink with Taste 4+ and Wouldn't Buy Again.", criteria: "Taste 4+, Wouldn't Buy Again"),
            SillyHighlight(title: "Certified Banger", systemImage: "checkmark.seal.fill", can: certifiedBanger, value: certifiedBanger.flatMap { sillyAverage(for: $0) }, color: .statMint, unlockPrompt: "Get a drink to an average silly score of 4.5+.", criteria: "Silly average 4.5 or higher"),
            SillyHighlight(title: "Evidence Bag", systemImage: "archivebox.fill", can: evidenceBag, value: evidenceBag.flatMap { sillyAverage(for: $0) }, color: .monsterSecondaryText, unlockPrompt: "Log a drink with an average silly score of 2.0 or lower.", criteria: "Silly average 2.0 or lower"),
            SillyHighlight(title: "Delicious Menace", systemImage: "flame.fill", can: deliciousMenace, value: deliciousMenace.map { (($0.tasteRating ?? 0) + ($0.chaosRating ?? 0)) / 2 }, color: .statOrange, unlockPrompt: "Find a drink that tastes good and causes narrative problems.", criteria: "Taste 4+, Chaos 4+"),
            SillyHighlight(title: "Pretty Privilege", systemImage: "wand.and.stars", can: prettyPrivilege, value: prettyPrivilege?.canDesignRating, color: .editionTag, unlockPrompt: "Rate a gorgeous drink that does not fully deserve its confidence.", criteria: "Can Design 4+, Taste 3 or lower"),
            SillyHighlight(title: "Stockholm Syndrome Can", systemImage: "heart.slash.fill", can: stockholmSyndromeCan, value: stockholmSyndromeCan?.emotionalAttachmentRating, color: .flavourRating, unlockPrompt: "Find a drink you do not like but somehow love.", criteria: "Taste 2 or lower, Emotional Attachment 4+"),
            SillyHighlight(title: "The Safe Choice", systemImage: "shield.fill", can: theSafeChoice, value: theSafeChoice.flatMap { sillyAverage(for: $0) }, color: .statMint, unlockPrompt: "Find a reliable little guy.", criteria: "Would Buy Again, Chaos 2 or lower"),
            SillyHighlight(title: "Can Crimes", systemImage: "exclamationmark.triangle.fill", can: canCrimes, value: canCrimes?.canDesignRating, color: .statRed, unlockPrompt: "Rate a drink with a visually criminal can.", criteria: "Lowest Can Design rating among drank drinks"),
            SillyHighlight(title: "Main Character Juice", systemImage: "crown.fill", can: mainCharacterJuice, value: mainCharacterJuice?.emotionalAttachmentRating, color: .statYellow, unlockPrompt: "Find a drink with protagonist energy.", criteria: "Emotional Attachment 4+, Would Buy Again"),
            SillyHighlight(title: "The Beige Threat", systemImage: "minus.circle.fill", can: beigeThreat, value: beigeThreat.flatMap { sillyAverage(for: $0) }, color: .monsterSecondaryText, unlockPrompt: "Rate a drink that is aggressively fine.", criteria: "Silly average closest to 3.0"),
            SillyHighlight(title: "Collector's Curse", systemImage: "key.fill", can: collectorsCurse, value: collectorsCurse?.tasteRating, color: .flavourTag, unlockPrompt: "Find a rare drink that unfortunately tastes like regret.", criteria: "Edition tag, Taste 2 or lower"),
            SillyHighlight(title: "Shelf Royalty", systemImage: "trophy.fill", can: shelfRoyalty, value: shelfRoyalty?.canDesignRating, color: .monsterGreen, unlockPrompt: "Find a drink that belongs on display.", criteria: "Can Design 4+, Edition tag"),
            SillyHighlight(title: "Goblin Tax", systemImage: "sterlingsign.circle.fill", can: goblinTax, value: goblinTax.flatMap { sillyAverage(for: $0) }, color: .flavourRating, unlockPrompt: "Log a pricey disappointment.", criteria: "Silly average 2.5 or lower, highest logged price")
        ]
    }

    private var selectedSillyHighlight: SillyHighlight? {
        guard let selectedSillyHighlightID else { return nil }
        return sillyHighlights.first { $0.id == selectedSillyHighlightID }
    }

    private var biggestBetrayal: Can? {
        sillyRatedCans
            .filter { ($0.tasteRating ?? 0) >= 4 && $0.buyAgain == .no }
            .sorted { ($0.tasteRating ?? 0) > ($1.tasteRating ?? 0) }
            .first
    }

    private var certifiedBanger: Can? {
        topSillyAverageRows.first { $0.score >= 4.5 }?.can
    }

    private var evidenceBag: Can? {
        sillyRatedCans
            .compactMap { can in sillyAverage(for: can).map { SillyDrinkScore(can: can, score: $0) } }
            .filter { $0.score <= 2 }
            .sorted { $0.score < $1.score }
            .first?.can
    }

    private var deliciousMenace: Can? {
        sillyRatedCans
            .filter { ($0.tasteRating ?? 0) >= 4 && ($0.chaosRating ?? 0) >= 4 }
            .max { (($0.tasteRating ?? 0) + ($0.chaosRating ?? 0)) < (($1.tasteRating ?? 0) + ($1.chaosRating ?? 0)) }
    }

    private var prettyPrivilege: Can? {
        sillyRatedCans
            .filter { ($0.canDesignRating ?? 0) >= 4 && ($0.tasteRating ?? 5) <= 3 }
            .max { ($0.canDesignRating ?? 0) < ($1.canDesignRating ?? 0) }
    }

    private var stockholmSyndromeCan: Can? {
        sillyRatedCans
            .filter { ($0.tasteRating ?? 5) <= 2 && ($0.emotionalAttachmentRating ?? 0) >= 4 }
            .max { ($0.emotionalAttachmentRating ?? 0) < ($1.emotionalAttachmentRating ?? 0) }
    }

    private var theSafeChoice: Can? {
        sillyRatedCans
            .filter { $0.buyAgain == .yes && ($0.chaosRating ?? 0) <= 2 }
            .max { $0.rating < $1.rating }
    }

    private var canCrimes: Can? {
        sillyRatedCans
            .filter { $0.canDesignRating != nil }
            .min { ($0.canDesignRating ?? 5) < ($1.canDesignRating ?? 5) }
    }

    private var mainCharacterJuice: Can? {
        sillyRatedCans
            .filter { ($0.emotionalAttachmentRating ?? 0) >= 4 && $0.buyAgain == .yes }
            .max { ($0.emotionalAttachmentRating ?? 0) < ($1.emotionalAttachmentRating ?? 0) }
    }

    private var beigeThreat: Can? {
        sillyRatedCans
            .compactMap { can -> (Can, Double)? in sillyAverage(for: can).map { (can, $0) } }
            .min { abs($0.1 - 3.0) < abs($1.1 - 3.0) }
            .map { $0.0 }
    }

    private var collectorsCurse: Can? {
        sillyRatedCans
            .filter { !$0.editionTags.isEmpty && $0.tasteRating != nil && ($0.tasteRating ?? 5) <= 2 }
            .min { ($0.tasteRating ?? 5) < ($1.tasteRating ?? 5) }
    }

    private var shelfRoyalty: Can? {
        sillyRatedCans
            .filter { ($0.canDesignRating ?? 0) >= 4 && !$0.editionTags.isEmpty }
            .max { ($0.canDesignRating ?? 0) < ($1.canDesignRating ?? 0) }
    }

    private var goblinTax: Can? {
        sillyRatedCans
            .filter {
                let ratings = $0.vibeRatings
                guard !ratings.isEmpty else { return false }
                return ratings.reduce(0, +) / Double(ratings.count) <= 2.5
            }
            .max { $0.estimatedPrice < $1.estimatedPrice }
    }

    private func highestCan(for keyPath: KeyPath<Can, Double?>) -> Can? {
        sillyRatedCans.max { ($0[keyPath: keyPath] ?? 0) < ($1[keyPath: keyPath] ?? 0) }
    }

    private func topSillyRows(for keyPath: KeyPath<Can, Double?>) -> [SillyDrinkScore] {
        sillyRatedCans
            .compactMap { can in can[keyPath: keyPath].map { SillyDrinkScore(can: can, score: $0) } }
            .sorted(by: sillyScoreSort)
            .prefix(5)
            .map { $0 }
    }

    private func sillyAverage(for can: Can) -> Double? {
        sillyAverage(can.vibeRatings)
    }

    private func sillyAverage(_ ratings: [Double]) -> Double? {
        guard !ratings.isEmpty else { return nil }
        return ratings.reduce(0, +) / Double(ratings.count)
    }

    private func sillyKey(for can: Can) -> String {
        "\(can.name)|\(can.dateAdded.timeIntervalSinceReferenceDate)|\(can.dateDrank?.timeIntervalSinceReferenceDate ?? 0)"
    }

    private func sillyScoreSort(_ lhs: SillyDrinkScore, _ rhs: SillyDrinkScore) -> Bool {
        if lhs.score == rhs.score {
            return lhs.can.name.localizedCaseInsensitiveCompare(rhs.can.name) == .orderedAscending
        }
        return lhs.score > rhs.score
    }

    private func nearestScatterKey(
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

    private func mostCommonTagName(in cans: [Can], keyPath: KeyPath<Can, [Tag]>) -> String? {
        var counts: [String: Int] = [:]
        for can in cans {
            for tag in can[keyPath: keyPath] {
                counts[tag.name, default: 0] += 1
            }
        }
        return counts.max { $0.value < $1.value }?.key
    }

    private func longestConsecutiveStreak(_ dates: [Date]) -> Int {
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

    private func heatmapColor(for count: Int) -> Color {
        switch count {
        case 0: return Color.monsterCardElevated
        case 1: return Color.flavourTag.opacity(0.35)
        case 2: return Color.flavourTag.opacity(0.65)
        default: return Color.flavourTag
        }
    }

    private func monthAxisLabel(for date: Date?, previous: Date?) -> String {
        guard let date else { return "" }
        let calendar = Calendar.current
        if let previous,
           calendar.component(.month, from: previous) == calendar.component(.month, from: date) {
            return ""
        }
        return date.formatted(.dateTime.month(.narrow))
    }

    private func comparisonCan(for id: PersistentIdentifier?) -> Can? {
        guard let id else { return nil }
        return cans.first { $0.persistentModelID == id }
    }

    private func comparisonPicker(title: String, selection: Binding<PersistentIdentifier?>) -> some View {
        Picker(title, selection: selection) {
            Text(title).tag(PersistentIdentifier?.none)
            ForEach(cans.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { can in
                Text(can.name).tag(Optional(can.persistentModelID))
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func yearReviewImage(_ summary: YearReviewSummary) -> Image? {
        let renderer = ImageRenderer(
            content: YearReviewShareCard(summary: summary)
                .frame(width: 420, height: 560)
        )
        renderer.scale = 3

        #if canImport(UIKit)
        if let image = renderer.uiImage {
            return Image(uiImage: image)
        }
        #elseif canImport(AppKit)
        if let image = renderer.nsImage {
            return Image(nsImage: image)
        }
        #endif

        return nil
    }

    private func sillyScorecardImage(for can: Can, average: Double?) -> Image? {
        let renderer = ImageRenderer(
            content: SillyScoreShareCard(can: can, average: average)
                .frame(width: 420, height: 560)
        )
        renderer.scale = 3

        #if canImport(UIKit)
        if let image = renderer.uiImage {
            return Image(uiImage: image)
        }
        #elseif canImport(AppKit)
        if let image = renderer.nsImage {
            return Image(nsImage: image)
        }
        #endif

        return nil
    }

    private func ratingVsSillyAverageImage() -> Image? {
        let rows = ratingVsSillyAverageRows
        let drinkCount = Set(rows.map { $0.can.persistentModelID }).count
        let height = max(420, CGFloat(drinkCount) * 34 + 150)
        let renderer = ImageRenderer(
            content: RatingVsSillyAverageShareCard(rows: rows)
                .frame(width: 520, height: height)
        )
        renderer.scale = 3

        #if canImport(UIKit)
        if let image = renderer.uiImage {
            return Image(uiImage: image)
        }
        #elseif canImport(AppKit)
        if let image = renderer.nsImage {
            return Image(nsImage: image)
        }
        #endif

        return nil
    }


    private func relevantDate(_ can: Can) -> Date {
        if can.status == .drank, let dateDrank = can.dateDrank { return dateDrank }
        return can.dateAdded
    }


    // MARK: - Cards

    private var statsFilters: some View {
        StatsCard(title: "Filters") {
            VStack(spacing: 12) {
                Picker("Status", selection: $selectedStatus) {
                    Label("All", systemImage: "square.grid.2x2.fill").tag(CanStatus?.none)
                    ForEach(CanStatus.allCases) { status in
                        Label(status.rawValue, systemImage: status.systemImage).tag(CanStatus?.some(status))
                    }
                }
                .pickerStyle(.segmented)

                if !editionNames.isEmpty {
                    Picker("Edition", selection: $selectedEditionName) {
                        Label("All Editions", systemImage: "square.grid.2x2.fill").tag(Self.allTagSelection)
                        ForEach(editionNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                }

                if !specialNames.isEmpty {
                    Picker("Special", selection: $selectedSpecialName) {
                        Label("All Special", systemImage: "square.grid.2x2.fill").tag(Self.allTagSelection)
                        ForEach(specialNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                }

                if !flavourNames.isEmpty {
                    Picker("Flavour", selection: $selectedFlavourName) {
                        Label("All Flavours", systemImage: "square.grid.2x2.fill").tag(Self.allTagSelection)
                        ForEach(flavourNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                }
            }
        }
    }

    private var summaryCard: some View {
        let total = filteredCans.count
        let knownTotal = drankCount + boughtCount + wishlistCount
        let percent: Double = knownTotal > 0 ? Double(drankCount) / Double(knownTotal) * 100.0 : 0

        return VStack(spacing: 14) {
            Text("\(total)")
                .font(.system(size: 56, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.monsterGreen)
            Text(total == 1 ? "can in your collection" : "cans in your collection")
                .font(.subheadline)
                .foregroundStyle(Color.monsterSecondaryText)

            if isShowingAllStats && knownTotal > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                    Text(String(format: "%.0f%% complete", percent))
                }
                .font(.callout.weight(.bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.monsterGreen))
            }

            if selectedStatus == nil {
                HStack(spacing: 10) {
                    SummaryStat(label: "Drank", systemImage: CanStatus.drank.systemImage, count: drankCount, color: .monsterGreen)
                    SummaryStat(label: "Bought", systemImage: CanStatus.bought.systemImage, count: boughtCount, color: .statOrange)
                    SummaryStat(label: "Wishlist", systemImage: CanStatus.wishlist.systemImage, count: wishlistCount, color: .statYellow)
                }
                .padding(.top, 4)
            }

            if selectedStatus != .wishlist {
                MeasurementStatGrid(items: nutritionAndSpendStats)
            }

            HStack(spacing: 10) {
                SummaryStat(label: "Edition Tags", systemImage: "sparkles", count: editionTagCount, color: .editionTag)
                SummaryStat(label: "Special Tags", systemImage: "seal.fill", count: specialTagCount, color: .statOrange)
                SummaryStat(label: "Flavour Tags", systemImage: "tag", count: flavourTagCount, color: .statMint)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color.monsterCard)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var ratingHighlightsCard: some View {
        if topEditionRating != nil || topFlavourRating != nil {
            HStack(alignment: .top, spacing: 12) {
                if let topEditionRating {
                    TopRatingCard(title: "Top Edition", bucket: topEditionRating)
                }
                if let topFlavourRating {
                    TopRatingCard(title: "Top Flavour", bucket: topFlavourRating)
                }
            }
        }
    }

    private var selectedStatusBucket: StatusBucket? {
        guard let selectedStatusAngle else { return nil }
        var cumulative = 0
        for bucket in statusBreakdown {
            cumulative += bucket.count
            if selectedStatusAngle <= cumulative { return bucket }
        }
        return nil
    }

    private var yearReviewCard: some View {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: .now)
        let yearDrinks = drankCansForStats.filter {
            guard let date = $0.dateDrank else { return false }
            return calendar.component(.year, from: date) == currentYear
        }
        let topFlavour = mostCommonTagName(in: yearDrinks, keyPath: \.flavourTags)
        let topRated = yearDrinks.max { $0.rating < $1.rating }
        let streak = longestConsecutiveStreak(Array(Set(yearDrinks.compactMap(\.dateDrank).map { calendar.startOfDay(for: $0) })).sorted())
        let summary = YearReviewSummary(
            year: currentYear,
            totalCans: yearDrinks.count,
            topFlavour: topFlavour ?? "None",
            topRated: topRated?.name ?? "None",
            longestStreak: streak,
            estimatedSpend: yearDrinks.reduce(0) { $0 + $1.estimatedPrice }
        )

        return StatsCard(title: "Year in Review") {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    ReviewMetric(label: "Cans", value: "\(summary.totalCans)", systemImage: "bolt.fill", color: .monsterGreen)
                    ReviewMetric(label: "Top Flavour", value: summary.topFlavour, systemImage: "tag.fill", color: .flavourTag)
                    ReviewMetric(label: "Best Rated", value: summary.topRated, systemImage: "star.fill", color: .statYellow)
                    ReviewMetric(label: "Streak", value: "\(summary.longestStreak)d", systemImage: "calendar.badge.checkmark", color: .statOrange)
                }

                if let image = yearReviewImage(summary) {
                    ShareLink(
                        item: image,
                        preview: SharePreview("Sipped \(summary.year) Review", image: image)
                    ) {
                        Label("Share Year in Review", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var drinkingCalendarCard: some View {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: .now)
        let today = calendar.startOfDay(for: .now)

        let yearStart = calendar.date(from: DateComponents(year: calendarYear, month: 1, day: 1)) ?? today
        let yearEnd = calendarYear >= currentYear
            ? today
            : (calendar.date(from: DateComponents(year: calendarYear, month: 12, day: 31)) ?? today)

        // Snap back to Monday so every column is Mon→Sun
        let weekday = calendar.component(.weekday, from: yearStart)
        let offsetToMonday = -((weekday - 2 + 7) % 7)
        let start = calendar.date(byAdding: .day, value: offsetToMonday, to: yearStart) ?? yearStart
        let totalDays = max((calendar.dateComponents([.day], from: start, to: yearEnd).day ?? 364) + 1, 1)
        let days = (0..<totalDays).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let weeks = stride(from: 0, to: days.count, by: 7).map { startIndex in
            Array(days[startIndex..<min(startIndex + 7, days.count)])
        }

        let counts = Dictionary(grouping: drankCansForStats.compactMap(\.dateDrank).map { calendar.startOfDay(for: $0) }) { $0 }
            .mapValues(\.count)
        let cansByDate: [Date: [Can]] = drankCansForStats.reduce(into: [:]) { dict, can in
            guard let date = can.dateDrank else { return }
            dict[calendar.startOfDay(for: date), default: []].append(can)
        }

        let earliestYear = drankCansForStats.compactMap(\.dateDrank)
            .map { calendar.component(.year, from: $0) }
            .min() ?? currentYear

        return StatsCard(title: "Drinking Calendar") {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button {
                        calendarSelectedDay = nil
                        calendarYear -= 1
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(calendarYear > earliestYear ? Color.monsterGreen : Color.monsterSecondaryText)
                    }
                    .disabled(calendarYear <= earliestYear)
                    .buttonStyle(.plain)

                    Spacer()

                    Text(verbatim: String(calendarYear))
                        .font(.subheadline.weight(.bold))

                    Spacer()

                    Button {
                        calendarSelectedDay = nil
                        calendarYear += 1
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(calendarYear < currentYear ? Color.monsterGreen : Color.monsterSecondaryText)
                    }
                    .disabled(calendarYear >= currentYear)
                    .buttonStyle(.plain)
                }

                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("")
                            .font(.caption2)
                            .frame(height: 14)
                        let weekdayLabels = ["M", "T", "W", "T", "F", "S", "S"]
                        ForEach(weekdayLabels.indices, id: \.self) { index in
                            Text(weekdayLabels[index])
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.monsterSecondaryText)
                                .frame(width: 12, height: 12)
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                ForEach(weeks.indices, id: \.self) { index in
                                    let week = weeks[index]
                                    Text(monthAxisLabel(for: week.first, previous: index > 0 ? weeks[index - 1].first : nil))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.monsterSecondaryText)
                                        .frame(width: 12, height: 14, alignment: .leading)
                                }
                            }

                            HStack(alignment: .top, spacing: 4) {
                                ForEach(weeks.indices, id: \.self) { index in
                                    VStack(spacing: 4) {
                                        ForEach(weeks[index], id: \.self) { day in
                                            let dayStart = calendar.startOfDay(for: day)
                                            let count = counts[dayStart, default: 0]
                                            let isOutOfRange = dayStart < yearStart || dayStart > today
                                            RoundedRectangle(cornerRadius: 3)
                                                .fill(isOutOfRange ? Color.clear : heatmapColor(for: count))
                                                .frame(width: 12, height: 12)
                                                .onTapGesture {
                                                    if count > 0 {
                                                        calendarSelectedDay = calendarSelectedDay == dayStart ? nil : dayStart
                                                    }
                                                }
                                                .popover(isPresented: Binding(
                                                    get: { calendarSelectedDay == dayStart },
                                                    set: { if !$0 { calendarSelectedDay = nil } }
                                                )) {
                                                    CalendarDayPopover(
                                                        date: dayStart,
                                                        cans: cansByDate[dayStart] ?? [],
                                                        onSelectCan: { can in
                                                            calendarSelectedDay = nil
                                                            navigationPath.append(can)
                                                        }
                                                    )
                                                }
                                                .accessibilityLabel("\(day.formatted(date: .abbreviated, time: .omitted)): \(count) drink\(count == 1 ? "" : "s")")
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }

    private var editionCompletionCard: some View {
        StatsCard(title: "Edition Completion") {
            VStack(spacing: 10) {
                ForEach(editionCompletionRows) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(row.name)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(row.tried) / \(row.total)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.monsterSecondaryText)
                        }
                        ProgressView(value: Double(row.tried), total: Double(max(row.total, 1)))
                            .tint(.indigo)
                    }
                }
            }
        }
    }

    private var ratingHistogramCard: some View {
        StatsCard(title: "Rating Breakdown") {
            Chart(ratingHistogram) { bucket in
                BarMark(
                    x: .value("Rating", bucket.rating),
                    y: .value("Count", bucket.count == 0 ? 0.2 : Double(bucket.count)),
                    width: .fixed(22)
                )
                .foregroundStyle(Color.statYellow.gradient)
                .cornerRadius(4)
                .opacity(snappedRatingSelection == nil || snappedRatingSelection == bucket.rating ? 1.0 : 0.35)
                .annotation(position: .top, alignment: .center) {
                    if bucket.count > 0 {
                        Text("\(bucket.count)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.primary)
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: [1.0, 2.0, 3.0, 4.0, 5.0]) { value in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                    AxisTick().foregroundStyle(Color.primary.opacity(0.35))
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text("\(Int(v))★")
                                .font(.caption)
                                .foregroundStyle(Color.primary.opacity(0.75))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                    AxisTick().foregroundStyle(Color.primary.opacity(0.35))
                    AxisValueLabel()
                        .foregroundStyle(Color.primary.opacity(0.75))
                        .font(.caption)
                }
            }
            .chartXScale(domain: 0.0...5.5)
            .chartXSelection(value: $selectedRatingValue)
            .frame(height: 160)

            if ratingHistogram.allSatisfy({ $0.count == 0 }) {
                Text("No rated drinks in current filter.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            } else if let snapped = snappedRatingSelection {
                CategoryDrinksPopover(
                    title: String(format: "%.1f★", snapped),
                    cans: cans(ratedAt: snapped)
                )
            }
        }
    }

    private var sillyRatingBreakdownCard: some View {
        StatsCard(title: "Rating Breakdown") {
            Chart(sillyRatingComparison) { bucket in
                BarMark(
                    x: .value("Rating", bucket.ratingLabel),
                    y: .value("Count", bucket.count == 0 ? 0.2 : Double(bucket.count)),
                    width: .fixed(12)
                )
                .foregroundStyle(by: .value("Series", bucket.series))
                .position(by: .value("Series", bucket.series))
                .cornerRadius(3)
                .opacity(sillyRatingBreakdownOpacity(for: bucket))
            }
            .chartForegroundStyleScale([
                "Rating": Color.statYellow,
                "Silly Avg": Color.monsterGreen
            ])
            .chartXAxis {
                AxisMarks(values: ["1.0★", "2.0★", "3.0★", "4.0★", "5.0★"]) { value in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                    AxisTick().foregroundStyle(Color.primary.opacity(0.35))
                    AxisValueLabel {
                        if let label = value.as(String.self) {
                            Text(label.replacingOccurrences(of: ".0", with: ""))
                                .font(.caption)
                                .foregroundStyle(Color.primary.opacity(0.75))
                        }
                    }
                }
            }
            .chartXScale(domain: Self.ratingBreakdownValues.map { String(format: "%.1f★", $0) })
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                    AxisTick().foregroundStyle(Color.primary.opacity(0.35))
                    AxisValueLabel()
                        .foregroundStyle(Color.primary.opacity(0.75))
                        .font(.caption)
                }
            }
            .chartLegend(position: .bottom, alignment: .center)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .gesture(
                            SpatialTapGesture()
                                .onEnded { value in
                                    updateSelectedSillyRatingLabel(at: value.location, proxy: proxy, geometry: geometry)
                                }
                        )
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                updateSelectedSillyRatingLabel(at: location, proxy: proxy, geometry: geometry)
                            case .ended:
                                selectedSillyRatingLabel = nil
                            }
                        }
                }
            }
            .frame(height: 160)

            if let selectedSillyRatingBreakdown {
                SillyRatingBreakdownPopover(details: selectedSillyRatingBreakdown)
            }
        }
    }

    private var sillyStatsPage: some View {
        ScrollView {
            sillyStatsContent
                .padding()
                .frame(maxWidth: .infinity)
        }
        .background(Color.monsterBackground.ignoresSafeArea())
        .navigationTitle("Silly Stats")
        .sippedNavBarStyle()
        .tint(.monsterGreen)
    }

    @ViewBuilder
    private var sillyStatsContent: some View {
        if sillyRatedCans.isEmpty {
            StatsCard(title: "Silly Stats") {
                Text("No silly ratings yet. Add taste, design, chaos, or emotional attachment ratings to unlock this section.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
        } else {
            VStack(alignment: .leading, spacing: 18) {
                StatsCard(title: "Silly Awards") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                        ForEach(sillyHighlights) { highlight in
                            SillyHighlightCard(
                                highlight: highlight,
                                isSelected: selectedSillyHighlightID == highlight.id
                            ) {
                                selectedSillyHighlightID = selectedSillyHighlightID == highlight.id ? nil : highlight.id
                            }
                        }
                    }

                    if let selectedSillyHighlight {
                        SillyHighlightInfoPanel(highlight: selectedSillyHighlight)
                    } else {
                        Text("Click an award to see how to unlock it or why it was chosen.")
                            .font(.caption)
                            .foregroundStyle(Color.monsterSecondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                }

                sillyRatingBreakdownCard
                ratingVsSillyAverageCard
                sillyTopChartsCard
                tasteVsChaosCard
                editionSillyAveragesCard
                sillyScorecardCard
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var sillyTopChartsCard: some View {
        if !topSillyAverageRows.isEmpty || !topCanDesignRows.isEmpty {
            StatsCard(title: "Silly Charts") {
                VStack(alignment: .leading, spacing: 18) {
                    if !topSillyAverageRows.isEmpty {
                        sillyBarChart(
                            title: "Top 5 by Average Silly Score",
                            rows: topSillyAverageRows,
                            color: .monsterGreen
                        )
                    }

                    if !topCanDesignRows.isEmpty {
                        sillyBarChart(
                            title: "Top 5 by Can Design",
                            rows: topCanDesignRows,
                            color: .flavourTag
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var tasteVsChaosCard: some View {
        if !sillyScatterRows.isEmpty {
            StatsCard(title: "Taste vs Chaos") {
                VStack(alignment: .leading, spacing: 10) {
                    Chart(sillyScatterRows) { point in
                        PointMark(
                            x: .value("Taste", point.taste),
                            y: .value("Chaos", point.chaos)
                        )
                        .foregroundStyle(by: .value("Buy Again", point.buyAgainLabel))
                        .symbolSize(selectedSillyScatterPoint?.id == point.id ? 140 : 80)
                        .opacity(selectedSillyScatterPoint == nil || selectedSillyScatterPoint?.id == point.id ? 1.0 : 0.3)

                        if selectedSillyScatterPoint?.id == point.id {
                            RuleMark(
                                x: .value("Selected Taste", point.taste),
                                yStart: .value("Chaos Start", 0),
                                yEnd: .value("Chaos End", point.chaos)
                            )
                            .foregroundStyle(Color.primary.opacity(0.25))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                        }
                    }
                    .chartForegroundStyleScale([
                        "Yes": Color.monsterGreen,
                        "No": Color.statRed,
                        "Unsure": Color.statOrange
                    ])
                    .chartLegend(position: .bottom, alignment: .center)
                    .chartXAxisLabel(position: .bottom, alignment: .center) {
                        Text("Taste")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.statYellow)
                    }
                    .chartYAxisLabel(position: .leading, alignment: .center) {
                        Text("Chaos")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.statRed)
                    }
                    .chartXAxis { ratingXAxis() }
                    .chartYAxis { ratingXAxis() }
                    .chartXScale(domain: 0...5)
                    .chartYScale(domain: 0...5)
                    .chartOverlay { proxy in
                        GeometryReader { geometry in
                            Rectangle()
                                .fill(Color.clear)
                                .contentShape(Rectangle())
                                .gesture(
                                    SpatialTapGesture()
                                        .onEnded { value in
                                            let tappedKey = nearestScatterKey(at: value.location, proxy: proxy, geometry: geometry)
                                            selectedSillyScatterKey = tappedKey == selectedSillyScatterKey ? nil : tappedKey
                                        }
                                )
                        }
                    }
                    .frame(height: 240)

                    Group {
                        if let point = selectedSillyScatterPoint {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(point.can.name)
                                        .font(.subheadline.weight(.bold))
                                        .lineLimit(2)
                                    HStack(spacing: 6) {
                                        Label(String(format: "%.1f", point.taste), systemImage: "mouth.fill")
                                            .foregroundStyle(Color.statYellow)
                                        Label(String(format: "%.1f", point.chaos), systemImage: "sparkles")
                                            .foregroundStyle(Color.statRed)
                                        Text(point.buyAgainLabel)
                                            .foregroundStyle(Color.monsterSecondaryText)
                                    }
                                    .font(.caption.weight(.medium))
                                }
                                .layoutPriority(1)
                                Spacer(minLength: 8)
                                Button {
                                    selectedSillyScatterKey = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(Color.monsterSecondaryText)
                                        .imageScale(.medium)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity)
                            .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                            )
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        } else {
                            Text("Tap a point to identify the drink")
                                .font(.caption)
                                .foregroundStyle(Color.monsterSecondaryText)
                                .frame(maxWidth: .infinity)
                                .transition(.opacity)
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.15), value: selectedSillyScatterKey)
            }
        }
    }

    @ViewBuilder
    private var editionSillyAveragesCard: some View {
        if !sillyCategoryAverages.isEmpty {
            StatsCard(title: "Edition Silly Avg") {
                Chart(sillyCategoryAverages) { bucket in
                    BarMark(
                        x: .value("Average", bucket.average),
                        y: .value("Category", bucket.category)
                    )
                    .foregroundStyle(by: .value("Metric", bucket.metric))
                    .position(by: .value("Metric", bucket.metric))
                    .cornerRadius(4)
                }
                .chartForegroundStyleScale([
                    "Taste": Color.statYellow,
                    "Chaos": Color.statRed,
                    "Design": Color.flavourTag,
                    "Attachment": Color.statOrange
                ])
                .chartXAxis { ratingXAxis() }
                .chartYAxis { categoryYAxis() }
                .chartXScale(domain: 0...5)
                .chartLegend(position: .bottom, alignment: .center)
                .frame(height: chartHeight(for: Set(sillyCategoryAverages.map(\.category)).count))
            }
        }
    }

    @ViewBuilder
    private var ratingVsSillyAverageCard: some View {
        if !ratingVsSillyAverageRows.isEmpty {
            StatsCard(title: "Rating vs Silly Avg", initiallyCollapsed: true) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Compare each drink's main rating with its average silly score.")
                            .font(.caption)
                            .foregroundStyle(Color.monsterSecondaryText)
                        Spacer(minLength: 8)
                        if let image = ratingVsSillyAverageImage() {
                            ShareLink(
                                item: image,
                                preview: SharePreview("Rating vs Silly Avg", image: image)
                            ) {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .foregroundStyle(Color.monsterGreen)
                        }
                    }

                    ratingVsSillyAverageChart()
                }
            }
        }
    }

    @ViewBuilder
    private var sillyScorecardCard: some View {
        if let sillySelectedCan {
            StatsCard(title: "Silly Scoreboard") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Spacer()
                        if let image = sillyScorecardImage(for: sillySelectedCan, average: sillyAverage(for: sillySelectedCan)) {
                            ShareLink(
                                item: image,
                                preview: SharePreview("\(sillySelectedCan.name) Silly Scorecard", image: image)
                            ) {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .foregroundStyle(Color.monsterGreen)
                        }
                        Menu {
                            ForEach(sillyRatedCans.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { can in
                                Button {
                                    selectedSillyDrinkKey = sillyKey(for: can)
                                } label: {
                                    if sillyKey(for: can) == sillyKey(for: sillySelectedCan) {
                                        Label(can.name, systemImage: "checkmark")
                                    } else {
                                        Text(can.name)
                                    }
                                }
                            }
                        } label: {
                            Label(sillySelectedCan.name, systemImage: "chevron.up.chevron.down")
                                .labelStyle(.titleAndIcon)
                        }
                    }

                    SillyScoreGrid(can: sillySelectedCan, average: sillyAverage(for: sillySelectedCan))
                }
            }
        }
    }

    private func sillyBarChart(title: String, rows: [SillyDrinkScore], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.bold))
            Chart(rows) { row in
                BarMark(
                    x: .value("Score", row.score),
                    y: .value("Drink", row.can.name)
                )
                .foregroundStyle(color.gradient)
                .cornerRadius(4)
                .annotation(position: .trailing) {
                    Text(String(format: "%.1f", row.score))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                }
            }
            .chartXAxis { ratingXAxis() }
            .chartYAxis { categoryYAxis() }
            .chartXScale(domain: 0...5)
            .chartPlotStyle { $0.padding(.trailing, 26) }
            .frame(height: chartHeight(for: rows.count))
        }
    }

    private func ratingVsSillyAverageChart(showsTitle: Bool = false) -> some View {
        let drinkCount = Set(ratingVsSillyAverageRows.map { $0.can.persistentModelID }).count

        return VStack(alignment: .leading, spacing: 10) {
            if showsTitle {
                Text("Rating vs Silly Avg")
                    .font(.subheadline.weight(.bold))
            }

            Chart(ratingVsSillyAverageRows) { row in
                BarMark(
                    x: .value("Score", row.score),
                    y: .value("Drink", row.can.name),
                    height: .fixed(8)
                )
                .foregroundStyle(by: .value("Score Type", row.series))
                .position(by: .value("Score Type", row.series))
                .cornerRadius(3)
                .annotation(position: .trailing) {
                    Text(String(format: "%.1f", row.score))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.primary)
                }
            }
            .chartForegroundStyleScale([
                "Rating": Color.statYellow,
                "Silly Avg": Color.monsterGreen
            ])
            .chartXAxis { ratingXAxis() }
            .chartYAxis { categoryYAxis() }
            .chartXScale(domain: 0...5)
            .chartLegend(position: .bottom, alignment: .center)
            .chartPlotStyle { $0.padding(.trailing, 26) }
            .frame(height: chartHeight(for: drinkCount))
        }
    }

    private var headToHeadCard: some View {
        StatsCard(title: "Head to Head") {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    comparisonPicker(title: "Drink A", selection: $comparisonCanAID)
                    comparisonPicker(title: "Drink B", selection: $comparisonCanBID)
                }

                if let first = comparisonCan(for: comparisonCanAID),
                   let second = comparisonCan(for: comparisonCanBID) {
                    HStack(alignment: .top, spacing: 12) {
                        NavigationLink(value: first) {
                            ComparisonDrinkCard(can: first)
                        }
                        .buttonStyle(.plain)
                        NavigationLink(value: second) {
                            ComparisonDrinkCard(can: second)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Text("Pick two drinks to compare rating, dates, tags, size, and price.")
                        .font(.subheadline)
                        .foregroundStyle(Color.monsterSecondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var monthlyReportCard: some View {
        StatsCard(title: "Monthly Report Card") {
            VStack(spacing: 10) {
                ForEach(monthlyReportRows) { row in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.month)
                                .font(.subheadline.weight(.bold))
                            Text("\(row.count) can\(row.count == 1 ? "" : "s")")
                                .font(.caption)
                                .foregroundStyle(Color.monsterSecondaryText)
                        }
                        Spacer()
                        StarRatingDisplay(rating: row.averageRating, size: 12, spacing: 1)
                        Text("\(row.newFlavours) new flavours")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.flavourTag)
                    }
                    .padding(10)
                    .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
                }

                NavigationLink(destination: MonthlyBreakdownView()) {
                    HStack {
                        Text("View full breakdown")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.monsterGreen)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.monsterGreen.opacity(0.7))
                    }
                    .padding(10)
                    .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var statusChartCard: some View {
        StatsCard(title: "Status Breakdown") {
            Chart(statusBreakdown) { bucket in
                SectorMark(
                    angle: .value("Count", bucket.count),
                    innerRadius: .ratio(0.58),
                    angularInset: 2
                )
                .cornerRadius(4)
                .foregroundStyle(by: .value("Status", bucket.status.rawValue))
                .opacity(selectedStatusBucket == nil || selectedStatusBucket?.status == bucket.status ? 1 : 0.4)
                .annotation(position: .overlay) {
                    if bucket.count > 0 {
                        Text("\(bucket.count)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.black)
                    }
                }
            }
            .chartForegroundStyleScale([
                CanStatus.drank.rawValue: Color.monsterGreen,
                CanStatus.bought.rawValue: Color.statOrange,
                CanStatus.wishlist.rawValue: Color.statYellow
            ])
            .chartLegend(position: .bottom, alignment: .center, spacing: 12)
            .chartAngleSelection(value: $selectedStatusAngle)
            .frame(height: 260)

            if let bucket = selectedStatusBucket {
                StatusDrilldownPopover(
                    bucket: bucket,
                    cans: filteredCans.filter { $0.status == bucket.status }
                )
                .transition(.opacity)
            }
        }
    }

    private var flavourChartCard: some View {
        StatsCard(title: "Cans per Flavour", initiallyCollapsed: true) {
            Chart(flavourBreakdown) { bucket in
                BarMark(
                    x: .value("Count", bucket.count),
                    y: .value("Flavour", bucket.category)
                )
                .foregroundStyle(Color.flavourTag.gradient)
                .cornerRadius(4)
                .annotation(position: .trailing) {
                    Text("\(bucket.count)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                        .padding(.leading, 2)
                }

                if selectedFlavourCategory == bucket.category {
                    RuleMark(y: .value("Flavour", bucket.category))
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                }
            }
            .chartXAxis { countXAxis() }
            .chartYAxis { categoryYAxis() }
            .chartXAxisLabel("Number of Cans", position: .bottom, alignment: .center)
            .chartPlotStyle { $0.padding(.trailing, 24) }
            .chartYSelection(value: $selectedFlavourCategory)
            .frame(height: chartHeight(for: flavourBreakdown.count))

            if let selectedFlavourCategory {
                CategoryDrinksPopover(
                    title: selectedFlavourCategory,
                    cans: drinks(in: selectedFlavourCategory, by: \.flavourTags)
                )
            }
        }
    }

    private var flavourRatingChartCard: some View {
        StatsCard(title: "Rating per Flavour", initiallyCollapsed: true) {
            if flavourRatingBreakdown.isEmpty {
                Text("No rated drank drinks match the current filters.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                Chart(flavourRatingBreakdown) { bucket in
                    BarMark(
                        x: .value("Average Rating", bucket.average),
                        y: .value("Flavour", bucket.category)
                    )
                    .foregroundStyle(Color.flavourRating.gradient)
                    .cornerRadius(4)
                    .annotation(position: .trailing) {
                        Text(String(format: "%.1f", bucket.average))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                            .padding(.leading, 2)
                    }

                    if selectedRatingFlavourCategory == bucket.category {
                        RuleMark(y: .value("Flavour", bucket.category))
                            .foregroundStyle(Color.primary.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    }
                }
                .chartXAxis { ratingXAxis() }
                .chartYAxis { categoryYAxis() }
                .chartXAxisLabel("Average Rating", position: .bottom, alignment: .center)
                .chartXScale(domain: 0...5)
                .chartPlotStyle { $0.padding(.trailing, 24) }
                .chartYSelection(value: $selectedRatingFlavourCategory)
                .frame(height: chartHeight(for: flavourRatingBreakdown.count))

                if let selectedRatingFlavourCategory {
                    CategoryDrinksPopover(
                        title: selectedRatingFlavourCategory,
                        cans: ratedDrinks(in: selectedRatingFlavourCategory, by: \.flavourTags)
                    )
                }
            }
        }
    }

    private var timelineChartCard: some View {
        StatsCard(title: "Collection Growth") {
            HStack(spacing: 14) {
                if showBoughtLine {
                    Label("Bought", systemImage: "circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.statOrange)
                }
                if showDrankLine {
                    Label("Drank", systemImage: "circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterGreen)
                }
                Spacer()
            }

            Chart {
                if showBoughtLine {
                    ForEach(growthTimeline) { point in
                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("Cans", point.count),
                            series: .value("Type", "Bought")
                        )
                        .foregroundStyle(by: .value("Type", "Bought"))
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        .interpolationMethod(.monotone)
                    }
                }

                if showDrankLine {
                    ForEach(drankGrowthTimeline) { point in
                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("Cans", point.count),
                            series: .value("Type", "Drank")
                        )
                        .foregroundStyle(by: .value("Type", "Drank"))
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        .interpolationMethod(.monotone)
                    }
                }

                ForEach(timelineBoundaries) { boundary in
                    RuleMark(x: .value("Boundary", boundary.date))
                        .foregroundStyle(boundary.isYear ? Color.primary.opacity(0.35) : Color.primary.opacity(0.1))
                        .lineStyle(StrokeStyle(lineWidth: boundary.isYear ? 1.5 : 1, dash: boundary.isYear ? [] : [3, 3]))
                        .annotation(position: .top, alignment: .center, spacing: 2) {
                            Text(boundary.label)
                                .font(.caption2.weight(boundary.isYear ? .bold : .regular))
                                .foregroundStyle(boundary.isYear ? Color.primary.opacity(0.55) : Color.monsterSecondaryText.opacity(0.8))
                        }
                }

                if let selectedTimelineSummary {
                    RuleMark(x: .value("Selected date", selectedTimelineSummary.date))
                        .foregroundStyle(Color.primary.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                }
            }
            .chartForegroundStyleScale(["Bought": Color.statOrange, "Drank": Color.monsterGreen])
            .chartLegend(.hidden)
            .chartXAxis { dateXAxis() }
            .chartYAxis { countYAxis() }
            .chartYAxisLabel("Cans", position: .leading)
            .chartXSelection(value: $selectedGrowthDate)
            .frame(height: 220)

            TimelineSelectionSummary(selection: selectedTimelineSummary)
        }
    }

    private func chartHeight(for count: Int) -> CGFloat {
        max(180, CGFloat(count) * 40 + 40)
    }

    // MARK: - Axis styles

    // Integer count X axis — for horizontal bar charts
    private func countXAxis() -> some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 5)) { _ in
            AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
            AxisTick().foregroundStyle(Color.primary.opacity(0.35))
            AxisValueLabel()
                .foregroundStyle(Color.primary.opacity(0.75))
                .font(.caption)
        }
    }

    // Category name Y axis — for horizontal bar charts
    private func categoryYAxis() -> some AxisContent {
        AxisMarks { _ in
            AxisValueLabel()
                .foregroundStyle(Color.primary.opacity(0.85))
                .font(.caption)
        }
    }

    // Date X axis — for the timeline chart
    private func dateXAxis() -> some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { value in
            AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
            AxisTick().foregroundStyle(Color.primary.opacity(0.35))
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    Text(date.formatted(.dateTime.month(.abbreviated).year(.twoDigits)))
                        .font(.caption)
                        .foregroundStyle(Color.primary.opacity(0.75))
                }
            }
        }
    }

    // Integer count Y axis — for the timeline chart
    private func countYAxis() -> some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 5)) { _ in
            AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
            AxisTick().foregroundStyle(Color.primary.opacity(0.35))
            AxisValueLabel()
                .foregroundStyle(Color.primary.opacity(0.75))
                .font(.caption)
        }
    }

    private func ratingXAxis() -> some AxisContent {
        AxisMarks(values: [0, 1, 2, 3, 4, 5]) { _ in
            AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
            AxisTick().foregroundStyle(Color.primary.opacity(0.35))
            AxisValueLabel()
                .foregroundStyle(Color.primary.opacity(0.75))
                .font(.caption)
        }
    }

}

// MARK: - Supporting types

private struct StatusBucket: Identifiable {
    let status: CanStatus
    let count: Int
    var id: String { status.rawValue }
}

private struct CategoryBucket: Identifiable {
    let category: String
    let count: Int
    var id: String { category }
}

private struct AverageRatingBucket: Identifiable {
    let category: String
    let average: Double
    let count: Int
    let color: Color
    var id: String { category }
}

private struct EditionCompletionRow: Identifiable {
    let name: String
    let tried: Int
    let total: Int
    var id: String { name }
}

private struct MonthlyReportRow: Identifiable {
    let monthDate: Date
    let month: String
    let count: Int
    let averageRating: Double
    let newFlavours: Int
    var id: Date { monthDate }
}

private struct SillyDrinkScore: Identifiable {
    let can: Can
    let score: Double
    var id: PersistentIdentifier { can.persistentModelID }
}

private struct DrinkRatingComparison: Identifiable {
    let can: Can
    let series: String
    let score: Double
    var id: String { "\(can.persistentModelID)-\(series)" }
}

private struct RatingVsSillyAverageShareCard: View {
    let rows: [DrinkRatingComparison]

    private var drinkCount: Int {
        Set(rows.map { $0.can.persistentModelID }).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Color.monsterGreen)
                Spacer()
                Text("Rating vs Silly Avg")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white.opacity(0.75))
            }

            Text("Main rating compared with average silly score")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.monsterSecondaryText)

            Chart(rows) { row in
                BarMark(
                    x: .value("Score", row.score),
                    y: .value("Drink", row.can.name),
                    height: .fixed(9)
                )
                .foregroundStyle(by: .value("Score Type", row.series))
                .position(by: .value("Score Type", row.series))
                .cornerRadius(3)
                .annotation(position: .trailing) {
                    Text(String(format: "%.1f", row.score))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                }
            }
            .chartForegroundStyleScale([
                "Rating": Color.statYellow,
                "Silly Avg": Color.monsterGreen
            ])
            .chartXAxis {
                AxisMarks(values: Array(stride(from: 0.0, through: 5.0, by: 1.0))) { value in
                    AxisGridLine().foregroundStyle(.white.opacity(0.12))
                    AxisValueLabel().foregroundStyle(.white.opacity(0.75))
                }
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisValueLabel().foregroundStyle(.white.opacity(0.75))
                }
            }
            .chartXScale(domain: 0...5)
            .chartLegend(position: .bottom, alignment: .center)
            .frame(height: max(220, CGFloat(drinkCount) * 30))

            Spacer(minLength: 0)
        }
        .padding(26)
        .background(
            LinearGradient(
                colors: [Color.monsterBackground, Color.monsterCard],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }
}

private struct SillyScatterPoint: Identifiable {
    let id: String
    let can: Can
    let taste: Double
    let chaos: Double
    var buyAgainLabel: String { can.buyAgain?.shortLabel ?? "Unsure" }
}

private struct SillyCategoryAverage: Identifiable {
    let category: String
    let metric: String
    let average: Double
    let color: Color
    var id: String { "\(category)-\(metric)" }
}

private struct SillyHighlight: Identifiable {
    let title: String
    let systemImage: String
    let can: Can?
    let value: Double?
    let color: Color
    let unlockPrompt: String
    let criteria: String
    var id: String { title }
}

private struct YearReviewSummary {
    let year: Int
    let totalCans: Int
    let topFlavour: String
    let topRated: String
    let longestStreak: Int
    let estimatedSpend: Double
}

private struct GrowthPoint: Identifiable {
    let id: String
    let date: Date
    let count: Int
}

private struct TimelineSelection {
    let date: Date
    let boughtCount: Int
    let drankCount: Int
}

private struct RatingBucket: Identifiable {
    let rating: Double
    let count: Int
    var id: Double { rating }
}

private struct DualRatingBucket: Identifiable {
    let rating: Double
    let ratingLabel: String
    let series: String
    let count: Int
    var id: String { "\(rating)-\(series)" }
}

private struct SillyRatingDrinkValue: Identifiable {
    let can: Can
    let value: Double
    let valueLabel: String
    var id: String { "\(can.persistentModelID)-\(valueLabel)" }
}

private struct SillyRatingBreakdownDetails {
    let ratingLabel: String
    let mainRatings: [SillyRatingDrinkValue]
    let sillyAverages: [SillyRatingDrinkValue]
}

private struct TimelineBoundary: Identifiable {
    let date: Date
    let label: String
    let isYear: Bool
    var id: Date { date }
}

private struct TimelineSelectionSummary: View {
    let selection: TimelineSelection?

    var body: some View {
        HStack {
            if let selection {
                Text(selection.date.formatted(date: .abbreviated, time: .omitted))
                Spacer()
                Label("\(selection.boughtCount) Bought", systemImage: "circle.fill")
                    .foregroundStyle(Color.statOrange)
                Label("\(selection.drankCount) Drank", systemImage: "circle.fill")
                    .foregroundStyle(Color.monsterGreen)
            } else {
                Text(" ")
                Spacer()
            }
        }
        .font(.caption)
        .padding(8)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}

private struct StatusDrilldownPopover: View {
    let bucket: StatusBucket
    let cans: [Can]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: bucket.status.systemImage)
                .font(.headline)
                .foregroundStyle(bucket.status.tint)
                .frame(width: 32, height: 32)
                .background(bucket.status.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(bucket.status.rawValue)
                        .fontWeight(.bold)
                    Spacer()
                    Text("\(bucket.count) can\(bucket.count == 1 ? "" : "s")")
                        .foregroundStyle(.secondary)
                }

                if !cans.isEmpty {
                    Divider().opacity(0.4)
                    ForEach(Array(cans.prefix(5))) { can in
                        NavigationLink(value: can) {
                            Text(can.name)
                                .lineLimit(1)
                                .foregroundStyle(Color.monsterGreen)
                        }
                        .buttonStyle(.plain)
                    }
                    if cans.count > 5 {
                        Text("+ \(cans.count - 5) more")
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .font(.caption)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(bucket.status.tint.opacity(0.25), lineWidth: 1)
        )
    }
}

private struct CategoryDrinksPopover: View {
    let title: String
    let cans: [Can]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .fontWeight(.bold)

            ForEach(Array(cans.prefix(6))) { can in
                NavigationLink(value: can) {
                    Text(can.name)
                        .lineLimit(1)
                        .foregroundStyle(Color.monsterGreen)
                }
                .buttonStyle(.plain)
            }

            if cans.count > 6 {
                Text("+ \(cans.count - 6) more")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .padding(8)
        .frame(maxWidth: 220, alignment: .leading)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}

private struct SillyRatingBreakdownPopover: View {
    let details: SillyRatingBreakdownDetails

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(details.ratingLabel)
                .fontWeight(.bold)

            ratingSection(title: "Rating", values: details.mainRatings, color: Color.statYellow)
            ratingSection(title: "Silly Avg", values: details.sillyAverages, color: Color.monsterGreen)
        }
        .font(.caption)
        .padding(8)
        .frame(maxWidth: 280, alignment: .leading)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func ratingSection(title: String, values: [SillyRatingDrinkValue], color: Color) -> some View {
        if !values.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .fontWeight(.semibold)
                    .foregroundStyle(color)

                ForEach(Array(values.prefix(6))) { value in
                    NavigationLink(value: value.can) {
                        HStack(spacing: 8) {
                            Text(value.can.name)
                                .lineLimit(1)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 8)
                            Text(value.valueLabel)
                                .fontWeight(.semibold)
                                .foregroundStyle(color)
                        }
                    }
                    .buttonStyle(.plain)
                }

                if values.count > 6 {
                    Text("+ \(values.count - 6) more")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct SummaryStat: View {
    let label: String
    let systemImage: String
    let count: Int
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(color)
            Text("\(count)")
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(color.opacity(0.45), lineWidth: 1.5)
        )
    }
}

private struct MeasurementStat: View {
    let label: String
    let systemImage: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(color)
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
        }
        .frame(minWidth: 150, maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(color.opacity(0.45), lineWidth: 1.5)
        )
    }
}

private struct MeasurementStatGrid: View {
    let items: [MeasurementStatItem]
    private let twoColumns = [
        GridItem(.flexible(minimum: 150), spacing: 10),
        GridItem(.flexible(minimum: 150), spacing: 10)
    ]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                statCards
            }

            LazyVGrid(columns: twoColumns, spacing: 10) {
                statCards
            }

            VStack(spacing: 10) {
                statCards
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var statCards: some View {
        ForEach(items) { item in
            MeasurementStat(
                label: item.label,
                systemImage: item.systemImage,
                value: item.value,
                color: item.color
            )
        }
    }
}

private struct MeasurementStatItem: Identifiable {
    let label: String
    let systemImage: String
    let value: String
    let color: Color
    var id: String { label }
}


private struct TopRatingCard: View {
    let title: String
    let bucket: AverageRatingBucket

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "crown.fill")
                    .foregroundStyle(bucket.color)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.monsterSecondaryText)
                Spacer()
            }

            Text(bucket.category)
                .font(.headline.weight(.bold))
                .lineLimit(1)

            HStack(spacing: 8) {
                StarRatingDisplay(rating: bucket.average, size: 13, spacing: 1)
                Text(String(format: "%.1f", bucket.average))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(bucket.color)
            }

            Text("\(bucket.count) rated drink\(bucket.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(bucket.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(bucket.color.opacity(0.3), lineWidth: 1)
        )
    }
}

private struct SillyHighlightCard: View {
    let highlight: SillyHighlight
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: highlight.systemImage)
                        .foregroundStyle(highlight.color)
                    Text(highlight.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                    Spacer()
                }

                if let can = highlight.can {
                    Text(can.name)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(2)
                        .foregroundStyle(.primary)

                    if let value = highlight.value {
                        HStack(spacing: 6) {
                            StarRatingDisplay(rating: value, size: 11, spacing: 1)
                            Text(String(format: "%.1f", value))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(highlight.color)
                        }
                    }
                } else {
                    Text(highlight.unlockPrompt)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .padding(12)
            .background(highlight.color.opacity(isSelected ? 0.18 : 0.10), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(highlight.color.opacity(isSelected ? 0.65 : 0.28), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(highlight.title)
        .accessibilityHint("Shows award details below the awards grid")
    }
}

private struct SillyHighlightInfoPanel: View {
    let highlight: SillyHighlight

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: highlight.systemImage)
                    .foregroundStyle(highlight.color)
                Text(highlight.title)
                    .font(.subheadline.weight(.bold))
                Spacer()
            }

            Text(highlight.unlockPrompt)
                .foregroundStyle(Color.monsterSecondaryText)

            Text("Criteria: \(highlight.criteria)")
                .fontWeight(.semibold)
                .foregroundStyle(highlight.color)
        }
        .font(.caption)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlight.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(highlight.color.opacity(0.28), lineWidth: 1)
        )
        .padding(.top, 4)
    }
}

private struct SillyScoreGrid: View {
    let can: Can
    let average: Double?

    private var rows: [SillyScoreMetric] {
        [
            SillyScoreMetric(title: "Taste", systemImage: "mouth.fill", value: can.tasteRating, color: .statYellow),
            SillyScoreMetric(title: "Design", systemImage: "paintpalette.fill", value: can.canDesignRating, color: .flavourTag),
            SillyScoreMetric(title: "Chaos", systemImage: "sparkles", value: can.chaosRating, color: .statRed),
            SillyScoreMetric(title: "Attachment", systemImage: "heart.fill", value: can.emotionalAttachmentRating, color: .statOrange),
            SillyScoreMetric(title: "Silly Avg", systemImage: "star.circle.fill", value: average, color: .monsterGreen)
        ]
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 8) {
                    Label(row.title, systemImage: row.systemImage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(row.color)
                    if let value = row.value {
                        StarRatingDisplay(rating: value, size: 12, spacing: 1)
                        Text(String(format: "%.1f", value))
                            .font(.title3.weight(.bold))
                    } else {
                        Text("Not rated")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.monsterSecondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

private struct SillyScoreMetric: Identifiable {
    let title: String
    let systemImage: String
    let value: Double?
    let color: Color
    var id: String { title }
}

private struct ReviewMetric: View {
    let label: String
    let value: String
    let systemImage: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(color)
            Text(value)
                .font(.headline.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .padding(12)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct ComparisonDrinkCard: View {
    let can: Can

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(can.name)
                .font(.headline.weight(.bold))
                .lineLimit(2)
            if can.rating > 0 {
                StarRatingDisplay(rating: can.rating, size: 13, spacing: 1)
            }
            Text(can.dateDrank?.formatted(date: .abbreviated, time: .omitted) ?? "Not logged")
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
            Text(can.displaySize.rawValue)
                .font(.caption.weight(.semibold))
            Text(String(format: "£%.2f", can.estimatedPrice))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.monsterGreen)
            Text((can.editionTags + can.specialTags + can.flavourTags).map(\.name).joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
                .lineLimit(3)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct YearReviewShareCard: View {
    let summary: YearReviewSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Color.monsterGreen)
                Spacer()
                Text(verbatim: String(summary.year))
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.75))
            }

            Text("Year in Review")
                .font(.system(size: 42, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)

            VStack(spacing: 12) {
                shareMetric("Total cans", "\(summary.totalCans)", "bolt.fill", .monsterGreen)
                shareMetric("Top flavour", summary.topFlavour, "tag.fill", .flavourTag)
                shareMetric("Top rated", summary.topRated, "star.fill", .statYellow)
                shareMetric("Longest streak", "\(summary.longestStreak) days", "calendar.badge.checkmark", .statOrange)
                shareMetric("Estimated spend", String(format: "£%.2f", summary.estimatedSpend), "sterlingsign.circle.fill", .monsterGreen)
            }

            Spacer()
        }
        .padding(28)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.10, blue: 0.09),
                    Color(red: 0.13, green: 0.18, blue: 0.14)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private func shareMetric(_ label: String, _ value: String, _ systemImage: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(color)
                .frame(width: 36, height: 36)
                .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.6))
                Text(value)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer()
        }
        .padding(14)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct SillyScoreShareCard: View {
    let can: Can
    let average: Double?

    private var rows: [SillyScoreMetric] {
        [
            SillyScoreMetric(title: "Taste", systemImage: "mouth.fill", value: can.tasteRating, color: .statYellow),
            SillyScoreMetric(title: "Can Design", systemImage: "paintpalette.fill", value: can.canDesignRating, color: .flavourTag),
            SillyScoreMetric(title: "Chaos", systemImage: "sparkles", value: can.chaosRating, color: .statRed),
            SillyScoreMetric(title: "Attachment", systemImage: "heart.fill", value: can.emotionalAttachmentRating, color: .statOrange),
            SillyScoreMetric(title: "Silly Avg", systemImage: "star.circle.fill", value: average, color: .monsterGreen)
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Color.monsterGreen)
                Spacer()
                Text("Silly Stats")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white.opacity(0.7))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(can.name)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Text("Silly Scorecard")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.monsterGreen)
            }

            VStack(spacing: 12) {
                ForEach(rows) { row in
                    HStack(spacing: 12) {
                        Image(systemName: row.systemImage)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(row.color)
                            .frame(width: 36, height: 36)
                            .background(row.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 9))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white.opacity(0.62))
                            if let value = row.value {
                                StarRatingDisplay(rating: value, size: 14, spacing: 2)
                            } else {
                                Text("Not rated")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.72))
                            }
                        }

                        Spacer()

                        Text(row.value.map { String(format: "%.1f", $0) } ?? "-")
                            .font(.title2.weight(.heavy))
                            .foregroundStyle(.white)
                    }
                    .padding(14)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                }
            }

            Spacer()
        }
        .padding(28)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.10, blue: 0.09),
                    Color(red: 0.13, green: 0.18, blue: 0.14)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }
}

private struct CalendarDayPopover: View {
    let date: Date
    let cans: [Can]
    let onSelectCan: (Can) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(date.formatted(date: .abbreviated, time: .omitted))
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)

            ForEach(cans, id: \.persistentModelID) { can in
                Button {
                    onSelectCan(can)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.monsterGreen)
                        Text(can.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if can.rating > 0 {
                            Spacer()
                            StarRatingDisplay(rating: can.rating, size: 10, spacing: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .presentationCompactAdaptation(.popover)
    }
}

private struct StatsCard<Content: View>: View {
    let title: String
    var initiallyCollapsed: Bool = false
    @ViewBuilder var content: () -> Content
    @State private var isCollapsed: Bool = false

    init(title: String, initiallyCollapsed: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.initiallyCollapsed = initiallyCollapsed
        self._isCollapsed = State(initialValue: initiallyCollapsed)
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCollapsed ? 0 : 12) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    isCollapsed.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterSecondaryText)
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isCollapsed)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !isCollapsed {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color.monsterCard)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isCollapsed)
    }
}

private struct MonthlyBreakdownView: View {
    @Query private var allCans: [Can]

    private struct MonthSection: Identifiable {
        let monthDate: Date
        let label: String
        let cans: [Can]
        let averageRating: Double
        let topFlavour: String?
        var id: Date { monthDate }
    }

    private var sections: [MonthSection] {
        let calendar = Calendar.current
        let drankCans = allCans.filter { $0.status == .drank }
        let grouped = Dictionary(grouping: drankCans) { can in
            calendar.dateInterval(of: .month, for: can.dateDrank ?? can.dateAdded)?.start
                ?? calendar.startOfDay(for: can.dateAdded)
        }
        return grouped.map { monthStart, monthCans in
            let ratings = monthCans.map(\.rating).filter { $0 > 0 }
            let avg = ratings.isEmpty ? 0.0 : ratings.reduce(0, +) / Double(ratings.count)
            var flavourCounts: [String: Int] = [:]
            for can in monthCans {
                for tag in can.flavourTags { flavourCounts[tag.name, default: 0] += 1 }
            }
            let topFlavour = flavourCounts.max(by: { $0.value < $1.value })?.key
            return MonthSection(
                monthDate: monthStart,
                label: monthStart.formatted(.dateTime.month(.wide).year()),
                cans: monthCans.sorted { ($0.dateDrank ?? $0.dateAdded) > ($1.dateDrank ?? $1.dateAdded) },
                averageRating: avg,
                topFlavour: topFlavour
            )
        }
        .sorted { $0.monthDate > $1.monthDate }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(sections) { section in
                    monthCard(for: section)
                }
            }
            .padding()
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Monthly Breakdown")
        .sippedInlineNavigationTitle()
        .background(Color.monsterBackground.ignoresSafeArea())
    }

    private func monthCard(for section: MonthSection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(section.label)
                        .font(.headline.weight(.bold))
                    HStack(spacing: 10) {
                        Label {
                            Text(verbatim: "\(section.cans.count) can\(section.cans.count == 1 ? "" : "s")")
                        } icon: {
                            Image(systemName: "bolt.fill")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.monsterGreen)
                        if section.averageRating > 0 {
                            StarRatingDisplay(rating: section.averageRating, size: 10, spacing: 1)
                        }
                    }
                }
                Spacer()
                if let topFlavour = section.topFlavour {
                    Text(topFlavour)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.flavourTag, in: Capsule())
                }
            }

            Divider()

            VStack(spacing: 6) {
                ForEach(section.cans, id: \.persistentModelID) { can in
                    NavigationLink(value: can) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(can.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                if let date = can.dateDrank {
                                    Text(date.formatted(.dateTime.day().month(.abbreviated)))
                                        .font(.caption)
                                        .foregroundStyle(Color.monsterSecondaryText)
                                }
                            }
                            Spacer()
                            if can.rating > 0 {
                                StarRatingDisplay(rating: can.rating, size: 10, spacing: 1)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.monsterSecondaryText)
                        }
                        .padding(10)
                        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

#Preview {
    @Previewable @State var path: [Can] = []
    StatsView(navigationPath: $path)
        .modelContainer(for: Can.self, inMemory: true)
}
