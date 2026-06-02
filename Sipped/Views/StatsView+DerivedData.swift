import SwiftUI
import SwiftData
import Charts

extension StatsView {
    // Derived analytics are isolated from the view tree so SwiftUI body type-checking stays smaller.
    var filteredCans: [Can] {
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

    var flavourNames: [String] {
        tagNames(for: .flavour)
    }

    var editionNames: [String] {
        tagNames(for: .edition)
    }

    var specialNames: [String] {
        tagNames(for: .special)
    }

    var drankCount: Int { filteredCans.filter { $0.status == .drank }.count }
    var boughtCount: Int { filteredCans.filter { $0.status == .bought }.count }
    var wishlistCount: Int { filteredCans.filter { $0.status == .wishlist }.count }
    var flavourTagCount: Int { Set(filteredCans.flatMap { $0.flavourTags.map(\.persistentModelID) }).count }
    var editionTagCount: Int { Set(filteredCans.flatMap { $0.editionTags.map(\.persistentModelID) }).count }
    var specialTagCount: Int { Set(filteredCans.flatMap { $0.specialTags.map(\.persistentModelID) }).count }
    var totalCaffeineMilligrams: Int {
        filteredCans.reduce(0) { $0 + $1.caffeineMilligrams }
    }

    var totalTaurineMilligrams: Int {
        filteredCans.reduce(0) { $0 + $1.taurineMilligrams }
    }
    var totalSugarGrams: Int {
        filteredCans.reduce(0) { $0 + $1.sugarGrams }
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

    var statusBreakdown: [StatusBucket] {
        CanStatus.allCases.map { status in
            StatusBucket(status: status, count: filteredCans.filter { $0.status == status }.count)
        }
    }

    var flavourBreakdown: [CategoryBucket] {
        Array(bucket(by: \.flavourTags).prefix(5))
    }

    var editionRatingBreakdown: [AverageRatingBucket] {
        averageRatingBuckets(by: \.editionTags, color: .editionTag)
    }

    var flavourRatingBreakdown: [AverageRatingBucket] {
        Array(averageRatingBuckets(by: \.flavourTags, color: .flavourTag).prefix(5))
    }

    var topEditionRating: AverageRatingBucket? {
        editionRatingBreakdown.first
    }

    var topFlavourRating: AverageRatingBucket? {
        flavourRatingBreakdown.first
    }

    var drankCansForStats: [Can] {
        filteredCans.filter { $0.status == .drank }
    }

    var totalEstimatedSpend: Double {
        filteredCans
            .filter { $0.status != .wishlist }
            .reduce(0) { $0 + $1.estimatedPrice }
    }

    var growthTimeline: [GrowthPoint] {
        let sorted = filteredCans
            .filter { $0.status == .bought || $0.status == .drank }
            .sorted { $0.dateAdded < $1.dateAdded }
        let points = sorted.enumerated().map { idx, can in
            GrowthPoint(id: "bought-\(idx)", date: can.dateAdded, count: idx + 1)
        }
        return timelineWithBaseline(points, prefix: "bought")
    }

    var drankGrowthTimeline: [GrowthPoint] {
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

    var snappedRatingSelection: Double? {
        guard let v = selectedRatingValue else { return nil }
        let snapped = round(v * 2) / 2
        return ratingHistogram.contains { $0.rating == snapped && $0.count > 0 } ? snapped : nil
    }

    func cans(ratedAt rating: Double) -> [Can] {
        drankCansForStats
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
        guard count > 0 else { return Color.monsterCardElevated }
        return Color.flavourTag.opacity(min(0.25 + (Double(count) * 0.18), 1.0))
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

    func yearReviewImage(_ summary: YearReviewSummary) -> Image? {
        renderedShareImage(width: 420, height: 560) {
            YearReviewShareCard(summary: summary)
        }
    }

    func sillyScorecardImage(for can: Can, average: Double?) -> Image? {
        renderedShareImage(width: 420, height: 560) {
            SillyScoreShareCard(can: can, average: average)
        }
    }

    func ratingVsSillyAverageImage() -> Image? {
        let rows = ratingVsSillyAverageRows
        let drinkCount = Set(rows.map { $0.can.persistentModelID }).count
        let height = max(420, CGFloat(drinkCount) * 34 + 150)
        return renderedShareImage(width: 520, height: height) {
            RatingVsSillyAverageShareCard(rows: rows)
        }
    }

    func renderedShareImage<Content: View>(
        width: CGFloat,
        height: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> Image? {
        let renderer = ImageRenderer(
            content: content()
                .frame(width: width, height: height)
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


    func relevantDate(_ can: Can) -> Date {
        if can.status == .drank, let dateDrank = can.dateDrank { return dateDrank }
        return can.dateAdded
    }
}
