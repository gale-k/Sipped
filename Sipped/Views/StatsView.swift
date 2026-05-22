import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query private var cans: [Can]
    @Query(sort: \Tag.name) private var allTags: [Tag]

    @State private var selectedStatus: CanStatus?
    @State private var selectedEditionName: String = Self.allTagSelection
    @State private var selectedFlavourName: String = Self.allTagSelection
    @State private var selectedGrowthDate: Date?
    @State private var selectedEditionCategory: String?
    @State private var selectedFlavourCategory: String?
    @State private var selectedRatingFlavourCategory: String?
    @State private var selectedStatusAngle: Int?
    @State private var comparisonCanAID: PersistentIdentifier?
    @State private var comparisonCanBID: PersistentIdentifier?

    private static let allTagSelection = "All"

    var body: some View {
        NavigationStack {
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
                            yearReviewCard
                            if selectedStatus == nil {
                                statusChartCard
                            }
                            drinkingCalendarCard
                            editionCompletionCard
                            editionChartCard
                            flavourChartCard
                            flavourRatingChartCard
                            ratingHistogramCard
                            headToHeadCard
                            monthlyReportCard
                            timelineChartCard
                            achievementsCard
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Stats")
            .sippedNavBarStyle()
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
            return true
        }
    }

    private var flavourNames: [String] {
        tagNames(for: .flavour)
    }

    private var editionNames: [String] {
        tagNames(for: .edition)
    }

    private var drankCount: Int { filteredCans.filter { $0.status == .drank }.count }
    private var boughtCount: Int { filteredCans.filter { $0.status == .bought }.count }
    private var wishlistCount: Int { filteredCans.filter { $0.status == .wishlist }.count }
    private var flavourTagCount: Int { Set(filteredCans.flatMap { $0.flavourTags.map(\.persistentModelID) }).count }
    private var editionTagCount: Int { Set(filteredCans.flatMap { $0.editionTags.map(\.persistentModelID) }).count }
    private var totalCaffeineMilligrams: Int {
        filteredCans
            .filter { $0.status == .drank }
            .reduce(0) { $0 + $1.caffeineMilligrams }
    }

    private var totalTaurineMilligrams: Int {
        filteredCans
            .filter { $0.status == .drank }
            .reduce(0) { $0 + $1.taurineMilligrams }
    }
    private var isShowingAllStats: Bool {
        selectedStatus == nil
            && selectedEditionName == Self.allTagSelection
            && selectedFlavourName == Self.allTagSelection
    }

    private var statusBreakdown: [StatusBucket] {
        CanStatus.allCases.map { status in
            StatusBucket(status: status, count: filteredCans.filter { $0.status == status }.count)
        }
    }

    private var editionBreakdown: [CategoryBucket] {
        bucket(by: \.editionTags)
    }

    private var flavourBreakdown: [CategoryBucket] {
        bucket(by: \.flavourTags)
    }

    private var editionRatingBreakdown: [AverageRatingBucket] {
        averageRatingBuckets(by: \.editionTags, color: .editionTag)
    }

    private var flavourRatingBreakdown: [AverageRatingBucket] {
        averageRatingBuckets(by: \.flavourTags, color: .flavourRating)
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
        filteredCans.reduce(0) { $0 + $1.estimatedPrice }
    }

    private var growthTimeline: [GrowthPoint] {
        let sorted = filteredCans
            .compactMap { can in can.dateDrank.map { (can: can, dateDrank: $0) } }
            .sorted { $0.dateDrank < $1.dateDrank }
        return sorted.enumerated().map { idx, can in
            GrowthPoint(id: idx, date: can.dateDrank, count: idx + 1)
        }
    }

    private var ratingHistogram: [RatingBucket] {
        let rated = drankCansForStats.filter { $0.rating > 0 }
        return stride(from: 0.5, through: 5.0, by: 0.5).map { r in
            RatingBucket(rating: r, count: rated.filter { $0.rating == r }.count)
        }
    }

    private var timelineBoundaries: [TimelineBoundary] {
        guard let firstDate = growthTimeline.first?.date,
              let lastDate = growthTimeline.last?.date else { return [] }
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

    private var selectedGrowthPoint: GrowthPoint? {
        guard let selectedGrowthDate else { return nil }
        return growthTimeline.min {
            abs($0.date.timeIntervalSince(selectedGrowthDate)) < abs($1.date.timeIntervalSince(selectedGrowthDate))
        }
    }

    private var achievements: [Achievement] {
        makeAchievements()
            .sorted { lhs, rhs in
                switch (lhs.unlockedAt, rhs.unlockedAt) {
                case let (lhsDate?, rhsDate?):
                    if lhsDate == rhsDate { return lhs.name < rhs.name }
                    return lhsDate > rhsDate
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.name < rhs.name
                }
            }
    }

    private var unlockedAchievementCount: Int {
        achievements.filter(\.isUnlocked).count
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

    private func drinks(in category: String, by keyPath: KeyPath<Can, [Tag]>) -> [String] {
        filteredCans
            .filter { can in
                let tags = can[keyPath: keyPath]
                if category == "Unspecified" {
                    return tags.isEmpty
                }
                return tags.contains { $0.name == category }
            }
            .map(\.name)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private func ratedDrinks(in category: String, by keyPath: KeyPath<Can, [Tag]>) -> [String] {
        filteredCans
            .filter { can in
                can.status == .drank
                    && can.rating > 0
                    && can[keyPath: keyPath].contains { $0.name == category }
            }
            .map(\.name)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private func formattedMilligrams(_ milligrams: Int) -> String {
        if milligrams >= 1000 {
            let grams = Double(milligrams) / 1000.0
            return grams == floor(grams) ? "\(Int(grams))g" : String(format: "%.1fg", grams)
        }
        return "\(milligrams)mg"
    }

    private var editionCompletionRows: [EditionCompletionRow] {
        return editionNames.map { editionName in
            let tag = allTags.first { $0.name == editionName && $0.kind == .edition }
            let cansInEdition = cans.filter { $0.editionTags.contains { $0.name == editionName } }
            let tried = cansInEdition.filter { $0.status == .drank }.count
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

    private func makeAchievements() -> [Achievement] {
        let drankCans = cans.filter { $0.status == .drank }
        let ratedCans = drankCans.filter { $0.rating > 0 }
        let drankDates = drankCans.compactMap(\.dateDrank).map { Calendar.current.startOfDay(for: $0) }
        let uniqueDrankDates = Array(Set(drankDates)).sorted()
        let uniqueTagCount = Set(allTags.map(\.persistentModelID)).count
        let boughtCount = cans.filter { $0.status == .bought }.count
        let totalCaffeine = drankCans.reduce(0) { $0 + $1.caffeineMilligrams }
        let totalSpend = cans.reduce(0) { $0 + $1.estimatedPrice }
        let collectionEvidenceDate = cans.map(\.dateAdded).max()
        let drankEvidenceDate = latestEvidenceDate(for: drankCans)

        return [
            Achievement(
                name: "First Sip",
                description: "Add your first Drank drink.",
                systemImage: "cup.and.saucer.fill",
                unlockedAt: nthDate(from: drankCans, threshold: 1, date: \.dateDrank)
            ),
            Achievement(
                name: "Brand New",
                description: "Add your very first drink to the collection.",
                systemImage: "plus.circle.fill",
                unlockedAt: nthDate(from: cans, threshold: 1, date: \.dateAdded)
            ),
            Achievement(
                name: "Collector",
                description: "Add 10 drinks to your collection.",
                systemImage: "square.grid.2x2.fill",
                unlockedAt: nthDate(from: cans, threshold: 10, date: \.dateAdded)
            ),
            Achievement(
                name: "Hoarder",
                description: "Add 50 drinks to your collection.",
                systemImage: "shippingbox.fill",
                unlockedAt: nthDate(from: cans, threshold: 50, date: \.dateAdded)
            ),
            Achievement(
                name: "Flavour Explorer",
                description: "Try 10 different Flavour tags.",
                systemImage: "tag.fill",
                unlockedAt: drankTagThresholdDate(from: drankCans, threshold: 10, keyPath: \.flavourTags)
            ),
            Achievement(
                name: "Flavour Master",
                description: "Try 25 different Flavour tags.",
                systemImage: "tag.fill",
                unlockedAt: drankTagThresholdDate(from: drankCans, threshold: 25, keyPath: \.flavourTags)
            ),
            Achievement(
                name: "Edition Hunter",
                description: "Collect drinks across 5 different Edition tags.",
                systemImage: "sparkles",
                unlockedAt: uniqueTagThresholdDate(from: cans, threshold: 5, keyPath: \.editionTags)
            ),
            Achievement(
                name: "Picky Drinker",
                description: "Rate a drink 1 star.",
                systemImage: "star.leadinghalf.filled",
                unlockedAt: firstEvidenceDate(in: ratedCans.filter { $0.rating <= 1 })
            ),
            Achievement(
                name: "Zero Stars",
                description: "Mark at least one drink with Buy Again: No.",
                systemImage: BuyAgain.no.systemImage,
                unlockedAt: firstEvidenceDate(in: cans.filter { $0.buyAgain == .no })
            ),
            Achievement(
                name: "Top Shelf",
                description: "Rate a drink 5 stars.",
                systemImage: "star.fill",
                unlockedAt: firstEvidenceDate(in: ratedCans.filter { $0.rating >= 5 })
            ),
            Achievement(
                name: "Critic",
                description: "Rate 10 drinks.",
                systemImage: "text.bubble.fill",
                unlockedAt: nthDate(from: ratedCans, threshold: 10, date: \.dateDrank)
            ),
            Achievement(
                name: "Wishful Thinking",
                description: "Add 5 drinks to your Wishlist.",
                systemImage: CanStatus.wishlist.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.status == .wishlist }, threshold: 5, date: \.dateAdded)
            ),
            Achievement(
                name: "Window Shopper",
                description: "Add 10 drinks to Wishlist.",
                systemImage: CanStatus.wishlist.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.status == .wishlist }, threshold: 10, date: \.dateAdded)
            ),
            Achievement(
                name: "On a Mission",
                description: "Have 10 drinks in Bought status at once.",
                systemImage: CanStatus.bought.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.status == .bought }, threshold: 10, date: \.dateAdded)
            ),
            Achievement(
                name: "The Completionist",
                description: "Have zero drinks in Bought status and at least 1 Drank.",
                systemImage: "checkmark.seal.fill",
                unlockedAt: boughtCount == 0 && !drankCans.isEmpty ? drankEvidenceDate : nil
            ),
            Achievement(
                name: "Dedicated",
                description: "Have at least one drank date in each of 4 consecutive calendar weeks.",
                systemImage: "calendar",
                unlockedAt: consecutiveWeekDate(uniqueDrankDates, minimumWeeks: 4)
            ),
            Achievement(
                name: "Taking a Break",
                description: "Have a 7-day gap between two consecutive drank dates.",
                systemImage: "pause.circle.fill",
                unlockedAt: drankDateGapDate(uniqueDrankDates, minimumGapDays: 7)
            ),
            Achievement(
                name: "Century",
                description: "Log 100 total Drank drinks.",
                systemImage: "number.circle.fill",
                unlockedAt: nthDate(from: drankCans, threshold: 100, date: \.dateDrank)
            ),
            Achievement(
                name: "Caffeine Addict",
                description: "Accumulate 10,000mg total caffeine from Drank drinks.",
                systemImage: "bolt.fill",
                unlockedAt: totalCaffeine >= 10_000 ? cumulativeCaffeineDate(drankCans, threshold: 10_000) : nil
            ),
            Achievement(
                name: "Sugar Rush",
                description: "Accumulate 50,000mg total caffeine across all Drank drinks.",
                systemImage: "bolt.fill",
                unlockedAt: totalCaffeine >= 50_000 ? cumulativeCaffeineDate(drankCans, threshold: 50_000) : nil
            ),
            Achievement(
                name: "Loyal Customer",
                description: "Mark 10 drinks with Buy Again: Yes.",
                systemImage: BuyAgain.yes.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.buyAgain == .yes }, threshold: 10, date: \.dateDrank)
            ),
            Achievement(
                name: "On the Fence",
                description: "Mark 5 drinks with Buy Again: Unsure.",
                systemImage: BuyAgain.unsure.systemImage,
                unlockedAt: nthDate(from: cans.filter { $0.buyAgain == .unsure }, threshold: 5, date: \.dateDrank)
            ),
            Achievement(
                name: "Shutterbug",
                description: "Attach a photo to 10 drinks.",
                systemImage: "camera.fill",
                unlockedAt: nthDate(from: cans.filter { $0.photoData != nil }, threshold: 10, date: \.dateAdded)
            ),
            Achievement(
                name: "Wordsmith",
                description: "Add notes to 10 drinks.",
                systemImage: "note.text",
                unlockedAt: nthDate(from: cans.filter { !$0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }, threshold: 10, date: \.dateAdded)
            ),
            Achievement(
                name: "Weekend Warrior",
                description: "Log drinks on both Saturday and Sunday of the same weekend.",
                systemImage: "calendar.day.timeline.left",
                unlockedAt: weekendWarriorDate(uniqueDrankDates)
            ),
            Achievement(
                name: "Monday Motivation",
                description: "Log any drink on a Monday.",
                systemImage: "calendar.badge.clock",
                unlockedAt: weekdayDrankDate(uniqueDrankDates, weekday: 2)
            ),
            Achievement(
                name: "The Librarian",
                description: "Create 20 unique tags.",
                systemImage: "books.vertical.fill",
                unlockedAt: uniqueTagCount >= 20 ? collectionEvidenceDate : nil
            ),
            Achievement(
                name: "Tag Team",
                description: "Add both an edition and a flavour tag to a single drink.",
                systemImage: "tag.circle.fill",
                unlockedAt: cans.filter { !$0.editionTags.isEmpty && !$0.flavourTags.isEmpty }.map(\.dateAdded).min()
            ),
            Achievement(
                name: "Variety Pack",
                description: "Have drinks from 10 different edition tags in your collection.",
                systemImage: "sparkles",
                unlockedAt: uniqueTagThresholdDate(from: cans, threshold: 10, keyPath: \.editionTags)
            ),
            Achievement(
                name: "One of Each",
                description: "Have at least one drink in all three statuses at the same time.",
                systemImage: "circle.grid.3x3.fill",
                unlockedAt: CanStatus.allCases.allSatisfy({ status in cans.contains { $0.status == status } }) ? collectionEvidenceDate : nil
            ),
            Achievement(
                name: "New Year, New Can",
                description: "Log a drink on January 1st of any year.",
                systemImage: "party.popper.fill",
                unlockedAt: newYearDrankDate(uniqueDrankDates)
            ),
            Achievement(
                name: "The Historian",
                description: "Have drank dates spanning more than 365 days apart.",
                systemImage: "clock.fill",
                unlockedAt: historianDate(uniqueDrankDates)
            ),
            Achievement(
                name: "Globetrotter",
                description: "Log a drink with a note mentioning a country.",
                systemImage: "globe.europe.africa.fill",
                unlockedAt: firstEvidenceDate(in: drankCans.filter { mentionsCountry($0.notes) })
            ),
            Achievement(
                name: "Size Queen",
                description: "Log a 500ml and a 250ml of the same flavour.",
                systemImage: "ruler.fill",
                unlockedAt: sizeQueenDate(drankCans)
            ),
            Achievement(
                name: "No Notes No Problem",
                description: "Have 20 drinks with zero notes.",
                systemImage: "text.badge.xmark",
                unlockedAt: nthDate(from: cans.filter { $0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }, threshold: 20, date: \.dateAdded)
            ),
            Achievement(
                name: "Big Spender",
                description: "Accumulate £100 estimated total spend.",
                systemImage: "sterlingsign.circle.fill",
                unlockedAt: totalSpend >= 100 ? cumulativeSpendDate(cans, threshold: 100) : nil
            )
        ]
    }

    private func drankDateOrAdded(_ can: Can) -> Date {
        can.dateDrank ?? can.dateAdded
    }

    private func firstEvidenceDate(in cans: [Can]) -> Date? {
        cans.compactMap(\.dateDrank).min()
    }

    private func latestEvidenceDate(for cans: [Can]) -> Date? {
        cans.map(drankDateOrAdded).max()
    }

    private func nthDate(from cans: [Can], threshold: Int, date: (Can) -> Date) -> Date? {
        let dates = cans.map(date).sorted()
        guard dates.count >= threshold else { return nil }
        return dates[threshold - 1]
    }

    private func nthDate(from cans: [Can], threshold: Int, date: (Can) -> Date?) -> Date? {
        let dates = cans.compactMap(date).sorted()
        guard dates.count >= threshold else { return nil }
        return dates[threshold - 1]
    }

    private func consecutiveDrankDate(_ dates: [Date], minimumStreak: Int) -> Date? {
        guard dates.count >= minimumStreak else { return nil }
        var streak = 1
        for index in dates.indices.dropFirst() {
            let dayDelta = Calendar.current.dateComponents([.day], from: dates[index - 1], to: dates[index]).day ?? 0
            if dayDelta == 1 {
                streak += 1
                if streak >= minimumStreak { return dates[index] }
            } else if dayDelta > 1 {
                streak = 1
            }
        }
        return nil
    }

    private func drankDateGapDate(_ dates: [Date], minimumGapDays: Int) -> Date? {
        guard dates.count >= 2 else { return nil }
        for index in dates.indices.dropFirst() {
            let dayDelta = Calendar.current.dateComponents([.day], from: dates[index - 1], to: dates[index]).day ?? 0
            if dayDelta >= minimumGapDays { return dates[index] }
        }
        return nil
    }

    private func uniqueTagThresholdDate(from cans: [Can], threshold: Int, keyPath: KeyPath<Can, [Tag]>) -> Date? {
        var seenIDs: Set<PersistentIdentifier> = []
        let sortedCans = cans.sorted { drankDateOrAdded($0) < drankDateOrAdded($1) }

        for can in sortedCans {
            for tag in can[keyPath: keyPath] {
                seenIDs.insert(tag.persistentModelID)
            }
            if seenIDs.count >= threshold {
                return drankDateOrAdded(can)
            }
        }

        return nil
    }

    private func drankTagThresholdDate(from cans: [Can], threshold: Int, keyPath: KeyPath<Can, [Tag]>) -> Date? {
        var seenIDs: Set<PersistentIdentifier> = []
        let sortedCans = cans.compactMap { c -> (Can, Date)? in
            guard let d = c.dateDrank else { return nil }
            return (c, d)
        }.sorted { $0.1 < $1.1 }
        for (can, drankDate) in sortedCans {
            for tag in can[keyPath: keyPath] {
                seenIDs.insert(tag.persistentModelID)
            }
            if seenIDs.count >= threshold { return drankDate }
        }
        return nil
    }

    private func cumulativeCaffeineDate(_ cans: [Can], threshold: Int) -> Date? {
        var total = 0
        let sorted = cans.compactMap { c -> (Can, Date)? in
            guard let d = c.dateDrank else { return nil }
            return (c, d)
        }.sorted { $0.1 < $1.1 }
        for (can, drankDate) in sorted {
            total += can.caffeineMilligrams
            if total >= threshold { return drankDate }
        }
        return nil
    }

    private func sameDayDrankDate(_ cans: [Can], threshold: Int) -> Date? {
        let groupedDates = Dictionary(grouping: cans.compactMap(\.dateDrank)) { Calendar.current.startOfDay(for: $0) }
        return groupedDates.values
            .compactMap { dates in
                let sortedDates = dates.sorted()
                guard sortedDates.count >= threshold else { return nil }
                return sortedDates[threshold - 1]
            }
            .min()
    }

    private func weekendWarriorDate(_ dates: [Date]) -> Date? {
        let calendar = Calendar.current
        let sundayStarts = Set(
            dates
                .filter { calendar.component(.weekday, from: $0) == 1 }
                .map { calendar.startOfDay(for: $0) }
        )

        return dates.first { date in
            guard calendar.component(.weekday, from: date) == 7,
                  let sunday = calendar.date(byAdding: .day, value: 1, to: date) else {
                return false
            }
            return sundayStarts.contains(calendar.startOfDay(for: sunday))
        }
        .flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
    }

    private func weekdayDrankDate(_ dates: [Date], weekday: Int) -> Date? {
        dates.first { Calendar.current.component(.weekday, from: $0) == weekday }
    }

    private func newYearDrankDate(_ dates: [Date]) -> Date? {
        dates.first { date in
            let components = Calendar.current.dateComponents([.month, .day], from: date)
            return components.month == 1 && components.day == 1
        }
    }

    private func historianDate(_ dates: [Date]) -> Date? {
        guard let firstDate = dates.first else { return nil }
        return dates.first { date in
            (Calendar.current.dateComponents([.day], from: firstDate, to: date).day ?? 0) > 365
        }
    }

    private func consecutiveWeekDate(_ dates: [Date], minimumWeeks: Int) -> Date? {
        let calendar = Calendar.current
        let weeks = Dictionary(grouping: dates) { date in
            let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
            return WeekKey(year: components.yearForWeekOfYear ?? 0, week: components.weekOfYear ?? 0)
        }
        .map { key, dates in
            WeekDrankDate(key: key, date: dates.min() ?? .distantPast)
        }
        .sorted { $0.key.absoluteIndex < $1.key.absoluteIndex }

        guard weeks.count >= minimumWeeks else { return nil }

        var streak = 1
        for index in weeks.indices.dropFirst() {
            if weeks[index].key.absoluteIndex == weeks[index - 1].key.absoluteIndex + 1 {
                streak += 1
                if streak >= minimumWeeks {
                    return weeks[index].date
                }
            } else if weeks[index].key.absoluteIndex > weeks[index - 1].key.absoluteIndex + 1 {
                streak = 1
            }
        }
        return nil
    }

    private func cumulativeSpendDate(_ cans: [Can], threshold: Double) -> Date? {
        var total = 0.0
        for can in cans.sorted(by: { $0.dateAdded < $1.dateAdded }) {
            total += can.estimatedPrice
            if total >= threshold {
                return can.dateAdded
            }
        }
        return nil
    }

    private func sizeQueenDate(_ cans: [Can]) -> Date? {
        var sizesByFlavour: [PersistentIdentifier: Set<CanSize>] = [:]
        var latestDateByFlavour: [PersistentIdentifier: Date] = [:]
        let sorted = cans.compactMap { c -> (Can, Date)? in
            guard let d = c.dateDrank else { return nil }
            return (c, d)
        }.sorted { $0.1 < $1.1 }
        for (can, drankDate) in sorted {
            for tag in can.flavourTags {
                sizesByFlavour[tag.persistentModelID, default: []].insert(can.displaySize)
                latestDateByFlavour[tag.persistentModelID] = drankDate
                if sizesByFlavour[tag.persistentModelID]?.isSuperset(of: [.ml250, .ml500]) == true {
                    return latestDateByFlavour[tag.persistentModelID]
                }
            }
        }
        return nil
    }

    private func mentionsCountry(_ notes: String) -> Bool {
        let lowercased = notes.lowercased()
        let countries = [
            "france", "spain", "italy", "germany", "portugal", "netherlands", "belgium",
            "ireland", "scotland", "wales", "england", "usa", "america", "canada",
            "japan", "china", "korea", "australia", "new zealand", "mexico", "brazil"
        ]
        return countries.contains { lowercased.contains($0) }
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

            if selectedStatus != .bought && selectedStatus != .wishlist {
                HStack(spacing: 10) {
                    MeasurementStat(
                        label: "Caffeine",
                        systemImage: "bolt.fill",
                        value: formattedMilligrams(totalCaffeineMilligrams),
                        color: .statRed
                    )
                    MeasurementStat(
                        label: "Taurine",
                        systemImage: "drop.fill",
                        value: formattedMilligrams(totalTaurineMilligrams),
                        color: .flavourTag
                    )
                    MeasurementStat(
                        label: "Spent",
                        systemImage: "sterlingsign.circle.fill",
                        value: String(format: "£%.2f", totalEstimatedSpend),
                        color: .flavourRating
                    )
                }
            }

            HStack(spacing: 10) {
                SummaryStat(label: "Edition Tags", systemImage: "sparkles", count: editionTagCount, color: .editionTag)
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
        let today = calendar.startOfDay(for: .now)
        let rawStart = calendar.date(byAdding: .day, value: -119, to: today) ?? today
        // Snap back to Monday so every column is Mon→Sun and rows match the weekday labels
        let weekday = calendar.component(.weekday, from: rawStart) // 1=Sun, 2=Mon…7=Sat
        let offsetToMonday = -((weekday - 2 + 7) % 7)
        let start = calendar.date(byAdding: .day, value: offsetToMonday, to: rawStart) ?? rawStart
        let totalDays = (calendar.dateComponents([.day], from: start, to: today).day ?? 119) + 1
        let days = (0..<totalDays).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let weeks = stride(from: 0, to: days.count, by: 7).map { startIndex in
            Array(days[startIndex..<min(startIndex + 7, days.count)])
        }
        let counts = Dictionary(grouping: drankCansForStats.compactMap(\.dateDrank).map { calendar.startOfDay(for: $0) }) { $0 }
            .mapValues(\.count)

        return StatsCard(title: "Drinking Calendar") {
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
                                        let count = counts[calendar.startOfDay(for: day), default: 0]
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(heatmapColor(for: count))
                                            .frame(width: 12, height: 12)
                                            .accessibilityLabel("\(day.formatted(date: .abbreviated, time: .omitted)): \(count) drinks")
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
            if ratingHistogram.allSatisfy({ $0.count == 0 }) {
                Text("No rated drinks in current filter.")
                    .font(.subheadline)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                Chart(ratingHistogram) { bucket in
                    BarMark(
                        x: .value("Rating", bucket.rating),
                        y: .value("Count", bucket.count)
                    )
                    .foregroundStyle(Color.statYellow.gradient)
                    .cornerRadius(4)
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
                .frame(height: 160)
            }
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
                        ComparisonDrinkCard(can: first)
                        ComparisonDrinkCard(can: second)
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

    private var editionChartCard: some View {
        StatsCard(title: "Cans per Edition") {
            Chart(editionBreakdown) { bucket in
                BarMark(
                    x: .value("Count", bucket.count),
                    y: .value("Edition", bucket.category)
                )
                .foregroundStyle(Color.editionTag.gradient)
                .cornerRadius(4)
                .annotation(position: .trailing) {
                    Text("\(bucket.count)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                        .padding(.leading, 2)
                }

                if selectedEditionCategory == bucket.category {
                    RuleMark(y: .value("Edition", bucket.category))
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                }
            }
            .chartXAxis { countXAxis() }
            .chartYAxis { categoryYAxis() }
            .chartXAxisLabel("Number of Cans", position: .bottom, alignment: .center)
            .chartPlotStyle { $0.padding(.trailing, 24) }
            .chartYSelection(value: $selectedEditionCategory)
            .frame(height: chartHeight(for: editionBreakdown.count))

            if let selectedEditionCategory {
                CategoryDrinksPopover(
                    title: selectedEditionCategory,
                    drinks: drinks(in: selectedEditionCategory, by: \.editionTags)
                )
            }
        }
    }

    private var flavourChartCard: some View {
        StatsCard(title: "Cans per Flavour") {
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
                    drinks: drinks(in: selectedFlavourCategory, by: \.flavourTags)
                )
            }
        }
    }

    private var flavourRatingChartCard: some View {
        StatsCard(title: "Rating per Flavour") {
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
                        drinks: ratedDrinks(in: selectedRatingFlavourCategory, by: \.flavourTags)
                    )
                }
            }
        }
    }

    private var timelineChartCard: some View {
        StatsCard(title: "Collection Growth") {
            Chart {
                ForEach(growthTimeline) { point in
                    AreaMark(
                        x: .value("Date", point.date),
                        y: .value("Cans", point.count)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.pink.opacity(0.38), Color.pink.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.monotone)

                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("Cans", point.count)
                    )
                    .foregroundStyle(Color.pink)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.monotone)
                }

                ForEach(timelineBoundaries) { boundary in
                    RuleMark(x: .value("Boundary", boundary.date))
                        .foregroundStyle(boundary.isYear ? Color.statOrange.opacity(0.45) : Color.primary.opacity(0.1))
                        .lineStyle(StrokeStyle(lineWidth: boundary.isYear ? 1.5 : 1, dash: boundary.isYear ? [] : [3, 3]))
                        .annotation(position: .top, alignment: .center, spacing: 2) {
                            Text(boundary.label)
                                .font(.caption2.weight(boundary.isYear ? .bold : .regular))
                                .foregroundStyle(boundary.isYear ? Color.statOrange : Color.monsterSecondaryText.opacity(0.8))
                        }
                }

                if let selectedGrowthPoint {
                    RuleMark(x: .value("Selected date", selectedGrowthPoint.date))
                        .foregroundStyle(Color.primary.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                }
            }
            .chartXAxis { dateXAxis() }
            .chartYAxis { countYAxis() }
            .chartXAxisLabel("Date Drank", position: .bottom, alignment: .center)
            .chartYAxisLabel("Cans", position: .leading)
            .chartXSelection(value: $selectedGrowthDate)
            .frame(height: 220)

            TimelineSelectionSummary(point: selectedGrowthPoint)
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

    private var achievementsCard: some View {
        StatsCard(title: "Achievements") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "rosette")
                        .foregroundStyle(Color.monsterGreen)
                    Text("\(unlockedAchievementCount) of \(achievements.count) unlocked")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(achievements) { achievement in
                        AchievementTile(achievement: achievement)
                    }
                }
            }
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

