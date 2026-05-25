import SwiftUI
import SwiftData
import Charts

struct TimelineSelectionSummary: View {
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

struct StatusDrilldownPopover: View {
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

struct CategoryDrinksPopover: View {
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

struct SillyRatingBreakdownPopover: View {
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

struct SummaryStat: View {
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

struct MeasurementStat: View {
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

struct MeasurementStatGrid: View {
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

struct TopRatingCard: View {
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

struct SillyHighlightCard: View {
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

struct SillyHighlightInfoPanel: View {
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

struct SillyScoreGrid: View {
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

struct ReviewMetric: View {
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

struct ComparisonDrinkCard: View {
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

struct YearReviewShareCard: View {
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

struct SillyScoreShareCard: View {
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

struct RatingVsSillyAverageShareCard: View {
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
                AxisMarks(values: Array(stride(from: 0.0, through: 5.0, by: 1.0))) { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.12))
                    AxisValueLabel().foregroundStyle(.white.opacity(0.75))
                }
            }
            .chartYAxis {
                AxisMarks { _ in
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

struct CalendarDayPopover: View {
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

struct StatsCard<Content: View>: View {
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
        .sippedCardStyle(cornerRadius: 20)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isCollapsed)
    }
}

struct MonthlyBreakdownView: View {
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
        .sippedCardStyle(cornerRadius: 16)
    }
}
