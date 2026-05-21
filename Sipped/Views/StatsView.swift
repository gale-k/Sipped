import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query private var cans: [Can]
    @Query(sort: \Tag.name) private var allTags: [Tag]

    @State private var selectedStatus: CanStatus?
    @State private var selectedFlavourName: String = Self.allTagSelection
    @State private var selectedEditionName: String = Self.allTagSelection
    @State private var selectedGrowthDate: Date?
    @State private var selectedEditionCategory: String?
    @State private var selectedFlavourCategory: String?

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
                            statusChartCard
                            editionChartCard
                            flavourChartCard
                            timelineChartCard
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

    private var growthTimeline: [GrowthPoint] {
        let sorted = filteredCans.sorted { $0.dateAdded < $1.dateAdded }
        return sorted.enumerated().map { idx, can in
            GrowthPoint(date: can.dateAdded, count: idx + 1)
        }
    }

    private var selectedGrowthPoint: GrowthPoint? {
        guard let selectedGrowthDate else { return nil }
        return growthTimeline.min {
            abs($0.date.timeIntervalSince(selectedGrowthDate)) < abs($1.date.timeIntervalSince(selectedGrowthDate))
        }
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
            .sorted { $0.count > $1.count }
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

    // MARK: - Cards

    private var statsFilters: some View {
        StatsCard(title: "Filters") {
            VStack(spacing: 12) {
                Picker("Status", selection: $selectedStatus) {
                    Text("All").tag(CanStatus?.none)
                    ForEach(CanStatus.allCases) { status in
                        Text(status.rawValue).tag(CanStatus?.some(status))
                    }
                }
                .pickerStyle(.segmented)

                if !flavourNames.isEmpty {
                    Picker("Flavour", selection: $selectedFlavourName) {
                        Text("All").tag(Self.allTagSelection)
                        ForEach(flavourNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                }

                if !editionNames.isEmpty {
                    Picker("Edition", selection: $selectedEditionName) {
                        Text("All").tag(Self.allTagSelection)
                        ForEach(editionNames, id: \.self) { name in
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

            if knownTotal > 0 {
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

            HStack(spacing: 10) {
                SummaryStat(label: "Drank", count: drankCount, color: .monsterGreen)
                SummaryStat(label: "Bought", count: boughtCount, color: .orange)
                SummaryStat(label: "Wishlist", count: wishlistCount, color: .yellow)
            }
            .padding(.top, 4)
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
                CanStatus.bought.rawValue: Color.orange,
                CanStatus.wishlist.rawValue: Color.yellow
            ])
            .chartLegend(position: .bottom, alignment: .center, spacing: 12)
            .frame(height: 260)
        }
    }

    private var editionChartCard: some View {
        StatsCard(title: "By Edition") {
            Chart(editionBreakdown) { bucket in
                BarMark(
                    x: .value("Count", bucket.count),
                    y: .value("Edition", bucket.category)
                )
                .foregroundStyle(Color.monsterGreen.gradient)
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
                        .annotation(position: .top, alignment: .leading) {
                            CategoryDrinksPopover(
                                title: bucket.category,
                                drinks: drinks(in: bucket.category, by: \.editionTags)
                            )
                        }
                }
            }
            .chartXAxis { countXAxis() }
            .chartYAxis { categoryYAxis() }
            .chartXAxisLabel("Number of Cans", position: .bottom, alignment: .center)
            .chartPlotStyle { $0.padding(.trailing, 24) }
            .chartYSelection(value: $selectedEditionCategory)
            .frame(height: chartHeight(for: editionBreakdown.count))
        }
    }

    private var flavourChartCard: some View {
        StatsCard(title: "By Flavour") {
            Chart(flavourBreakdown) { bucket in
                BarMark(
                    x: .value("Count", bucket.count),
                    y: .value("Flavour", bucket.category)
                )
                .foregroundStyle(Color.monsterGreen.opacity(0.85).gradient)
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
                        .annotation(position: .top, alignment: .leading) {
                            CategoryDrinksPopover(
                                title: bucket.category,
                                drinks: drinks(in: bucket.category, by: \.flavourTags)
                            )
                        }
                }
            }
            .chartXAxis { countXAxis() }
            .chartYAxis { categoryYAxis() }
            .chartXAxisLabel("Number of Cans", position: .bottom, alignment: .center)
            .chartPlotStyle { $0.padding(.trailing, 24) }
            .chartYSelection(value: $selectedFlavourCategory)
            .frame(height: chartHeight(for: flavourBreakdown.count))
        }
    }

    private var timelineChartCard: some View {
        StatsCard(title: "Collection Growth") {
            Chart(growthTimeline) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    y: .value("Cans", point.count)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.monsterGreen.opacity(0.4), Color.monsterGreen.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.monotone)

                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Cans", point.count)
                )
                .foregroundStyle(Color.monsterGreen)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
                .interpolationMethod(.monotone)

                if let selectedGrowthPoint {
                    RuleMark(x: .value("Selected date", selectedGrowthPoint.date))
                        .foregroundStyle(Color.primary.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                        .annotation(position: .top, alignment: .leading) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(selectedGrowthPoint.date.formatted(date: .abbreviated, time: .omitted))
                                Text("\(selectedGrowthPoint.count) can\(selectedGrowthPoint.count == 1 ? "" : "s")")
                                    .fontWeight(.bold)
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
            }
            .chartXAxis { dateXAxis() }
            .chartYAxis { countYAxis() }
            .chartXAxisLabel("Date Added", position: .bottom, alignment: .center)
            .chartYAxisLabel("Cans", position: .leading)
            .chartXSelection(value: $selectedGrowthDate)
            .frame(height: 220)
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

private struct GrowthPoint: Identifiable {
    let date: Date
    let count: Int
    var id: Date { date }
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
    let count: Int
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text("\(count)")
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.monsterCardElevated)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(color)
                .frame(height: 3)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}

private struct StatsCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color.monsterCard)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

#Preview {
    StatsView()
        .modelContainer(for: Can.self, inMemory: true)
}