private struct YearReviewSummary {
    let year: Int
    let totalCans: Int
    let topFlavour: String
    let topRated: String
    let longestStreak: Int
    let estimatedSpend: Double
}

private struct GrowthPoint: Identifiable {
    let id: Int
    let date: Date
    let count: Int
}

private struct RatingBucket: Identifiable {
    let rating: Double
    let count: Int
    var id: Double { rating }
}

private struct TimelineBoundary: Identifiable {
    let date: Date
    let label: String
    let isYear: Bool
    var id: Date { date }
}

private struct Achievement: Identifiable {
    let name: String
    let description: String
    let systemImage: String
    let unlockedAt: Date?
    var isUnlocked: Bool { unlockedAt != nil }
    var id: String { name }
}

private struct WeekKey: Hashable {
    let year: Int
    let week: Int

    var absoluteIndex: Int {
        year * 53 + week
    }
}

private struct WeekDrankDate {
    let key: WeekKey
    let date: Date
}

private struct TimelineSelectionSummary: View {
    let point: GrowthPoint?

    var body: some View {
        HStack {
            if let point {
                Text(point.date.formatted(date: .abbreviated, time: .omitted))
                Spacer()
                Text("\(point.count) can\(point.count == 1 ? "" : "s")")
                    .fontWeight(.bold)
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
                    ForEach(cans.prefix(5).map(\.name), id: \.self) { name in
                        Text(name)
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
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
    let drinks: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .fontWeight(.bold)

            ForEach(drinks.prefix(6), id: \.self) { drink in
                Text(drink)
                    .lineLimit(1)
            }

            if drinks.count > 6 {
                Text("+ \(drinks.count - 6) more")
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
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(color.opacity(0.45), lineWidth: 1.5)
        )
    }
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            Text((can.editionTags + can.flavourTags).map(\.name).joined(separator: ", "))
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
                Text("\(summary.year)")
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

private struct AchievementTile: View {
    let achievement: Achievement

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: achievement.systemImage)
                .font(.headline.weight(.bold))
                .foregroundStyle(achievement.isUnlocked ? Color.monsterGreen : Color.secondary)
                .frame(width: 34, height: 34)
                .background(
                    (achievement.isUnlocked ? Color.monsterGreen : Color.secondary).opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 8)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(achievement.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(achievement.isUnlocked ? Color.primary : Color.secondary)
                Text(achievement.description)
                    .font(.caption)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .lineLimit(2)
                if let unlockedAt = achievement.unlockedAt {
                    Text("Unlocked \(unlockedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.monsterGreen)
                } else {
                    Text("Locked")
                        .font(.caption2.weight(.semibold))
                        .hidden()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 112, alignment: .leading)
        .background(Color.monsterCardElevated.opacity(achievement.isUnlocked ? 1 : 0.55), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(achievement.isUnlocked ? Color.monsterGreen.opacity(0.25) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct StatsCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    @State private var isCollapsed: Bool = false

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

#Preview {
    StatsView()
        .modelContainer(for: Can.self, inMemory: true)
}
